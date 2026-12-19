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
	local map = C_Map.GetBestMapForUnit("player")
	local spot = map and C_Map.GetPlayerMapPosition(map, "player")
	if not spot or ns.IsSecret(spot.x) then return false end
	local node = { map = map, x = spot.x, y = spot.y }
	local nodes = ns.db.nodes[map] or {}
	ns.db.nodes[map] = nodes
	for _, other in ipairs(nodes) do
		if other.kind == kind and ns.SamePlace({ map = map, x = other.x, y = other.y }, node) then
			other.name, other.item, other.count, other.last = name, item, other.count + 1, GetServerTime()
			ns.Touch()
			return true
		end
	end
	nodes[#nodes + 1] = { x = spot.x, y = spot.y, kind = kind, name = name, item = item, count = 1, last = GetServerTime() }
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

local function draw(map, scale)
	local wanted, used = ns.options.mapNodes, 0
	local canvas = WorldMapFrame:GetCanvas()
	local width, height = canvas:GetWidth(), canvas:GetHeight()
	for _, node in ipairs(wanted ~= "off" and ns.db.nodes[map] or {}) do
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

ns.On("PLAYER_LOGIN", ns.Guard("nodes", function()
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

local function drawArt(canvas, map)
	local art = canvas.art
	art.used = 0
	local layers = C_Map.GetMapArtLayers(map)
	local base = layers and layers[1]
	local files = base and C_Map.GetMapArtLayerTextures(map, 1)
	canvas.note:SetShown(not files)
	if files then
		local scale = math.min(canvas:GetWidth() / base.layerWidth, (canvas:GetHeight() - HEAD) / base.layerHeight)
		canvas.view:SetSize(base.layerWidth * scale, base.layerHeight * scale)
		art:SetSize(base.layerWidth, base.layerHeight)
		art:SetScale(scale)
		drawTiles(art, files, base, base.layerWidth, base.layerHeight, 0, 0, 0)
		-- The base is blank parchment. What this character has explored is drawn over it.
		for _, part in ipairs(C_MapExplorationInfo.GetExploredMapTextures(map) or {}) do
			if not part.isShownByMouseOver then
				drawTiles(art, part.fileDataIDs, base, part.textureWidth, part.textureHeight, part.offsetX, part.offsetY, part.isDrawOnTopLayer and 2 or 1, true)
			end
		end
	else
		canvas.view:SetSize((canvas:GetHeight() - HEAD) * 1.5, canvas:GetHeight() - HEAD)
	end
	for i = art.used + 1, #art.tiles do art.tiles[i]:Hide() end
end

local function prepare(canvas)
	local ui = ns.ui
	canvas:SetScript("OnHide", function() canvas.map = nil end)   -- draw it afresh next time: more may be explored
	canvas.view = CreateFrame("Frame", nil, canvas)
	canvas.view:SetPoint("TOP", 0, -HEAD)
	canvas.view:SetClipsChildren(true)   -- the last tiles run past the edge of the map
	ui.fill(canvas.view, ui.INK):SetAllPoints()
	canvas.art = CreateFrame("Frame", nil, canvas.view)
	canvas.art:SetPoint("TOPLEFT")
	canvas.art.tiles = {}
	canvas.top = CreateFrame("Frame", nil, canvas.view)
	canvas.top:SetAllPoints()
	canvas.top:SetFrameLevel(canvas.art:GetFrameLevel() + 5)
	canvas.info = ui.label(canvas)
	canvas.info:SetPoint("TOPLEFT", 10, -4)
	canvas.info:SetWidth(620)
	canvas.note = ui.label(canvas, "GameFontDisable", "CENTER")
	canvas.note:SetPoint("BOTTOM", 0, 20)
	canvas.note:SetWidth(500)
	canvas.note:SetText("The game has no picture of this map.")
	canvas.forget = ui.textButton(canvas, 130, "RIGHT", function()
		local map, nodes = canvas.map, ns.db.nodes[canvas.map] or {}
		ns.Dialog("Forget " .. ns.MapName(map), ("Type FORGET to delete the %d places recorded here."):format(#nodes), "", function(text)
			if strtrim(text):upper() ~= "FORGET" then return ns.Print("Nothing was deleted.") end
			ns.db.nodes[map] = nil
			ns.Touch()
		end)
	end)
	canvas.forget:SetPoint("TOPRIGHT", -10, 2)
	canvas.forget.text:SetText("|cff7f909bForget this zone...|r")
end

function ns.DrawNodeMap(canvas, map)
	if not canvas.view then prepare(canvas) end
	if canvas.map ~= map then
		canvas.map = map
		drawArt(canvas, map)
	end
	local nodes, count = ns.db.nodes[map] or {}, { herb = 0, ore = 0, fish = 0 }
	local width, height = canvas.view:GetWidth(), canvas.view:GetHeight()
	for i, node in ipairs(nodes) do
		count[node.kind] = count[node.kind] + 1
		local icon = pageIcons[i]
		if not icon then
			icon = newIcon(canvas.top)
			icon:SetMouseClickEnabled(true)
			icon:SetScript("OnMouseUp", function(self)
				ns.GoTo({ map = self.map, x = self.node.x, y = self.node.y, title = self.node.name })
			end)
			pageIcons[i] = icon
		end
		icon.map = map
		icon:ClearAllPoints()
		icon:SetPoint("CENTER", canvas.top, "TOPLEFT", node.x * width, -node.y * height)
		dress(icon, node)
	end
	for i = #nodes + 1, #pageIcons do pageIcons[i]:Hide() end
	canvas.forget:SetShown(nodes[1] ~= nil)
	canvas.info:SetText(("|cff33b34cHerbs|r %d     |cffe68026Ore|r %d     |cff4d99f2Fishing|r %d     |cff7f909bPoint at one for details, or click it to point the arrow at it|r"):format(count.herb, count.ore, count.fish))
end
