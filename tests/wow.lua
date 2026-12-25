-- A stand-in for the game client: enough of it to run the addon outside the game.
--
-- Two things keep it honest. Functions are only present if tests/api.json says the game has
-- them, so calling a missing one fails as it would in the game. And reading a global the game
-- doesn't have is recorded as an error.
-- What it can't show is whether the real functions return what this file assumes.
local has, hasMethod = ...   -- names the game has, widget methods it has

local W = { now = 1800000000, missing = {}, timers = {}, frames = {}, calls = {}, chat = {} }
local world = {}                       -- tests change this to set the scene
W.world = world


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
function Widget:CreateLine(_, layer) local t = newWidget("Line", self) t.layer = layer or "ARTWORK" return t end
function Widget:SetStartPoint(point, rel, x, y) assert(type(rel) == "table") self.from = rel end
function Widget:SetEndPoint(point, rel, x, y) assert(type(rel) == "table") self.to = rel end
function Widget:SetDesaturated(v) self.grey = v end
function Widget:SetMask(file) self.mask = file end
function Widget:SetTexCoord() if self.mask then error("Texture:SetTexCoord(): Cannot set tex coords when texture has mask.", 2) end end
function Widget:AppendInfo(getter, id, rank)
	self.lines = self.lines or {}
	table.insert(self.lines, { getter .. " " .. id .. (rank and " rank " .. rank or "") })
end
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
function Widget:SetParent(p) self.parent = p self.strata = p and p.strata or "MEDIUM" end   -- as in the game, the layer follows the parent
function Widget:GetParent() return self.parent end
function Widget:SetAttribute(k, v) assert(not W.env.InCombatLockdown(), "blocked in combat") self.attributes = self.attributes or {} self.attributes[k] = v end
function Widget:SetAlpha(v) self.alpha = v end
function Widget:SetFrameStrata(v) self.strata = v end
function Widget:GetFrameStrata() return self.strata or "MEDIUM" end
function Widget:SetAllPoints() self:SetPoint("TOPLEFT") self:SetPoint("BOTTOMRIGHT") end
function Widget:ClearAllPoints() self.points = {} end
function Widget:SetSize(w, h) self.width, self.height = w, h end
function Widget:SetWidth(w) self.width = w end
function Widget:SetHeight(h) self.height = h end
function Widget:GetWidth() return self.width or 140 end
function Widget:GetHeight() return self.height or 26 end
function Widget:SetScale(s) self.scale = s end
function Widget:GetCenter() return 0, 0 end
function Widget:SetClipsChildren(v) self.clips = v end
function Widget:GetFrameLevel() return self.level or 1 end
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
function Widget:SetRotation(r) self.rotation = r end
function Widget:SetOwner(owner, anchor) self.owner, self.anchor = owner, anchor end
function Widget:SetVertexColor(...) self.vertex = { ... } end
function Widget:SetJustifyH(v) self.justify = v end
function Widget:SetWordWrap(v) self.wrap = v end
function Widget:SetColorTexture(r, g, b, a) self.color = { r, g, b, a or 1 } end
function Widget:SetTexture(t) self.texture = t end
function Widget:SetScript(event, fn) self.scripts[event] = fn end
function Widget:HookScript(event, fn)
	local old = self.scripts[event]
	self.scripts[event] = old and function(...) old(...) fn(...) end or fn
end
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

local postCalls = { [0] = {}, [2] = {} }   -- by type: items and units
function W.ItemTooltip(tip, id, link, line)
	tip.link = link
	for _, fn in ipairs(postCalls[0]) do fn(tip, { id = id, lines = { { leftText = line } } }) end
end

-- Points at a unit. Each line is { text, type }, as the game would write it.
function W.PointAt(unit, lines)
	local tip, data = W.env.GameTooltip, { guid = world.units[unit].guid, lines = {} }
	tip.scripts.OnTooltipCleared = tip.scripts.OnTooltipCleared or function() end
	tip.scripts.OnTooltipCleared(tip)
	tip.lines = {}
	for i, line in ipairs(lines) do
		tip:AddLine(line[1])
		data.lines[i] = { type = line[2] or 0, leftText = line[1], unitToken = line[2] == 2 and unit or nil }
	end
	for _, fn in ipairs(postCalls[2]) do fn(tip, data) end
end
function Widget:NumLines() return #self.lines end
function Widget:SetFormattedText(...) self.text = string.format(...) end
function Widget:SetTextColor(r, g, b) self.ink = { r, g, b } end
function Widget:SetStatusBarColor(r, g, b) self.bar = { r, g, b } end

---------------------------------------------------------------------------------------------
-- The game, as this simulated character sees it

local function worldPos(id, p)
	if id == 8 then return 0, { x = 5000 - p.y * 2000, y = 5000 - p.x * 1000 } end
	local area = (world.areas or {})[id]
	if area then id, p = area[1], { x = area[2] + p.x * area[4], y = area[3] + p.y * area[4] } end
	if id == 3 then return 1, { x = 0, y = 0 } end
	return 0, { x = 5000 - (id - 1) * 1000 - p.y * 1000, y = 5000 - p.x * 1000 }
end

local function mapPos(to, w)
	if to == 8 then return { x = (5000 - w.y) / 1000, y = (5000 - w.x) / 2000 } end
	local area = (world.areas or {})[to]
	local zone = area and area[1] or to
	local p = { x = (5000 - w.y) / 1000, y = (5000 - (zone - 1) * 1000 - w.x) / 1000 }
	if area then p = { x = (p.x - area[2]) / area[4], y = (p.y - area[3]) / area[4] } end
	return p
