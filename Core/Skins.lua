--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/Skins.lua
	Purpose:
		Reusable skinning helpers so every widget in the addon shares one look.
		Each strips the Blizzard art from a standard template and applies our
		background plus border. Written defensively: missing regions are skipped
		so the same call works across game flavors.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local _G = _G

-- The palette lives in Core/Palette.lua, loaded before this file.
local accent = K.Colors.accent
local gold = K.Colors.highlight

-- ---------------------------------------------------------------------------
-- Shared gradient recipes
-- ---------------------------------------------------------------------------
-- Every gradient in the UI is drawn by tinting a plain texture, so there is no
-- gradient art to ship. The recipes live here rather than as loose numbers at
-- each call site, so retuning the theme is one edit and no two surfaces drift
-- apart. Each entry is { orientation, r1, g1, b1, r2, g2, b2, alpha }, with the
-- same alpha on both stops.
K.Gradients = {
	panel = { "VERTICAL", 0.050, 0.062, 0.080, 0.090, 0.114, 0.149, 0.95 },
	buttonRest = { "VERTICAL", 0.090, 0.114, 0.149, 0.050, 0.065, 0.085, 0.9 },
	buttonHover = { "VERTICAL", 0.220, 0.340, 0.520, 0.130, 0.200, 0.320, 1 },
	-- The hover stops turned over, so a held button reads as pushed in.
	buttonPressed = { "VERTICAL", 0.130, 0.200, 0.320, 0.220, 0.340, 0.520, 1 },
	close = { "VERTICAL", 0.420, 0.120, 0.120, 0.680, 0.220, 0.220, 0.95 },
	closeHover = { "VERTICAL", 0.600, 0.200, 0.200, 0.898, 0.325, 0.325, 1 },
}

-- Alpha steps the horizontal fades use, named so the chat washes and hairlines
-- stay in step with each other.
K.GradientAlpha = {
	wash = 0.6, -- the dark wash behind chat and its bars
	washSoft = 0.45, -- the lighter wash on the side buttons
	line = 0.7, -- a hairline at rest
	lineSoft = 0.6, -- a quieter hairline
	lineActive = 1, -- the lit hairline on the selected tab
	strip = 0.7, -- the name strip behind unit frame and group tool labels
	hover = 0.15, -- the cursor is over this frame
}

-- The tint those name strips wear. Deliberately dark and only faintly blue, the
-- text sitting on it is class coloured, so a bright strip fights it. Kept here so
-- both the unit frames and the group tools bar read the same value.
K.StripColor = { 0.075, 0.094, 0.129 }

-- The panel gradient is the backdrop of nearly every window, and its colour is
-- the player's (General > Backdrop Color). The picked colour is the lighter
-- bottom stop, and the top stop keeps the recipe's darker share of each
-- channel, so any colour still fades the same way. Only the colour changes:
-- every panel keeps the alpha it was painted with. The textures are kept,
-- weakly, so a new colour repaints them all at once.
local panelTextures = setmetatable({}, { __mode = "k" })

local function PanelStops()
	local g = K.Gradients.panel
	local c = C.General and C.General.BackdropColor
	if type(c) ~= "table" or not (c[1] and c[2] and c[3]) then
		return g[2], g[3], g[4], g[5], g[6], g[7]
	end
	return c[1] * g[2] / g[5], c[2] * g[3] / g[6], c[3] * g[4] / g[7], c[1], c[2], c[3]
end

-- Paint a texture with one of the named recipes. Pass an alpha to override the
-- recipe's own.
function K.ApplyGradient(texture, name, alpha)
	local g = K.Gradients[name]
	if not (texture and g) then
		return
	end
	local a = alpha or g[8]
	if name == "panel" then
		panelTextures[texture] = a
		local r1, g1, b1, r2, g2, b2 = PanelStops()
		texture:SetGradient(g[1], CreateColor(r1, g1, b1, a), CreateColor(r2, g2, b2, a))
		return
	end
	texture:SetGradient(g[1], CreateColor(g[2], g[3], g[4], a), CreateColor(g[5], g[6], g[7], a))
