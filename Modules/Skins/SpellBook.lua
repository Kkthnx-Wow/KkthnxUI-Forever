--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/SpellBook.lua
	Purpose:
		The spell icons in the spellbook, in our look: a square icon in our border,
		with our own version of every state Blizzard draws in its ornate frame's
		shape.

		  hover and press   a light fill on the icon and a lit border
		  not on your bars  a gold glow that pulses
		  trainable         a green border and a green glow that pulses
		  not learned yet   a grey border

		Spells that open a flyout get the arrow our action bars use, and the flyout
		itself gets the action bar button skin.

		Passive spells have round art in the stock book. They are square here too.
		Blizzard writes "Passive" under the name of those with no rank or other line.

		Blizzard decides every state. The skin only follows, through post-hooks on
		the item mixins, and writes nothing into Blizzard's tables. The hooks have
		to be in before the book builds its first icon, since a frame copies its
		mixin's functions when it is made, so they go in as its addon loads.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("SpellBookSkin")

local _G = _G
local ipairs = ipairs
local pairs = pairs
local hooksecurefunc = hooksecurefunc
local GetTime = GetTime
local rad = math.rad
local InCombatLockdown = InCombatLockdown

-- Seconds for one fade, down or up.
local PULSE_FADE = 0.7
local PULSE_LOW = 0.25

-- Blizzard's art in the ornate frame's shape. No Blizzard code sets their alpha,
-- so hiding them this way holds.
local HIDDEN_ART = { "Border", "BorderShadow", "BorderSheen", "TrainableShadow", "TrainableBackplate", "FxModelScene" }
-- These are cut to the ornate frame's round corners by a mask.
local MASKED = { "Icon", "LevelLinkIconCover", "ClickBindingIconCover" }

-- Our frames for each spellbook item, kept off Blizzard's own.
local skins = {}

local function CreatePulse(button)
	local glow = K.CreateHighlightBorder(button, 1, 1, 1, 1)
	local group = glow:CreateAnimationGroup()
	group:SetLooping("REPEAT")
	for order = 1, 2 do
		local fade = group:CreateAnimation("Alpha")
		fade:SetOrder(order)
		fade:SetDuration(PULSE_FADE)
		fade:SetFromAlpha(order == 1 and 1 or PULSE_LOW)
		fade:SetToAlpha(order == 1 and PULSE_LOW or 1)
		fade:SetSmoothing("IN_OUT")
	end
	return glow, group
end

-- The stock swipe stops short of the icon's edge, to stay inside the old frame.
-- Skipped in combat if the game protects it, and tried again on a later update.
local function FitCooldown(skin, button)
	local cooldown = button.Cooldown
	if skin.cooldownFits or not cooldown or (InCombatLockdown() and cooldown:IsProtected()) then
		return
	end
	skin.cooldownFits = true
	cooldown:ClearAllPoints()
	cooldown:SetAllPoints(button.Icon)
end

-- Where the arrow of a flyout spell sits, as on our action bars. The open flyout
-- would cover its tip, so it moves in while open.
local ARROW_EDGE = {
	UP = { "TOP", 0, 1 },
	DOWN = { "BOTTOM", 0, -1 },
	LEFT = { "LEFT", -1, 0 },
	RIGHT = { "RIGHT", 1, 0 },
}
local ARROW_OPEN_INSET = 4

local function CreateArrow(button)
	local kit = K:GetModule("ActionBars").Kit
	if not (kit and kit.SetFlyoutArrowArt and button.Arrow) then
		return
	end
	local arrow = button:CreateTexture(nil, "OVERLAY", nil, 3)
	kit.SetFlyoutArrowArt(arrow)
	-- Blizzard swaps and turns its own arrow on every change. Ours follows it.
	button.Arrow:SetAlpha(0)

	local function Update()
		arrow:SetShown(button:HasPopup())
		arrow:ClearAllPoints()
		local edge = ARROW_EDGE[button:GetPopupDirection()] or ARROW_EDGE.RIGHT
		local inset = button:IsPopupOpen() and ARROW_OPEN_INSET or 0
		arrow:SetPoint("CENTER", button, edge[1], -edge[2] * inset, -edge[3] * inset)
		-- Blizzard's turn is clockwise from pointing up, and already flipped while
		-- the flyout is open.
		arrow:SetRotation(-rad(button:GetArrowRotation()) + (arrow.baseTurn or 0))
		local shade = button:IsOver() and 1 or 0.8
		arrow:SetVertexColor(shade, shade, shade)
	end
	for _, method in ipairs({ "UpdateArrowShown", "UpdateArrowPosition", "UpdateArrowRotation", "UpdateArrowTexture" }) do
		hooksecurefunc(button, method, Update)
	end
	Update()
	return arrow
end

