-- Nodes: remembers where you gathered herbs and ore, and where you fished, and shows those places on the world map
-- and on a map of each zone in Retinue's own window.
--
-- A node is noticed by what you loot: something in the world, not a creature, that gives herbs
-- or ore. That needs no list of nodes or spells, so it keeps working when a patch adds new ones.
--
-- The icons sit on a layer of their own over the map. The game's pins are left alone, because
-- changing those from an addon can get actions blocked in combat.
local _, ns = ...

local TRADE_GOODS = 7                             -- the game's item class, and two of its subclasses
local KINDS = { [9] = "herb", [7] = "ore" }
local EDGES = { herb = { 0.2, 0.7, 0.3 }, ore = { 0.9, 0.5, 0.15 }, fish = { 0.3, 0.6, 0.95 } }
local SIZE = 16
local LEVEL = 1900                                -- just under the game's own pins

local cast, castAt = nil, 0                       -- the name of what the last spell was aimed at
local looted = {}                                 -- nodes already counted, by guid

---------------------------------------------------------------------------------------------
-- Noticing

-- The first herb or ore in the loot window that came from something in the world.
local function gathered()
	local guid, kind, item
	for slot = 1, GetNumLootItems() do
		local source = GetLootSourceInfo(slot)
		if source and not ns.IsSecret(source) and source:find("^GameObject%-") then
			if GetLootSlotType(slot) == Enum.LootSlotType.Money then return end   -- a chest
			local link = GetLootSlotLink(slot)
			local id, _, _, _, _, class, subclass
			if link then id, _, _, _, _, class, subclass = C_Item.GetItemInfoInstant(link) end
			if not item and class == TRADE_GOODS and KINDS[subclass] then guid, kind, item = source, KINDS[subclass], id end
		end
	end
	return guid, kind, item
end

