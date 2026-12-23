--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/DamageMeter.lua
	Purpose:
		Restyle the game's own damage meter (Blizzard_DamageMeter) as a flat list
		with our bar texture, font and borders, including the breakdown window.

		Layout, sizes, bar style, opacity and colors stay Blizzard's, set in
		Edit Mode. Only art is swapped, and only from secure hooks, so nothing
		here runs inside Blizzard's own calls. State lives in local tables,
		never on Blizzard's frames.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("DamageMeterSkin")

local _G = _G
local hooksecurefunc = hooksecurefunc
local CreateFrame = CreateFrame

-- Keyed by Blizzard frames and weak, so the tables never keep one alive.
local styledEntries = setmetatable({}, { __mode = "k" })
local hookedEntries = setmetatable({}, { __mode = "k" })
local styledWindows = setmetatable({}, { __mode = "k" })

-- The game clips each row to its own rectangle, with the bar 1 pixel inside it
-- top and bottom. A border would be cut off, so a row gets a 1 pixel dark edge
-- that fits in that gap, and the window body carries the real border.
local EDGE_ALPHA = 0.9
local TROUGH_ALPHA = 0.6

-- With the UI's bar backdrop on (Unit Frames), the empty part of a bar takes a
-- dark shade of its own color, with the same numbers the unit frames use.
local BACKDROP_TINT = 0.22
local BACKDROP_ALPHA = 0.9

-- Room between the breakdown window and the list, the UI's usual gap between
-- bordered pieces.
local WINDOW_GAP = 6

-- Keyed by the bar's entry.
local troughs = setmetatable({}, { __mode = "k" })

local function RestyleFont(fontString)
	if not fontString then
		return
	end
	local _, size = fontString:GetFont()
	K.SetFont(fontString, size or 12, K.FontOutlineStyle())
end

-- Entries

-- 1 pixel larger than the frame on every side, under it.
local function AddEdge(frame, layer, subLevel)
	local edge = frame:CreateTexture(nil, layer, nil, subLevel)
	local px = K.Mult or 1
	edge:SetPoint("TOPLEFT", -px, px)
	edge:SetPoint("BOTTOMRIGHT", px, -px)
	edge:SetColorTexture(0, 0, 0, EDGE_ALPHA)
	return edge
end

-- The edge goes inside the icon's own square, since the row clips anything
-- outside it and the icon is as tall as the row.
local function StyleIcon(holder)
	local icon = holder and holder.Icon
	if not icon then
		return
	end
	local px = K.Mult or 1
	local edge = holder:CreateTexture(nil, "BACKGROUND", nil, -8)
	edge:SetAllPoints(holder)
	edge:SetColorTexture(0, 0, 0, EDGE_ALPHA)
	icon:ClearAllPoints()
	icon:SetPoint("TOPLEFT", holder, "TOPLEFT", px, -px)
	icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -px, px)
end

-- Takes the color the game just gave the bar. Those are its own class and type
-- colors, never secret.
local function TintTrough(entry, color)
	local trough = troughs[entry]
	if not trough then
		return
	end
	if C.Unitframe.BarBackdrop and color and color.GetRGB then
		local r, g, b = color:GetRGB()
		trough:SetVertexColor(r * BACKDROP_TINT, g * BACKDROP_TINT, b * BACKDROP_TINT, BACKDROP_ALPHA)
	else
		trough:SetVertexColor(K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], TROUGH_ALPHA)
	end
end

