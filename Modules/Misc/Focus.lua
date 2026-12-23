--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/Focus.lua
	Purpose:
		Set focus by holding a modifier and clicking a unit. Off by default.

		Unit frames take a secure attribute. The click handler looks up
		"<prefix>type<button>" with the prefix SecureButton_GetModifierPrefix
		builds, so "shift-type1" set to "focus" is the whole mechanism. Blizzard's
		compact raid frames use the same one for their right-click focus.

		Nameplates and models are not our frames, so an override binding clicks a
		hidden secure button that runs a focus macro on the mouseover unit.

		Attributes cannot be written to a secure frame in combat, so a frame that
		appears mid-fight is queued until the fight ends.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("Focus")
Module.enableAfterCombat = true

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local next = next

-- Frames that wanted the attribute while we were locked down.
local queued = {}
local attribute, binding
local ApplyQueued

-- The prefix is lower case with a trailing dash.
local MODIFIERS = {
	Shift = "shift-",
	Ctrl = "ctrl-",
	Alt = "alt-",
}

local BUTTONS = {
	Left = "1",
	Right = "2",
	Middle = "3",
}

local function Apply(frame)
	if not frame or frame.KKUI_Focuser then
		return
	end
	-- Nameplates are driven by the override binding instead. Giving them the
	-- attribute as well would make a modified click do both.
	if frame.isNamePlate then
		return
	end
	if InCombatLockdown() then
		queued[frame] = true
		K.DeferCombat("Focus", ApplyQueued)
		return
	end
	frame:SetAttribute(attribute, "focus")
	frame.KKUI_Focuser = true
	queued[frame] = nil
end

local function ApplyAll()
	local objects = K.oUF and K.oUF.objects
	if not objects then
		return
	end
	for _, frame in next, objects do
		Apply(frame)
	end
end

function ApplyQueued()
	for frame in next, queued do
		Apply(frame)
	end
	ApplyAll()
end

-- New group frames are spawned as the roster changes, and each one needs the
-- attribute before a modified click will do anything.
function Module:GROUP_ROSTER_UPDATE()
	ApplyAll()
end

function Module:PLAYER_ENTERING_WORLD()
	ApplyAll()
end

function Module:OnEnable()
	local db = C.Misc
	if not db.FocusModifier or db.FocusModifier == "None" then
		return
	end

	local prefix = MODIFIERS[db.FocusModifier]
	local button = BUTTONS[db.FocusButton] or "1"
	if not prefix then
		return
	end

	attribute = prefix .. "type" .. button
	binding = db.FocusModifier:upper() .. "-BUTTON" .. button

	ApplyAll()

	self:RegisterEvent("GROUP_ROSTER_UPDATE", "GROUP_ROSTER_UPDATE")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "PLAYER_ENTERING_WORLD")

	-- A hidden secure button the binding clicks, so the same modified click works
	-- on a nameplate or anything else under the cursor that is not one of our
	-- frames.
	local clicker = CreateFrame("Button", "KKUI_FocusClicker", UIParent, "SecureActionButtonTemplate")
	clicker:RegisterForClicks("AnyDown", "AnyUp")
	clicker:SetAttribute("type", "macro")
	clicker:SetAttribute("macrotext", "/focus [@mouseover,exists]")
	SetOverrideBindingClick(clicker, true, binding, "KKUI_FocusClicker")
end
