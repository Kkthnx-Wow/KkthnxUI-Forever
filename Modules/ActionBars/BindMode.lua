--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/BindMode.lua
	Purpose:
		Keybind mode for the action bars. The stock bars are hidden, so the game's
		own quick keybind mode has nothing to point at. In this mode every button
		that can carry a key is marked and shows its key. Hover one and press a
		key, a mouse button or the wheel to bind it. Escape clears the keys on the
		button under the pointer.

		Changes are held until Save, and Cancel puts every key back as it was. A
		panel at the top holds Save, Cancel, the character-only switch and a line
		saying what the last key press did, including a key moved off another
		action. Keys are saved as ordinary game bindings, so they show in the key
		bindings window like any other.

		Covered: the numbered bars, the pet and stance bars (the game's own
		buttons, so their game bindings), the quest item
		button and the aspect bar. A bar that is hidden at the time, such as the
		pet bar with no pet out, is not offered.

		Nothing is built until the mode is first used, and nothing runs while it is
		off. It cannot be used in combat. If combat starts, changes made so far are
		saved and the mode closes.

		Open it with /kk bind (or /kkbind) or from the Action Bars page.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]
local Module = K:GetModule("ActionBars")

local _G = _G
local pairs = pairs
local ipairs = ipairs
local select = select
local concat = table.concat
local format = string.format

local CreateFrame = CreateFrame
local UIParent = UIParent
local InCombatLockdown = InCombatLockdown
local GetBindingKey = GetBindingKey
local GetBindingAction = GetBindingAction
local GetBindingText = GetBindingText
local SetBinding = SetBinding
local SaveBindings = SaveBindings
local LoadBindings = LoadBindings
local GetCurrentBindingSet = GetCurrentBindingSet
local IsAltKeyDown = IsAltKeyDown
local IsControlKeyDown = IsControlKeyDown
local IsShiftKeyDown = IsShiftKeyDown
local IsMetaKeyDown = IsMetaKeyDown

local ACCOUNT_SET = (Enum.BindingSet and Enum.BindingSet.Account) or 1
local CHARACTER_SET = (Enum.BindingSet and Enum.BindingSet.Character) or 2

-- Keys that only ever modify another key, so pressing one alone binds nothing.
local MODIFIERS = {
	LSHIFT = true,
	RSHIFT = true,
	LCTRL = true,
	RCTRL = true,
	LALT = true,
	RALT = true,
	LMETA = true,
	RMETA = true,
}

-- Mouse buttons that can carry a binding. Left and right are the buttons used to
-- click around, so they are not offered. The client knows buttons up to 31.
local MOUSE_KEYS = { MiddleButton = "BUTTON3" }
for index = 4, 31 do
	MOUSE_KEYS["Button" .. index] = "BUTTON" .. index
end

-- Bars that use the game's own buttons, and so the game's own bindings.
local GAME_BARS = {
	{ key = "PetBar", bindName = "BONUSACTIONBUTTON" },
	{ key = "StanceBar", bindName = "SHAPESHIFTBUTTON" },
}

local active
local changes = 0 -- key presses since the mode opened, held until Save
local command -- the binding of the button under the pointer
local commands = {} -- button -> the game binding it stands for
local hooked = {} -- buttons that already carry the hover hook
local markers = {} -- button -> its marker, made on first use and reused

-- The capture frame takes the keyboard while the mode is on. The overlay sits
-- over the hovered button, so a click on it cannot cast whatever is underneath.
local capture = CreateFrame("Frame", "KKUI_BindCapture", UIParent)
capture:SetFrameStrata("FULLSCREEN_DIALOG")
capture:SetAllPoints(UIParent)
capture:EnableKeyboard(false)
capture:Hide()

local overlay = CreateFrame("Frame", "KKUI_BindOverlay", UIParent)
overlay:SetFrameStrata("FULLSCREEN_DIALOG")
overlay:SetFrameLevel(50)
overlay:EnableMouse(true)
overlay:Hide()

local label = overlay:CreateFontString(nil, "OVERLAY")
local panel
local built

local function Paint(fontString, color)
	fontString:SetTextColor(color[1], color[2], color[3])
end

-- The name the game shows for a binding in its key bindings window.
local function CommandName(name)
	return _G["BINDING_NAME_" .. name] or name
end

local function KeyText(key)
	return GetBindingText(key)
end

local function ShortKey(key)
	local text = GetBindingText(key, true)
	return Module.ShortKey and Module.ShortKey(text) or text
end

local function Status(text, color)
	panel.Status:SetText(text)
	Paint(panel.Status, color or K.Colors.secondary)
end

local function UpdateSaveText()
	panel.Save:SetText(changes > 0 and format(L["Save (%d)"], changes) or L["Save"])
end