-- Runs after every UpdateStyle, which puts back the edge art and the anchors.
local function AfterEntryStyle(entry)
	local bar = entry.StatusBar
	if not bar then
		return
	end

	if not styledEntries[entry] then
		styledEntries[entry] = true

		-- The same texture on the fill and on the trough under it, the way a
		-- unit frame bar is built.
		local texture = K.GetTexture(C.Unitframe.Texture)
		bar:SetStatusBarTexture(texture)
		local trough = bar:CreateTexture(nil, "BACKGROUND", nil, -7)
		trough:SetAllPoints(bar)
		K.SetTextureAsset(trough, texture)
		troughs[entry] = trough
		AddEdge(bar, "BACKGROUND", -8)

		StyleIcon(entry.Icon)
		RestyleFont(bar.Name)
		RestyleFont(bar.Value)

		-- A new texture can drop the tint the entry set before it was skinned.
		local color = entry.statusBarColor
		if color and color.GetRGB then
			bar:GetStatusBarTexture():SetVertexColor(color:GetRGB())
		end
		TintTrough(entry, color)
	end

	-- Blizzard re-anchors its shadow art and shows the edge again on every
	-- style change.
	if bar.Background then
		bar.Background:Hide()
	end
	if bar.BackgroundEdge then
		bar.BackgroundEdge:Hide()
	end

	-- With icons on, the bar sits flush against the icon in every bar style, so
	-- the two edges share one dark line.
	if entry.GetIconAttachmentAnchor and entry.ShouldShowBarIcons and entry:ShouldShowBarIcons() then
		local point, relativeTo, relativePoint = entry:GetIconAttachmentAnchor()
		-- The anchor is the icon texture (GetIcon returns Icon.Icon), not the
		-- holder frame.
		if relativeTo and relativeTo == (entry.GetIcon and entry:GetIcon()) then
			bar:SetPoint(point, relativeTo, relativePoint, 0, 0)
		end
	end
end

-- Entries made after the mixin hook carry it already. Ones made before it are
-- hooked one by one.
local function HookEntry(entry)
	if not entry or hookedEntries[entry] then
		return
	end
	hookedEntries[entry] = true
	local mixin = _G.DamageMeterEntryMixin
	if entry.UpdateStyle ~= mixin.UpdateStyle then
		hooksecurefunc(entry, "UpdateStyle", AfterEntryStyle)
	end
	if entry.SetStatusBarColor and entry.SetStatusBarColor ~= mixin.SetStatusBarColor then
		hooksecurefunc(entry, "SetStatusBarColor", TintTrough)
	end
	if entry.StatusBar then
		AfterEntryStyle(entry)
	end
end

-- Windows

-- The strip is the header's visible height, the gap is the UI's usual 6 pixels
-- between bordered pieces, and the inset is the room above the first row. The
-- list starts 2 pixels below the game's header texture
-- (DamageMeterSessionWindow.lua).
local HEADER_STRIP = 28
local HEADER_GAP = 6
local LIST_INSET = 6
local LIST_OFFSET = 2

-- Our border draws about a pixel outside each button. These numbers were
-- measured on screen to leave the same 4 visible pixels between buttons as to
-- the strip's own border, and 5 before the title text. The game never
-- re-anchors the buttons after load.
local BUTTON_SIZE = 18
local BUTTON_INSET = (HEADER_STRIP - BUTTON_SIZE) / 2
local BUTTON_GAP = 7
local TITLE_GAP = 4

-- Gold glyphs light up on hover, like the fold and close buttons elsewhere.
local GLYPH_HOVER = { 1, 0.86, 0.4 }
-- A small flat gear from the quest log. A full color item icon turns to mud at
-- this size.
local SETTINGS_ATLAS = "QuestLog-icon-setting"
local SETTINGS_WIDTH = 12
local SETTINGS_HEIGHT = 13

-- Drawn from two bars like the fold and close glyphs, so it stays crisp at any size.
local CHEVRON_BAR = 8
local CHEVRON_STROKE = 2.75
local CHEVRON_RISE = 0.5
local CHEVRON_HALF = CHEVRON_BAR / 2 * math.cos(math.pi / 4)

