-- Helpers: small conveniences that act on the game's own windows.
--
-- They stand apart from the records: nothing here writes to RetinueDB (except the shopping list), and nothing else
-- depends on them. Each has its own switch in Options, and a failure in one is recorded for
-- the error report without touching the others. Helpers that spend, sell or move something
-- start switched off.
local _, ns = ...

ns.helpers = {}   -- names, for the error report

function ns.Guard(name, fn)
	table.insert(ns.helpers, name)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then ns.errors[name] = tostring(err) end
	end
end

local guard = ns.Guard

---------------------------------------------------------------------------------------------
-- Merchants: sell junk, then repair. Holding Shift while the window opens skips both.

local atMerchant = false

local function payForRepair()
	local cost = GetRepairAllCost()
	if cost == 0 then return end
	if GetMoney() < cost then
		ns.Print("You can't afford repairs (" .. ns.Gold(cost) .. ").")
		return
	end
	RepairAllItems()
	ns.Print("Repaired for " .. ns.Gold(cost) .. ".")
end

local finishRepair = guard("repair", function(cost)
	if not atMerchant then return end
	-- The guild bank can turn a repair down (it may be empty), and doesn't say so.
	if GetRepairAllCost() > 0 then return payForRepair() end
	ns.Print("Repaired for " .. ns.Gold(cost) .. " from the guild bank.")
end)

local repair = guard("repair", function()
	if not atMerchant or ns.options.autoRepair == "off" or not CanMerchantRepair() then return end
	local cost, needed = GetRepairAllCost()
	if not needed or cost == 0 then return end
	if ns.options.autoRepair == "guild" and CanGuildBankRepair() then
		local allowance = GetGuildBankWithdrawMoney()   -- negative means no limit
		if allowance < 0 or allowance >= cost then
			RepairAllItems(true)
			C_Timer.After(1, function() finishRepair(cost) end)
			return
		end
	end
	payForRepair()
end)

local sellJunk = guard("junk", function()
	if not ns.options.autoSell or not C_MerchantFrame.IsSellAllJunkEnabled() then return end
	local count = C_MerchantFrame.GetNumJunkItems()
	if count == 0 then return end
	C_MerchantFrame.SellAllJunkItems()
	ns.Print(("Selling %d junk %s."):format(count, count == 1 and "item" or "items"))
end)

ns.On("MERCHANT_SHOW", function()
	atMerchant = true
	if IsShiftKeyDown() then return end
	sellJunk()
	C_Timer.After(0.5, repair)   -- by then the junk may have paid for it
end)
ns.On("MERCHANT_CLOSED", function() atMerchant = false end)

---------------------------------------------------------------------------------------------
-- Mail: a menu of your own characters beside the To box. It only fills in the name.

local function address(char)
	if char.realm == ns.me.realm then return char.name end
	return char.name .. "-" .. (char.realm or ""):gsub("[%s%-]", "")
end

