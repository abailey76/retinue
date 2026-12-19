-- Trees: draws a character's talents the way the game lays them out, with the import code below.
-- It only looks. Nothing here can change a talent.
local _, ns = ...
local ui = ns.ui

local ICON, TOP, BOTTOM, GAP = 28, 46, 44, 34   -- icon size, room above and below the trees, and between them
local GOLD = { 0.95, 0.76, 0.2 }
local WHITE, CIRCLE = "Interface\\Buttons\\WHITE8X8", "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local UNKNOWN = 134400   -- the question mark

local pools, lines = { square = {}, round = {} }, {}   -- reused each time, because frames can't be deleted
local used = {}

local function nameOf(entry)
	return entry.name or entry.spell and C_Spell.GetSpellName(entry.spell) or "Unknown talent"
end

---------------------------------------------------------------------------------------------
-- Tooltips

-- The game's own description at that rank. If it won't give one, the spell's.
local function describe(tip, entry, rank)
	local data = C_TooltipInfo.GetTraitEntry(entry.id, rank)
	if data and data.lines and data.lines[1] then
		tip:AppendInfo("GetTraitEntry", entry.id, rank)
	elseif entry.spell then
		tip:AppendInfo("GetSpellByID", entry.spell)
	end
end

local function showTip(button)
	local node, rank, chosen = button.node, button.rank, button.chosen
	local tip = GameTooltip
	tip:SetOwner(button, "ANCHOR_RIGHT")
	if node.kind == "choice" then
		for _, entry in ipairs(node.e) do
			if not chosen or entry.id == chosen then
				tip:AddLine(nameOf(entry))
				describe(tip, entry, math.max(rank, 1))
			end
		end
		for _, entry in ipairs(node.e) do
			if chosen and entry.id ~= chosen then tip:AddLine("Instead of " .. nameOf(entry), 0.5, 0.56, 0.61) end
		end
		if not chosen then tip:AddLine("A choice of these. None taken.", 0.5, 0.56, 0.61) end
	else
		tip:AddLine(nameOf(node.e[1]))
		tip:AddLine(rank > 0 and ("Rank %d of %d"):format(rank, node.max) or "Not taken", 0.5, 0.56, 0.61)
		local left = rank
		for i, entry in ipairs(node.e) do   -- a talent in tiers has an entry for each
			local most = entry.max or 1
			local here = math.min(left, most)
			left = left - here
			if node.e[2] then tip:AddLine(("Tier %d: %d of %d"):format(i, here, most), 1, 1, 1) end
			-- Gear can add ranks beyond the most you can buy.
			describe(tip, entry, math.max(node.e[2] and here or rank, 1))
		end
	end
	tip:Show()
end

---------------------------------------------------------------------------------------------
-- Drawing

local function createButton(canvas, shape)
	local button = CreateFrame("Frame", nil, canvas)
	button:SetSize(ICON, ICON)
	button:EnableMouse(true)
	local function picture(layer, inset)
		local texture = button:CreateTexture(nil, layer)
		texture:SetPoint("TOPLEFT", inset, -inset)
		texture:SetPoint("BOTTOMRIGHT", -inset, inset)
		if shape == "round" then texture:SetMask(CIRCLE) end
		return texture
	end
	button.border = picture("BACKGROUND", 0)
	button.border:SetTexture(WHITE)
	button.icon = picture("ARTWORK", 2)
	if shape ~= "round" then button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end   -- the game refuses to crop a masked picture
	button.other = button:CreateTexture(nil, "OVERLAY")   -- the right half, for a choice not made
	button.other:SetPoint("TOPLEFT", button, "TOP", 0, -2)
	button.other:SetPoint("BOTTOMRIGHT", -2, 2)
	button.other:SetTexCoord(0.5, 0.92, 0.08, 0.92)
	button.ranks = CreateFrame("Frame", nil, button)   -- in front of the icon
	button.ranks:SetSize(20, 11)
	button.ranks:SetPoint("CENTER", button, "BOTTOM", 0, 0)
	ui.fill(button.ranks, ui.INK):SetAllPoints()
	button.ranks.text = ui.label(button.ranks, "GameFontHighlightSmall", "CENTER")
	button.ranks.text:SetAllPoints()
	button:SetScript("OnEnter", showTip)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return button
end

local function take(pool, create)
	used[pool] = (used[pool] or 0) + 1
	pool[used[pool]] = pool[used[pool]] or create()
	local thing = pool[used[pool]]
	thing:Show()
	return thing
end

