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

-- Every character's bags, bank, mail and so on, then the banks they share. An item kept in two
-- places has a row in each.
local function itemsByOwner()
	local rows, known = {}, {}
	for position, owner in ipairs(ns.Owners()) do
		-- Whoever you're playing comes first, then the rest by when they were last played.
		local section = { ns.Name(owner), owner == ns.me and 0 or position }
		for _, container in ipairs(ns.Containers(owner)) do
			local group = { container.name, container.order }
			for id, count in pairs(container.items) do
				local item = known[id]
				if not item then   -- the same item is often in many hands
					local label, name = ns.ItemLabel(id)
					local _, kind = C_Item.GetItemInfoInstant(id)
					item = { label = { label, name }, kind = kind or "Other", icon = C_Item.GetItemIconByID(id),
						link = ns.db.items[id] and ns.db.items[id].link or id }
					known[id] = item
				end
				rows[#rows + 1] = {
					item.label, { BreakUpLargeNumbers(count), count }, muted(item.kind),
					section = section, group = group, icon = item.icon, link = item.link, find = owner.name .. " " .. container.name,
				}
			end
		end
	end
	return rows
end

local function itemsByItem()
	local held = {}
	for _, owner in ipairs(ns.Owners()) do
		local mine = {}
		for key, store in pairs(owner.store or {}) do
			for id, n in pairs(key ~= "gear" and store.items or {}) do mine[id] = (mine[id] or 0) + n end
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
				local _, list = ns.CountItem(id, true)
				return ownerRows(list, function(e) return BreakUpLargeNumbers(e.count), muted(e.places) end)()
			end,
			icon = C_Item.GetItemIconByID(id), link = ns.db.items[id] and ns.db.items[id].link or id,
			section = { kind or "Other", class or 99 }, find = kind,
		}
	end
	return rows
end

