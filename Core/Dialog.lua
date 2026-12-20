--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/Dialog.lua
	Purpose:
		One shared dialog wearing our own skin, so a destructive action or a name
		entry asks in the same window everywhere instead of borrowing Blizzard's
		StaticPopup and its default art.

		Two entry points over one frame:
			K.Confirm(text, onAccept)          yes or no
			K.Prompt(text, default, onAccept)  yes or no with a text field

		The frame is built on first use and reused after that, so a session that
		never opens a dialog pays nothing for it.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local C_Timer_After = C_Timer.After
local tinsert = table.insert
local ceil = math.ceil
local max = math.max
local type = type

local BASE_HEIGHT = 116
local INPUT_HEIGHT = 150
local MAX_LETTERS = 64

local dialog

-- Escape closes only this frame. Left to UISpecialFrames it also closed the
-- settings window behind it, since that list hides every shown entry at once.
-- Keyboard propagation is restricted in combat, so there the list entry stays
-- as the fallback and Escape closes both, as before.
local function TakeEscape(frame, close)
	frame:EnableKeyboard(true)
	frame:SetScript("OnKeyDown", function(self, key)
		if InCombatLockdown() then
			return
		end
		if key == "ESCAPE" then
			self:SetPropagateKeyboardInput(false)
			close()
		else
			self:SetPropagateKeyboardInput(true)
		end
	end)
	-- Other keys reach the game until Escape is pressed. Propagation is put back
	-- one frame after hiding, once the Escape that closed it is spent.
	-- A keyboard frame swallows every key until propagation is turned on, and that
	-- call is refused in combat. So a dialog shown in combat takes no keyboard at
	-- all until the fight ends, and Escape closes it through the UISpecialFrames
	-- fallback when it is in that list. Before this a
	-- dialog whose first showing was in combat ate the player's keys until closed.
	local function Restore()
		if InCombatLockdown() then
			frame:EnableKeyboard(false)
			K.DeferCombat(frame, Restore)
		else
			frame:EnableKeyboard(true)
			frame:SetPropagateKeyboardInput(true)
		end
	end
	frame:SetScript("OnShow", Restore)
	frame:SetScript("OnHide", function()
		C_Timer_After(0, Restore)
	end)
end
K.TakeEscape = TakeEscape

local function Close()
	dialog:Hide()
	dialog.onAccept = nil
end

local function OnAccept()
	local callback = dialog.onAccept
	-- Read the field before anything can take focus, since a focus change can
	-- commit a pending edit.
	local text = dialog.Input:IsShown() and dialog.Input:GetText() or nil
	dialog.onAccept = nil
	-- The callback runs while the clicked button is still shown. Hiding it first
	-- drops the click, and the game then blocks anything that needs one, such as
	-- ReloadUI. A callback may open the next dialog in this same frame, so it
	-- closes only when nothing reopened it.
	local opened = dialog.openCount
	if callback then
		callback(text)
	end
	if dialog.openCount == opened then
		Close()
	end
end

local function Build()
	local frame = CreateFrame("Frame", "KKUI_Dialog", UIParent)
	frame:SetSize(360, BASE_HEIGHT)
	frame:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
	frame:SetFrameStrata("FULLSCREEN_DIALOG")
	frame:EnableMouse(true)
	frame:Hide()
	K.CreateGradientBackground(frame)
	K.CreateBorder(frame)

	tinsert(_G.UISpecialFrames, "KKUI_Dialog")
	TakeEscape(frame, Close)

	frame.Text = frame:CreateFontString(nil, "OVERLAY")
	K.SetFont(frame.Text, 13, "")
	frame.Text:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -20)
	frame.Text:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -18, -20)
	-- Measured before the first layout, so it needs a width of its own.
	frame.Text:SetWidth(324)
	frame.Text:SetJustifyH("CENTER")
	frame.Text:SetSpacing(3)
	frame.Text:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])

	local input = CreateFrame("EditBox", nil, frame)
	input:SetSize(280, 22)
	input:SetPoint("BOTTOM", frame, "BOTTOM", 0, 48)
	input:SetAutoFocus(false)
	input:SetMaxLetters(MAX_LETTERS)
	K.SetFont(input, 12, "")
	K.SkinEditBox(input)
	input:SetScript("OnEnterPressed", OnAccept)
	input:SetScript("OnEscapePressed", Close)
	input:Hide()
	frame.Input = input

	local accept = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	accept:SetSize(120, 24)
	accept:SetPoint("BOTTOMRIGHT", frame, "BOTTOM", -6, 16)
	accept:SetText(_G.ACCEPT)
	K.SkinButton(accept, true)
	K.SetFont(accept:GetFontString(), 12, "")
	accept:SetScript("OnClick", OnAccept)

	local cancel = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	cancel:SetSize(120, 24)
	cancel:SetPoint("BOTTOMLEFT", frame, "BOTTOM", 6, 16)
	cancel:SetText(_G.CANCEL)
	K.SkinButton(cancel)
	K.SetFont(cancel:GetFontString(), 12, "")
	cancel:SetScript("OnClick", Close)

	-- A popup to the Gamepad UI, with B on Cancel.
	K.RegisterGamepadFrame(frame, cancel, true)

	return frame
end

