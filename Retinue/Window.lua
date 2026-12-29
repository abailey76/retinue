-- Window: one frame that can draw any view. It knows about rows and columns, not about WoW data.
local _, ns = ...

local WIDTH, HEIGHT, SIDEBAR, ROW = 1040, 600, 150, 26
local PAD = 12

local INK, INK_RAISED, PAGE, STRIPE = { 0.07, 0.10, 0.13 }, { 0.16, 0.23, 0.28 }, { 0.10, 0.14, 0.17 }, { 0.115, 0.16, 0.19 }

local ACCENT = { 0.16, 0.44, 0.75 }   -- the blue Satchel uses for Retail

local window, dialog
local inside   -- what is open in place of the list: { title, kind, draw }
local current, mode, searches = "characters", {}, {}
local sorts = {}   -- "view:mode" -> { column, descending }
local opened = {}  -- "view:mode" -> { all = true or nil, [row key] = open }

local function fill(parent, color, layer)
	local texture = parent:CreateTexture(nil, layer or "BACKGROUND")
	texture:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
	return texture
end

local function label(parent, font, justify)
	local text = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
	text:SetJustifyH(justify or "LEFT")
	text:SetWordWrap(false)
	return text
end

local function textButton(parent, width, justify, onClick)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(width, 22)
	button.text = label(button, "GameFontHighlightSmall", justify)
	button.text:SetPoint("LEFT", 6, 0)
	button.text:SetPoint("RIGHT", -4, 0)
	fill(button, { 1, 1, 1, 0.06 }, "HIGHLIGHT"):SetAllPoints()
	button:SetScript("OnClick", onClick)
	return button
end

ns.ui = { fill = fill, label = label, textButton = textButton, INK = INK, INK_RAISED = INK_RAISED, GREY = { 0.5, 0.56, 0.61 } }

---------------------------------------------------------------------------------------------
-- Rows: view -> filter -> sort

local function active()
	local v = ns.views[current]
	local m = v.modes and v.modes[mode[current] or 1] or {}
	return v, {
		columns = m.columns or v.columns, rows = m.rows or v.rows, footer = m.footer or v.footer, empty = m.empty or v.empty,
		icons = m.icons or (v.icons and not m.rows), closed = m.closed or (not m.rows and v.closed),
		sort = m.sort or v.sort, descending = v.descending, id = current .. ":" .. (mode[current] or 1),
		twoUp = m.twoUp or (v.twoUp and not m.rows),   -- two items to a line
		indentRows = v.indentRows,   -- rows a step further in than the headings above them
	}
end