-- The character switch is applied by Save. Turning it off drops this
-- character's own keys, so that is said before Save is pressed.
local function OnCharacterClick(check)
	local isCharacter = GetCurrentBindingSet() == CHARACTER_SET
	if isCharacter and not check:GetChecked() then
		Status(L["Save will switch to account key bindings and delete this character's own, including changes made here."], K.Colors.warning)
	elseif not isCharacter and check:GetChecked() then
		Status(L["Save will give this character its own key bindings, starting from the current ones."], K.Colors.info)
	else
		Status(L["Key binding set unchanged."])
	end
end

local Save, Cancel

local function Build()
	if built then
		return
	end
	built = true

	local tint = overlay:CreateTexture(nil, "ARTWORK")
	tint:SetAllPoints()
	local accent = K.Colors.accent
	tint:SetColorTexture(accent[1], accent[2], accent[3], 0.5)
	local border = K.CreateBorder(overlay)
	K.SetBorderColor(border, accent[1], accent[2], accent[3])
	K.SetFont(label, 13, K.FontOutlineStyle())
	label:SetPoint("CENTER")
	label:SetWidth(120)

	panel = CreateFrame("Frame", "KKUI_BindPanel", UIParent)
	panel:SetSize(460, 128)
	panel:SetFrameStrata("FULLSCREEN_DIALOG")
	panel:SetFrameLevel(60)
	K.CreateGradientBackground(panel, 0.96)
	K.CreateBorder(panel)
	K.MakeWindowDraggable(panel, "BindPanel", { "TOP", UIParent, "TOP", 0, -80 })
	panel:Hide()

	local title = panel:CreateFontString(nil, "OVERLAY")
	K.SetFont(title, 15, "OUTLINE")
	title:SetPoint("TOP", 0, -12)
	Paint(title, K.Colors.accent)
	title:SetText(L["Keybind Mode"])

	local hint = panel:CreateFontString(nil, "OVERLAY")
	K.SetFont(hint, 12, "")
	hint:SetPoint("TOP", title, "BOTTOM", 0, -6)
	hint:SetWidth(430)
	Paint(hint, K.Colors.muted)
	hint:SetText(L["Hover a button, then press a key, a mouse button or the wheel. Escape clears the button."])

	local status = panel:CreateFontString(nil, "OVERLAY")
	K.SetFont(status, 12, "")
	status:SetPoint("TOP", hint, "BOTTOM", 0, -8)
	status:SetWidth(430)
	panel.Status = status

	local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	check:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 16, 18)
	K.SkinCheckBox(check)
	check:SetScript("OnClick", OnCharacterClick)
	local checkText = check:CreateFontString(nil, "OVERLAY")
	K.SetFont(checkText, 12, "")
	checkText:SetPoint("LEFT", check, "RIGHT", 6, 0)
	Paint(checkText, K.Colors.text)
	checkText:SetText(L["This character only"])
	K.ClickableLabel(check, checkText, 6)
	panel.Character = check

	local cancel = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	cancel:SetSize(96, 24)
	cancel:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -16, 14)
	cancel:SetText(_G.CANCEL)
	K.SkinButton(cancel)
	K.SetFont(cancel:GetFontString(), 12, "")
	cancel:SetScript("OnClick", function()
		Cancel()
	end)

	local save = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	save:SetSize(96, 24)
	save:SetPoint("RIGHT", cancel, "LEFT", -6, 0)
	K.SkinButton(save, true)
	K.SetFont(save:GetFontString(), 12, "")
	save:SetScript("OnClick", function()
		Save()
	end)
	panel.Save = save
end

-- A dark wash and the button's key over every button the mode can bind, so the
-- whole layout reads at a glance.
local function GetMarker(button)
	local marker = markers[button]
	if marker then
		return marker
	end
	marker = CreateFrame("Frame", nil, capture)
	marker:SetFrameLevel(20)
	local wash = marker:CreateTexture(nil, "ARTWORK")
	wash:SetAllPoints()
	wash:SetColorTexture(0, 0, 0, 0.45)
	local border = K.CreateBorder(marker)
	local muted = K.Colors.secondary
	K.SetBorderColor(border, muted[1], muted[2], muted[3])
	local key = marker:CreateFontString(nil, "OVERLAY")
	K.SetFont(key, 12, K.FontOutlineStyle())
	key:SetPoint("CENTER")
	Paint(key, K.Colors.text)
	marker.Key = key
	markers[button] = marker
	return marker
end

local function RefreshMarkers()
	for button, marker in pairs(markers) do
		local bindCommand = commands[button]
		if bindCommand then
			local key = GetBindingKey(bindCommand)
			marker.Key:SetText(key and ShortKey(key) or "")
			marker.Key:SetWidth(button:GetWidth())
		end
	end
end

