-- The popup skin (Modules/Skins/Popups.lua). Popup buttons lead to protected
-- actions, so the frames here record every key, script, move and show that is
-- done to them, and the skin may do none of it.

local G = getfenv(0)
local env = sandbox.env
sandbox:loadCore()
sandbox:setupConfig()
local K, C = env.KkthnxUI[1], env.KkthnxUI[2]
check(C.Skins.Popups == true, "the skin is on by default")

local waiting = {}
K.OnAddOnLoaded = function(addon, fn)
	waiting[addon] = waiting[addon] or {}
	waiting[addon][#waiting[addon] + 1] = fn
end

-- ---------------------------------------------------------------------------
-- Blizzard's frames, watched
-- ---------------------------------------------------------------------------

local theirs, before, touched = {}, {}, {}
local BANNED = {
	"SetScript", "HookScript", "Show", "Hide", "SetShown", "SetPoint", "SetAllPoints", "ClearAllPoints",
	"SetSize", "SetWidth", "SetHeight", "SetScale", "SetParent", "SetFrameLevel", "SetFrameStrata",
	"SetNormalTexture", "SetPushedTexture", "SetHighlightTexture", "SetDisabledTexture",
	"SetText", "SetEnabled", "Enable", "Disable", "EnableMouse", "SetAttribute", "SetHitRectInsets",
}

local function Watch(object, label)
	for _, method in ipairs(BANNED) do
		rawset(object, method, function()
			touched[#touched + 1] = label .. ":" .. method
		end)
	end
	theirs[object] = label
	return object
end

local function Region(parent, key)
	parent[key] = Watch(parent:CreateTexture(), key)
	return parent[key]
end

local function Frame(kind, name, parent, key)
	local frame = Watch(sandbox.newFrame(sandbox, kind, name, parent), name or key)
	if key then
		parent[key] = frame
	end
	return frame
end

local STATES = { "Normal", "Pushed", "Disabled", "Highlight" }
local function Button(name, parent, key, pieces)
	local button = Frame("Button", name, parent, key)
	for _, state in ipairs(STATES) do
		local texture = Watch(button:CreateTexture(), state)
		rawset(button, state .. "Art", texture)
		rawset(button, "Get" .. state .. "Texture", function()
			return texture
		end)
	end
	for _, piece in ipairs({ "Left", "Middle", "Right" }) do
		if pieces then
			Region(button, piece)
		else
			button[piece] = false
		end
	end
	return button
end

local function Dialog(index)
	local name = "StaticPopup" .. index
	local dialog = Frame("Frame", name, env.UIParent)
	local bg = Frame("Frame", nil, dialog, "BG")
	Region(bg, "Top")
	Region(bg, "Bottom")
	Button(name .. "CloseButton", dialog, "CloseButton")
	for _, key in ipairs({ "ProgressBarBorder", "ProgressBarFill", "AlertIcon" }) do
		Region(dialog, key)
	end
	local container = Frame("Frame", nil, dialog, "ButtonContainer")
	for button = 1, 4 do
		Button(name .. "Button" .. button, container, "Button" .. button)
	end
	Button(name .. "ExtraButton", dialog, "ExtraButton")
	local edit = Frame("EditBox", name .. "EditBox", dialog, "EditBox")
	Frame("Frame", nil, edit, "NineSlice")
	local money = Frame("Frame", name .. "MoneyInputFrame", dialog, "MoneyInputFrame")
	for key, suffix in pairs({ gold = "Gold", silver = "Silver", copper = "Copper" }) do
		local box = Frame("EditBox", name .. "MoneyInputFrame" .. suffix, money, key)
		Region(box, "left")
		Region(box, "right")
		Region(box, "texture")
		env[box:GetName() .. "Middle"] = Watch(box:CreateTexture(), "middle")
	end
	local item = Frame("Frame", nil, dialog, "ItemFrame")
	Region(item, "NameFrame")
	Button(nil, item, "Item")
	return dialog
end

local dialogs = {}
for index = 1, 4 do
	dialogs[index] = Dialog(index)
end
local ready = Frame("Frame", "ReadyCheckListenerFrame", env.UIParent)
Region(ready, "Bg")
Frame("Frame", nil, ready, "NineSlice")
Button("ReadyCheckFrameYesButton", ready, "YesButton", true)
Button("ReadyCheckFrameNoButton", ready, "NoButton", true)
local role = Frame("Frame", "RolePollPopup", env.UIParent)
Frame("Frame", nil, role, "Border")
Button("RolePollPopupCloseButton", role, "CloseButton")
Button("RolePollPopupAcceptButton", role, "acceptButton", true)
local invite = Frame("Frame", "LFGInvitePopup", env.UIParent)
Frame("Frame", nil, invite, "Border")
Button("LFGInvitePopupAcceptButton", invite, nil, true)
Button("LFGInvitePopupDeclineButton", invite, nil, true)

for object in pairs(theirs) do
	local keys = {}
	for key, value in pairs(object) do
		keys[key] = value
	end
	before[object] = keys
end

-- The first thing the skin left on one of their frames, or nil.
-- The fake keeps an alpha in __alpha, which the game keeps out of the table.
local function Written()
	for object, keys in pairs(before) do
		for key, value in pairs(object) do
			if key ~= "__alpha" and keys[key] ~= value then
				return tostring(theirs[object]) .. "." .. tostring(key)
			end
		end
		for script in pairs(object.__scripts) do
			return tostring(theirs[object]) .. " script " .. script
		end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- What the skin makes, by the frame it hangs on
-- ---------------------------------------------------------------------------

local borders, panels = {}, {}
local realBorder = K.CreateBorder
K.CreateBorder = function(frame, layer, sub, keepOff, ...)
	borders[#borders + 1] = { frame = frame, layer = layer, keepOff = keepOff }
	return realBorder(frame, layer, sub, keepOff, ...)
end
local realPanel = K.CreateGradientBackground
K.CreateGradientBackground = function(frame, ...)
	local bg = realPanel(frame, ...)
	local panel = { frame = frame }
	panels[#panels + 1] = panel
	rawset(bg, "SetDrawLayer", function(_, layer, sub)
		panel.layer, panel.sub = layer, sub
	end)
	return bg
end
local sharesLevel = {}
env.CreateFrame = (function(real)
	return function(...)
		local frame = real(...)
		rawset(frame, "SetUsingParentLevel", function(self, on)
			sharesLevel[self] = on
		end)
		return frame
	end
end)(env.CreateFrame)

local function Count(list, parent, layer)
	local count = 0
	for _, entry in ipairs(list) do
		local on = entry.frame == parent or entry.frame:GetParent() == parent
		if on and (layer == nil or entry.layer == layer) then
			count = count + 1
		end
	end
	return count
end

sandbox:load("Modules/Skins/Popups.lua")
local Module = sandbox:module("Popups")

-- ---------------------------------------------------------------------------
-- Off
-- ---------------------------------------------------------------------------

C.Skins.Popups = false
Module:OnEnable()
check(#borders == 0 and #panels == 0 and next(waiting) == nil, "switched off, nothing is styled or waited for")
check(dialogs[1].BG.Top:GetAlpha() == 1, "and Blizzard's art stays")

-- ---------------------------------------------------------------------------
-- On
-- ---------------------------------------------------------------------------

-- A forbidden dialog throws on anything but IsForbidden.
local locked = dialogs[4]
locked.IsForbidden = function()
	return true
end
before[locked].IsForbidden = locked.IsForbidden
locked.BG.SetAlpha = function()
	error("forbidden")
end
before[locked.BG].SetAlpha = locked.BG.SetAlpha

env.QuestTimerFrame = false
C.Skins.Popups = true
Module:OnEnable()
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
check(#touched == 0, "nothing of Blizzard's is moved, sized, shown, hooked or replaced: " .. tostring(touched[1]))
check(Written() == nil, "no key is written on a dialog or a button: " .. tostring(Written()))

local dialog = dialogs[1]
check(dialog.BG.Top:GetAlpha() == 0 and dialog.BG.Bottom:GetAlpha() == 0, "the dialog's art is faded")
check(Count(panels, dialog) == 0 and Count(panels, dialog.BG) == 1, "the panel is on the background frame, out of the dialog's own layout")
for _, frame in ipairs(sandbox.frames) do
	if not theirs[frame] and frame:GetParent() == dialog then
		check(false, "nothing of ours sits on the dialog itself, which would grow it")
	end
end
check(panels[1].layer == "BACKGROUND" and panels[1].sub == -8, "the panel is under the progress bar")
check(sharesLevel[panels[1].frame] == true, "and under the dialog's text")
for _, button in ipairs({ dialog.ButtonContainer.Button1, dialog.ButtonContainer.Button4, dialog.ExtraButton }) do
	check(button.NormalArt:GetAlpha() == 0 and button.HighlightArt:GetAlpha() == 0, "a button's own art is faded")
	check(Count(borders, button) == 2 and Count(borders, button, "HIGHLIGHT") == 1, "a button has a border and a hover glow the game draws")
end
for _, entry in ipairs(borders) do
	check(not theirs[entry.frame] or entry.keepOff == true, "a border on a Blizzard frame keeps off its table")
end
check(dialog.CloseButton.NormalArt:GetAlpha() == 1, "the close button keeps the art that says close or minimize")
check(dialog.EditBox.NineSlice:GetAlpha() == 0 and Count(borders, dialog.EditBox) == 1, "the text box is ours")
local gold = dialog.MoneyInputFrame.gold
check(gold.left:GetAlpha() == 0 and env.StaticPopup1MoneyInputFrameGoldMiddle:GetAlpha() == 0, "the gold box loses its art")
check(gold.texture:GetAlpha() == 1, "and keeps its coin, which the money skin changes")
check(dialog.ItemFrame.NameFrame:GetAlpha() == 0, "the strip behind an item's name is faded")
check(dialog.ProgressBarBorder:GetAlpha() == 1 and dialog.AlertIcon:GetAlpha() == 1, "the progress bar and alert icon stay")
check(Count(panels, dialogs[2].BG) == 1 and Count(panels, dialogs[3].BG) == 1, "the other dialogs too")
check(Count(panels, locked.BG) == 0 and locked.BG.Top:GetAlpha() == 1, "a forbidden dialog is left alone")

check(ready.Bg:GetAlpha() == 0 and ready.NineSlice:GetAlpha() == 0 and Count(panels, ready) == 1, "the ready check")
check(ready.YesButton.Left:GetAlpha() == 0 and Count(borders, ready.NoButton) == 2, "and its buttons")
check(role.Border:GetAlpha() == 0 and Count(panels, role) == 1 and Count(borders, role.acceptButton) == 2, "the role check")
check(role.CloseButton.NormalArt:GetAlpha() == 0 and Count(borders, role.CloseButton) == 1, "and its close button")
check(invite.Border:GetAlpha() == 0 and Count(borders, env.LFGInvitePopupDeclineButton) == 2, "the invite that asks for a role")

-- ---------------------------------------------------------------------------
-- Used again
-- ---------------------------------------------------------------------------

-- What Blizzard does on the next show: other buttons, a text box, new states.
local made = #borders
local function Reuse(buttons, edit)
	for index = 1, 4 do
		local button = dialog.ButtonContainer["Button" .. index]
		button.__shown = index <= buttons
		button.__w = 120 + index
	end
	dialog.EditBox.__shown = edit
	dialog.ItemFrame.__shown = not edit
	dialog.ProgressBarBorder.__shown = edit
end
for _, case in ipairs({ { 1, false }, { 4, true }, { 2, false } }) do
	Reuse(case[1], case[2])
	for index = 1, 4 do
		local button = dialog.ButtonContainer["Button" .. index]
		check(button.NormalArt:GetAlpha() == 0 and Count(borders, button) == 2, "button " .. index .. " is styled whether it was shown or not")
	end
	check(Count(borders, dialog.EditBox) == 1 and dialog.BG.Top:GetAlpha() == 0, "the text box and the panel stay styled")
end
-- Our art is a child of the part it dresses, so it comes and goes with it.
for _, entry in ipairs(borders) do
	check(theirs[entry.frame] or theirs[entry.frame:GetParent()], "all of our art hangs on the part it belongs to")
end
Module:OnEnable()
check(#borders == made, "a second pass adds nothing")

-- ---------------------------------------------------------------------------
-- A window that loads later
-- ---------------------------------------------------------------------------

check(waiting.Blizzard_QuestTimer ~= nil and waiting.Blizzard_FrameXML == nil, "only the missing window is waited for")
local timer = Frame("Frame", "QuestTimerFrame", env.UIParent)
Frame("Frame", nil, timer, "Border")
local header = Frame("Frame", nil, timer, "Header")
for _, key in ipairs({ "LeftBG", "CenterBG", "RightBG" }) do
	Region(header, key)
end
for _, fn in ipairs(waiting.Blizzard_QuestTimer) do
	fn()
end
check(timer.Border:GetAlpha() == 0 and header.CenterBG:GetAlpha() == 0 and Count(panels, timer) == 1, "the quest timers are styled once they load")
check(#touched == 0 and rawget(timer, "KKUI_Border") == nil, "with nothing left on them")
check(#sandbox.errors == 0, "no errors")

-- ---------------------------------------------------------------------------
-- The names, in Blizzard's code
-- ---------------------------------------------------------------------------

local root = G.os.getenv("KKUI_BLIZZARD_CODE") or "../../../BlizzardInterfaceCode/Interface/AddOns"
local function Has(path, texts)
	local file = G.io.open(root .. path, "rb")
	if not file then
		return
	end
	local code = file:read("*a")
	file:close()
	for _, text in ipairs(texts) do
		check(code:find(text, 1, true) ~= nil, path .. " still has " .. text)
	end
end
Has("/Blizzard_StaticPopup_Game/GameDialog.xml", {
	'name="StaticPopup4"', 'parentKey="BG" useParentLevel="true"', 'parentKey="Bottom"', 'parentKey="Top"', 'parentKey="ButtonContainer"',
	'parentKey="Button1"', 'parentKey="Button4"', 'parentKey="ExtraButton"', 'parentKey="EditBox"', 'parentKey="MoneyInputFrame"',
	'parentKey="ItemFrame"', 'parentKey="NameFrame"',
})
Has("/Blizzard_FrameXML/Mainline/ReadyCheck.xml", { 'name="ReadyCheckListenerFrame"', 'parentKey="Bg"', 'parentKey="NineSlice"', 'parentKey="YesButton"', 'parentKey="NoButton"' })
Has("/Blizzard_FrameXML/Mainline/RolePoll.xml", { 'name="RolePollPopup"', 'parentKey="Border"', 'parentKey="CloseButton"', 'parentKey="acceptButton"' })
Has("/Blizzard_LFGUtil/Shared/LFGInvitePopup.xml", { 'name="LFGInvitePopup"', 'parentKey="Border"', 'name="$parentAcceptButton"', 'name="$parentDeclineButton"' })
Has("/Blizzard_QuestTimer/Mainline/Blizzard_QuestTimer.xml", { 'name="QuestTimerFrame"', 'parentKey="Border"', 'parentKey="Header"' })
Has("/Blizzard_SharedXML/Shared/Dialog/DialogTemplates.xml", { 'parentKey="LeftBG"', 'parentKey="CenterBG"', 'parentKey="RightBG"' })
Has("/Blizzard_MoneyFrame/Mainline/MoneyInputFrame.xml", { 'parentKey="left"', 'parentKey="right"', 'name="$parentMiddle"', 'parentKey="gold"', 'parentKey="silver"', 'parentKey="copper"' })
