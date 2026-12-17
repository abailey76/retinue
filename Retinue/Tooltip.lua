-- Tooltips: who has this item, who knows this recipe, who can craft this.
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

local function extend(tip, id)
	if not id or ns.IsSecret(id) or not ns.me or tip:IsForbidden() then return end
	if tip ~= GameTooltip and tip ~= ItemRefTooltip then return end
	-- An error here would break every item tooltip in the game, so it's recorded instead.
	local ok, err = pcall(function()
		if ns.options.tooltipCounts then addCounts(tip, id) end
		if ns.options.tooltipRecipes then addRecipes(tip, id) end
	end)
	if not ok then ns.errors.tooltip = tostring(err) end
end

if GameTooltip:HasScript("OnTooltipSetItem") then
	for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
		local done   -- recipes fire this twice: for the recipe and for what it makes
		tip:HookScript("OnTooltipSetItem", function(self)
			if done then return end
			done = true
			local _, link = self:GetItem()
			extend(self, link and C_Item.GetItemInfoInstant(link))
			self:Show()
		end)
		tip:HookScript("OnTooltipCleared", function() done = nil end)
	end
else
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data) extend(tip, data.id) end)
end