end

function K.RefreshBackdropColor()
	local orientation = K.Gradients.panel[1]
	local r1, g1, b1, r2, g2, b2 = PanelStops()
	for texture, a in pairs(panelTextures) do
		texture:SetGradient(orientation, CreateColor(r1, g1, b1, a), CreateColor(r2, g2, b2, a))
	end
end

-- A horizontal fade from a colour out to nothing, which is what every chat wash
-- and hairline is. endAlpha lets a fade stop short of fully transparent.
function K.FadeGradient(texture, r, g, b, alpha, endAlpha)
	if not texture then
		return
	end
	texture:SetGradient("HORIZONTAL", CreateColor(r, g, b, alpha or 1), CreateColor(r, g, b, endAlpha or 0))
end

-- The dark wash, the most common fade of all.
function K.ShadeGradient(texture, alpha)
	K.FadeGradient(texture, 0, 0, 0, alpha or K.GradientAlpha.wash)
end

-- A soft shade behind a piece of text, strongest in the middle, fading out to
-- both edges. A texture gradient only runs one way, so this is two mirrored
-- halves that share one switch. Built from our own colours rather than a game
-- atlas, so every one of these matches the rest of the UI and the colour and
-- alpha are ours to set.
function K.CreateTextShade(parent, layer, subLevel)
	local shade = {}

	-- An invisible holder gives the pair one rectangle, the halves follow it, and
	-- anything that needs to stack above the shade has a real frame to anchor to.
	-- The textures stay on the parent so sitting on a child frame does not change
	-- the draw layer they were asked for.
	local holder = CreateFrame("Frame", nil, parent)
	shade.Holder = holder

	local left = parent:CreateTexture(nil, layer or "BACKGROUND", nil, subLevel or -1)
	local right = parent:CreateTexture(nil, layer or "BACKGROUND", nil, subLevel or -1)
	left:SetColorTexture(1, 1, 1)
	right:SetColorTexture(1, 1, 1)
	shade.Left, shade.Right = left, right

	left:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMRIGHT", holder, "BOTTOM", 0, 0)
	right:SetPoint("TOPLEFT", holder, "TOP", 0, 0)
	right:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, 0)

	-- Frame the given region, padded out by padX and padY.
	function shade:SetRegion(region, padX, padY)
		padX, padY = padX or 8, padY or 4
		holder:ClearAllPoints()
		holder:SetPoint("TOPLEFT", region, "TOPLEFT", -padX, padY)
		holder:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", padX, -padY)
	end

	-- Transparent at the outer edges, full in the middle where the text sits.
	function shade:SetColor(r, g, b, alpha)
		K.FadeGradient(left, r, g, b, 0, alpha or 1)
		K.FadeGradient(right, r, g, b, alpha or 1, 0)
	end

	function shade:SetShown(show)
		left:SetShown(show)
		right:SetShown(show)
	end

	function shade:Show()
		left:Show()
		right:Show()
	end

	function shade:Hide()
		left:Hide()
		right:Hide()
	end

	shade:Hide()
	return shade
end

