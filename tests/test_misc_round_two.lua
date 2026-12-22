-- Misc fixes: time away counts across a loading screen and once a hidden flag
-- can be read, auto repair goes past the gold ledger's hook, and your own roll
-- is filed under one name.
local env = sandbox.env
local SECRET = {}
env.issecretvalue = function(v)
	return v == SECRET
end
local now, afk = 1000, false
env.GetTime = function()
	return now
end
env.time = function()
	return 1765000000 + now
end
env.UnitIsAFK = function()
	return afk
end
env.UnitName = function()
	return "Ann", "Lee"
end
env.GetMoney = function()
	return 5000
end
env.GetXPExhaustion = function()
	return 0
end
env.GameTime_GetTime = function()
	return "12:00"
end
env.GetSessionTime = function()
	return now
end
env.UnitGUID = function()
	return "Player-1-A"
end
env.UnitLevel = function()
	return 20
end
env.UnitXP = function()
	return 0
end
env.UnitXPMax = function()
	return 1000
end
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Misc.AFKScreen = false
sandbox:load("Modules/Misc/AFKFacts.lua")
sandbox:load("Modules/Misc/AFKScreen.lua")
local AFK = sandbox:module("AFKScreen")
AFK:OnEnable()
local function Away()
	return K.DB.afkSession.away
end
afk = true
sandbox:fire("PLAYER_FLAGS_CHANGED", "player")
now, afk = now + 100, false
sandbox:fire("PLAYER_ENTERING_WORLD")
check(Away() == 100, "coming back on a loading screen counts the time away, got " .. tostring(Away()))
afk = true
sandbox:fire("PLAYER_FLAGS_CHANGED", "player")
now, afk = now + 50, SECRET
sandbox:fire("PLAYER_FLAGS_CHANGED", "player")
check(Away() == 100, "a hidden flag changes nothing")
afk = false
sandbox:fire("ADDON_RESTRICTION_STATE_CHANGED")
sandbox:runTimers()
check(Away() == 150, "it is read again once it can be, got " .. tostring(Away()))

-- An invite that is turned away leaves the screen up. Payload as in the game's
-- docs: name, four role and realm flags, allowMultipleRoles, GUID, session flag.
local closed, askedGUID = 0, nil
local realClose = AFK.Close
AFK.Close = function()
	closed = closed + 1
end
K.DeclinesInvite = function(_, guid)
	askedGUID = guid
	return guid == "stranger"
end
AFK:OnExitEvent("PARTY_INVITE_REQUEST", "Bob", false, false, false, true, false, "stranger", false)
check(closed == 0 and askedGUID == "stranger", "a stranger's declined invite does not close the away screen")
AFK:OnExitEvent("PARTY_INVITE_REQUEST", "Ann", false, false, false, true, false, "friend", false)
check(closed == 1, "a friend's does")
AFK:OnExitEvent("READY_CHECK")
check(closed == 2, "so does anything else")
AFK.Close = realClose

-- ---------------------------------------------------------------------------
-- Auto repair and hooks on the game's function
-- ---------------------------------------------------------------------------
local heard = 0
env.RepairAllItems = function() end
env.GetRepairAllCost = function()
	return 300, true
end
env.CanMerchantRepair = function()
	return true
end
env.IsInGuild = function()
	return false
end
sandbox:load("Modules/Automation/Core.lua")
local Auto = sandbox:module("Automation")
Auto.MerchantSkipped = function()
	return false
end
sandbox:load("Modules/Automation/AutoRepair.lua")
env.hooksecurefunc("RepairAllItems", function()
	heard = heard + 1
end)
C.Automation.AutoRepair = true
Auto:SetupAutoRepair()
sandbox:fire("MERCHANT_SHOW")
check(heard == 1, "an automatic repair is heard by a hook set after the file loaded")

-- ---------------------------------------------------------------------------
-- Your own roll under one name
-- ---------------------------------------------------------------------------
check(K.PlayerFullName() == "Ann Lee", "the name in chat lines carries the surname")
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
