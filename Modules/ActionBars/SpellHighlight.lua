--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/SpellHighlight.lua
	Purpose:
		Two marks the game draws on its own bars, drawn on ours.

		Pointing at a spell or flyout in the spellbook, the professions book or
		the talents pulses the border of every button that holds it. The game
		works out the slots and keeps them in a table of its own, which is only
		read here. Its pet buttons sit on our pet bar and still get the game's
		mark. Stances are not action slots and have no mark in the game either.

		A newly learned spell that the game puts on a bar glows for a moment on
		its button. The game's own icon still flies to where the stock button is.
		That flight stays, because the game fills the slot when it ends.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("ActionBars")

local _G = _G
local GetTime = GetTime
local next = next
local hooksecurefunc = hooksecurefunc
local setmetatable = setmetatable
local HasAction = C_ActionBar.HasAction

-- Half a pulse in seconds, the game's own pace for this mark.
local PULSE = 0.35
-- The new spell glow in seconds: in, held, out.
local GLOW_IN, GLOW_HOLD, GLOW_OUT = 0.25, 3, 0.5
-- How long a slot may stay empty after the game announced a spell for it. The
-- flight that fills it takes about 1.6 seconds.
local ARRIVAL_WINDOW = 5

-- button -> its glow, built the first time it is needed.
local marks = setmetatable({}, { __mode = "k" })
local glows = setmetatable({}, { __mode = "k" })

-- The game's table of slots to mark, or nil while nothing is pointed at.
local markedSlots
-- slot -> when a spell was announced for it, until the spell is there.
local arriving = {}

-- The glow starts clear and only its animation gives it an alpha. A plain child
-- frame, so it can be made and shown on a secure button in combat.
local function CreateGlow(button)
	local gold = K.Colors.gold
	local glow = K.CreateHighlightBorder(button, gold[1], gold[2], gold[3], 1)
	glow:SetAlpha(0)
	return glow, glow:CreateAnimationGroup()
end

local function AddFade(group, order, from, to, duration)
	local fade = group:CreateAnimation("Alpha")
	fade:SetOrder(order)
	fade:SetFromAlpha(from)
	fade:SetToAlpha(to)
	fade:SetDuration(duration)
end

local function UpdateMark(button, slot)
	local mark = marks[button]
	if markedSlots and slot and markedSlots[slot] then
		if not mark then
			local glow, group = CreateGlow(button)
			AddFade(group, 1, 0, 1, PULSE)
			group:SetLooping("BOUNCE")
			mark = { glow = glow, pulse = group }
			marks[button] = mark
		end
		if not mark.on then
			mark.on = true
			mark.glow:Show()
			mark.pulse:Play()
		end
	elseif mark and mark.on then
		mark.on = false
		mark.pulse:Stop()
		mark.glow:Hide()
	end
end

-- Runs after the game has redrawn the mark on its own buttons, which it does
-- after every change to the table. The table is replaced, never edited.
local function OnMarksChanged()
	local slots = _G.ON_BAR_HIGHLIGHT_MARKS
	markedSlots = slots and next(slots) and slots or nil
	local kit = Module.Kit
	for button in kit:IterateButtons() do
		UpdateMark(button, kit:GetSlot(button))
	end
end

local function StopNewSpellGlow(new)
	new.slot = nil
	new.fade:Stop()
	new.glow:Hide()
end

local function PlayNewSpellGlow(button, slot)
	local new = glows[button]
	if not new then
		local glow, group = CreateGlow(button)
		AddFade(group, 1, 0, 1, GLOW_IN)
		AddFade(group, 2, 1, 1, GLOW_HOLD)
		AddFade(group, 3, 1, 0, GLOW_OUT)
		new = { glow = glow, fade = group }
		glows[button] = new
		group:SetScript("OnFinished", function()
			StopNewSpellGlow(new)
		end)
	end
	new.slot = slot
	new.fade:Stop()
	new.glow:Show()
	new.fade:Play()
end

-- The slot is 0 when the gamepad bars place the spell themselves.
local function OnSpellPushed(_, _, _, slot)
	if not slot or slot <= 0 then
		return
	end
	local filled = HasAction(slot)
	local kit = Module.Kit
	for button in kit:IterateButtons() do
		if kit:GetSlot(button) == slot then
			if filled then
				PlayNewSpellGlow(button, slot)
			else
				arriving[slot] = GetTime()
			end
		end
	end
end

-- Every button showing the slot glows, whichever of them was redrawn first.
local function OnSpellArrived(slot)
	local announced = arriving[slot]
	if GetTime() - announced > ARRIVAL_WINDOW then
		arriving[slot] = nil
	elseif HasAction(slot) then
		arriving[slot] = nil
		local kit = Module.Kit
		for button in kit:IterateButtons() do
			if kit:GetSlot(button) == slot then
				PlayNewSpellGlow(button, slot)
			end
		end
	end
end

-- A button that pages takes the marks of the slot it shows now.
local function OnButtonUpdated(_, button)
	local slot = Module.Kit:GetSlot(button)
	if markedSlots or marks[button] then
		UpdateMark(button, slot)
	end
	local new = glows[button]
	if new and new.slot and new.slot ~= slot then
		StopNewSpellGlow(new)
	end
	if slot and arriving[slot] then
		OnSpellArrived(slot)
	end
end

-- A game mode can switch the new spell flight off, and the glow goes with it.
local function IsIntroDisabled()
	local rules = _G.C_GameRules
	local rule = _G.Enum and _G.Enum.GameRule and _G.Enum.GameRule.ActionbarIconIntroDisabled
	return rules and rules.IsGameRuleActive and rule and rules.IsGameRuleActive(rule) or false
end

function Module:SetupSpellHighlight()
	-- Registered under its own table, since a target holds one handler per
	-- callback and other files listen to this one too.
	self.Kit.RegisterCallback(marks, "ButtonUpdated", OnButtonUpdated)

	if _G.ActionBarController_UpdateAllSpellHighlights then
		hooksecurefunc("ActionBarController_UpdateAllSpellHighlights", OnMarksChanged)
	end

	if not IsIntroDisabled() then
		self:RegisterEvent("SPELL_PUSHED_TO_ACTIONBAR", OnSpellPushed)
		self:RegisterEvent("SPELL_PUSHED_TO_FLYOUT_ON_ACTIONBAR", OnSpellPushed)
	end
end