-- The settings dropdown swaps its own atlas on every hover and press, at the
-- alpha our strip left it at, so only our gear shows.
local function SkinSettingsButton(button)
	button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
	K.SkinButton(button)
	local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(SETTINGS_ATLAS)
	if not info then
		return
	end
	-- The gear art is dark gray and tints too dark, so a flat gold fill is cut
	-- to its shape by a mask.
	local gold = K.Colors.highlight
	local icon = button:CreateTexture(nil, "OVERLAY")
	icon:SetSize(SETTINGS_WIDTH, SETTINGS_HEIGHT)
	icon:SetPoint("CENTER")
	icon:SetColorTexture(gold[1], gold[2], gold[3])
	local mask = button:CreateMaskTexture()
	mask:SetAtlas(SETTINGS_ATLAS)
	mask:SetAllPoints(icon)
	icon:AddMaskTexture(mask)
	button:HookScript("OnEnter", function()
		icon:SetColorTexture(GLYPH_HOVER[1], GLYPH_HOVER[2], GLYPH_HOVER[3])
	end)
	button:HookScript("OnLeave", function()
		icon:SetColorTexture(gold[1], gold[2], gold[3])
	end)
end

-- The session picker shows a short name ("O", "C"). It keeps the game's width
-- when that is wider, for languages with longer short names.
local function SkinSessionButton(button)
	local width = button:GetWidth()
	button:SetSize(width > BUTTON_SIZE and width or BUTTON_SIZE, BUTTON_SIZE)
	K.SkinButton(button)
	local label = button.SessionName
	if label then
		RestyleFont(label)
		-- A pixel right, since the digit measured left of center.
		label:ClearAllPoints()
		label:SetPoint("CENTER", button, "CENTER", 1, 0)
		local gold = K.Colors.highlight
		label:SetTextColor(gold[1], gold[2], gold[3])
		button:HookScript("OnEnter", function()
			label:SetTextColor(GLYPH_HOVER[1], GLYPH_HOVER[2], GLYPH_HOVER[3])
		end)
		button:HookScript("OnLeave", function()
			label:SetTextColor(gold[1], gold[2], gold[3])
		end)
	end
end

local function AddChevron(button)
	local gold = K.Colors.highlight
	local function Bar(x, rotation)
		local bar = button:CreateTexture(nil, "OVERLAY")
		bar:SetColorTexture(gold[1], gold[2], gold[3])
		bar:SetSize(CHEVRON_BAR, CHEVRON_STROKE)
		K.DisablePixelSnap(bar)
		bar:SetPoint("CENTER", x, CHEVRON_RISE)
		bar:SetRotation(rotation)
		return bar
	end
	-- The two bars meet at the bottom center.
	local left = Bar(-CHEVRON_HALF, -math.pi / 4)
	local right = Bar(CHEVRON_HALF, math.pi / 4)
	button:HookScript("OnEnter", function()
		left:SetColorTexture(GLYPH_HOVER[1], GLYPH_HOVER[2], GLYPH_HOVER[3])
		right:SetColorTexture(GLYPH_HOVER[1], GLYPH_HOVER[2], GLYPH_HOVER[3])
	end)
	button:HookScript("OnLeave", function()
		left:SetColorTexture(gold[1], gold[2], gold[3])
		right:SetColorTexture(gold[1], gold[2], gold[3])
	end)
end

-- The timer's text comes back secret in a fight, so nothing here reads it. The
-- title ends where the timer starts, and an empty timer takes no room. The
-- timer lives on the strip, which would otherwise draw over it.
local TIMER_COLOR = { 0.8, 0.8, 0.8 }

