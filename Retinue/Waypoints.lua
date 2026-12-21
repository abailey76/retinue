-- Waypoints: /way, a list of places to go, and an arrow to the current one.
--
-- The game has one map pin of its own, with a marker in the world. Retinue keeps that pin on
-- the current waypoint and, the other way round, points the arrow at a pin placed by hand or
-- by another addon. So there are no map icons to draw here: only the list and the arrow.
--
-- World positions are in yards: x grows to the north and y to the west. Directions are in
-- radians from north, turning left, which is also how textures rotate.
local _, ns = ...

local ARRIVED = 10       -- yards
local SAME_PLACE = 15    -- two points closer than this are the same waypoint
local COSMIC = 946       -- the map that contains every other map

local current            -- the waypoint the arrow points to
local pinned             -- the one the game's pin is on
local driver, arrow, title, distance

local function list()
	local all = ns.db.waypoints
	all[ns.guid] = all[ns.guid] or {}
	return all[ns.guid]
end

---------------------------------------------------------------------------------------------
-- Where things are

local function worldPosition(point)
	local continent, position = C_Map.GetWorldPosFromMapPos(point.map, CreateVector2D(point.x, point.y))
	if position then return continent, position.x, position.y end
end

-- Distance in yards and direction, or nothing: in a dungeon, or on another continent.
local function course(point)
	local x, y, _, here = UnitPosition("player")
	if not x or ns.IsSecret(x) then return end
	local continent, toX, toY = worldPosition(point)
	if continent ~= here then return end
	local north, west = toX - x, toY - y
	return math.sqrt(north * north + west * west), math.atan2(west, north)
end

local function samePlace(a, b)
	local continentA, ax, ay = worldPosition(a)
	local continentB, bx, by = worldPosition(b)
	if not continentA or not continentB then return a.map == b.map and a.x == b.x and a.y == b.y end
	return continentA == continentB and (ax - bx) ^ 2 + (ay - by) ^ 2 < SAME_PLACE ^ 2
end

local function mapName(id)
	local info = C_Map.GetMapInfo(id)
	return info and info.name or ("Map " .. id)
end

local function describe(point)
	return ("%s (%s, %.1f, %.1f)"):format(point.title or "Waypoint", mapName(point.map), point.x * 100, point.y * 100)
end

---------------------------------------------------------------------------------------------
-- The list

local function movePin(point)
	if point and C_Map.CanSetUserWaypointOnMap(point.map) then
		pinned = point
		C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(point.map, point.x, point.y))
		-- The marker in the world can follow one thing. Don't take it from a quest.
		if not C_SuperTrack.IsSuperTrackingAnything() then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
	elseif pinned then
		pinned = nil
		C_Map.ClearUserWaypoint()
	end
end

local function pointTo(point, pinIsThere)
	current = point
	if pinIsThere then pinned = point else movePin(point) end
	if driver then driver:SetShown(point ~= nil) end
end

local function nearest()
	local best, bestYards
	for _, point in ipairs(list()) do
		local yards = course(point) or math.huge
		if not best or yards < bestYards then best, bestYards = point, yards end
	end
	return best
end

local function drop(point)
	for i, other in ipairs(list()) do
		if other == point then table.remove(list(), i) break end
	end
end

local function remove(point)
	drop(point)
	if point == current then pointTo(nearest()) end
end

local function clear()
	wipe(list())
	pointTo(nil)
end

local function add(point)
	for _, other in ipairs(list()) do
		if samePlace(other, point) then
			other.title = point.title or other.title
			return other
		end
	end
	table.insert(list(), point)
	return point
end

