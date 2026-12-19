-- Looks: the appearances this character could collect and hasn't, with where they come from.
--
-- It asks the game for every one, which is thousands of questions. So it starts when the page is
-- opened, does a little each frame, and keeps the answers only until you log out. It follows
-- the class and filters chosen in the game's own Appearances window, and never changes them.
local _, ns = ...

local BUDGET = 4            -- milliseconds a frame
local REDRAW = 0.5          -- seconds between updates of an open page
local MAX_REQUESTS = 100    -- item names asked for at a time
local RAID, BOSS = 2, Enum.TransmogSource.JournalEncounter
local SKIP = {
	[Enum.TransmogSource.HiddenUntilCollected] = true, [Enum.TransmogSource.CantCollect] = true, [Enum.TransmogSource.NotValidForTransmog] = true,
}

local state = { progress = 0, missing = {}, sets = {}, runner = CreateFrame("Frame") }
ns.looks = state   -- missing: visual -> { category, sources = { { id, item, kind, drops }, ... } }

-- What the game's lists depend on. When it changes, they have to be read again.
local function basis()
	return C_TransmogCollection.GetClassFilter() .. (C_TransmogCollection.IsUsingDefaultFilters() and "" or " filtered")
end

local function readLook(visual, category)
	local list
	for _, source in ipairs(C_TransmogCollection.GetAppearanceSources(visual, category) or {}) do
		if not SKIP[source.sourceType] then
			local entry = { id = source.sourceID, item = source.itemID, name = source.name, kind = source.sourceType }
			if source.sourceType == BOSS then
				local drops = C_TransmogCollection.GetAppearanceSourceDrops(source.sourceID)
				entry.drops = drops and drops[1] and drops or nil
			end
			list = list or {}
			list[#list + 1] = entry
		end
	end
	if list then state.missing[visual] = { category = category, sources = list } end
end

local function readSets(pause)
	local mine = UnitFactionGroup("player")
	for _, set in ipairs(C_TransmogSets.GetAllSets() or {}) do
		if set.validForCharacter and not set.hiddenUntilCollected and (not set.requiredFaction or set.requiredFaction == mine) then
			local have, pieces = 0, {}
			for _, piece in ipairs(C_TransmogSets.GetSetPrimaryAppearances(set.setID) or {}) do   -- its "appearance" is a source
				if piece.collected then have = have + 1 else pieces[#pieces + 1] = piece.appearanceID end
			end
			if pieces[1] then
				state.sets[#state.sets + 1] = { id = set.setID, name = set.name, note = set.description, from = set.label, limited = set.limitedTimeSet, have = have, pieces = pieces }
			end
		end
		pause()
	end
end

local function scan(pause)
	local last = 0
	for _, category in pairs(Enum.TransmogCollectionType) do last = math.max(last, category) end
	for category = 1, last do
		local looks = C_TransmogCollection.GetCategoryAppearances(category) or {}
		for i, look in ipairs(looks) do
			if not look.isCollected and not look.isHideVisual then readLook(look.visualID, category) end
			state.progress = (category - 1 + i / #looks) / last
			pause()
		end
	end
	readSets(pause)
end

table.insert(ns.helpers, "missing looks")   -- for the error report
local runner = state.runner
runner:Hide()
local drawn = 0
runner:SetScript("OnUpdate", function()
	if InCombatLockdown() then return end
	state.frameStart = debugprofilestop()
	local ok, err = coroutine.resume(state.thread)
	if not ok then ns.errors["missing looks"] = tostring(err) end
	if not ok or coroutine.status(state.thread) == "dead" then
		state.thread, state.done = nil, true
		runner:Hide()
		ns.Touch()
	elseif GetTime() - drawn > REDRAW then
		drawn = GetTime()
		ns.Refresh()
	end
end)

-- Called by the page each time it's drawn. Returns true once everything has been read.
function ns.ReadLooks()
	if state.basis ~= basis() then
		state.basis, state.done, state.progress = basis(), false, 0
		state.missing, state.sets = {}, {}
		state.thread = coroutine.create(function()
			scan(function()
				if debugprofilestop() - state.frameStart > BUDGET then coroutine.yield() end   -- the rest can wait for the next frame
			end)
		end)
		drawn = GetTime()
		runner:Show()
	end
	return state.done
end

-- Collecting one takes it off the lists without reading everything again.
ns.On("TRANSMOG_COLLECTION_SOURCE_ADDED", ns.Guard("collected looks", function(source)
	if not state.basis or ns.IsSecret(source) then return end
	local info = C_TransmogCollection.GetSourceInfo(source)
	if not info then return end
	state.missing[info.visualID] = nil
	for i = #state.sets, 1, -1 do
		local set = state.sets[i]
		for p = #set.pieces, 1, -1 do
			local piece = C_TransmogCollection.GetSourceInfo(set.pieces[p])
			if piece and piece.visualID == info.visualID then
				table.remove(set.pieces, p)
				set.have = set.have + 1
			end
		end
		if not set.pieces[1] then table.remove(state.sets, i) end
	end
	ns.Touch()
end))
ns.On("TRANSMOG_COLLECTION_SOURCE_REMOVED", function() if state.basis then state.basis = "old" ns.Touch() end end)
ns.On("TRANSMOG_COLLECTION_UPDATED", function()   -- another class or filter was chosen
	if state.basis and state.basis ~= basis() then ns.Touch() end
end)

---------------------------------------------------------------------------------------------
-- Item names arrive a moment after they're asked for.

local waiting, waitingCount, refreshQueued = {}, 0, false

function ns.LookName(entry)
	local name = C_Item.GetItemNameByID(entry.item) or entry.name
	if name then
		local quality = C_Item.GetItemQualityByID(entry.item)
		local color = quality and ITEM_QUALITY_COLORS[quality]
		return color and color.hex .. name .. "|r" or name, name
	end
	if waiting[entry.item] == nil and waitingCount < MAX_REQUESTS then
		waiting[entry.item], waitingCount = true, waitingCount + 1
		C_Item.RequestLoadItemDataByID(entry.item)
	end
	return "Item " .. entry.item, "Item " .. entry.item
end

ns.On("ITEM_DATA_LOAD_RESULT", function(item)
	if ns.IsSecret(item) or not waiting[item] then return end
	waiting[item], waitingCount = false, waitingCount - 1   -- not asked again, even if there's no answer
	if refreshQueued then return end
	refreshQueued = true
	C_Timer.After(REDRAW, function()
		refreshQueued = false
		ns.Touch()
	end)
end)

---------------------------------------------------------------------------------------------
-- The missing looks, sorted by where they drop

-- The game's order of expansions, newest first: name -> number.
local function tierOrder()
	local order, count = {}, EJ_GetNumTiers()
	for i = 1, count do order[EJ_GetTierInfo(i) or ""] = count - i + 1 end
	return order
end

-- { { name, raid, tier, order, count, bosses = { { name, looks = { { visual, entry, category, difficulties } } } } }, ... }
ns.LooksByInstance = ns.Cached(function()
	local places, list, order = {}, {}, tierOrder()
	for visual, look in pairs(state.missing) do
		for _, entry in ipairs(look.sources) do
			for _, drop in ipairs(entry.drops or {}) do
				local place = places[drop.instance]
				if not place then
					place = { name = drop.instance, raid = drop.instanceType == RAID, bosses = {}, byName = {}, seen = {}, count = 0 }
					places[drop.instance], list[#list + 1] = place, place
				end
				for _, tier in ipairs(drop.tiers or {}) do   -- an old dungeon can be in this season's list too: keep its own expansion
					local n = order[tier] or 98
					if not place.order or n > place.order then place.tier, place.order = tier, n end
				end
				if not place.seen[visual] then place.seen[visual], place.count = true, place.count + 1 end
				local boss = place.byName[drop.encounter]
				if not boss then
					boss = { name = drop.encounter, looks = {}, byVisual = {} }
					place.byName[drop.encounter], place.bosses[#place.bosses + 1] = boss, boss
				end
				local found = boss.byVisual[visual]
				if not found then
					found = { visual = visual, entry = entry, category = look.category, difficulties = {}, has = {} }
					boss.byVisual[visual], boss.looks[#boss.looks + 1] = found, found
				end
				for _, name in ipairs(drop.difficulties or {}) do
					if not found.has[name] then
						found.has[name] = true
						table.insert(found.difficulties, name)
					end
				end
			end
		end
	end
	for _, place in ipairs(list) do table.sort(place.bosses, function(a, b) return a.name < b.name end) end
	return list
end)

-- Looks with no boss to kill for them: { { visual, entry, category, kinds = { [kind] = true } }, ... }
ns.LooksElsewhere = ns.Cached(function()
	local list = {}
	for visual, look in pairs(state.missing) do
		local drops, best, kinds = false, nil, {}
		for _, entry in ipairs(look.sources) do
			drops = drops or entry.drops ~= nil
			kinds[entry.kind or 0] = true
			if not best or (entry.kind or 99) < (best.kind or 99) then best = entry end
		end
		if not drops then list[#list + 1] = { visual = visual, entry = best, category = look.category, kinds = kinds } end
	end
	return list
end)

-- Where one piece of a set comes from, in a few words.
function ns.LookSource(source)
	local info = C_TransmogCollection.GetSourceInfo(source)
	if not info then return "", nil end
	local entry = { id = source, item = info.itemID, name = info.name, kind = info.sourceType, category = info.categoryID }
	local look = state.missing[info.visualID]
	for _, other in ipairs(look and look.sources or {}) do   -- another item may have the same look from a boss
		local drops = other.drops
		if drops and (other.id == source or not entry.where) then
			entry.where = drops[1].encounter .. ", " .. drops[1].instance .. (drops[1].difficulties[1] and " (" .. table.concat(drops[1].difficulties, ", ") .. ")" or "")
		end
	end
	entry.where = entry.where or entry.kind and _G["TRANSMOG_SOURCE_" .. entry.kind] or "The game doesn't say"
	return entry.where, entry
end

-- Points the arrow at the door of a dungeon or raid.
function ns.GoToInstance(name)
	for _, map in ipairs(C_Map.GetMapChildrenInfo(946, Enum.UIMapType.Zone, true) or {}) do
		for _, door in ipairs(C_EncounterJournal.GetDungeonEntrancesForMap(map.mapID) or {}) do
			if door.name == name then
				return ns.GoTo({ map = map.mapID, x = door.position.x, y = door.position.y, title = name })
			end
		end
	end
	ns.Print("The game doesn't show an entrance for " .. name .. " on its maps.")
end
