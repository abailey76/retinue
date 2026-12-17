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
-- Talents: the current build and every saved loadout, as the game's own import strings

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

-- The code for a build, or nil if the game can't give a correct one right now. Builds for
-- specs you aren't playing may not be loaded, so the spec inside the code is checked.
local function buildCode(config, spec)
	local ok, code = pcall(C_Traits.GenerateImportString, config)
	return ok and code and specOfCode(code) == spec and code or nil
end

local loadoutsListed   -- true once the game has sent the list of saved loadouts
ns.On("TRAIT_CONFIG_LIST_UPDATED", function() loadoutsListed = true end)

ns.Collector("talents", {
	"TRAIT_CONFIG_LIST_UPDATED", "TRAIT_CONFIG_CREATED", "TRAIT_CONFIG_DELETED", "TRAIT_CONFIG_UPDATED",
	"SELECTED_LOADOUT_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_PVP_TALENT_UPDATE",
}, { login = true }, function(me)
	local class, patch = select(3, UnitClass("player")), select(4, GetBuildInfo())
	local index = C_SpecializationInfo.GetSpecialization()
	local playing = index and C_SpecializationInfo.GetSpecializationInfo(index)
	local builds = {}
	for i = 1, C_SpecializationInfo.GetNumSpecializationsForClassID(class) do
		local spec, specName = C_SpecializationInfo.GetSpecializationInfo(i)
		if spec then
			-- What you're using now. For other specs, what you were using when you last played them.
			local key = "spec" .. spec
			builds[key] = me.builds[key]
			local active = spec == playing and C_ClassTalents.GetActiveConfigID()
			local code = active and buildCode(active, spec)
			if code then
				local saved = C_ClassTalents.GetLastSelectedSavedConfigID(spec)
				local info = saved and C_Traits.GetConfigInfo(saved)
				local tree = C_ClassTalents.GetActiveHeroTalentSpec()
				local hero = tree and C_Traits.GetSubTreeInfo(active, tree)
				builds[key] = {
					spec = spec, specName = specName, current = true, name = info and info.name or nil, code = code, patch = patch,
					hero = hero and hero.name or nil, pvp = C_SpecializationInfo.GetAllSelectedPvpTalentIDs(),
				}
			end
			for _, config in ipairs(C_ClassTalents.GetConfigIDsBySpecID(spec) or {}) do
				local info = C_Traits.GetConfigInfo(config)
				local old, savedCode = me.builds["saved" .. config], buildCode(config, spec)
				builds["saved" .. config] = {
					spec = spec, specName = specName, name = info and info.name or (old and old.name),
					code = savedCode or (old and old.code), patch = savedCode and patch or (old and old.patch),
				}
			end
		end
	end
	me.builds = keepHidden(me.builds, builds, not loadoutsListed)
	me.specPlaying = playing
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

ns.Collector("currencies", { "CURRENCY_DISPLAY_UPDATE" }, { login = true }, function(me, db)
	local found, collapsed = {}, false
	for i = 1, C_CurrencyInfo.GetCurrencyListSize() do
		local info = C_CurrencyInfo.GetCurrencyListInfo(i)
		if info and info.isHeader then
			collapsed = collapsed or not info.isHeaderExpanded
		elseif info and info.currencyID then
			found[info.currencyID] = info.quantity
			db.currencies[info.currencyID] = { name = info.name, icon = info.iconFileID, wide = info.isAccountWide or nil }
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
	elseif C_Reputation.IsMajorFaction(id) then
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
	for i = 1, C_Reputation.GetNumFactions() do
		local f = C_Reputation.GetFactionDataByIndex(i)
		if f then
			collapsed = collapsed or (f.isHeader and f.isCollapsed)
			if (f.factionID or 0) > 0 and (not f.isHeader or f.isHeaderWithRep) then
				local low = f.currentReactionThreshold
				db.factions[f.factionID] = { name = f.name, wide = f.isAccountWide or nil }
				found[f.factionID] = refineStanding(f.factionID, {
					rank = f.reaction, cur = f.currentStanding - low, max = f.nextReactionThreshold - low,
				})
			end
		end
	end
	me.reps = keepHidden(me.reps, found, collapsed)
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
		found[name] = { rank = rank, max = max, icon = icon, primary = primary or nil, tiers = old.tiers, scanned = old.scanned }
	end)
	if not next(found) then return end   -- more likely not loaded yet than all unlearned
	me.profs = found
	for _, records in ipairs({ me.recipes, me.concentration or {} }) do   -- unlearned a profession
		for name in pairs(records) do
			if not found[name] then records[name] = nil end
		end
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

ns.Collector("recipes", { "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED" }, {}, function(me, db)
	if not C_TradeSkillUI.IsTradeSkillReady() or C_TradeSkillUI.IsTradeSkillLinked()
		or C_TradeSkillUI.IsTradeSkillGuild() or C_TradeSkillUI.IsNPCCrafting() then return end
	local base, profession = C_TradeSkillUI.GetBaseProfessionInfo(), nil
	eachProfession(function(name, _, _, _, skillLine)
		if base and skillLine == base.professionID then profession = name end
	end)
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

ns.Collector("quests", { "QUEST_LOG_UPDATE" }, { login = true }, function(me)
	local found, collapsed = {}, false
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local q = C_QuestLog.GetInfo(i)
		if q and q.isHeader then
			collapsed = collapsed or q.isCollapsed
		elseif q and not q.isHidden and not q.isTask then
			found[q.questID] = { title = q.title, level = q.level, done = C_QuestLog.IsComplete(q.questID) or nil }
		end
	end
	me.quests = keepHidden(me.quests, found, collapsed)
end)
for _, event in ipairs({ "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
	ns.On(event, function(id) if ns.me and ns.me.quests then ns.me.quests[id] = nil end end)
end