local function LayoutTitle(window, strip, session)
	local button = window.DamageMeterTypeDropdown
	local timer = window.SessionTimer
	if not (button and timer) then
		return
	end
	button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
	K.SkinButton(button)
	AddChevron(button)
	button:ClearAllPoints()
	button:SetPoint("LEFT", strip, "LEFT", BUTTON_INSET, 0)

	timer:SetParent(strip)
	timer:SetDrawLayer("OVERLAY")
	timer:SetJustifyH("RIGHT")
	timer:SetTextColor(TIMER_COLOR[1], TIMER_COLOR[2], TIMER_COLOR[3])
	timer:ClearAllPoints()
	if session then
		timer:SetPoint("RIGHT", session, "LEFT", -BUTTON_GAP, 0)
	else
		timer:SetPoint("RIGHT", strip, "RIGHT", -BUTTON_INSET, 0)
	end

	-- The game hangs the title off its own arrow art, which is hidden and
	-- smaller than our button.
	local title = button.TypeName
	if title then
		title:ClearAllPoints()
		title:SetPoint("LEFT", button, "RIGHT", TITLE_GAP, 0)
		title:SetPoint("RIGHT", timer, "LEFT", -TITLE_GAP, 0)
	end
end

local function LayoutHeaderButtons(window, header, strip)
	local fold = window.MinimizeButton
	local settings = window.SettingsDropdown
	local session = window.SessionDropdown

	local previous
	if fold then
		fold:SetSize(BUTTON_SIZE, BUTTON_SIZE)
		fold:ClearAllPoints()
		fold:SetPoint("TOPRIGHT", header, "TOPRIGHT", -BUTTON_INSET, -BUTTON_INSET)
		previous = fold
	end
	if settings then
		SkinSettingsButton(settings)
		settings:ClearAllPoints()
		if previous then
			settings:SetPoint("RIGHT", previous, "LEFT", -BUTTON_GAP, 0)
		else
			settings:SetPoint("TOPRIGHT", header, "TOPRIGHT", -BUTTON_INSET, -BUTTON_INSET)
		end
		previous = settings
	end
	if session then
		SkinSessionButton(session)
		session:ClearAllPoints()
		if previous then
			session:SetPoint("RIGHT", previous, "LEFT", -BUTTON_GAP, 0)
		else
			session:SetPoint("TOPRIGHT", header, "TOPRIGHT", -BUTTON_INSET, -BUTTON_INSET)
		end
	end

	LayoutTitle(window, strip, session)
end

local function SkinPanelTexture(texture)
	if texture then
		texture:SetColorTexture(K.Colors.panel[1], K.Colors.panel[2], K.Colors.panel[3], 0.9)
	end
end

-- The breakdown window that opens from a bar.
local function SkinSourceWindow(window)
	if not window or styledWindows[window] then
		return
	end
	styledWindows[window] = true

	SkinPanelTexture(window.Background)
	K.CreateBorder(window)

	-- The game puts the window flush against the list, on whichever side has
	-- more room. Each time, move it one gap further out. Only offsets change,
	-- the game's own points and sides stay.
	if window.AnchorToSessionWindow then
		hooksecurefunc(window, "AnchorToSessionWindow", function(self, sessionWindow)
			local points = {}
			for i = 1, self:GetNumPoints() do
				points[i] = { self:GetPoint(i) }
			end
			self:ClearAllPoints()
			for _, p in ipairs(points) do
				local point, relativeTo, relativePoint, x, y = p[1], p[2], p[3], p[4] or 0, p[5] or 0
				if relativeTo == sessionWindow then
					x = x + (point:find("LEFT") and WINDOW_GAP or -WINDOW_GAP)
				end
				self:SetPoint(point, relativeTo, relativePoint, x, y)
			end
		end)
	end
	if window.CloseButton then
		K.SkinCloseButton(window.CloseButton)
	end
	if window.ForEachEntryFrame then
		window:ForEachEntryFrame(HookEntry)
	end
end

