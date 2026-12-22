-- The marks on our action buttons for a spell pointed at in the spellbook, the
-- professions book or the talents, and the glow on a newly learned spell.

local env = sandbox.env

local GOLD = { 0.9, 0.7, 0.2 }
local HOLD, FIRST_SLOT = 3, 1

-- The game's side: the mark table, replaced on every change, and the function
-- that redraws the stock buttons from it.
env.ON_BAR_HIGHLIGHT_MARKS = {}
env.ActionBarController_UpdateAllSpellHighlights = function() end
local function Point(...)
	local marks = {}
	for index, slot in ipairs({ ... }) do
		marks[slot] = index
	end
	env.ON_BAR_HIGHLIGHT_MARKS = marks
	env.ActionBarController_UpdateAllSpellHighlights()
end

local filled = {}
env.C_ActionBar = { HasAction = function(slot)
	return filled[slot] or false
end }
env.Enum = { GameRule = { ActionbarIconIntroDisabled = 77 } }
local introDisabled = false
env.C_GameRules = { IsGameRuleActive = function(rule)
	return rule == 77 and introDisabled
end }

local K = sandbox:loadCore()
sandbox:setupConfig({})
K.Colors.gold = GOLD

-- Every glow made, with its animation group recorded.
local made = {}
K.CreateHighlightBorder = function(button)
	local glow = env.CreateFrame("Frame", nil, button)
	glow:Hide()
	rawset(glow, "CreateAnimationGroup", function()
		local group = { fades = {}, plays = 0 }
		function group:CreateAnimation()
			local fade = {}
			function fade:SetOrder(value) self.order = value end
			function fade:SetFromAlpha(value) self.from = value end
			function fade:SetToAlpha(value) self.to = value end
			function fade:SetDuration(value) self.duration = value end
			self.fades[#self.fades + 1] = fade
			return fade
		end
		function group:SetLooping(value) self.looping = value end
		function group:SetScript(_, fn) self.finished = fn end
		function group:Play() self.playing, self.plays = true, self.plays + 1 end
		function group:Stop() self.playing = false end
		rawset(glow, "group", group)
		return group
	end)
	made[#made + 1] = glow
	rawset(glow, "button", button)
	return glow
end

-- kind is "BOUNCE" for the pointed at mark, nil for the new spell glow.
local function GlowOf(button, kind)
	for _, glow in ipairs(made) do
		if glow.button == button and glow.group.looping == kind then
			return glow
		end
	end
end
local function Marked(button)
	local glow = GlowOf(button, "BOUNCE")
	return glow ~= nil and glow:IsShown() and glow.group.playing
end
local function Glowing(button)
	local glow = GlowOf(button, nil)
	return glow ~= nil and glow:IsShown() and glow.group.playing
end

-- Three buttons of a paged bar and one on another bar.
local slots, buttons, callbacks = {}, {}, {}
for i = 1, 4 do
	buttons[i] = env.CreateFrame("CheckButton", "TestButton" .. i, env.UIParent)
	-- A secure button takes no attribute, script or anchor from these marks.
	for _, method in ipairs({ "SetAttribute", "SetScript", "HookScript", "SetPoint", "Show", "Hide", "SetAlpha" }) do
		rawset(buttons[i], method, function()
			error("the button itself was changed: " .. method)
		end)
	end
	slots[buttons[i]] = i
end
slots[buttons[4]] = 61

sandbox:load("Modules/ActionBars/Core.lua")
sandbox:load("Modules/ActionBars/SpellHighlight.lua")
local AB = sandbox:module("ActionBars")
AB.Kit = {
	RegisterCallback = function(target, event, fn)
		check(target ~= AB, "a target of its own, so no other listener is replaced")
		callbacks[event] = fn
	end,
	IterateButtons = function()
		local index = 0
		return function()
			index = index + 1
			return buttons[index]
		end
	end,
	GetSlot = function(_, button)
		return slots[button]
	end,
}
local function Update(button)
	callbacks.ButtonUpdated("ButtonUpdated", button)
end
local function Page(button, slot)
	slots[button] = slot
	Update(button)
end

sandbox.inCombat = true
AB:SetupSpellHighlight()

-- ---------------------------------------------------------------------------
-- Pointing at a spell
-- ---------------------------------------------------------------------------

Update(buttons[1])
check(#made == 0, "no glow is made before one is needed")

Point(1, 61)
check(Marked(buttons[1]) and Marked(buttons[4]), "every button with the spell is marked")
check(not Marked(buttons[2]) and #made == 2, "the other buttons are left alone")
local pulse = GlowOf(buttons[1], "BOUNCE").group
check(pulse.fades[1].from == 0 and pulse.fades[1].to == 1 and pulse.fades[1].duration == 0.35, "the game's pace")

Update(buttons[1])
check(pulse.plays == 1, "a redraw does not restart the pulse")

Point(2)
check(not pulse.playing, "a mark that goes stops its pulse")
check(not Marked(buttons[1]) and not Marked(buttons[4]) and Marked(buttons[2]), "the mark moves to the next spell")

-- The bar pages while a spell is pointed at.
Page(buttons[2], 14)
check(not Marked(buttons[2]), "the mark leaves with the slot")
Page(buttons[1], 2)
check(Marked(buttons[1]), "and shows on the button that takes the slot")

Point()
for i = 1, 4 do
	check(not Marked(buttons[i]), "nothing is marked once the pointer leaves")
end
local before = #made
Point(1, 2, 61)
Point()
check(#made == before, "glows are used again")
check(next(env.ON_BAR_HIGHLIGHT_MARKS) == nil, "the game's table is only read")
Page(buttons[1], 1)
Page(buttons[2], 2)

-- ---------------------------------------------------------------------------
-- A newly learned spell
-- ---------------------------------------------------------------------------

-- The slot is filled when the game's icon lands, so the glow waits for that.
sandbox:fire("SPELL_PUSHED_TO_ACTIONBAR", 100, FIRST_SLOT, 1)
Update(buttons[1])
check(not Glowing(buttons[1]), "an empty slot does not glow")
filled[FIRST_SLOT] = true
sandbox.clock = sandbox.clock + 1.6
Update(buttons[1])
check(Glowing(buttons[1]) and not Glowing(buttons[2]), "the button glows once the spell is there")

local fade = GlowOf(buttons[1], nil).group
check(#fade.fades == 3, "in, held, out")
check(fade.fades[1].duration == 0.25 and fade.fades[2].duration == HOLD and fade.fades[3].to == 0, "the timing")
for index, step in ipairs(fade.fades) do
	check(step.order == index, "one after the other")
end
Update(buttons[1])
check(fade.plays == 1, "a later redraw does not start it again")
fade.finished()
check(not Glowing(buttons[1]), "it ends by itself")

-- A slot already filled when the event comes, shown by two buttons.
filled[61] = true
Page(buttons[3], 61)
sandbox:fire("SPELL_PUSHED_TO_ACTIONBAR", 100, 61, 1)
check(Glowing(buttons[3]) and Glowing(buttons[4]), "every button showing the slot glows")
Page(buttons[3], 3)
check(not Glowing(buttons[3]) and Glowing(buttons[4]), "a button that pages away stops glowing")

-- Two buttons on one slot that fills later.
Page(buttons[3], 2)
sandbox:fire("SPELL_PUSHED_TO_FLYOUT_ON_ACTIONBAR", 100, 2, 1)
filled[2] = true
Update(buttons[2])
Update(buttons[3])
check(Glowing(buttons[2]) and Glowing(buttons[3]), "both glow, whichever is redrawn first")
check(GlowOf(buttons[2], nil).group.plays == 1, "and only once")

-- The spell never came. Something dropped there much later is not new.
Page(buttons[1], 7)
sandbox:fire("SPELL_PUSHED_TO_ACTIONBAR", 100, 7, 7)
sandbox.clock = sandbox.clock + 60
filled[7] = true
Update(buttons[1])
check(not Glowing(buttons[1]), "an old announcement is forgotten")

-- The gamepad bars send slot 0, and a slot on no bar has no button.
sandbox:fire("SPELL_PUSHED_TO_ACTIONBAR", 100, 0, 1)
sandbox:fire("SPELL_PUSHED_TO_ACTIONBAR", 100, 40, 4)
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))

-- ---------------------------------------------------------------------------
-- A game mode without the new spell flight
-- ---------------------------------------------------------------------------

introDisabled = true
local registered = {}
rawset(AB, "RegisterEvent", function(_, event)
	registered[event] = true
end)
AB:SetupSpellHighlight()
check(next(registered) == nil, "no glow where the game has no flight either")
introDisabled = false
AB:SetupSpellHighlight()
check(registered.SPELL_PUSHED_TO_ACTIONBAR, "and it is back without the rule")
