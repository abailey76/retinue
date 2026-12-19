-- Sharing: move records between accounts by copying and pasting text.
--
-- SCHEMA documents every field of a saved record, and is also the filter that pasted text
-- must pass through. Anything not listed here, or of the wrong type, is dropped, so a
-- malformed or hostile paste can't put surprises into the database.
local _, ns = ...

local N, S, B = "number", "string", "boolean"
local ANY = "*"   -- any key

local ITEMS = { [ANY] = N }                                     -- item id -> count
local STORE = { size = N, free = N, items = ITEMS }
local AUCTION = { id = N, count = N, price = N, sold = B, expires = N }

local CHARACTER = {
	name = S, realm = S, class = S, race = S, faction = S, guild = S, spec = S, zone = S, bind = S,
	level = N, ilvl = N, money = N, played = N, seen = N,       -- times are server time, in seconds
	xp = N, xpMax = N, rested = N, resting = B, capped = B,
	store = { [ANY] = STORE },                                  -- bags, bank, mail, auctions, gear
	gear = { [ANY] = { link = S, ilvl = N } },                  -- by equipment slot
	mail = { [ANY] = { sender = S, subject = S, money = N, cod = N, expires = N, items = ITEMS } },
	mailWaiting = N,                                            -- letters the game hasn't listed yet
	auctions = { [ANY] = AUCTION }, bids = { [ANY] = AUCTION },
	currencies = { [ANY] = N },
	reps = { [ANY] = { rank = N, label = S, cur = N, max = N, reward = B, kind = S, total = N } },
	repDays = { [ANY] = { [ANY] = N } },                        -- day -> faction -> gained
	profs = { [ANY] = { rank = N, max = N, icon = N, primary = B, scanned = N,
		missing = { [ANY] = S },   -- expansions not learned
		tiers = { [ANY] = { name = S, rank = N, max = N, line = N, points = N } } } },   -- points: knowledge to spend
	recipes = { [ANY] = { [ANY] = B } },                        -- profession -> recipe id -> true
	todo = { [ANY] = { first = { [ANY] = B }, skill = { [ANY] = N } } },   -- first crafts left, and which can raise skill
	fish = { casts = N, caught = { [ANY] = { [ANY] = { n = N, last = N } } } },   -- map id -> item id
	cooldowns = { [ANY] = N },                                  -- recipe id -> when it's ready
	concentration = { [ANY] = { currency = N, amount = N, max = N, at = N, perSecond = N } },
	locks = { [ANY] = { name = S, difficulty = S, expires = N, done = N, total = N } },
	build = { spec = N, specName = S, name = S, code = S, hero = S, patch = N, pvp = { [ANY] = N },
		heroID = N, picks = { [ANY] = N }, chosen = { [ANY] = N } },   -- talent -> ranks, and which of a choice
	weekly = { vault = { [ANY] = { [ANY] = { progress = N, threshold = N, level = N } } },
		claim = B, keyLevel = N, keyName = S, rating = N, resets = N },
	-- Yours, never shared: group (S), hidden (B). Set on import: from (S).
}

-- Names for the ids above, so imported records can be read and searched.
local LOOKUPS = {
	items = { [ANY] = { name = S, quality = N, link = S } },
	recipes = { [ANY] = { name = S, prof = S, item = N, tier = S, cat = S, order = N,   -- its expansion and category
		mats = { [ANY] = { n = N, name = S, currency = N, [ANY] = N } } } },  -- item ids of any quality
	sources = { [ANY] = S },                                    -- recipe id -> where it's learned
	currencies = { [ANY] = { name = S, icon = N, group = S, order = N } },
	factions = { [ANY] = { name = S, wide = B, group = S, order = N } },
	trees = { [ANY] = { patch = N, nodes = { [ANY] = {          -- spec id -> talent id -> where it sits
		x = N, y = N, max = N, sub = N, side = N, kind = S, round = B, to = { [ANY] = N },
		e = { [ANY] = { id = N, spell = N, icon = N, name = S, max = N } } } } } },
}

-- Fields other code relies on being present. A record or entry missing one is dropped.
local REQUIRED = {
	[CHARACTER] = { "name", "realm", "class", "level" },
	[STORE] = { "items" },
	[AUCTION] = { "id", "count", "price", "expires" },
	[CHARACTER.gear[ANY]] = { "link" },
	[CHARACTER.mail[ANY]] = { "expires", "items" },
	[CHARACTER.reps[ANY]] = { "rank", "cur", "max" },
	[CHARACTER.profs[ANY].tiers[ANY]] = { "name", "rank", "max" },
	[CHARACTER.concentration[ANY]] = { "currency", "amount", "max", "at", "perSecond" },
	[CHARACTER.locks[ANY]] = { "name", "expires" },
	[CHARACTER.weekly] = { "vault", "resets" },
	[CHARACTER.weekly.vault[ANY][ANY]] = { "progress", "threshold" },
	[CHARACTER.build] = { "specName", "code" },
	[LOOKUPS.items[ANY]] = {},
	[LOOKUPS.recipes[ANY]] = { "name", "prof" },
	[LOOKUPS.recipes[ANY].mats[ANY]] = { "n" },
	[LOOKUPS.currencies[ANY]] = { "name" },
	[LOOKUPS.factions[ANY]] = { "name" },
	[LOOKUPS.trees[ANY]] = { "nodes" },
	[LOOKUPS.trees[ANY].nodes[ANY]] = { "x", "y", "max", "to", "e" },
	[LOOKUPS.trees[ANY].nodes[ANY].e[ANY]] = { "id" },
}