-- Shared vertical gradient background, inset one pixel so our border stays clean.
-- Returns the texture so the caller can shift it on hover. Called without colours
-- it leaves the fill untinted, for a caller that follows up with K.ApplyGradient.
local function GradientBG(frame, r1, g1, b1, a1, r2, g2, b2, a2)
	local bg = frame:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", 1, -1)
	bg:SetPoint("BOTTOMRIGHT", -1, 1)
	bg:SetColorTexture(1, 1, 1)
	if r1 then
		bg:SetGradient("VERTICAL", CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
	end
	frame.KKUI_Background = bg
	return bg
end
K.GradientBG = GradientBG

-- Cooldown swipe. On Midnight the default radial swipe texture does not render, so
-- every cooldown frame we skin needs a real blank texture with our tint or it shows
-- no wipe at all, just the number. Colour defaults to a dark 80% swipe. Pass a
-- red-ish tint for loss-of-control cooldowns. Idempotent and safe to call once per
-- frame. Numbers stay Blizzard's native ones (the only ones that can read a secret
-- cooldown duration on Midnight), so this never touches SetHideCountdownNumbers.
local COOLDOWN_SWIPE_TEX = "Interface\\BUTTONS\\WHITE8X8"
function K.StyleCooldownSwipe(cooldown, r, g, b, a)
	if not (cooldown and cooldown.SetSwipeTexture) then
		return
	end
	cooldown:SetDrawSwipe(true)
	cooldown:SetSwipeTexture(COOLDOWN_SWIPE_TEX, r or 0, g or 0, b or 0, a or 0.8)
	cooldown:SetDrawEdge(false)
	if cooldown.SetUseCircularEdge then
		cooldown:SetUseCircularEdge(false)
	end
end

-- Panel backdrop. A subtle top-lit vertical gradient with a faint accent line at
-- the top edge, so large frames read with depth instead of a flat black slab.
-- Pair with K.CreateBorder. Returns the background texture.
function K.CreateGradientBackground(frame, alpha, keepOffFrame)
	local a = alpha or 0.95
	local bg = frame:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 1, 1)
	K.ApplyGradient(bg, "panel", a)
	if not keepOffFrame then
		frame.KKUI_Background = bg
	end

	local top = frame:CreateTexture(nil, "BORDER")
	top:SetHeight(1)
	top:SetPoint("TOPLEFT", 1, -1)
	top:SetPoint("TOPRIGHT", -1, -1)
	top:SetColorTexture(accent[1], accent[2], accent[3], 0.18)
	return bg
end
local white = "Interface\\BUTTONS\\WHITE8X8"

-- ---------------------------------------------------------------------------
-- Button (UIPanelButtonTemplate and friends)
-- ---------------------------------------------------------------------------

-- The Gamepad UI shows its cursor by locking a button's highlight texture, and
-- the skins below clear that texture. With the Gamepad UI on, a faint fill goes
-- back in its place so the focused button can be seen. Off, the mouse hover the
-- skins draw themselves stays the only one.
local function GamepadFocus(button, color)
	if not (button.SetHighlightTexture and K.IsGamepadUI()) then
		return
	end
	button:SetHighlightTexture(white)
	local hl = button:GetHighlightTexture()
	if hl then
		hl:SetVertexColor(color[1], color[2], color[3], 0.25)
		hl:ClearAllPoints()
		hl:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		hl:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	end
end

-- Hide every existing texture region on a frame (state textures included).
local function StripTextures(frame)
	if frame.SetNormalTexture then
		frame:SetNormalTexture(0)
		frame:SetPushedTexture(0)
		frame:SetDisabledTexture(0)
	end
	if frame.SetHighlightTexture then
		frame:SetHighlightTexture(0)
	end
	for _, region in ipairs({ frame:GetRegions() }) do
		if region.GetObjectType and region:GetObjectType() == "Texture" then
			region:SetAlpha(0)
		end
	end
	if frame.NineSlice then
		frame.NineSlice:SetAlpha(0)
	end
end
K.StripTextures = StripTextures

