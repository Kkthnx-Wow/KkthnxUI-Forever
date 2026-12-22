--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Buttons.lua
	Purpose:
		A slim vertical strip of icon buttons anchored to the left edge of the main
		chat window. It fades out while idle and brightens when the mouse is over the
		chat or the strip, so it stays out of the way until wanted. Buttons cover the
		common chat actions: channels, copy, jump to newest, and the config panel.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local Module = K:GetModule("Chat")

local _G = _G

local SIZE = 22
local GAP = 6
local FADE_IN = 1
local FADE_OUT = 0

-- Return the chat frame the user is currently looking at, so copy and scroll act
-- on the selected tab rather than always the first window. SELECTED_DOCK_FRAME is
-- the tab actually on screen. FCF_GetCurrentChatFrame is avoided here because it
-- only tracks the frame inside an FCF config action and is otherwise stale or
-- empty, which is what made the copy button open a blank window.
local function CurrentFrame()
	return _G.SELECTED_DOCK_FRAME or _G.SELECTED_CHAT_FRAME or _G.ChatFrame1
end

-- opts (optional): atlas = atlas name used instead of texture (with a texture
-- fallback for older flavours), subtext = a second yellow tooltip line.
local function MakeButton(parent, texture, tooltip, onClick, texCoord, opts)
	opts = opts or {}
	local button = CreateFrame("Button", nil, parent)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:SetSize(SIZE, SIZE)

	button.KKUI_Lines = {}
	if Module.IsPanelStyle() then
		-- Panel style. Fill and border like the rest of the UI, the border takes
		-- the class colour on hover.
		K.CreateGradientBackground(button, Module.PANEL_ALPHA)
		button.KKUI_Border = K.CreateBorder(button)
	else
		-- Same gradient skin as the chat, bar, and edit box, a horizontal fade with a
		-- class-coloured hairline top and bottom, no border. Hover brightens the lines.
		local color = K.ClassColor
		local grad = button:CreateTexture(nil, "BACKGROUND")
		grad:SetAllPoints()
		grad:SetColorTexture(1, 1, 1)
		K.ShadeGradient(grad, K.GradientAlpha.washSoft)
		for _, edge in ipairs({ "TOP", "BOTTOM" }) do
			local line = button:CreateTexture(nil, "ARTWORK")
			line:SetHeight(1)
			line:SetPoint(edge .. "LEFT")
			line:SetPoint(edge .. "RIGHT")
			line:SetColorTexture(1, 1, 1)
			K.FadeGradient(line, color.r, color.g, color.b, K.GradientAlpha.lineSoft)
			button.KKUI_Lines[#button.KKUI_Lines + 1] = line
		end
	end

	-- Desaturate every glyph and tint it a uniform soft grey so the mismatched
	-- Blizzard icon art reads as one cohesive monochrome set. Hover lifts both the
	-- icon and the border to the class colour together.
	local IDLE = 0.72
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 3, -3)
	icon:SetPoint("BOTTOMRIGHT", -3, 3)
	-- Prefer an atlas when one is given and supported, otherwise the texture path.
	if opts.atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(opts.atlas) then
		icon:SetAtlas(opts.atlas)
	else
		icon:SetTexture(texture)
	end
	icon:SetDesaturated(true)
	icon:SetVertexColor(IDLE, IDLE, IDLE)
	if texCoord then
		icon:SetTexCoord(unpack(texCoord))
	end
	button.icon = icon

	button:SetScript("OnEnter", function(self)
		local c = K.ClassColor
		self.icon:SetVertexColor(c.r, c.g, c.b)
		for _, line in ipairs(self.KKUI_Lines) do
			K.FadeGradient(line, c.r, c.g, c.b, K.GradientAlpha.lineActive, 0.2)
		end
		if self.KKUI_Border then
			K.SetBorderColor(self.KKUI_Border, c.r, c.g, c.b, 1)
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(tooltip, 1, 1, 1)
		if opts.subtext then
			GameTooltip:AddLine(opts.subtext, K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3], true)
		end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function(self)
		local c = K.ClassColor
		self.icon:SetVertexColor(IDLE, IDLE, IDLE)
		for _, line in ipairs(self.KKUI_Lines) do
			K.FadeGradient(line, c.r, c.g, c.b, K.GradientAlpha.lineSoft)
		end
		if self.KKUI_Border then
			K.ResetBorderColor(self.KKUI_Border)
		end
		GameTooltip:Hide()
	end)
	button:SetScript("OnClick", onClick)
	return button
