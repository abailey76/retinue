-- Faster auto loot: takes everything at once instead of one item at a time, and keeps the loot
-- window out of sight while it does. It only speeds up the game's own Auto Loot, so it does nothing
-- when that's off or you hold the key that skips it. Anything it can't take brings the window back.
local _, ns = ...

-- Large piles go in batches, because asking for too much at once can disconnect you.
local FIRST, BATCH, GAP = 10, 5, 0.1   -- items, items, seconds
local PATIENCE = 0.5                   -- seconds without progress before the window comes back

table.insert(ns.helpers, "fast loot")   -- for the error report
local function guard(fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then ns.errors["fast loot"] = tostring(err) end
	end
end

local looting = 0      -- goes up each time, so that old timers know they're out of date
local active = false
local veil, strata     -- a see-through parent: under it the window opens and closes as usual, unseen

local function hideWindow()
	local window = LootFrame
	if not window or window:GetParent() == veil then return end
	if not veil then
		veil = CreateFrame("Frame", nil, UIParent)
		veil:SetAllPoints()
		veil:SetAlpha(0)
	end
	strata = window:GetFrameStrata()
	window:SetParent(veil)
	window:SetFrameStrata(strata)
end

local function showWindow()
	local window = LootFrame
	if not veil or window:GetParent() ~= veil then return end
	window:SetParent(UIParent)
	window:SetFrameStrata(strata)
end

local function later(seconds, fn)
	local mine = looting
	C_Timer.After(seconds, guard(function()
		if active and mine == looting then fn() end
	end))
end

local function countLeft()
	local left = 0
	for slot = 1, GetNumLootItems() do
		if LootSlotHasItem(slot) then left = left + 1 end
	end
	return left
end

local function watch(before)
	later(PATIENCE, function()
		local left = countLeft()
		if left == 0 then return end
		if left < before then watch(left) else showWindow() end
	end)
end

local function takeFrom(slot, most)
	while slot > 0 and most > 0 do
		if LootSlotHasItem(slot) then
			LootSlot(slot)
			most = most - 1
		end
		slot = slot - 1
	end
	if slot > 0 then later(GAP, function() takeFrom(slot, BATCH) end) end
end

-- The game says when loot is there, and again when the window opens. Whichever comes first with
-- something in it counts.
local function start(auto)
	if active or not auto or not ns.options.fastLoot or C_AddOns.IsAddOnLoaded("SpeedyAutoLoot") then return end
	local count = GetNumLootItems()
	if count == 0 then return end
	active, looting = true, looting + 1
	hideWindow()
	takeFrom(count, FIRST)
	watch(count)
end
ns.On("LOOT_READY", guard(start))
ns.On("LOOT_OPENED", guard(start))

ns.On("LOOT_CLOSED", guard(function()
	active = false
	local mine = looting
	-- The window fades out first, so give it time.
	C_Timer.After(0.3, guard(function()
		if not active and mine == looting then showWindow() end
	end))
end))

-- These need you: a question about binding, or no room.
ns.On("LOOT_BIND_CONFIRM", guard(function() if active then showWindow() end end))
ns.On("UI_ERROR_MESSAGE", guard(function(_, message)
	if active and not ns.IsSecret(message) and message == ERR_INV_FULL then showWindow() end
end))
