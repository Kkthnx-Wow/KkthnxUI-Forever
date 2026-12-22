-- Train All counts a skill as learned when the trainer has answered, not when it
-- was asked for.
local env = sandbox.env
local K = sandbox:loadCore()
sandbox:setupConfig({})

local services, money, bought = {}, 1000, 0
env.GetMoney = function()
	return money
end
env.GetNumTrainerServices = function()
	return #services
end
env.GetTrainerServiceInfo = function(index)
	return services[index].name, services[index].state
end
env.GetTrainerServiceCost = function(index)
	return services[index].cost, false
end
env.GetTrainerServiceStepIndex = function() end
env.BuyTrainerService = function()
	bought = bought + 1
end
env.C_Trainer = nil
env.ClassTrainerFrame = env.CreateFrame("Frame", "ClassTrainerFrame", env.UIParent)
env.ClassTrainerTrainButton = env.CreateFrame("Button", "ClassTrainerTrainButton", env.ClassTrainerFrame)
env.ClassTrainerFrame:Show()
K.OnAddOnLoaded = function(_, fn)
	fn()
end
local lines = {}
K.Print = function(text, ...)
	lines[#lines + 1] = { text, ... }
end

local events = {}
sandbox:load("Modules/QoL/Core.lua")
local QoL = sandbox:module("QoL")
QoL.RegisterEvent = function(_, event, fn)
	events[event] = fn
end
sandbox:load("Modules/QoL/TrainAll.lua")
QoL:SetupTrainAll()
local button = env.KKUI_TrainAllButton
check(button ~= nil, "the button is there")
local function Click()
	lines, bought = {}, 0
	services = { { name = "A", state = "available", cost = 30 }, { name = "B", state = "available", cost = 50 } }
	button:GetScript("OnClick")(button)
end

-- The trainer never answers.
Click()
check(bought == 1, "one skill is asked for")
sandbox:runTimers()
check(#lines == 0, "a purchase without an answer is not reported as learned")

-- It answers the first and not the second.
Click()
services[1].state = "used"
events.TRAINER_UPDATE()
sandbox:runTimers()
check(bought == 2, "the next one follows the answer")
check(#lines == 1 and lines[1][2] == 1, "only the answered one counts")
