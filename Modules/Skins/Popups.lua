--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/Popups.lua
	Purpose:
		Blizzard's popups in the look of the game menu: the StaticPopup dialogs,
		the ready check, the role check, the invite that asks for a role, the
		battleground that is ready and the quest timers.

		Their buttons lead to protected actions (release spirit, delete an item,
		accept a summon), so this file only fades Blizzard's art and lays ours
		beside it. No key is written on a Blizzard frame, no script or function
		of theirs is hooked, and nothing of theirs is moved, sized or shown. The
		shared button skins do some of that, so they are not used here.

		Everything is made once, and hover is drawn through the HIGHLIGHT layer.
		The close button keeps Blizzard's art, which says whether it closes or
		minimizes, and so do the check boxes on the role windows, which the game
		switches between round and square. The dropdown, the item icon with its
		quality border and the progress bar are left alone too.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("Popups")

local _G = _G
local ipairs = ipairs
local setmetatable = setmetatable
local CreateFrame = CreateFrame

-- Blizzard's border sits inside the dialog's edge, and stacked popups touch.
local PANEL_INSET = 3
local FILL_ALPHA = 0.18
local GLOW_ALPHA = 0.45

-- The X of the close button, as K.SkinCloseButton draws it.
local GLYPH_LENGTH, GLYPH_STROKE = 15.5, 2.75

local styled = setmetatable({}, { __mode = "k" })

-- True once per frame, and never for one that is missing or forbidden to addon code.
local function Claim(frame)
	if not frame or frame:IsForbidden() or styled[frame] then
		return false
	end
	styled[frame] = true
	return true
end

local function Fade(region)
	if region and not region:IsForbidden() then
		region:SetAlpha(0)
	end
end

-- Shares the level of the frame it is on, so its background stays under that
-- frame's own text.
local function CreateArt(parent, left, top, right, bottom)
	local art = CreateFrame("Frame", nil, parent)
	art:SetUsingParentLevel(true)
	art:SetPoint("TOPLEFT", parent, "TOPLEFT", left, -top)
	art:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -right, bottom)
	return art
end

local function AddPanel(parent, inset)
	local art = CreateArt(parent, inset, inset, inset, inset)
	-- At the bottom, since a dialog draws its progress bar low on the same layer.
	K.CreateGradientBackground(art, 0.95):SetDrawLayer("BACKGROUND", -8)
	K.CreateBorder(art)
end

-- Lit by the game while the mouse is over the control or a controller has it
-- selected.
local function AddHover(control, art, color, withGlow)
	local fill = control:CreateTexture(nil, "HIGHLIGHT")
	fill:SetPoint("TOPLEFT", art, "TOPLEFT", 1, -1)
	fill:SetPoint("BOTTOMRIGHT", art, "BOTTOMRIGHT", -1, 1)
	fill:SetColorTexture(color[1], color[2], color[3], FILL_ALPHA)
	fill:SetBlendMode("ADD")
	if withGlow then
		local glow = K.CreateBorder(control, "HIGHLIGHT", 7, true)
		glow:SetTexture(K.GetBorderMedia("Highlight"))
		glow:SetBlendMode("ADD")
		K.SetBorderColor(glow, color[1], color[2], color[3], GLOW_ALPHA)
	end
end

local function FadeStates(button)
	Fade(button:GetNormalTexture())
	Fade(button:GetPushedTexture())
	Fade(button:GetDisabledTexture())
	Fade(button:GetHighlightTexture())
end

local function StyleButton(button)
	if not Claim(button) then
		return
	end
	FadeStates(button)
	-- UIPanelButtonTemplate has three pieces instead of a normal texture.
	Fade(button.Left)
	Fade(button.Middle)
	Fade(button.Right)

	local art = CreateArt(button, 0, 0, 0, 0)
	K.ApplyGradient(K.GradientBG(art), "buttonRest")
	K.CreateBorder(art)
	AddHover(button, art, K.Colors.accent, true)
end

local function StyleCloseButton(button)
	if not Claim(button) then
		return
	end
	FadeStates(button)

	local art = CreateArt(button, 2, 2, 2, 2)
	K.ApplyGradient(K.GradientBG(art), "close")
	K.CreateBorder(art)
	local gold = K.Colors.highlight
	for _, turn in ipairs({ 0.7854, -0.7854 }) do
		local bar = art:CreateTexture(nil, "OVERLAY")
		bar:SetColorTexture(gold[1], gold[2], gold[3])
		bar:SetSize(GLYPH_LENGTH, GLYPH_STROKE)
		K.DisablePixelSnap(bar)
		bar:SetPoint("CENTER")
		bar:SetRotation(turn)
	end
	AddHover(button, art, gold)
