--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Reminder.lua
	Purpose:
		While a chat window is scrolled up, a small button at its bottom counts the
		lines that came in since. A click goes down to them. It is not shown for
		scrolling alone, only once there is something new to see.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Chat")

local ceil = math.ceil
local format = string.format
local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local GameTooltip_Hide = GameTooltip_Hide
local hooksecurefunc = hooksecurefunc

-- Kept here and not on the chat windows, which are Blizzard's.
local buttons = {} -- chat window -> its button, made with the first new line
local waiting = {} -- chat window -> lines since it was scrolled up

local function CreateReminder(frame)
	local button = CreateFrame("Button", nil, frame)
	button:SetHeight(20)
	button:SetPoint("BOTTOM", frame, "BOTTOM", 0, 4)
	button:SetFrameLevel(frame:GetFrameLevel() + 10)
	button.Text = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(button.Text, 12, K.FontOutlineStyle())
	button.Text:SetPoint("CENTER")
	button:SetFontString(button.Text)
	K.SkinButton(button, true)
	button:SetScript("OnClick", function()
		frame:ScrollToBottom()
	end)
	button:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(L["Scroll to newest"], 1, 1, 1)
		GameTooltip:Show()
	end)
	button:HookScript("OnLeave", GameTooltip_Hide)
	K.IgnoreGamepadNav(button)
	button:Hide()
	buttons[frame] = button
	return button
end

-- Runs after the window has drawn itself again, for a new line and a scroll alike.
local function Update(frame)
	local count = waiting[frame]
	if count and (not C.Chat.ScrollReminder or frame:AtBottom()) then
		waiting[frame], count = nil, nil
	end
	local button = buttons[frame]
	if not count then
		if button and button:IsShown() then
			button:Hide()
		end
		return
	end
	button = button or CreateReminder(frame)
	if button.count ~= count then
		button.count = count
		button.Text:SetText(format(L["New messages: %d"], count))
		button:SetWidth(ceil(button.Text:GetStringWidth() or 0) + 20)
	end
	button:Show()
end

local function CountLine(frame)
	if C.Chat.ScrollReminder and not frame:AtBottom() then
		waiting[frame] = (waiting[frame] or 0) + 1
	end
end

local watched = {}

function Module:WatchScrolling(frame)
	if watched[frame] or not (frame.AddOnDisplayRefreshedCallback and frame.AtBottom) then
		return
	end
	watched[frame] = true
	hooksecurefunc(frame, "AddMessage", CountLine)
	-- Blizzard's own list of callbacks, so nothing of the window is replaced.
	frame:AddOnDisplayRefreshedCallback(Update)
end

-- For the option: a button on screen goes when it is turned off.
function Module:UpdateScrollReminder()
	for frame in pairs(watched) do
		Update(frame)
	end
end
