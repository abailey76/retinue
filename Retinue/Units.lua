-- Unit tooltips: who you're pointing at, in class colours, with what they're doing.
--
-- The game writes its usual lines first. This recolours them and adds a few below, so if it's
-- switched off, or can't run, you still have the game's own tooltip.
--
-- In some fights the game hides who a unit is. Its names are then "secret": an addon may show
-- one but not read it. Everything here checks first, and leaves the tooltip alone if so.
local _, ns = ...

local INSPECT_WAIT = 0.3     -- don't ask about people the mouse only passes over
local INSPECT_GAP = 1.5      -- the server ignores requests that come faster
local INSPECT_KEEP = 600     -- how long an item level stays good
local RUN_SPEED = 7          -- yards a second, which the game calls 100%
local MAX_NAMES = 5

local shown                  -- the unit in the tooltip: { unit, guid, class, lines }
local levels = {}            -- item levels by guid: { level, when }
local notes                  -- guild notes by guid
local lastInspect, inspecting = 0, nil
local health

local function standDown() return not ns.options.unitTooltips or C_AddOns.IsAddOnLoaded("TipTac") end

local function known(unit)
	return UnitExists(unit) and not C_Secrets.ShouldUnitIdentityBeSecret(unit)
end

local function same(a, b)
	return not C_Secrets.ShouldUnitComparisonBeSecret(a, b) and UnitIsUnit(a, b)
end

local function paint(text, r, g, b)
	return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, text)
end

local function classOf(unit)
	local _, class = UnitClass(unit)
	return UnitIsPlayer(unit) and RAID_CLASS_COLORS[class] or nil
end

local function colored(unit)
	if same(unit, "player") then return "|cffff3333<You>|r" end
	local class, name = classOf(unit), UnitName(unit) or UNKNOWN
	if class then return paint(name, class.r, class.g, class.b) end
	return paint(name, GameTooltip_UnitColor(unit))
end

-- Writes a "label: value" line, or rewrites it if the tooltip already has one.
local function set(label, value)
	local line = shown.lines[label]
	if line then
		_G["GameTooltipTextLeft" .. line]:SetText(label .. ": |cffffffff" .. (value or "none") .. "|r")
	elseif value then
		GameTooltip:AddLine(label .. ": |cffffffff" .. value .. "|r")
		shown.lines[label] = GameTooltip:NumLines()
		return true
	end
end

---------------------------------------------------------------------------------------------
-- The game's own lines

local function status(unit)
	if not UnitIsConnected(unit) then return " |cff999999<Offline>|r" end
	local away, busy = UnitIsAFK(unit), UnitIsDND(unit)
	if ns.IsSecret(away) or ns.IsSecret(busy) then return "" end
	return away and " |cffff9933<Away>|r" or busy and " |cffff3333<Busy>|r" or ""
end

local function recolour(data, unit, class)
	local guild, rank, _, realm = GetGuildInfo(unit)
	local className = UnitClass(unit)
	for i, info in ipairs(data.lines) do
		local line = _G["GameTooltipTextLeft" .. (info.lineIndex or i)]
		local text = line and line:GetText()
		if text and not ns.IsSecret(text) then
			if info.type == Enum.TooltipDataLineType.UnitName then
				if class then
					line:SetTextColor(class.r, class.g, class.b)
					line:SetText(text .. status(unit))
				end
			elseif info.type == Enum.TooltipDataLineType.UnitLevel then
				local level = UnitLevel(unit)
				if UnitCanAttack("player", unit) and not ns.IsSecret(level) then
					local c = GetCreatureDifficultyColor(level > 0 and level or 999)
					line:SetText((text:gsub("%d+", function(n) return paint(n, c.r, c.g, c.b) end, 1)))
				end
			elseif class and guild and text:find(guild, 1, true) then
				line:SetText(("<%s%s> |cffcccccc%s|r"):format(guild, realm and "-" .. realm or "", rank or ""))
				if UnitIsInMyGuild(unit) then line:SetTextColor(1, 0.3, 1) else line:SetTextColor(0.25, 0.75, 1) end
			elseif class and className and text:find(className, 1, true) then   -- "Enhancement Shaman"
				line:SetTextColor(class.r, class.g, class.b)
			end
		end
	end