-- emphasize: gold text + gold hover border, for important actions (Reload, etc.).
function K.SkinButton(button, emphasize)
	if button.__skinned then
		return button
	end
	button.__skinned = true

	StripTextures(button)
	GamepadFocus(button, accent)

	local bg = GradientBG(button)
	K.ApplyGradient(bg, "buttonRest")
	K.CreateBorder(button)

	local restColor = emphasize and gold or K.Colors.offWhite
	local hoverColor = emphasize and K.Colors.text or K.Colors.info
	local hoverBorder = emphasize and gold or accent

	local fs = button:GetFontString()
	local dim = K.Colors.disabled
	-- The border lights up on hover, in the same colour the border takes.
	local glow = K.CreateHighlightBorder(button, hoverBorder[1], hoverBorder[2], hoverBorder[3], 0.45)
	-- Marked as this button's hover glow, so K.AddBorderHover (from the square
	-- button states) does not add a second one.
	button.KKUI_HoverGlow = glow

	-- A disabled button reads as grey and does not react to the mouse.
	local function RestText(self)
		if fs then
			local c = self:IsEnabled() and restColor or dim
			fs:SetTextColor(c[1], c[2], c[3])
		end
	end
	RestText(button)

	-- Hover. Lift the fill toward the accent and light the border, so every control
	-- reacts the same and the hover reads at a glance.
	-- Kept as a function so a caller can put the hover back, a frame that has its
	-- OnEnter or OnLeave replaced with SetScript loses these hooks, which the game
	-- menu does to its pooled buttons every time it rebuilds.
	local function HookHover()
		button:HookScript("OnEnter", function(self)
			if not self:IsEnabled() then
				return
			end
			K.ApplyGradient(bg, "buttonHover")
			if self.KKUI_Border then
				K.SetBorderColor(self.KKUI_Border, hoverBorder[1], hoverBorder[2], hoverBorder[3], 1)
			end
			if glow then
				glow:Show()
			end
			if fs then
				fs:SetTextColor(hoverColor[1], hoverColor[2], hoverColor[3])
			end
		end)
		button:HookScript("OnLeave", function(self)
			if glow then
				glow:Hide()
			end
			K.ApplyGradient(bg, "buttonRest")
			if self.KKUI_Border then
				K.ResetBorderColor(self.KKUI_Border)
			end
			RestText(self)
		end)
	end
	button.KKUI_HookHover = HookHover
	HookHover()

	-- The skin strips the pushed texture, so a held button shows it here.
	button:HookScript("OnMouseDown", function(self)
		if self:IsEnabled() then
			K.ApplyGradient(bg, "buttonPressed")
		end
	end)
	button:HookScript("OnMouseUp", function(self)
		if self:IsEnabled() then
			K.ApplyGradient(bg, self:IsMouseOver() and "buttonHover" or "buttonRest")
		end
	end)

	button:HookScript("OnEnable", RestText)
	button:HookScript("OnDisable", function(self)
		if glow then
			glow:Hide()
		end
		K.ApplyGradient(bg, "buttonRest")
		-- A disabled button gets no OnLeave, so the hover border is put back here.
		if self.KKUI_Border then
			K.ResetBorderColor(self.KKUI_Border)
		end
		RestText(self)
	end)
	return button
end

-- The small framed square the options window and the installer draw icons in. The
-- caller sets the texture on chip.Icon.
function K.CreateIconChip(parent, size)
	local chip = CreateFrame("Frame", nil, parent)
	chip:SetSize(size, size)
	K.GradientBG(chip, 0.16, 0.17, 0.19, 0.9, 0.10, 0.10, 0.12, 0.9)
	K.CreateBorder(chip)
	chip.Icon = chip:CreateTexture(nil, "ARTWORK")
	chip.Icon:SetPoint("TOPLEFT", 1, -1)
	chip.Icon:SetPoint("BOTTOMRIGHT", -1, 1)
	return chip
end

-- A plain skinned push button for our own windows.
function K.CreateButton(parent, text, width)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width or 90, 22)
	button:SetText(text)
	-- Longer in other languages, so the label sets the least width.
	button:SetWidth(math.max(width or 90, math.ceil(button:GetTextWidth() or 0) + 12))
	return K.SkinButton(button)
end

-- ---------------------------------------------------------------------------
-- Checkbox
-- ---------------------------------------------------------------------------

-- Makes the label part of the box, so clicking either one works. Call it once the
-- label has its text and font. left is for a label left of its box.
function K.ClickableLabel(check, label, gap, left)
	local reach = -(math.ceil(label:GetStringWidth() or 0) + gap)
	check:SetHitRectInsets(left and reach or 0, left and 0 or reach, -4, -4)
