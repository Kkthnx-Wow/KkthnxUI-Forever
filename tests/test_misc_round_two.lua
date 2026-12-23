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
env.StaticPopup_FindVisible = function() end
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
env.GuildInviteFrame = env.CreateFrame("Frame", "GuildInviteFrame")
env.GuildInviteFrame:Hide()
AFK:OnExitEvent("GUILD_INVITE_REQUEST", "Bob", "Guild")
sandbox:runTimers()
check(closed == 2, "a guild invite that was turned away leaves the screen up")
env.GuildInviteFrame:Show()
AFK:OnExitEvent("GUILD_INVITE_REQUEST", "Bob", "Guild")
sandbox:runTimers()
check(closed == 3, "one that waits for an answer closes it")
env.GuildInviteFrame:Hide()
AFK:OnExitEvent("QUEST_ACCEPT_CONFIRM", "Bob", "Escort", 1)
sandbox:runTimers()
check(closed == 3, "a shared quest that was accepted for you leaves it up")
AFK.Close = realClose

-- Hiding the interface under a group invite would turn the invite down.
do
	local opened, popup = 0, nil
	local realOpen = AFK.Open
	AFK.Open = function()
		opened = opened + 1
	end
	env.StaticPopup_FindVisible = function(which)
		return which == popup and {} or nil
	end
	C.Misc.AFKScreen, popup = true, "PARTY_INVITE"
	afk = true
	sandbox:fire("PLAYER_FLAGS_CHANGED", "player")
	check(opened == 0, "the screen waits while a group invite is up")
	AFK:ToggleTest()
	check(opened == 0, "so does its test")
	popup = "QUIT"
	AFK:TryOpen()
	check(opened == 0, "and it does not stop a quit")
	popup = nil
	AFK:TryOpen()
	check(opened == 1, "it opens once the invite is answered")
	afk = false
	sandbox:fire("PLAYER_FLAGS_CHANGED", "player")
	C.Misc.AFKScreen, AFK.Open = false, realOpen
end

-- Auto repair hooks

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

-- Own roll name

check(K.PlayerFullName() == "Ann Lee", "the name in chat lines carries the surname")
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
