-- A stand-in for the game client: enough of it to run the addon outside the game.
--
-- Two things keep it honest. Functions are only present if tests/api.json says the version
-- being simulated has them, so calling a missing one fails as it would in the game. And
-- reading a global that no version of the game has is recorded as an error.
-- What it can't show is whether the real functions return what this file assumes.
local version, has, hasMethod, anywhere = ...   -- name, names it has, widget methods, names any version has

local W = { now = 1800000000, missing = {}, timers = {}, frames = {}, calls = {}, chat = {} }
local world = {}                       -- tests change this to set the scene
W.world = world

local modern = version == "live" or version == "forever"

---------------------------------------------------------------------------------------------
-- Widgets: remember geometry and contents, so tests/preview.py can draw them

local Widget = {}
local function newWidget(kind, parent, template, name)
	local w = setmetatable({ kind = kind, parent = parent, template = template, name = name, points = {}, children = {}, scripts = {}, events = {}, shown = true }, {
		__index = function(_, key)
			local method = Widget[key]
			if method then
				if not hasMethod[key] then error("no such widget method: " .. key, 2) end
				return method
			end
			if hasMethod[key] then return function() end end
		end,
	})
	if parent then parent.children[#parent.children + 1] = w end
	if template == "SearchBoxTemplate" then w.Instructions = newWidget("FontString", w) end
	W.frames[#W.frames + 1] = w
	return w
end

function Widget:CreateTexture(_, layer) local t = newWidget("Texture", self) t.layer = layer or "ARTWORK" return t end
function Widget:CreateFontString(_, layer, font) local t = newWidget("FontString", self, font) t.layer = layer return t end
function Widget:SetPoint(point, a, b, c, d)
	local rel, relPoint, x, y = nil, point, 0, 0
	if type(a) == "number" then x, y = a, b
	elseif a ~= nil then
		rel = a
		if type(b) == "number" then x, y = b, c
		elseif b ~= nil then relPoint, x, y = b, c or 0, d or 0 end
	end
	self.points[point] = { rel = rel, relPoint = relPoint, x = x or 0, y = y or 0 }
end
function Widget:SetAllPoints() self:SetPoint("TOPLEFT") self:SetPoint("BOTTOMRIGHT") end
function Widget:ClearAllPoints() self.points = {} end
function Widget:SetSize(w, h) self.width, self.height = w, h end
function Widget:SetWidth(w) self.width = w end
function Widget:SetHeight(h) self.height = h end
function Widget:GetWidth() return self.width or 140 end
function Widget:GetCenter() return 0, 0 end
function Widget:GetEffectiveScale() return 1 end
function Widget:SetShown(v) if v then self:Show() else self:Hide() end end
function Widget:Show() self.shown = true end
function Widget:Hide() self.shown = false end
function Widget:IsShown() return self.shown end
function Widget:SetText(t)
	assert(t == nil or type(t) == "string" or type(t) == "number", "SetText needs text")
	self.text = t
	if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
end
function Widget:GetText() return self.text or "" end
function Widget:SetJustifyH(v) self.justify = v end
function Widget:SetWordWrap(v) self.wrap = v end
function Widget:SetColorTexture(r, g, b, a) self.color = { r, g, b, a or 1 } end
function Widget:SetTexture(t) self.texture = t end
function Widget:SetScript(event, fn) self.scripts[event] = fn end
function Widget:HookScript(event, fn)
	local old = self.scripts[event]
	self.scripts[event] = old and function(...) old(...) fn(...) end or fn
end
function Widget:HasScript(event) return event ~= "OnTooltipSetItem" or not modern end
function Widget:IsForbidden() return false end
function Widget:RegisterEvent(event)
	if not has[event] then error("unknown event " .. event) end
	self.events[event] = true
end
function Widget:UnregisterEvent(event) self.events[event] = nil end
function Widget:IsEventRegistered(event) return self.events[event] or false end
-- Tooltips
function Widget:AddLine(text) assert(text, "AddLine needs text") self.lines = self.lines or {} table.insert(self.lines, { text }) end
function Widget:AddDoubleLine(a, b) assert(a and b, "AddDoubleLine needs two texts") self.lines = self.lines or {} table.insert(self.lines, { a, b }) end
function Widget:GetItem() return "item", self.item end
function Widget:SetItemByID(id) self.lines = {} self.item = world.link(id) W.ItemTooltip(self, id) end
function Widget:SetHyperlink(link) self.lines = {} self.item = link W.ItemTooltip(self, tonumber(link:match("item:(%d+)"))) end
-- The scroll list
function Widget:SetDataProvider(data) self.data = data end
Widget.ScrollToBegin = function() end

local postCalls = {}
function W.ItemTooltip(tip, id)
	if modern then
		for _, fn in ipairs(postCalls) do fn(tip, { id = id }) end
	else
		if tip.scripts.OnTooltipCleared then tip.scripts.OnTooltipCleared(tip) end
		tip.scripts.OnTooltipSetItem(tip)
	end
end

---------------------------------------------------------------------------------------------
-- The game, as this simulated character sees it

local Enum = { PlayerInteractionType = { Banker = 8, GuildBanker = 10, MailInfo = 17, Auctioneer = 21, CharacterBanker = 67, AccountBanker = 68 },
	BankType = { Character = 0, Guild = 1, Account = 2 }, ItemClass = { Recipe = 9 }, TooltipDataType = { Item = 0 },
	AuctionStatus = { Active = 0, Sold = 1 }, WeeklyRewardChestThresholdType = { Activities = 1, RankedPvP = 2, Raid = 3, World = 6 } }
Enum.BagIndex = modern and { Keyring = -1 } or { Keyring = -2, Bank = -1 }
if modern then
	for i = 1, 9 do Enum.BagIndex["CharacterBankTab_" .. i], Enum.BagIndex["AccountBankTab_" .. i] = 5 + i, 14 + i end
end

function world.link(id)
	local item = world.items[id]
	return ("|cnIQ%d:|Hitem:%d::::|h[%s]|h|r"):format(item.quality, id, item.name)
end

local function itemId(what)
	if type(what) == "number" then return what end
	return tonumber(tostring(what):match("item:(%d+)"))
end

local api = {
	Enum = Enum,
	RAID_CLASS_COLORS = { MAGE = { colorStr = "ff3fc7eb" }, WARRIOR = { colorStr = "ffc69b6d" }, DRUID = { colorStr = "ffff7c0a" }, PRIEST = { colorStr = "ffffffff" }, HUNTER = { colorStr = "ffaad372" }, ROGUE = { colorStr = "fffff468" } },
	ITEM_QUALITY_COLORS = { [0] = { hex = "|cff9d9d9d" }, { hex = "|cffffffff" }, { hex = "|cff1eff00" }, { hex = "|cff0070dd" }, { hex = "|cffa335ee" } },
	ATTACHMENTS_MAX_RECEIVE = 16, ATTACHMENTS_MAX_SEND = 12, NUM_BAG_SLOTS = 4, NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5, NUM_BANKBAGSLOTS = 7,
	TRADE_SKILLS = "Professions", SECONDARY_SKILLS = "Secondary Skills:", WOW_PROJECT_ID = modern and 1 or 2,
	SlashCmdList = {}, UISpecialFrames = {}, ScrollBoxConstants = { RetainScrollPosition = true },
	CreateFrame = function(kind, name, parent, template)
		local f = newWidget(kind, parent, template, name)
		if template then assert(has[template], "no such template: " .. template) end
		if name then rawset(W.env, name, f) end
		return f
	end,
	CreateDataProvider = function(list) return list end,
	CreateScrollBoxListLinearView = function()
		return { SetElementExtent = function(self, n) self.extent = n end, SetElementInitializer = function(self, kind, fn) self.kind, self.fn = kind, fn end }
	end,
	["ScrollUtil.InitScrollBoxListWithScrollBar"] = function(box, _, view) box.view = view end,
	["MenuUtil.CreateContextMenu"] = function(_, build)
		W.menu = {}
		local function add(_, text, a, b) W.menu[#W.menu + 1] = { text = text, run = b or a } end
		build(nil, { CreateTitle = add, CreateButton = add, CreateRadio = add })
	end,
	["TooltipDataProcessor.AddTooltipPostCall"] = function(_, fn) postCalls[#postCalls + 1] = fn end,
	print = function(text) W.chat[#W.chat + 1] = text end,
	hooksecurefunc = function(name, fn)
		local old = W.env[name]
		rawset(W.env, name, function(...) old(...) fn(...) end)
	end,
	issecretvalue = function(v) return v == world.secret and v ~= nil end,
	strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end,
	wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
	BreakUpLargeNumbers = function(n)
		local s = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
		return (s:gsub("^,", ""))
	end,
	GetLocale = function() return "enUS" end,
	GetServerTime = function() return W.now end, GetTime = function() return W.now - 1799990000 end,
	["C_Timer.After"] = function(delay, fn) W.timers[#W.timers + 1] = { at = W.now + delay, fn = fn } end,
	InCombatLockdown = function() return world.combat or false end,
	GetBuildInfo = function() return "x", "y", "z", ({ live = 120107, forever = 16001, classic = 50504, classic_era = 11509, classic_anniversary = 20506 })[version] end,
	["C_AddOns.GetAddOnMetadata"] = function() return "test" end,
	HandleModifiedItemClick = function(link) W.linked = link end, IsModifiedClick = function() return true end,
	GetCursorPosition = function() return 100, 0 end,

	UnitGUID = function() return world.guid end, UnitName = function() return world.name end, GetRealmName = function() return world.realm end,
	UnitRace = function() return "Human", "Human", 1 end, UnitClass = function() return "x", world.class, 8 end, UnitFactionGroup = function() return "Alliance" end,
	UnitLevel = function() return world.level end, GetMaxLevelForPlayerExpansion = function() return 90 end, IsXPUserDisabled = function() return false end,
	UnitXP = function() return world.xp end, UnitXPMax = function() return 1000 end, GetXPExhaustion = function() return world.rested end,
	IsResting = function() return world.resting end, GetMoney = function() return world.money end, GetGuildInfo = function() return "Night Watch", "Member", 3, nil end,
	GetRealZoneText = function() return "Stormwind City" end, GetBindLocation = function() return "Goldshire" end,
	GetAverageItemLevel = function() return 260, 258.4 end, RequestTimePlayed = function() W.Fire("TIME_PLAYED_MSG", 360000, 100) end,
	GetNumTalentTabs = function() return 3 end,
	["C_SpecializationInfo.GetSpecialization"] = function() return 2 end,
	["C_SpecializationInfo.GetSpecializationInfo"] = function(i)
		local spent = ({ 31, 20, 0 })[i]
		return 60 + i, ({ "Arcane", "Fire", "Frost" })[i], "", 1, "DAMAGER", 4, modern and 0 or version == "classic" and 0 or spent
	end,

	["C_Item.GetItemInfoInstant"] = function(what)
		local id = itemId(what)
		local item = world.items[id]
		if item then return id, item.type or "x", item.subType or "y", item.slot or "", 134400, item.class or 0, 0 end
	end,
	["C_Item.GetItemNameByID"] = function(id) return not world.uncached and world.items[id] and world.items[id].name or nil end,
	["C_Item.GetItemQualityByID"] = function(id) return world.items[id] and world.items[id].quality end,
	["C_Item.GetItemIconByID"] = function(id) return 134400 + id end,
	["C_Item.GetItemInfo"] = function(id) return world.items[id].name, world.link(id) end,
	["C_Item.GetDetailedItemLevelInfo"] = function(link) return world.items[itemId(link)].ilvl end,
	GetInventoryItemLink = function(_, slot) return world.gear[slot] and world.link(world.gear[slot]) end,
	GetInventoryItemID = function(_, slot) return world.gear[slot] end,

	["C_Container.GetContainerNumSlots"] = function(bag)
		if bag > 5 or bag == -1 or (not modern and bag == 5) then return (W.atBank and world.bags[bag]) and 20 or 0 end
		return world.bags[bag] and 20 or 0
	end,
	["C_Container.GetContainerNumFreeSlots"] = function(bag)
		local used = 0
		for _ in pairs(world.bags[bag]) do used = used + 1 end
		return 20 - used, 0
	end,
	["C_Container.GetContainerItemInfo"] = function(bag, slot)
		local entry = world.bags[bag][slot]
		if entry then return { itemID = entry[1], stackCount = entry[2], hyperlink = world.link(entry[1]), quality = world.items[entry[1]].quality } end
	end,
	HasKey = function() return world.bags[Enum.BagIndex.Keyring] ~= nil end,
	["C_Bank.CanViewBank"] = function() return true end, ["C_Bank.FetchDepositedMoney"] = function() return 5000000 end,
	GetNumGuildBankTabs = function() return 2 end, GetCurrentGuildBankTab = function() return 1 end, GetGuildBankMoney = function() return 123456789 end,
	GetGuildBankTabInfo = function() return "Tab", 1, true end, QueryGuildBankTab = function(tab) W.calls[#W.calls + 1] = "query" .. tab end,
	GetGuildBankItemLink = function(tab, slot) local e = world.guildbank[tab] and world.guildbank[tab][slot] return e and world.link(e[1]) end,
	GetGuildBankItemInfo = function(tab, slot) local e = world.guildbank[tab][slot] return 1, e[2], false, false, 1 end,

	GetInboxNumItems = function() return #world.inbox, world.inboxTotal or #world.inbox end,
	GetInboxHeaderInfo = function(i) local m = world.inbox[i] return 1, 1, m.sender, m.subject, m.money, m.cod, m.days, #m.items end,
	GetInboxItem = function(i, a) local e = world.inbox[i].items[a] if e then return world.items[e[1]].name, e[1], 1, e[2], world.items[e[1]].quality end end,
	GetInboxItemLink = function(i, a) return world.link(world.inbox[i].items[a][1]) end,
	SendMail = function() end, GetSendMailMoney = function() return 10000 end, GetSendMailCOD = function() return 0 end,
	GetSendMailItem = function(a) local e = world.sending[a] if e then return world.items[e[1]].name, e[1], 1, e[2], 1 end end,
	GetSendMailItemLink = function(a) return world.link(world.sending[a][1]) end,

	-- Auctions, modern then classic
	["C_AuctionHouse.GetNumOwnedAuctions"] = function() return #world.auctions end, ["C_AuctionHouse.GetNumBids"] = function() return 0 end,
	["C_AuctionHouse.GetBidInfo"] = function() end,
	["C_AuctionHouse.GetOwnedAuctionInfo"] = function(i)
		local a = world.auctions[i]
		return { itemKey = { itemID = a[1] }, itemLink = world.link(a[1]), quantity = a[2], status = a.sold and 1 or 0, timeLeftSeconds = 7200, buyoutAmount = a[3] }
	end,
	GetNumAuctionItems = function(kind) return kind == "owner" and #world.auctions or 0 end,
	GetAuctionItemInfo = function(_, i)
		local a = world.auctions[i]
		return world.items[a[1]].name, 1, a[2], 1, true, 1, "", 100, 5, a[3], 0, nil, nil, "me", "me", a.sold and 1 or 0, a[1]
	end,
	GetAuctionItemLink = function(_, i) return world.link(world.auctions[i][1]) end, GetAuctionItemTimeLeft = function() return 2 end,

	-- Currencies
	["C_CurrencyInfo.GetCoinTextureString"] = function(n) return n .. "c" end,
	["C_CurrencyInfo.GetCurrencyListSize"] = function() return #world.currencies end, GetCurrencyListSize = function() return #world.currencies end,
	["C_CurrencyInfo.GetCurrencyListInfo"] = function(i)
		local c = world.currencies[i]
		return { name = c.name, isHeader = c.header or false, isHeaderExpanded = not c.collapsed, currencyID = c.id, quantity = c.n, iconFileID = 1, isAccountWide = c.wide }
	end,
	GetCurrencyListInfo = function(i) local c = world.currencies[i] return c.name, c.header or false, not c.collapsed, false, false, c.n, 1 end,
	["C_CurrencyInfo.GetCurrencyListLink"] = function(i) local c = world.currencies[i] return c.id and ("|cffffffff|Hcurrency:%d:0|h[%s]|h|r"):format(c.id, c.name) end,
	["C_CurrencyInfo.GetCurrencyInfo"] = function() return { quantity = 400, maxQuantity = 1000, rechargingCycleDurationMS = 360000, rechargingAmountPerCycle = 1 } end,

	-- Reputations
	["C_Reputation.GetNumFactions"] = function() return #world.factions end, GetNumFactions = function() return #world.factions end,
	["C_Reputation.GetFactionDataByIndex"] = function(i)
		local f = world.factions[i]
		return { factionID = f.id or 0, name = f.name, reaction = f.reaction or 4, currentReactionThreshold = 3000, nextReactionThreshold = 9000, currentStanding = 3000 + (f.value or 0), isHeader = f.header or false, isCollapsed = f.collapsed or false, isHeaderWithRep = false, isAccountWide = false }
	end,
	GetFactionInfo = function(i) local f = world.factions[i] return f.name, "", f.reaction or 4, 3000, 9000, 3000 + (f.value or 0), false, false, f.header or false, f.collapsed or false, false, false, false, f.id end,
	["C_GossipInfo.GetFriendshipReputation"] = function(id) return id == 2640 and { friendshipFactionID = 2640, reaction = "Good Friend", standing = 9000, reactionThreshold = 8400, nextThreshold = 16800 } or { friendshipFactionID = 0 } end,
	["C_Reputation.IsMajorFaction"] = function(id) return id == 2600 end,
	["C_MajorFactions.GetMajorFactionData"] = function() return { renownLevel = 14, renownReputationEarned = 500, renownLevelThreshold = 2500 } end,
	["C_Reputation.IsFactionParagon"] = function() return false end, ["C_Reputation.GetFactionParagonInfo"] = function() end,

	-- Professions
	GetProfessions = function() if modern or version == "classic" then return 1, nil, nil, 4, 5 end end,
	GetProfessionInfo = function(i) return ({ [1] = "Tailoring", [4] = "Fishing", [5] = "Cooking" })[i], 136249, 80, 100, 1, 1, ({ [1] = 197, [4] = 356, [5] = 185 })[i] end,
	GetNumSkillLines = function() return version == "classic" and 0 or #world.skills end,
	GetSkillLineInfo = function(i) local s = world.skills[i] return s[1], s.header or false, not s.collapsed, s[2] or 0, 0, 0, s[3] or 0 end,
	["C_TradeSkillUI.IsTradeSkillReady"] = function() return true end, ["C_TradeSkillUI.IsTradeSkillLinked"] = function() return world.linked or false end,
	["C_TradeSkillUI.IsTradeSkillGuild"] = function() return false end, ["C_TradeSkillUI.IsNPCCrafting"] = function() return false end,
	["C_TradeSkillUI.GetBaseProfessionInfo"] = function() return { professionID = 197, professionName = "Tailoring" } end,
	["C_TradeSkillUI.GetAllRecipeIDs"] = function() local ids = {} for i, r in ipairs(world.recipes) do ids[i] = r.id end return ids end,
	["C_TradeSkillUI.GetRecipeInfo"] = function(id) for _, r in ipairs(world.recipes) do if r.id == id then return { recipeID = id, name = r.name, learned = r.learned } end end end,
	["C_TradeSkillUI.GetRecipeSchematic"] = function(id) for _, r in ipairs(world.recipes) do if r.id == id then return { outputItemID = r.item } end end end,
	["C_TradeSkillUI.GetRecipeCooldown"] = function(id) for _, r in ipairs(world.recipes) do if r.id == id then return r.cooldown end end end,
	["C_TradeSkillUI.GetChildProfessionInfos"] = function() return { { professionID = 2900, expansionName = "Midnight", skillLevel = 80, maxSkillLevel = 100 } } end,
	["C_TradeSkillUI.GetConcentrationCurrencyID"] = function() return 3000 end,
	["C_Spell.GetSpellName"] = function(id) for _, r in ipairs(world.recipes) do if r.id == id then return r.name end end end,
	IsTradeSkillLinked = function() return world.linked or false end, GetTradeSkillLine = function() return "Tailoring", 80, 100 end,
	GetNumTradeSkills = function() return #world.classicRecipes end,
	GetTradeSkillInfo = function(i) local r = world.classicRecipes[i] return r.name, r.header and "header" or "optimal", 0, not r.collapsed end,
	GetTradeSkillItemLink = function(i) return world.link(world.classicRecipes[i].item) end,
	GetTradeSkillRecipeLink = function(i) local r = world.classicRecipes[i] return ("|cffffd000|Henchant:%d|h[%s]|h|r"):format(r.id, r.name) end,
	GetTradeSkillCooldown = function(i) return world.classicRecipes[i].cooldown end,
	GetCraftDisplaySkillLine = function() return "Enchanting", 100, 300 end, GetNumCrafts = function() return 1 end,
	GetCraftInfo = function() return "Enchant Bracer", "", "optimal", 0, true end, GetCraftItemLink = function() return "|cffffffff|Henchant:7418|h[Enchant Bracer]|h|r" end,
	GetCraftRecipeLink = function() return "|cffffffff|Henchant:7418|h[Enchant Bracer]|h|r" end, GetCraftCooldown = function() end,

	-- Lockouts, weekly, quests
	RequestRaidInfo = function() W.Fire("UPDATE_INSTANCE_INFO") end, GetNumSavedInstances = function() return #world.locks end,
	GetSavedInstanceInfo = function(i) local l = world.locks[i] return l.name, 1, l.reset, 16, l.reset > 0, false, 0, true, 20, "Mythic", 8, l.done end,
	GetNumSavedWorldBosses = function() return 1 end, GetSavedWorldBossInfo = function() return "Old Ironjaw", 1, 90000 end,
	["C_WeeklyRewards.GetActivities"] = function() return world.vault end, ["C_WeeklyRewards.HasAvailableRewards"] = function() return false end,
	["C_MythicPlus.GetOwnedKeystoneLevel"] = function() return world.key end, ["C_MythicPlus.GetOwnedKeystoneChallengeMapID"] = function() return 500 end,
	["C_ChallengeMode.GetMapUIInfo"] = function() return "Windrunner Spire" end, ["C_ChallengeMode.GetOverallDungeonScore"] = function() return 2150 end,
	["C_DateAndTime.GetSecondsUntilWeeklyReset"] = function() return 3 * 86400 end,
	["C_QuestLog.GetNumQuestLogEntries"] = function() return #world.quests end, GetNumQuestLogEntries = function() return #world.quests end,
	["C_QuestLog.GetInfo"] = function(i) local q = world.quests[i] return { title = q.title, questID = q.id, level = 80, isHeader = q.header or false, isCollapsed = q.collapsed or false, isHidden = false, isTask = false } end,
	["C_QuestLog.IsComplete"] = function(id) return id == 101 end,
	GetQuestLogTitle = function(i) local q = world.quests[i] return q.title, 80, nil, q.header or false, q.collapsed or false, q.id == 101 and 1 or nil, 1, q.id end,

	-- Text encoding is done by the Python side
	["C_EncodingUtil.SerializeCBOR"] = function(v) return W.serialize(v) end, ["C_EncodingUtil.DeserializeCBOR"] = function(v) return W.deserialize(v) end,
	["C_EncodingUtil.CompressString"] = function(v) return v end, ["C_EncodingUtil.DecompressString"] = function(v) return v end,
	["C_EncodingUtil.EncodeBase64"] = function(v) return W.encode(v) end, ["C_EncodingUtil.DecodeBase64"] = function(v) return W.decode(v) end,
}
for i, name in ipairs({ "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }) do api["FACTION_STANDING_LABEL" .. i] = name end

---------------------------------------------------------------------------------------------
-- The addon's globals: standard Lua, plus whatever this version of the game really has

local env = {}
W.env = env
for _, name in ipairs({ "pairs", "ipairs", "type", "tostring", "tonumber", "select", "next", "pcall", "error", "assert", "table", "string", "setmetatable", "getmetatable", "unpack", "rawget", "rawset" }) do env[name] = _G[name] end
env.math = setmetatable({ atan2 = math.atan2 }, { __index = math })
env._G = env

-- Globals that are fine to find missing, because the addon tests for them.
local OPTIONAL = { RetinueDB = true, LibStub = true, issecretvalue = true }
for i = 1, 20 do OPTIONAL["ChatFrame" .. i] = true end

for name, value in pairs(api) do
	local space, member = name:match("^([%w_]+)%.(.+)$")
	local always = name == "Enum" or name == "SlashCmdList" or name:find("^FACTION_STANDING_LABEL")
	if space then
		env[space] = env[space] or {}
		if has[name] then env[space][member] = value end
	elseif has[name] or always then
		env[name] = value
	end
end
-- Reaching for a missing function in one of the game's own tables is only a test for it.
setmetatable(env, { __index = function(_, name)
	if not OPTIONAL[name] and not anywhere[name] then W.missing[name] = (W.missing[name] or 0) + 1 end
	if has[name] and api[name] == nil and not OPTIONAL[name] then W.missing["(not simulated) " .. name] = 1 end
end })

env.UIParent, env.Minimap = newWidget("Frame"), newWidget("Frame")
env.UIParent.width, env.UIParent.height = 1400, 800
env.GameTooltip, env.ItemRefTooltip = newWidget("GameTooltip"), newWidget("GameTooltip")
env.GameTooltip.lines, env.ItemRefTooltip.lines = {}, {}
env.ChatFrame1 = newWidget("Frame")
env.ChatFrame1.events.TIME_PLAYED_MSG = true

---------------------------------------------------------------------------------------------
-- Controls for the tests

function W.Fire(event, ...)
	for _, f in ipairs(W.frames) do
		if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
	end
end

function W.Advance(seconds)
	local target = W.now + seconds
	while true do
		local soonest
		for i, t in ipairs(W.timers) do if t.at <= target and (not soonest or t.at < W.timers[soonest].at) then soonest = i end end
		if not soonest then break end
		local timer = table.remove(W.timers, soonest)
		W.now = math.max(W.now, math.floor(timer.at))
		timer.fn()
	end
	W.now = target
end

function W.Load(files)
	local ns = {}
	W.ns = ns
	for _, file in ipairs(files) do
		local chunk = assert(loadfile(file))
		setfenv(chunk, env)
		chunk("Retinue", ns)
	end
	return ns
end

-- Visiting a place, such as "Banker"
function W.Visit(place, during)
	W.atBank = place == "Banker"
	W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", Enum.PlayerInteractionType[place])
	if during then during() end
	W.Advance(1)
	W.atBank = false
	W.Fire("BAG_UPDATE_DELAYED")
	W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", Enum.PlayerInteractionType[place])
	W.Advance(1)
end

-- Runs a scroll list's initializer for the rows that would be on screen
function W.DrawList(box, rows)
	box.drawn = box.drawn or {}
	for i, button in ipairs(box.drawn) do button:SetShown(i <= #box.data and i <= rows) end
	for i = 1, math.min(rows, #box.data) do
		local button = box.drawn[i]
		if not button then
			button = newWidget("Button", box)
			button:SetPoint("TOPLEFT", 0, -(i - 1) * box.view.extent)
			button:SetPoint("TOPRIGHT", 0, -(i - 1) * box.view.extent)
			box.drawn[i] = button
		end
		box.view.fn(button, box.data[i])
	end
	return box.drawn
end

return W
