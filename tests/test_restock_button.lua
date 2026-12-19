-- The Restock button at the merchant (Automation/Restock.lua): where it sits,
-- when it hides, and how wide it is. What it buys is not tested here.

local G = getfenv(0)
local env = sandbox.env
sandbox:loadCore()
sandbox:setupConfig()
local K, C = env.KkthnxUI[1], env.KkthnxUI[2]
C.Automation.Restock = true

local merchant = sandbox.newFrame(sandbox, "Frame", "MerchantFrame", env.UIParent)
local filter = sandbox.newFrame(sandbox, "Button", nil, merchant)
merchant.FilterDropdown = filter
merchant.selectedTab = 1
env.MerchantFrame_UpdateMerchantInfo = function() end
env.MerchantFrame_UpdateBuybackInfo = function() end
env.GetMerchantNumItems = function()
	return 0
end
env.GetMoney = function()
	return 0
end

local textWidth, art = 50, {}
local realCreate = env.CreateFrame
env.CreateFrame = function(kind, name, ...)
	local frame = realCreate(kind, name, ...)
	if name == "KKUI_RestockButton" then
		rawset(frame, "GetTextWidth", function()
			return textWidth
		end)
		local makeTexture = frame.CreateTexture
		rawset(frame, "CreateTexture", function(self, ...)
			art[#art + 1] = makeTexture(self, ...)
			return art[#art]
		end)
	end
	return frame
end

if not K:GetModule("Automation", true) then
	K:NewModule("Automation")
end

local function Open()
	sandbox:load("Modules/Automation/Restock.lua")
	K.SetRestockText("2512:200")
	sandbox:module("Automation"):SetupRestock()
	sandbox:fire("MERCHANT_SHOW")
	return env.KKUI_RestockButton
end
local button = Open()

local function At(point, to, toPoint, x, y)
	local p, rel, relPoint, px, py = button:GetPoint(1)
	return button:GetNumPoints() == 1 and p == point and rel == to and relPoint == toPoint and px == x and py == y
end

check(button:IsShown(), "shown at a merchant when there is a list")
check(At("RIGHT", filter, "LEFT", -6, 0), "left of the filter dropdown")
filter:Hide()
env.MerchantFrame_UpdateMerchantInfo()
check(At("TOPRIGHT", merchant, "TOPRIGHT", -10, -28), "in the corner without the filter")
filter:Show()
env.MerchantFrame_UpdateMerchantInfo()
check(At("RIGHT", filter, "LEFT", -6, 0), "and back beside it")

merchant.selectedTab = 2
env.MerchantFrame_UpdateBuybackInfo()
check(not button:IsShown(), "hidden on the Buyback tab")
sandbox:fire("PLAYER_MONEY")
check(not button:IsShown(), "gold changing there does not bring it back")
merchant.selectedTab = 1
env.MerchantFrame_UpdateMerchantInfo()
check(button:IsShown(), "back on the Merchant tab")

K.SetRestockText("")
check(not button:IsShown(), "hidden with an empty list")
K.SetRestockText("2512:200")
sandbox:fire("MERCHANT_CLOSED")
check(not button:IsShown(), "hidden once the merchant closes")

check(button:GetWidth() == 108 and button:GetHeight() == 28, "as wide as the item name box")
check(#art == 4, "one piece of art for each state")

-- A label too long for that, as some translations are.
textWidth, art = 120.4, {}
button = Open()
check(button:GetWidth() == 145, "a long label widens it")
local fits = true
for _, texture in ipairs(art) do
	fits = fits and math.abs(texture:GetWidth() - 145 * 1040 / 900) < 1e-6
end
check(fits and #art == 4, "and its art follows")

-- Hooking a missing function is an error in game, and the sandbox lets it pass.
local root = G.os.getenv("KKUI_BLIZZARD_CODE") or "../../../BlizzardInterfaceCode/Interface/AddOns"
local file = G.io.open(root .. "/Blizzard_UIPanels_Game/Mainline/MerchantFrame.lua", "rb")
if file then
	local blizzard = file:read("*a")
	file:close()
	local code = assert(G.io.open("Modules/Automation/Restock.lua", "rb"))
	local count = 0
	for name in code:read("*a"):gmatch('hooksecurefunc%("([%w_]+)"') do
		count = count + 1
		check(blizzard:find("function " .. name .. "(", 1, true) ~= nil, "Blizzard still has " .. name)
	end
	code:close()
	check(count == 2, "both hooks are checked")
end
check(#sandbox.errors == 0, "no errors")