local MAX_TEXT = 400

local function clean(value, schema)
	if type(schema) == "string" then
		if type(value) ~= schema then return nil end
		if schema == N and (value ~= value or value == math.huge or value == -math.huge) then return nil end
		if schema == S then
			if #value > MAX_TEXT then return nil end
			-- Only item links may carry formatting codes; in other text they could draw pictures.
			if value:find("|", 1, true) and not value:find("^|c.-|H[%w]+:.-|h.-|h|r$") then value = value:gsub("|", "") end
		end
		return value
	end
	if type(value) ~= "table" then return nil end
	local out = {}
	for key, item in pairs(value) do
		local rule = schema[key]
		if rule == nil and key ~= ANY then rule = schema[ANY] end
		if rule and (type(key) == N or (type(key) == S and #key <= MAX_TEXT)) then out[key] = clean(item, rule) end
	end
	for _, key in ipairs(REQUIRED[schema] or {}) do
		if out[key] == nil then return nil end
	end
	return out
end
ns.CleanCharacter = function(value) return clean(value, CHARACTER) end

-- Dropped entries leave gaps, which would cut a list short when it's read in order.
local function closeGaps(char)
	for _, key in ipairs({ "mail", "auctions", "bids", "locks" }) do
		local list = {}
		for _, entry in pairs(char[key] or {}) do list[#list + 1] = entry end
		char[key] = list
	end
end

---------------------------------------------------------------------------------------------

local PREFIX = "RETINUE1:"

function ns.Export()
	local payload = { chars = {}, lookups = {} }
	for guid, char in pairs(ns.db.chars) do
		if not char.from and not char.hidden then payload.chars[guid] = clean(char, CHARACTER) end
	end
	for name, schema in pairs(LOOKUPS) do payload.lookups[name] = clean(ns.db[name], schema) end
	-- Names of things only a hidden character or a bank has would give them away.
	local used = { items = {}, recipes = {}, trees = {} }
	local function use(kind, ids) for id in pairs(ids or {}) do used[kind][id] = true end end
	for _, char in pairs(payload.chars) do
		for _, store in pairs(char.store or {}) do use("items", store.items) end
		for _, mail in pairs(char.mail or {}) do use("items", mail.items) end
		for _, key in ipairs({ "auctions", "bids" }) do
			for _, a in pairs(char[key] or {}) do used.items[a.id] = true end
		end
		for _, book in pairs(char.recipes or {}) do use("recipes", book) end
		if char.build and char.build.spec then used.trees[char.build.spec] = true end
	end
	used.sources = used.recipes
	for kind, ids in pairs(used) do
		for id in pairs(payload.lookups[kind]) do
			if not ids[id] then payload.lookups[kind][id] = nil end
		end
	end
	return PREFIX .. C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR(payload)))
end

-- Returns the number of characters added, or nil and a reason.
function ns.Import(text, label)
	text = (text or ""):gsub("%s", "")
	if text:sub(1, #PREFIX) ~= PREFIX then return nil, "That isn't text exported from Retinue." end
	local ok, payload = pcall(function()
		local packed = C_EncodingUtil.DecodeBase64(text:sub(#PREFIX + 1))
		return C_EncodingUtil.DeserializeCBOR(C_EncodingUtil.DecompressString(packed))
	end)
	if not ok or type(payload) ~= "table" or type(payload.chars) ~= "table" then
		return nil, "The text is damaged or incomplete. Copy all of it and try again."
	end

	local added = 0
	for guid, raw in pairs(payload.chars) do
		local mine = ns.db.chars[guid]
		-- Characters you've logged in to yourself are never overwritten.
		if type(guid) == "string" and guid:match("^Player%-") and not (mine and not mine.from) then
			local char = clean(raw, CHARACTER)
			if char then
				closeGaps(char)
				char.from = label or "another account"
				char.group, char.hidden = mine and mine.group, mine and mine.hidden
				ns.db.chars[guid] = char
				added = added + 1
			end
		end
	end
	for name, schema in pairs(LOOKUPS) do
		for id, entry in pairs(clean(type(payload.lookups) == "table" and payload.lookups[name] or {}, schema) or {}) do
			if ns.db[name][id] == nil then ns.db[name][id] = entry end
		end
	end
	ns.Touch()
	return added
end

function ns.ShowExport()
	local ok, text = pcall(ns.Export)
	if not ok then
		ns.errors.export = tostring(text)
		return ns.Print("The export didn't work. /ret report has the details.")
	end
	ns.Dialog("Export characters", "Press Ctrl+C (Cmd+C on a Mac) to copy, then use Import on the other account. "
		.. "This includes your characters' gold, items and mail subjects, so share it only with people you trust.", text)
end

function ns.ShowImport()
	ns.Dialog("Import characters", "Paste text exported from Retinue on another account, then click Accept.", "", function(text)
		local added, reason = ns.Import(text)
		if added then
			ns.Print(("Imported %d character%s."):format(added, added == 1 and "" or "s"))
		else
			ns.Print(reason)
		end
	end)
end