local function SkinSessionWindow(window)
	if not window or styledWindows[window] then
		return
	end
	styledWindows[window] = true

	-- The game's header texture only serves as the anchor the list hangs from.
	-- Its art is cleared, and it is made taller to move the list below our
	-- strip, the gap and the body's own border.
	local header = window.Header
	local strip
	if header then
		header:SetColorTexture(0, 0, 0, 0)
		header:SetHeight(HEADER_STRIP + HEADER_GAP + LIST_INSET - LIST_OFFSET)
		strip = CreateFrame("Frame", nil, window)
		strip:SetPoint("TOPLEFT", header, "TOPLEFT")
		strip:SetPoint("TOPRIGHT", header, "TOPRIGHT")
		strip:SetHeight(HEADER_STRIP)
		strip:SetFrameLevel(window:GetFrameLevel())
		local fill = strip:CreateTexture(nil, "BACKGROUND")
		fill:SetAllPoints(strip)
		fill:SetColorTexture(K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
		K.CreateBorder(strip)
	end

	-- Starts one gap below the header strip. The game's background is moved onto
	-- it and keeps the opacity setting, which only sets that texture's alpha.
	-- The panel lives in the fold container, so folding hides it with the list.
	local container = window.MinimizeContainer
	if container then
		local body = container
		if header then
			body = CreateFrame("Frame", nil, container)
			body:SetPoint("TOPLEFT", header, "TOPLEFT", 0, -(HEADER_STRIP + HEADER_GAP))
			body:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT")
			body:SetFrameLevel(container:GetFrameLevel())
			if container.Background then
				container.Background:ClearAllPoints()
				container.Background:SetAllPoints(body)
			end
		end
		SkinPanelTexture(container.Background)
		K.CreateBorder(body)
		RestyleFont(container.NotActive)
	end

	RestyleFont(window.SessionTimer)
	if window.DamageMeterTypeDropdown then
		RestyleFont(window.DamageMeterTypeDropdown.TypeName)
	end
	if window.SessionDropdown then
		RestyleFont(window.SessionDropdown.SessionName)
	end

	-- Blizzard puts its atlas back on every fold, so the art is cleared again
	-- after each one.
	local fold = window.MinimizeButton
	if fold then
		local setOpen = K.SkinFoldButton(fold)
		local function AfterMinimize(self)
			local normal, pushed = fold:GetNormalTexture(), fold:GetPushedTexture()
			if normal then
				normal:SetAlpha(0)
			end
			if pushed then
				pushed:SetAlpha(0)
			end
			if setOpen then
				setOpen(not self:IsMinimized())
			end
		end
		hooksecurefunc(window, "SetMinimized", AfterMinimize)
		AfterMinimize(window)
	end

	if strip then
		LayoutHeaderButtons(window, header, strip)
	end

	if window.ForEachEntryFrame then
		window:ForEachEntryFrame(HookEntry)
	end
	if window.GetLocalPlayerEntry then
		HookEntry(window:GetLocalPlayerEntry())
	end
	if window.GetSourceWindow then
		SkinSourceWindow(window:GetSourceWindow())
	end
end

local function Setup()
	local meter = _G.DamageMeter
	local entryMixin = _G.DamageMeterEntryMixin
	if not meter or not entryMixin or not entryMixin.UpdateStyle then
		return
	end

	-- Reaches every entry made from here on.
	hooksecurefunc(entryMixin, "UpdateStyle", AfterEntryStyle)
	if entryMixin.SetStatusBarColor then
		hooksecurefunc(entryMixin, "SetStatusBarColor", TintTrough)
	end

	hooksecurefunc(meter, "SetupSessionWindow", function(_, _, windowData)
		SkinSessionWindow(windowData and windowData.sessionWindow)
	end)
	if meter.ForEachSessionWindow then
		meter:ForEachSessionWindow(SkinSessionWindow)
	end
end

function Module:OnEnable()
	if not (C.Skins and C.Skins.DamageMeter) then
		return
	end
	if _G.EventUtil and _G.EventUtil.ContinueOnAddOnLoaded then
		_G.EventUtil.ContinueOnAddOnLoaded("Blizzard_DamageMeter", Setup)
	end
end