---------------------------------------------------------------------------------------------
-- Reading what was typed: [zone or #map] x y [title]

local function coordinate(word)
	local n = word and word:match("^%d+[.,]?%d*$") and tonumber((word:gsub(",", ".")))
	return n and n <= 100 and n or nil
end

-- Zones that share a name, such as Nagrand, are settled by where you are, then by the newest.
local function findMap(name)
	local id = tonumber(name:match("^#(%d+)$"))
	if id then return C_Map.GetMapInfo(id) and id end
	name = name:lower()
	local here = C_Map.GetBestMapForUnit("player")
	local exact, partial = {}, {}
	for _, info in ipairs(C_Map.GetMapChildrenInfo(COSMIC, nil, true) or {}) do
		if info.mapType >= Enum.UIMapType.Zone then
			local other = info.name:lower()
			if other == name then exact[#exact + 1] = info.mapID
			elseif other:find(name, 1, true) then partial[#partial + 1] = info.mapID end
		end
	end
	local found = exact[1] and exact or partial
	table.sort(found, function(a, b)
		if (a == here) ~= (b == here) then return a == here end
		return a > b
	end)
	return found[1]
end

-- Returns a waypoint, or nil and what was wrong.
local function parse(text)
	local words = {}
	for word in text:gsub("^%s*/way%s+", ""):gsub("(%d),%s", "%1 "):gmatch("%S+") do words[#words + 1] = word end
	local at, x, y, after
	for i, word in ipairs(words) do
		x, y, after = coordinate(word), coordinate(words[i + 1]), i + 2
		if x and y then at = i break end
		local left, right = word:match("^([%d.]+),([%d.]+)$")   -- "45.2,63.1", with no space
		x, y, after = coordinate(left), coordinate(right), i + 1
		if x and y then at = i break end
	end
	if not at then return nil, "Type it like this: /way 45.2 63.1, or /way Zone name 45.2 63.1 a title." end
	local zone = table.concat(words, " ", 1, at - 1)
	local map
	if zone == "" then
		map = C_Map.GetBestMapForUnit("player")
		if not map then return nil, "The game doesn't say which map you're on here. Add the zone's name." end
	else
		map = findMap(zone)
		if not map then return nil, 'There\'s no zone called "' .. zone .. '".' end
	end
	local name = table.concat(words, " ", after)
	return { map = map, x = x / 100, y = y / 100, title = name ~= "" and name or nil }
end

local function paste()
	ns.Dialog("Paste waypoints", "One on each line, with or without /way. Press Ctrl+V (Cmd+V on a Mac).", "", function(text)
		local added, failed = 0, 0
		for line in text:gmatch("[^\r\n]+") do
			if line:find("%S") then
				local point = parse(line)
				if point then
					add(point)
					added = added + 1
				else
					failed = failed + 1
				end
			end
		end
		if added > 0 then pointTo(nearest()) end
		ns.Print(("Added %d waypoints."):format(added) .. (failed > 0 and (" %d lines couldn't be read."):format(failed) or ""))
	end)
end

local function way(text)
	text = strtrim(text or "")
	local word = text:lower()
	if not ns.options.waypoints then
		ns.Print("Waypoints are switched off. Turn them on in /ret options.")
	elseif not ns.guid then
		return
	elseif word == "clear" then
		clear()
		ns.Print("Waypoints cleared.")
	elseif word == "paste" then
		paste()
	elseif word == "list" or word == "" then
		for _, point in ipairs(list()) do ns.Print((point == current and "> " or "") .. describe(point)) end
		if not list()[1] then ns.Print("No waypoints. Type /way 45.2 63.1 to add one. Also: /way paste, list, clear.") end
	else
		local point, problem = parse(text)
		if not point then return ns.Print(problem) end
		point = add(point)
		pointTo(point)
		ns.Print("Going to " .. describe(point))
	end
end
ns.Way = ns.Guard("waypoints", way)
ns.SamePlace, ns.MapName = samePlace, mapName

-- A spot on one map, as a spot on another. Nothing if it isn't on that map.
function ns.MapTranslate(from, x, y, to)
	local continent, world = C_Map.GetWorldPosFromMapPos(from, CreateVector2D(x, y))
	if not continent or not world then return end
	local _, spot = C_Map.GetMapPosFromWorldPos(continent, world, to)
	if spot and spot.x >= 0 and spot.x <= 1 and spot.y >= 0 and spot.y <= 1 then return spot.x, spot.y end
end

-- The map one level up, if this one is a smaller area inside a zone.
function ns.AreaParent(map)
	local info = map and C_Map.GetMapInfo(map)
	local parent = info and info.parentMapID
	local above = parent and parent ~= 0 and C_Map.GetMapInfo(parent)
	if above and above.mapType >= Enum.UIMapType.Zone and above.mapType ~= Enum.UIMapType.Dungeon then return parent, info end
end

-- The zone a smaller area belongs to, such as Atal'Aman in Zul'Aman, so a place isn't listed under
-- both. A spot has to line up with the zone's map, so delves and instances stay as they are.
-- Without a spot it goes only by the kind of map.
function ns.ZoneOf(map, x, y)
	for _ = 1, 5 do
		local parent, info = ns.AreaParent(map)
		if not parent then break end
		if x then
			local px, py = ns.MapTranslate(map, x, y, parent)
			if not px then break end
			x, y = px, py
		elseif info.mapType ~= Enum.UIMapType.Micro and info.mapType ~= Enum.UIMapType.Zone then
			break
		end
		map = parent
	end
	return map, x, y
end

-- Where the player is, on the zone's map. The spot is nil where the game won't say.
function ns.PlayerZone()
	local map = C_Map.GetBestMapForUnit("player")
	local spot = map and C_Map.GetPlayerMapPosition(map, "player")
	if not spot or ns.IsSecret(spot.x) then return ns.ZoneOf(map) end
	return ns.ZoneOf(map, spot.x, spot.y)
end

function ns.GoTo(point)
	if not ns.options.waypoints then return ns.Print("Waypoints are switched off. Turn them on in /ret options.") end
	point = add(point)
	pointTo(point)
	ns.Print("Going to " .. describe(point))
end

---------------------------------------------------------------------------------------------
-- The arrow

local function menu(owner)
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle("Waypoints")
		for _, point in ipairs(list()) do
			root:CreateRadio(describe(point), function() return point == current end, function() pointTo(point) end)
		end
		root:CreateButton("Remove this one", function() remove(current) end)
		root:CreateButton("Remove all", clear)
		root:CreateButton("Paste a list", paste)
	end)
end

local function place()
	arrow:ClearAllPoints()
	arrow:SetPoint("CENTER", UIParent, "CENTER", ns.options.arrowX, ns.options.arrowY)
end

local function follow()
	if not current then return end
	local yards, direction = course(current)
	title:SetText(current.title or mapName(current.map))
	if not yards then   -- nothing to point at: say where it is
		arrow.pointer:Hide()
		distance:SetText(current.title and mapName(current.map) or "Not reachable from here")
		return
	end
	if yards <= ARRIVED then
		ns.Print("Arrived at " .. (current.title or "your waypoint") .. ".")
		remove(current)
		return
	end
	local facing = GetPlayerFacing()
	if ns.IsSecret(facing) then facing = nil end
	arrow.pointer:SetShown(facing ~= nil)
	if facing then
		local turn = direction - facing
		arrow.pointer:SetRotation(turn)
		local ahead = (1 + math.cos(turn)) / 2   -- 1 straight ahead, 0 behind
		arrow.pointer:SetVertexColor(math.min(1, 2 - 2 * ahead), math.min(1, 2 * ahead), 0.1)
	end
	distance:SetText(BreakUpLargeNumbers(math.floor(yards + 0.5)) .. " yards")
end

local function text(font)
	local line = arrow:CreateFontString(nil, "OVERLAY", font)
	line:SetWidth(220)
	line:SetWordWrap(false)
	return line
end

local function build()
	driver = CreateFrame("Frame", nil, UIParent)
	arrow = CreateFrame("Button", "RetinueArrow", driver)
	arrow:SetSize(56, 56)
	arrow:SetMovable(true)
	arrow:SetClampedToScreen(true)
	arrow:RegisterForDrag("LeftButton")
	arrow:RegisterForClicks("RightButtonUp")
	arrow:SetScript("OnClick", ns.Guard("waypoints", menu))
	arrow:SetScript("OnDragStart", function(self) self:StartMoving() end)
	arrow:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local x, y = self:GetCenter()
		local middleX, middleY = UIParent:GetCenter()
		ns.options.arrowX, ns.options.arrowY = x - middleX, y - middleY
		place()
	end)
	arrow.pointer = arrow:CreateTexture(nil, "ARTWORK")
	arrow.pointer:SetAllPoints()
	arrow.pointer:SetAtlas("NPE_ArrowUp")
	arrow.pointer:SetDesaturated(true)   -- grey, so that it can be coloured
	title, distance = text("GameFontNormal"), text("GameFontHighlightSmall")
	title:SetPoint("TOP", arrow, "BOTTOM", 0, -2)
	distance:SetPoint("TOP", title, "BOTTOM", 0, -2)
	place()
	local step, wait = ns.Guard("waypoints", follow), 0
	driver:SetScript("OnUpdate", function(_, elapsed)
		wait = wait - elapsed
		if wait <= 0 then
			wait = 0.05
			step()
		end
	end)
end

---------------------------------------------------------------------------------------------
-- The game's own pin

ns.On("USER_WAYPOINT_UPDATED", ns.Guard("waypoints", function()
	if not driver or not ns.options.waypoints then return end
	local pin = C_Map.GetUserWaypoint()
	if not pin then
		-- Loading screens can drop the pin too, so only count it as removed when you could
		-- have done it yourself, on the map.
		if pinned and pinned == current and WorldMapFrame:IsShown() then
			pinned = nil
			remove(current)
		end
		return
	end
	local point = { map = pin.uiMapID, x = pin.position.x, y = pin.position.y, title = "Map pin", pin = true }
	if current and samePlace(current, point) then return end
	if current and current.pin then drop(current) end   -- the game has one pin, so it moved
	pointTo(add(point), true)
end))

function ns.UpdateWaypoints()
	if not driver then return end
	if ns.options.waypoints then
		pointTo(nearest())
	else   -- the list is kept for when they're switched on again
		pointTo(nil)
	end
end

-- Core calls this once it knows which character is playing.
ns.StartWaypoints = ns.Guard("waypoints", function()
	build()
	ns.UpdateWaypoints()
	-- TomTom keeps /way while it's installed. /ret way always works.
	if not C_AddOns.IsAddOnLoaded("TomTom") then
		SLASH_RETINUEWAY1 = "/way"
		SlashCmdList.RETINUEWAY = ns.Way
	end
end)

ns.On("PLAYER_ENTERING_WORLD", ns.Guard("waypoints", function()
	if current and not C_Map.GetUserWaypoint() then movePin(current) end
end))
