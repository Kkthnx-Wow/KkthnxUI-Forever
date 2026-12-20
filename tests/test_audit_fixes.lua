-- Small fixes from the December 2026 review that have no test file of their own.
local env = sandbox.env
local K, C = sandbox:loadCore()
sandbox:setupConfig({})

-- ---------------------------------------------------------------------------
-- Lower case in other languages (Core/API.lua)
-- ---------------------------------------------------------------------------
check(K.Lower("Castbar HEIGHT") == "castbar height", "plain letters")
check(K.Lower("ÄÖÜ ÉÈÇ") == "äöü éèç", "accented capitals")
check(K.Lower("ПОЛОСА ЁЖ") == "полоса ёж", "Cyrillic capitals")
check(K.Lower("straße × größe") == "straße × größe", "signs and small letters stay")
check(K.Upper("Gameplay") == "GAMEPLAY" and K.Upper("Jouabilité äöü") == "JOUABILITÉ ÄÖÜ", "upper case, accents included")
check(K.Upper("Бой полоса ёж") == "БОЙ ПОЛОСА ЁЖ", "Cyrillic upper case")
check(K.Upper("größe ÷ 战斗 전투") == "GRÖßE ÷ 战斗 전투", "other signs stay")
check(K.Lower("설정 选项") == "설정 选项", "scripts without capitals stay")

-- ---------------------------------------------------------------------------
-- Durability colours (Core/API.lua)
-- ---------------------------------------------------------------------------
check(K.DurabilityColor(0.2) == "negative" and K.DurabilityColor(0.5) == "warning" and K.DurabilityColor(0.51) == "text", "durability colours")

-- ---------------------------------------------------------------------------
-- Version messages go out once a group (Misc/VersionCheck.lua)
-- ---------------------------------------------------------------------------
local channel, sent = "PARTY", 0
K.GroupChannel = function()
	return channel
end
K.ChatLocked = function()
	return false
end
env.InCombatLockdown = function()
	return false
end
env.GetTime = function()
	return sandbox.clock
end
-- The game's result codes: 0 went out, 3 is a throttle, 5 is not in a group.
local answer = 0
env.Enum = setmetatable({ SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3, NotInGroup = 5, ChannelThrottle = 8, AddOnMessageLockdown = 11 } }, { __index = env.Enum })
env.C_ChatInfo = setmetatable({ SendAddonMessage = function()
	sent = sent + 1
	return answer
end }, { __index = function()
	return function() end
end })
sandbox.clock = 1000
K.Version = "1.1.20"
sandbox:load("Modules/Misc/VersionCheck.lua")
local Version = sandbox:module("VersionCheck")
Version:OnGroupChanged()
local first = sent
check(first == 1, "joining a group sends the version, got " .. first)
for _ = 1, 5 do
	sandbox.clock = sandbox.clock + 120
	Version:OnGroupChanged()
end
check(sent == first, "a changing roster sends nothing more")
channel = "RAID"
Version:OnGroupChanged()
check(sent == first + 1, "a group that becomes a raid sends again")
answer, channel = 5, "INSTANCE_CHAT"
Version:OnGroupChanged()
answer = 0
Version:OnGroupChanged()
check(sent == first + 3, "a refused message is sent again on the next roster change, got " .. sent - first)
Version:OnGroupChanged()
check(sent == first + 3, "and once only")

-- ---------------------------------------------------------------------------
-- Restock: a purchase that never went out is not counted as on its way
-- ---------------------------------------------------------------------------
C.Automation.Restock = true
if not K:GetModule("Automation", true) then
	K:NewModule("Automation")
end
env.BUYBACK_ITEMS_PER_PAGE = 12
local bought, shelf = {}, { 2512, 2515 }
env.MerchantFrame = sandbox.newFrame(sandbox, "Frame", "MerchantFrame", env.UIParent)
env.MerchantFrame.selectedTab = 1
rawset(env.MerchantFrame, "FilterDropdown", false)
env.MerchantFrame_UpdateMerchantInfo = function() end
env.MerchantFrame_UpdateBuybackInfo = function() end
env.GetMerchantNumItems = function()
	return #shelf
end
env.GetMerchantItemID = function(index)
	return shelf[index]
end
env.GetMerchantItemMaxStack = function()
	return 200
end
env.GetMoney = function()
	return 1000000
end
env.C_MerchantFrame = { GetItemInfo = function(index)
	return { name = "Arrow " .. index, price = 10, stackCount = 200, numAvailable = -1, isPurchasable = true, isUsable = true, hasExtendedCost = false }
end }
env.C_Item = setmetatable({ GetItemCount = function()
	return 0
end }, { __index = function()
	return function() end
end })
env.BuyMerchantItem = function(index, quantity)
	bought[#bought + 1] = shelf[index] .. ":" .. quantity
end
local realCreate = env.CreateFrame
env.CreateFrame = function(...)
	local frame = realCreate(...)
	rawset(frame, "GetTextWidth", function()
		return 50
	end)
	return frame
end
local tick
env.C_Timer.NewTicker = function(_, fn)
	tick = fn
	return { Cancel = function()
		tick = nil
	end }
end
sandbox:load("Modules/Automation/Restock.lua")
K.SetRestockText("2512:200, 2515:200")
local Automation = sandbox:module("Automation")
Automation:SetupRestock()
sandbox:fire("MERCHANT_SHOW")
Automation:Restock()
check(#bought == 1 and bought[1] == "2512:200", "the first purchase goes out at once, got " .. table.concat(bought, ","))
shelf[2] = 9999
if tick then
	tick()
end
check(#bought == 1, "an item that left the shelf is skipped")
shelf[2] = 2515
Automation:Restock()
check(#bought == 2 and bought[2] == "2515:200", "and can be bought once it is back, got " .. table.concat(bought, ","))

-- ---------------------------------------------------------------------------
-- A whisper the chat filter hides is hidden from every listener (QoL/BlockInvites.lua)
-- ---------------------------------------------------------------------------
local Chat = K:GetModule("Chat", true) or K:NewModule("Chat")
Chat.AdMessageFilter = function(_, _, msg)
	return msg == "cheap gold"
end
if not K:GetModule("QoL", true) then
	K:NewModule("QoL")
end
C.QoL.BlockWhispers = false
sandbox:load("Modules/QoL/BlockInvites.lua")
check(K.HidesWhisper("CHAT_MSG_WHISPER", "cheap gold", "Seller") == true, "an ad counts as hidden with stranger blocking off")
check(K.HidesWhisper("CHAT_MSG_WHISPER", "hello", "Friend") == false, "a normal whisper does not")
check(K.HidesWhisper("CHAT_MSG_SAY", "cheap gold", "Seller") == false, "and only whispers are asked about")
