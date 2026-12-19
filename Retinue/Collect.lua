-- Collectors: read the game, write the current character's record.
local _, ns = ...

local MAX_GEAR_SLOT = 19
local GUILD_BANK_SLOTS = 98

---------------------------------------------------------------------------------------------
-- Helpers

-- Remembers an item's name and quality so it can be searched while the game has it uncached.
local function noteItem(id, link, quality)
	local known = ns.db.items[id]
	if not known then
		known = {}
		ns.db.items[id] = known
	end
	local name = link and link:match("%[(.-)%]")
	if name and name ~= "" then
		known.name = strtrim((name:gsub("|A.-|a", ""):gsub("|T.-|t", "")))
	end
	known.name = known.name or C_Item.GetItemNameByID(id)
	known.quality = quality or known.quality
	if link then
		local _, _, _, equipLoc = C_Item.GetItemInfoInstant(id)
		if equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then known.link = link end
	end
end

local function newStore() return { size = 0, free = 0, items = {} } end

local function addItem(store, id, count, link, quality)
	store.items[id] = (store.items[id] or 0) + (count or 1)
	noteItem(id, link, quality)
end

local function readBag(store, bag)
	local size = C_Container.GetContainerNumSlots(bag) or 0
	if size == 0 then return end
	store.size = store.size + size
	store.free = store.free + (C_Container.GetContainerNumFreeSlots(bag) or 0)
	for slot = 1, size do
		local info = C_Container.GetContainerItemInfo(bag, slot)
		if info and info.itemID then
			addItem(store, info.itemID, info.stackCount, info.hyperlink, info.quality)
		end
	end
end

-- Lists in the game's own windows leave out whatever sits under a collapsed heading. When
-- that happens the old entries are kept, because "not listed" doesn't mean "gone".
local function keepHidden(old, new, sawCollapsed)
	if sawCollapsed then
		for key, value in pairs(old or {}) do
			if new[key] == nil then new[key] = value end
		end
	end
	return new
end

-- The shared Warband bank and guild banks are "banks": owners that aren't characters.
local function bankRecord(key, name)
	local bank = ns.db.banks[key] or { store = {} }
	bank.name = name
	bank.seen = GetServerTime()
	ns.db.banks[key] = bank
	return bank
end

---------------------------------------------------------------------------------------------
-- Character

local playedBase, playedAt
local mutedFrames = {}

-- The game only reveals /played by asking for it, which normally prints to chat.
function ns.RequestPlayed()
	for i = 1, 20 do
		local chat = _G["ChatFrame" .. i]
		if chat and chat:IsEventRegistered("TIME_PLAYED_MSG") then
			chat:UnregisterEvent("TIME_PLAYED_MSG")
			table.insert(mutedFrames, chat)
		end
	end
	RequestTimePlayed()
end

ns.On("TIME_PLAYED_MSG", function(total)
	playedBase, playedAt = total, GetTime()
	if ns.me then ns.me.played = total end
	C_Timer.After(0, function()
		for _, chat in ipairs(mutedFrames) do chat:RegisterEvent("TIME_PLAYED_MSG") end
		wipe(mutedFrames)
	end)
end)

function ns.Played()
	return playedBase and playedBase + math.floor(GetTime() - playedAt) or nil
end

local function specName()
	local index = C_SpecializationInfo.GetSpecialization()
	return index and select(2, C_SpecializationInfo.GetSpecializationInfo(index)) or nil
end

ns.Collector("character", {
	"PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "PLAYER_MONEY",
	"PLAYER_AVG_ITEM_LEVEL_UPDATE", "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_TALENT_UPDATE",
	"CHARACTER_POINTS_CHANGED", "PLAYER_GUILD_UPDATE", "PLAYER_UPDATE_RESTING", "ZONE_CHANGED_NEW_AREA",
	"HEARTHSTONE_BOUND",
}, { login = true }, function(me)
	local name = UnitName("player")
	if name and not ns.IsSecret(name) then me.name = name end
	me.realm = GetRealmName()
	me.race = UnitRace("player")
	me.class = select(2, UnitClass("player"))
	me.faction = UnitFactionGroup("player")
	me.level = UnitLevel("player")
	me.capped = me.level >= GetMaxLevelForPlayerExpansion() or IsXPUserDisabled()
	me.xp, me.xpMax = UnitXP("player"), UnitXPMax("player")
	me.rested, me.resting = GetXPExhaustion() or 0, IsResting()
	me.money = GetMoney()
	me.guild = GetGuildInfo("player")
	me.zone, me.bind = GetRealZoneText(), GetBindLocation()
	me.spec = specName()
	local _, equipped = GetAverageItemLevel()
	me.ilvl = equipped
	me.played = ns.Played() or me.played
end)

