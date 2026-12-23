--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/ExtraGUI.lua
	Purpose:
		Flyout panels docked to the right of the main window, opened by a button on
		a page. Only one shows at a time, and all close with the window.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local GUI = K.GUI

local extras = {}

function GUI.HideExtras(except)
	for _, frame in pairs(extras) do
		if frame ~= except then
			frame:Hide()
		end
	end
end

-- Built once per name. build fills the scroll child.
function GUI.CreateExtraGUI(name, title, build)
	if extras[name] then
		return extras[name]
	end

	local frame = CreateFrame("Frame", "KKUI_Extra_" .. name, GUI.window)
	frame:SetWidth(320)
	-- Tooltips go beside this panel, see PlaceTooltip in Widgets.lua.
	frame.KKUI_SidePanel = true
	frame:SetPoint("TOPLEFT", GUI.window, "TOPRIGHT", 6, 0)
	frame:SetPoint("BOTTOMLEFT", GUI.window, "BOTTOMRIGHT", 6, 0)
	frame:SetFrameStrata("HIGH")
	-- At a large UI scale the clamp below pushes this panel over the window, where
	-- it has to cover the page's controls and take their clicks.
	frame:SetFrameLevel(GUI.window:GetFrameLevel() + 30)
	frame:EnableMouse(true)
	frame:SetClampedToScreen(true)
	K.CreateBackground(frame, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.96)
	K.CreateBorder(frame)

	-- Escape closes an open list first, then this panel, then the window. Set
	-- before the page is built, because pages add their own handlers to the
	-- panel's.
	K.TakeEscape(frame, function()
		if not GUI.CloseOpenMenu() then
			frame:Hide()
		end
	end)

	local header = frame:CreateFontString(nil, "OVERLAY")
	K.SetFont(header, 15, "OUTLINE")
	header:SetTextColor(K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3])
	header:SetPoint("TOPLEFT", 16, -10)
	header:SetText(title)

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -6, -6)
	K.SkinCloseButton(close)

	local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 6, -44)
	scroll:SetPoint("BOTTOMRIGHT", -28, 8)
	K.SkinScrollBar(scroll.ScrollBar)

	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(1, 1)
	scroll:SetScrollChild(child)
	child:SetWidth(280)

	if build then
		build(child)
		-- The page is built after the window's own dependency pass, so its controls
		-- would stay live until some other setting changes.
		GUI.RefreshDependencies()
	end

	frame:Hide()
	extras[name] = frame
	return frame
end

function GUI.CreateExtraButton(parent, control)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(control.width or 160, 24)
	button:SetText(control.label)
	K.SkinButton(button)
	GUI.FitButtonWidth(button, control.width or 160)
	button:SetScript("OnClick", function()
		local extra = GUI.CreateExtraGUI(control.name, control.title, control.build)
		if extra:IsShown() then
			extra:Hide()
		else
			GUI.HideExtras(extra)
			extra:Show()
		end
	end)
	GUI.AttachTooltip(button, control)
	button.height = 30
	return button
end

GUI.Builders.extra = GUI.CreateExtraButton
