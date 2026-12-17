-- Core: the database, events and the collection queue.
--
-- The whole addon is one idea: collectors write records, views read them, and nothing
-- else passes between the two.
--
--   game events -> Collect.lua -> RetinueDB -> Query.lua -> Views.lua -> Window.lua
--                                                        -> Tooltip.lua
local ADDON, ns = ...

ns.version = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"
ns.errors = {}

-- Since patch 12.0 some values can be "secret" to addons during combat. Comparing or storing
-- one raises an error, so anything that might be secret is tested with this first.
ns.IsSecret = issecretvalue or function() return false end

local DEFAULTS = {
	tooltipCounts = true,   -- item counts in tooltips
	tooltipRecipes = true,  -- who knows / crafts this
	minimap = true,
	minimapAngle = 200,
	loginAlerts = true,
	mailDays = 3,           -- warn when mail expires within this many days
	scale = 1,
	scope = "all",          -- "all", "realm" or "group:<name>"
	showHidden = false,
}

---------------------------------------------------------------------------------------------
-- Events

local frame = CreateFrame("Frame")
local handlers = {}

-- Game versions differ in which events exist, and registering an unknown one is an error.
function ns.On(event, fn)
	if not handlers[event] then
		if not pcall(frame.RegisterEvent, frame, event) then return end
		handlers[event] = {}
	end
	table.insert(handlers[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event]) do fn(...) end
end)

-- Places whose contents can only be read while you are there.
ns.at = {}
local PLACES = {
	Banker = "bank", CharacterBanker = "bank", AccountBanker = "bank",
	GuildBanker = "guildbank", MailInfo = "mail", Auctioneer = "auction",
}
local placeByType = {}
for name, place in pairs(PLACES) do
	local id = Enum.PlayerInteractionType[name]
	if id then placeByType[id] = place end
end
local function arrive(place)
	if not place or ns.at[place] then return end
	ns.at[place] = true
	ns.MarkPlace(place)
end
local function leave(place)
	if place then ns.at[place] = nil end
