-- The loss of control skin (Modules/Skins/LossOfControl.lua): the game's frame is
-- dressed and never driven, and Test shows a stand-in that gives way to it.
local env = sandbox.env
local clock = 50
env.GetTime = function()
	return clock
end
env.LOSS_OF_CONTROL_DISPLAY_STUN = "Stunned"
env.LOSS_OF_CONTROL_SECONDS = "seconds"
env.SOUNDKIT = env.SOUNDKIT or {}
env.SOUNDKIT.UI_LOSS_OF_CONTROL_START = 1
env.PlaySound = function() end
local cvar = true
env.C_CVar = env.C_CVar or {}
env.C_CVar.GetCVarBool = function()
	return cvar
end
sandbox.frameIndexNil = {}
sandbox.frameIndex = function(self, key)
	if key == "GetStringWidth" then
		return function()
			return 90
		end
	elseif key == "RedLineTop" or key == "RedLineBottom" or key == "KKUI_Border" then
		return sandbox.frameIndexNil
	end
	return nil
end

local real = env.CreateFrame("Frame", "LossOfControlFrame")
real:Hide()
for _, key in ipairs({ "blackBg", "RedLineTop", "RedLineBottom", "Icon" }) do
	real[key] = real:CreateTexture()
end
real.AbilityName = real:CreateFontString()
real.Cooldown = env.CreateFrame("Cooldown", nil, real)
real.TimeLeft = env.CreateFrame("Frame", nil, real)
real.TimeLeft.NumberText = real.TimeLeft:CreateFontString()
real.TimeLeft.SecondsText = real.TimeLeft:CreateFontString()
real.Anim = env.CreateFrame("Frame", nil, real)
local moved = 0
real.SetPoint = function()
	moved = moved + 1
end
local before = {}
for key in pairs(real) do
	before[key] = true
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.DisablePixelSnap = function() end
local printed = 0
K.Print = function()
	printed = printed + 1
end
sandbox:load("Modules/Skins/LossOfControl.lua")
local LoC = sandbox:module("LossOfControl")

C.Skins.LossOfControl = false
LoC:OnEnable()
check(real.blackBg:GetAlpha() == 1, "with the option off the alert keeps the game's look")
LoC:Test()
check(rawget(env, "KKUI_LossOfControlTest") == nil, "and there is nothing to test")

C.Skins.LossOfControl = true
LoC:Test()
check(env.KKUI_LossOfControlTest:IsShown(), "Test works right after the option is switched on")
LoC:Test()
check(real.blackBg:GetAlpha() == 0 and real.RedLineTop:GetAlpha() == 0 and real.RedLineBottom:GetAlpha() == 0, "the game's plate and thick lines are gone")
check(moved == 0 and not real:IsShown(), "the game's frame is neither moved nor shown")
local added = {}
for key in pairs(real) do
	if not before[key] then
		added[#added + 1] = key
	end
end
check(#added == 0, "nothing is written onto it (" .. table.concat(added, ", ") .. ")")

local edge
real.Cooldown.SetDrawEdge = function(_, on)
	edge = on
end
edge = true
real.Cooldown:SetCooldown(1, 5)
check(edge == false, "the game cannot bring its bright edge back")

-- The border waits while the icon jumps in.
local holder
for _, f in ipairs(sandbox.frames) do
	if rawget(f, "__parent") == real and rawget(f, "KKUI_Border") then
		holder = f
	end
end
check(holder and holder:IsShown(), "the icon has our border")
real.Anim:GetScript("OnPlay")(real.Anim)
check(not holder:IsShown(), "which is away while the icon jumps")
real.Anim:GetScript("OnFinished")(real.Anim)
check(holder:IsShown(), "and back once it lands")
real.Anim:GetScript("OnPlay")(real.Anim)
real:GetScript("OnHide")(real)
check(holder:IsShown(), "an alert cut short does not leave the next one without it")

LoC:Test()
local test = env.KKUI_LossOfControlTest
check(test and test:IsShown() and not real:IsShown(), "Test shows a stand-in")
check(test.AbilityName:GetText() == "Stunned" and test.TimeLeft.NumberText:GetText() == "6.0", "that reads like the real one")
check(printed == 0, "without a word in chat")
clock = clock + 2.5
test:GetScript("OnUpdate")(test, 0.1)
check(test.TimeLeft.NumberText:GetText() == "3.5", "it counts down")
real:GetScript("OnShow")(real)
check(not test:IsShown(), "and gives way to the real alert")
cvar = false
LoC:Test()
check(test:IsShown() and printed == 1, "it says so when the alerts are off in the game's options")
clock = clock + 7
test:GetScript("OnUpdate")(test, 0.1)
check(not test:IsShown(), "it goes away on its own")
LoC:Test()
LoC:Test()
check(not test:IsShown(), "a second press puts it away")