local buildRows = ns.Cached(function(id)
	local _, page = active()
	local rows = page.rows()
	for _, row in ipairs(rows) do   -- searchable text, without colours and pictures
		rows.expandable = rows.expandable or row.children ~= nil or row.section ~= nil
		local parts = { row.find }
		for _, cell in ipairs(row) do
			parts[#parts + 1] = type(cell) == "table" and (cell.find or cell[1]) or cell
		end
		row.search = table.concat(parts, " "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):lower()
	end
	return rows
end)

local function sortKey(row, column)
	local cell = row[column]
	if type(cell) == "table" then cell = cell[2] end
	if type(cell) == "string" then
		return cell:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower()
	end
	return cell or 0
end

-- Every word must appear somewhere in the row.
function ns.VisibleRows()
	local _, page = active()
	local words, rows = {}, {}
	for word in (searches[current] or ""):lower():gmatch("%S+") do words[#words + 1] = word end
	for _, row in ipairs(buildRows(page.id)) do
		local matches = true
		for _, word in ipairs(words) do matches = matches and row.search:find(word, 1, true) end
		if matches then rows[#rows + 1] = row end
	end
	local sort = sorts[page.id] or { page.sort, page.descending }
	if sort[1] then
		local keys = {}
		for i, row in ipairs(rows) do keys[row] = { (sortKey(row, sort[1])), (sortKey(row, 1)), i } end
		table.sort(rows, function(a, b)
			local x, y = keys[a], keys[b]
			local s, t = a.section, b.section
			if s and t and s[1] ~= t[1] then   -- sections stay together, whatever the sort
				if s[2] ~= t[2] then return s[2] < t[2] end
				return s[1] < t[1]
			end
			local g, h = a.group, b.group   -- and so do the groups inside them
			if g and h and g[1] ~= h[1] then
				if g[2] ~= h[2] then return g[2] < h[2] end
				return g[1] < h[1]
			end
			if x[1] ~= y[1] then
				if sort[2] then return x[1] > y[1] end
				return x[1] < y[1]
			end
			if x[2] ~= y[2] then return x[2] < y[2] end
			return x[3] < y[3]
		end)
	end
	page.expandable = buildRows(page.id).expandable
	return rows, page, sort
end

---------------------------------------------------------------------------------------------
-- Opening and closing
--
-- A row with children opens to show them underneath, and they can have children of their own.
-- Section headings open and close the same way, and so do the groups some sections are split into.

local function isOpen(state, key, default)
	if state[key] ~= nil then return state[key] end
	return state.all or default or false
end

-- The lines to draw: headings, rows, and whatever is open beneath them.
function ns.VisibleLines()
	local rows, page, sort = ns.VisibleRows()
	local state, searching = opened[page.id] or {}, (searches[current] or "") ~= ""
	local lines, heading, headingOpen, count, headings, size = {}, nil, true, 0, 0, {}
	local function tally(name) size[name] = (size[name] or 0) + 1 end
	for _, row in ipairs(rows) do
		if row.section then tally(row.section[1]) end
		if row.group then tally(row.section[1] .. "#" .. row.group[1]) end
	end
	local group, groupOpen = nil, true
	local waiting   -- on a page of two columns, the line still waiting for its right-hand item

	local function add(row, depth, path, striped)
		local key = row.children and path .. "/" .. tostring(row.key)
		local open = key and isOpen(state, key)
		if row.long and state[key] == nil then open = false end   -- Expand all skips long lists
		lines[#lines + 1] = { row = row, page = page, depth = depth, key = key or nil, open = open, striped = striped }
		if open then
			for _, child in ipairs(row.children()) do add(child, depth + 1, key, false) end
		end
	end

	for _, row in ipairs(rows) do
		if row.section and row.section[1] ~= heading then
			heading, count, headings, group, groupOpen = row.section[1], 0, headings + 1, nil, true
			local key = "#" .. heading
			-- A search looks inside closed sections, so it opens them.
			headingOpen = searching or isOpen(state, key, not page.closed or (page.closed == "rest" and headings == 1))
			lines[#lines + 1] = { heading = ("%s  |cff7f909b%d|r"):format(heading, size[heading]), page = page, depth = 0, key = key, open = headingOpen }
			waiting = nil
		end
		if headingOpen and row.group and row.group[1] ~= group then
			group = row.group[1]
			local name = heading .. "#" .. group
			groupOpen = searching or isOpen(state, "#" .. name, not page.closed or page.closed == "rest")   -- open once its section is
			lines[#lines + 1] = { heading = ("%s  |cff7f909b%d|r"):format(group, size[name]), page = page, depth = 1, key = "#" .. name, open = groupOpen }
			waiting = nil
		end
		if headingOpen and groupOpen then
			if page.twoUp and not row.children and waiting then   -- two items to a line, left to right
				waiting.partner, waiting = row, nil
			else
				count = count + 1
				add(row, (row.group and 1 or 0) + (page.indentRows or 0), "", count % 2 == 0)
				if page.twoUp and not row.children then
					waiting = lines[#lines]
					waiting.twin = true
				end
			end
		end
	end
	return lines, page, sort, #rows
end

---------------------------------------------------------------------------------------------
-- Drawing

local function layoutColumns(columns)
	local widths, fixed = {}, 0
	for _, column in ipairs(columns) do fixed = fixed + column[2] end
	for i, column in ipairs(columns) do
		widths[i] = column[2] > 0 and column[2] or WIDTH - SIDEBAR - PAD * 2 - 24 - fixed
	end
	return widths
end

local ARROW, ICON, STEP, LABEL = 18, 24, 20, 190   -- widths: arrow, icon, each level of depth, detail label
local PAIR_LABEL = 100                             -- each label in a row of two
local TWIN_COUNT, TWIN_KIND = 60, 110             -- in two columns of items: the count and the type


local function indentOf(page, depth)
	return 10 + (page.expandable and ARROW or 0) + (page.icons and ICON or 0) + depth * STEP
end

-- Where each half of a two-column line starts, and how wide the name is in each.
local function twinGeometry(page, depth)
	local indent = indentOf(page, depth)
	local half = (WIDTH - SIDEBAR - PAD * 2 - 24 - indent) / 2
	return indent, half, half - TWIN_COUNT - TWIN_KIND - 10
end

local function placeCells(parent, cells, page, depth, isDetail, isPair, isTwin)
	local indent = indentOf(page, depth)
	for _, cell in ipairs(cells) do cell:ClearAllPoints() end
	if isTwin then   -- two items side by side: name, count and type in each half
		local _, half, nameWidth = twinGeometry(page, depth)
		for side = 0, 1 do
			local name, count, kind, left = cells[side * 3 + 1], cells[side * 3 + 2], cells[side * 3 + 3], indent + side * half
			name:SetPoint("LEFT", parent, "LEFT", left, 0)
			name:SetWidth(nameWidth)
			name:SetJustifyH("LEFT")
			count:SetPoint("LEFT", parent, "LEFT", left + nameWidth + 10, 0)
			count:SetWidth(TWIN_COUNT - 10)
			count:SetJustifyH("RIGHT")
			kind:SetPoint("LEFT", parent, "LEFT", left + nameWidth + TWIN_COUNT + 10, 0)
			kind:SetWidth(TWIN_KIND - 10)
			kind:SetJustifyH("LEFT")
		end
		return
	end
	if isPair then   -- two labels and values side by side, such as two pieces of gear
		local half = (WIDTH - SIDEBAR - PAD * 2 - 24 - indent) / 2
		for side = 0, 1 do
			local name, value, left = cells[side * 2 + 1], cells[side * 2 + 2], indent + side * half
			name:SetPoint("LEFT", parent, "LEFT", left, 0)
			name:SetWidth(PAIR_LABEL - 10)
			value:SetPoint("LEFT", parent, "LEFT", left + PAIR_LABEL, 0)
			value:SetWidth(half - PAIR_LABEL - 10)
			name:SetJustifyH("LEFT")
			value:SetJustifyH("LEFT")
		end
		return
	end
	if isDetail then   -- a label and a value, ignoring the page's columns
		cells[1]:SetPoint("LEFT", parent, "LEFT", indent, 0)
		cells[1]:SetWidth(LABEL - 10)
		cells[2]:SetPoint("LEFT", parent, "LEFT", indent + LABEL, 0)
		cells[2]:SetWidth(WIDTH - SIDEBAR - PAD * 2 - 24 - indent - LABEL - 10)
		cells[1]:SetJustifyH("LEFT")
		cells[2]:SetJustifyH("LEFT")
		return
	end
	local x, gap = 0, 10
	for i, width in ipairs(layoutColumns(page.columns)) do
		local left = i == 1 and indent or gap
		cells[i]:SetPoint("LEFT", parent, "LEFT", x + left, 0)
		cells[i]:SetWidth(width - left - gap)
		cells[i]:SetJustifyH(page.columns[i][3] or "LEFT")
		x = x + width
	end
end

local function linkOf(row)
	if type(row.link) == "function" then return row.link() end
	return row.link
end

local function showTip(button)
	local row = button.row
	if not row or not (row.tip or row.link) then return end
	GameTooltip:SetOwner(button, "ANCHOR_CURSOR_RIGHT", 16, 0)
	local link = linkOf(row)
	if type(link) == "number" then
		GameTooltip:SetItemByID(link)
	elseif link then
		GameTooltip:SetHyperlink(link)
	end
	if row.tip then row.tip(GameTooltip) end
	GameTooltip:Show()
end

local function characterMenu(button, char)
	MenuUtil.CreateContextMenu(button, function(_, root)
		root:CreateTitle(char.name)
		root:CreateButton("Set group...", function()
			ns.Dialog("Group for " .. char.name, "Type a group name, such as Bankers. Leave it empty to remove the group.",
				char.group or "", function(text)
					text = strtrim((text:gsub("[|\n]", "")))
					char.group = text ~= "" and text or nil
					ns.Touch()
				end)
		end)
		root:CreateButton(char.hidden and "Show" or "Hide", function()
			char.hidden = not char.hidden or nil
			ns.Touch()
		end)
		if char ~= ns.me then
			root:CreateButton("Forget this character...", function()
				ns.Dialog("Forget " .. char.name, "This deletes what Retinue has recorded. It comes back the next time you log in to the character. Type FORGET to confirm.",
					"", function(text)
						if strtrim(text):upper() ~= "FORGET" then return ns.Print("Nothing was deleted.") end
						ns.db.chars[char.guid] = nil
						ns.db.waypoints[char.guid] = nil
						ns.Touch()
					end)
			end)
		end
	end)
end

local redraw

local function createRow(button)
	button:SetHeight(ROW)
	button.stripe = fill(button, STRIPE)
	button.stripe:SetAllPoints()
	fill(button, { 1, 1, 1, 0.06 }, "HIGHLIGHT"):SetAllPoints()
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(18, 18)
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.heading = label(button, "GameFontNormal")
	button.heading:SetPoint("LEFT", 10 + ARROW, -1)
	button.arrow = button:CreateTexture(nil, "ARTWORK")
	button.arrow:SetSize(14, 14)
	button.cells = {}
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:SetScript("OnEnter", showTip)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	button:SetScript("OnClick", function(self, which)
		local row, line = self.row or {}, self.line
		if which == "RightButton" then
			if row.char then characterMenu(self, row.char) end
		elseif row.link and IsModifiedClick() then
			local link = linkOf(row)
			link = type(link) == "number" and select(2, C_Item.GetItemInfo(link)) or link
			if type(link) == "string" then HandleModifiedItemClick(link) end
		elseif line.key then
			local id = line.page.id
			opened[id] = opened[id] or {}
			opened[id][line.key] = not line.open
			redraw()
		elseif row.inside then
			inside = row.inside
			GameTooltip:Hide()
			redraw()
		elseif row.click then
			row.click()
		end
	end)
end

local function drawRow(button, data)
	if not button.cells then createRow(button) end
	local row, page, depth = data.row or {}, data.page, data.depth
	button.row, button.line = data.row, data
	button.heading:SetText(data.heading or "")
	button.heading:SetPoint("LEFT", 10 + ARROW + depth * STEP, -1)
	button.stripe:SetShown(data.striped or depth > 0)
	local shade = depth > 0 and INK or STRIPE
	button.stripe:SetColorTexture(shade[1], shade[2], shade[3], 1)

	button.arrow:SetShown(data.key ~= nil)
	if data.key then
		button.arrow:SetTexture(data.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
		button.arrow:SetPoint("LEFT", data.heading and 8 + depth * STEP or depth == 0 and 8 or indentOf(page, depth) - ARROW, 0)
	end
	button.icon:SetShown(row.icon ~= nil)
	if row.icon then
		button.icon:SetTexture(row.icon)
		button.icon:SetPoint("LEFT", 10 + (page.expandable and ARROW or 0) + depth * STEP, 0)
	end
	local twin, partner = data.twin, data.partner
	if twin and not button.icon2 then
		button.icon2 = button:CreateTexture(nil, "ARTWORK")
		button.icon2:SetSize(18, 18)
		button.icon2:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	if button.icon2 then
		button.icon2:SetShown(twin and partner and partner.icon ~= nil or false)
		if twin and partner and partner.icon then
			local indent, half = twinGeometry(page, depth)
			button.icon2:SetTexture(partner.icon)
			button.icon2:ClearAllPoints()
			button.icon2:SetPoint("LEFT", indent + half - ICON, 0)
		end
	end

	local count = twin and 6 or row.detail and 2 or row.pair and 4 or #page.columns
	for i = #button.cells + 1, math.max(twin and 6 or row.pair and 4 or 2, #page.columns) do
		button.cells[i] = label(button)
		button.layout = nil
	end
	for i, cell in ipairs(button.cells) do
		local value = row[i]
		if twin then value = i <= 3 and row[i] or partner and partner[i - 3] end
		cell:SetShown(i <= count)
		cell:SetText(type(value) == "table" and value[1] or value or "")
	end
	local layout = ("%s %d %s %s %s %s"):format(page.id, depth, tostring(row.detail), tostring(page.expandable), tostring(row.pair), tostring(twin))
	if button.layout ~= layout then
		button.layout = layout
		placeCells(button, button.cells, page, depth, row.detail, row.pair, twin)
	end
	-- In a row of two, each half shows its own item when pointed at and links it when shift-clicked.
	if (row.pair or twin) and not button.halves then
		button.halves = {}
		for side = 1, 2 do
			local half = CreateFrame("Frame", nil, button)
			half:EnableMouse(true)
			fill(half, { 1, 1, 1, 0.06 }, "HIGHLIGHT"):SetAllPoints()
			half:SetScript("OnEnter", function(self)
				if not self.link then return end
				GameTooltip:SetOwner(self, "ANCHOR_CURSOR_RIGHT", 16, 0)
				if type(self.link) == "number" then GameTooltip:SetItemByID(self.link) else GameTooltip:SetHyperlink(self.link) end
				GameTooltip:Show()
			end)
			half:SetScript("OnLeave", function() GameTooltip:Hide() end)
			half:SetScript("OnMouseUp", function(self)
				if not self.link or not IsModifiedClick() then return end
				local link = type(self.link) == "number" and select(2, C_Item.GetItemInfo(self.link)) or self.link
				if type(link) == "string" then HandleModifiedItemClick(link) end
			end)
			button.halves[side] = half
		end
	end
	for side, half in ipairs(button.halves or {}) do
		local shown = row.pair == true or (twin and (side == 1 or partner ~= nil)) or false
		half:SetShown(shown)
		if shown then
			local indent = indentOf(page, depth)
			local width = (WIDTH - SIDEBAR - PAD * 2 - 24 - indent) / 2
			local back = twin and ICON + 4 or 4   -- in two columns, over the icon too
			if twin then
				local item = side == 1 and row or partner
				half.link = linkOf(item)
			else
				half.link = row.links and row.links[side]
			end
			half:ClearAllPoints()
			half:SetPoint("LEFT", button, "LEFT", indent + (side - 1) * width - back, 0)
			half:SetSize(width, ROW)
		end
	end
end

local SCOPE_NAMES = { all = "All characters", realm = "This realm" }
local function scopeName()
	if current == "talents" and ns.options.talentClass then return (ns.ClassName(ns.options.talentClass)) end
	return SCOPE_NAMES[ns.options.scope] or ns.options.scope:gsub("^group:", "")
end

function redraw()
	if not window or not window:IsShown() then return end
	for _, part in ipairs(window.parts) do part:SetShown(not inside) end
	for kind, canvas in pairs(window.canvases) do canvas:SetShown(inside ~= nil and inside.kind == kind) end
	window.back:SetShown(inside ~= nil)
	window.title:SetPoint("TOPLEFT", SIDEBAR + PAD + 10 + (inside and 70 or 0), -18)
	if inside then
		window.title:SetText(inside.title)
		local canvas = window.canvases[inside.kind]
		if not canvas then
			canvas = CreateFrame("Frame", nil, window)
			canvas:SetPoint("TOPLEFT", SIDEBAR + PAD, -48)
			canvas:SetSize(WIDTH - SIDEBAR - PAD * 2, HEIGHT - 48 - 10)
			window.canvases[inside.kind] = canvas
		end
		inside.draw(canvas)
		return
	end
	local lines, page, sort, count = ns.VisibleLines()
	local v = ns.views[current]

	window.title:SetText(v.title)
	window.scope.text:SetText(scopeName() .. "  |cff7f909bv|r")
	window.mode:SetShown(v.modes ~= nil)
	if v.modes then window.mode.text:SetText(v.modes[mode[current] or 1][1] .. "  |cff7f909bv|r") end
	window.footer:SetText(page.footer and page.footer(count) or "")
	window.expand:SetShown(page.expandable or false)
	window.expand.text:SetText((opened[page.id] or {}).all and "Collapse all" or "Expand all")
	window.expand:ClearAllPoints()
	window.expand:SetPoint("RIGHT", v.modes and window.mode or window.scope, "LEFT", -4, 0)
	local position = 0
	for _, button in ipairs(window.nav) do
		local shown = not button.view.shown or button.view.shown()
		button:SetShown(shown)
		button.selected:SetShown(button.view == v)
		button.bar:SetShown(button.view == v)
		if shown then
			button:SetPoint("TOPLEFT", 0, -50 - position * 28)
			position = position + 1
		end
	end

	for i = #window.headers + 1, #page.columns do
		window.headers[i] = textButton(window.header, 50, "LEFT", function()
			local _, now = active()
			if not now.sort then return end
			local old = sorts[now.id] or { now.sort, now.descending }
			sorts[now.id] = { i, old[1] == i and not old[2] }
			redraw()
		end)
	end
	local x, widths = 0, layoutColumns(page.columns)
	if page.twoUp and #page.columns == 3 then   -- the headings line up with the left-hand column
		local indent, _, nameWidth = twinGeometry(page, 1)
		widths = { indent + nameWidth + 10, TWIN_COUNT, TWIN_KIND }
	end
	for i, header in ipairs(window.headers) do
		local column = page.columns[i]
		header:SetShown(column ~= nil)
		if column then
			header:ClearAllPoints()
			header:SetPoint("LEFT", x, 0)
			header:SetWidth(widths[i])
			local gap = 10
			header.text:SetPoint("LEFT", i == 1 and 10 or gap, 0)
			header.text:SetPoint("RIGHT", -gap, 0)
			header.text:SetJustifyH(column[3] or "LEFT")
			header.text:SetText("|cff" .. (sort[1] == i and "ffffff" or "9fb0ba") .. column[1] .. "|r")
			x = x + widths[i]
		end
	end

	window.list:SetDataProvider(CreateDataProvider(lines), ScrollBoxConstants.RetainScrollPosition)
	window.empty:SetShown(count == 0)
	if count == 0 then
		window.empty:SetText((searches[current] or "") ~= "" and "Nothing matches your search."
			or type(page.empty) == "function" and page.empty() or page.empty or "Nothing recorded yet. Log in to each character once, and open its bank, mailbox\nand profession windows to record those too.")
	end
end

local redrawQueued
function ns.Refresh()
	if redrawQueued or not window or not window:IsShown() then return end
	redrawQueued = true
	C_Timer.After(0, function() redrawQueued = nil redraw() end)
end

---------------------------------------------------------------------------------------------
-- Building the window, once, the first time it's opened

local function select_(key)
	current, inside = key, nil
	window.search:SetText(searches[key] or "")
	window.search.Instructions:SetText(ns.views[key].hint or "Search")
	window.list:ScrollToBegin(true)
	redraw()
end

local function scopeMenu(button)
	MenuUtil.CreateContextMenu(button, function(_, root)
		local talents = current == "talents"
		local function add(text, value)
			root:CreateRadio(text, function() return ns.options.scope == value and not (talents and ns.options.talentClass) end, function()
				ns.options.scope = value
				if talents then ns.options.talentClass = nil end
				ns.Touch()
			end)
		end
		add("All characters", "all")
		add("This realm", "realm")
		for _, group in ipairs(ns.Groups()) do add(group, "group:" .. group) end
		local classes = ns.Classes()
		if talents and #classes > 1 then   -- only here, to compare characters of one class
			root:CreateTitle("One class")
			for _, class in ipairs(classes) do
				root:CreateRadio((ns.ClassName(class)), function() return ns.options.talentClass == class end, function()
					ns.options.talentClass = class
					ns.Touch()
				end)
			end
		end
	end)
end

local function modeMenu(button)
	MenuUtil.CreateContextMenu(button, function(_, root)
		for i, m in ipairs(ns.views[current].modes) do
			root:CreateRadio(m[1], function() return (mode[current] or 1) == i end, function()
				mode[current] = i
				window.list:ScrollToBegin(true)
				redraw()
			end)
		end
	end)
end

-- A plain panel that can be dragged, closes with Escape and has a close button.
local function panel(name, width, height)
	local f = CreateFrame("Frame", name, UIParent)
	f:SetSize(width, height)
	f:SetPoint("CENTER")
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:Hide()
	fill(f, PAGE):SetAllPoints()
	local strip = f:CreateTexture(nil, "BORDER")
	strip:SetColorTexture(unpack(ACCENT))
	strip:SetPoint("TOPLEFT")
	strip:SetPoint("TOPRIGHT")
	strip:SetHeight(3)
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -5)
	close:SetScript("OnClick", function() f:Hide() end)
	f.title = label(f, "GameFontNormalLarge")
	table.insert(UISpecialFrames, name)
	return f
end

local function build()
	window = panel("RetinueWindow", WIDTH, HEIGHT)
	window:SetScale(ns.options.scale)

	local side = fill(window, INK, "BORDER")
	side:SetPoint("TOPLEFT", 0, -3)
	side:SetPoint("BOTTOMLEFT")
	side:SetWidth(SIDEBAR)
	local brand = label(window, "GameFontHighlightLarge")
	brand:SetPoint("TOPLEFT", 16, -18)
	brand:SetText("Retinue")

	window.nav = {}
	for i, v in ipairs(ns.views) do
		local button = textButton(window, SIDEBAR, "LEFT", function() select_(v.key) end)
		button:SetHeight(28)
		button.view = v
		button.text:SetPoint("LEFT", 16, 0)
		button.text:SetText(v.title)
		button.selected = fill(button, INK_RAISED, "BORDER")
		button.selected:SetAllPoints()
		button.bar = button:CreateTexture(nil, "ARTWORK")
		button.bar:SetColorTexture(unpack(ACCENT))
		button.bar:SetPoint("TOPLEFT")
		button.bar:SetPoint("BOTTOMLEFT")
		button.bar:SetWidth(3)
		window.nav[i] = button
	end

	window.title:SetPoint("TOPLEFT", SIDEBAR + PAD + 10, -18)

	window.search = CreateFrame("EditBox", nil, window, "SearchBoxTemplate")
	window.search:SetSize(190, 22)
	window.search:SetPoint("TOPRIGHT", -40, -14)
	window.search:HookScript("OnTextChanged", function(self)
		local text = self:GetText()
		if text ~= (searches[current] or "") then
			searches[current] = text
			ns.Refresh()
		end
	end)
	window.scope = textButton(window, 130, "RIGHT", scopeMenu)
	window.scope:SetPoint("RIGHT", window.search, "LEFT", -12, 0)
	window.mode = textButton(window, 140, "RIGHT", modeMenu)
	window.mode:SetPoint("RIGHT", window.scope, "LEFT", -4, 0)

	window.expand = textButton(window, 90, "RIGHT", function()
		local _, page = active()
		opened[page.id] = not (opened[page.id] or {}).all and { all = true } or nil
		redraw()
	end)

	window.header = CreateFrame("Frame", nil, window)
	window.header:SetPoint("TOPLEFT", SIDEBAR + PAD, -48)
	window.header:SetPoint("TOPRIGHT", -PAD - 24, -48)
	window.header:SetHeight(22)
	window.headers = {}
	local line = fill(window, INK_RAISED, "ARTWORK")
	line:SetPoint("TOPLEFT", window.header, "BOTTOMLEFT")
	line:SetPoint("TOPRIGHT", window.header, "BOTTOMRIGHT")
	line:SetHeight(1)

	window.list = CreateFrame("Frame", nil, window, "WowScrollBoxList")
	window.list:SetPoint("TOPLEFT", SIDEBAR + PAD, -74)
	window.list:SetPoint("BOTTOMRIGHT", -PAD - 24, 34)
	local bar = CreateFrame("EventFrame", nil, window, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", window.list, "TOPRIGHT", 10, 0)
	bar:SetPoint("BOTTOMLEFT", window.list, "BOTTOMRIGHT", 10, 0)
	local linear = CreateScrollBoxListLinearView()
	linear:SetElementExtent(ROW)
	linear:SetElementInitializer("Button", drawRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(window.list, bar, linear)

	window.empty = label(window, "GameFontDisable", "CENTER")
	window.empty:SetWordWrap(true)
	window.empty:SetPoint("CENTER", window.list)
	window.footer = label(window)
	window.footer:SetPoint("BOTTOMLEFT", SIDEBAR + PAD + 10, 12)
	window.footer:SetPoint("BOTTOMRIGHT", -PAD, 12)

	-- A row can open a page of its own here, in place of everything listed in parts.
	window.parts = { window.search, window.scope, window.mode, window.expand, window.header, line, window.list, bar, window.empty, window.footer }
	window.canvases = {}   -- one for each kind of page
	window.back = textButton(window, 64, "LEFT", function()
		inside = nil
		GameTooltip:Hide()
		redraw()
	end)
	window.back:SetPoint("TOPLEFT", SIDEBAR + PAD, -15)
	window.back.text:SetText("|cff9fb0ba< Back|r")
end

function ns.Open(key, search)
	if not ns.db then return end
	if not window then build() end
	if search then searches[key] = search end
	window:Show()
	select_(key or current)
end

function ns.Toggle()
	if window and window:IsShown() then window:Hide() else ns.Open() end
end

function ns.UpdateScale()
	if window then window:SetScale(ns.options.scale) end
end

---------------------------------------------------------------------------------------------
-- One dialog for everything that needs text in or out

function ns.Dialog(title, help, text, onAccept)
	if not dialog then
		dialog = panel("RetinueDialog", 480, 300)
		dialog:SetFrameStrata("DIALOG")
		dialog.title:SetPoint("TOPLEFT", 16, -16)
		dialog.help = label(dialog)
		dialog.help:SetWordWrap(true)
		dialog.help:SetPoint("TOPLEFT", 16, -42)
		dialog.help:SetPoint("TOPRIGHT", -16, -42)
		local back = fill(dialog, INK, "BORDER")
		back:SetPoint("TOPLEFT", 14, -100)
		back:SetPoint("BOTTOMRIGHT", -14, 48)
		local scroll = CreateFrame("ScrollFrame", nil, dialog)
		scroll:SetPoint("TOPLEFT", 20, -106)
		scroll:SetPoint("BOTTOMRIGHT", -20, 54)
		scroll:EnableMouseWheel(true)
		scroll:SetScript("OnMouseWheel", function(self, delta)
			self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - delta * 40)))
		end)
		local box = CreateFrame("EditBox", nil, scroll)
		box:SetMultiLine(true)
		box:SetAutoFocus(false)
		box:SetMaxLetters(0)
		box:SetFontObject("GameFontHighlightSmall")
		box:SetWidth(440)
		box:SetScript("OnEscapePressed", function() dialog:Hide() end)
		scroll:SetScrollChild(box)
		scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
		dialog.box = box
		dialog.accept = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
		dialog.accept:SetSize(110, 24)
		dialog.accept:SetPoint("BOTTOMRIGHT", -14, 14)
		dialog.accept:SetText("Accept")
		dialog.accept:SetScript("OnClick", function()
			dialog:Hide()
			dialog.onAccept(dialog.box:GetText())
		end)
	end
	dialog.onAccept = onAccept
	dialog.title:SetText(title)
	dialog.help:SetText(help)
	dialog.accept:SetShown(onAccept ~= nil)
	dialog:Show()
	dialog.box:SetText(text)
	dialog.box:SetFocus()
	dialog.box:HighlightText()
end

---------------------------------------------------------------------------------------------
-- Ways to open the window

local minimapButton

function ns.UpdateMinimapButton()
	minimapButton:SetShown(ns.options.minimap)
	local angle, radius = math.rad(ns.options.minimapAngle), Minimap:GetWidth() / 2 + 8
	minimapButton:ClearAllPoints()
	minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function errorCount()
	local count = 0
	for _, e in ipairs((ns.ErrorLog())) do
		if not e.warning then count = count + 1 end
	end
	return count
end

function ns.UpdateErrorMark()
	if minimapButton then minimapButton.mark:SetShown(ns.options.errorNotices and errorCount() > 0) end
end

function ns.CreateLaunchers()
	local icon = "Interface\\Icons\\INV_Misc_GroupLooking"
	local function tooltip(tip)
		tip:AddLine("Retinue")
		local count = 0   -- everyone recorded, whatever the window's filter shows
		for _ in pairs(ns.db.chars) do count = count + 1 end
		tip:AddLine(("%d character%s"):format(count, count == 1 and "" or "s"), 1, 1, 1)
		local errors = errorCount()
		if errors > 0 then tip:AddLine(("%d error%s this session: /ret errors"):format(errors, errors == 1 and "" or "s"), 1, 0.4, 0.4) end
	end

	minimapButton = CreateFrame("Button", "RetinueMinimapButton", Minimap)
	minimapButton:SetSize(31, 31)
	minimapButton:SetFrameStrata("MEDIUM")
	minimapButton:SetFrameLevel(8)
	minimapButton:RegisterForDrag("LeftButton")
	local picture = minimapButton:CreateTexture(nil, "ARTWORK")
	picture:SetTexture(icon)
	picture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	picture:SetSize(19, 19)
	picture:SetPoint("CENTER")
	local ring = minimapButton:CreateTexture(nil, "OVERLAY")
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	ring:SetSize(53, 53)
	ring:SetPoint("TOPLEFT")
	minimapButton:SetScript("OnClick", ns.Toggle)
	minimapButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		tooltip(GameTooltip)
		GameTooltip:Show()
	end)
	minimapButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
	minimapButton:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local x, y = GetCursorPosition()
			local scale, centerX, centerY = Minimap:GetEffectiveScale(), Minimap:GetCenter()
			ns.options.minimapAngle = math.deg(math.atan2(y / scale - centerY, x / scale - centerX))
			ns.UpdateMinimapButton()
		end)
	end)
	minimapButton:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	ns.UpdateMinimapButton()
	minimapButton.mark = fill(minimapButton, { 0.85, 0.2, 0.2 }, "OVERLAY")   -- a red dot while there are errors
	minimapButton.mark:SetSize(8, 8)
	minimapButton.mark:SetPoint("TOPRIGHT", -2, -2)
	ns.UpdateErrorMark()

	-- If another addon has loaded LibDataBroker, offer a button to bars such as Titan Panel.
	local broker = LibStub and LibStub("LibDataBroker-1.1", true)
	if broker then
		broker:NewDataObject("Retinue", { type = "launcher", icon = icon, OnClick = ns.Toggle, OnTooltipShow = tooltip })
	end
end