end

function K.SkinCheckBox(check)
	if check.__skinned then
		return check
	end
	check.__skinned = true

	check:SetSize(16, 16)

	if check.SetNormalTexture then
		check:SetNormalTexture(0)
		check:SetPushedTexture(0)
		check:SetDisabledTexture(0)
	end

	-- One flat fill, no two-tone gradient, so the box does not read as a panel
	-- nested inside the frame.
	K.CreateBackground(check, 0.09, 0.114, 0.149, 0.9)
	K.CreateBorder(check)
	K.AddBorderHover(check, accent[1], accent[2], accent[3], 0.6)

	-- Highlight fills the whole box so hover reads clearly.
	local hl = check:GetHighlightTexture()
	if hl then
		hl:SetColorTexture(accent[1], accent[2], accent[3], 0.25)
		hl:ClearAllPoints()
		hl:SetPoint("TOPLEFT", check, "TOPLEFT", 1, -1)
		hl:SetPoint("BOTTOMRIGHT", check, "BOTTOMRIGHT", -1, 1)
	end

	-- A single crisp green checkmark, centred and drawn a little larger than the
	-- box so it reads boldly and slightly overhangs the frame.
	local checked = check:GetCheckedTexture()
	if checked then
		checked:SetAtlas("common-icon-checkmark", true)
		checked:SetVertexColor(K.Colors.positive[1], K.Colors.positive[2], K.Colors.positive[3], 1)
		checked:SetDrawLayer("OVERLAY", 7)
		checked:ClearAllPoints()
		checked:SetPoint("CENTER", check, "CENTER", 2, 2)
		checked:SetSize(22, 22)
	end

	-- Checked but disabled: the game's grey minimal mark, as its own windows use,
	-- covering the same spot as the green mark. Without the atlas, the green mark greyed out.
	local disabled = check.GetDisabledCheckedTexture and check:GetDisabledCheckedTexture()
	if not disabled and check.SetDisabledCheckedTexture then
		disabled = check:CreateTexture(nil, "OVERLAY", nil, 7)
		check:SetDisabledCheckedTexture(disabled)
	end
	if disabled then
		local hasAtlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("checkmark-minimal-disabled")
		disabled:SetDrawLayer("OVERLAY", 7)
		disabled:ClearAllPoints()
		if hasAtlas then
			-- The minimal atlas has more padding and sits up and right in it, so
			-- it is drawn 1.3 times larger and offset to cover the green mark.
			disabled:SetAtlas("checkmark-minimal-disabled", true)
			disabled:SetVertexColor(1, 1, 1, 1)
			disabled:SetPoint("CENTER", check, "CENTER", -0.5, -0.5)
			disabled:SetSize(28, 28)
		else
			disabled:SetAtlas("common-icon-checkmark", true)
			disabled:SetDesaturated(true)
			disabled:SetVertexColor(0.6, 0.6, 0.6, 1)
			disabled:SetPoint("CENTER", check, "CENTER", 2, 2)
			disabled:SetSize(22, 22)
		end
	end

	return check
end

-- ---------------------------------------------------------------------------
-- Close button (UIPanelCloseButton)
-- ---------------------------------------------------------------------------

-- The glyphs drawn from bars on the close and fold buttons, kept in one place so
-- the two always match. Each glyph fills a GLYPH_BOX square: the X's bars run
-- its diagonal, the plus and minus its width.
local GLYPH_STROKE = 2.75
local GLYPH_BOX = 11
local GLYPH_DIAGONAL = GLYPH_BOX * math.sqrt(2)

