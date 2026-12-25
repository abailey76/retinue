-- Core: the database, events and the collection queue.
--
-- The whole addon is one idea: collectors write records, views read them, and nothing
-- else passes between the two.
--
--   game events -> Collect.lua -> RetinueDB -> Query.lua -> Views.lua -> Window.lua
--                                                        -> Tooltip.lua
--
-- Trees.lua draws the talent tree inside the window.
--
-- Helpers.lua, Waypoints.lua and Units.lua stand apart: switchable conveniences that act on the game.
-- Errors.lua does too. It keeps a log of errors from any addon.
local ADDON, ns = ...

ns.version = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"
ns.errors = {}

-- Since patch 12.0 some values can be "secret" to addons during combat. Comparing or storing
-- one raises an error, so anything that might be secret is tested with this first.
ns.IsSecret = issecretvalue

local DEFAULTS = {
	tooltipCounts = true,   -- item counts in tooltips
	tooltipRecipes = true,  -- who knows / crafts this
	tooltipAppearance = true,
	tooltipShopping = true, -- how many the shopping list still needs
	minimap = true,
	minimapAngle = 200,
	loginAlerts = true,
	errorNotices = true,    -- say in chat when an addon has an error
	mailDays = 3,           -- warn when mail expires within this many days
	scale = 1,
	scope = "all",          -- "all", "realm" or "group:<name>"
	showHidden = false,
	-- Helpers. Those that act for you start off.
	autoSell = false,
	autoRepair = "off",         -- "off", "own" or "guild" (guild bank first)
	fishSound = true,           -- louder splash while fishing
	fastLoot = true,            -- only speeds up the game's own Auto Loot
	mailRecipients = true,
	knownItems = true,
	tooltipPosition = "game",   -- "game", "world" or "all" (at the mouse)
	waypoints = true,
	unitTooltips = true,        -- class colours and details for players and creatures
	arrowX = 0, arrowY = 200,   -- from the middle of the screen
}

---------------------------------------------------------------------------------------------
-- Events

local frame = CreateFrame("Frame")
local handlers = {}

-- Registering an event a patch has removed is an error. Losing one event beats losing the addon.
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
	placeByType[Enum.PlayerInteractionType[name]] = place
end
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
	local place = placeByType[kind]
	if place and not ns.at[place] then
		ns.at[place] = true
		ns.MarkPlace(place)
	end
end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind)
	if placeByType[kind] then ns.at[placeByType[kind]] = nil end
end)

---------------------------------------------------------------------------------------------
-- Collection queue
--
-- An event only marks a collector as needing to run. The queue runs each marked collector
-- once, a moment later and never in combat, so a burst of events costs one scan.

local collectors, order, dirty = {}, {}, {}
local queued, warned
local ran = {}   -- collectors that have worked since login, for the error report

local function runCollector(name)
	local c = collectors[name]
	dirty[name] = nil
	if c.at and not ns.at[c.at] then return end
	-- One broken collector (say, after a game patch) must not stop the others.
	local ok, err = pcall(c.run, ns.me, ns.db)
	if ok then
		ns.errors[name] = nil
		ran[name] = true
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
	for _, key in ipairs({ "options", "chars", "banks", "items", "recipes", "catalog", "currencies", "factions", "waypoints", "repDays", "trees", "sources", "shopping", "unlearned", "repFrom", "fishing" }) do
		db[key] = db[key] or {}
	end
	for key, value in pairs(DEFAULTS) do
		if db.options[key] == nil then db.options[key] = value end
	end
	for _, char in pairs(db.chars) do   -- test builds kept every loadout; now only the one in use
		if char.builds then
			char.build = char.build or char.builds["spec" .. (char.specPlaying or 0)]
			char.builds, char.specPlaying = nil, nil
		end
		char.quests = nil   -- recorded up to 0.2.2
	end
	db.light, db.options.autoLight = nil, nil   -- brightness by place, in one test build
	db.nodes, db.options.mapNodes = nil, nil    -- gathering, up to 0.5.1: GatherMate2 does it better
	for _, char in pairs(db.chars) do char.fish = nil end   -- the fishing log went with it
	if db.options.scope:match("^class:") then db.options.scope = "all" end   -- one test build put classes in the filter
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
	for _, key in ipairs({ "store", "gear", "currencies", "reps", "profs", "recipes", "cooldowns", "locks", "repDays" }) do
		me[key] = me[key] or {}
	end
	ns.me, ns.guid = me, guid
	for _, name in ipairs(order) do
		if collectors[name].login then ns.Mark(name) end
	end
	RequestRaidInfo()
	if ns.RequestPlayed then ns.RequestPlayed() end
	ns.StartWaypoints()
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
		lines[#lines + 1] = ("%s: %s"):format(name, ns.errors[name] or (ran[name] and "ok" or "not run since login"))
	end
	local quiet, seen = { "tooltip", "export" }, {}   -- these only report when they go wrong
	for _, name in ipairs(ns.helpers) do quiet[#quiet + 1] = name end
	for _, name in ipairs(quiet) do
		if ns.errors[name] and not seen[name] then
			seen[name] = true
			lines[#lines + 1] = ("%s: %s"):format(name, ns.errors[name])
		end
	end
	for _, e in ipairs((ns.ErrorLog())) do   -- Retinue's own errors that nothing caught
		if e.addon == ADDON then lines[#lines + 1] = ("uncaught (%d): %s"):format(e.count, e.message) end
	end
	return table.concat(lines, "\n")
end

local COMMANDS = {
	report = function() ns.Dialog("Error report", "Press Ctrl+C (Cmd+C on a Mac) to copy.", ns.Report()) end,
	export = function() ns.ShowExport() end,
	import = function() ns.ShowImport() end,
	options = function() ns.Open("options") end,
	errors = function() ns.Open("errors") end,
	alerts = function() ns.PrintAlerts(true) end,
	help = function()
		ns.Print("/ret opens the window, /ret <words> searches items, /way 45 63 sets a waypoint. Also: options, errors, alerts, export, import, report.")
	end,
}

SLASH_RETINUE1, SLASH_RETINUE2 = "/retinue", "/ret"
SlashCmdList.RETINUE = function(text)
	text = strtrim(text or "")
	local place = text:match("^[Ww][Aa][Yy]%f[^%w](.*)")
	if text == "" then
		ns.Toggle()
	elseif place then
		ns.Way(place)
	elseif COMMANDS[text:lower()] then
		COMMANDS[text:lower()]()
	else
		ns.Open("items", text)
	end
end

function Retinue_OnCompartmentClick() ns.Toggle() end
BINDING_HEADER_RETINUE = "Retinue"
BINDING_NAME_RETINUE_TOGGLE = "Open or close Retinue"
