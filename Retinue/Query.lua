-- Queries: questions asked of the saved records. Shared by the window and tooltips.
-- Nothing here reads the game's live state apart from the clock and item names.
local _, ns = ...

-- Remembers fn's answer until the data next changes.
function ns.Cached(fn)
	local revision, answers = nil, {}
	return function(key)
		if revision ~= ns.revision then revision, answers = ns.revision, {} end
		key = key or ""
		if answers[key] == nil then answers[key] = fn(key) end
		return answers[key]
	end
end

---------------------------------------------------------------------------------------------
-- Formatting

function ns.Gold(copper)
	copper = copper or 0
	if copper >= 10000 then return BreakUpLargeNumbers(math.floor(copper / 10000)) .. "|cffffd100g|r" end
	return C_CurrencyInfo.GetCoinTextureString(copper)
end

function ns.Span(seconds)
	seconds = math.max(0, seconds or 0)
	local days, hours = math.floor(seconds / 86400), math.floor(seconds % 86400 / 3600)
	if days > 0 then return ("%dd %dh"):format(days, hours) end
	if hours > 0 then return ("%dh %dm"):format(hours, math.floor(seconds % 3600 / 60)) end
	return ("%dm"):format(math.floor(seconds / 60))
end

-- The largest unit is enough for "how long ago".
function ns.Ago(when)
	local seconds = math.max(0, GetServerTime() - (when or 0))
	for _, unit in ipairs({ { 86400, "day" }, { 3600, "hour" }, { 60, "minute" } }) do
		local n = math.floor(seconds / unit[1])
		if n > 0 then return ("%d %s%s ago"):format(n, unit[2], n == 1 and "" or "s") end
	end
	return "Just now"
end

-- Time until something, highlighted when it's close if that's worth a warning.
function ns.Left(when, warn)
	local left = when - GetServerTime()
	if left <= 0 then return "|cffe0703aover|r" end
	if warn and left < ns.options.mailDays * 86400 then return "|cffffd100" .. ns.Span(left) .. "|r" end
	return ns.Span(left)
end

local function classColor(class)
	local color = class and RAID_CLASS_COLORS[class]
	return color and color.colorStr or "ffc9d3d9"
end

-- The realm is shown only for characters who share a name with another.
local sharedNames = ns.Cached(function()
	local count = {}
	for _, c in pairs(ns.db.chars) do
		if c.name then count[c.name] = (count[c.name] or 0) + 1 end
	end
	return count
end)

function ns.Name(owner)
	if not owner.class then   -- a bank
		local text = owner.name or "?"
		if owner.guild then text = "<" .. text .. ">" end
		return "|cff7fb8a8" .. text .. "|r"
	end
	local text = ("|c%s%s|r"):format(classColor(owner.class), owner.name or "?")
	if (sharedNames()[owner.name] or 0) > 1 then text = text .. "|cff7f909b-" .. (owner.realm or "?") .. "|r" end
	return text
end

function ns.ItemLabel(id)
	local known = ns.db.items[id] or {}
	local name = C_Item.GetItemNameByID(id) or known.name or ("Item " .. id)
	local quality = known.quality or C_Item.GetItemQualityByID(id) or 1
	local color = ITEM_QUALITY_COLORS[quality]
	return (color and color.hex or "|cffffffff") .. name .. "|r", name, quality
end

function ns.RecipeName(id)
	local known = ns.db.recipes[id]
	return known and known.name or C_Spell.GetSpellName(id) or ("Recipe " .. id)
end

---------------------------------------------------------------------------------------------
-- Owners

local function inScope(char)
	if char.hidden and not ns.options.showHidden then return false end
	local scope = ns.options.scope
	if scope == "realm" then return char.realm == GetRealmName() end
	local group = scope:match("^group:(.+)")
	return not group or char.group == group
end