function K.SkinCloseButton(button)
	if button.__skinned then
		return button
	end
	button.__skinned = true

	button:SetSize(22, 22)
	if button.SetNormalTexture then
		button:SetNormalTexture(0)
		button:SetPushedTexture(0)
		button:SetHighlightTexture(0)
		button:SetDisabledTexture(0)
	end

	GamepadFocus(button, gold)

	-- Red gradient background so the close button reads as a distinct action.
	local bg = GradientBG(button)
	K.ApplyGradient(bg, "close")
	K.CreateBorder(button)

	-- Yellow X drawn from two rotated bars, so it stays crisp at any size.
	local function XBar(rotation)
		local t = button:CreateTexture(nil, "OVERLAY")
		t:SetColorTexture(gold[1], gold[2], gold[3])
		t:SetSize(GLYPH_DIAGONAL, GLYPH_STROKE)
		-- Snapped to the pixel grid, a fractional stroke rounds to a whole pixel,
		-- so 2.5 and 2.75 drew the same. Unsnapped it draws at its real weight.
		K.DisablePixelSnap(t)
		t:SetPoint("CENTER")
		t:SetRotation(rotation)
		return t
	end
	local a = XBar(0.7854) -- 45 degrees
	local b = XBar(-0.7854)

	button:HookScript("OnEnter", function()
		K.ApplyGradient(bg, "closeHover")
		a:SetColorTexture(1, 0.86, 0.4)
		b:SetColorTexture(1, 0.86, 0.4)
	end)
	button:HookScript("OnLeave", function()
		K.ApplyGradient(bg, "close")
		a:SetColorTexture(gold[1], gold[2], gold[3])
		b:SetColorTexture(gold[1], gold[2], gold[3])
	end)
	return button
end

-- ---------------------------------------------------------------------------
-- Fold toggle (minimize buttons)
-- ---------------------------------------------------------------------------

-- A button that folds another frame away and brings it back. Same square as the
-- close button, but with the plain button gradient, since folding a frame away
-- loses nothing. The gold glyph is a minus while the frame is open and a plus
-- while it is folded. Returns a function the caller uses to set that state.
function K.SkinFoldButton(button)
	if button.__skinned then
		return button.KKUI_SetOpen
	end
	button.__skinned = true

	button:SetSize(22, 22)
	if button.SetNormalTexture then
		button:SetNormalTexture(0)
		button:SetPushedTexture(0)
		button:SetHighlightTexture(0)
		button:SetDisabledTexture(0)
	end
	if button.SetBackdrop then
		button:SetBackdrop(nil)
	end

	GamepadFocus(button, gold)

	local bg = GradientBG(button)
	K.ApplyGradient(bg, "buttonRest")
	K.CreateBorder(button)

	-- Drawn from bars like the close button's X, so it stays crisp at any size.
	local function Bar(width, height)
		local t = button:CreateTexture(nil, "OVERLAY")
		t:SetColorTexture(gold[1], gold[2], gold[3])
		t:SetSize(width, height)
		t:SetPoint("CENTER")
		K.DisablePixelSnap(t)
		return t
	end
	local across = Bar(GLYPH_BOX, GLYPH_STROKE)
	local down = Bar(GLYPH_STROKE, GLYPH_BOX)

	button:HookScript("OnEnter", function()
		K.ApplyGradient(bg, "buttonHover")
		across:SetColorTexture(1, 0.86, 0.4)
		down:SetColorTexture(1, 0.86, 0.4)
	end)
	button:HookScript("OnLeave", function()
		K.ApplyGradient(bg, "buttonRest")
		across:SetColorTexture(gold[1], gold[2], gold[3])
		down:SetColorTexture(gold[1], gold[2], gold[3])
	end)

	local function SetOpen(open)
		down:SetShown(not open)
	end
	button.KKUI_SetOpen = SetOpen
	return SetOpen
end

-- ---------------------------------------------------------------------------
-- Edit box
-- ---------------------------------------------------------------------------

