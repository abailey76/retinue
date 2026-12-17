-- Collectors: read the game, write the current character's record.
--
-- There are two families of game API. Retail and WoW Forever share the modern one; the
-- Classic versions share the older one. Each collector picks by testing for the function it
-- needs, never by game version, so a new version that uses either family works unchanged.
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

local function readBag(store, bag, ignoreSpace)
	local size = C_Container.GetContainerNumSlots(bag) or 0
	if size == 0 then return end
	if not ignoreSpace then
		store.size = store.size + size
		store.free = store.free + (C_Container.GetContainerNumFreeSlots(bag) or 0)
	end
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
	-- Older talent trees read best as points per tree, for example 31/20/0.
	if GetNumTalentTabs then
		local points, total = {}, 0
		for tab = 1, GetNumTalentTabs() or 0 do
			local spent = select(7, C_SpecializationInfo.GetSpecializationInfo(tab)) or 0
			points[tab], total = spent, total + spent
		end
		if total > 0 then return table.concat(points, "/") end
	end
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
-- Bags and banks

ns.Collector("bags", { "BAG_UPDATE_DELAYED" }, { login = true }, function(me)
	local store = newStore()
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS do readBag(store, bag) end
	if HasKey and HasKey() then readBag(store, Enum.BagIndex.Keyring, true) end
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
	if Enum.BagIndex.CharacterBankTab_1 then
		me.store.bank = C_Bank.CanViewBank(Enum.BankType.Character) and readTabs("CharacterBankTab_") or me.store.bank
		if C_Bank.CanViewBank(Enum.BankType.Account) then
			local warband = bankRecord("warband", "Warband bank")
			warband.money = C_Bank.FetchDepositedMoney(Enum.BankType.Account)
			warband.store.bank = readTabs("AccountBankTab_") or warband.store.bank
		end
	else
		local store = newStore()
		readBag(store, Enum.BagIndex.Bank)
		for i = 1, NUM_BANKBAGSLOTS do readBag(store, NUM_BAG_SLOTS + i) end
		if store.size > 0 then me.store.bank = store end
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

-- The Classic auction house reports a band, not a time. This is the longest each can mean.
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

if GetAuctionItemInfo then
	local function read(me, kind, key)
		local list = {}
		for i = 1, GetNumAuctionItems(kind) do
			local _, _, count, quality, _, _, _, minBid, _, buyout, bid, _, _, _, _, saleStatus, id = GetAuctionItemInfo(kind, i)
			if id and id > 0 then
				noteItem(id, GetAuctionItemLink(kind, i), quality)
				list[#list + 1] = {
					id = id, count = count, price = kind == "bidder" and bid or (buyout > 0 and buyout or minBid),
					sold = saleStatus == 1 or nil, expires = GetServerTime() + (TIME_BANDS[GetAuctionItemTimeLeft(kind, i)] or 0),
				}
			end
		end
		saveAuctions(me, key, list)
	end
	ns.Collector("auctions", { "AUCTION_OWNED_LIST_UPDATE" }, { at = "auction", waitForEvent = true },
		function(me) read(me, "owner", "auctions") end)
	ns.Collector("bids", { "AUCTION_BIDDER_LIST_UPDATE" }, { at = "auction", waitForEvent = true },
		function(me) read(me, "bidder", "bids") end)
else
	local function read(me, key, total, get)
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
		read(me, "auctions", C_AuctionHouse.GetNumOwnedAuctions(), C_AuctionHouse.GetOwnedAuctionInfo)
	end)
	ns.Collector("bids", { "BIDS_UPDATED" }, { at = "auction", waitForEvent = true }, function(me)
		read(me, "bids", C_AuctionHouse.GetNumBids(), C_AuctionHouse.GetBidInfo)
	end)
end

---------------------------------------------------------------------------------------------
-- Currencies and reputations