end

local Enum = { LootSlotType = { Item = 1, Money = 2 }, UIMapType = { Continent = 2, Zone = 3, Dungeon = 4, Micro = 5 }, PlayerInteractionType = { Banker = 8, GuildBanker = 10, MailInfo = 17, Auctioneer = 21, CharacterBanker = 67, AccountBanker = 68 },
	BankType = { Character = 0, Guild = 1, Account = 2 }, ItemClass = { Recipe = 9 }, TooltipDataType = { Item = 0, Unit = 2 }, TooltipDataLineType = { UnitName = 2, UnitLevel = 47 },
	TransmogSource = { None = 0, JournalEncounter = 1, Quest = 2, Vendor = 3, WorldDrop = 4, HiddenUntilCollected = 5, CantCollect = 6, NotValidForTransmog = 9 }, TransmogCollectionType = { Head = 1, Chest = 4, Staff = 23 },
	TradeskillRelativeDifficulty = { Optimal = 0, Medium = 1, Easy = 2, Trivial = 3 }, TraitNodeType = { Single = 0, Tiered = 1, Selection = 2, SubTreeSelection = 3 }, TraitNodeEntryType = { SpendSquare = 1, SpendCircle = 2 }, AuctionStatus = { Active = 0, Sold = 1 }, WeeklyRewardChestThresholdType = { Activities = 1, RankedPvP = 2, Raid = 3, World = 6 } }