local function drawNode(canvas, node, rank, chosen)
	local shape = node.round and node.kind ~= "choice" and "round" or "square"
	local button = take(pools[shape], function() return createButton(canvas, shape) end)
	button.node, button.rank, button.chosen = node, rank, chosen
	local taken, entry = rank > 0, node.e[1]
	for _, e in ipairs(node.e) do
		if e.id == chosen then entry = e end
	end
	local halves = node.kind == "choice" and not chosen and node.e[2]
	button.icon:SetTexture(entry.icon or UNKNOWN)
	button.other:SetShown(halves and true or false)
	if halves then button.other:SetTexture(halves.icon or UNKNOWN) end
	for _, picture in ipairs({ button.icon, button.other }) do
		picture:SetDesaturated(not taken)
		picture:SetVertexColor(taken and 1 or 0.45, taken and 1 or 0.45, taken and 1 or 0.45)
	end
	local color = taken and GOLD or ui.INK_RAISED
	button.border:SetVertexColor(color[1], color[2], color[3])
	button.ranks:SetShown(taken and node.max > 1)
	button.ranks.text:SetText(rank .. "/" .. node.max)
	return button
end

-- Class on the left, hero in the middle and spec on the right, as in the game.
local function split(tree, build)
	local groups = { { nodes = {} }, { nodes = {} }, { nodes = {} } }
	local loose, sum = {}, { 0, 0 }
	for id, node in pairs(tree.nodes) do
		if node.e[1] then
			if node.sub then
				if node.sub == build.heroID then groups[2].nodes[id] = node end
			elseif node.side == 1 or node.side == 2 then
				groups[node.side == 1 and 1 or 3].nodes[id] = node
				sum[node.side] = sum[node.side] + node.x
			else
				loose[id] = node
			end
		end
	end
	local function count(group) local n = 0 for _ in pairs(group.nodes) do n = n + 1 end return n end
	local classCount, specCount = count(groups[1]), count(groups[3])
	local middle
	if classCount > 0 and specCount > 0 then
		middle = (sum[1] / classCount + sum[2] / specCount) / 2
	else
		local low, high = math.huge, -math.huge
		for _, node in pairs(tree.nodes) do
			if not node.sub then low, high = math.min(low, node.x), math.max(high, node.x) end
		end
		middle = (low + high) / 2
	end
	for id, node in pairs(loose) do groups[node.x < middle and 1 or 3].nodes[id] = node end   -- free ones have no cost to go by
	for _, group in ipairs(groups) do
		local left, right, top, bottom = math.huge, -math.huge, math.huge, -math.huge
		for _, node in pairs(group.nodes) do
			left, right, top, bottom = math.min(left, node.x), math.max(right, node.x), math.min(top, node.y), math.max(bottom, node.y)
		end
		if left > right then left, right, top, bottom = 0, 0, 0, 0 end
		group.left, group.width, group.top, group.height = left, right - left, top, bottom - top
	end
	return groups
end

local function drawTree(canvas, tree, build)
	local groups, across, tall = split(tree, build), 0, 1
	-- Class and spec share a top edge in the game, so they keep their rows level here too.
	local top = math.min(groups[1].top, groups[3].top)
	for _, i in ipairs({ 1, 3 }) do
		groups[i].height = groups[i].height + groups[i].top - top
		groups[i].top = top
	end
	for _, group in ipairs(groups) do
		across, tall = across + group.width, math.max(tall, group.height)
	end
	local room, deep = canvas:GetWidth() - 3 * ICON - 2 * GAP - 20, canvas:GetHeight() - TOP - BOTTOM - ICON - 8
	local sx, sy = math.min(room / math.max(across, 1), 0.1), math.min(deep / tall, 0.1)   -- the game's own size is 0.1
	local x = (canvas:GetWidth() - across * sx - 3 * ICON - 2 * GAP) / 2
	local placed = {}
	for i, group in ipairs(groups) do
		local y = TOP + (i == 2 and (deep - group.height * sy) / 2 or 0)
		for id, node in pairs(group.nodes) do
			local button = drawNode(canvas, node, build.picks[id] or 0, (build.chosen or {})[id])
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", canvas, "TOPLEFT", x + (node.x - group.left) * sx, -(y + (node.y - group.top) * sy))
			placed[id] = button
		end
		local caption = canvas.captions[i]
		caption:ClearAllPoints()
		caption:SetPoint("BOTTOM", canvas, "TOPLEFT", x + (group.width * sx + ICON) / 2, -(y - 8))
		caption:SetText(next(group.nodes) and ({ "Class", build.hero or "Hero", build.specName })[i] or "")
		x = x + group.width * sx + ICON + GAP
	end
	for id, from in pairs(placed) do
		for _, target in pairs(from.node.to) do
			local to = placed[target]
			if to then
				local line = take(lines, function() return canvas:CreateLine(nil, "BACKGROUND") end)
				local both = from.rank > 0 and to.rank > 0
				local color = both and GOLD or ui.INK_RAISED
				line:SetColorTexture(color[1], color[2], color[3], both and 0.8 or 1)
				line:SetThickness(2)
				line:SetStartPoint("CENTER", from, 0, 0)
				line:SetEndPoint("CENTER", to, 0, 0)
			end
		end
	end