-- Characters in the current filter, most recently played first.
ns.Characters = ns.Cached(function()
	local list = {}
	for guid, char in pairs(ns.db.chars) do
		if char.name and char.level and inScope(char) then
			list[#list + 1] = char
			char.guid = guid
		end
	end
	table.sort(list, function(a, b)
		if (a.seen or 0) ~= (b.seen or 0) then return (a.seen or 0) > (b.seen or 0) end
		return a.guid < b.guid
	end)
	return list
end)

-- Everything that can hold items: those characters, the Warband bank and guild banks.
ns.Owners = ns.Cached(function()
	local list = {}
	for _, char in ipairs(ns.Characters()) do list[#list + 1] = char end
	for _, bank in pairs(ns.db.banks) do
		if not bank.hidden then list[#list + 1] = bank end
	end
	return list
end)

ns.Groups = ns.Cached(function()
	local seen, list = {}, {}
	for _, char in pairs(ns.db.chars) do
		if char.group and not seen[char.group] then
			seen[char.group] = true
			list[#list + 1] = char.group
		end
	end
	table.sort(list)
	return list
end)

---------------------------------------------------------------------------------------------
-- Items

local STORE_NAMES = { bags = "Bags", bank = "Bank", mail = "Mail", auctions = "Auctions", gear = "Worn" }
local STORE_ORDER = { "gear", "bags", "bank", "mail", "auctions" }

local function storeName(key) return STORE_NAMES[key] or key:gsub("^tab", "Tab ") end

-- How many of an item each owner has, and where: total, { { owner, count, places }, ... }
function ns.CountItem(id)
	local total, holders = 0, {}
	for _, owner in ipairs(ns.Owners()) do
		local count, places = 0, {}
		local function look(key)
			local store = owner.store and owner.store[key]
			local n = store and store.items and store.items[id]
			if n then
				count = count + n
				places[#places + 1] = storeName(key) .. " " .. n
			end
		end
		if owner.class then
			for _, key in ipairs(STORE_ORDER) do look(key) end
		else
			for key in pairs(owner.store) do look(key) end
			table.sort(places)
		end
		if count > 0 then
			total = total + count
			holders[#holders + 1] = { owner = owner, count = count, places = table.concat(places, ", ") }
		end
	end
	table.sort(holders, function(a, b) return a.count > b.count end)
	return total, holders
end

-- Every item id anyone holds.
ns.AllItems = ns.Cached(function()
	local ids = {}
	for _, owner in ipairs(ns.Owners()) do
		for _, store in pairs(owner.store or {}) do
			for id in pairs(store.items or {}) do ids[id] = true end
		end
	end
	return ids
end)

---------------------------------------------------------------------------------------------
-- Recipes

-- Who knows a recipe, and who has the profession but doesn't. Characters whose profession
-- window hasn't been opened yet are in neither list, because the answer isn't known.
function ns.WhoKnows(recipe, profession)
	local knows, lacks = {}, {}
	for _, char in ipairs(ns.Characters()) do
		local book = char.recipes and char.recipes[profession]
		if book then table.insert(book[recipe] and knows or lacks, char) end
	end
	return knows, lacks
end

-- Each material of a recipe: { name, needed, owned, item }. Owned counts every quality, everywhere in
-- the current filter. The second result is how many times it could be made from all that.
function ns.Materials(id)
	local recipe, list, times = ns.db.recipes[id], {}, nil
	for _, m in pairs(recipe and recipe.mats or {}) do
		if m[1] then
			local owned = 0
			for _, item in ipairs(m) do owned = owned + ns.CountItem(item) end
			local name = C_Item.GetItemNameByID(m[1]) or m.name
			list[#list + 1] = { name = name or ("Item " .. m[1]), needed = m.n, owned = owned, item = m[1] }
			if m.n > 0 then times = math.min(times or math.huge, math.floor(owned / m.n)) end
		elseif m.currency then
			local info = C_CurrencyInfo.GetCurrencyInfo(m.currency)
			list[#list + 1] = { name = info and info.name or ("Currency " .. m.currency), needed = m.n }
			times = 0   -- who could pay it depends on the character, so don't promise anything
		end
	end
	return list, times or 0
end

-- Two indexes, because every item tooltip needs the first and only recipes need the second,
-- which is much bigger.
local recipesByItem = ns.Cached(function()
	local index = {}
	for id, recipe in pairs(ns.db.recipes) do
		if recipe.item then index[recipe.item] = id end
	end
	return index
end)
local recipesByName = ns.Cached(function(profession)
	local index = {}
	for _, id in ipairs(ns.db.catalog[profession] or {}) do index[ns.RecipeName(id):lower()] = id end
	for id, recipe in pairs(ns.db.recipes) do
		if recipe.prof == profession and recipe.name then index[recipe.name:lower()] = id end
	end
	return index
end)
function ns.RecipeForItem(item) return recipesByItem()[item] end
function ns.RecipeNamed(name, profession) return recipesByName(profession)[name:lower()] end

function ns.NameList(chars, limit)
	local names = {}
	for i, char in ipairs(chars) do
		if limit and i > limit then
			names[#names + 1] = ("and %d more"):format(#chars - limit)
			break
		end
		names[#names + 1] = ns.Name(char)
	end
	return table.concat(names, ", ")
end

---------------------------------------------------------------------------------------------
-- Estimates for characters who are logged out

-- Rested XP grows by 5% of a level every 8 hours in an inn or city, a quarter of that
-- elsewhere, up to one and a half levels. Returns the share of a level, 0 to 1.5.
function ns.Rested(char)
	if char.capped or (char.xpMax or 0) == 0 then return nil end
	local rate = 0.05 / 28800 * (char.resting and 1 or 0.25)
	local away = char == ns.me and 0 or GetServerTime() - (char.seen or GetServerTime())
	return math.min(1.5, (char.rested or 0) / char.xpMax + away * rate)
end

-- Concentration now, its maximum, and when it will be full.
function ns.Concentration(conc)
	if not conc.at or (conc.max or 0) == 0 then return nil end
	local now, rate = GetServerTime(), conc.perSecond or 0
	local amount = math.min(conc.max, conc.amount + (now - conc.at) * rate)
	return math.floor(amount), conc.max, rate > 0 and conc.at + math.ceil((conc.max - conc.amount) / rate) or nil
end

-- This week's record, or, after a reset, only what carries over: an unclaimed reward.
function ns.Weekly(char)
	local w = char.weekly
	if not w then return nil end
	if w.resets > GetServerTime() then return w end
	local earned = w.claim
	for _, row in pairs(w.vault) do
		for _, slot in pairs(row) do earned = earned or slot.progress >= slot.threshold end
	end
	return { vault = {}, claim = earned or nil, rating = w.rating, stale = true }
end

-- Everything with a clock on it: { kind, owner, what, when, detail, link }
ns.Timers = ns.Cached(function()
	local list = {}
	local function add(kind, owner, what, when, detail, item)
		list[#list + 1] = { kind = kind, owner = owner, what = what, when = when, detail = detail, item = item }
	end
	local now = GetServerTime()
	for _, char in ipairs(ns.Characters()) do
		for _, mail in ipairs(char.mail or {}) do
			local count, only = 0, nil
			for id, n in pairs(mail.items) do count, only = count + n, id end
			local detail = {}
			if count > 0 then detail[#detail + 1] = count == 1 and "1 item" or count .. " items" end
			if (mail.money or 0) > 0 then detail[#detail + 1] = ns.Gold(mail.money) end
			if (mail.cod or 0) > 0 then detail[#detail + 1] = "pay " .. ns.Gold(mail.cod) end
			add("Mail", char, (mail.subject or "") ~= "" and mail.subject or "(no subject)", mail.expires,
				table.concat(detail, ", ") .. (mail.sender and " from " .. mail.sender or ""), only)
		end
		for key, kind in pairs({ auctions = "Auction", bids = "Bid" }) do
			for _, a in ipairs(char[key] or {}) do
				add(kind, char, ns.ItemLabel(a.id) .. (a.count > 1 and " x" .. a.count or ""), a.expires,
					(a.sold and "|cff52b788Sold|r " or "") .. ns.Gold(a.price), a.id)
			end
		end
		for _, lock in ipairs(char.locks or {}) do
			if lock.expires > now then
				local progress = (lock.total or 0) > 0 and (" %d/%d"):format(lock.done, lock.total) or ""
				add("Lockout", char, lock.name, lock.expires, (lock.difficulty or "") .. progress)
			end
		end
		for id, ready in pairs(char.cooldowns or {}) do
			add("Cooldown", char, ns.RecipeName(id), ready, ready <= now and "|cff52b788Ready|r" or "Crafting cooldown")
		end
		for profession, conc in pairs(char.concentration or {}) do
			local amount, max, full = ns.Concentration(conc)
			if amount then
				add("Cooldown", char, profession .. " concentration", full or now, ("%d / %d"):format(amount, max))
			end
		end
	end
	return list
end)

---------------------------------------------------------------------------------------------
-- Login summary

function ns.PrintAlerts(always)
	local now, soon = GetServerTime(), ns.options.mailDays * 86400
	local mail, vault, ready = {}, {}, 0
	for _, char in ipairs(ns.Characters()) do
		local first
		for _, m in ipairs(char.mail or {}) do
			if m.expires - now < soon and (next(m.items) or (m.money or 0) > 0) then
				first = math.min(first or m.expires, m.expires)
			end
		end
		if first then mail[#mail + 1] = ns.Name(char) .. " (" .. ns.Left(first, true) .. ")" end
		local weekly = ns.Weekly(char)
		if weekly and weekly.claim then vault[#vault + 1] = char end
		for _, when in pairs(char.cooldowns or {}) do
			if when <= now and char ~= ns.me then ready = ready + 1 end
		end
	end
	if #mail > 0 then ns.Print("Mail running out: " .. table.concat(mail, ", ")) end
	if #vault > 0 then ns.Print("Great Vault waiting: " .. ns.NameList(vault, 8)) end
	if ready > 0 then ns.Print(("%d crafting cooldown%s ready on other characters."):format(ready, ready == 1 and "" or "s")) end
	if always and #mail + #vault + ready == 0 then ns.Print("Nothing needs your attention.") end
end
