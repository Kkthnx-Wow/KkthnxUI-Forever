-- The button library with its real drawing code: the red out of range key, the
-- checked mark, loss of control, charges, the flyout direction, and clicks on a
-- host's own secure button. Also the glow library's size after a layout change.

local env = sandbox.env

local calls = {}
local function Count(name)
	calls[name] = (calls[name] or 0) + 1
end

-- What the fake action bar answers.
local slotHas, current, autoCastPet, range = true, false, false, nil
local loc = { startTime = 0, duration = 0, isActive = false, shouldReplaceNormalCooldown = false }
local DURATION = {}
env.C_ActionBar = {
	HasAction = function()
		return slotHas
	end,
	GetActionTexture = function()
		return 1
	end,
	GetActionInfo = function()
		return "spell", 10, "spell"
	end,
	IsUsableAction = function()
		return true, false
	end,
	IsCurrentAction = function()
		return current
	end,
	IsAutoRepeatAction = function()
		return false
	end,
	IsAutoCastPetAction = function()
		return autoCastPet
	end,
	IsActionInRange = function()
		return range
	end,
	EnableActionRangeCheck = function() end,
	GetActionCooldownDuration = function()
		Count("cooldown")
		return DURATION
	end,
	GetActionChargeDuration = function()
		return DURATION
	end,
	GetActionLossOfControlCooldownInfo = function()
		Count("locInfo")
		return loc
	end,
	GetActionLossOfControlCooldownDuration = function()
		Count("locDuration")
		return DURATION
	end,
	GetActionDisplayCount = function()
		Count("count")
		return ""
	end,
}
env.C_LevelLink = {
	IsActionLocked = function()
		return false
	end,
}
env.CreateColor = function(r, g, b)
	return { r = r, g = g, b = b }
end
env.GetBindingKey = function()
	return "A"
end
env.GetBindingText = function(key)
	return key
end
local keyDownCVar = true
env.C_CVar = {
	GetCVarBool = function(name)
		return name == "ActionButtonUseKeyDown" and keyDownCVar
	end,
}
env.GetCVarBool = env.C_CVar.GetCVarBool
env.NUM_ACTIONBAR_BUTTONS = 12

-- Attributes are kept, so a click can be followed through the snippet below.
local wraps = {}
env.SecureHandlerWrapScript = function(frame, script, header, snippet)
	wraps[frame] = wraps[frame] or {}
	wraps[frame][script] = { header = header, snippet = snippet }
end
env.SecureHandlerSetFrameRef = function() end
env.CreateFrame = function(kind, name, parent)
	local frame = sandbox.newFrame(sandbox, kind, name, parent)
	local attributes = {}
	rawset(frame, "SetAttribute", function(_, key, value)
		attributes[key] = value
	end)
	rawset(frame, "GetAttribute", function(_, key)
		return attributes[key]
	end)
	return frame
end

env.LibStub = { libs = {}, minors = {}, minor = 0 }
sandbox:load("Libraries/LibStub/LibStub.lua")
sandbox:load("Libraries/CallbackHandler-1.0/CallbackHandler-1.0.lua")
for _, file in ipairs({ "Core", "Update", "Events", "Flyout", "Secure" }) do
	sandbox:load("Libraries/LibActionButtonKit-1.0/" .. file .. ".lua")
end
local Kit = env.LibStub("LibActionButtonKit-1.0")
local Update = Kit.Update

-- A button with the regions the drawing code writes to.
local bar = env.CreateFrame("Frame", "KitTestBar")
bar:SetAttribute("actionpage", 1)
local button = env.CreateFrame("CheckButton", "KitTestButton", bar)
for _, part in ipairs({ "icon", "HotKey", "Count", "Name", "Border", "Flash", "LevelLinkLock", "FlyoutArrow", "cooldown", "chargeCooldown", "lossOfControlCooldown" }) do
	rawset(button, part, env.CreateFrame("Region", nil, button))
end
rawset(button.Name, "GetUnboundedStringWidth", false)
local keyColor
rawset(button.HotKey, "SetVertexColor", function(_, r, g, b)
	keyColor = { r, g, b }
end)
local checked, setChecked = false, 0
rawset(button, "GetChecked", function()
	return checked
end)
rawset(button, "SetChecked", function(_, value)
	checked = value and true or false
	setChecked = setChecked + 1
end)
for _, part in ipairs({ "cooldown", "chargeCooldown", "lossOfControlCooldown" }) do
	local region = button[part]
	rawset(region, "Clear", function()
		region.swipe = nil
	end)
	rawset(region, "SetCooldownFromDurationObject", function(_, duration)
		region.swipe = duration
	end)