end

---------------------------------------------------------------------------------------------
-- Added lines

local function targetedBy(unit)
	local names, more = {}, 0
	local prefix, count = "party", GetNumGroupMembers() - 1
	if IsInRaid() then prefix, count = "raid", GetNumGroupMembers() end
	for i = 1, count do
		local member = prefix .. i
		if known(member) and not same(member, "player") and UnitExists(member .. "target") and same(member .. "target", unit) then
			if #names < MAX_NAMES then names[#names + 1] = colored(member) else more = more + 1 end
		end
	end
	if names[1] then return table.concat(names, ", ") .. (more > 0 and (" and %d more"):format(more) or "") end
end

-- Lines that change while you watch.
local function live()
	local unit, grew = shown.unit, false
	local target = unit .. "target"
	if UnitExists(target) then
		grew = set("Target", known(target) and colored(target) or "hidden by the game") or grew
	else
		set("Target", nil)
	end
	grew = set("Targeted by", targetedBy(unit)) or grew
	if not C_Secrets.ShouldUnitStatsBeSecret(unit) then
		local speed = GetUnitSpeed(unit)
		if speed > 0 or shown.lines.Speed then
			grew = set("Speed", ("%d%%"):format(speed / RUN_SPEED * 100 + 0.5)) or grew
		end
	end
	return grew
end

local function mountOf(unit)
	if C_Secrets.ShouldAurasBeSecret() then return end
	for i = 1, 40 do
		local aura = C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
		if not aura then return end
		local mount = not ns.IsSecret(aura.spellId) and C_MountJournal.GetMountFromSpell(aura.spellId)
		if mount then return mount end
	end
end