end

-- left is how far the box's own art reached past its left edge.
local function StyleEditBox(edit, left)
	local art = CreateArt(edit, -left, 0, 0, 0)
	local color = K.Colors.panel
	local bg = art:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints()
	bg:SetColorTexture(color[1], color[2], color[3], 0.85)
	K.CreateBorder(art)
	AddHover(edit, art, K.Colors.accent)
end

local function StyleMoneyBox(edit)
	if not Claim(edit) then
		return
	end
	Fade(edit.left)
	Fade(edit.right)
	local name = edit:GetName()
	Fade(name and _G[name .. "Middle"])
	StyleEditBox(edit, 4)
end

local function StyleDialog(dialog)
	if not Claim(dialog) then
		return
	end
	local bg = dialog.BG
	if not bg or bg:IsForbidden() then
		return
	end
	-- The dialog sizes itself to everything that sits on it, so the panel goes
	-- on its background frame, whose own children it does not look at.
	Fade(bg.Top)
	Fade(bg.Bottom)
	AddPanel(bg, PANEL_INSET)

	local buttons = dialog.ButtonContainer
	if buttons then
		for index = 1, 4 do
			StyleButton(buttons["Button" .. index])
		end
	end
	StyleButton(dialog.ExtraButton)

	local edit = dialog.EditBox
	if Claim(edit) then
		Fade(edit.NineSlice)
		StyleEditBox(edit, 0)
	end
	local money = dialog.MoneyInputFrame
	if money then
		StyleMoneyBox(money.gold)
		StyleMoneyBox(money.silver)
		StyleMoneyBox(money.copper)
	end
	-- The parchment strip behind an item's name.
	Fade(dialog.ItemFrame and dialog.ItemFrame.NameFrame)
end

local function StyleReadyCheck(frame)
	if not Claim(frame) then
		return
	end
	Fade(frame.Bg)
	Fade(frame.NineSlice)
	AddPanel(frame, 0)
	StyleButton(frame.YesButton)
	StyleButton(frame.NoButton)
end

local function StyleRolePoll(frame)
	if not Claim(frame) then
		return
	end
	Fade(frame.Border)
	AddPanel(frame, PANEL_INSET)
	StyleCloseButton(frame.CloseButton)
	StyleButton(frame.acceptButton)
end

local function StyleInvite(frame)
	if not Claim(frame) then
		return
	end
	Fade(frame.Border)
	AddPanel(frame, PANEL_INSET)
	StyleButton(_G.LFGInvitePopupAcceptButton)
	StyleButton(_G.LFGInvitePopupDeclineButton)
end

local function StylePvPReady(frame)
	if not Claim(frame) then
		return
	end
	Fade(frame.Border)
	Fade(frame.background)
	Fade(frame.bottomArt)
	AddPanel(frame, PANEL_INSET)
	StyleCloseButton(_G.PVPReadyDialogCloseButton)
	StyleButton(frame.enterButton)
	StyleButton(frame.leaveButton)
end

local function StyleQuestTimer(frame)
	if not Claim(frame) then
		return
	end
	Fade(frame.Border)
	local header = frame.Header
	if header then
		Fade(header.LeftBG)
		Fade(header.CenterBG)
		Fade(header.RightBG)
	end
	AddPanel(frame, PANEL_INSET)
end

-- By the addon that brings the window.
local WINDOWS = {
	{ "Blizzard_StaticPopup_Game", "StaticPopup1", StyleDialog },
	{ "Blizzard_StaticPopup_Game", "StaticPopup2", StyleDialog },
	{ "Blizzard_StaticPopup_Game", "StaticPopup3", StyleDialog },
	{ "Blizzard_StaticPopup_Game", "StaticPopup4", StyleDialog },
	{ "Blizzard_FrameXML", "ReadyCheckListenerFrame", StyleReadyCheck },
	{ "Blizzard_FrameXML", "RolePollPopup", StyleRolePoll },
	{ "Blizzard_LFGUtil", "LFGInvitePopup", StyleInvite },
	{ "Blizzard_LFGUtil", "PVPReadyDialog", StylePvPReady },
	{ "Blizzard_QuestTimer", "QuestTimerFrame", StyleQuestTimer },
}

function Module:OnEnable()
	if not (C.Skins and C.Skins.Popups) then
		return
	end
	for _, window in ipairs(WINDOWS) do
		local addon, name, Style = window[1], window[2], window[3]
		if _G[name] then
			-- One at a time, so a change in one window leaves the others styled.
			K.SafeCall(Style, _G[name])
		else
			K.OnAddOnLoaded(addon, function()
				if _G[name] then
					Style(_G[name])
				end
			end)
		end
	end
end