view({
	key = "items", title = "Items", hint = "Item, character or place", icons = true, closed = true,
	columns = { { "Item", 420 }, { "Count", 110, "RIGHT" }, { "Type", 0 } }, sort = 1, rows = itemsByOwner,
	modes = {
		{ "By character" },
		{ "By item", icons = true, closed = true, columns = { { "Item", 420 }, { "Total", 110, "RIGHT" }, { "Held by", 0 } }, sort = 1, rows = itemsByItem },
	},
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
	columns = { { "Name", 220 }, { "Spec", 170 }, { "Hero talents", 200 }, { "Loadout", 0 } },
	sort = 1,
	footer = function() return "Click a character to see the talent tree and import code." end,
	rows = function()
		local rows = {}
		for i, c in ipairs(ns.Characters()) do
			local build = c.build
			rows[i] = {
				ns.Name(c), build and build.specName or c.spec or "", build and build.hero or "",
				build and (build.name or "") or "|cff7f909bLog in to record|r", char = c, find = c.class, key = c.guid,
				inside = build and { title = ns.Name(c) .. "  " .. build.specName, kind = "tree", draw = function(canvas) ns.DrawTree(canvas, c) end },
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

local DO = "|cff52b788%s|r"   -- a line that does something when clicked

-- What you can do with a recipe, for the end of its children.
local function addActions(rows, id)
	local recipe = ns.db.recipes[id]
	if not recipe then return end
	if recipe.mats then
		local times = ns.db.shopping[id]
		rows[#rows + 1] = { DO:format(times and ("On the shopping list x%d. Change..."):format(times) or "Add to shopping list..."), "", "", "", click = function()
			ns.Dialog(ns.RecipeName(id), "How many times do you want to make it? Type 0 to take it off the list.", tostring(ns.db.shopping[id] or 1), function(text)
				ns.SetShopping(id, strtrim(text))
			end)
		end }
	end
	local mine = ns.me.recipes and ns.me.recipes[recipe.prof]
	if mine and mine[id] then
		rows[#rows + 1] = { DO:format("Open in the profession window"), "", "", "", click = function()
			if InCombatLockdown() then return ns.Print("Wait until you're out of combat.") end
			C_TradeSkillUI.OpenRecipe(id)
		end }
	end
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
			name, holders(list), missing and (ns.db.sources[id] or ""):gsub("\n", "   ") or nil, section = { profession, 0 }, find = profession, key = id,
			group = not missing and { known and known.tier or "Other", known and known.tier and 0 or 1 } or nil,
			icon = known and known.item and known.item > 0 and C_Item.GetItemIconByID(known.item) or nil,
			link = known and known.item,
			children = function()
				local all = {}
				for _, char in ipairs(knows) do all[#all + 1] = { owner = char, text = "|cff52b788Known|r" } end
				for _, char in ipairs(lacks) do all[#all + 1] = { owner = char, text = muted("Not known") } end
				local rows = ownerRows(all, function(e) return e.text end)()
				if missing then
					local at = 1
					for line in (ns.db.sources[id] or ""):gmatch("[^\n]+") do
						table.insert(rows, at, { muted("Where"), line, detail = true })
						at = at + 1
					end
				end
				for _, row in ipairs(materialRows(id, function(m, owned) return { m.needed .. " x " .. m.name, owned } end)) do rows[#rows + 1] = row end
				addActions(rows, id)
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

local SKILL_UP = { [0] = "|cffff8040Skill-up|r", "|cffffff00Likely skill-up|r", "|cff40c040Small chance|r" }   -- the game's own colors
local FIRST = "|cffffd100First craft|r"

-- What's still worth making for its own sake: "First craft", "Skill-up" or both.
local function worth(char, profession, id)
	local todo = char.todo and char.todo[profession] or {}
	local first, skill = todo.first and todo.first[id], todo.skill and SKILL_UP[todo.skill[id]]
	if first and skill then return FIRST .. " + " .. "|cffff8040skill|r" end
	return first and FIRST or skill or ""
end

local function bookRows(ids, char, profession)
	return function()
		local rows = {}
		for i, id in ipairs(ids) do
			local recipe = ns.db.recipes[id] or {}
			local _, times = ns.Materials(id)
			rows[i] = {
				ns.RecipeName(id), worth(char, profession, id), "", times > 0 and muted("Materials for " .. BreakUpLargeNumbers(times)) or "",
				key = id, link = recipe.item,
				children = function()
					local list = materialRows(id, function(m, owned) return { m.name, m.needed .. " needed", owned, "" } end)
					addActions(list, id)
					return list
				end,
			}
		end
		table.sort(rows, function(a, b)
			if a[1] ~= b[1] then return a[1] < b[1] end
			return a.key < b.key
		end)
		return rows
	end
end

-- The same recipes under the game's own categories, unless there's only one.
local function categoryRows(ids, char, profession)
	return function()
		local groups, names = {}, {}
		for _, id in ipairs(ids) do
			local recipe = ns.db.recipes[id] or {}
			local name = recipe.cat or ""
			if not groups[name] then
				groups[name] = { order = recipe.cat and recipe.order or 9999 }
				names[#names + 1] = name
			end
			table.insert(groups[name], id)
		end
		if #names == 1 then return bookRows(ids, char, profession)() end
		table.sort(names, function(a, b)
			if groups[a].order ~= groups[b].order then return groups[a].order < groups[b].order end
			return a < b
		end)
		local rows = {}
		for i, name in ipairs(names) do
			rows[i] = { name ~= "" and name or "Other", "", tostring(#groups[name]), "", key = "cat:" .. name, children = bookRows(groups[name], char, profession) }
		end
		return rows
	end
end

local function professionChildren(list, profession)
	return function()
		local rows = {}
		for i, e in ipairs(list) do
			local p, tiers = e.skill, {}
			local known = knownByTier(e.owner, profession)
			local function book(name, title, skill, points)
				local ids = known[name]
				tiers[#tiers + 1] = { title, skill, ids and tostring(#ids) or "", (points or 0) > 0 and ("|cffffd100%d knowledge to spend|r"):format(points) or "",
					key = "tier:" .. name, children = ids and categoryRows(ids, e.owner, profession) or nil, long = true }
				known[name] = nil
			end
			for _, tier in ipairs(p.tiers or {}) do book(tier.name, tier.name, tier.rank .. " / " .. tier.max, tier.points) end
			local others = {}
			for name in pairs(known) do others[#others + 1] = name end
			table.sort(others, function(a, b) return a > b end)   -- the unnamed one goes last
			for _, name in ipairs(others) do book(name, name ~= "" and name or "Recipes", "") end
			if not p.scanned then detail(tiers, "Recipes", "Open this profession's window on the character to record them") end
			local points = ns.Knowledge(p)
			rows[i] = {
				ns.Name(e.owner) .. (points > 0 and ("  |cffffd100%d knowledge|r"):format(points) or ""), ("%d / %d"):format(p.rank or 0, p.max or 0), p.scanned and tostring(e.recipes) or "",
				e.concentration and ("%d / %d"):format(e.concentration, e.concentrationMax) or "",
				char = e.owner, key = e.owner.guid, children = tiers[1] and function() return tiers end or nil,
			}
		end
		return rows
	end
end
-- Everything someone can make with what you own between you.
local function readyRows()
	local rows = {}
	for id, recipe in pairs(ns.db.recipes) do
		local _, times = ns.Materials(id)
		local knows = times > 0 and ns.WhoKnows(id, recipe.prof) or {}
		if knows[1] then
			local list = {}
			for i, char in ipairs(knows) do list[i] = { owner = char } end
			rows[#rows + 1] = {
				ns.RecipeName(id), { BreakUpLargeNumbers(times), times }, holders(list), key = id, find = recipe.prof, link = recipe.item,
				section = { recipe.prof, 0 }, group = { recipe.tier or "Other", recipe.tier and 0 or 1 },
				icon = recipe.item and recipe.item > 0 and C_Item.GetItemIconByID(recipe.item) or nil,
				children = function()
					local out = materialRows(id, function(m, owned) return { m.needed .. " x " .. m.name, "", owned } end)
					addActions(out, id)
					return out
				end,
			}
		end
	end
	return rows
end

-- First crafts not done yet and recipes that can still raise someone's skill.
local function worthRows()
	local found, rows = {}, {}
	for _, char in ipairs(ns.Characters()) do
		for profession, todo in pairs(char.todo or {}) do
			local function add(id, kind)
				local recipe = ns.db.recipes[id]
				if not recipe or not (char.recipes[profession] or {})[id] then return end
				found[id] = found[id] or { first = {}, skill = {}, all = {}, recipe = recipe, prof = profession }
				local entry, all = { owner = char }, found[id].all
				table.insert(found[id][kind], entry)
				if not all[#all] or all[#all].owner ~= char then all[#all + 1] = entry end
			end
			local ids = {}
			for id in pairs(todo.first or {}) do ids[id] = true end
			for id in pairs(todo.skill or {}) do ids[id] = true end
			for id in pairs(ids) do
				if todo.first and todo.first[id] then add(id, "first") end
				if todo.skill and todo.skill[id] then add(id, "skill") end
			end
		end
	end
	for id, f in pairs(found) do
		rows[#rows + 1] = {
			ns.RecipeName(id), holders(f.first), holders(f.skill), key = id, find = f.prof, link = f.recipe.item,
			section = { f.prof, 0 }, group = { f.recipe.tier or "Other", f.recipe.tier and 0 or 1 },
			icon = f.recipe.item and f.recipe.item > 0 and C_Item.GetItemIconByID(f.recipe.item) or nil,
			children = function()
				local out = ownerRows(f.all, function(e) return worth(e.owner, f.prof, id) end)()
				for _, row in ipairs(materialRows(id, function(m, owned) return { m.needed .. " x " .. m.name, owned } end)) do out[#out + 1] = row end
				addActions(out, id)
				return out
			end,
		}
	end
	return rows
end

local function shoppingRows()
	local list, rows = ns.Shopping(), {}
	for _, m in ipairs(list.materials) do
		local owned = m.owned and BreakUpLargeNumbers(m.owned) or ""
		rows[#rows + 1] = {
			m.name, { BreakUpLargeNumbers(m.needed), m.needed }, { owned, m.owned or 0 },
			{ not m.missing and "" or m.missing > 0 and ("|cffe0703a%s|r"):format(BreakUpLargeNumbers(m.missing)) or DO:format("Have them"), m.missing or 0 },
			section = { "Materials", 1 }, key = "m" .. (m.item or m.name), link = m.item, icon = m.item and C_Item.GetItemIconByID(m.item) or nil,
			children = m.item and function()
				local out, recipe = {}, nil
				for _, item in ipairs(m.ids) do
					recipe = recipe or ns.RecipeForItem(item)
					local _, owners = ns.CountItem(item)
					for _, e in ipairs(owners) do
						out[#out + 1] = { ns.Name(e.owner), "", BreakUpLargeNumbers(e.count), muted(e.places), link = item, char = e.owner.class and e.owner or nil }
					end
				end
				local makers = recipe and ns.WhoKnows(recipe, ns.db.recipes[recipe].prof) or {}
				if makers[1] then detail(out, "Can be made by", ns.NameList(makers, 4)) end
				if not out[1] then detail(out, "Nobody has any", "") end
				return out
			end or nil,
		}
	end
	for _, r in ipairs(list.recipes) do
		local recipe = ns.db.recipes[r.id] or {}
		local knows = recipe.prof and ns.WhoKnows(r.id, recipe.prof) or {}
		rows[#rows + 1] = {
			ns.RecipeName(r.id), { "x" .. r.times, r.times }, "", knows[1] and ns.NameList(knows, 2) or "",
			section = { "Recipes", 2 }, key = "r" .. r.id, link = recipe.item, icon = recipe.item and recipe.item > 0 and C_Item.GetItemIconByID(recipe.item) or nil,
			children = function()
				local out = {}
				addActions(out, r.id)
				out[#out + 1] = { DO:format("Take it off the list"), "", "", "", click = function() ns.SetShopping(r.id, 0) end }
				return out
			end,
		}
	end
	return rows
end

view({
	key = "professions", title = "Professions", hint = "Search by profession or character",
	columns = { { "Profession", 360 }, { "Skill", 130, "RIGHT" }, { "Recipes known", 140, "RIGHT" }, { "Concentration", 0, "RIGHT" } }, sort = 1,
	modes = {
		{ "Skills" },
		{ "Known recipes", icons = true, closed = true, columns = { { "Recipe", 480 }, { "Known by", 0 } }, sort = 1, rows = function() return recipeRows(false) end },
		{ "Missing recipes", icons = true, closed = true, columns = { { "Recipe", 300 }, { "Not known by", 170 }, { "Where to get it", 0 } }, sort = 1, rows = function() return recipeRows(true) end },
		{ "Can make now", icons = true, closed = true, columns = { { "Recipe", 400 }, { "Times", 90, "RIGHT" }, { "Can be made by", 0 } }, sort = 1, rows = readyRows,
			empty = "Nothing you know can be made with what you own. Open each profession's window once to record its recipes.",
			footer = function() return "Counts materials on every character and bank, so some may need moving first" end },
		{ "Worth making", icons = true, closed = true, columns = { { "Recipe", 400 }, { "First craft for", 200 }, { "Skill-up for", 0 } }, sort = 1, rows = worthRows,
			empty = "No first crafts or skill-ups recorded. Open each profession's window to check for them.",
			footer = function() return "As of the last time each profession's window was open" end },
		{ "Shopping list", icons = true, columns = { { "Item", 360 }, { "Needed", 90, "RIGHT" }, { "Owned", 90, "RIGHT" }, { "Still to get", 0, "RIGHT" } }, sort = 1, rows = shoppingRows,
			empty = "The shopping list is empty. Open a recipe on one of the other lists, then click Add to shopping list.",
			footer = function() return "Crafting something takes it off the list" end },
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
local gainRows

-- Reputation gained lately: today, yesterday, and the whole week including today.
local function gainsOf(days, id)
	local today, gains, any = ns.Today(), { 0, 0, 0 }, false
	for day, factions in pairs(days or {}) do
		local n, ago = factions[id], today - day
		if n and ago >= 0 and ago < 7 then
			any = true
			gains[3] = gains[3] + n
			if ago < 2 then gains[ago + 1] = gains[ago + 1] + n end
		end
	end
	return any and gains or nil
end

local function gainCell(n)
	if n == 0 then return { "", 0 } end
	return { (n > 0 and "|cff52b788+%s|r" or "|cffe0703a-%s|r"):format(BreakUpLargeNumbers(math.abs(n))), n }
end

function gainRows()
	local rows = {}
	for id, info in pairs(ns.db.factions) do
		local sum, list = { 0, 0, 0 }, {}
		local function count(gains)
			for i = 1, 3 do sum[i] = sum[i] + gains[i] end
		end
		local shared = info.wide and gainsOf(ns.db.repDays, id)
		if shared then count(shared) end
		for _, c in ipairs(not info.wide and ns.Characters() or {}) do
			local gains = gainsOf(c.repDays, id)
			if gains then
				count(gains)
				list[#list + 1] = { owner = c, gains = gains }
			end
		end
		if shared or list[1] then
			rows[#rows + 1] = {
				info.name, gainCell(sum[1]), gainCell(sum[2]), gainCell(sum[3]), shared and muted("Whole account") or holders(list), key = id,
				children = list[1] and ownerRows(list, function(e) return gainCell(e.gains[1]), gainCell(e.gains[2]), gainCell(e.gains[3]), "" end) or nil,
			}
		end
	end
	return rows
end

view({
	key = "reputations", title = "Reputations", columns = { { "Faction", 330 }, { "Best standing", 200 }, { "Who", 0 } }, sort = 1, closed = "rest",
	modes = {
		{ "Standing" },
		{ "Gained", empty = "No reputation gained in the last week, as far as Retinue has seen.\nIt counts from the first time you log in with this version.", columns = { { "Faction", 330 }, { "Today", 110, "RIGHT" }, { "Yesterday", 110, "RIGHT" }, { "7 days", 110, "RIGHT" }, { "Who", 0 } }, sort = 1, rows = function() return gainRows() end },
	},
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
	key = "nodes", title = "Gathering", hint = "Search by zone or node", columns = { { "Zone", 360 }, { "Herbs", 110, "RIGHT" }, { "Ore", 110, "RIGHT" }, { "Last gathered", 0, "RIGHT" } }, sort = 1,
	empty = "Nothing gathered yet. Pick a herb or mine some ore, and it will be listed here\nand shown on the world map.",
	rows = function()
		local rows = {}
		for map, nodes in pairs(ns.db.nodes) do
			local count, last, names = { herb = 0, ore = 0 }, 0, {}
			for i, node in ipairs(nodes) do
				count[node.kind] = count[node.kind] + 1
				last = math.max(last, node.last)
				names[i] = node.name
			end
			local zone = ns.MapName(map)
			if nodes[1] then
				rows[#rows + 1] = {
					zone, { count.herb > 0 and tostring(count.herb) or "", count.herb }, { count.ore > 0 and tostring(count.ore) or "", count.ore }, { ns.Ago(last), last },
					key = map, find = table.concat(names, " "),
					inside = { title = zone, kind = "map", draw = function(canvas) ns.DrawNodeMap(canvas, map) end },
				}
			end
		end
		return rows
	end,
	footer = function() return "Click a zone to see its map" end,
})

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
		local NODES = { all = "|cff52b788Herbs and ore|r", herb = "|cff52b788Herbs|r", ore = "|cff52b788Ore|r", off = "|cff7f909bOff|r" }
		local POSITION = { game = "Game's choice", world = "|cff52b788Mouse, world|r", all = "|cff52b788Mouse, all|r" }
		local groups = {
			{ "Tooltips", {
				{ "Item counts", onOff("tooltipCounts"), muted("Shows who has an item, and where"), click = toggle("tooltipCounts") },
				{ "Recipe details", onOff("tooltipRecipes"), muted("Shows who knows a recipe or can craft an item"), click = toggle("tooltipRecipes") },
				{ "Shopping list", onOff("tooltipShopping"), muted("Shows how many more your shopping list needs"), click = toggle("tooltipShopping") },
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
				{ "Gathering on the map", NODES[o.mapNodes], muted("Shows places you've gathered on the world map"), click = cycle("mapNodes", { "all", "herb", "ore", "off" }) },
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