end

local RED, MANA, GREY = { 0.8, 0.1, 0.1 }, { 0.5, 0.5, 1 }, { 0.4, 0.4, 0.4 }
local options = {
	rangeTint = "hotkey",
	showHotKey = true,
	showGrid = true,
	showCount = true,
	bindingName = "ACTIONBUTTON1",
	colors = { range = RED, mana = MANA, unusable = GREY },
}
Kit.data[button] = { bar = bar, index = 1, slot = 1, options = options }
Kit.barButtons[bar] = { button }
local buttonData = Kit.data[button]

local function IsRed()
	return keyColor ~= nil and keyColor[1] == RED[1] and keyColor[2] == RED[2]
end

-- ---------------------------------------------------------------------------
-- The key goes back to its normal colour
-- ---------------------------------------------------------------------------

buttonData.inRange = false
Update.Tint(button)
check(IsRed(), "an action out of range turns the key red")
slotHas, buttonData.inRange = false, nil
Update.Tint(button)
check(not IsRed(), "an emptied slot gives the key its colour back")

slotHas, buttonData.inRange = true, false
Update.Tint(button)
options.rangeTint = "icon"
Update.Tint(button)
check(not IsRed(), "leaving the Hotkey Only choice gives the key its colour back")
keyColor = nil
Update.Tint(button)
check(keyColor == nil, "a key that was never red is left alone")
buttonData.inRange = nil

-- ---------------------------------------------------------------------------
-- The checked mark
-- ---------------------------------------------------------------------------

current, setChecked = true, 0
Update.Checked(button)
check(checked and setChecked == 1, "the current action is checked")
Update.Checked(button)
check(setChecked == 1, "an unchanged mark is not written again")
checked = false -- what a click on a check button does by itself
Update.Checked(button)
check(checked, "a mark the click flipped is put back")
autoCastPet = true
Update.Checked(button)
check(not checked, "a pet ability on autocast is not marked as in use")
autoCastPet, current = false, false
local isAutoCast = Kit.api.IsAutoCastPetAction
Kit.api.IsAutoCastPetAction = nil
current = true
check(pcall(Update.Checked, button) and checked, "a client without the autocast question still marks")
Kit.api.IsAutoCastPetAction, current = isAutoCast, false

-- ---------------------------------------------------------------------------
-- Loss of control
-- ---------------------------------------------------------------------------

button.lossOfControlCooldown.swipe = DURATION
calls = {}
Update.Cooldown(button)
check(calls.locInfo == 1 and not calls.locDuration, "no stun: one question, no duration object")
check(button.lossOfControlCooldown.swipe == nil, "and an old stun swipe is cleared")
check(button.cooldown.swipe == DURATION, "and the normal cooldown shows")

loc = { startTime = 1, duration = 5, isActive = true, shouldReplaceNormalCooldown = true }
Update.Cooldown(button)
check(button.lossOfControlCooldown.swipe == DURATION, "a stun shows its swipe")
check(button.cooldown.swipe == nil and button.chargeCooldown.swipe == nil, "a longer stun stands in for the cooldown")
loc = { startTime = 1, duration = 5, isActive = true, shouldReplaceNormalCooldown = false }
Update.Cooldown(button)
check(button.lossOfControlCooldown.swipe == DURATION and button.cooldown.swipe == DURATION, "a shorter stun shows beside the cooldown")

-- A client that returns loose values and has no duration object for it.
local api, oldInfo, oldDuration = Kit.api, Kit.api.GetActionLossOfControlCooldownInfo, Kit.api.GetActionLossOfControlCooldownDuration
api.GetActionLossOfControlCooldownDuration = nil
api.GetActionLossOfControlCooldownInfo = function()
	return 3, 8
end
local loose
rawset(button.lossOfControlCooldown, "SetCooldown", function(_, start, duration)
	loose = { start, duration }
end)
Update.Cooldown(button)
check(loose and loose[1] == 3 and loose[2] == 8, "loose loss of control values still work")
api.GetActionLossOfControlCooldownInfo, api.GetActionLossOfControlCooldownDuration = oldInfo, oldDuration

-- ---------------------------------------------------------------------------
-- Charges and the flyout direction do only what they need to
-- ---------------------------------------------------------------------------