end

local function prepare(canvas)
	canvas.info = ui.label(canvas)
	canvas.info:SetPoint("TOPLEFT", 10, 0)
	canvas.info:SetPoint("TOPRIGHT", -10, 0)
	canvas.captions = {}
	for i = 1, 3 do
		canvas.captions[i] = ui.label(canvas, "GameFontNormal", "CENTER")
		canvas.captions[i]:SetWidth(150)
	end
	canvas.note = ui.label(canvas, "GameFontDisable", "CENTER")
	canvas.note:SetPoint("CENTER")
	canvas.note:SetWidth(500)
	local name = ui.label(canvas)
	name:SetPoint("BOTTOMLEFT", 10, 6)
	name:SetText("|cff9fb0baImport code|r")
	local code = CreateFrame("EditBox", nil, canvas)
	code:SetPoint("BOTTOMLEFT", 84, 0)
	code:SetPoint("BOTTOMRIGHT", -180, 0)
	code:SetHeight(24)
	code:SetAutoFocus(false)
	code:SetMaxLetters(0)
	code:SetFontObject("GameFontHighlightSmall")
	code:SetTextInsets(8, 8, 0, 0)
	ui.fill(code, ui.INK):SetAllPoints()
	local function selectAll() code:HighlightText() end
	code:SetScript("OnEditFocusGained", selectAll)
	code:SetScript("OnMouseUp", selectAll)
	code:SetScript("OnEditFocusLost", function() code:HighlightText(0, 0) end)
	code:SetScript("OnEscapePressed", function() code:ClearFocus() end)
	code:SetScript("OnTextChanged", function(_, typed)   -- it's for copying, so typing doesn't change it
		if typed then
			code:SetText(canvas.build.code)
			selectAll()
		end
	end)
	canvas.code = code
	canvas.help = ui.label(canvas, nil, "RIGHT")
	canvas.help:SetPoint("BOTTOMRIGHT", -10, 6)
	canvas.help:SetWidth(165)
	canvas.help:SetText("|cff7f909bClick it, then Ctrl+C (Cmd+C)|r")
end

function ns.DrawTree(canvas, char)
	local build = char.build
	if not canvas.info then prepare(canvas) end
	for _, pool in ipairs({ pools.square, pools.round, lines }) do
		used[pool] = 0
		for _, thing in ipairs(pool) do thing:Hide() end
	end
	for _, caption in ipairs(canvas.captions) do caption:SetText("") end
	canvas.note:SetText("")
	if not build then   -- it can go while the page is open, for a moment after changing spec
		canvas.info:SetText("")
		canvas.build = { code = "" }
		canvas.code:SetText("")
		return
	end

	local about = {}
	if build.name then about[#about + 1] = "|cff9fb0baLoadout|r " .. build.name end
	local pvp = {}
	for _, id in pairs(build.pvp or {}) do
		local talent = C_SpecializationInfo.GetPvpTalentInfo(id)
		if talent then pvp[#pvp + 1] = talent.name end
	end
	if pvp[1] then about[#about + 1] = "|cff9fb0baPvP talents|r " .. table.concat(pvp, ", ") end
	if build.patch and build.patch ~= select(4, GetBuildInfo()) then
		about[#about + 1] = "|cffffd100Recorded in an older patch, so the game may not accept the code|r"
	end
	canvas.info:SetText(table.concat(about, "     "))
	if not canvas.build or canvas.build.code ~= build.code or canvas.code:GetText() ~= build.code then
		canvas.build = build
		canvas.code:SetText(build.code)
		canvas.code:SetCursorPosition(0)
	end

	local tree = build.picks and build.spec and ns.db.trees[build.spec]
	if tree and next(tree.nodes) then
		drawTree(canvas, tree, build)
	else
		canvas.note:SetText("Log in to this character once to record its talent tree.")
	end
end
