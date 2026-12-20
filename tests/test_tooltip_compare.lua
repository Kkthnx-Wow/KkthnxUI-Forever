-- The compare tooltips keep a gap to the main tooltip and to each other, on both
-- sides and while the game keeps their anchors secret. The close button of the
-- chat link tooltip wears our skin.
local env = sandbox.env

local SECRET = {}
env.issecretvalue = function(value)
	return value == SECRET
end

local function Tip(name)
	local tip = env.CreateFrame("GameTooltip", name, env.UIParent)
	env[name] = tip
	rawset(tip, "points", {})
	rawset(tip, "NineSlice", false)
	tip.ClearAllPoints = function(self)
		self.points = {}
	end
	tip.SetPoint = function(self, point, rel, relPoint, x, y)
		self.points[point] = { rel, relPoint, x or 0, y or 0 }
		self.calls = (rawget(self, "calls") or 0) + 1
	end
	-- What the client hands an addon while the anchors are secret.
	tip.GetNumPoints = function()
		return 2
	end
	tip.GetPoint = function()
		return SECRET, SECRET, SECRET, SECRET, SECRET
	end
	return tip
end

local main, ref = Tip("GameTooltip"), Tip("ItemRefTooltip")
local pairsOfTips = {
	{ main, Tip("ShoppingTooltip1"), Tip("ShoppingTooltip2") },
	{ ref, Tip("ItemRefShoppingTooltip1"), Tip("ItemRefShoppingTooltip2") },
}
local close = env.CreateFrame("Button", nil, ref)
rawset(ref, "CloseButton", close)

local K = sandbox:loadCore()
sandbox:setupConfig({})
-- The drawing is not looked at here.
K.CreateGradientBackground = function() end
K.CreateBorder = function() end
local skinnedClose
K.SkinCloseButton = function(button)
	skinnedClose = button
end
sandbox:load("Modules/Tooltip/Core.lua")
sandbox:load("Modules/Tooltip/Skin.lua")
sandbox:module("Tooltip"):SetupSkins()

-- The anchoring calls of TooltipComparisonManager:AnchorShoppingTooltips.
local function Anchor(tip, first, second, side, both)
	first:ClearAllPoints()
	second:ClearAllPoints()
	first.calls, second.calls = 0, 0
	first:SetPoint("TOP", tip, 0, 0)
	if both then
		second:SetPoint("TOP", tip, 0, 0)
		if side == "left" then
			first:SetPoint("RIGHT", tip, "LEFT")
			second:SetPoint("TOPRIGHT", first, "TOPLEFT")
		else
			second:SetPoint("LEFT", tip, "RIGHT")
			first:SetPoint("TOPLEFT", second, "TOPRIGHT")
		end
	elseif side == "left" then
		first:SetPoint("RIGHT", tip, "LEFT")
	else
		first:SetPoint("LEFT", tip, "RIGHT")
	end
end

local function Is(tip, point, rel, relPoint, x)
	local p = tip.points[point]
	return p and p[1] == rel and p[2] == relPoint and p[3] == x and p[4] == 0
end

for i, set in ipairs(pairsOfTips) do
	local tip, first, second = set[1], set[2], set[3]
	local name = i == 1 and "mouseover" or "chat link"
	Anchor(tip, first, second, "left", false)
	check(Is(first, "RIGHT", tip, "LEFT", -6), name .. ": one item on the left keeps a gap of 6")
	check(first.calls == 3, name .. ": with one extra placement, got " .. first.calls)
	Anchor(tip, first, second, "right", false)
	check(Is(first, "LEFT", tip, "RIGHT", 6), name .. ": one item on the right too")
	Anchor(tip, first, second, "left", true)
	check(Is(first, "RIGHT", tip, "LEFT", -6), name .. ": of two on the left, the first keeps it to the tooltip")
	check(Is(second, "TOPRIGHT", first, "TOPLEFT", -6), name .. ": and the second to the first")
	Anchor(tip, first, second, "right", true)
	check(Is(second, "LEFT", tip, "RIGHT", 6), name .. ": of two on the right, the second sits beside the tooltip")
	check(Is(first, "TOPLEFT", second, "TOPRIGHT", 6), name .. ": and the first beside that")
	-- The client places them again a few times a second while the mouse rests.
	first:SetPoint("TOPLEFT", second, "TOPRIGHT")
	check(Is(first, "TOPLEFT", second, "TOPRIGHT", 6), name .. ": the gap does not grow on a refresh")
	first:SetPoint("LEFT", tip, "RIGHT", 20, 5)
	check(first.points.LEFT[3] == 20 and first.points.LEFT[4] == 5, name .. ": a place someone chose on purpose stands")
	first:SetPoint("TOP", tip, 0, 0)
	first:SetPoint("BOTTOMLEFT", tip, "TOPLEFT")
	check(first.points.BOTTOMLEFT[3] == 0, name .. ": and anything that is not side by side is left alone")
end

check(skinnedClose == close, "the chat link tooltip's close button is skinned")
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