Enum.BagIndex = {}
for i = 1, 9 do Enum.BagIndex["CharacterBankTab_" .. i], Enum.BagIndex["AccountBankTab_" .. i] = 5 + i, 14 + i end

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
	LOCALIZED_CLASS_NAMES_MALE = { MAGE = "Mage", WARRIOR = "Warrior", DRUID = "Druid", PRIEST = "Priest", HUNTER = "Hunter", ROGUE = "Rogue", DEATHKNIGHT = "Death Knight" },
	RAID_CLASS_COLORS = { MAGE = { colorStr = "ff3fc7eb", r = 0.25, g = 0.78, b = 0.92 }, WARRIOR = { colorStr = "ffc69b6d", r = 0.78, g = 0.61, b = 0.43 }, DRUID = { colorStr = "ffff7c0a" }, PRIEST = { colorStr = "ffffffff" }, HUNTER = { colorStr = "ffaad372" }, ROGUE = { colorStr = "fffff468" } },
	ITEM_QUALITY_COLORS = { [0] = { hex = "|cff9d9d9d" }, { hex = "|cffffffff" }, { hex = "|cff1eff00" }, { hex = "|cff0070dd" }, { hex = "|cffa335ee" } },
	ATTACHMENTS_MAX_RECEIVE = 16, ATTACHMENTS_MAX_SEND = 12, NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5,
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
	["TooltipDataProcessor.AddTooltipPostCall"] = function(kind, fn) table.insert(postCalls[kind], fn) end,
	print = function(text) W.chat[#W.chat + 1] = text end,
	hooksecurefunc = function(owner, name, fn)
		if not fn then owner, name, fn = W.env, owner, name end
		local old = owner[name]
		rawset(owner, name, function(...) old(...) fn(...) end)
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
	["C_Timer.NewTicker"] = function(delay, fn)
		local function again() fn() W.env.C_Timer.After(delay, again) end
		W.env.C_Timer.After(delay, again)
	end,
	date = function() return "Fri Dec 18 12:00:00 2026" end,
	["C_Timer.After"] = function(delay, fn)
		if W.gameFunctions[fn] then   -- the real one refuses the game's own functions
			error("bad argument #2 to '?' (Usage: C_Timer.After(seconds, callback))", 2)
		end
		W.timers[#W.timers + 1] = { at = W.now + delay, fn = fn }
	end,
	InCombatLockdown = function() return world.combat or false end,
	GetBuildInfo = function() return "x", "y", "z", 120107 end,
	["C_AddOns.GetAddOnMetadata"] = function() return "test" end,
	HandleModifiedItemClick = function(link) W.linked = link end, IsModifiedClick = function() return true end,
	GetCursorPosition = function() return 100, 0 end,

	UnitGUID = function() return world.guid end, UnitName = function(u) if u ~= "player" then return world.units[u].name end return world.name end, GetRealmName = function() return world.realm end,
	UnitRace = function() return "Human", "Human", 1 end, UnitClass = function(u) if u ~= "player" then u = world.units[u] return u.className, u.class end return "x", world.class, 8 end, UnitFactionGroup = function() return "Alliance" end,
	UnitLevel = function(u) if u ~= "player" then return world.units[u].level end return world.level end, GetMaxLevelForPlayerExpansion = function() return 90 end, IsXPUserDisabled = function() return false end,
	UnitXP = function() return world.xp end, UnitXPMax = function() return 1000 end, GetXPExhaustion = function() return world.rested end,
	IsResting = function() return world.resting end, GetMoney = function() return world.money end, GetGuildInfo = function(u) if u ~= "player" then u = world.units[u] return u.guild, u.rank end return "Night Watch", "Member", 3, nil end,
	GetRealZoneText = function() return "Stormwind City" end, GetBindLocation = function() return "Goldshire" end,
	GetAverageItemLevel = function() return 260, 258.4 end, RequestTimePlayed = function() W.Fire("TIME_PLAYED_MSG", 360000, 100) end,
	["C_SpecializationInfo.GetSpecialization"] = function() return 2 end,
	["C_SpecializationInfo.GetSpecializationInfo"] = function(i) return 60 + i, ({ "Arcane", "Fire", "Frost" })[i] end,

	["C_SpecializationInfo.GetAllSelectedPvpTalentIDs"] = function() return { 70 } end,
	["C_SpecializationInfo.GetPvpTalentInfo"] = function(id) return { name = "PvP " .. id } end,
	["C_ClassTalents.GetActiveConfigID"] = function() return 900 end,
	["C_ClassTalents.GetLastSelectedSavedConfigID"] = function(spec) return spec == 62 and 901 or nil end,
	["C_ClassTalents.GetActiveHeroTalentSpec"] = function() return 39 end,
	["C_ClassTalents.GetTraitTreeForSpec"] = function() return 5 end,
	["C_Traits.GetTreeNodes"] = function() local ids = {} for id in pairs(world.talents) do ids[#ids + 1] = id end table.sort(ids) return ids end,
	["C_Traits.GetTreeCurrencyInfo"] = function() return { { traitCurrencyID = 11 }, { traitCurrencyID = 12 } } end,
	["C_Traits.GetNodeCost"] = function(_, id) local c = world.talents[id].cost return c and { { ID = c, amount = 1 } } or {} end,
	["C_Traits.GetNodeInfo"] = function(_, id)
		local t = world.talents[id]
		local entries, edges = {}, {}
		for i = 1, t.entries or 1 do entries[i] = id * 10 + i end
		for _, to in ipairs(t.to or {}) do edges[#edges + 1] = { targetNode = to } end
		return { ID = id, posX = t.x, posY = t.y, isVisible = not t.hidden, type = t.type or 0, maxRanks = t.max or 1, totalMaxRanks = t.total or t.max or 1,
			entryIDs = entries, visibleEdges = edges, activeRank = t.rank or 0, currentRank = t.rank or 0, subTreeID = t.sub,
			activeEntry = (t.rank or 0) > 0 and { entryID = id * 10 + (t.pick or 1), rank = t.rank } or nil }
	end,
	["C_Traits.GetEntryInfo"] = function(_, id) local t = world.talents[math.floor(id / 10)] return { definitionID = id, type = t.round and 2 or 1, maxRanks = t.max or 1 } end,
	["C_Traits.GetDefinitionInfo"] = function(id) return { spellID = id + 500000, overrideName = id % 10 == 2 and "Other " .. math.floor(id / 10) or nil } end,
	["C_Spell.GetSpellTexture"] = function(id) return 1000 + id % 977, 1000 + id % 977 end,
	["C_TooltipInfo.GetTraitEntry"] = function(id) if id == world.noTip then return nil end return { lines = { {} } } end,
	["C_Traits.GetSubTreeInfo"] = function() return { name = "Sunfury" } end,
	["C_Traits.GetConfigInfo"] = function(id) return { ID = id, name = world.loadouts[id].name } end,
	["C_Traits.GenerateImportString"] = function(id) return world.loadouts[id].code end,

	["C_Item.GetItemInfoInstant"] = function(what)
		local id = itemId(what)
		local item = world.items[id]
		if item then return id, item.type or "x", item.subType or "y", item.slot or "", 134400, item.class or 0, item.subclass or 0 end
	end,
	["C_Item.GetItemNameByID"] = function(id) return not world.uncached and world.items[id] and world.items[id].name or nil end,
	["C_Item.GetItemQualityByID"] = function(id) return world.items[id] and world.items[id].quality end,
	["C_Item.GetItemIconByID"] = function(id) return 134400 + id end,
	["C_Item.GetItemInfo"] = function(id) return world.items[id].name, world.link(id) end,
	["C_Item.GetDetailedItemLevelInfo"] = function(link) return world.items[itemId(link)].ilvl end,
	GetInventoryItemLink = function(_, slot) return world.gear[slot] and world.link(world.gear[slot]) end,
	GetInventoryItemID = function(_, slot) return world.gear[slot] end,

	["C_Container.GetContainerNumSlots"] = function(bag)
		if bag > 5 and not W.atBank then return 0 end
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

	-- Merchants

	["C_MerchantFrame.IsSellAllJunkEnabled"] = function() return true end, ["C_MerchantFrame.GetNumJunkItems"] = function() return world.junk or 0 end,
	["C_MerchantFrame.SellAllJunkItems"] = function() W.calls[#W.calls + 1] = "sell" world.junk = 0 world.money = world.money + 500 end,
	CanMerchantRepair = function() return not world.noRepair end, GetRepairAllCost = function() return world.damage or 0, (world.damage or 0) > 0 end,
	CanGuildBankRepair = function() return world.guildRepair ~= nil end, GetGuildBankWithdrawMoney = function() return world.guildRepair end,
	RepairAllItems = function(guild)
		W.calls[#W.calls + 1] = guild and "repair guild" or "repair own"
		if guild and world.guildBankEmpty then return end
		if not guild then world.money = world.money - world.damage end
		world.damage = 0
	end,
	IsShiftKeyDown = function() return world.shift or false end,
	MERCHANT_ITEMS_PER_PAGE = 10, GetMerchantNumItems = function() return #world.stock end, GetMerchantItemID = function(i) return world.stock[i] end,
	MerchantFrame_UpdateMerchantInfo = function() W.tints = {} end,
	SetItemButtonTextureVertexColor = function(button) W.tints[#W.tints + 1] = button.name end, SetItemButtonNameFrameVertexColor = function() end,

	-- Collections
	ITEM_SPELL_KNOWN = "Already known", PlayerHasToy = function(id) return world.have[id] == "toy" end,
	["C_MountJournal.GetMountFromItem"] = function(id) return world.mounts[id] end,
	["C_MountJournal.GetMountInfoByID"] = function(mount) return "Mount", 1, 1, false, true, 1, false, false, nil, false, world.have[mount] == "mount" end,
	["C_PetJournal.GetPetInfoByItemID"] = function(id) if world.pets[id] then return "Pet", 1, 1, 1, "", "", false, true, true, false, true, 1, world.pets[id] end end,
	["C_PetJournal.GetNumCollectedInfo"] = function(species) return world.have["pet" .. species] and 1 or 0, 3 end,
	["C_TooltipInfo.GetItemByID"] = function(id) return { lines = { { leftText = "Name" }, { leftText = world.have[id] == "spell" and "Already known" or world.secret } } } end,

	-- Other units
	UnitExists = function(u) return u == "player" or world.units[u] ~= nil end, UnitIsPlayer = function(u) return world.units[u].class ~= nil end,
	["C_Secrets.ShouldUnitIdentityBeSecret"] = function(u) return world.units[u] and world.units[u].hidden or false end,
	["C_Secrets.ShouldUnitComparisonBeSecret"] = function(a, b) return (world.units[a] or {}).hidden or (world.units[b] or {}).hidden or false end,
	["C_Secrets.ShouldUnitStatsBeSecret"] = function(u) return world.units[u].hidden or false end, ["C_Secrets.ShouldAurasBeSecret"] = function() return world.hideAuras or false end,
	UnitIsUnit = function(a, b)
		local function id(u) return u == "player" and world.guid or world.units[u].guid end
		return id(a) == id(b)
	end,
	UNKNOWN = "Unknown", GameTooltip_UnitColor = function() return 1, 0, 0 end, UnitCanAttack = function(_, u) return world.units[u].enemy or false end,
	GetCreatureDifficultyColor = function() return { r = 1, g = 1, b = 0 } end, UnitIsInMyGuild = function(u) return world.units[u].guild == "Night Watch" end,
	UnitIsConnected = function(u) return not world.units[u].offline end, UnitIsAFK = function(u) return world.units[u].afk or false end, UnitIsDND = function() return false end,
	GetNumGroupMembers = function() return world.group or 0 end, IsInRaid = function() return world.raid or false end,
	UnitInParty = function(u) return world.units[u].grouped or false end, UnitInRaid = function() return nil end,
	GetUnitSpeed = function(u) return world.units[u].speed or 0 end,
	["C_UnitAuras.GetAuraDataByIndex"] = function(u, i) return i == 1 and world.units[u].mount and { spellId = world.units[u].mount } or nil end,
	["C_MountJournal.GetMountFromSpell"] = function(id) return id end, ["C_MountJournal.GetMountInfoExtraByID"] = function() return 1, "", "Vendor: Somebody" end,
	["C_PlayerInfo.GetPlayerMythicPlusRatingSummary"] = function(u) return world.units[u].score and { currentSeasonScore = world.units[u].score } end,
	["C_ChallengeMode.GetDungeonScoreRarityColor"] = function() return { r = 1, g = 0.5, b = 0 } end,
	GetNumGuildMembers = function() return 1 end, GetGuildRosterInfo = function() return "Borin-X", "Member", 3, 90, "", "", "Main tank", "", true, 0, "WARRIOR", 0, 0, false, false, 0, "Player-1-0002" end,
	CanInspect = function() return true end, NotifyInspect = function(u) W.calls[#W.calls + 1] = "inspect " .. u end,
	["C_PaperDollInfo.GetInspectItemLevel"] = function(u) return world.units[u].ilvl end,
	AbbreviateLargeNumbers = function(n) return tostring(n) end, UnitHealth = function(u) return world.units[u].health or error("restricted") end,
	UnitHealthMax = function() return 200 end, UnitHealthPercent = function(u) return world.units[u].health / 2 end, CurveConstants = { ScaleTo100 = {} },

	-- The map: zones are 1000 yards square. Zone 1's corner is 5000, 5000 and zone 2 is south of it.
	CreateVector2D = function(x, y) return { x = x, y = y } end,
	["UiMapPoint.CreateFromCoordinates"] = function(map, x, y) return { uiMapID = map, position = { x = x, y = y } } end,
	["C_Map.GetBestMapForUnit"] = function(u) return u ~= "player" and world.units[u].map or world.map end,
	["C_Map.GetMapInfo"] = function(id) for _, m in ipairs(world.maps) do if m.mapID == id then return m end end end,
	["C_Map.GetMapArtLayers"] = function() return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } } end,
	["C_Map.GetMapArtLayerTextures"] = function() return world.art or { 101, 102, 103, 104, 105, 106 } end,
	["C_MapExplorationInfo.GetExploredMapTextures"] = function() return { { textureWidth = 300, textureHeight = 128, offsetX = 100, offsetY = 50, fileDataIDs = { 201, 202 } } } end,
	["C_TaskQuest.GetQuestsOnMap"] = function(map) return (world.tasks or {})[map] end,
	["C_TaskQuest.GetQuestInfoByQuestID"] = function(id) return "Task " .. id end,
	["C_TaskQuest.GetQuestTimeLeftMinutes"] = function() return 90 end,
	["C_QuestLog.DoesQuestAwardReputationWithFaction"] = function(quest, faction) return (world.taskRep or {})[quest] == faction end,
	["C_QuestLog.GetTitleForQuestID"] = function(id) return "Errand " .. id end,
	["C_Map.GetMapChildrenInfo"] = function() return world.maps end,
	-- world.areas[id] = { zone, left, top, size }: a smaller map that covers part of a zone.
	-- Map 8 is a continent: zone 1 is its top half and zone 2 its bottom half.
	["C_Map.GetWorldPosFromMapPos"] = function(id, p) return worldPos(id, p) end,
	["C_Map.GetMapPosFromWorldPos"] = function(continent, w, to)
		if continent ~= 0 then return end
		return to, mapPos(to, w)
	end,
	["C_Map.GetMapRectOnMap"] = function(id, top)
		local _, a = worldPos(id, { x = 0, y = 0 })
		local _, b = worldPos(id, { x = 1, y = 1 })
		local p, q = mapPos(top, a), mapPos(top, b)
		return p.x, q.x, p.y, q.y
	end,
	["C_Map.GetMapInfoAtPosition"] = function(top, x, y)
		for _, m in ipairs(world.maps) do
			if m.parentMapID == top then
				local x1, x2, y1, y2 = W.env.C_Map.GetMapRectOnMap(m.mapID, top)
				if x >= x1 and x < x2 and y >= y1 and y < y2 then return m end
			end
		end
		return W.env.C_Map.GetMapInfo(top)
	end,
	UnitPosition = function() if world.at then return world.at[1], world.at[2], 0, 0 end end,
	GetPlayerFacing = function() return world.facing end,
	["C_Map.CanSetUserWaypointOnMap"] = function(id) return id ~= 4 end,
	["C_Map.SetUserWaypoint"] = function(p) world.pin = p W.Fire("USER_WAYPOINT_UPDATED") return true end,
	["C_Map.ClearUserWaypoint"] = function() world.pin = nil W.Fire("USER_WAYPOINT_UPDATED") end,
	["C_Map.GetUserWaypoint"] = function() return world.pin end,
	["C_SuperTrack.IsSuperTrackingAnything"] = function() return world.tracking or false end,
	["C_SuperTrack.SetSuperTrackedUserWaypoint"] = function() world.tracking = "pin" end,
	["C_AddOns.IsAddOnLoaded"] = function(name) return (name == "TomTom" and world.tomtom) or (name == "TipTac" and world.tiptac) or (name == "TipTacTalents" and world.tiptalents) or (name == "!BugGrabber" and world.buggrabber) or (name == "SpeedyAutoLoot" and world.speedy) or false end,

	-- Appearances: world.looks maps an item or link to { look, source }, world.sources a look to its sources
	TRANSMOGRIFY_TOOLTIP_APPEARANCE_KNOWN = "known", TRANSMOGRIFY_TOOLTIP_APPEARANCE_UNKNOWN = "You haven't collected this appearance",
	TRANSMOGRIFY_TOOLTIP_ITEM_UNKNOWN_APPEARANCE_KNOWN = "known elsewhere",
	["TooltipUtil.GetDisplayedItem"] = function(tip) return "Item", tip.link end,
	-- world.wardrobe[category] = { look, ... }; world.lookSources[look] = { { id, item, kind, drops }, ... }; world.have["look" .. source]
	["C_TransmogCollection.GetClassFilter"] = function() return world.classFilter or 8 end,
	["C_TransmogCollection.IsUsingDefaultFilters"] = function() return not world.filtered end,
	["C_TransmogCollection.GetCategoryInfo"] = function(c) return ({ [1] = "Head", [4] = "Chest", [23] = "Staves" })[c] end,
	["C_TransmogCollection.GetCategoryAppearances"] = function(c)
		local list = {}
		for i, look in ipairs((world.wardrobe or {})[c] or {}) do
			local have = false
			for _, s in ipairs(world.lookSources[look]) do have = have or world.have["look" .. s.id] or false end
			list[i] = { visualID = look, isCollected = have, isHideVisual = look == 999 }
		end
		return list
	end,
	["C_TransmogCollection.GetAppearanceSources"] = function(look)
		local list = {}
		for i, s in ipairs(world.lookSources[look]) do list[i] = { sourceID = s.id, visualID = look, itemID = s.item, sourceType = s.kind } end
		return list
	end,
	["C_TransmogCollection.GetAppearanceSourceDrops"] = function(id) return world.drops[id] end,
	["C_TransmogCollection.GetSourceInfo"] = function(id)
		for look, list in pairs(world.lookSources or {}) do
			for _, s in ipairs(list) do if s.id == id then return { sourceID = id, visualID = look, itemID = s.item, sourceType = s.kind, categoryID = s.cat or 1 } end end
		end
	end,
	["C_TransmogCollection.GetAppearanceSourceInfo"] = function(id) return { itemLink = "look:" .. id } end,
	["C_TransmogSets.GetAllSets"] = function() return world.sets or {} end,
	["C_TransmogSets.GetSetPrimaryAppearances"] = function(id)
		local list = {}
		for _, set in ipairs(world.sets) do if set.setID == id then for i, s in ipairs(set.pieces) do list[i] = { appearanceID = s, collected = world.have["look" .. s] or false } end end end
		return list
	end,
	["C_Item.RequestLoadItemDataByID"] = function(id) world.requested = world.requested or {} table.insert(world.requested, id) end,
	["C_EncounterJournal.GetDungeonEntrancesForMap"] = function(map) return map == 2 and { { name = "Old Keep", position = { x = 0.3, y = 0.7 } } } or {} end,
	EJ_GetNumTiers = function() return 3 end, EJ_GetTierInfo = function(i) return ({ "Classic", "Midnight", "Current Season" })[i] end,
	GetClassInfo = function(id) return ({ [8] = "Mage", [11] = "Druid" })[id] end,
	debugprofilestop = function() world.clock = (world.clock or 0) + (world.tick or 0) return world.clock end,
	TRANSMOG_SOURCE_1 = "Boss Drop", TRANSMOG_SOURCE_2 = "Quest", TRANSMOG_SOURCE_3 = "Vendor", TRANSMOG_SOURCE_4 = "World Drop",
	["C_TransmogCollection.GetItemInfo"] = function(item) local l = world.looks[item] if l then return l[1], l[2] end end,
	["C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance"] = function(source) return world.have["look" .. source] or false end,
	["C_TransmogCollection.GetAllAppearanceSources"] = function(look) return world.sources[look] end,
	["C_TransmogCollection.AccountCanCollectSource"] = function(source) return true, source ~= 99 end,
	["C_TransmogCollection.PlayerCanCollectSource"] = function(source) return true, source ~= 12 end,

	-- Gathering: world.loot is a list of { source guid, item id or "money" }
	GetNumLootItems = function() return #world.loot end, GetLootSourceInfo = function(i) return world.loot[i][1], 1 end,
	GetLootSlotType = function(i) return world.loot[i][2] == "money" and 2 or 1 end, IsFishingLoot = function() return world.fishing or false end,
	GetLootSlotLink = function(i) local item = world.loot[i][2] return item ~= "money" and world.link(item) or nil end,
	GetLootSlotInfo = function(i) return 134400, "item", world.loot[i].count or 1 end,
	-- Settings and keys. world.locked is a setting the game won't let addons change.
	["C_CVar.GetCVar"] = function(name) return world.cvars[name] end,
	["C_CVar.SetCVar"] = function(name, value) assert(type(value) == "string") if name == world.locked then return end world.cvars[name] = value return true end,
	GetBindingKey = function(action) return (world.bindings or {})[action] end,
	SetOverrideBinding = function(owner, _, key, action) assert(not W.env.InCombatLockdown(), "blocked in combat") world.overrides[key] = action end,
	ClearOverrideBindings = function() assert(not W.env.InCombatLockdown(), "blocked in combat") world.overrides = {} end,
	["Settings.OpenToCategory"] = function(id) world.settingsPage = id end, ["Settings.KEYBINDINGS_CATEGORY_ID"] = 7,
	LootSlotHasItem = function(i) return world.loot[i] ~= nil and not world.loot[i].taken end,
	LootSlot = function(i) world.asked = world.asked or {} table.insert(world.asked, i) if not world.loot[i].stuck then world.loot[i].taken = true end end,
	ERR_INV_FULL = "Inventory is full.",
	["C_Map.GetPlayerMapPosition"] = function(map)   -- on another map, where that is on it
		local spot = world.spot
		if not spot or not map or map == world.map or type(spot.x) ~= "number" then return spot end
		local continent, w = worldPos(world.map, spot)
		if continent ~= 0 then return nil end
		return mapPos(map, w)
	end,

	-- Tooltip position
	GameTooltip_SetDefaultAnchor = function(tip, parent) tip:SetOwner(parent, "ANCHOR_NONE") end,

	-- Auctions
	["C_AuctionHouse.GetNumOwnedAuctions"] = function() return #world.auctions end, ["C_AuctionHouse.GetNumBids"] = function() return 0 end,
	["C_AuctionHouse.GetBidInfo"] = function() end,
	["C_AuctionHouse.GetOwnedAuctionInfo"] = function(i)
		local a = world.auctions[i]
		return { itemKey = { itemID = a[1] }, itemLink = world.link(a[1]), quantity = a[2], status = a.sold and 1 or 0, timeLeftSeconds = 7200, buyoutAmount = a[3] }
	end,

	-- Currencies
	["C_CurrencyInfo.GetCoinTextureString"] = function(n) return n .. "c" end,
	["C_CurrencyInfo.GetCurrencyListSize"] = function() return #world.currencies end,
	["C_CurrencyInfo.GetCurrencyListInfo"] = function(i)
		local c = world.currencies[i]
		return { name = c.name, isHeader = c.header or false, isHeaderExpanded = not c.collapsed, currencyID = c.id, quantity = c.n, iconFileID = 1, isAccountWide = c.wide }
	end,
	["C_CurrencyInfo.IsAccountTransferableCurrency"] = function(id) return not world.fixed[id] end,
	["C_CurrencyInfo.IsAccountWideCurrency"] = function(id) for _, c in ipairs(world.currencies) do if c.id == id then return c.wide or false end end return false end,
	["C_CurrencyInfo.GetCurrencyInfo"] = function() return { quantity = 400, maxQuantity = 1000, rechargingCycleDurationMS = 360000, rechargingAmountPerCycle = 1 } end,

	-- Reputations
	["C_Reputation.GetNumFactions"] = function() return #world.factions end,
	["C_Reputation.GetFactionDataByIndex"] = function(i)
		local f = world.factions[i]
		return { factionID = f.id or 0, name = f.name, reaction = f.reaction or 4, currentReactionThreshold = 3000, nextReactionThreshold = 9000, currentStanding = 3000 + (f.value or 0), isHeader = f.header or false, isCollapsed = f.collapsed or false, isHeaderWithRep = false, isAccountWide = f.wide or false }
	end,
	["C_GossipInfo.GetFriendshipReputation"] = function(id) return id == 2640 and { friendshipFactionID = 2640, reaction = "Good Friend", standing = 9000, reactionThreshold = 8400, nextThreshold = 16800 } or { friendshipFactionID = 0 } end,
	["C_Reputation.IsMajorFaction"] = function(id) return id == 2600 end, ["C_DateAndTime.GetSecondsUntilDailyReset"] = function() return 86400 - W.now % 86400 end,
	["C_MajorFactions.GetMajorFactionData"] = function() return world.renown or { renownLevel = 14, renownReputationEarned = 500, renownLevelThreshold = 2500 } end,
	["C_Reputation.IsFactionParagon"] = function(id) return world.paragon ~= nil and id == 2700 end, ["C_Reputation.GetFactionParagonInfo"] = function() return world.paragon, 10000, 1, false end,

	-- Professions
	GetProfessions = function() return 1, nil, nil, 4, 5 end,
	GetProfessionInfo = function(i) return ({ [1] = "Tailoring", [4] = "Fishing", [5] = "Cooking" })[i], 136249, 80, 100, 1, 1, ({ [1] = 197, [4] = 356, [5] = 185 })[i] end,
	["C_TradeSkillUI.IsTradeSkillReady"] = function() return true end, ["C_TradeSkillUI.IsTradeSkillLinked"] = function() return world.linked or false end,
	["C_TradeSkillUI.IsTradeSkillGuild"] = function() return false end, ["C_TradeSkillUI.IsNPCCrafting"] = function() return false end,
	["C_TradeSkillUI.GetBaseProfessionInfo"] = function() return { professionID = 197, professionName = "Tailoring" } end,
	["C_TradeSkillUI.GetAllRecipeIDs"] = function() local ids = {} for i, r in ipairs(world.recipes) do ids[i] = r.id end return ids end,
	["C_TradeSkillUI.GetRecipeInfo"] = function(id) for _, r in ipairs(world.recipes) do if r.id == id then return { recipeID = id, name = r.name, learned = r.learned, categoryID = r.cat, firstCraft = r.first or false, canSkillUp = r.up ~= nil, relativeDifficulty = r.up or 3 } end end end,
	["C_TradeSkillUI.GetRecipeSourceText"] = function(id) for _, r in ipairs(world.recipes) do if r.id == id then return r.source end end end,
	["C_TradeSkillUI.OpenRecipe"] = function(id) world.openedRecipe = id end,
	["C_ProfSpecs.SkillLineHasSpecialization"] = function(line) return line == 2900 end,
	["C_ProfSpecs.GetCurrencyInfoForSkillLine"] = function() return { numAvailable = world.knowledge or 0, currencyName = "Knowledge" } end,
	["C_TradeSkillUI.GetCategoryInfo"] = function(id) return world.categories[id] end,
	["C_TradeSkillUI.GetRecipeSchematic"] = function(id) for _, r in ipairs(world.recipes) do if r.id == id then return { outputItemID = r.item, reagentSlotSchematics = r.mats } end end end,
	["C_TradeSkillUI.GetProfessionInfoByRecipeID"] = function(id) for _, r in ipairs(world.recipes) do if r.id == id then return { expansionName = r.tier or "Midnight" } end end end,
	["C_TradeSkillUI.GetRecipeCooldown"] = function(id) for _, r in ipairs(world.recipes) do if r.id == id then return r.cooldown end end end,
	["C_TradeSkillUI.GetChildProfessionInfos"] = function() return { { professionID = 2900, expansionName = "Midnight", skillLevel = 80, maxSkillLevel = 100 } } end,
	["C_TradeSkillUI.GetConcentrationCurrencyID"] = function() return 3000 end,
	["C_Spell.GetSpellName"] = function(id) if id == 131474 or id == 131476 then return "Fishing" end if id > 500000 then return "Talent " .. math.floor((id - 500000) / 10) end for _, r in ipairs(world.recipes) do if r.id == id then return r.name end end end,

	-- Lockouts, weekly
	RequestRaidInfo = function() W.Fire("UPDATE_INSTANCE_INFO") end, GetNumSavedInstances = function() return #world.locks end,
	GetSavedInstanceInfo = function(i) local l = world.locks[i] return l.name, 1, l.reset, 16, l.reset > 0, false, 0, true, 20, "Mythic", 8, l.done end,
	GetNumSavedWorldBosses = function() return 1 end, GetSavedWorldBossInfo = function() return "Old Ironjaw", 1, 90000 end,
	["C_WeeklyRewards.GetActivities"] = function() return world.vault end, ["C_WeeklyRewards.HasAvailableRewards"] = function() return false end,
	["C_MythicPlus.GetOwnedKeystoneLevel"] = function() return world.key end, ["C_MythicPlus.GetOwnedKeystoneChallengeMapID"] = function() return 500 end,
	["C_ChallengeMode.GetMapUIInfo"] = function() return "Windrunner Spire" end, ["C_ChallengeMode.GetOverallDungeonScore"] = function() return 2150 end,
	["C_DateAndTime.GetSecondsUntilWeeklyReset"] = function() return 3 * 86400 end,

	-- Text encoding is done by the Python side
	["C_EncodingUtil.SerializeCBOR"] = function(v) return W.serialize(v) end, ["C_EncodingUtil.DeserializeCBOR"] = function(v) return W.deserialize(v) end,
	["C_EncodingUtil.CompressString"] = function(v) return v end, ["C_EncodingUtil.DecompressString"] = function(v) return v end,
	["C_EncodingUtil.EncodeBase64"] = function(v) return W.encode(v) end, ["C_EncodingUtil.DecodeBase64"] = function(v) return W.decode(v) end,
}
W.gameFunctions = {}
for _, value in pairs(api) do
	if type(value) == "function" then W.gameFunctions[value] = true end
end
for i, name in ipairs({ "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }) do api["FACTION_STANDING_LABEL" .. i] = name end

---------------------------------------------------------------------------------------------
-- The addon's globals: standard Lua, plus whatever the game really has

local env = {}
W.env = env
for _, name in ipairs({ "pairs", "ipairs", "type", "tostring", "tonumber", "select", "next", "pcall", "error", "assert", "table", "string", "setmetatable", "getmetatable", "unpack", "rawget", "rawset", "coroutine" }) do env[name] = _G[name] end
env.math = setmetatable({ atan2 = math.atan2 }, { __index = math })
env._G = env

-- Globals that are fine to find missing, because the addon tests for them.
local OPTIONAL = { RetinueDB = true, RetinueErrors = true, ScriptErrorsFrame = true, InspectFrame = true, LibStub = true }
for i = 1, 20 do OPTIONAL["ChatFrame" .. i] = true end

for name, value in pairs(api) do
	local space, member = name:match("^([%w_]+)%.(.+)$")
	local always = name == "Enum" or name == "SlashCmdList" or name:find("^FACTION_STANDING_LABEL") or name:find("^TRANSMOG_SOURCE_%d")
	if space then
		env[space] = env[space] or {}
		if has[name] then env[space][member] = value end
	elseif has[name] or always then
		env[name] = value
	end
end
setmetatable(env, { __index = function(_, name)
	if not OPTIONAL[name] and not has[name] then W.missing[name] = (W.missing[name] or 0) + 1 end
	if has[name] and api[name] == nil and not OPTIONAL[name] then W.missing["(not simulated) " .. name] = 1 end
end })

env.LootFrame = newWidget("Frame")
env.LootFrame.strata = "HIGH"
env.UIParent, env.Minimap = newWidget("Frame"), newWidget("Frame")
env.UIParent.width, env.UIParent.height = 1400, 800
env.GameTooltip, env.ItemRefTooltip = newWidget("GameTooltip"), newWidget("GameTooltip")
env.GameTooltip.lines, env.ItemRefTooltip.lines = {}, {}
env.GameTooltipStatusBar, env.GameTooltip.NineSlice = newWidget("StatusBar"), { GetBorderColor = function() return 0.9, 0.9, 0.9 end, SetBorderColor = function(self, r, g, b) self.ink = { r, g, b } end }
for i = 1, 40 do   -- the tooltip's lines as separate pieces of text
	local line = newWidget("FontString")
	line.GetText = function() return env.GameTooltip.lines[i] and env.GameTooltip.lines[i][1] end
	line.SetText = function(_, text) env.GameTooltip.lines[i][1] = text end
	env["GameTooltipTextLeft" .. i] = line
end
world.units = {}
world.errors = {}
env.ScriptErrorsFrame = { errorData = world.errors }
env.ChatFrame1, env.SendMailNameEditBox, env.MerchantFrame = newWidget("Frame"), newWidget("EditBox"), newWidget("Frame")
env.MerchantFrame.page = 1
env.WorldMapFrame = newWidget("Frame")
env.WorldMapFrame.shown = false
world.categories = {}
world.loot, world.spot = {}, { x = 0.5, y = 0.5 }
world.canvas = newWidget("Frame")
world.canvas.width, world.canvas.height, world.canvas.scale = 1000, 600, 0.5
world.canvas.GetScale = function(self) return self.scale end
env.WorldMapFrame.GetCanvas = function() return world.canvas end
env.WorldMapFrame.GetMapID = function() return world.viewing or world.map end
world.map, world.at, world.facing = 1, { 4500, 4500 }, 0
world.overrides = {}
world.cvars = { Sound_SFXVolume = "0.5", Sound_MusicVolume = "0.4", Sound_AmbienceVolume = "0.6", SoftTargetInteract = "1", SoftTargetInteractArc = "0", SoftTargetInteractRange = "10.000000" }
world.maps = { { mapID = 9, name = "Azeroth", mapType = 1 }, { mapID = 8, name = "Old Lands", mapType = 2, parentMapID = 9 },
	{ mapID = 1, name = "Elwynn Forest", mapType = 3, parentMapID = 8 }, { mapID = 2, name = "Nagrand", mapType = 3, parentMapID = 8 },
	{ mapID = 3, name = "Nagrand", mapType = 3 }, { mapID = 4, name = "Deep Cave", mapType = 5 } }
for i = 1, 10 do env["MerchantItem" .. i], env["MerchantItem" .. i .. "ItemButton"] = newWidget("Frame"), newWidget("Button", nil, nil, i) end
env.AuctionHouseTableCellItemDisplayMixin = { UpdateDisplay = function() end }
world.fixed, world.looks, world.sources = {}, {}, {}
world.stock, world.have, world.mounts, world.pets = {}, {}, {}, {}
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