local function Style(item)
	local skin = skins[item]
	if skin then
		return skin
	end
	local button = item.Button
	local icon = button.Icon

	for _, key in ipairs(HIDDEN_ART) do
		if button[key] then
			button[key]:SetAlpha(0)
		end
	end
	-- This one's alpha is animated, so it loses its texture instead. The animation
	-- stays, it tells UpdatePulse when to glow.
	button.ActionBarHighlight:SetTexture(nil)

	-- The stock icon is a little smaller than its button. Ours fills it, so the
	-- border can sit on the button.
	icon:ClearAllPoints()
	icon:SetAllPoints(button)
	for _, key in ipairs(MASKED) do
		local region = button[key]
		if region and button.IconMask then
			region:RemoveMaskTexture(button.IconMask)
		end
		if region and region ~= icon then
			region:ClearAllPoints()
			region:SetAllPoints(icon)
		end
	end
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.IconHighlight:ClearAllPoints()
	button.IconHighlight:SetAllPoints(icon)

	-- Drawn on the button itself and not on a frame over it, so the flyout arrow
	-- and the pet autocast corners stay in front.
	skin = { border = K.CreateBorder(button, "OVERLAY", 1, true) }
	local accent = K.Colors.accent
	skin.hover = K.CreateHighlightBorder(button, accent[1], accent[2], accent[3], 0.8)
	skin.pulse, skin.pulseAnim = CreatePulse(button)
	skin.arrow = CreateArrow(button)
	skins[item] = skin
	return skin
end

local function UpdateHover(item)
	local skin = skins[item]
	if skin then
		skin.hover:SetShown(item.Button.IconHighlight:IsShown())
	end
end

local function UpdatePulse(item)
	local skin = skins[item]
	if not skin then
		return
	end
	local color
	if item.isTrainable and item.spellBookItemInfo and item:IsShown() then
		color = K.Colors.positive
	elseif item.Button.ActionBarHighlight.Anim:IsPlaying() then
		color = K.Colors.gold
	end

	if not color then
		skin.pulseAnim:Stop()
		skin.pulse:Hide()
		return
	end
	K.SetBorderColor(skin.pulse.Glow, color[1], color[2], color[3], 1)
	skin.pulse:Show()
	if not skin.pulseAnim:IsPlaying() then
		-- Started part way in, by the clock, so every icon pulses together.
		skin.pulseAnim:Play(false, GetTime() % (PULSE_FADE * 2))
	end
end

-- Blizzard puts its frame art on each time an item gets a spell, and for the
-- empty fillers too. The hover art is set just before that, so ours goes back here.
local function AfterBorderArt(item)
	local skin = Style(item)
	FitCooldown(skin, item.Button)
	local info = K.Colors.info
	item.Button.IconHighlight:SetColorTexture(info[1], info[2], info[3])

	local color = (item.isTrainable and K.Colors.positive) or (item.isUnlearned and K.Colors.disabled)
	if color then
		K.SetBorderColor(skin.border, color[1], color[2], color[3], 1)
	else
		K.ResetBorderColor(skin.border)
	end
	if skin.arrow then
		skin.arrow:SetDesaturated(item.isUnlearned and true or false)
	end
	UpdateHover(item)
	UpdatePulse(item)
end

local HOOKS = {
	ApplyBorderArt = AfterBorderArt,
	OnIconEnter = UpdateHover,
	OnIconLeave = UpdateHover,
	UpdateActionBarAnim = UpdatePulse,
	UpdateTrainableFX = UpdatePulse,
}

-- The outfit items take a copy of the spell mixin as the file loads, before any
-- hook, so both tables are hooked.
local function SetupSpellBook()
	for _, name in ipairs({ "SpellBookItemMixin", "SpellBookOutfitItemMixin" }) do
		local mixin = _G[name]
		if mixin then
			for method, hook in pairs(HOOKS) do
				if mixin[method] then
					hooksecurefunc(mixin, method, hook)
				end
			end
		end
	end
end

-- The flyout's buttons, made as they are needed and reused. They are protected,
-- so any first seen in combat are styled when it ends.
local styledPopup = {}

local function StyleFlyout()
	if InCombatLockdown() then
		K.DeferCombat("SpellFlyoutSkin", StyleFlyout)
		return
	end
	local bars = K:GetModule("ActionBars")
	for _, button in ipairs(_G.SpellFlyout.buttons) do
		if not styledPopup[button] then
			styledPopup[button] = true
			if button.IconMask then
				button.icon:RemoveMaskTexture(button.IconMask)
			end
			bars:StyleAuxButton(button)
		end
	end
end

local function SetupFlyout()
	local flyout = _G.SpellFlyout
	if not (flyout and flyout.UpdateLayout) then
		return
	end
	-- No backing strip, like the flyouts on our action bars.
	if flyout.Background then
		flyout.Background:SetAlpha(0)
	end
	hooksecurefunc(flyout, "UpdateLayout", StyleFlyout)
end

function Module:OnEnable()
	if not (C.Skins and C.Skins.SpellBook) then
		return
	end
	SetupFlyout()
	local EventUtil = _G.EventUtil
	if not (EventUtil and EventUtil.ContinueOnAddOnLoaded) then
		return
	end
	EventUtil.ContinueOnAddOnLoaded("Blizzard_PlayerSpells", SetupSpellBook)
end
