-- Views: each page of the window, described as data. A view has columns and a function that
-- returns rows; Window.lua draws, searches and sorts them all the same way.
--
-- To stay readable, a cell holds one thing. Anything longer belongs in the row's children.
--
-- A row is a list of cells plus optional extras:
--   cell   "text" or { "text", sortValue }
--   section  { heading, order }: rows are grouped under headings that open and close. A view's
--          closed says how they start: true for all closed, "rest" for all but the first
--   children  function that returns more rows, shown underneath when the row is opened. They use
--          the same columns, so figures line up. Give the parent a key that stays the same.
--   detail  true for a child that is just a label and a value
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

local function detail(list, name, value, link)
	if value then list[#list + 1] = { muted(name), tostring(value), detail = true, link = link } end
end

local function characterDetails(char)
	return function()
		local list, bags = {}, char.store and char.store.bags
		detail(list, "Race", char.race)
		detail(list, "Guild", char.guild)
		detail(list, "Realm", char.realm)
		if not char.capped and (char.xpMax or 0) > 0 then detail(list, "Experience", ("%d%%"):format((char.xp or 0) / char.xpMax * 100)) end
		if char.played then detail(list, "Time played", ns.Span(char.played)) end
		if bags and bags.size then detail(list, "Bag space", ("%d of %d free"):format(bags.free or 0, bags.size)) end
		detail(list, "Location", char.zone)
		detail(list, "Hearthstone", char.bind)
		detail(list, "Group", char.group)
		detail(list, "Imported from", char.from)
		detail(list, "Options", "Right-click the character's name")
		return list
	end
end

-- "Who has it": names the first in the list and counts the rest. The full list is for children.
local function holders(list)
	local text = list[1] and ns.Name(list[1].owner) or ""
	if #list > 1 then text = text .. muted(("  +%d more"):format(#list - 1)) end
	local everyone = {}
	for i, entry in ipairs(list) do everyone[i] = entry.owner.name or "" end
	return { text, #list, find = table.concat(everyone, " ") }
end

-- One child row per entry: the owner's name, then whatever cells(entry) returns.
local function ownerRows(list, cells)
	return function()
		local rows = {}
		for i, entry in ipairs(list) do
			rows[i] = { ns.Name(entry.owner), cells(entry) }
			rows[i].char = entry.owner.class and entry.owner or nil
		end
		return rows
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
				char = c, key = c.guid, children = characterDetails(c), find = table.concat({ c.guild or "", c.group or "", c.realm or "", c.zone or "" }, " "),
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
	key = "items", title = "Items", hint = "Search by item or character", icons = true, closed = true,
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
			local _, kind, _, _, _, class = C_Item.GetItemInfoInstant(id)
			rows[#rows + 1] = {
				{ label, name }, { BreakUpLargeNumbers(item.total), item.total }, holders(item),
				key = id, children = function()
					local _, list = ns.CountItem(id)
					return ownerRows(list, function(e) return BreakUpLargeNumbers(e.count), muted(e.places) end)()
				end,
				icon = C_Item.GetItemIconByID(id), link = ns.db.items[id] and ns.db.items[id].link or id,
				section = { kind or "Other", class or 99 }, find = kind,
			}
		end
		return rows
	end,
	footer = function(shown) return ("%d items"):format(shown) end,
})

local SLOT_NAMES = { "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands", "Ring", "Ring",
	"Trinket", "Trinket", "Back", "Main hand", "Off hand", "Ranged", "Tabard" }
view({
	key = "gear", title = "Gear", sort = 3, descending = true,
	columns = { { "Name", 240 }, { "Spec", 200 }, { "Item level", 120, "RIGHT" }, { "Lowest piece", 0 } },
	rows = function()
		local rows = {}
		for i, c in ipairs(ns.Characters()) do
			local low
			for slot, piece in pairs(c.gear or {}) do
				local counts = slot ~= 4 and slot ~= 19 and piece.ilvl   -- not the shirt or tabard
				if counts and (not low or piece.ilvl < c.gear[low].ilvl or (piece.ilvl == c.gear[low].ilvl and slot < low)) then low = slot end
			end
			local row = {
				ns.Name(c), c.spec or "", { (c.ilvl or 0) > 0 and ("%.1f"):format(c.ilvl) or "", c.ilvl or 0 },
				{ low and (SLOT_NAMES[low] or "?") .. muted("  " .. c.gear[low].ilvl) or "", low and c.gear[low].ilvl or 0 }, char = c, key = c.guid,
			}
			row.children = function()
				local list = {}
				for slot = 1, 19 do
					local piece = c.gear and c.gear[slot]
					if piece then detail(list, SLOT_NAMES[slot], piece.link .. muted("   " .. (piece.ilvl or "")), piece.link) end
				end
				return list
			end
			rows[i] = row
		end
		return rows
	end,
})