end
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) arrive(placeByType[kind]) end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) leave(placeByType[kind]) end)
-- Classic windows still announce themselves with their own events, so listen for both.
for place, events in pairs({
	bank = { "BANKFRAME_OPENED", "BANKFRAME_CLOSED" }, guildbank = { "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED" },
	mail = { "MAIL_SHOW", "MAIL_CLOSED" }, auction = { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" },
}) do
	ns.On(events[1], function() arrive(place) end)
	ns.On(events[2], function() leave(place) end)
end

---------------------------------------------------------------------------------------------
-- Collection queue
--
-- An event only marks a collector as needing to run. The queue runs each marked collector
-- once, a moment later and never in combat, so a burst of events costs one scan.

local collectors, order, dirty = {}, {}, {}
local queued, warned

local function runCollector(name)
	local c = collectors[name]
	dirty[name] = nil
	if c.at and not ns.at[c.at] then return end
	-- One broken collector (say, after a game patch) must not stop the others.
	local ok, err = pcall(c.run, ns.me, ns.db)
	if ok then
		ns.errors[name] = nil
	else
		ns.errors[name] = tostring(err)
		if not warned then
			warned = true
			ns.Print("Part of your character couldn't be recorded (" .. name .. "). /ret report has the details.")
		end
	end
end

function ns.Flush()
	queued = nil
	if not ns.me or InCombatLockdown() then return end   -- PLAYER_REGEN_ENABLED resumes it
	for _, name in ipairs(order) do
		if dirty[name] then runCollector(name) end
	end
	ns.me.seen = GetServerTime()
	ns.Touch()
end

function ns.Mark(name)
	dirty[name] = true
	if not queued then
		queued = true
		C_Timer.After(0.3, ns.Flush)
	end
end

function ns.MarkPlace(place)
	for _, name in ipairs(order) do
		if collectors[name].at == place and not collectors[name].waitForEvent then ns.Mark(name) end
	end
end

-- opts.login         run once at login
-- opts.at            only run while at this place
-- opts.waitForEvent  arriving isn't enough: the data comes later, with one of the events
function ns.Collector(name, events, opts, run)
	collectors[name] = { run = run, at = opts.at, login = opts.login, waitForEvent = opts.waitForEvent }
	table.insert(order, name)
	for _, event in ipairs(events) do
		ns.On(event, function() ns.Mark(name) end)
	end
end

ns.On("PLAYER_REGEN_ENABLED", function()
	if next(dirty) then ns.Flush() end
end)

---------------------------------------------------------------------------------------------
-- Change notification: caches are dropped and an open window redraws.

ns.revision = 0
function ns.Touch()
	ns.revision = ns.revision + 1
	if ns.Refresh then ns.Refresh() end
end

---------------------------------------------------------------------------------------------
-- Database. Share.lua holds the schema, which documents every field.

local function openDatabase()
	local db = RetinueDB or {}
	RetinueDB = db
	db.version = 1
	for _, key in ipairs({ "options", "chars", "banks", "items", "recipes", "catalog", "currencies", "factions" }) do
		db[key] = db[key] or {}
	end
	for key, value in pairs(DEFAULTS) do
		if db.options[key] == nil then db.options[key] = value end
	end
	ns.db, ns.options = db, db.options
end

local function openCharacter()
	local guid = UnitGUID("player")
	if not guid or ns.IsSecret(guid) then   -- logged in somewhere names are restricted
		C_Timer.After(5, openCharacter)
		return
	end
	local me = ns.db.chars[guid] or {}
	ns.db.chars[guid] = me
	me.from = nil   -- an imported copy becomes the real thing
	for _, key in ipairs({ "store", "gear", "currencies", "reps", "profs", "recipes", "cooldowns", "locks", "quests" }) do
		me[key] = me[key] or {}
	end
	ns.me, ns.guid = me, guid
	for _, name in ipairs(order) do
		if collectors[name].login then ns.Mark(name) end
	end
	RequestRaidInfo()
	if ns.RequestPlayed then ns.RequestPlayed() end
	C_Timer.After(6, function() if ns.options.loginAlerts then ns.PrintAlerts() end end)
end

ns.On("ADDON_LOADED", function(name)
	if name == ADDON then openDatabase() end
end)
ns.On("PLAYER_LOGIN", function()
	openCharacter()
	ns.CreateLaunchers()
end)
ns.On("PLAYER_LOGOUT", function()
	-- Events have kept the rest current, and the game may already be unloading it.
	if ns.me then
		ns.me.played = ns.Played() or ns.me.played
		ns.me.seen = GetServerTime()
	end
end)

---------------------------------------------------------------------------------------------
-- Commands

function ns.Print(text)
	print("|cff2e8a7eRetinue|r " .. text)
end

-- A plain-text summary for bug reports. It holds no character, realm or guild names.
function ns.Report()
	local gameVersion, build, _, interface = GetBuildInfo()
	local lines = {
		("Retinue %s, game %s (%s), interface %d, %s"):format(ns.version, gameVersion, build, interface, GetLocale()),
	}
	local chars, imported = 0, 0
	for _, c in pairs(ns.db.chars) do
		chars = chars + 1
		if c.from then imported = imported + 1 end
	end
	lines[#lines + 1] = ("%d characters (%d imported)"):format(chars, imported)
	for _, name in ipairs(order) do
		lines[#lines + 1] = ("%s: %s"):format(name, ns.errors[name] or "ok")
	end
	return table.concat(lines, "\n")
end

local COMMANDS = {
	report = function() ns.Dialog("Error report", "Press Ctrl+C (Cmd+C on a Mac) to copy.", ns.Report()) end,
	export = function() ns.ShowExport() end,
	import = function() ns.ShowImport() end,
	options = function() ns.Open("options") end,
	alerts = function() ns.PrintAlerts(true) end,
	help = function()
		ns.Print("/ret opens the window, /ret <words> searches items. Also: options, alerts, export, import, report.")
	end,
}

SLASH_RETINUE1, SLASH_RETINUE2 = "/retinue", "/ret"
SlashCmdList.RETINUE = function(text)
	text = strtrim(text or "")
	if text == "" then
		ns.Toggle()
	elseif COMMANDS[text:lower()] then
		COMMANDS[text:lower()]()
	else
		ns.Open("items", text)
	end
end

function Retinue_OnCompartmentClick() ns.Toggle() end
BINDING_HEADER_RETINUE = "Retinue"
BINDING_NAME_RETINUE_TOGGLE = "Open or close Retinue"