ns.Collector("gear", { "PLAYER_EQUIPMENT_CHANGED" }, { login = true }, function(me)
	local gear, store = {}, newStore()
	for slot = 1, MAX_GEAR_SLOT do
		local link, id = GetInventoryItemLink("player", slot), GetInventoryItemID("player", slot)
		if link and id then
			gear[slot] = { link = link, ilvl = C_Item.GetDetailedItemLevelInfo(link) }
			addItem(store, id, 1, link)
		end
	end
	me.gear, me.store.gear = gear, store
end)

---------------------------------------------------------------------------------------------
-- Talents: the build in use, as the game's own import string

-- An import string starts with 8 bits of format version and 16 bits of specialization id,
-- packed into base64 characters lowest bits first, so the first four characters hold both.
local BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function specOfCode(code)
	local value = 0
	for i = 4, 1, -1 do
		local digit = code:sub(i, i)
		local position = digit ~= "" and BASE64:find(digit, 1, true)
		if not position then return nil end
		value = value * 64 + position - 1
	end
	return math.floor(value / 256)
end

-- A spec's tree is the same for everyone, so it's kept once: where each talent sits, its choices
-- and what it leads to. Characters only record which ones they have.
local function readTree(config, spec)
	local treeID = C_ClassTalents.GetTraitTreeForSpec(spec)
	local ids = treeID and C_Traits.GetTreeNodes(treeID)
	if not ids then return end
	local patch, tree, picks, chosen = select(4, GetBuildInfo()), ns.db.trees[spec], {}, {}
	if not tree or tree.patch ~= patch then tree = { patch = patch, nodes = {} } end
	-- Class and spec talents are paid for with different points, in that order.
	local points = C_Traits.GetTreeCurrencyInfo(config, treeID, false) or {}
	for _, id in ipairs(ids) do
		local info = C_Traits.GetNodeInfo(config, id)
		if info and info.isVisible and info.type ~= Enum.TraitNodeType.SubTreeSelection then
			local node = { x = info.posX, y = info.posY, max = info.maxRanks, sub = info.subTreeID, to = {}, e = {} }
			if info.type == Enum.TraitNodeType.Selection then
				node.kind = "choice"
			elseif info.type == Enum.TraitNodeType.Tiered then
				node.kind, node.max = "tiers", info.totalMaxRanks
			end
			local cost = C_Traits.GetNodeCost(config, id)
			cost = cost and cost[1] and cost[1].ID
			for side = 1, 2 do
				if cost and points[side] and points[side].traitCurrencyID == cost then node.side = side end
			end
			for _, edge in ipairs(info.visibleEdges) do node.to[#node.to + 1] = edge.targetNode end
			for _, entryID in ipairs(info.entryIDs) do
				local entry = C_Traits.GetEntryInfo(config, entryID)
				local talent = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
				if talent then
					local spell, icon, name = talent.spellID, talent.overrideIcon, talent.overrideName
					if spell and not icon then
						local now, original = C_Spell.GetSpellTexture(spell)
						icon = original or now
					end
					if not name or name == "" then name = spell and C_Spell.GetSpellName(spell) end
					node.e[#node.e + 1] = { id = entryID, spell = spell, icon = icon, name = name, max = entry.maxRanks }
					node.round = node.round or entry.type == Enum.TraitNodeEntryType.SpendCircle or nil
				end
			end
			if node.e[1] then
				tree.nodes[id] = node
				if info.activeRank > 0 then
					picks[id] = info.currentRank
					chosen[id] = node.kind == "choice" and info.activeEntry and info.activeEntry.entryID or nil
				end
			end
		end
	end
	if not next(tree.nodes) then return end
	ns.db.trees[spec] = tree
	return picks, chosen
end

ns.Collector("talents", {
	"TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED", "SELECTED_LOADOUT_CHANGED", "PLAYER_SPECIALIZATION_CHANGED",
	"PLAYER_PVP_TALENT_UPDATE",
}, { login = true }, function(me)
	local index = C_SpecializationInfo.GetSpecialization()
	local spec, specName
	if index then spec, specName = C_SpecializationInfo.GetSpecializationInfo(index) end
	if me.build and me.build.spec ~= spec then me.build = nil end
	local config = spec and C_ClassTalents.GetActiveConfigID()
	local code = config and C_Traits.GenerateImportString(config)
	-- While you're switching spec, the talents can briefly still be the old spec's.
	if not code or specOfCode(code) ~= spec then return end
	local saved = C_ClassTalents.GetLastSelectedSavedConfigID(spec)
	local info = saved and C_Traits.GetConfigInfo(saved)
	local tree = C_ClassTalents.GetActiveHeroTalentSpec()
	local hero = tree and C_Traits.GetSubTreeInfo(config, tree)
	local picks, chosen = readTree(config, spec)
	me.build = {
		picks = picks, chosen = chosen, heroID = tree,
		spec = spec, specName = specName, name = info and info.name or nil, code = code, hero = hero and hero.name or nil,
		pvp = C_SpecializationInfo.GetAllSelectedPvpTalentIDs(), patch = select(4, GetBuildInfo()),
	}
end)

---------------------------------------------------------------------------------------------
-- Bags and banks

ns.Collector("bags", { "BAG_UPDATE_DELAYED" }, { login = true }, function(me)
	local store = newStore()
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS do readBag(store, bag) end
	me.store.bags = store
end)

local function readTabs(prefix)
	local store = newStore()
	for i = 1, 9 do
		local bag = Enum.BagIndex[prefix .. i]
		if bag then readBag(store, bag) end
	end
	return store.size > 0 and store or nil   -- nothing readable is not the same as empty
end

ns.Collector("bank", {
	"BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED", "ACCOUNT_MONEY",
}, { at = "bank" }, function(me)
	if C_Bank.CanViewBank(Enum.BankType.Character) then
		me.store.bank = readTabs("CharacterBankTab_") or me.store.bank
	end
	if C_Bank.CanViewBank(Enum.BankType.Account) then
		local warband = bankRecord("warband", "Warband bank")
		warband.money = C_Bank.FetchDepositedMoney(Enum.BankType.Account)
		warband.store.bank = readTabs("AccountBankTab_") or warband.store.bank
	end
end)

local queriedGuildBank
ns.Collector("guildbank", { "GUILDBANKBAGSLOTS_CHANGED", "GUILDBANK_UPDATE_MONEY" }, { at = "guildbank" }, function()
	local guild, _, _, realm = GetGuildInfo("player")
	if not guild then return end
	realm = realm or GetRealmName()
	local bank = bankRecord("guild:" .. guild .. "-" .. realm, guild)
	bank.guild, bank.realm, bank.money = true, realm, GetGuildBankMoney()

	local current = GetCurrentGuildBankTab()
	for tab = 1, GetNumGuildBankTabs() do
		local store = newStore()
		for slot = 1, GUILD_BANK_SLOTS do
			local link = GetGuildBankItemLink(tab, slot)
			local id = link and C_Item.GetItemInfoInstant(link)
			if id then
				local _, count, _, _, quality = GetGuildBankItemInfo(tab, slot)
				addItem(store, id, count, link, quality)
			end
		end
		-- The server sends tabs one at a time, so an empty one may just not have arrived.
		if next(store.items) or tab == current then bank.store["tab" .. tab] = store end
	end
	if not queriedGuildBank then   -- once a session, ask for the tabs you haven't clicked on
		queriedGuildBank = true
		for tab = 1, GetNumGuildBankTabs() do
			if tab ~= current and select(3, GetGuildBankTabInfo(tab)) then QueryGuildBankTab(tab) end
		end
	end
end)

---------------------------------------------------------------------------------------------
-- Mail

-- Items in the mailbox count as owned, except cash-on-delivery ones you haven't paid for.
local function rebuildMailStore(char)
	local store = newStore()
	for _, mail in ipairs(char.mail) do
		if (mail.cod or 0) == 0 then
			for id, count in pairs(mail.items) do store.items[id] = (store.items[id] or 0) + count end
		end
	end
	char.store = char.store or {}
	char.store.mail = store
end

ns.Collector("mail", { "MAIL_INBOX_UPDATE" }, { at = "mail", waitForEvent = true }, function(me)
	local now, list = GetServerTime(), {}
	local shown, total = GetInboxNumItems()
	for i = 1, shown do
		local _, _, sender, subject, money, cod, days = GetInboxHeaderInfo(i)
		local mail = { sender = sender, subject = subject, money = money, cod = cod, items = {} }
		mail.expires = now + math.floor((days or 30) * 86400)
		for a = 1, ATTACHMENTS_MAX_RECEIVE do
			local _, id, _, count, quality = GetInboxItem(i, a)
			if id then
				mail.items[id] = (mail.items[id] or 0) + (count or 1)
				noteItem(id, GetInboxItemLink(i, a), quality)
			end
		end
		list[#list + 1] = mail
	end
	me.mail, me.mailWaiting = list, math.max(0, (total or shown) - shown)
	rebuildMailStore(me)
end)

-- Mail you send to your own characters shows up in their record straight away.
local outgoing
hooksecurefunc("SendMail", function(recipient, subject)
	if type(recipient) ~= "string" or not ns.me then return end
	outgoing = { to = recipient, mail = { sender = ns.me.name, subject = subject, money = GetSendMailMoney(), cod = GetSendMailCOD(), items = {} } }
	for a = 1, ATTACHMENTS_MAX_SEND do
		local _, id, _, count, quality = GetSendMailItem(a)
		if id then
			outgoing.mail.items[id] = (outgoing.mail.items[id] or 0) + (count or 1)
			noteItem(id, GetSendMailItemLink(a), quality)
		end
	end
end)
ns.On("MAIL_FAILED", function() outgoing = nil end)
ns.On("MAIL_SEND_SUCCESS", function()
	if not outgoing then return end
	local to = outgoing.to:lower():gsub("%s", "")
	for _, char in pairs(ns.db.chars) do
		if not char.from and char.name then
			local name, realm = char.name:lower():gsub("%s", ""), (char.realm or ""):lower():gsub("[%s%-]", "")
			if to == name .. "-" .. realm or (to == name and char.realm == ns.me.realm) then
				char.mail = char.mail or {}
				outgoing.mail.expires = GetServerTime() + 30 * 86400
				table.insert(char.mail, outgoing.mail)
				rebuildMailStore(char)
				break
			end
		end
	end
	outgoing = nil
	ns.Touch()
end)

---------------------------------------------------------------------------------------------
-- Auction house

-- Bids report a band, not a time. This is the longest each band can mean.
local TIME_BANDS = { 1800, 7200, 43200, 172800 }

local function saveAuctions(me, key, list)
	me[key] = list
	if key == "auctions" then
		local store = newStore()
		for _, a in ipairs(list) do
			if not a.sold then store.items[a.id] = (store.items[a.id] or 0) + a.count end
		end
		me.store.auctions = store
	end
end

local function readAuctions(me, key, total, get)
	local list = {}
	for i = 1, total do
		local a = get(i)
		if a then
			local id = a.itemKey.itemID
			noteItem(id, a.itemLink)
			list[#list + 1] = {
				id = id, count = a.quantity or 1, price = a.buyoutAmount or a.bidAmount or a.minBid,
				sold = a.status == Enum.AuctionStatus.Sold or nil,
				expires = GetServerTime() + (a.timeLeftSeconds or TIME_BANDS[(a.timeLeft or 3) + 1]),
			}
		end
	end
	saveAuctions(me, key, list)
end
ns.Collector("auctions", { "OWNED_AUCTIONS_UPDATED" }, { at = "auction", waitForEvent = true }, function(me)
	readAuctions(me, "auctions", C_AuctionHouse.GetNumOwnedAuctions(), C_AuctionHouse.GetOwnedAuctionInfo)
end)
ns.Collector("bids", { "BIDS_UPDATED" }, { at = "auction", waitForEvent = true }, function(me)
	readAuctions(me, "bids", C_AuctionHouse.GetNumBids(), C_AuctionHouse.GetBidInfo)
end)

---------------------------------------------------------------------------------------------
-- Currencies and reputations

-- Only currencies you can move between your characters. The rest, and those the whole account
-- already shares, don't depend on who is holding them in a way you can act on.
local function isTransferable(id)
	return C_CurrencyInfo.IsAccountTransferableCurrency(id) and not C_CurrencyInfo.IsAccountWideCurrency(id)
end

-- Removes what earlier versions and imports recorded.
local function dropOtherCurrencies(db)
	for id in pairs(db.currencies) do
		if not isTransferable(id) then
			db.currencies[id] = nil
			for _, char in pairs(db.chars) do
				if char.currencies then char.currencies[id] = nil end
			end
		end
	end
end

ns.Collector("currencies", { "CURRENCY_DISPLAY_UPDATE" }, { login = true }, function(me, db)
	local found, collapsed, group, order = {}, false, nil, nil
	for i = 1, C_CurrencyInfo.GetCurrencyListSize() do
		local info = C_CurrencyInfo.GetCurrencyListInfo(i)
		if info and info.isHeader then
			collapsed = collapsed or not info.isHeaderExpanded
			if (info.currencyListDepth or 0) == 0 then group, order = info.name, i end
		elseif info and info.currencyID and isTransferable(info.currencyID) then
			found[info.currencyID] = info.quantity
			db.currencies[info.currencyID] = { name = info.name, icon = info.iconFileID, group = group, order = order }
		end
	end
	me.currencies = keepHidden(me.currencies, found, collapsed)
	-- Finding none at all may mean the game hasn't loaded them yet, so don't clear anything.
	if next(found) then dropOtherCurrencies(db) end

	-- Concentration refills on its own, so keep what's needed to work it out later.
	for _, conc in pairs(me.concentration or {}) do
		local info = C_CurrencyInfo.GetCurrencyInfo(conc.currency)
		if info then
			conc.amount, conc.max, conc.at = info.quantity, info.maxQuantity, GetServerTime()
			local cycle = info.rechargingCycleDurationMS or 0
			conc.perSecond = cycle > 0 and (info.rechargingAmountPerCycle or 0) * 1000 / cycle or 0
		end
	end
end)

-- Adds what a plain standing can't show: renown, friendship ranks and paragon rewards.
local function refineStanding(id, rep)
	local friend = C_GossipInfo.GetFriendshipReputation(id)
	if friend and (friend.friendshipFactionID or 0) > 0 then
		rep.label, rep.rank = friend.reaction, friend.standing
		rep.kind, rep.total = "friend", friend.standing
		rep.cur = friend.standing - (friend.reactionThreshold or 0)
		rep.max = friend.nextThreshold and friend.nextThreshold - friend.reactionThreshold or 0
	elseif C_Reputation.IsMajorFaction(id) then
		local major = C_MajorFactions.GetMajorFactionData(id)
		rep.kind, rep.total = nil, nil
		if major and major.renownLevel > 0 then
			rep.kind, rep.total = "renown", major.renownLevel * major.renownLevelThreshold + major.renownReputationEarned
		end
		if major then
			rep.label, rep.rank = "Renown " .. major.renownLevel, 100 + major.renownLevel
			rep.cur, rep.max = major.renownReputationEarned, major.renownLevelThreshold
		end
	end
	if C_Reputation.IsFactionParagon(id) then
		local value, threshold, _, pending = C_Reputation.GetFactionParagonInfo(id)
		rep.kind, rep.total = value and "paragon", value
		if value and threshold and threshold > 0 then
			rep.cur, rep.max, rep.reward = value % threshold, threshold, pending or nil
		end
	end
	return rep
end

-- Daily gains: { [day] = { [faction] = amount } }, for the last week. A day runs from one daily
-- reset to the next. Gains are the difference between two looks at a faction's running total.
-- Totals of different kinds can't be compared, so a change of kind (say, from exalted to paragon)
-- starts again, and so does a total the game hasn't loaded yet.
local function addGain(days, id, old, rep)
	if not rep.total then
		rep.total, rep.kind = old and old.total, old and old.kind
		return
	end
	if not old or not old.total or old.kind ~= rep.kind then return end
	local gain = rep.total - old.total
	if gain == 0 or (gain < 0 and rep.kind ~= "rep") then return end   -- only plain standing can be lost
	local today = ns.Today()
	days[today] = days[today] or {}
	days[today][id] = (days[today][id] or 0) + gain
	return gain
end

local repsSeen = false   -- the first look after logging in finds gains from elsewhere, so their place isn't known

local function dropOldDays(days)
	for day in pairs(days) do
		if day <= ns.Today() - 7 then days[day] = nil end
	end
end

ns.Collector("reputations", { "UPDATE_FACTION", "MAJOR_FACTION_RENOWN_LEVEL_CHANGED" }, { login = true }, function(me, db)
	local found, collapsed, group, order = {}, false, nil, nil
	for i = 1, C_Reputation.GetNumFactions() do
		local f = C_Reputation.GetFactionDataByIndex(i)
		if f then
			collapsed = collapsed or (f.isHeader and f.isCollapsed)
			if f.isHeader and not f.isChild then group, order = f.name, i end
			if (f.factionID or 0) > 0 and (not f.isHeader or f.isHeaderWithRep) then
				local low = f.currentReactionThreshold
				local id, known = f.factionID, db.factions[f.factionID]
				local rep = refineStanding(id, {
					rank = f.reaction, cur = f.currentStanding - low, max = f.nextReactionThreshold - low,
					kind = "rep", total = f.currentStanding,
				})
				local gain
				found[id] = rep
				db.factions[id] = { name = f.name, wide = f.isAccountWide or nil, group = group, order = order }
				if f.isAccountWide then   -- counted once, whoever earned it
					gain = addGain(db.repDays, id, known, rep)
					db.factions[id].total, db.factions[id].kind = rep.total, rep.kind
				else
					gain = addGain(me.repDays, id, me.reps[id], rep)
				end
				if repsSeen and gain and gain > 0 then ns.NoteRepGain(id, gain) end
			end
		end
	end
	me.reps = keepHidden(me.reps, found, collapsed)
	repsSeen = repsSeen or next(found) ~= nil
	dropOldDays(me.repDays)
	dropOldDays(db.repDays)
end)

---------------------------------------------------------------------------------------------
-- Professions. Skill levels are always readable; recipes only while a profession is open.

-- Calls fn(name, icon, rank, max, skillLine, isPrimary) for each profession.
local function eachProfession(fn)
	local slots = { GetProfessions() }   -- has gaps: an empty slot is nil
	for position = 1, 5 do
		if slots[position] then
			local name, icon, rank, max, _, _, skillLine = GetProfessionInfo(slots[position])
			if name then fn(name, icon, rank, max, skillLine, position <= 2) end
		end
	end
end

ns.Collector("professions", { "SKILL_LINES_CHANGED" }, { login = true }, function(me)
	local found = {}
	eachProfession(function(name, icon, rank, max, _, primary)
		local old = me.profs[name] or {}
		found[name] = { rank = rank, max = max, icon = icon, primary = primary or nil, tiers = old.tiers, missing = old.missing, scanned = old.scanned }
	end)
	if not next(found) then return end   -- more likely not loaded yet than all unlearned
	me.profs = found
	for _, records in ipairs({ me.recipes, me.concentration or {}, me.todo or {} }) do   -- unlearned a profession
		for name in pairs(records) do
			if not found[name] then records[name] = nil end
		end
	end
end)

-- What a recipe always needs: { { n = how many, item ids... }, ... }. The ids in one entry are the
-- qualities of one material, and any of them will do. Optional extras are left out.
local function materials(schematic)
	local list = {}
	for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
		if slot.required then
			local entry = { n = slot.quantityRequired }
			for _, reagent in ipairs(slot.reagents) do
				if reagent.itemID then
					entry[#entry + 1] = reagent.itemID
					entry.name = entry.name or C_Item.GetItemNameByID(reagent.itemID)
				elseif reagent.currencyID then
					entry.currency = reagent.currencyID
				end
			end
			if entry[1] or entry.currency then list[#list + 1] = entry end
		end
	end
	return list[1] and list or nil
end

-- The game's note on where a recipe comes from, as plain lines. Prices carry small pictures of coins.
local asked, read = {}, {}   -- once each session is enough
local COINS = { GOLD = "g ", SILVER = "s ", COPPER = "c " }
local function sourceOf(id)
	local text = C_TradeSkillUI.GetRecipeSourceText(id)
	if not text then return "" end   -- asked, and the game doesn't say
	text = text:gsub("|T(.-)|t", function(path) return COINS[path:upper():match("UI%-(%u+)ICON")] or "" end)
	text = text:gsub("|A.-|a", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|n", "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
	local lines = {}
	for line in text:gmatch("[^\r\n]+") do
		line = strtrim(line)
		if line ~= "" then lines[#lines + 1] = line end
	end
	text = table.concat(lines, "\n")
	if #text > 300 then text = text:sub(1, 300):gsub("[\192-\255][\128-\191]*$", "") end   -- not cut in the middle of a letter
	return text
end

-- For a recipe not looked at since Retinue began keeping this. The game may answer without its window.
function ns.AskSource(id)
	if ns.db.sources[id] or asked[id] then return end
	asked[id] = true
	local text = sourceOf(id)
	if text ~= "" then ns.db.sources[id] = text end
end

-- list: { { id =, name =, item =, tier = expansion, cat = category, order = its place, mats =, cooldown = seconds or nil }, ... }
local function saveRecipes(me, db, profession, list)
	local known = {}
	for _, r in ipairs(list) do
		known[r.id] = true
		local old = db.recipes[r.id]
		db.recipes[r.id] = { name = r.name, prof = profession, item = r.item or (old and old.item), tier = r.tier, mats = r.mats, cat = r.cat, order = r.order }
		me.cooldowns[r.id] = r.cooldown and r.cooldown > 0 and GetServerTime() + math.floor(r.cooldown) or nil
	end
	me.recipes[profession] = known
	me.profs[profession] = me.profs[profession] or {}
	me.profs[profession].scanned = GetServerTime()
end

local function tierOf(id)
	local line = C_TradeSkillUI.GetProfessionInfoByRecipeID(id)
	return line and line.expansionName ~= "" and line.expansionName or nil
end

local function categoryOf(info)
	local category = info.categoryID and C_TradeSkillUI.GetCategoryInfo(info.categoryID)
	if category then return category.name, category.uiOrder end
end

ns.Collector("recipes", { "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED", "TRADE_SKILL_ITEM_CRAFTED_RESULT" }, {}, function(me, db)
	if not C_TradeSkillUI.IsTradeSkillReady() or C_TradeSkillUI.IsTradeSkillLinked()
		or C_TradeSkillUI.IsTradeSkillGuild() or C_TradeSkillUI.IsNPCCrafting() then return end
	local base, profession = C_TradeSkillUI.GetBaseProfessionInfo(), nil
	eachProfession(function(name, _, _, _, skillLine)
		if base and skillLine == base.professionID then profession = name end
	end)
	if not profession or not me.profs[profession] then return end

	local list, all, todo = {}, {}, { first = {}, skill = {} }
	for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs()) do
		local info = C_TradeSkillUI.GetRecipeInfo(id)
		if info and not info.isDummyRecipe and not read[id] then
			read[id] = true
			local text = sourceOf(id)
			if text ~= "" or not db.sources[id] then db.sources[id] = text end
		end
		if info and info.learned then
			if info.firstCraft then todo.first[id] = true end
			if info.canSkillUp and info.relativeDifficulty and info.relativeDifficulty < Enum.TradeskillRelativeDifficulty.Trivial then
				todo.skill[id] = info.relativeDifficulty
			end
			local old = db.recipes[id] or {}
			local item, mats, tier = old.item, old.mats, old.tier
			if not item or not mats then
				local schematic = C_TradeSkillUI.GetRecipeSchematic(id, false)
				if schematic then item, mats = item or schematic.outputItemID, mats or materials(schematic) end
			end
			tier = tier or tierOf(id)
			local cat, order = old.cat, old.order
			if not cat then cat, order = categoryOf(info) end
			db.unlearned[id] = nil
			list[#list + 1] = { id = id, name = info.name, item = item, tier = tier, mats = mats, cat = cat, order = order, cooldown = C_TradeSkillUI.GetRecipeCooldown(id) }
		end
		if info and not info.isDummyRecipe then
			all[#all + 1] = id
			-- Enough about a recipe nobody knows to list it under its expansion.
			if not info.learned and not db.recipes[id] and not db.unlearned[id] then
				db.unlearned[id] = { name = info.name, tier = tierOf(id), cat = (categoryOf(info)) }
			end
		end
	end
	if #all == 0 then return end
	saveRecipes(me, db, profession, list)
	me.todo = me.todo or {}
	me.todo[profession] = todo
	db.catalog[profession] = all   -- lets the Missing view list recipes nobody knows yet

	local tiers, missing = {}, {}
	for _, child in ipairs(C_TradeSkillUI.GetChildProfessionInfos() or {}) do
		if (child.maxSkillLevel or 0) > 0 then
			tiers[#tiers + 1] = { name = child.expansionName or child.professionName, rank = child.skillLevel, max = child.maxSkillLevel, line = child.professionID }
			local currency = C_TradeSkillUI.GetConcentrationCurrencyID(child.professionID)
			if currency and currency > 0 then
				me.concentration = me.concentration or {}
				me.concentration[profession] = { currency = currency }
				ns.Mark("currencies")
			end
		elseif child.expansionName and child.expansionName ~= "" then
			missing[#missing + 1] = child.expansionName
		end
	end
	me.profs[profession].tiers, me.profs[profession].missing = tiers, missing
	ns.Mark("knowledge")
end)

-- Knowledge points not spent yet. Once a profession's window has been opened, its window isn't needed.
ns.Collector("knowledge", { "TRAIT_TREE_CURRENCY_INFO_UPDATED", "SKILL_LINE_SPECS_RANKS_CHANGED", "SKILL_LINE_SPECS_UNLOCKED" }, { login = true }, function(me)
	for _, p in pairs(me.profs) do
		for _, tier in ipairs(p.tiers or {}) do
			if tier.line and C_ProfSpecs.SkillLineHasSpecialization(tier.line) then
				local points = C_ProfSpecs.GetCurrencyInfoForSkillLine(tier.line)
				if points then tier.points = points.numAvailable end
			end
		end
	end
end)

---------------------------------------------------------------------------------------------
-- Lockouts and weekly progress

ns.Collector("lockouts", { "UPDATE_INSTANCE_INFO" }, {}, function(me)
	local now, locks = GetServerTime(), {}
	for i = 1, GetNumSavedInstances() do
		local name, _, reset, _, locked, _, _, _, _, difficulty, total, done = GetSavedInstanceInfo(i)
		if locked and reset > 0 then
			locks[#locks + 1] = { name = name, difficulty = difficulty, expires = now + reset, done = done, total = total }
		end
	end
	for i = 1, GetNumSavedWorldBosses() do
		local name, _, reset = GetSavedWorldBossInfo(i)
		locks[#locks + 1] = { name = name, difficulty = "World boss", expires = now + reset }
	end
	me.locks = locks
end)
ns.On("CHALLENGE_MODE_COMPLETED", function() C_Timer.After(3, function() ns.Mark("weekly") end) end)
for _, event in ipairs({ "BOSS_KILL", "ENCOUNTER_END" }) do
	ns.On(event, function() C_Timer.After(5, function() RequestRaidInfo() end) end)   -- wrapped, because timers refuse the game's own functions
end

ns.Collector("weekly", { "WEEKLY_REWARDS_UPDATE", "CHALLENGE_MODE_MAPS_UPDATE", "BAG_UPDATE_DELAYED" }, { login = true }, function(me)
	local vault = {}
	for _, a in ipairs(C_WeeklyRewards.GetActivities() or {}) do
		vault[a.type] = vault[a.type] or {}
		vault[a.type][a.index] = { progress = a.progress, threshold = a.threshold, level = a.level }
	end
	local level = C_MythicPlus.GetOwnedKeystoneLevel()
	local map = C_MythicPlus.GetOwnedKeystoneChallengeMapID()
	me.weekly = {
		vault = vault,
		claim = C_WeeklyRewards.HasAvailableRewards() or nil,
		keyLevel = level,
		keyName = map and C_ChallengeMode.GetMapUIInfo(map) or nil,
		rating = C_ChallengeMode.GetOverallDungeonScore(),
		resets = GetServerTime() + C_DateAndTime.GetSecondsUntilWeeklyReset(),
	}
end)
