-- Views: each page of the window, described as data. A view has columns and a function that
-- returns rows; Window.lua draws, searches and sorts them all the same way.
--
-- A row is a list of cells plus optional extras:
--   cell   "text" or { "text", sortValue }
--   link   item link or id for the tooltip and shift-click      icon   texture
--   tip    function(tooltip) that adds lines                    char   enables the right-click menu
--   click  function run on left-click
local _, ns = ...

ns.views = {}
local function view(definition)
	ns.views[#ns.views + 1] = definition
	ns.views[definition.key] = definition
end

local DASH = "|cff66737c-|r"

local function ago(char)
	if char == ns.me then return { "Online", math.huge } end
	return { ns.Span(GetServerTime() - (char.seen or 0)) .. " ago", char.seen or 0 }
end

local function characterTip(char)
	return function(tip)
		tip:AddLine(ns.Name(char))
		local line = ("Level %d %s"):format(char.level, char.race or "")
		tip:AddLine(line, 1, 1, 1)
		if char.guild then tip:AddLine("<" .. char.guild .. ">", 0.5, 0.75, 0.66) end
		tip:AddDoubleLine("Location", char.zone or "?", nil, nil, nil, 1, 1, 1)
		tip:AddDoubleLine("Hearthstone", char.bind or "?", nil, nil, nil, 1, 1, 1)
		if char.group then tip:AddDoubleLine("Group", char.group, nil, nil, nil, 1, 1, 1) end
		if char.from then tip:AddLine("Imported from " .. char.from, 0.69, 0.5, 0.13) end
		tip:AddLine("Right-click for options", 0.5, 0.56, 0.61)
	end
end

-- "Who has how much" for things held by several characters. Returns a cell and a tooltip.
local function holders(list, describe)
	local short, count = {}, #list
	for i = 1, math.min(count, 6) do short[i] = ns.Name(list[i].owner) .. " " .. describe(list[i], true) end
	if count > 6 then short[7] = ("and %d more"):format(count - 6) end
	local full = {}
	for i, entry in ipairs(list) do full[i] = entry.owner.name or "" end
	return { table.concat(short, "  "), count, find = table.concat(full, " ") }, function(tip)
		for i, entry in ipairs(list) do
			if i > 30 then return tip:AddLine(("and %d more"):format(count - 30), 0.5, 0.56, 0.61) end
			tip:AddDoubleLine(ns.Name(entry.owner), describe(entry), nil, nil, nil, 1, 1, 1)
		end
	end
end

---------------------------------------------------------------------------------------------

view({
	key = "characters", title = "Characters",
	columns = {
		{ "Name", 160 }, { "Level", 50, "RIGHT" }, { "iLvl", 50, "RIGHT" }, { "Spec", 100 }, { "Gold", 90, "RIGHT" },
		{ "Rested", 60, "RIGHT" }, { "Played", 76, "RIGHT" }, { "Bags", 60, "RIGHT" }, { "Last seen", 0, "RIGHT" },
	},
	sort = 9, descending = true,
	rows = function()
		local rows = {}
		for i, c in ipairs(ns.Characters()) do
			local rested, bags = ns.Rested(c), c.store and c.store.bags
			local progress = not c.capped and (c.xpMax or 0) > 0 and (c.xp or 0) / c.xpMax or 0
			rows[i] = {
				ns.Name(c), { c.capped and tostring(c.level) or ("%.1f"):format(c.level + math.floor(progress * 10) / 10), c.level + progress },
				{ c.ilvl and c.ilvl > 0 and ("%.0f"):format(c.ilvl) or DASH, c.ilvl or 0 }, c.spec or DASH, { ns.Gold(c.money), c.money or 0 },
				{ rested and ("%d%%"):format(rested * 100) or DASH, rested or -1 }, { c.played and ns.Span(c.played) or DASH, c.played or 0 },
				{ bags and bags.size and ("%d/%d"):format(bags.free or 0, bags.size) or DASH, bags and bags.free or -1 }, ago(c),
				char = c, tip = characterTip(c), find = (c.guild or "") .. " " .. (c.group or "") .. " " .. (c.realm or "") .. " " .. (c.zone or ""),
			}
		end
		return rows
	end,
	footer = function()
		local gold, played, count = 0, 0, 0
		for _, c in ipairs(ns.Characters()) do
			gold, played, count = gold + (c.money or 0), played + (c.played or 0), count + 1
		end
		local warband = ns.db.banks.warband
		local text = ("%d characters   %s   %s played"):format(count, ns.Gold(gold), ns.Span(played))
		if warband and warband.money then text = text .. "   Warband bank " .. ns.Gold(warband.money) end
		return text
	end,
})

view({
	key = "items", title = "Items", hint = "Search by item or character",
	columns = { { "Item", 250 }, { "Total", 70, "RIGHT" }, { "Where", 0 } },
	sort = 1,
	rows = function()
		local held = {}
		for _, owner in ipairs(ns.Owners()) do
			local mine = {}
			for _, store in pairs(owner.store or {}) do
				for id, n in pairs(store.items or {}) do mine[id] = (mine[id] or 0) + n end
			end
			for id, n in pairs(mine) do
				local item = held[id] or { total = 0 }
				held[id], item.total = item, item.total + n
				item[#item + 1] = { owner = owner, count = n }
			end
		end
		local rows = {}
		for id, item in pairs(held) do
			table.sort(item, function(a, b) return a.count > b.count end)
			local label, name = ns.ItemLabel(id)
			-- No tip needed: the item's own tooltip already lists who has it.
			local cell = holders(item, function(e) return BreakUpLargeNumbers(e.count) end)
			rows[#rows + 1] = {
				{ label, name }, { BreakUpLargeNumbers(item.total), item.total }, cell,
				icon = C_Item.GetItemIconByID(id), link = ns.db.items[id] and ns.db.items[id].link or id,
			}
		end
		return rows
	end,
	footer = function(shown) return ("%d items"):format(shown) end,
})

local SLOTS = {
	{ 1, "Head" }, { 2, "Neck" }, { 3, "Shld" }, { 15, "Back" }, { 5, "Chest" }, { 9, "Wrist" }, { 10, "Hands" }, { 6, "Waist" },
	{ 7, "Legs" }, { 8, "Feet" }, { 11, "Ring" }, { 12, "Ring" }, { 13, "Trnk" }, { 14, "Trnk" }, { 16, "Main" }, { 17, "Off" },
}
local gearColumns = { { "Name", 130 } }
for i, slot in ipairs(SLOTS) do gearColumns[i + 1] = { slot[2], 40, "RIGHT" } end
view({
	key = "gear", title = "Gear", columns = gearColumns, sort = 1,
	rows = function()
		local rows = {}
		for i, c in ipairs(ns.Characters()) do
			local row = { ns.Name(c), char = c }
			for s, slot in ipairs(SLOTS) do
				local piece = c.gear and c.gear[slot[1]]
				row[s + 1] = piece and { ns.QualityColor(piece.link) .. (piece.ilvl or "?") .. "|r", piece.ilvl or 0 } or { DASH, -1 }
			end
			row.tip = function(tip)
				tip:AddDoubleLine(ns.Name(c), c.ilvl and ("%.1f"):format(c.ilvl) or "")
				for slot = 1, 19 do
					local piece = c.gear and c.gear[slot]
					if piece then tip:AddDoubleLine(piece.link, piece.ilvl or "", nil, nil, nil, 1, 1, 1) end
				end
			end
			rows[i] = row
		end
		return rows
	end,
})

view({
	key = "talents", title = "Talents", hint = "Search by class, spec or build",
	columns = { { "Name", 140 }, { "Spec", 110 }, { "Build", 200 }, { "Hero talents", 140 }, { "Import code", 0, "RIGHT" } },
	sort = 1,
	rows = function()
		local rows, patch = {}, select(4, GetBuildInfo())
		for _, c in ipairs(ns.Characters()) do
			for _, build in pairs(c.builds or {}) do
				local current = build.current and build.spec == c.specPlaying
				local name = build.name and build.name ~= "" and build.name or nil
				local title = name or "Unnamed"
				if build.current then title = (current and "In use" or "Last used") .. (name and " (" .. name .. ")" or "") end
				local old = build.patch and build.patch ~= patch
				local status = "|cff7f909bPlay this spec to record|r"
				if build.code then status = old and "|cffffd100Copy (older patch)|r" or "|cff52b788Copy|r" end
				rows[#rows + 1] = {
					ns.Name(c), build.specName, { current and "|cff52b788" .. title .. "|r" or title, (build.current and "0" or "1") .. title },
					build.hero or DASH, { status, build.code and (old and 1 or 2) or 0 },
					char = c, find = c.class,
					click = build.code and function()
						ns.Dialog(("%s: %s"):format(c.name, build.specName), "Press Ctrl+C (Cmd+C on a Mac) to copy. Then, on a character of the same class, "
							.. "open the talent window and choose Import from the loadout menu.", build.code)
					end,
					tip = function(tip)
						tip:AddDoubleLine(ns.Name(c), build.specName)
						tip:AddLine(title, 1, 1, 1)
						for _, id in pairs(build.pvp or {}) do
							local talent = C_SpecializationInfo.GetPvpTalentInfo(id)
							if talent then tip:AddDoubleLine("PvP talent", talent.name, nil, nil, nil, 1, 1, 1) end
						end
						if old then tip:AddLine("Recorded in an older patch. If talents have changed since, the game won't accept it.", 1, 0.82, 0, true) end
						tip:AddLine(build.code and "Click to copy the import code" or "The game hasn't given the code for this build yet. Switch to this spec on the character to record it.", 0.5, 0.56, 0.61, true)
					end,
				}
			end
		end
		return rows
	end,
})

local function recipeRows(missing)
	local rows = {}
	local function add(id, profession)
		local knows, lacks = ns.WhoKnows(id, profession)
		if #knows + #lacks == 0 or (missing and #lacks == 0) or (not missing and #knows == 0) then return end
		local known = ns.db.recipes[id]
		local name = ns.RecipeName(id)
		rows[#rows + 1] = {
			name, profession, { ns.NameList(missing and lacks or knows, 6), #(missing and lacks or knows) },
			icon = known and known.item and known.item > 0 and C_Item.GetItemIconByID(known.item) or nil,
			link = known and known.item,
			tip = function(tip)
				if not (known and known.item) then tip:AddLine(name) end
				if #knows > 0 then tip:AddLine("Known by " .. ns.NameList(knows), 1, 1, 1, true) end
				if #lacks > 0 then tip:AddLine("Not known by " .. ns.NameList(lacks), 1, 1, 1, true) end
			end,
		}
	end
	for id, recipe in pairs(ns.db.recipes) do add(id, recipe.prof) end
	if missing then
		for profession, ids in pairs(ns.db.catalog) do
			for _, id in ipairs(ids) do
				if not ns.db.recipes[id] then add(id, profession) end
			end
		end
	end
	return rows
end

local RECIPE_COLUMNS = { { "Recipe", 260 }, { "Profession", 120 }, { "Known by", 0 } }
view({
	key = "professions", title = "Professions",
	columns = { { "Name", 160 }, { "Profession", 150 }, { "Skill", 80, "RIGHT" }, { "Recipes", 80, "RIGHT" }, { "Concentration", 0, "RIGHT" } },
	sort = 2,
	modes = {
		{ "Skills" },
		{ "Known recipes", columns = RECIPE_COLUMNS, sort = 1, rows = function() return recipeRows(false) end },
		{ "Missing recipes", columns = { RECIPE_COLUMNS[1], RECIPE_COLUMNS[2], { "Not known by", 0 } }, sort = 1,
			rows = function() return recipeRows(true) end },
	},
	rows = function()
		local rows = {}
		for _, c in ipairs(ns.Characters()) do
			for name, p in pairs(c.profs or {}) do
				local known = 0
				for _ in pairs(c.recipes and c.recipes[name] or {}) do known = known + 1 end
				local conc = c.concentration and c.concentration[name]
				local amount, max
				if conc then amount, max = ns.Concentration(conc) end
				rows[#rows + 1] = {
					ns.Name(c), name, { ("%d/%d"):format(p.rank or 0, p.max or 0), p.rank or 0 }, { p.scanned and tostring(known) or DASH, known },
					{ amount and ("%d/%d"):format(amount, max) or DASH, amount or -1 }, icon = p.icon, char = c,
					tip = function(tip)
						tip:AddDoubleLine(ns.Name(c), name)
						for _, tier in ipairs(p.tiers or {}) do
							tip:AddDoubleLine(tier.name, tier.rank .. "/" .. tier.max, nil, nil, nil, 1, 1, 1)
						end
						if not p.scanned then tip:AddLine("Open this profession on the character to record its recipes.", 1, 1, 1, true) end
					end,
				}
			end
		end
		return rows
	end,
})

view({
	key = "currencies", title = "Currencies", columns = { { "Currency", 230 }, { "Total", 90, "RIGHT" }, { "Who", 0 } }, sort = 1,
	rows = function()
		local rows = {}
		for id, info in pairs(ns.db.currencies) do
			local list, total = {}, 0
			for _, c in ipairs(ns.Characters()) do
				local n = c.currencies and c.currencies[id] or 0
				if n > 0 then
					list[#list + 1] = { owner = c, count = n }
					-- Account-wide currencies show the same balance everywhere. Characters come most
					-- recently played first, so the first one seen has the current figure.
					total = info.wide and (total > 0 and total or n) or total + n
				end
			end
			if total > 0 then
				table.sort(list, function(a, b) return a.count > b.count end)
				local cell, tip
				if info.wide then
					cell = "|cff7fb8a8Shared by the whole account|r"
				else
					cell, tip = holders(list, function(e) return BreakUpLargeNumbers(e.count) end)
				end
				rows[#rows + 1] = {
					info.name, { BreakUpLargeNumbers(total), total }, cell, icon = info.icon,
					tip = tip and function(t) t:AddLine(info.name) tip(t) end,
				}
			end
		end
		return rows
	end,
})

local function standing(rep, short)
	local label = rep.label or _G["FACTION_STANDING_LABEL" .. rep.rank] or "?"
	if rep.reward then label = label .. " |cffffd100(reward waiting)|r" end
	if short or (rep.max or 0) <= 0 then return label end
	return ("%s  %s/%s"):format(label, BreakUpLargeNumbers(rep.cur), BreakUpLargeNumbers(rep.max))
end
view({
	key = "reputations", title = "Reputations", columns = { { "Faction", 230 }, { "Best", 130 }, { "Who", 0 } }, sort = 1,
	rows = function()
		local rows = {}
		for id, info in pairs(ns.db.factions) do
			local list = {}
			for _, c in ipairs(ns.Characters()) do
				local rep = c.reps and c.reps[id]
				if rep then list[#list + 1] = { owner = c, rep = rep } end
			end
			if list[1] then
				local newest = list[1]
				table.sort(list, function(a, b)
					if a.rep.rank ~= b.rep.rank then return a.rep.rank > b.rep.rank end
					return a.rep.cur > b.rep.cur
				end)
				local best = info.wide and newest.rep or list[1].rep
				local cell, tip
				if info.wide then
					cell, tip = "|cff7fb8a8Shared by the whole account|r", function(t) t:AddLine(standing(best), 1, 1, 1) end
				else
					cell, tip = holders(list, function(e, short) return standing(e.rep, short) end)
				end
				rows[#rows + 1] = {
					info.name, { standing(best, true), best.rank + best.cur / math.max(best.max, best.cur + 1) }, cell,
					tip = function(t) t:AddLine(info.name) tip(t) end,
				}
			end
		end
		return rows
	end,
})

-- A vault row as, say, "2/3 (272)": rewards unlocked, and the best one's level.
local function vaultCell(weekly, kind)
	local slots = weekly and weekly.vault[kind]
	if not slots then return { DASH, -1 } end
	local unlocked, total, next_ = 0, 0, nil
	for _, slot in pairs(slots) do
		total = total + 1
		if slot.progress >= slot.threshold then
			unlocked = unlocked + 1
		elseif not next_ or slot.threshold < next_.threshold then
			next_ = slot
		end
	end
	local text = ("%d/%d"):format(unlocked, total)
	if unlocked == total then
		text = "|cff52b788" .. text .. "|r"
	elseif next_ and next_.progress > 0 then
		text = text .. (" |cff7f909b(%d of %d)|r"):format(next_.progress, next_.threshold)
	end
	return { text, unlocked + (next_ and next_.progress / next_.threshold or 1) }
end
view({
	key = "weekly", title = "Weekly",
	shown = function()   -- once any character has something to show
		for _, c in pairs(ns.db.chars) do
			if c.weekly and (next(c.weekly.vault) or (c.weekly.keyLevel or 0) > 0) then return true end
		end
	end,
	columns = {
		{ "Name", 150 }, { "Raid", 90 }, { "Dungeons", 90 }, { "World", 90 }, { "Keystone", 180 }, { "Rating", 60, "RIGHT" }, { "Great Vault", 0, "RIGHT" },
	},
	sort = 1,
	rows = function()
		local rows, kinds = {}, Enum.WeeklyRewardChestThresholdType
		for i, c in ipairs(ns.Characters()) do
			local w = ns.Weekly(c)
			local key = w and w.keyLevel and w.keyLevel > 0
			rows[i] = {
				ns.Name(c), vaultCell(w, kinds.Raid), vaultCell(w, kinds.Activities), vaultCell(w, kinds.World),
				{ key and ("+%d %s"):format(w.keyLevel, w.keyName or "") or DASH, key and w.keyLevel or 0 },
				{ w and (w.rating or 0) > 0 and tostring(w.rating) or DASH, w and w.rating or 0 },
				{ w and w.claim and "|cffffd100Waiting|r" or DASH, w and w.claim and 1 or 0 }, char = c, tip = characterTip(c),
			}
		end
		return rows
	end,
	footer = function() return "Weekly reset in " .. ns.Span(C_DateAndTime.GetSecondsUntilWeeklyReset()) end,
})

local function timerRows(...)
	local kinds, rows = {}, {}
	for _, kind in ipairs({ ... }) do kinds[kind] = true end
	for _, t in ipairs(ns.Timers()) do
		if not next(kinds) or kinds[t.kind] then
			rows[#rows + 1] = {
				t.kind, ns.Name(t.owner), t.what, t.detail, { ns.Left(t.when, t.kind == "Mail"), t.when },
				char = t.owner, link = t.item, icon = t.item and C_Item.GetItemIconByID(t.item) or nil,
			}
		end
	end
	return rows
end
view({
	key = "timers", title = "Timers",
	columns = { { "Type", 70 }, { "Name", 140 }, { "What", 220 }, { "Details", 200 }, { "Time left", 0, "RIGHT" } },
	sort = 5,
	modes = {
		{ "Everything" },
		{ "Mail", rows = function() return timerRows("Mail") end },
		{ "Auctions and bids", rows = function() return timerRows("Auction", "Bid") end },
		{ "Lockouts", rows = function() return timerRows("Lockout") end },
		{ "Crafting", rows = function() return timerRows("Cooldown") end },
	},
	rows = function() return timerRows() end,
	footer = function()
		local waiting = {}
		for _, c in ipairs(ns.Characters()) do
			if (c.mailWaiting or 0) > 0 then waiting[#waiting + 1] = ("%s has %d more letters"):format(ns.Name(c), c.mailWaiting) end
		end
		return table.concat(waiting, "   ")
	end,
})

view({
	key = "quests", title = "Quests", columns = { { "Quest", 280 }, { "Level", 50, "RIGHT" }, { "Who", 0 } }, sort = 1,
	rows = function()
		local quests, rows = {}, {}
		for _, c in ipairs(ns.Characters()) do
			for id, q in pairs(c.quests or {}) do
				quests[id] = quests[id] or { title = q.title, level = q.level or 0 }
				table.insert(quests[id], { owner = c, done = q.done })
			end
		end
		for _, q in pairs(quests) do
			local cell, tip = holders(q, function(e, short)
				return e.done and "|cff52b788done|r" or (short and "" or "In progress")
			end)
			rows[#rows + 1] = { q.title, { tostring(q.level), q.level }, cell, tip = function(t) t:AddLine(q.title) tip(t) end }
		end
		return rows
	end,
})

---------------------------------------------------------------------------------------------
-- Options are a view too: clicking a row changes it.

local function toggle(key, after)
	return function()
		ns.options[key] = not ns.options[key]
		if after then after() end
		ns.Touch()
	end
end
local function cycle(key, values, after)
	return function()
		local position = 1
		for i, value in ipairs(values) do if value == ns.options[key] then position = i end end
		ns.options[key] = values[position % #values + 1]
		if after then after() end
		ns.Touch()
	end
end

view({
	key = "options", title = "Options", columns = { { "Option", 250 }, { "Setting", 100 }, { "What it does", 0 } },
	rows = function()
		local o = ns.options
		local function onOff(key) return o[key] and "|cff52b788On|r" or "|cff7f909bOff|r" end
		return {
			{ "Item counts in tooltips", onOff("tooltipCounts"), "Shows who has an item, and where", click = toggle("tooltipCounts") },
			{ "Recipe details in tooltips", onOff("tooltipRecipes"), "Shows who knows a recipe or can craft an item", click = toggle("tooltipRecipes") },
			{ "Login summary", onOff("loginAlerts"), "Lists expiring mail, vaults and cooldowns in chat", click = toggle("loginAlerts") },
			{ "Mail warning", o.mailDays .. (o.mailDays == 1 and " day" or " days"), "How close to expiry mail must be to warn you", click = cycle("mailDays", { 1, 3, 5, 7, 14 }) },
			{ "Minimap button", onOff("minimap"), "Drag the button to move it", click = toggle("minimap", function() ns.UpdateMinimapButton() end) },
			{ "Hidden characters", o.showHidden and "Shown" or "Hidden", "Right-click a character to hide it", click = toggle("showHidden") },
			{ "Window size", ("%d%%"):format(o.scale * 100), "Click to step through sizes", click = cycle("scale", { 0.8, 0.9, 1, 1.1, 1.25 }, function() ns.UpdateScale() end) },
			{ "Export characters", "Open", "Copy your characters to another account", click = function() ns.ShowExport() end },
			{ "Import characters", "Open", "Add characters from another account", click = function() ns.ShowImport() end },
			{ "Error report", "Open", "Details to paste into a bug report; no names included", click = function() SlashCmdList.RETINUE("report") end },
		}
	end,
	footer = function() return "Retinue " .. ns.version end,
})