local function recipients()
	local list = {}
	for guid, char in pairs(ns.db.chars) do
		if guid ~= ns.guid and char.name and not char.hidden and not char.from then list[#list + 1] = char end
	end
	table.sort(list, function(a, b)
		if (a.realm == ns.me.realm) ~= (b.realm == ns.me.realm) then return a.realm == ns.me.realm end
		if a.name ~= b.name then return a.name < b.name end
		return (a.realm or "") < (b.realm or "")
	end)
	return list
end

local mailButton
ns.On("MAIL_SHOW", guard("recipients", function()
	if not mailButton then
		mailButton = CreateFrame("Button", nil, SendMailNameEditBox)
		mailButton:SetSize(20, 20)
		mailButton:SetPoint("RIGHT", SendMailNameEditBox, "RIGHT", 4, 0)
		mailButton:SetNormalAtlas("common-dropdown-a-button")
		mailButton:SetScript("OnClick", guard("recipients", function(self)
			MenuUtil.CreateContextMenu(self, function(_, root)
				root:CreateTitle("Your characters")
				for _, char in ipairs(recipients()) do
					local text = ns.Name(char)
					if char.realm ~= ns.me.realm then text = text .. "  |cff7f909b" .. (char.realm or "?") .. "|r" end
					root:CreateButton(text, function() SendMailNameEditBox:SetText(address(char)) end)
				end
			end)
		end))
	end
	mailButton:SetShown(ns.options.mailRecipients)
end))

---------------------------------------------------------------------------------------------
-- Known items: tints recipes, mounts, pets and toys this character can't use again.

local known = {}   -- only what is known, because the rest can change

local function isKnown(id)
	if known[id] then return true end
	local mount, species = C_MountJournal.GetMountFromItem(id), select(13, C_PetJournal.GetPetInfoByItemID(id))
	local result = PlayerHasToy(id)
	if mount then
		result = select(11, C_MountJournal.GetMountInfoByID(mount))
	elseif species then
		result = C_PetJournal.GetNumCollectedInfo(species) > 0
	elseif not result then
		-- Recipes and the rest have no lookup of their own, but their tooltip says so.
		local tip = C_TooltipInfo.GetItemByID(id)
		for _, line in ipairs(tip and tip.lines or {}) do
			local text = line.leftText
			if text and not ns.IsSecret(text) and text == ITEM_SPELL_KNOWN then result = true end
		end
	end
	known[id] = result or nil
	return result or false
end

hooksecurefunc("MerchantFrame_UpdateMerchantInfo", guard("known", function()
	if not ns.options.knownItems then return end
	for i = 1, MERCHANT_ITEMS_PER_PAGE do
		local index = (MerchantFrame.page - 1) * MERCHANT_ITEMS_PER_PAGE + i
		local id = index <= GetMerchantNumItems() and GetMerchantItemID(index)
		if id and isKnown(id) then   -- the game resets the colours each time it draws the page
			SetItemButtonTextureVertexColor(_G["MerchantItem" .. i .. "ItemButton"], 0, 0.9, 0.2)
			SetItemButtonNameFrameVertexColor(_G["MerchantItem" .. i], 0, 0.9, 0.2)
		end
	end
end))

-- The auction house reuses its rows, so each one is coloured or cleared every time.
local tintAuction = guard("known", function(cell, itemKey)
	local species = itemKey.battlePetSpeciesID or 0
	local tint = false
	if ns.options.knownItems then
		if species > 0 then
			tint = C_PetJournal.GetNumCollectedInfo(species) > 0
		else
			tint = isKnown(itemKey.itemID)
		end
	end
	if tint then cell.Icon:SetVertexColor(0, 0.9, 0.2) else cell.Icon:SetVertexColor(1, 1, 1) end
end)
ns.On("ADDON_LOADED", function(name)   -- the game loads this part on your first visit
	if name == "Blizzard_AuctionHouseUI" then
		hooksecurefunc(AuctionHouseTableCellItemDisplayMixin, "UpdateDisplay", tintAuction)
	end
end)

---------------------------------------------------------------------------------------------
-- Tooltip position. The game gives UIParent as the owner for things out in the world.

hooksecurefunc("GameTooltip_SetDefaultAnchor", guard("position", function(tip, parent)
	local where = ns.options and ns.options.tooltipPosition
	if tip ~= GameTooltip or tip:IsForbidden() then return end
	if where == "all" or (where == "world" and parent == UIParent) then
		tip:SetOwner(parent, "ANCHOR_CURSOR_RIGHT")
	end
end))

---------------------------------------------------------------------------------------------
-- Shopping list: crafting something takes it off. A recipe's id is also the spell you cast to make it.

ns.On("UNIT_SPELLCAST_SUCCEEDED", ns.Guard("shopping", function(unit, _, spell)
	if ns.IsSecret(unit) or ns.IsSecret(spell) or unit ~= "player" or not ns.db then return end
	local left = ns.db.shopping[spell]
	if not left then return end
	ns.SetShopping(spell, left - 1)
	if left == 1 then ns.Print(ns.RecipeName(spell) .. " is done, and off the shopping list.") end
end))