end

function Module:CreateSideButtons()
	local anchor = _G.ChatFrame1
	if not anchor or self.sideButtons then
		return
	end

	-- The chat sits against the screen's left edge, so the strip goes on the right
	-- side of the window where there is room for it.
	local bar = CreateFrame("Frame", "KKUI_ChatButtons", UIParent)
	-- Lifted so the top button lines up with the tab strip rather than the frame's
	-- message top.
	local region, lift = anchor, 6
	if Module.IsPanelStyle() then
		-- The Panel style's window covers the background region, which runs past
		-- the frame on the right, so the strip keeps its gap from that edge, and its
		-- top button's border lines up with the top of the window's border.
		region, lift = Module.BackdropRegion(anchor), 0
	end
	bar:SetPoint("TOPLEFT", region, "TOPRIGHT", GAP, lift)
	bar:SetWidth(SIZE)
	bar:SetAlpha(FADE_OUT)

	local buttons = {}

	-- Toggle the channel quick-bar when it exists, otherwise open the edit box.
	buttons[#buttons + 1] = MakeButton(bar, "Interface\\GossipFrame\\ChatBubbleGossipIcon", L["Channels"], function()
		local channelBar = _G.KKUI_ChatBar
		if channelBar then
			channelBar:SetShown(not channelBar:IsShown())
		else
			ChatFrameUtil.OpenChat("", CurrentFrame())
		end
	end)

	buttons[#buttons + 1] = MakeButton(bar, "Interface\\BUTTONS\\UI-GuildButton-PublicNote-Up", L["Copy"], function()
		Module:CopyChat(CurrentFrame())
	end)

	local scroll = MakeButton(bar, K.MediaFolder .. "Textures\\DropdownArrow.tga", L["Scroll to newest"], function()
		CurrentFrame():ScrollToBottom()
	end)

	buttons[#buttons + 1] = MakeButton(bar, "Interface\\Buttons\\UI-GroupLoot-Dice-Up", L["Quick Roll"], function()
		-- Either button rolls, and the tooltip says only what the click does.
		if RandomRoll then
			RandomRoll(1, 100)
		end
	end, nil, { atlas = "charactercreate-icon-dice", subtext = L["Roll from 1 to 100."] })

	buttons[#buttons + 1] = MakeButton(bar, "Interface\\Buttons\\UI-OptionsButton", L["Config"], function()
		if K.ToggleConfigGUI then
			K.ToggleConfigGUI()
		end
	end)

	-- Stack the buttons top to bottom.
	local y = 0
	for _, button in ipairs(buttons) do
		button:SetPoint("TOP", bar, "TOP", 0, y)
		y = y - (SIZE + GAP)
	end
	-- The way down sits at the bottom edge of the chat window, where the newest
	-- line is. On a very low window it comes right under the others.
	scroll:SetPoint("BOTTOM", bar, "BOTTOM", 0, 0)
	local lowest = -y + SIZE
	local function FitHeight()
		local height = math.max(lowest, (region:GetHeight() or 0) + lift)
		if height ~= bar.fitted then
			bar.fitted = height
			bar:SetHeight(height)
		end
	end
	FitHeight()
	self.sideButtons = bar

	-- Fade on hover through the shared hover poll (Core/HoverWatch.lua) rather
	-- than OnEnter/OnLeave events. Event-based fading could strand the strip fully
	-- visible when a leave never fired (opening the config panel over it, a fast
	-- mouse move). The poll reads the live mouse-over state, so the strip can never
	-- get stuck, and the glide only runs while the alpha is moving. The tab dock
	-- counts as hovering the chat so the strip stays up while picking a tab.
	local dock = _G.GeneralDockManager
	local FADE_STEP = 4 -- alpha per second, so a full fade takes about a quarter second
	bar:SetAlpha(FADE_OUT)
	local glide = K.NewGlide(function(alpha)
		bar:SetAlpha(alpha)
	end, FADE_STEP, FADE_OUT)
	K.WatchHover(function()
		return bar:IsMouseOver() or anchor:IsMouseOver() or (dock and dock:IsMouseOver())
	end, function(over)
		glide:SetTarget(over and FADE_IN or FADE_OUT)
	end, function()
		-- Only show the jump-to-newest button while the window is scrolled up,
		-- so it tracks scrolling and new lines.
		FitHeight()
		local frame = CurrentFrame()
		scroll:SetShown(frame and not frame:AtBottom() or false)
	end)

	return bar
end
