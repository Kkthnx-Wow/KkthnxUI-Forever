-- Review fixes in Modules/Misc: the battle rez row only where the game has a
-- charge pool, digit grouping through the client's own formatter, one max
-- level rule for the XP bar and the AFK screen, and the trimmed /kkroll.
local K, C, L = sandbox:loadCore()
sandbox:setupConfig({})
local env = sandbox.env

local printed = {}
K.Print = function(msg)
	printed[#printed + 1] = tostring(msg)
end
K.CreateMover = function() end
-- The panel's art is not what is checked here.
for _, name in ipairs({ "SkinButton", "StyleButtonStates", "StyleCooldownSwipe", "CreateBorder", "CreateGradientBackground", "CreateTextShade" }) do
	K[name] = function() end
end

-- ---------------------------------------------------------------------------
-- Group Tools: battle rez row
-- ---------------------------------------------------------------------------
local charges
env.C_Spell = {
	GetSpellCharges = function()
		return charges
	end,
	GetSpellTexture = function()
		return 136080
	end,
}
env.IsInGroup = function()
	return true
end
local group = {}
env.IsInRaid = function()
	return group.raid or false
end
env.UnitIsGroupLeader = function()
	return group.leader or false
end
env.UnitIsGroupAssistant = function()
	return group.assistant or false
end
C.GroupTools.Enable = true
sandbox:load("Modules/Misc/GroupTools.lua")
local Tools = sandbox:module("GroupTools")

local function BuildTools()
	Tools.ResRow = nil
	local tab = sandbox.newFrame(sandbox, "Button", nil, env.UIParent)
	Tools:BuildPanel(tab)
	return Tools.Panel:GetHeight(), Tools.ResRow
end

charges = nil
local plainHeight, plainRow = BuildTools()
check(plainRow == nil, "no charge pool, no battle rez row")
charges = { currentCharges = 1, maxCharges = 1, cooldownStartTime = 0, cooldownDuration = 0 }
local poolHeight, poolRow = BuildTools()
check(poolRow ~= nil, "a charge pool builds the battle rez row")
check(poolHeight > plainHeight, "the row's space is only reserved when it is built (" .. plainHeight .. " vs " .. poolHeight .. ")")

-- ---------------------------------------------------------------------------
-- Group Tools: greyed buttons say why
-- ---------------------------------------------------------------------------
local enabled = {}
for _, button in ipairs(Tools.leaderButtons) do
	rawset(button, "SetEnabled", function(self, on)
		enabled[self] = on
	end)
end
local function Reasons(raid, leads, assists)
	group.raid, group.leader, group.assistant = raid, leads, assists
	Tools:UpdateLeaderState()
	local convert, disband = Tools.convertButton, Tools.disbandButton
	check(enabled[convert] == (convert.KKUI_Why == nil) and enabled[disband] == (disband.KKUI_Why == nil), "a button is greyed exactly when it has a reason")
	return convert.KKUI_Why, disband.KKUI_Why
end
local why, whyDisband = Reasons(false, true, false)
check(why == nil and whyDisband == nil, "a party leader can convert and disband")
why, whyDisband = Reasons(true, true, false)
check(why == L["The group is already a raid."] and whyDisband == nil, "a raid cannot be converted again")
why, whyDisband = Reasons(true, false, true)
check(whyDisband == L["Only the group leader can do this."], "an assistant cannot disband")
why, whyDisband = Reasons(false, false, false)
check(why == L["Only the group leader or an assistant can do this."] and whyDisband, "a member can do neither")

-- ---------------------------------------------------------------------------
-- Death log: digit grouping
-- ---------------------------------------------------------------------------
sandbox:load("Modules/Misc/DeathLog.lua")
local DL = sandbox:module("DeathLog")
check(DL.FormatNumber(1234) == "1,234", "the fallback groups with a comma")
env.BreakUpLargeNumbers = function(value)
	return "<" .. value .. ">"
end
check(DL.FormatNumber(1234.4) == "<1234>", "the client's formatter does the grouping when it is there")

-- ---------------------------------------------------------------------------
-- Max level: one rule for the XP bar and the AFK screen
-- ---------------------------------------------------------------------------
env.UnitLevel = function()
	return 59
end
env.GetMaxPlayerLevel = function()
	return 60
end
env.GetMaxLevelForPlayerExpansion = function()
	return 60
end
env.IsXPUserDisabled = function()
	return false
end
env.IsRestrictedAccount = function()
	return false
end
env.IsTrialAccount = function()
	return false
end
env.IsVeteranTrialAccount = function()
	return false
end
local effectiveCap = true
env.GameRulesUtil = {
	IsPlayerAtEffectiveMaxLevel = function()
		return effectiveCap
	end,
}
env.UnitXP = function()
	return 100
end
env.UnitXPMax = function()
	return 1000
end
env.GetXPExhaustion = function()
	return 500
end

sandbox:load("Modules/Misc/ExpRep.lua")
check(type(K.IsPlayerAtMaxLevel) == "function", "the XP bar's max level rule is shared")
check(K.IsPlayerAtMaxLevel() == true, "an effective cap below the level cap counts as max level")

sandbox:load("Modules/Misc/AFKFacts.lua")
local reads = {}
for _, entry in ipairs(K.AFKFacts.PLAYER) do
	reads[entry.key] = entry.read
end
check(reads.level() == nil, "no levels-left fact at an effective cap")
check(reads.rested() == nil, "no rested fact at an effective cap")
effectiveCap = false
check(reads.level() ~= nil, "the levels-left fact shows while levelling")
check(reads.rested() ~= nil, "the rested fact shows while levelling")

-- ---------------------------------------------------------------------------
-- /kkroll: test and clear only
-- ---------------------------------------------------------------------------
C.Loot.RollFrames = true
env.C_LootHistory = nil
sandbox:load("Modules/Misc/LootRoll.lua")
local Roll = sandbox:module("LootRoll")
Roll:OnEnable()
local slash = env.SlashCmdList.KKUI_LOOTROLL
check(type(slash) == "function", "/kkroll is registered")
if slash then
	printed = {}
	slash("hit")
	local text = printed[1] or ""
	check(text:find("/kkroll test", 1, true) ~= nil, "an unknown command lists the commands")
	check(text:find("hit", 1, true) == nil and text:find("width", 1, true) == nil, "the layout tools are gone from the list: " .. text)
end
check(L ~= nil, "locale table loaded")
