-- Views: each page of the window, described as data. A view has columns and a function that
-- returns rows; Window.lua draws, searches and sorts them all the same way.
--
-- To stay readable, a cell holds one thing. Anything longer belongs in the row's tooltip.
--
-- A row is a list of cells plus optional extras:
--   cell   "text" or { "text", sortValue }
--   section  { heading, order }: rows are grouped under headings
--   link   item link or id for the tooltip and shift-click      icon   texture
--   tip    function(tooltip) that adds lines                    char   enables the right-click menu
--   click  function run on left-click
local _, ns = ...

ns.views = {}
local function view(definition)
	ns.views[#ns.views + 1] = definition
	ns.views[definition.key] = definition
end

local MUTED = "|cff7f909b%s|r"
local function muted(text) return MUTED:format((text:gsub("|r", "|r|cff7f909b"))) end

local function addLine(tip, name, value) tip:AddDoubleLine(name, value, 0.5, 0.56, 0.61, 1, 1, 1) end

local function characterTip(char)
	return function(tip)
		tip:AddLine(ns.Name(char))
		tip:AddLine(("%s%s"):format(char.race or "", char.guild and "  <" .. char.guild .. ">" or ""), 1, 1, 1)
		local bags = char.store and char.store.bags
		if not char.capped and (char.xpMax or 0) > 0 then addLine(tip, "Experience", ("%d%%"):format((char.xp or 0) / char.xpMax * 100)) end
		if char.played then addLine(tip, "Time played", ns.Span(char.played)) end
		if bags and bags.size then addLine(tip, "Bag space", ("%d of %d free"):format(bags.free or 0, bags.size)) end
		addLine(tip, "Realm", char.realm or "?")
		addLine(tip, "Location", char.zone or "?")
		addLine(tip, "Hearthstone", char.bind or "?")
		if char.group then addLine(tip, "Group", char.group) end
		if char.from then addLine(tip, "Imported from", char.from) end
		tip:AddLine("Right-click for options", 0.5, 0.56, 0.61)
	end
end

-- "Who has it": names the first in the list and counts the rest. Pointing at the row lists
-- everyone. Returns a cell and a tooltip function.
local function holders(list, describe)
	local text = list[1] and ns.Name(list[1].owner) or ""
	if #list > 1 then text = text .. muted(("  +%d more"):format(#list - 1)) end
	local everyone = {}
	for i, entry in ipairs(list) do everyone[i] = entry.owner.name or "" end
	return { text, #list, find = table.concat(everyone, " ") }, function(tip)
		for i, entry in ipairs(list) do
			if i > 30 then return tip:AddLine(("and %d more"):format(#list - 30), 0.5, 0.56, 0.61) end
			tip:AddDoubleLine(ns.Name(entry.owner), describe and describe(entry) or " ", nil, nil, nil, 1, 1, 1)
		end
	end
end

-- Headings for currencies and factions, in the order of the game's own lists. Characters can
-- have the same heading in different places, so each heading gets one position for everyone.
local function sections(lookup)
	local position = {}
	for _, info in pairs(lookup) do
		if info.group then position[info.group] = math.min(position[info.group] or 9999, info.order or 9999) end
	end
	return function(info) return { info.group or "Other", position[info.group] or 9999 } end
end

---------------------------------------------------------------------------------------------

view({
	key = "characters", title = "Characters",
	columns = {
		{ "Name", 170 }, { "Level", 70, "RIGHT" }, { "Item level", 90, "RIGHT" }, { "Spec", 140 }, { "Gold", 120, "RIGHT" },
		{ "Rested", 90, "RIGHT" }, { "Last played", 0, "RIGHT" },
	},
	sort = 7, descending = true,
	rows = function()
		local rows = {}
		for i, c in ipairs(ns.Characters()) do
			local rested = ns.Rested(c)
			local online = c == ns.me
			rows[i] = {
				ns.Name(c), { tostring(c.level), c.level }, { (c.ilvl or 0) > 0 and ("%.0f"):format(c.ilvl) or "", c.ilvl or 0 },
				c.spec or "", { ns.Gold(c.money), c.money or 0 }, { rested and ("%d%%"):format(rested * 100) or "", rested or -1 },
				{ online and "Now" or muted(ns.Ago(c.seen)), online and math.huge or c.seen or 0 },
				char = c, tip = characterTip(c), find = table.concat({ c.guild or "", c.group or "", c.realm or "", c.zone or "" }, " "),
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
		local text = ("%d character%s     %s     %s played"):format(count, count == 1 and "" or "s", ns.Gold(gold), ns.Span(played))
		if warband and warband.money then text = text .. "     Warband bank " .. ns.Gold(warband.money) end
		return text
	end,
})

view({
	key = "items", title = "Items", hint = "Search by item or character", icons = true,
	columns = { { "Item", 420 }, { "Total", 110, "RIGHT" }, { "Held by", 0 } },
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
			rows[#rows + 1] = {
				{ label, name }, { BreakUpLargeNumbers(item.total), item.total }, (holders(item)),
				icon = C_Item.GetItemIconByID(id), link = ns.db.items[id] and ns.db.items[id].link or id,
			}
		end
		return rows
	end,
	footer = function(shown) return ("%d items"):format(shown) end,
})

local SLOTS = {
	{ 1, "Head" }, { 2, "Neck" }, { 3, "Shld" }, { 15, "Back" }, { 5, "Chest" }, { 9, "Wrist" }, { 10, "Hand" }, { 6, "Waist" },
	{ 7, "Legs" }, { 8, "Feet" }, { 11, "Ring" }, { 12, "Ring" }, { 13, "Trnk" }, { 14, "Trnk" }, { 16, "Main" }, { 17, "Off" },
}
local gearColumns = { { "Name", 138 } }
for i, slot in ipairs(SLOTS) do gearColumns[i + 1] = { slot[2], 44, "RIGHT" } end
view({
	key = "gear", title = "Gear", columns = gearColumns, sort = 1, tight = true,
	rows = function()
		local rows = {}
		for i, c in ipairs(ns.Characters()) do
			local row = { ns.Name(c), char = c }
			for s, slot in ipairs(SLOTS) do
				local piece = c.gear and c.gear[slot[1]]
				row[s + 1] = piece and { tostring(piece.ilvl or "?"), piece.ilvl or 0 } or { "", -1 }
			end
			row.tip = function(tip)
				tip:AddDoubleLine(ns.Name(c), c.ilvl and ("%.1f"):format(c.ilvl) or " ")
				for slot = 1, 19 do
					local piece = c.gear and c.gear[slot]
					if piece then tip:AddDoubleLine(piece.link, piece.ilvl or " ", nil, nil, nil, 1, 1, 1) end
				end
			end
			rows[i] = row
		end
		return rows
	end,
})

view({
	key = "talents", title = "Talents", hint = "Search by class or spec",
	columns = { { "Name", 170 }, { "Spec", 150 }, { "Hero talents", 180 }, { "Loadout", 200 }, { "Import code", 0, "RIGHT" } },
	sort = 1,
	rows = function()
		local rows, patch = {}, select(4, GetBuildInfo())
		for i, c in ipairs(ns.Characters()) do
			local build = c.build
			local old = build and build.patch and build.patch ~= patch
			rows[i] = {
				ns.Name(c), build and build.specName or c.spec or "", build and build.hero or "", build and build.name or "",
				{ build and (old and "|cffffd100Copy (older patch)|r" or "|cff52b788Copy|r") or "", build and (old and 1 or 2) or 0 },
				char = c, find = c.class,
				click = build and function()
					ns.Dialog(("%s: %s"):format(c.name, build.specName), "Press Ctrl+C (Cmd+C on a Mac) to copy. Then, on a character of the same class, "
						.. "open the talent window and choose Import from the loadout menu.", build.code)
				end,
				tip = function(tip)
					tip:AddDoubleLine(ns.Name(c), build and build.specName or " ")
					if not build then return tip:AddLine("Log in to this character to record its talents.", 0.5, 0.56, 0.61, true) end
					for _, id in pairs(build.pvp or {}) do
						local talent = C_SpecializationInfo.GetPvpTalentInfo(id)
						if talent then addLine(tip, "PvP talent", talent.name) end
					end
					if old then tip:AddLine("Recorded in an older patch. If talents have changed since, the game won't accept it.", 1, 0.82, 0, true) end
					tip:AddLine("Click to copy the import code", 0.5, 0.56, 0.61)
				end,
			}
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
		local name, list = ns.RecipeName(id), {}
		for i, char in ipairs(missing and lacks or knows) do list[i] = { owner = char } end
		rows[#rows + 1] = {
			name, (holders(list)), section = { profession, 0 }, find = profession,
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

-- A profession as "Tailoring  80", with the rest in the tooltip.
local function skillCell(name, p)
	if not name then return "" end
	return { name .. muted("  " .. (p.rank or 0)), name }
end
view({
	key = "professions", title = "Professions",
	columns = { { "Name", 170 }, { "First", 210 }, { "Second", 210 }, { "Other skills", 0 } }, sort = 1,
	modes = {
		{ "Skills" },
		{ "Known recipes", icons = true, columns = { { "Recipe", 480 }, { "Known by", 0 } }, sort = 1, rows = function() return recipeRows(false) end },
		{ "Missing recipes", icons = true, columns = { { "Recipe", 480 }, { "Not known by", 0 } }, sort = 1, rows = function() return recipeRows(true) end },
	},
	rows = function()
		local rows = {}
		for _, c in ipairs(ns.Characters()) do
			local main, other, names = {}, {}, {}
			for name, p in pairs(c.profs or {}) do
				table.insert(p.primary and main or other, name)
				names[#names + 1] = name
			end
			table.sort(main) table.sort(other)
			table.sort(names, function(a, b)
				local x, y = c.profs[a].primary, c.profs[b].primary
				if x ~= y then return x or false end
				return a < b
			end)
			if names[1] then
				rows[#rows + 1] = {
					ns.Name(c), skillCell(main[1], c.profs[main[1]]), skillCell(main[2], c.profs[main[2]]), muted(table.concat(other, ", ")), char = c,
					tip = function(tip)
						tip:AddLine(ns.Name(c))
						for _, name in ipairs(names) do
							local p, known = c.profs[name], 0
							for _ in pairs(c.recipes and c.recipes[name] or {}) do known = known + 1 end
							tip:AddLine(" ")
							tip:AddDoubleLine(name, ("%d/%d"):format(p.rank or 0, p.max or 0), 1, 0.82, 0, 1, 1, 1)
							for _, tier in ipairs(p.tiers or {}) do addLine(tip, tier.name, tier.rank .. "/" .. tier.max) end
							if p.scanned then addLine(tip, "Recipes known", tostring(known)) end
							local conc = c.concentration and c.concentration[name]
							local amount, max
							if conc then amount, max = ns.Concentration(conc) end
							if amount then addLine(tip, "Concentration", amount .. "/" .. max) end
						end
						tip:AddLine(" ")
						tip:AddLine("Open a profession's window on this character to record its recipes.", 0.5, 0.56, 0.61, true)
					end,
				}
			end
		end
		return rows
	end,
})

view({
	key = "currencies", title = "Currencies", columns = { { "Currency", 420 }, { "Total", 110, "RIGHT" }, { "Held by", 0 } }, sort = 1, icons = true,
	rows = function()
		local rows, sectionOf = {}, sections(ns.db.currencies)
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
					cell = muted("Whole account")
				else
					cell, tip = holders(list, function(e) return BreakUpLargeNumbers(e.count) end)
				end
				rows[#rows + 1] = {
					info.name, { BreakUpLargeNumbers(total), total }, cell, icon = info.icon, section = sectionOf(info),
					tip = tip and function(t) t:AddLine(info.name) tip(t) end,
				}
			end
		end
		return rows
	end,
})

local function standing(rep)
	return rep.label or _G["FACTION_STANDING_LABEL" .. rep.rank] or "?"
end
local function progress(rep)
	if (rep.max or 0) <= 0 then return standing(rep) end
	return ("%s  %s/%s"):format(standing(rep), BreakUpLargeNumbers(rep.cur), BreakUpLargeNumbers(rep.max))
end
view({
	key = "reputations", title = "Reputations", columns = { { "Faction", 330 }, { "Best standing", 200 }, { "Who", 0 } }, sort = 1,
	rows = function()
		local rows, sectionOf = {}, sections(ns.db.factions)
		for id, info in pairs(ns.db.factions) do
			local list, reward = {}, false
			for _, c in ipairs(ns.Characters()) do
				local rep = c.reps and c.reps[id]
				if rep then
					list[#list + 1] = { owner = c, rep = rep }
					reward = reward or rep.reward
				end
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
					cell, tip = muted("Whole account"), function(t) t:AddLine(progress(best), 1, 1, 1) end
				else
					cell, tip = holders(list, function(e) return progress(e.rep) .. (e.rep.reward and " |cffffd100(reward)|r" or "") end)
				end
				rows[#rows + 1] = {
					info.name, { standing(best) .. (reward and "  |cffffd100Reward|r" or ""), best.rank + best.cur / math.max(best.max, best.cur + 1) },
					cell, section = sectionOf(info), tip = function(t) t:AddLine(info.name) tip(t) end,
				}
			end
		end
		return rows
	end,
})

-- Rewards unlocked in a Great Vault row, such as "2/3". The tooltip has the progress.
local function vaultCell(weekly, kind)
	local slots = weekly and weekly.vault[kind]
	if not slots then return { "", -1 } end
	local unlocked, total = 0, 0
	for _, slot in pairs(slots) do
		total = total + 1
		if slot.progress >= slot.threshold then unlocked = unlocked + 1 end
	end
	local text = ("%d/%d"):format(unlocked, total)
	if unlocked == total then text = "|cff52b788" .. text .. "|r" elseif unlocked == 0 then text = muted(text) end
	return { text, unlocked }
end
view({
	key = "weekly", title = "Weekly",
	shown = function()   -- once any character has something to show
		for _, c in pairs(ns.db.chars) do
			if c.weekly and (next(c.weekly.vault) or (c.weekly.keyLevel or 0) > 0) then return true end
		end
	end,
	columns = {
		{ "Name", 170 }, { "Raid", 80, "RIGHT" }, { "Dungeons", 100, "RIGHT" }, { "World", 80, "RIGHT" }, { "Keystone", 210 },
		{ "Rating", 80, "RIGHT" }, { "Vault", 0, "RIGHT" },
	},
	sort = 1,
	rows = function()
		local rows, kinds = {}, Enum.WeeklyRewardChestThresholdType
		for i, c in ipairs(ns.Characters()) do
			local w = ns.Weekly(c)
			local key = w and w.keyLevel and w.keyLevel > 0
			rows[i] = {
				ns.Name(c), vaultCell(w, kinds.Raid), vaultCell(w, kinds.Activities), vaultCell(w, kinds.World),
				{ key and ("+%d  %s"):format(w.keyLevel, w.keyName or "") or "", key and w.keyLevel or 0 },
				{ w and (w.rating or 0) > 0 and tostring(w.rating) or "", w and w.rating or 0 },
				{ w and w.claim and "|cffffd100Waiting|r" or "", w and w.claim and 1 or 0 }, char = c,
				tip = function(tip)
					tip:AddLine(ns.Name(c))
					for _, row in ipairs({ { "Raid", kinds.Raid }, { "Dungeons", kinds.Activities }, { "World", kinds.World } }) do
						for _, slot in ipairs(w and w.vault[row[2]] or {}) do
							local done = slot.progress >= slot.threshold
							addLine(tip, row[1], done and "|cff52b788Unlocked|r" or ("%d of %d"):format(slot.progress, slot.threshold))
						end
					end
					if w and w.claim then tip:AddLine("A Great Vault reward is waiting.", 1, 0.82, 0) end
				end,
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
				{ ns.Left(t.when, t.kind == "Mail"), t.when }, muted(t.kind), ns.Name(t.owner), t.what, muted(t.detail), char = t.owner, link = t.item,
			}
		end
	end
	return rows
end
view({
	key = "timers", title = "Timers",
	columns = { { "Time left", 100 }, { "Type", 100 }, { "Name", 150 }, { "What", 250 }, { "Details", 0 } },
	sort = 1,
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
		return table.concat(waiting, "     ")
	end,
})

view({
	key = "quests", title = "Quests", columns = { { "Quest", 420 }, { "Level", 80, "RIGHT" }, { "Who", 0 } }, sort = 1,
	rows = function()
		local quests, rows = {}, {}
		for _, c in ipairs(ns.Characters()) do
			for id, q in pairs(c.quests or {}) do
				quests[id] = quests[id] or { title = q.title, level = q.level or 0 }
				table.insert(quests[id], { owner = c, done = q.done })
			end
		end
		for _, q in pairs(quests) do
			local cell, tip = holders(q, function(e) return e.done and "|cff52b788Ready to turn in|r" or "In progress" end)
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
	key = "options", title = "Options", columns = { { "Option", 260 }, { "Setting", 120 }, { "What it does", 0 } },
	rows = function()
		local o = ns.options
		local function onOff(key) return o[key] and "|cff52b788On|r" or "|cff7f909bOff|r" end
		return {
			{ "Item counts in tooltips", onOff("tooltipCounts"), muted("Shows who has an item, and where"), click = toggle("tooltipCounts") },
			{ "Recipe details in tooltips", onOff("tooltipRecipes"), muted("Shows who knows a recipe or can craft an item"), click = toggle("tooltipRecipes") },
			{ "Login summary", onOff("loginAlerts"), muted("Lists expiring mail, vaults and cooldowns in chat"), click = toggle("loginAlerts") },
			{ "Mail warning", o.mailDays .. (o.mailDays == 1 and " day" or " days"), muted("How close to expiry mail must be to warn you"), click = cycle("mailDays", { 1, 3, 5, 7, 14 }) },
			{ "Minimap button", onOff("minimap"), muted("Drag the button to move it"), click = toggle("minimap", function() ns.UpdateMinimapButton() end) },
			{ "Hidden characters", o.showHidden and "Shown" or "Hidden", muted("Right-click a character to hide it"), click = toggle("showHidden") },
			{ "Window size", ("%d%%"):format(o.scale * 100), muted("Click to step through sizes"), click = cycle("scale", { 0.8, 0.9, 1, 1.1, 1.25 }, function() ns.UpdateScale() end) },
			{ "Export characters", "Open", muted("Copy your characters to another account"), click = function() ns.ShowExport() end },
			{ "Import characters", "Open", muted("Add characters from another account"), click = function() ns.ShowImport() end },
			{ "Error report", "Open", muted("Details to paste into a bug report; no names included"), click = function() SlashCmdList.RETINUE("report") end },
		}
	end,
	footer = function() return "Retinue " .. ns.version end,
})