-- Remembers where you're standing. Returns false where the game gives no position, as in a dungeon.
function ns.AddNode(kind, name, item)
	local map, x, y = ns.PlayerZone()
	if not x then return false end
	local node = { map = map, x = x, y = y }
	local nodes = ns.db.nodes[map] or {}
	ns.db.nodes[map] = nodes
	for _, other in ipairs(nodes) do
		if other.kind == kind and ns.SamePlace({ map = map, x = other.x, y = other.y }, node) then
			other.name, other.item, other.count, other.last = name, item, other.count + 1, GetServerTime()
			ns.Touch()
			return true
		end
	end
	nodes[#nodes + 1] = { x = x, y = y, kind = kind, name = name, item = item, count = 1, last = GetServerTime() }
	ns.Touch()
	return true
end

local function record()
	if not ns.me or IsFishingLoot() then return end
	local guid, kind, item = gathered()
	if not guid or looted[guid] then return end
	if ns.AddNode(kind, cast and GetTime() - castAt < 15 and cast or select(2, ns.ItemLabel(item)), item) then looted[guid] = true end
end
ns.On("LOOT_READY", ns.Guard("nodes", record))
ns.On("LOOT_OPENED", ns.Guard("nodes", record))   -- in case the loot wasn't there yet

ns.On("UNIT_SPELLCAST_SENT", ns.Guard("nodes", function(unit, target)
	if ns.IsSecret(unit) or unit ~= "player" then return end
	cast, castAt = nil, GetTime()
	if not ns.IsSecret(target) and target and target ~= "" then cast = target end
end))

---------------------------------------------------------------------------------------------
-- Icons

local layer
local icons, pageIcons = {}, {}   -- on the world map, and in Retinue's window
local drawnMap, drawnScale, drawnRevision, drawnKinds

local function showTip(icon)
	local node = icon.node
	GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
	GameTooltip:AddLine(node.name)
	GameTooltip:AddLine((select(1, ns.ItemLabel(node.item))))
	GameTooltip:AddLine(("%s %d time%s, last %s"):format(node.kind == "fish" and "Fished" or "Gathered", node.count, node.count == 1 and "" or "s", ns.Ago(node.last):lower()), 0.79, 0.83, 0.85)
	if icon.map then
		GameTooltip:AddLine(("%.1f, %.1f"):format(node.x * 100, node.y * 100), 0.79, 0.83, 0.85)
		GameTooltip:AddLine("Click to point the arrow here", 0.5, 0.56, 0.61)
	end
	GameTooltip:Show()
end

local function newIcon(parent)
	local icon = CreateFrame("Frame", nil, parent)
	icon:SetSize(SIZE, SIZE)
	icon.edge = icon:CreateTexture(nil, "BACKGROUND")
	icon.edge:SetPoint("TOPLEFT", -1, 1)
	icon.edge:SetPoint("BOTTOMRIGHT", 1, -1)
	icon.picture = icon:CreateTexture(nil, "ARTWORK")
	icon.picture:SetAllPoints()
	icon.picture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:SetMouseClickEnabled(false)   -- clicks go through to the map
	icon:SetMouseMotionEnabled(true)
	icon:SetScript("OnEnter", showTip)
	icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return icon
end

local function dress(icon, node)
	icon.node = node
	icon.picture:SetTexture(C_Item.GetItemIconByID(node.item))
	icon.edge:SetColorTexture(unpack(EDGES[node.kind]))
	icon:Show()
end

---------------------------------------------------------------------------------------------
-- The world map

-- A zone's places, also shown on the maps of smaller areas inside it.
local function nodesFor(map)
	local list = {}
	for _, node in ipairs(ns.db.nodes[map] or {}) do list[#list + 1] = node end
	local above = map
	for _ = 1, 5 do
		above = ns.AreaParent(above)
		if not above then break end
		for _, node in ipairs(ns.db.nodes[above] or {}) do
			local x, y = ns.MapTranslate(above, node.x, node.y, map)
			if x then list[#list + 1] = setmetatable({ x = x, y = y }, { __index = node }) end
		end
	end
	return list
end

local function draw(map, scale)
	local wanted, used = ns.options.mapNodes, 0
	local canvas = WorldMapFrame:GetCanvas()
	local width, height = canvas:GetWidth(), canvas:GetHeight()
	for _, node in ipairs(wanted ~= "off" and nodesFor(map) or {}) do
		if wanted == "all" or wanted == node.kind then
			used = used + 1
			local icon = icons[used] or newIcon(layer)
			icons[used] = icon
			icon:SetScale(1 / scale)   -- the same size at every zoom
			icon:ClearAllPoints()
			icon:SetPoint("CENTER", layer, "TOPLEFT", node.x * width * scale, -node.y * height * scale)
			dress(icon, node)
		end
	end
	for i = used + 1, #icons do icons[i]:Hide() end
end

-- Looks for a change each frame the map is open, so the map itself needs no hooks.
local watch = ns.Guard("nodes", function()
	local map, scale = WorldMapFrame:GetMapID(), WorldMapFrame:GetCanvas():GetScale()
	if map == drawnMap and scale == drawnScale and ns.revision == drawnRevision and ns.options.mapNodes == drawnKinds then return end
	drawnMap, drawnScale, drawnRevision, drawnKinds = map, scale, ns.revision, ns.options.mapNodes
	if scale > 0 then draw(map, scale) end
end)

-- Up to 0.5.1, places in a smaller area, such as Atal'Aman, were kept apart from its zone.
local function moveToZones()
	local maps = {}
	for map in pairs(ns.db.nodes) do maps[#maps + 1] = map end
	for _, map in ipairs(maps) do
		local list = ns.db.nodes[map]
		for i = #list, 1, -1 do
			local node = list[i]
			local to, x, y = ns.ZoneOf(map, node.x, node.y)
			if to ~= map and x then
				table.remove(list, i)
				local into = ns.db.nodes[to] or {}
				ns.db.nodes[to] = into
				local same
				for _, other in ipairs(into) do
					if other.kind == node.kind and ns.SamePlace({ map = to, x = other.x, y = other.y }, { map = to, x = x, y = y }) then same = other break end
				end
				if same then
					same.count, same.last = same.count + node.count, math.max(same.last, node.last)
				else
					node.x, node.y = x, y
					into[#into + 1] = node
				end
			end
		end
		if not list[1] then ns.db.nodes[map] = nil end
	end
	for _, char in pairs(ns.db.chars) do
		local caught = char.fish and char.fish.caught or {}
		local from = {}
		for map in pairs(caught) do from[#from + 1] = map end
		for _, map in ipairs(from) do
			local to = ns.ZoneOf(map)
			if to ~= map then
				local into = caught[to] or {}
				caught[to] = into
				for item, entry in pairs(caught[map]) do
					local sum = into[item] or { n = 0, last = 0 }
					into[item] = sum
					sum.n, sum.last = sum.n + entry.n, math.max(sum.last or 0, entry.last or 0)
				end
				caught[map] = nil
			end
		end
	end
end

ns.On("PLAYER_LOGIN", ns.Guard("nodes", function()
	moveToZones()
	local canvas = WorldMapFrame:GetCanvas()
	layer = CreateFrame("Frame", nil, canvas)
	layer:SetAllPoints(canvas)
	layer:SetFrameLevel(LEVEL)
	layer:SetScript("OnUpdate", watch)
end))

---------------------------------------------------------------------------------------------
-- A zone's map in Retinue's window, put together from the game's own pictures

local HEAD = 26   -- room above the map

-- Draws one picture that may be cut into several tiles. The last tile in each direction is only
-- partly used: its file is padded to a power of two.
local function drawTiles(art, files, tile, width, height, left, top, level, padded)
	local across = math.ceil(width / tile.tileWidth)
	for i, file in ipairs(files) do
		local column, row = (i - 1) % across, math.floor((i - 1) / across)
		local w, h, right, bottom = tile.tileWidth, tile.tileHeight, 1, 1
		if padded then
			w, h = math.min(w, width - column * w), math.min(h, height - row * h)
			if w <= 0 or h <= 0 then return end
			local function size(used, whole)
				if used == whole then return whole end
				local n = 16
				while n < used do n = n * 2 end
				return n
			end
			right, bottom = w / size(w, tile.tileWidth), h / size(h, tile.tileHeight)
		end
		art.used = art.used + 1
		local texture = art.tiles[art.used] or art:CreateTexture(nil, "BACKGROUND")
		art.tiles[art.used] = texture
		texture:SetDrawLayer("BACKGROUND", level)
		texture:SetTexture(file)
		texture:SetTexCoord(0, right, 0, bottom)
		texture:SetSize(w, h)
		texture:ClearAllPoints()
		texture:SetPoint("TOPLEFT", left + column * tile.tileWidth, -(top + row * tile.tileHeight))
		texture:Show()
	end
end

-- Draws a map's picture into art, at the map's own size. Returns its base layer, or nothing if
-- the game has no picture of it.
local function drawMapArt(art, map)
	art.used = 0
	local layers = C_Map.GetMapArtLayers(map)
	local base = layers and layers[1]
	local files = base and C_Map.GetMapArtLayerTextures(map, 1)
	if files then
		art:SetSize(base.layerWidth, base.layerHeight)
		drawTiles(art, files, base, base.layerWidth, base.layerHeight, 0, 0, 0)
		-- The base is blank parchment. What this character has explored is drawn over it.
		for _, part in ipairs(C_MapExplorationInfo.GetExploredMapTextures(map) or {}) do
			if not part.isShownByMouseOver then
				drawTiles(art, part.fileDataIDs, base, part.textureWidth, part.textureHeight, part.offsetX, part.offsetY, part.isDrawOnTopLayer and 2 or 1, true)
			end
		end
	end
	for i = art.used + 1, #art.tiles do art.tiles[i]:Hide() end
	return files and base
end

---------------------------------------------------------------------------------------------
-- One map for each continent, with every place on it. Scroll to zoom, drag to move. Zoomed in,
-- the zone in the middle is drawn from its own, sharper picture, as the game's map does.

local MAX_ZOOM, DETAIL, STEP = 8, 2.5, 1.25   -- how far in, from where zones are sharp, each scroll
local atlasCache = {}

-- The continent a map is on, if its places line up with the continent's map. Otherwise the map itself.
local function atlasFor(map)
	if atlasCache[map] then return atlasCache[map] end
	local found, at = map, map
	for _ = 1, 8 do
		local info = C_Map.GetMapInfo(at)
		if not info then break end
		if info.mapType == Enum.UIMapType.Continent then found = at break end
		at = info.parentMapID
		if not at or at == 0 then break end
	end
	if found ~= map and not ns.MapTranslate(map, 0.5, 0.5, found) then found = map end
	atlasCache[map] = found
	return found
end

local function atlasNodes(atlas)
	local list, count = {}, { herb = 0, ore = 0, fish = 0 }
	for map, nodes in pairs(ns.db.nodes) do
		if atlasFor(map) == atlas then
			for _, node in ipairs(nodes) do
				local x, y = node.x, node.y
				if map ~= atlas then x, y = ns.MapTranslate(map, node.x, node.y, atlas) end
				if x then
					list[#list + 1] = { node = node, map = map, x = x, y = y }
					count[node.kind] = count[node.kind] + 1
				end
			end
		end
	end
	return list, count
end

-- The zone of the continent under a spot on it.
local function zoneAt(atlas, x, y)
	local info = C_Map.GetMapInfoAtPosition(atlas, x, y)
	local map = info and info.mapID
	for _ = 1, 8 do
		local up = map and C_Map.GetMapInfo(map)
		if not up or up.parentMapID == atlas or map == atlas then break end
		map = up.parentMapID
	end
	if map ~= atlas then return map end
end

local function sharpen(canvas)
	local overlay, view = canvas.overlay, canvas.view
	local zone
	if canvas.scale / canvas.fit >= DETAIL then
		local cx = (view:GetWidth() / 2 - canvas.px) / canvas.scale / canvas.baseW
		local cy = (view:GetHeight() / 2 - canvas.py) / canvas.scale / canvas.baseH
		zone = zoneAt(canvas.atlas, cx, cy)
	end
	if zone == overlay.map then return end
	overlay.map = zone
	local minX, maxX, minY, maxY
	if zone then minX, maxX, minY, maxY = C_Map.GetMapRectOnMap(zone, canvas.atlas) end
	local base = minX and drawMapArt(overlay.art, zone)
	if not base then return overlay:Hide() end
	local width = (maxX - minX) * canvas.baseW
	overlay:ClearAllPoints()
	overlay:SetPoint("TOPLEFT", canvas.board, "TOPLEFT", minX * canvas.baseW, -minY * canvas.baseH)
	overlay:SetSize(width, (maxY - minY) * canvas.baseH)
	overlay.art:SetScale(width / base.layerWidth)
	overlay:Show()
end

-- Puts the board where the zoom and position say, keeping it on screen.
local function layout(canvas)
	local s, view = canvas.scale, canvas.view
	local function keep(offset, size, room)
		if size <= room then return (room - size) / 2 end
		return math.min(0, math.max(room - size, offset))
	end
	canvas.px = keep(canvas.px, canvas.baseW * s, view:GetWidth())
	canvas.py = keep(canvas.py, canvas.baseH * s, view:GetHeight())
	canvas.board:SetScale(s)
	canvas.board:ClearAllPoints()
	canvas.board:SetPoint("TOPLEFT", view, "TOPLEFT", canvas.px / s, -canvas.py / s)
	for _, icon in ipairs(pageIcons) do
		if icon:IsShown() then
			icon:SetScale(1 / s)   -- the same size at every zoom
			icon:ClearAllPoints()
			icon:SetPoint("CENTER", canvas.pins, "TOPLEFT", icon.at.x * canvas.baseW * s, -icon.at.y * canvas.baseH * s)
		end
	end
	sharpen(canvas)
end

-- Zooms by steps around a point in the view, which stays where it is.
local function zoomAt(canvas, x, y, steps)
	local old = canvas.scale
	local new = math.max(canvas.fit, math.min(canvas.fit * MAX_ZOOM, old * STEP ^ steps))
	canvas.px = x - (x - canvas.px) / old * new
	canvas.py = y - (y - canvas.py) / old * new
	canvas.scale = new
	layout(canvas)
end

local function cursor(canvas)
	local x, y = GetCursorPosition()
	local scale = canvas.view:GetEffectiveScale()
	return x / scale, y / scale
end

local function prepare(canvas)
	local ui = ns.ui
	canvas:SetScript("OnHide", function() canvas.opened = nil end)   -- afresh next time: more may be explored
	canvas.view = CreateFrame("Frame", nil, canvas)
	canvas.view:SetPoint("TOPLEFT", 0, -HEAD)
	canvas.view:SetSize(canvas:GetWidth(), canvas:GetHeight() - HEAD)
	canvas.view:SetClipsChildren(true)
	ui.fill(canvas.view, ui.INK):SetAllPoints()
	canvas.board = CreateFrame("Frame", nil, canvas.view)
	canvas.art = CreateFrame("Frame", nil, canvas.board)
	canvas.art:SetPoint("TOPLEFT")
	canvas.art.tiles = {}
	canvas.overlay = CreateFrame("Frame", nil, canvas.board)
	canvas.overlay:SetFrameLevel(canvas.art:GetFrameLevel() + 2)
	canvas.overlay:SetClipsChildren(true)
	canvas.overlay.art = CreateFrame("Frame", nil, canvas.overlay)
	canvas.overlay.art:SetPoint("TOPLEFT")
	canvas.overlay.art.tiles = {}
	canvas.overlay:Hide()
	canvas.pins = CreateFrame("Frame", nil, canvas.board)
	canvas.pins:SetAllPoints()
	canvas.pins:SetFrameLevel(canvas.art:GetFrameLevel() + 5)
	canvas.top = canvas.pins

	-- Scroll to zoom, drag to move.
	local view = canvas.view
	view:EnableMouse(true)
	view:EnableMouseWheel(true)
	view:SetScript("OnMouseWheel", function(self, delta)
		local x, y = cursor(canvas)
		zoomAt(canvas, x - (self:GetLeft() or 0), (self:GetTop() or 0) - y, delta)
	end)
	view:SetScript("OnMouseDown", function(_, button)
		if button ~= "LeftButton" then return end
		local x, y = cursor(canvas)
		canvas.drag = { x = x, y = y, px = canvas.px, py = canvas.py }
	end)
	view:SetScript("OnMouseUp", function() canvas.drag = nil end)
	view:SetScript("OnUpdate", function()
		local drag = canvas.drag
		if not drag then return end
		if not IsMouseButtonDown("LeftButton") then canvas.drag = nil return end
		local x, y = cursor(canvas)
		canvas.px, canvas.py = drag.px + x - drag.x, drag.py - (y - drag.y)
		layout(canvas)
	end)
	canvas.zoomAt = function(x, y, steps) zoomAt(canvas, x, y, steps) end

	local function zoomButton(text, steps, right)
		local button = ui.textButton(canvas, 28, "CENTER", function()
			zoomAt(canvas, view:GetWidth() / 2, view:GetHeight() / 2, steps)
		end)
		button.text:SetText(text)
		button:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", right, 8)
		button:SetFrameLevel(canvas.pins:GetFrameLevel() + 5)
		return button
	end
	canvas.zoomIn, canvas.zoomOut = zoomButton("+", 2, -42), zoomButton("-", -2, -10)

	canvas.info = ui.label(canvas)
	canvas.info:SetPoint("TOPLEFT", 10, -4)
	canvas.info:SetWidth(620)
	canvas.note = ui.label(canvas, "GameFontDisable", "CENTER")
	canvas.note:SetPoint("BOTTOM", 0, 20)
	canvas.note:SetWidth(500)
	canvas.note:SetText("The game has no picture of this map.")
	canvas.forget = ui.textButton(canvas, 220, "RIGHT", function()
		local map, nodes = canvas.opened, ns.db.nodes[canvas.opened] or {}
		ns.Dialog("Forget " .. ns.MapName(map), ("Type FORGET to delete the %d places recorded in %s."):format(#nodes, ns.MapName(map)), "", function(text)
			if strtrim(text):upper() ~= "FORGET" then return ns.Print("Nothing was deleted.") end
			ns.db.nodes[map] = nil
			ns.Touch()
		end)
	end)
	canvas.forget:SetPoint("TOPRIGHT", -10, 2)
end

-- Opens the continent's map on this zone.
local function open(canvas, map)
	local atlas = atlasFor(map)
	canvas.opened, canvas.atlas = map, atlas
	canvas.overlay.map = nil
	canvas.overlay:Hide()
	local base = drawMapArt(canvas.art, atlas)
	canvas.note:SetShown(not base)
	canvas.baseW, canvas.baseH = base and base.layerWidth or 1002, base and base.layerHeight or 668
	local view = canvas.view
	local vw, vh = view:GetWidth(), view:GetHeight()
	canvas.board:SetSize(canvas.baseW, canvas.baseH)
	canvas.fit = math.min(vw / canvas.baseW, vh / canvas.baseH)
	-- Zoomed so the zone fills the view, with its middle in the middle.
	local minX, maxX, minY, maxY = 0, 1, 0, 1
	if map ~= atlas then
		local a, b, c, d = C_Map.GetMapRectOnMap(map, atlas)
		if a and b > a and d > c then minX, maxX, minY, maxY = a, b, c, d end
	end
	local scale = math.min(vw / ((maxX - minX) * canvas.baseW), vh / ((maxY - minY) * canvas.baseH))
	canvas.scale = math.max(canvas.fit, math.min(canvas.fit * MAX_ZOOM, scale))
	canvas.px = vw / 2 - (minX + maxX) / 2 * canvas.baseW * canvas.scale
	canvas.py = vh / 2 - (minY + maxY) / 2 * canvas.baseH * canvas.scale
end

function ns.DrawNodeMap(canvas, map)
	if not canvas.view then prepare(canvas) end
	if canvas.opened ~= map then open(canvas, map) end
	local list, count = atlasNodes(canvas.atlas)
	for i, place in ipairs(list) do
		local icon = pageIcons[i]
		if not icon then
			icon = newIcon(canvas.pins)
			icon:SetMouseClickEnabled(true)
			icon:SetScript("OnMouseUp", function(self)
				ns.GoTo({ map = self.map, x = self.node.x, y = self.node.y, title = self.node.name })
			end)
			pageIcons[i] = icon
		end
		icon.map, icon.at = place.map, place
		dress(icon, place.node)
	end
	for i = #list + 1, #pageIcons do pageIcons[i]:Hide() end
	layout(canvas)
	canvas.forget:SetShown(ns.db.nodes[map] ~= nil)
	canvas.forget.text:SetText(("|cff7f909bForget %s...|r"):format(ns.MapName(map)))
	canvas.info:SetText(("|cff33b34cHerbs|r %d     |cffe68026Ore|r %d     |cff4d99f2Fishing|r %d     |cff7f909bScroll to zoom, drag to move, click a place to point the arrow at it|r"):format(count.herb, count.ore, count.fish))
end