ns.Collector("currencies", { "CURRENCY_DISPLAY_UPDATE" }, { login = true }, function(me, db)
	local found, collapsed = {}, false
	if C_CurrencyInfo.GetCurrencyListSize then
		for i = 1, C_CurrencyInfo.GetCurrencyListSize() do
			local info = C_CurrencyInfo.GetCurrencyListInfo(i)
			if info and info.isHeader then
				collapsed = collapsed or not info.isHeaderExpanded
			elseif info and info.currencyID then
				found[info.currencyID] = info.quantity
				db.currencies[info.currencyID] = { name = info.name, icon = info.iconFileID, wide = info.isAccountWide or nil }
			end
		end
	else
		for i = 1, GetCurrencyListSize() do
			local name, isHeader, isExpanded, _, _, count, icon = GetCurrencyListInfo(i)
			if isHeader then
				collapsed = collapsed or not isExpanded
			else
				local id = tonumber((C_CurrencyInfo.GetCurrencyListLink(i) or ""):match("currency:(%d+)"))
				if id then
					found[id] = count
					db.currencies[id] = { name = name, icon = icon }
				end
			end
		end
	end
	me.currencies = keepHidden(me.currencies, found, collapsed)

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
		rep.cur = friend.standing - (friend.reactionThreshold or 0)
		rep.max = friend.nextThreshold and friend.nextThreshold - friend.reactionThreshold or 0
	elseif C_MajorFactions and C_MajorFactions.GetMajorFactionData and C_Reputation.IsMajorFaction(id) then
		local major = C_MajorFactions.GetMajorFactionData(id)
		if major then
			rep.label, rep.rank = "Renown " .. major.renownLevel, 100 + major.renownLevel
			rep.cur, rep.max = major.renownReputationEarned, major.renownLevelThreshold
		end
	end
	if C_Reputation.IsFactionParagon(id) then
		local value, threshold, _, pending = C_Reputation.GetFactionParagonInfo(id)
		if value and threshold and threshold > 0 then
			rep.cur, rep.max, rep.reward = value % threshold, threshold, pending or nil
		end
	end
	return rep
end

ns.Collector("reputations", { "UPDATE_FACTION", "MAJOR_FACTION_RENOWN_LEVEL_CHANGED" }, { login = true }, function(me, db)
	local found, collapsed = {}, false
	local function add(id, name, reaction, low, high, value, wide)
		if not id or id == 0 then return end
		db.factions[id] = { name = name, wide = wide or nil }
		found[id] = refineStanding(id, { rank = reaction, cur = value - low, max = high - low })
	end
	if C_Reputation.GetNumFactions then
		for i = 1, C_Reputation.GetNumFactions() do
			local f = C_Reputation.GetFactionDataByIndex(i)
			if f then
				collapsed = collapsed or (f.isHeader and f.isCollapsed)
				if not f.isHeader or f.isHeaderWithRep then
					add(f.factionID, f.name, f.reaction, f.currentReactionThreshold, f.nextReactionThreshold, f.currentStanding, f.isAccountWide)
				end
			end
		end
	else
		for i = 1, GetNumFactions() do
			local name, _, reaction, low, high, value, _, _, isHeader, isCollapsed, hasRep, _, _, id = GetFactionInfo(i)
			collapsed = collapsed or (isHeader and isCollapsed)
			if name and (not isHeader or hasRep) then add(id, name, reaction, low, high, value) end
		end
	end
	me.reps = keepHidden(me.reps, found, collapsed)
end)

---------------------------------------------------------------------------------------------
-- Professions. Skill levels are always readable; recipes only while a profession is open.

ns.Collector("professions", { "SKILL_LINES_CHANGED" }, { login = true }, function(me)
	local found, collapsed = {}, false
	local function add(name, rank, max, icon, primary)
		local old = me.profs[name] or {}
		found[name] = { rank = rank, max = max, icon = icon, primary = primary or nil, tiers = old.tiers, scanned = old.scanned }
	end
	if GetSkillLineInfo then
		local function plain(text) return text and text:gsub("[:：]%s*$", "") end
		local section
		for i = 1, GetNumSkillLines() do
			local name, isHeader, isExpanded, rank, _, _, max = GetSkillLineInfo(i)
			if isHeader then
				section = plain(name)
				collapsed = collapsed or not isExpanded
			elseif section == plain(TRADE_SKILLS) or section == plain(SECONDARY_SKILLS) then
				add(name, rank, max, nil, section == plain(TRADE_SKILLS))
			end
		end
	end
	if not next(found) then
		local slots = { GetProfessions() }
		for position = 1, 6 do
			if slots[position] then
				local name, icon, rank, max = GetProfessionInfo(slots[position])
				if name then add(name, rank, max, icon, position <= 2) end
			end
		end
	end
	me.profs = keepHidden(me.profs, found, collapsed)
	for name in pairs(me.recipes) do   -- unlearned a profession
		if not me.profs[name] then me.recipes[name] = nil end
	end
end)

-- list: { { id =, name =, item =, cooldown = seconds or nil }, ... }
local function saveRecipes(me, db, profession, list)
	local known = {}
	for _, r in ipairs(list) do
		known[r.id] = true
		local old = db.recipes[r.id]
		db.recipes[r.id] = { name = r.name, prof = profession, item = r.item or (old and old.item) }
		me.cooldowns[r.id] = r.cooldown and r.cooldown > 0 and GetServerTime() + math.floor(r.cooldown) or nil
	end
	me.recipes[profession] = known
	me.profs[profession] = me.profs[profession] or {}
	me.profs[profession].scanned = GetServerTime()
end

if C_TradeSkillUI.GetAllRecipeIDs then
	ns.Collector("recipes", { "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED" }, {}, function(me, db)
		if not C_TradeSkillUI.IsTradeSkillReady() or C_TradeSkillUI.IsTradeSkillLinked()
			or C_TradeSkillUI.IsTradeSkillGuild() or C_TradeSkillUI.IsNPCCrafting() then return end
		local base, profession = C_TradeSkillUI.GetBaseProfessionInfo(), nil
		local slots = { GetProfessions() }
		for position = 1, 6 do
			if slots[position] then
				local name, _, _, _, _, _, skillLine = GetProfessionInfo(slots[position])
				if base and skillLine == base.professionID then profession = name end
			end
		end
		if not profession or not me.profs[profession] then return end

		local list, all = {}, {}
		for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs()) do
			local info = C_TradeSkillUI.GetRecipeInfo(id)
			if info and info.learned then
				local old, item = db.recipes[id], nil
				if not (old and old.item) then
					local schematic = C_TradeSkillUI.GetRecipeSchematic(id, false)
					item = schematic and schematic.outputItemID
				end
				list[#list + 1] = { id = id, name = info.name, item = item, cooldown = C_TradeSkillUI.GetRecipeCooldown(id) }
			end
			if info and not info.isDummyRecipe then all[#all + 1] = id end
		end
		if #all == 0 then return end
		saveRecipes(me, db, profession, list)
		db.catalog[profession] = all   -- lets the Missing view list recipes nobody knows yet

		local tiers = {}
		for _, child in ipairs(C_TradeSkillUI.GetChildProfessionInfos() or {}) do
			if (child.maxSkillLevel or 0) > 0 then
				tiers[#tiers + 1] = { name = child.expansionName or child.professionName, rank = child.skillLevel, max = child.maxSkillLevel }
				local currency = C_TradeSkillUI.GetConcentrationCurrencyID(child.professionID)
				if currency and currency > 0 then
					me.concentration = me.concentration or {}
					me.concentration[profession] = { currency = currency }
					ns.Mark("currencies")
				end
			end
		end
		me.profs[profession].tiers = tiers
	end)
end

if GetTradeSkillInfo then
	local function read(me, db, profession, total, get)
		if not profession or not me.profs[profession] then return end
		local list, collapsed = {}, false
		for i = 1, total do
			local name, kind, isExpanded, link, recipeLink, cooldown = get(i)
			if kind == "header" or kind == "subheader" then
				collapsed = collapsed or not isExpanded
			elseif name then
				local item = tonumber((link or ""):match("item:(%d+)"))
				local id = tonumber((recipeLink or link or ""):match("enchant:(%d+)") or (recipeLink or ""):match("spell:(%d+)"))
				if id then list[#list + 1] = { id = id, name = name, item = item, cooldown = cooldown } end
			end
		end
		local before = me.recipes[profession]
		saveRecipes(me, db, profession, list)
		me.recipes[profession] = keepHidden(before, me.recipes[profession], collapsed)
	end
	ns.Collector("recipes", { "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE" }, {}, function(me, db)
		if IsTradeSkillLinked() then return end
		read(me, db, (GetTradeSkillLine()), GetNumTradeSkills(), function(i)
			local name, kind, _, isExpanded = GetTradeSkillInfo(i)
			if kind == "header" or kind == "subheader" then return name, kind, isExpanded end
			return name, kind, isExpanded, GetTradeSkillItemLink(i), GetTradeSkillRecipeLink(i), GetTradeSkillCooldown(i)
		end)
	end)
	-- Enchanting has its own window in the oldest versions.
	ns.Collector("crafts", { "CRAFT_SHOW", "CRAFT_UPDATE" }, {}, function(me, db)
		read(me, db, (GetCraftDisplaySkillLine()), GetNumCrafts(), function(i)
			local name, _, kind, _, isExpanded = GetCraftInfo(i)
			if kind == "header" then return name, kind, isExpanded end
			return name, kind, isExpanded, GetCraftItemLink(i), GetCraftRecipeLink(i), GetCraftCooldown(i)
		end)
	end)
end

---------------------------------------------------------------------------------------------
-- Lockouts, weekly progress and quests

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
	ns.On(event, function() C_Timer.After(5, RequestRaidInfo) end)
end

if C_WeeklyRewards and C_WeeklyRewards.GetActivities then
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
end

ns.Collector("quests", { "QUEST_LOG_UPDATE" }, { login = true }, function(me)
	local found, collapsed = {}, false
	if C_QuestLog.GetInfo then
		for i = 1, C_QuestLog.GetNumQuestLogEntries() do
			local q = C_QuestLog.GetInfo(i)
			if q and q.isHeader then
				collapsed = collapsed or q.isCollapsed
			elseif q and not q.isHidden and not q.isTask then
				found[q.questID] = { title = q.title, level = q.level, done = C_QuestLog.IsComplete(q.questID) or nil }
			end
		end
	else
		for i = 1, GetNumQuestLogEntries() do
			local title, level, _, isHeader, isCollapsed, isComplete, _, id = GetQuestLogTitle(i)
			if isHeader then
				collapsed = collapsed or isCollapsed
			elseif title then
				found[id] = { title = title, level = level, done = isComplete == 1 or nil }
			end
		end
	end
	me.quests = keepHidden(me.quests, found, collapsed)
end)
for _, event in ipairs({ "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
	ns.On(event, function(id) if ns.me and ns.me.quests then ns.me.quests[id] = nil end end)
end
