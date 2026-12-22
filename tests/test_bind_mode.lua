-- Keybind mode closed by combat: the changes are kept, and a character's own keys
-- are never swapped for the account's without the Save button.
local env = sandbox.env
getfenv(0).require("wowapi").install(sandbox, { class = "HUNTER" })
local current, saved, loaded = 2, {}, {}
env.GetCurrentBindingSet = function()
	return current
end
env.SaveBindings = function(set)
	saved[#saved + 1] = set
	current = set
end
env.LoadBindings = function(set)
	loaded[#loaded + 1] = set
end
env.SetBinding = function()
	return true
end
env.GetBindingKey = function() end
env.GetBindingAction = function()
	return ""
end
env.GetBindingText = function(key)
	return key
end
for _, name in ipairs({ "IsAltKeyDown", "IsControlKeyDown", "IsShiftKeyDown", "IsMetaKeyDown", "InCombatLockdown" }) do
	env[name] = function()
		return false
	end
end
local K = sandbox:loadCore()
sandbox:setupConfig({})
local frames = {}
sandbox.onCreateFrame = function(frame)
	frame.KKUI_Mover, frame.NineSlice = false, false
	frames[#frames + 1] = frame
end
sandbox:load("Modules/ActionBars/Core.lua")
sandbox:load("Modules/ActionBars/BindMode.lua")
local AB = sandbox:module("ActionBars")
AB.BarDefs = { { key = "Bar1", bindName = "ACTIONBUTTON" } }
local bar = env.CreateFrame("Frame", "TestBar", env.UIParent)
local button = env.CreateFrame("CheckButton", "TestButton", bar)
bar.buttons = { button }
AB.bars = { Bar1 = bar }

-- Opens the mode, sets the "This character only" box, binds a key, and pulls.
local function Fight(set, characterOnly)
	current, saved, loaded = set, {}, {}
	AB:ToggleBindMode()
	local box, keys
	for _, frame in ipairs(frames) do
		if type(rawget(frame, "Character")) == "table" then
			box = frame.Character
		end
		if frame.GetScript and frame:GetScript("OnKeyDown") then
			keys = frame
		end
	end
	box.GetChecked = function()
		return characterOnly
	end
	button:GetScript("OnEnter")(button)
	keys:GetScript("OnKeyDown")(keys, "F")
	sandbox:fire("PLAYER_REGEN_DISABLED")
end

Fight(2, false)
check(#loaded == 0, "combat never loads the account's keys over the character's")
check(#saved == 1 and saved[1] == 2, "the changes are saved with the character")
Fight(2, true)
check(#loaded == 0 and #saved == 1 and saved[1] == 2, "nothing else with the box ticked")
Fight(1, true)
check(#loaded == 0 and #saved == 1 and saved[1] == 2, "from account keys a ticked box starts the character's own set")
Fight(1, false)
check(#saved == 1 and saved[1] == 1, "and unticked they stay account keys")
