-- Fishing: one key that casts and then reels in, a splash you can hear, and a log of what you caught.
--
-- It never fishes for you. Every cast and every catch is a press of your key: the first casts
-- Fishing, and while the line is out the same key is the game's own Interact key. Nothing here watches
-- for the bite, and nothing should be added that does, because that would be a bot.
local _, ns = ...

local FISHING = 131474                                    -- the spell
local BINDING = "CLICK RetinueFishButton:LeftButton"
local PAUSE = 8                                           -- seconds after the last cast before your settings come back

BINDING_NAME_RETINUE_FISH = "Fish: cast, then reel in"
_G["BINDING_NAME_" .. BINDING] = BINDING_NAME_RETINUE_FISH

-- Lets the Interact key reach a bobber without aiming at it exactly, and only while you fish.
local REACH = { SoftTargetInteract = "3", SoftTargetInteractArc = "2", SoftTargetInteractRange = "25" }
local SOUND = { Sound_SFXVolume = "1", Sound_MusicVolume = "0", Sound_AmbienceVolume = "0" }

local button
local out = false        -- the line is in the water
local casts = 0          -- goes up with each cast, so that old timers know they're out of date
local told = false

table.insert(ns.helpers, "fishing")   -- for the error report
local function guard(fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then ns.errors.fishing = tostring(err) end
	end
end

---------------------------------------------------------------------------------------------
-- Settings borrowed while you fish. The old values are saved, so they come back even after a crash.

local function borrow(settings)
	local before = ns.db.fishing.before or {}
	ns.db.fishing.before = before
	for name, value in pairs(settings) do
		if not before[name] then
			local old = C_CVar.GetCVar(name)
			if old and tonumber(old) ~= tonumber(value) then
				before[name] = { old = old, new = value }
				C_CVar.SetCVar(name, value)
			end
		end
	end
end

local function giveBack()
	if not ns.db or InCombatLockdown() then return end   -- some can't be changed in combat; it's tried again after
	for name, was in pairs(ns.db.fishing.before or {}) do
		if tonumber(C_CVar.GetCVar(name)) == tonumber(was.new) then C_CVar.SetCVar(name, was.old) end   -- unless you've changed it since
	end
	ns.db.fishing.before = nil
end

---------------------------------------------------------------------------------------------
-- The key

local function release()
	if button and not InCombatLockdown() then ClearOverrideBindings(button) end
end

local function createButton()
	if button or InCombatLockdown() then return end
	button = CreateFrame("Button", "RetinueFishButton", UIParent, "SecureActionButtonTemplate")
	button:SetSize(1, 1)
	button:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)   -- never seen; only the key uses it
	button:RegisterForClicks("AnyDown", "AnyUp")
	button:SetAttribute("type", "spell")
	button:SetAttribute("spell", FISHING)
end
ns.On("PLAYER_LOGIN", guard(function()
	createButton()
	giveBack()
end))

local function isFishing(unit, spell)
	if ns.IsSecret(unit) or ns.IsSecret(spell) or unit ~= "player" then return false end
	return spell == FISHING or C_Spell.GetSpellName(spell) == C_Spell.GetSpellName(FISHING)   -- the line itself is another spell of that name
end

ns.On("UNIT_SPELLCAST_CHANNEL_START", guard(function(unit, _, spell)
	if not isFishing(unit, spell) or not ns.me or InCombatLockdown() then return end
	out, casts = true, casts + 1
	ns.me.fish = ns.me.fish or { casts = 0, caught = {} }
	ns.me.fish.casts = ns.me.fish.casts + 1
	if ns.options.fishSound then borrow(SOUND) end
	local key, other = GetBindingKey(BINDING)
	if not key or not button then return end
	borrow(REACH)
	if tonumber(C_CVar.GetCVar("SoftTargetInteract")) ~= 3 and not told then
		told = true
		ns.Print("To reel in with your fishing key, turn on Enable Interact Key in the game's Options, under Gameplay > Controls.")
	end
	SetOverrideBinding(button, true, key, "INTERACTTARGET")
	if other then SetOverrideBinding(button, true, other, "INTERACTTARGET") end
end))

ns.On("UNIT_SPELLCAST_CHANNEL_STOP", guard(function(unit, _, spell)
	if not out or not isFishing(unit, spell) then return end
	out = false
	release()
	local mine = casts
	C_Timer.After(PAUSE, guard(function()
		if not out and mine == casts then giveBack() end
	end))
end))

-- Combat locks keys and some settings, so everything is put back just before it starts.
ns.On("PLAYER_REGEN_DISABLED", guard(function()
	release()
	giveBack()
end))
ns.On("PLAYER_REGEN_ENABLED", guard(function()
	createButton()
	if not out then
		release()
		giveBack()
	end
end))
ns.On("PLAYER_LOGOUT", guard(giveBack))

function ns.FishingKey() return (GetBindingKey(BINDING)) end
function ns.ChooseFishingKey()
	if InCombatLockdown() then return ns.Print("Wait until you're out of combat.") end
	Settings.OpenToCategory(Settings.KEYBINDINGS_CATEGORY_ID)
	ns.Print("Under AddOns, find \"" .. BINDING_NAME_RETINUE_FISH .. "\" and choose a key.")
end

---------------------------------------------------------------------------------------------
-- The log

local logged = false   -- the game announces the same catch twice
local function record()
	if logged or not ns.me or not IsFishingLoot() then return end
	local map, now, last = C_Map.GetBestMapForUnit("player") or 0, GetServerTime(), nil
	local fish = ns.me.fish or { casts = 0, caught = {} }
	for slot = 1, GetNumLootItems() do
		local link = GetLootSlotType(slot) == Enum.LootSlotType.Item and GetLootSlotLink(slot)
		local item = link and not ns.IsSecret(link) and C_Item.GetItemInfoInstant(link)
		if item then
			local _, _, count = GetLootSlotInfo(slot)
			if ns.IsSecret(count) then count = 1 end
			local here = fish.caught[map] or {}
			fish.caught[map] = here
			local entry = here[item] or { n = 0 }
			here[item] = entry
			entry.n, entry.last = entry.n + (count or 1), now
			last = item
		end
	end
	if not last then return end
	logged, ns.me.fish = true, fish
	ns.AddNode("fish", "Fishing spot", last)
	ns.Touch()
end
ns.On("LOOT_READY", guard(record))
ns.On("LOOT_OPENED", guard(record))
ns.On("LOOT_CLOSED", function() logged = false end)