local function Open(text, default, onAccept, maxLetters)
	if not dialog then
		dialog = Build()
	end
	dialog.Text:SetText(text or L["Are you sure?"])
	dialog.onAccept = onAccept
	dialog.openCount = (dialog.openCount or 0) + 1

	local input = dialog.Input
	if default then
		dialog:SetHeight(INPUT_HEIGHT)
		-- The limit goes on before the text, or a longer default is cut to the old one.
		input:SetMaxLetters(maxLetters or MAX_LETTERS)
		input:SetText(default)
		input:Show()
		input:SetFocus()
		input:HighlightText()
	else
		-- Two lines fit the base height, a longer question makes room for itself.
		dialog:SetHeight(max(BASE_HEIGHT, ceil(dialog.Text:GetStringHeight() or 0) + 76))
		input:ClearFocus()
		input:Hide()
	end

	dialog:Show()
end

-- Ask before doing something the player cannot undo. The callback runs only when
-- they accept, so a caller needs no state of its own.
function K.Confirm(text, onAccept)
	Open(text, nil, onAccept)
end

-- Same, with a text field. Pass "" for an empty field, since nil is what marks a
-- plain confirmation. The callback receives the typed text. maxLetters is
-- optional and only lasts for this prompt.
function K.Prompt(text, default, onAccept, maxLetters)
	Open(text, default or "", onAccept, maxLetters)
end

-- ---------------------------------------------------------------------------
-- Copy window
-- ---------------------------------------------------------------------------
-- A scrollable box of selectable text, for anything the player needs to get out
-- of the game and into a bug report or a paste. Built on first use like the
-- dialog above.

local copyFrame

local function BuildCopy()
	local frame = CreateFrame("Frame", "KKUI_CopyWindow", UIParent)
	frame:SetSize(640, 420)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("FULLSCREEN_DIALOG")
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", K.StopDrag)
	frame:Hide()
	K.CreateGradientBackground(frame, 0.96)
	K.CreateBorder(frame)
	tinsert(_G.UISpecialFrames, "KKUI_CopyWindow")
	TakeEscape(frame, function()
		frame:Hide()
	end)

	frame.Title = frame:CreateFontString(nil, "OVERLAY")
	K.SetFont(frame.Title, 15, "OUTLINE")
	frame.Title:SetPoint("TOP", 0, -12)
	frame.Title:SetTextColor(K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3])

	local hint = frame:CreateFontString(nil, "OVERLAY")
	K.SetFont(hint, 11, "")
	hint:SetPoint("TOP", frame.Title, "BOTTOM", 0, -2)
	hint:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	frame.Hint = hint

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)
	K.SkinCloseButton(close)
	K.RegisterGamepadFrame(frame, close)

	-- Shown only when the window is used to paste text in (see K.ShowImportBox).
	local action = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	action:SetSize(90, 22)
	action:SetPoint("TOPLEFT", 14, -10)
	action:SetText(L["Import"])
	K.SkinButton(action, true)
	K.SetFont(action:GetFontString(), 12, "")
	-- A callback that returns a message keeps the window open with the pasted
	-- text, and the message replaces the hint, so a bad paste can be fixed here.
	action:SetScript("OnClick", function()
		local callback = frame.onAccept
		local text = frame.Edit:GetText()
		local problem = callback and callback(text)
		if type(problem) == "string" then
			frame.Hint:SetText(K.ColorText("warning", problem))
			return
		end
		frame:Hide()
	end)
	action:Hide()
	frame.Action = action

	local scroll = CreateFrame("ScrollFrame", "KKUI_CopyWindowScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 14, -48)
	scroll:SetPoint("BOTTOMRIGHT", -32, 14)
	K.SkinScrollBar(scroll.ScrollBar)

	local edit = CreateFrame("EditBox", nil, scroll)
	edit:SetMultiLine(true)
	edit:SetAutoFocus(false)
	edit:SetFontObject(_G.ChatFontNormal)
	edit:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])
	edit:SetWidth(580)
	edit:SetScript("OnEscapePressed", function()
		frame:Hide()
	end)
	scroll:SetScrollChild(edit)
	frame.Edit = edit

	return frame
end

-- Show `text` in a selectable box titled `title`.
function K.ShowCopyText(title, text)
	if not copyFrame then
		copyFrame = BuildCopy()
	end
	copyFrame.Title:SetText(title or "")
	copyFrame.Hint:SetText(L["Ctrl+A then Ctrl+C to copy it all."])
	copyFrame.Action:Hide()
	copyFrame.onAccept = nil
	copyFrame.Edit:SetText(text or "")
	copyFrame.Edit:SetCursorPosition(0)
	copyFrame:Show()
	copyFrame.Edit:SetFocus()
	copyFrame.Edit:HighlightText()
end

-- The same window, empty, for pasting text in. The callback receives whatever was
-- pasted when the player presses Import.
function K.ShowImportBox(title, onAccept)
	if not copyFrame then
		copyFrame = BuildCopy()
	end
	copyFrame.Title:SetText(title or "")
	copyFrame.Hint:SetText(L["Paste the profile text here, then press Import."])
	copyFrame.Action:Show()
	copyFrame.onAccept = onAccept
	copyFrame.Edit:SetText("")
	copyFrame:Show()
	copyFrame.Edit:SetFocus()
end
