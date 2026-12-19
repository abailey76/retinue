-- Tooltips: who has this item, who knows this recipe, who can craft this, and whether you
-- have its appearance.
local _, ns = ...

local MAX_OWNERS = 10
local RECIPE_CLASS = Enum.ItemClass.Recipe

local function addCounts(tip, id)
	local total, holders = ns.CountItem(id)
	if total == 0 then return end
	tip:AddLine(" ")
	for i, entry in ipairs(holders) do
		if i > MAX_OWNERS then
			tip:AddLine(("and %d more"):format(#holders - MAX_OWNERS), 0.5, 0.56, 0.61)
			break
		end
		tip:AddDoubleLine(ns.Name(entry.owner), entry.places, nil, nil, nil, 0.79, 0.83, 0.85)
	end
	if #holders > 1 then tip:AddDoubleLine("Total", BreakUpLargeNumbers(total), 1, 0.82, 0, 1, 1, 1) end
end

local function addRecipes(tip, id)
	local _, _, profession, _, _, class = C_Item.GetItemInfoInstant(id)
	if class == RECIPE_CLASS then
		-- "Plans: Iron Buckle" teaches "Iron Buckle", in every language the game is sold in.
		local name = C_Item.GetItemNameByID(id)
		local taught = name and (name:match("^.-[:：]%s*(.+)$") or name)
		local recipe = taught and ns.RecipeNamed(taught, profession)
		if not recipe then return end
		local knows, lacks = ns.WhoKnows(recipe, profession)
		if #knows > 0 then tip:AddLine("Known by " .. ns.NameList(knows, 6), 0.79, 0.83, 0.85, true) end
		if #lacks > 0 then tip:AddLine("Not known by " .. ns.NameList(lacks, 6), 0.79, 0.83, 0.85, true) end
		return
	end
	local recipe = ns.RecipeForItem(id)
	if recipe then
		local knows = ns.WhoKnows(recipe, ns.db.recipes[recipe].prof)
		if #knows > 0 then tip:AddLine("Crafted by " .. ns.NameList(knows, 6), 0.79, 0.83, 0.85, true) end
	end
end

local function addShopping(tip, id)
	local entry = ns.Shopping().byItem[id]
	if not entry then return end
	if entry.missing > 0 then
		tip:AddLine(("Shopping list: %s more needed"):format(BreakUpLargeNumbers(entry.missing)), 1, 0.82, 0)
	else
		tip:AddLine("Shopping list: you have enough", 0.32, 0.72, 0.53)
	end
end

-- The game has its own lines for this, but usually only shows the one for a missing look.
local GAME_LINES = {
	[TRANSMOGRIFY_TOOLTIP_APPEARANCE_KNOWN] = true,
	[TRANSMOGRIFY_TOOLTIP_APPEARANCE_UNKNOWN] = true,
	[TRANSMOGRIFY_TOOLTIP_ITEM_UNKNOWN_APPEARANCE_KNOWN] = true,
}

local function addAppearance(tip, data)
	for _, line in ipairs(data.lines or {}) do
		if line.leftText and not ns.IsSecret(line.leftText) and GAME_LINES[line.leftText] then return end
	end
	-- The link matters: one item can look different at each difficulty.
	local _, link = TooltipUtil.GetDisplayedItem(tip)
	if ns.IsSecret(link) then return end
	local look, source = C_TransmogCollection.GetItemInfo(link or data.id)
	if not source then return end   -- nothing you could wear as an appearance
	if C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance(source) then
		tip:AddLine("Appearance collected", 0.32, 0.72, 0.53)
		return
	end
	-- Asked item by item, because the game's summary leaves out looks this class can't use.
	for _, other in ipairs(C_TransmogCollection.GetAllAppearanceSources(look) or {}) do
		if C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance(other) then
			tip:AddLine("Appearance collected from another item", 0.32, 0.72, 0.53)
			return
		end
	end
	local loaded, anyone = C_TransmogCollection.AccountCanCollectSource(source)
	if loaded and not anyone then return end
	local ready, me = C_TransmogCollection.PlayerCanCollectSource(source)
	tip:AddLine("Appearance not collected" .. (ready and not me and " (this character can't)" or ""), 1, 0.6, 0.2)
end

local function extend(tip, data)
	local id = data.id
	if not id or ns.IsSecret(id) or not ns.me or tip:IsForbidden() then return end
	if tip ~= GameTooltip and tip ~= ItemRefTooltip then return end
	-- An error here would break every item tooltip in the game, so it's recorded instead.
	local ok, err = pcall(function()
		if ns.options.tooltipCounts then addCounts(tip, id) end
		if ns.options.tooltipShopping then addShopping(tip, id) end
		if ns.options.tooltipAppearance then addAppearance(tip, data) end
		if ns.options.tooltipRecipes then addRecipes(tip, id) end
	end)
	if not ok then ns.errors.tooltip = tostring(err) end
end

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, extend)