view({
	key = "talents", title = "Talents", hint = "Search by class or spec",
	columns = { { "Name", 240 }, { "Spec", 220 }, { "Hero talents", 0 } },
	sort = 1,
	rows = function()
		local rows, patch = {}, select(4, GetBuildInfo())
		for i, c in ipairs(ns.Characters()) do
			local build = c.build
			local old = build and build.patch and build.patch ~= patch
			rows[i] = {
				ns.Name(c), build and build.specName or c.spec or "", build and build.hero or "", char = c, find = c.class,
				key = c.guid, children = function()
					local list = {}
					if not build then
						detail(list, "Talents", "Log in to this character to record them")
						return list
					end
					detail(list, "Loadout", build.name)
					for _, id in pairs(build.pvp or {}) do
						local talent = C_SpecializationInfo.GetPvpTalentInfo(id)
						detail(list, "PvP talent", talent and talent.name)
					end
					detail(list, "Import code", "|cff52b788Click to copy|r" .. (old and "  |cffffd100(older patch, so the game may not accept it)|r" or ""))
					list[#list].click = function()
						ns.Dialog(("%s: %s"):format(c.name, build.specName), "Press Ctrl+C (Cmd+C on a Mac) to copy. Then, on a character of the same class, "
							.. "open the talent window and choose Import from the loadout menu.", build.code)
					end
					return list
				end,
			}
		end
		return rows
	end,
})

local function materialRows(id, cells)
	local rows = {}
	for i, m in ipairs((ns.Materials(id))) do
		local owned = m.owned and (m.owned >= m.needed and "|cff52b788%s owned|r" or "|cffe0703a%s owned|r"):format(BreakUpLargeNumbers(m.owned)) or ""
		rows[i] = cells(m, owned)
		rows[i].link = m.item
	end
	return rows
end

local function recipeRows(missing)
	local rows = {}
	local function add(id, profession)
		local knows, lacks = ns.WhoKnows(id, profession)
		if #knows + #lacks == 0 or (missing and #lacks == 0) or (not missing and #knows == 0) then return end
		local known = ns.db.recipes[id]
		local name, list = ns.RecipeName(id), {}
		for i, char in ipairs(missing and lacks or knows) do list[i] = { owner = char } end
		rows[#rows + 1] = {
			name, holders(list), section = { profession, 0 }, find = profession, key = id,
			icon = known and known.item and known.item > 0 and C_Item.GetItemIconByID(known.item) or nil,
			link = known and known.item,
			children = function()
				local all = {}
				for _, char in ipairs(knows) do all[#all + 1] = { owner = char, text = "|cff52b788Known|r" } end
				for _, char in ipairs(lacks) do all[#all + 1] = { owner = char, text = muted("Not known") } end
				local rows = ownerRows(all, function(e) return e.text end)()
				for _, row in ipairs(materialRows(id, function(m, owned) return { m.needed .. " x " .. m.name, owned } end)) do rows[#rows + 1] = row end
				return rows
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

-- Professions first: each opens to the characters who have it, and each of those to their
-- skill in every expansion.
-- The recipes a character knows, grouped by expansion. Ones recorded before Retinue kept the
-- expansion are under "", until the profession's window is opened again.
local function knownByTier(char, profession)
	local tiers = {}
	for id in pairs(char.recipes and char.recipes[profession] or {}) do
		local recipe = ns.db.recipes[id] or {}
		local tier = recipe.tier or ""
		tiers[tier] = tiers[tier] or {}
		table.insert(tiers[tier], id)
	end
	return tiers
end

local function bookRows(ids)
	return function()
		local rows = {}
		for i, id in ipairs(ids) do
			local recipe = ns.db.recipes[id] or {}
			local _, times = ns.Materials(id)
			rows[i] = {
				ns.RecipeName(id), "", "", times > 0 and muted("Materials for " .. BreakUpLargeNumbers(times)) or "",
				key = id, link = recipe.item,
				children = recipe.mats and function()
					return materialRows(id, function(m, owned) return { m.name, m.needed .. " needed", owned, "" } end)
				end or nil,
			}
		end
		table.sort(rows, function(a, b)
			if a[1] ~= b[1] then return a[1] < b[1] end
			return a.key < b.key
		end)
		return rows
	end
end

local function professionChildren(list, profession)
	return function()
		local rows = {}
		for i, e in ipairs(list) do
			local p, tiers = e.skill, {}
			local known = knownByTier(e.owner, profession)
			local function book(name, title, skill)
				local ids = known[name]
				tiers[#tiers + 1] = { title, skill, ids and tostring(#ids) or "", "", key = "tier:" .. name, children = ids and bookRows(ids) or nil, long = true }
				known[name] = nil
			end
			for _, tier in ipairs(p.tiers or {}) do book(tier.name, tier.name, tier.rank .. " / " .. tier.max) end
			local others = {}
			for name in pairs(known) do others[#others + 1] = name end
			table.sort(others, function(a, b) return a > b end)   -- the unnamed one goes last
			for _, name in ipairs(others) do book(name, name ~= "" and name or "Recipes", "") end
			if not p.scanned then detail(tiers, "Recipes", "Open this profession's window on the character to record them") end
			rows[i] = {
				ns.Name(e.owner), ("%d / %d"):format(p.rank or 0, p.max or 0), p.scanned and tostring(e.recipes) or "",
				e.concentration and ("%d / %d"):format(e.concentration, e.concentrationMax) or "",
				char = e.owner, key = e.owner.guid, children = tiers[1] and function() return tiers end or nil,
			}
		end
		return rows
	end
end
view({
	key = "professions", title = "Professions", hint = "Search by profession or character",
	columns = { { "Profession", 360 }, { "Skill", 130, "RIGHT" }, { "Recipes known", 140, "RIGHT" }, { "Concentration", 0, "RIGHT" } }, sort = 1,
	modes = {
		{ "Skills" },
		{ "Known recipes", icons = true, closed = true, columns = { { "Recipe", 480 }, { "Known by", 0 } }, sort = 1, rows = function() return recipeRows(false) end },
		{ "Missing recipes", icons = true, closed = true, columns = { { "Recipe", 480 }, { "Not known by", 0 } }, sort = 1, rows = function() return recipeRows(true) end },
	},
	rows = function()
		local byName = {}
		for _, c in ipairs(ns.Characters()) do
			for name, p in pairs(c.profs or {}) do
				local entry = { owner = c, skill = p, recipes = 0 }
				for _ in pairs(c.recipes and c.recipes[name] or {}) do entry.recipes = entry.recipes + 1 end
				local conc = c.concentration and c.concentration[name]
				if conc then entry.concentration, entry.concentrationMax = ns.Concentration(conc) end
				byName[name] = byName[name] or {}
				table.insert(byName[name], entry)
				byName[name].primary = byName[name].primary or p.primary
			end
		end
		local rows = {}
		for name, list in pairs(byName) do
			table.sort(list, function(a, b)
				if (a.skill.rank or 0) ~= (b.skill.rank or 0) then return (a.skill.rank or 0) > (b.skill.rank or 0) end
				return (a.owner.name or "") < (b.owner.name or "")
			end)
			local names = {}
			for i, e in ipairs(list) do names[i] = e.owner.name or "" end
			local best = list[1].skill.rank or 0
			rows[#rows + 1] = {
				{ name .. muted(("  %d character%s"):format(#list, #list == 1 and "" or "s")), name }, { muted("Best " .. best), best }, "", "",
				key = name, section = list.primary and { "Main professions", 1 } or { "Other skills", 2 }, find = table.concat(names, " "),
				children = professionChildren(list, name),
			}
		end
		return rows
	end,
})

view({
	key = "currencies", title = "Currencies", columns = { { "Currency", 420 }, { "Total", 110, "RIGHT" }, { "Held by", 0 } }, sort = 1, icons = true, closed = "rest",
	rows = function()
		local rows, sectionOf = {}, sections(ns.db.currencies)
		for id, info in pairs(ns.db.currencies) do
			local list, total = {}, 0
			for _, c in ipairs(ns.Characters()) do
				local n = c.currencies and c.currencies[id] or 0
				if n > 0 then
					list[#list + 1] = { owner = c, count = n }
					total = total + n
				end
			end
			if total > 0 then
				table.sort(list, function(a, b) return a.count > b.count end)
				rows[#rows + 1] = {
					info.name, { BreakUpLargeNumbers(total), total }, holders(list),
					icon = info.icon, section = sectionOf(info), key = id,
					children = ownerRows(list, function(e) return BreakUpLargeNumbers(e.count) end),
				}
			end
		end
		return rows
	end,
	footer = function() return "Only currencies you can transfer between your characters" end,
})

local function standing(rep)
	return rep.label or _G["FACTION_STANDING_LABEL" .. rep.rank] or "?"
end
local function progress(rep)
	local text = (rep.max or 0) > 0 and ("%s / %s"):format(BreakUpLargeNumbers(rep.cur), BreakUpLargeNumbers(rep.max)) or ""
	return muted(text) .. (rep.reward and "  |cffffd100Reward waiting|r" or "")
end
view({
	key = "reputations", title = "Reputations", columns = { { "Faction", 330 }, { "Best standing", 200 }, { "Who", 0 } }, sort = 1, closed = "rest",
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
				rows[#rows + 1] = {
					info.name, { standing(best) .. (reward and "  |cffffd100Reward|r" or ""), best.rank + best.cur / math.max(best.max, best.cur + 1) },
					info.wide and muted("Whole account") or holders(list), section = sectionOf(info), key = id,
					children = info.wide and function()
						local lines = {}
						detail(lines, "Progress", progress(best))
						return lines
					end or ownerRows(list, function(e) return standing(e.rep), progress(e.rep) end),
				}
			end
		end
		return rows
	end,
})

-- Rewards unlocked in a Great Vault row, such as "2/3". The children have the progress.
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
				key = c.guid, children = function()
					local list, now = {}, GetServerTime()
					for _, row in ipairs({ { "Raid", kinds.Raid }, { "Dungeons", kinds.Activities }, { "World", kinds.World } }) do
						for slot, s in ipairs(w and w.vault[row[2]] or {}) do
							detail(list, ("%s, reward %d"):format(row[1], slot),
								s.progress >= s.threshold and "|cff52b788Unlocked|r" or ("%d of %d"):format(s.progress, s.threshold))
						end
					end
					for _, lock in ipairs(c.locks or {}) do
						if lock.expires > now then
							detail(list, "Locked to", lock.name .. muted(("  %s %s"):format(lock.difficulty or "",
								(lock.total or 0) > 0 and ("%d/%d"):format(lock.done, lock.total) or "")))
						end
					end
					if not list[1] then detail(list, "This week", "Nothing recorded") end
					return list
				end,
			}
		end
		return rows
	end,
	footer = function() return "Weekly reset in " .. ns.Span(C_DateAndTime.GetSecondsUntilWeeklyReset()) end,
})

local TIMER_SECTIONS = {
	Mail = { "Mail", 1 }, Auction = { "Auctions", 2 }, Bid = { "Bids", 3 }, Lockout = { "Lockouts", 4 }, Cooldown = { "Crafting", 5 },
}
view({
	key = "timers", title = "Timers",
	columns = { { "Time left", 130 }, { "Name", 170 }, { "What", 270 }, { "Details", 0 } }, sort = 1,
	rows = function()
		local rows = {}
		for i, t in ipairs(ns.Timers()) do
			rows[i] = {
				{ ns.Left(t.when, t.kind == "Mail"), t.when }, ns.Name(t.owner), t.what, muted(t.detail),
				char = t.owner, link = t.item, section = TIMER_SECTIONS[t.kind], find = t.kind,
			}
		end
		return rows
	end,
	footer = function()
		local waiting = {}
		for _, c in ipairs(ns.Characters()) do
			if (c.mailWaiting or 0) > 0 then waiting[#waiting + 1] = ("%s has %d more letters"):format(ns.Name(c), c.mailWaiting) end
		end
		return table.concat(waiting, "     ")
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
	key = "errors", title = "Errors", columns = { { "Addon", 150 }, { "Error", 480 }, { "Times", 60, "RIGHT" }, { "First seen", 0 } },
	empty = "No errors. That's good news.",
	rows = function()
		local now, before = ns.ErrorLog()
		local rows = {}
		for order, list in ipairs({ now, before }) do
			for _, e in ipairs(list) do
				rows[#rows + 1] = {
					e.addon, (e.warning and "Warning: " or "") .. e.message:gsub("%s+", " "):gsub("|", "||"), tostring(e.count), muted(e.time),
					section = { order == 1 and "This session" or "Earlier sessions", order },
					click = function() ns.Dialog("Error in " .. e.addon, "Press Ctrl+C (Cmd+C on a Mac) to copy. It may include character names.", ns.ErrorText(e)) end,
				}
			end
		end
		if rows[1] then
			rows[#rows + 1] = { "Clear the log", "", "", "", section = { "Tidy up", 3 }, click = function() ns.ClearErrors() end }
		end
		return rows
	end,
	footer = function()
		if C_AddOns.IsAddOnLoaded("!BugGrabber") then return "BugGrabber is on, and takes errors before they get here. Turn it off to use this page." end
		return "Click an error to read and copy all of it"
	end,
})

view({
	key = "options", title = "Options", columns = { { "Option", 260 }, { "Setting", 120 }, { "What it does", 0 } },
	rows = function()
		local o = ns.options
		local function onOff(key) return o[key] and "|cff52b788On|r" or "|cff7f909bOff|r" end
		local REPAIR = { off = "|cff7f909bOff|r", own = "|cff52b788Own gold|r", guild = "|cff52b788Guild first|r" }
		local POSITION = { game = "Game's choice", world = "|cff52b788Mouse, world|r", all = "|cff52b788Mouse, all|r" }
		local groups = {
			{ "Tooltips", {
				{ "Item counts", onOff("tooltipCounts"), muted("Shows who has an item, and where"), click = toggle("tooltipCounts") },
				{ "Recipe details", onOff("tooltipRecipes"), muted("Shows who knows a recipe or can craft an item"), click = toggle("tooltipRecipes") },
				{ "Appearances", onOff("tooltipAppearance"), muted("Shows whether you've collected an item's look"), click = toggle("tooltipAppearance") },
				{ "Players and creatures", onOff("unitTooltips"), muted("Class colors, item level, target, rating, mount"), click = toggle("unitTooltips") },
				{ "Position", POSITION[o.tooltipPosition], muted("Puts tooltips at the mouse, for the world or everything"), click = cycle("tooltipPosition", { "game", "world", "all" }) },
			} },
			{ "Merchants and mail", {
				{ "Sell junk", onOff("autoSell"), muted("Sells grey items at a merchant; hold Shift to skip"), click = toggle("autoSell") },
				{ "Repair", REPAIR[o.autoRepair], muted("Repairs at a merchant; hold Shift to skip"), click = cycle("autoRepair", { "off", "own", "guild" }) },
				{ "Tint known items", onOff("knownItems"), muted("Green recipes, mounts, pets and toys you already have"), click = toggle("knownItems") },
				{ "Mail to my characters", onOff("mailRecipients"), muted("Adds a menu of your characters to the To box"), click = toggle("mailRecipients") },
				{ "Mail warning", o.mailDays .. (o.mailDays == 1 and " day" or " days"), muted("How close to expiry mail must be to warn you"), click = cycle("mailDays", { 1, 3, 5, 7, 14 }) },
			} },
			{ "Getting around", {
				{ "Waypoints and arrow", onOff("waypoints"), muted("/way 45 63 adds one; right-click the arrow for more"), click = toggle("waypoints", function() ns.UpdateWaypoints() end) },
			} },
			{ "Retinue", {
				{ "Login summary", onOff("loginAlerts"), muted("Lists expiring mail, vaults and cooldowns in chat"), click = toggle("loginAlerts") },
				{ "Error notices", onOff("errorNotices"), muted("Says in chat when an addon has an error"), click = toggle("errorNotices", function() ns.UpdateErrorMark() end) },
				{ "Minimap button", onOff("minimap"), muted("Drag the button to move it"), click = toggle("minimap", function() ns.UpdateMinimapButton() end) },
				{ "Hidden characters", o.showHidden and "Shown" or "Hidden", muted("Right-click a character to hide it"), click = toggle("showHidden") },
				{ "Window size", ("%d%%"):format(o.scale * 100), muted("Click to step through sizes"), click = cycle("scale", { 0.8, 0.9, 1, 1.1, 1.25 }, function() ns.UpdateScale() end) },
				{ "Export characters", "Open", muted("Copy your characters to another account"), click = function() ns.ShowExport() end },
				{ "Import characters", "Open", muted("Add characters from another account"), click = function() ns.ShowImport() end },
				{ "Error report", "Open", muted("Details to paste into a bug report; no names included"), click = function() SlashCmdList.RETINUE("report") end },
			} },
		}
		local rows = {}
		for order, group in ipairs(groups) do
			for _, row in ipairs(group[2]) do
				row.section = { group[1], order }
				rows[#rows + 1] = row
			end
		end
		return rows
	end,
	footer = function() return "Retinue " .. ns.version end,
})