local function guildNote(guid)
	if not notes then
		notes = {}
		for i = 1, (GetNumGuildMembers()) do
			local _, _, _, _, _, _, public, officer, _, _, _, _, _, _, _, _, member = GetGuildRosterInfo(i)
			if member and not ns.IsSecret(member) and not ns.IsSecret(public) and not ns.IsSecret(officer) then
				local both = {}
				for _, note in ipairs({ public or "", officer or "" }) do
					if note ~= "" then both[#both + 1] = note end
				end
				notes[member] = both[1] and table.concat(both, " / ") or nil
			end
		end
	end
	return notes[guid]
end
ns.On("GUILD_ROSTER_UPDATE", function() notes = nil end)

local function aboutPlayer(unit, guid)
	if UnitIsInMyGuild(unit) then set("Note", guildNote(guid)) end
	local rating = C_PlayerInfo.GetPlayerMythicPlusRatingSummary(unit)
	local score = rating and rating.currentSeasonScore or 0
	if score > 0 then
		local c = C_ChallengeMode.GetDungeonScoreRarityColor(score)
		set("Mythic+ rating", c and paint(score, c.r, c.g, c.b) or tostring(score))
	end
	if UnitInParty(unit) or UnitInRaid(unit) then
		local map = C_Map.GetBestMapForUnit(unit)
		local info = map and map ~= C_Map.GetBestMapForUnit("player") and C_Map.GetMapInfo(map)
		if info then set("Location", info.name) end
	end
	local mount = mountOf(unit)
	if mount then
		local name, _, _, _, _, _, _, _, _, _, collected = C_MountJournal.GetMountInfoByID(mount)
		set("Mount", name .. (collected and " |cff52b788(you have it)|r" or " |cffff9933(you don't have it)|r"))
		if not collected then
			local _, _, source = C_MountJournal.GetMountInfoExtraByID(mount)
			if source and source ~= "" then GameTooltip:AddLine(source, 0.8, 0.8, 0.8, true) end
		end
	end
end

---------------------------------------------------------------------------------------------
-- Item level. The game only tells you after a request to the server, so it arrives late.

local function showLevel(level)
	return set("Item level", ("%d"):format(level + 0.5))
end

local inspect
inspect = ns.Guard("units", function(guid)
	if not shown or shown.guid ~= guid or not known(shown.unit) then return end
	-- Asking would take over an inspect window that's open.
	if InCombatLockdown() or (InspectFrame and InspectFrame:IsShown()) or not CanInspect(shown.unit) then return end
	local wait = lastInspect + INSPECT_GAP - GetTime()
	if wait > 0 then return C_Timer.After(wait, function() inspect(guid) end) end
	lastInspect, inspecting = GetTime(), guid
	NotifyInspect(shown.unit)
end)

local function itemLevel(unit, guid)
	-- This part of TipTac runs without the rest, and writes the same line.
	if C_AddOns.IsAddOnLoaded("TipTacTalents") then return end
	if same(unit, "player") then
		local _, equipped = GetAverageItemLevel()
		return showLevel(equipped)
	end
	local seen = levels[guid]
	if seen then showLevel(seen[1]) end
	if not seen or GetTime() - seen[2] > INSPECT_KEEP then C_Timer.After(INSPECT_WAIT, function() inspect(guid) end) end
end

ns.On("INSPECT_READY", ns.Guard("units", function(guid)
	if ns.IsSecret(guid) or guid ~= inspecting then return end
	inspecting = nil
	if not shown or shown.guid ~= guid or not known(shown.unit) then return end
	local level = C_PaperDollInfo.GetInspectItemLevel(shown.unit)
	if ns.IsSecret(level) or not level or level <= 0 then return end
	levels[guid] = { level, GetTime() }
	if showLevel(level) then GameTooltip:Show() end   -- makes room for the new line
end))

---------------------------------------------------------------------------------------------
-- Health. These numbers are always secret, so they go straight to the screen unread.

local function showHealth()
	local unit = shown.unit
	health:SetFormattedText("%s / %s  (%.0f%%)", AbbreviateLargeNumbers(UnitHealth(unit)), AbbreviateLargeNumbers(UnitHealthMax(unit)),
		UnitHealthPercent(unit, true, CurveConstants.ScaleTo100))
end

-- The game colours the bar each time it changes, so this follows it.
local function tintBar()
	local class = shown and shown.class
	if class then GameTooltipStatusBar:SetStatusBarColor(class.r, class.g, class.b) end
end

---------------------------------------------------------------------------------------------

local function forget()
	if not shown then return end
	if shown.class then
		GameTooltip.NineSlice:SetBorderColor(unpack(shown.border))
		GameTooltipStatusBar:SetStatusBarColor(0, 1, 0)
	end
	shown = nil
	health:SetText("")
end

local function build()
	health = GameTooltipStatusBar:CreateFontString(nil, "OVERLAY", "TextStatusBarText")
	health:SetPoint("CENTER")
	GameTooltipStatusBar:HookScript("OnValueChanged", tintBar)
	GameTooltip:HookScript("OnTooltipCleared", forget)
	local wait = 0
	local step = ns.Guard("units", function()
		if not shown or not UnitExists(shown.unit) then return end   -- the tooltip is fading
		if not pcall(showHealth) then health:SetText("") end         -- some PvP units can't be asked about
		if known(shown.unit) and live() then GameTooltip:Show() end
	end)
	GameTooltip:HookScript("OnUpdate", function(_, elapsed)
		wait = wait - elapsed
		if wait <= 0 then
			wait = 0.2
			step()
		end
	end)
end

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, ns.Guard("units", function(tip, data)
	if tip ~= GameTooltip or not ns.me or tip:IsForbidden() or standDown() then return end
	if not health then build() end
	forget()
	local unit
	for _, info in ipairs(data.lines) do
		if not unit and info.type == Enum.TooltipDataLineType.UnitName then unit = info.unitToken end
	end
	if not unit or ns.IsSecret(unit) or not UnitExists(unit) then return end
	shown = { unit = unit, lines = {} }
	if not known(unit) or ns.IsSecret(data.guid) then return end   -- the health text still works
	shown.guid, shown.class = data.guid, classOf(unit)
	recolour(data, unit, shown.class)
	if shown.class then
		shown.border = { tip.NineSlice:GetBorderColor() }
		tip.NineSlice:SetBorderColor(shown.class.r, shown.class.g, shown.class.b)
		tintBar()
		itemLevel(unit, data.guid)
		aboutPlayer(unit, data.guid)
	end
	live()
end))