local eventFrame = Kit.Events.frame
local onEvent = eventFrame:GetScript("OnEvent")
calls = {}
onEvent(eventFrame, "SPELL_UPDATE_CHARGES")
check(calls.count == 1 and not calls.cooldown, "a charge event updates the count and not every cooldown")
onEvent(eventFrame, "ACTIONBAR_UPDATE_COOLDOWN")
check(calls.cooldown == 1, "the cooldown event still updates the cooldowns")

local refreshed, arrows = 0, 0
local oldRefresh, oldArrow = Update.Refresh, Update.FlyoutArrow
Update.Refresh = function()
	refreshed = refreshed + 1
end
Update.FlyoutArrow = function()
	arrows = arrows + 1
end
Kit:SetFlyoutDirection(bar, "DOWN")
Update.Refresh, Update.FlyoutArrow = oldRefresh, oldArrow
check(bar:GetAttribute("kit-flyoutdir") == "DOWN", "the flyout direction is stored")
check(arrows == 1 and refreshed == 0, "a flyout direction turns the arrows and redraws nothing else")
check(pcall(Kit.SetFlyoutDirection, Kit, env.CreateFrame("Frame"), "UP"), "a bar without buttons is fine")

-- ---------------------------------------------------------------------------
-- Clicks on a host's own button: a key follows the setting, the mouse never
-- ---------------------------------------------------------------------------

check(type(Kit.SetupClicks) == "function", "a host can give its own button the same clicks")
if type(Kit.SetupClicks) == "function" then
	local header = env.CreateFrame("Frame")
	local own = env.CreateFrame("Button", "KitTestOwn", header)
	local registered
	rawset(own, "RegisterForClicks", function(_, ...)
		registered = table.concat({ ... }, " ")
	end)
	Kit:SetupClicks(own, header)
	check(registered == "AnyUp AnyDown", "both halves of a click reach the button")
	local wrap = wraps[own] and wraps[own].OnClick
	check(wrap and wrap.header == header, "the click is wrapped with the host's header")
	check(wraps[own] and not wraps[own].OnDragStart, "and dragging is left alone")

	local function Press(mouse)
		local fn = assert(loadstring("return function(self, button) " .. wrap.snippet .. " end"))()
		fn(own, mouse)
		return own:GetAttribute("useOnKeyDown")
	end
	check(Press("LeftButton") == false, "a mouse click acts on the release")
	check(Press("Keybind") == true, "a key follows the game setting")
	Kit:SetKeyDown(own, false)
	check(Press("Keybind") == false, "a key follows the host's choice")
	Kit:SetKeyDown(own, nil)
	keyDownCVar = false
	for _, frame in ipairs(sandbox.frames) do
		if frame.__events.CVAR_UPDATE and frame ~= eventFrame then
			frame.__scripts.OnEvent(frame, "CVAR_UPDATE", "ActionButtonUseKeyDown")
		end
	end
	check(Press("Keybind") == false, "a change of the game setting reaches it")
end

check(Kit.api.PickupAction == nil and Kit.api.PlaceAction == nil, "unused action functions are gone")

-- ---------------------------------------------------------------------------
-- A lit proc glow follows its button's size
-- ---------------------------------------------------------------------------

sandbox:load("Libraries/LibGlowKit-1.0/LibGlowKit-1.0.lua")
local Glow = env.LibStub("LibGlowKit-1.0")
local lit = env.CreateFrame("Frame")
lit:SetSize(37, 37)
local glow = Glow.Show(lit, "Proc", {})
local function Near(a, b)
	return math.abs(a - b) < 0.01
end
check(Near(glow.loop:GetWidth(), 37 * 1.4), "the alert is 1.4 times the button")
check(Near(glow.burst:GetWidth(), 37 * 1.4 * 150 / 52), "the burst keeps its proportion")
local onSize = glow:GetScript("OnSizeChanged")
check(type(onSize) == "function", "the alert listens for a new size")
if type(onSize) == "function" then
	lit:SetSize(50, 50)
	glow:SetSize(50, 50)
	onSize(glow, 50, 50)
	check(Near(glow.loop:GetWidth(), 70) and Near(glow.burst:GetWidth(), 70 * 150 / 52), "a bigger button gets a bigger alert")
	Glow.Hide(lit)
	check(pcall(onSize, glow, 10, 10), "a hidden alert ignores a size change")
end