local keys = {}
local function KeysOf(bindCommand)
	for index = #keys, 1, -1 do
		keys[index] = nil
	end
	for index = 1, select("#", GetBindingKey(bindCommand)) do
		keys[index] = (select(index, GetBindingKey(bindCommand)))
	end
	return keys
end

local function ShowTooltip()
	if not command then
		return
	end
	local tooltip = _G.GameTooltip
	tooltip:SetOwner(overlay, "ANCHOR_TOP", 0, 6)
	tooltip:AddLine(CommandName(command), 1, 1, 1)
	local list = KeysOf(command)
	local info = K.Colors.info
	for _, key in ipairs(list) do
		tooltip:AddLine(KeyText(key), info[1], info[2], info[3])
	end
	local muted = K.Colors.muted
	if #list > 0 then
		tooltip:AddLine(L["Press another key to add it. Escape clears this button."], muted[1], muted[2], muted[3], true)
	else
		tooltip:AddLine(L["Not bound. Press a key to bind it."], muted[1], muted[2], muted[3], true)
	end
	tooltip:Show()
end

local short = {}
local function Refresh()
	RefreshMarkers()
	if not command then
		return
	end
	local list = KeysOf(command)
	for index = #short, 1, -1 do
		short[index] = nil
	end
	for index, key in ipairs(list) do
		short[index] = ShortKey(key)
	end
	label:SetText(#short > 0 and concat(short, "\n") or "")
	if overlay:IsShown() then
		ShowTooltip()
	end
end

local function Hover(button)
	if not active then
		return
	end
	command = commands[button]
	if not command then
		return
	end
	overlay:ClearAllPoints()
	overlay:SetAllPoints(button)
	overlay:Show()
	Refresh()
end

local function Changed()
	changes = changes + 1
	UpdateSaveText()
end

local function Bind(keyString)
	if not command then
		return
	end
	local previous = GetBindingAction(keyString)
	if previous == command then
		Status(format(L["%s is already on %s."], KeyText(keyString), CommandName(command)))
		return
	end
	if not SetBinding(keyString, command) then
		Status(format(L["%s could not be bound to %s."], KeyText(keyString), CommandName(command)), K.Colors.warning)
		return
	end
	Changed()
	if previous and previous ~= "" then
		Status(format(L["%s moved to %s from %s."], KeyText(keyString), CommandName(command), CommandName(previous)), K.Colors.warning)
	else
		Status(format(L["%s bound to %s."], KeyText(keyString), CommandName(command)), K.Colors.positive)
	end
	Refresh()
end

local function Clear()
	if not command then
		return
	end
	local list = KeysOf(command)
	if #list == 0 then
		return
	end
	for index = #list, 1, -1 do
		SetBinding(list[index])
	end
	Changed()
	Status(format(L["Keys cleared from %s."], CommandName(command)), K.Colors.warning)
	Refresh()
end

local function Leave()
	active = false
	command = nil
	changes = 0
	overlay:Hide()
	if _G.GameTooltip:GetOwner() == overlay then
		_G.GameTooltip:Hide()
	end
	for _, marker in pairs(markers) do
		marker:Hide()
	end
	panel:Hide()
	capture:EnableKeyboard(false)
	capture:UnregisterEvent("PLAYER_REGEN_DISABLED")
	capture:Hide()
end

-- Write the changes into the set the checkbox asks for.
local function Commit()
	local want = panel.Character:GetChecked() and CHARACTER_SET or ACCOUNT_SET
	if want == ACCOUNT_SET and GetCurrentBindingSet() == CHARACTER_SET then
		-- The game's own way back to account keys: load them, then make them the
		-- saved set. This character's keys and the changes here are dropped.
		LoadBindings(ACCOUNT_SET)
	end
	-- Saving into the character set from account keys starts the character's
	-- own set from what is on now, and leaves the account set untouched.
	SaveBindings(want)
end

function Save()
	Commit()
	Leave()
end

function Cancel()
	if changes > 0 then
		LoadBindings(GetCurrentBindingSet())
	end
	Leave()
end

-- Escape away from a button, or /kk bind again, leaves only when nothing is
-- waiting to be saved, so a stray key cannot throw changes away.
local function TryLeave()
	if changes > 0 then
		Status(L["Save or Cancel to leave."], K.Colors.warning)
	else
		Leave()
	end
end

local function Watch(button, bindCommand)
	commands[button] = bindCommand
	if not hooked[button] then
		hooked[button] = true
		button:HookScript("OnEnter", Hover)
	end
end

local function WatchBar(bar, bindName)
	if bar and bar:IsShown() then
		for index, button in ipairs(bar.buttons) do
			if button:IsShown() then
				Watch(button, bindName .. index)
			end
		end
	end
end

local function WatchButton(button, bindCommand)
	if button and button:IsShown() and button:IsVisible() then
		Watch(button, bindCommand)
	end
end

-- Rebuild which button stands for which binding, so a bar that was resized or
-- turned off since last time is read as it is now.
local function MapButtons()
	for button in pairs(commands) do
		commands[button] = nil
	end
	for _, def in ipairs(Module.BarDefs) do
		if def.bindName then
			WatchBar(Module.bars[def.key], def.bindName)
		end
	end
	for _, def in ipairs(GAME_BARS) do
		WatchBar(Module.bars[def.key], def.bindName)
	end
	WatchButton(_G.KKUI_QuestItemButton, "CLICK KKUI_QuestItemButton:LeftButton")
	-- The game has no bindings for its totem buttons, so a key clicks one by
	-- name, which is also what their hotkey text reads. The slot buttons under
	-- them take no clicks. Only the page on show is offered, and each page keeps
	-- its own keys.
	local totems = Module.bars.TotemBar
	if totems and totems:IsShown() then
		for _, button in ipairs(totems.buttons) do
			local name = button:GetName()
			if name and not name:find("^MultiCastSlotButton") then
				WatchButton(button, "CLICK " .. name .. ":LeftButton")
			end
		end
	end
	-- An aspect button's binding follows its aspect, not its place on the bar,
	-- so it is read from the button's name.
	local aspects = Module.bars.AspectBar
	if aspects and aspects:IsShown() then
		for _, button in ipairs(aspects.buttons) do
			local index = button:IsShown() and button:GetName():match("(%d+)$")
			if index then
				Watch(button, Module.AspectBindingCommand(index))
			end
		end
	end
	for button, marker in pairs(markers) do
		if not commands[button] then
			marker:Hide()
		end
	end
	for button in pairs(commands) do
		local marker = GetMarker(button)
		marker:ClearAllPoints()
		marker:SetAllPoints(button)
		marker:Show()
	end
end

-- Same order the game writes a chord in.
local function Modifiers()
	return (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "") .. (IsMetaKeyDown and IsMetaKeyDown() and "META-" or "")
end

capture:SetScript("OnKeyDown", function(_, key)
	if MODIFIERS[key] then
		return
	end
	if key == "ESCAPE" then
		if command then
			Clear()
		else
			TryLeave()
		end
		return
	end
	if not command then
		return
	end
	Bind(Modifiers() .. key)
end)

capture:SetScript("OnEvent", function()
	-- Bindings cannot be changed in combat. This event comes just before the
	-- lockdown, so what was done so far can still be kept. Going back to account
	-- keys drops the character's own, so that waits for the Save button and the
	-- changes stay with the character.
	if changes > 0 then
		if GetCurrentBindingSet() == CHARACTER_SET then
			SaveBindings(CHARACTER_SET)
		else
			Commit()
		end
		K.Print(L["Keybind mode closed for combat. Your changes were saved."])
	end
	Leave()
end)

overlay:SetScript("OnEnter", ShowTooltip)

overlay:SetScript("OnLeave", function()
	command = nil
	overlay:Hide()
	if _G.GameTooltip:GetOwner() == overlay then
		_G.GameTooltip:Hide()
	end
end)

overlay:SetScript("OnMouseDown", function(_, mouseButton)
	local key = MOUSE_KEYS[mouseButton]
	if not (key and command) then
		return
	end
	Bind(Modifiers() .. key)
end)

-- The wheel can carry a binding too, so it is read from the overlay the same way
-- as the extra mouse buttons.
overlay:EnableMouseWheel(true)
overlay:SetScript("OnMouseWheel", function(_, delta)
	if not command then
		return
	end
	Bind(Modifiers() .. (delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN"))
end)

function Module:ToggleBindMode()
	if active then
		TryLeave()
		return
	end
	if InCombatLockdown() then
		K.Print(L["Keybind mode cannot be used in combat."])
		return
	end
	-- Any bar will do. Bar 1 has its own off switch, and the other bars, the
	-- pet, stance and aspect bars can all still take keys without it.
	if not (C.ActionBar and C.ActionBar.Enable and next(Module.bars)) then
		K.Print(L["The action bars are not enabled."])
		return
	end
	Build()
	active = true
	changes = 0
	capture:Show()
	MapButtons()
	RefreshMarkers()
	panel.Character:SetChecked(GetCurrentBindingSet() == CHARACTER_SET)
	UpdateSaveText()
	Status(L["No changes yet."])
	panel:Show()
	capture:RegisterEvent("PLAYER_REGEN_DISABLED")
	capture:EnableKeyboard(true)
end

_G.SLASH_KKUI_BIND1 = "/kkbind"
_G.SlashCmdList["KKUI_BIND"] = function()
	Module:ToggleBindMode()
end
