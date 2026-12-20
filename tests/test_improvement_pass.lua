-- Fixes that cross modules: labels that set the least width of a button, the lit
-- border of a box with the keyboard, a second Restock press while the first is
-- still on its way, vehicle rides and Skip Cinematics, and the way out of a
-- vehicle with Extra Buttons off.

local env = sandbox.env
sandbox:loadCore()
sandbox:setupConfig()
local K, C = env.KkthnxUI[1], env.KkthnxUI[2]

-- ---------------------------------------------------------------------------
-- Buttons and edit boxes (Core/Skins.lua)
-- ---------------------------------------------------------------------------
local textWidth, focused, over = 40, false, false
local realCreate = env.CreateFrame
env.CreateFrame = function(...)
	local frame = realCreate(...)
	rawset(frame, "NineSlice", false)
	rawset(frame, "GetTextWidth", function()
		return textWidth
	end)
	rawset(frame, "HasFocus", function()
		return focused
	end)
	rawset(frame, "IsMouseOver", function()
		return over
	end)
	return frame
end
check(K.CreateButton(env.UIParent, "Add", 62):GetWidth() == 62, "a short label keeps the asked width")
textWidth = 63
check(K.CreateButton(env.UIParent, "Hinzufügen", 62):GetWidth() == 75, "a long label widens the button")

local edit = env.CreateFrame("EditBox", nil, env.UIParent)
K.SkinEditBox(edit)
local glow = edit.KKUI_HoverGlow
check(not glow:IsShown(), "an idle box is not lit")
focused, over = true, true
edit:GetScript("OnEditFocusGained")(edit)
check(glow:IsShown(), "a box with the keyboard is lit")
over = false
edit:GetScript("OnLeave")(edit)
check(glow:IsShown(), "and stays lit when the mouse leaves")
focused = false
edit:GetScript("OnEditFocusLost")(edit)
check(not glow:IsShown(), "and goes dark once it loses the keyboard")

-- ---------------------------------------------------------------------------
-- Restock: the second press adds to what the first has on the way
-- ---------------------------------------------------------------------------
textWidth = 50
K:NewModule("Automation")
C.Automation.Restock = true
env.MerchantFrame = realCreate("Frame", "MerchantFrame", env.UIParent)
env.MerchantFrame.selectedTab = 1
rawset(env.MerchantFrame, "FilterDropdown", false)
env.MerchantFrame_UpdateMerchantInfo = function() end
env.MerchantFrame_UpdateBuybackInfo = function() end
env.GetMerchantNumItems = function()
	return 1
end
env.GetMerchantItemID = function()
	return 2512
end
env.GetMerchantItemMaxStack = function()
	return 1000
end
local money, bought = 400, 0
env.GetMoney = function()
	return money
end
env.C_MerchantFrame = { GetItemInfo = function()
	return { name = "Arrow", price = 1, stackCount = 1, numAvailable = -1, isPurchasable = true, isUsable = true, hasExtendedCost = false }
end }
env.C_Item = setmetatable({ GetItemCount = function()
	return 0
end }, { __index = function()
	return function() end
end })
env.BuyMerchantItem = function(_, quantity)
	bought = bought + quantity
end
sandbox:load("Modules/Automation/Restock.lua")
K.SetRestockText("2512:1000")
local Automation = sandbox:module("Automation")
Automation:SetupRestock()
sandbox:fire("MERCHANT_SHOW")
Automation:Restock()
check(bought == 400, "the first press buys what the money allows, got " .. bought)
money = 5000
Automation:Restock()
check(bought == 1000, "the second press buys the rest, got " .. bought)
Automation:Restock()
check(bought == 1000, "a third press buys nothing, got " .. bought)

-- ---------------------------------------------------------------------------
-- Skip Cinematics leaves a vehicle ride alone (Automation/MovieSkip.lua)
-- ---------------------------------------------------------------------------
local cancelled, scene = 0, false
env.CinematicFrame_CancelCinematic = function()
	cancelled = cancelled + 1
end
env.CanCancelScene = function()
	return scene
end
C.Automation.SkipCinematics = true
sandbox:load("Modules/Automation/MovieSkip.lua")
Automation:SetupMovieSkip()
sandbox:fire("CINEMATIC_START", true)
check(cancelled == 1, "a real cinematic is skipped")
sandbox:fire("CINEMATIC_START", false)
check(cancelled == 1, "a vehicle ride is not")
scene = true
sandbox:fire("CINEMATIC_START", false)
check(cancelled == 2, "a scene that can be cancelled is skipped")

-- ---------------------------------------------------------------------------
-- The leave vehicle button does not depend on Extra Buttons
-- ---------------------------------------------------------------------------
K:NewModule("ActionBars")
sandbox:load("Modules/ActionBars/Extras.lua")
local Bars = sandbox:module("ActionBars")
local calls = {}
for _, name in ipairs({ "StyleVehicleLeave", "StyleExtraActionButton", "StyleZoneAbility" }) do
	Bars[name] = function()
		calls[name] = true
	end
end
C.ActionBar.ExtraBar.Enable = false
Bars:CreateExtras()
check(calls.StyleVehicleLeave and not calls.StyleZoneAbility, "only the way out of a vehicle is set up with Extra Buttons off")
C.ActionBar.ExtraBar.Enable = true
Bars:CreateExtras()
check(calls.StyleZoneAbility and calls.StyleExtraActionButton, "all three with it on")