function K.SkinEditBox(edit)
	if edit.__skinned then
		return edit
	end
	edit.__skinned = true

	-- InputBoxTemplate art lives in named regions (when named) or the region
	-- list (when not). Hide both ways so it works either way.
	local name = edit:GetName()
	for _, suffix in ipairs({ "Left", "Middle", "Right" }) do
		local region = name and _G[name .. suffix]
		if region then
			region:SetAlpha(0)
		end
	end
	for _, region in ipairs({ edit:GetRegions() }) do
		if region.GetObjectType and region:GetObjectType() == "Texture" then
			region:SetAlpha(0)
		end
	end

	K.CreateBackground(edit, K.Colors.panel[1], K.Colors.panel[2], K.Colors.panel[3], 0.85)
	K.CreateBorder(edit)
	-- Lit under the mouse, and for as long as the box has the keyboard.
	local glow = K.AddBorderHover(edit, accent[1], accent[2], accent[3], 0.6)
	edit:HookScript("OnEditFocusGained", function()
		glow:Show()
	end)
	edit:HookScript("OnEditFocusLost", function(self)
		-- Closing the window takes the focus away too, with the mouse still over it.
		glow:SetShown(self:IsVisible() and self:IsMouseOver())
	end)
	edit:HookScript("OnLeave", function(self)
		glow:SetShown(self:HasFocus())
	end)
	return edit
end

-- ---------------------------------------------------------------------------
-- Scroll bar (UIPanelScrollFrameTemplate's child scroll bar)
-- ---------------------------------------------------------------------------

-- The handle of the sliders and scroll bars. Any smaller than 12 by 22 and the
-- grip's three lines blur into one.
local GRIP_W, GRIP_H = 12, 22

function K.SetGripThumb(thumb, scale)
	scale = scale or 1
	K.Icon(thumb, "grip-tall")
	local cell = K.IconCoords["grip-tall"]
	-- The cell is square, so its empty sides are cut off instead of squeezing it.
	local cut = (cell[2] - cell[1]) * (1 - GRIP_W / GRIP_H) / 2
	thumb:SetTexCoord(cell[1] + cut, cell[2] - cut, cell[3], cell[4])
	thumb:SetSize(GRIP_W * scale, GRIP_H * scale)
end

-- gripScale is for bars too short for the full size grip.
function K.SkinScrollBar(bar, gripScale)
	if not bar or bar.__skinned then
		return bar
	end
	bar.__skinned = true

	local name = bar:GetName()
	local up = bar.ScrollUpButton or (name and _G[name .. "ScrollUpButton"])
	local down = bar.ScrollDownButton or (name and _G[name .. "ScrollDownButton"])
	local thumb = bar.ThumbTexture
	if not thumb and bar.GetThumbTexture then
		thumb = bar:GetThumbTexture()
	end

	for _, arrow in ipairs({ up, down }) do
		if arrow then
			for _, region in ipairs({ arrow:GetRegions() }) do
				if region:GetObjectType() == "Texture" then
					region:SetTexture(nil)
				end
			end
			arrow:SetWidth(1)
			arrow:SetHeight(1)
		end
	end

	-- The track and its glow are a level below the bar, so the thumb draws over both.
	local track = CreateFrame("Frame", nil, bar)
	track:SetFrameLevel(math.max(0, bar:GetFrameLevel() - 1))
	track:SetPoint("TOP")
	track:SetPoint("BOTTOM")
	track:SetWidth(4)
	K.CreateBackground(track, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.95)
	K.CreateBorder(track)
	local glow = K.AddBorderHover(track, accent[1], accent[2], accent[3], 0.6, bar)
	glow:SetFrameLevel(track:GetFrameLevel())

	if thumb then
		-- Larger than on a slider, to stand out past the sides of the track.
		K.SetGripThumb(thumb, gripScale or 1.5)
		local function Tint(color)
			thumb:SetVertexColor(color[1], color[2], color[3], 1)
		end
		Tint(K.Colors.info)
		bar:HookScript("OnEnter", function()
			Tint(K.Colors.text)
		end)
		bar:HookScript("OnLeave", function()
			Tint(K.Colors.info)
		end)
	end
	return bar
end
