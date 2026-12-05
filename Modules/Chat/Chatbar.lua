--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Chatbar.lua
	Purpose:
		A compact row of channel buttons below the chat that open the edit box on
		the right channel with one click. Each button is coloured to its channel.
		Whisper replies to the last whisper. Emote and roll fire directly.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("Chat")

local _G = _G

-- The window on show. Each window has its own edit box in the chat style the
-- UI sets, so opening the first window's box under another tab put two boxes
-- on screen.
local function ShownChatFrame()
	return _G.SELECTED_DOCK_FRAME or _G.ChatFrame1
end

-- Open the shown window's edit box on a given chat type, the way the game's own
-- chat menu does, keeping anything already typed.
local function OpenChat(chatType)
	local edit = ChatFrameUtil.OpenChat(nil, ShownChatFrame())
	if not edit then
		return
	end
	edit:SetChatType(chatType)
	edit:UpdateHeader()
end

-- { r, g, b, label, onClick, chatType }. The colour is the channel's own from
-- ChatTypeInfo, so a channel colour changed in the chat settings reaches the bar.
-- The numbers here are Blizzard's defaults, used until ChatTypeInfo has an entry.
local function BuildButtons()
	return {
		{ 1, 1, 1, "Say", function()
			OpenChat("SAY")
		end, "SAY" },
		{ 1, 0.5, 1, "Wsp", function()
			ChatFrameUtil.ReplyTell(ShownChatFrame())
		end, "WHISPER" },
		{ 0.667, 0.667, 1, "Party", function()
			OpenChat("PARTY")
		end, "PARTY" },
		{ 1, 0.498, 0, "Raid", function()
			OpenChat("RAID")
		end, "RAID" },
		{ 1, 0.498, 0, "Inst", function()
			OpenChat("INSTANCE_CHAT")
		end, "INSTANCE_CHAT" },
		{ 0.251, 1, 0.251, "Guild", function()
			OpenChat("GUILD")
		end, "GUILD" },
		{ 1, 0.502, 0.251, "Emote", function()
			OpenChat("EMOTE")
		end, "EMOTE" },
		{ 1, 1, 0, "Roll", function()
			RandomRoll(1, 100)
		end, "SYSTEM" },
	}
end

-- Read each button's colour from ChatTypeInfo, keeping the default when the
-- client has no entry for that type yet.
local function RefreshColors(buttons)
	local info = _G.ChatTypeInfo
	for _, data in ipairs(buttons) do
		local c = info and data[6] and info[data[6]]
		if c and c.r then
			data[1], data[2], data[3] = c.r, c.g, c.b
		end
	end
end

function Module:CreateChatBar()
	local anchor = _G.ChatFrame1
	if not anchor then
		return
	end

	local panel = Module.IsPanelStyle()
	local bar = CreateFrame("Frame", "KKUI_ChatBar", UIParent)
	bar:SetHeight(20)

	-- Labels start this far in from the bar's left edge. The Panel style needs room
	-- inside its border.
	local inset = 0
	if panel then
		-- A bordered strip as wide as the window panel, 6px under it, the gap
		-- bordered frames keep elsewhere. Anchored to the background region the
		-- panel covers, which Blizzard runs past the frame on the right.
		bar:SetPoint("TOPLEFT", Module.BackdropRegion(anchor), "BOTTOMLEFT", 0, -6)
		K.CreateGradientBackground(bar, Module.PANEL_ALPHA)
		K.CreateBorder(bar)
		inset = 6
	else
		bar:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -12)
		-- The same horizontal gradient the chat window wears, so the channel row reads
		-- as a continuation of the chat skin, dark on the left fading to clear on the
		-- right, with a class-coloured hairline along the top and bottom.
		-- The chat gradient reaches about 4px left of the frame, so the bar gradient is
		-- extended the same amount to sit flush under it.
		local color = K.ClassColor
		local grad = bar:CreateTexture(nil, "BACKGROUND")
		grad:SetPoint("TOPLEFT", bar, "TOPLEFT", -4, 0)
		grad:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
		grad:SetColorTexture(1, 1, 1)
		K.ShadeGradient(grad)
		for _, edge in ipairs({ "TOP", "BOTTOM" }) do
			local line = bar:CreateTexture(nil, "ARTWORK")
			line:SetHeight(1)
			line:SetPoint(edge .. "LEFT", bar, edge .. "LEFT", -4, 0)
			line:SetPoint(edge .. "RIGHT")
			line:SetColorTexture(1, 1, 1)
			K.FadeGradient(line, color.r, color.g, color.b, K.GradientAlpha.line)
		end
	end

	-- Borderless labels sitting on the bar gradient, so the row matches the chat
	-- window rather than looking like a strip of boxed buttons. Hover lifts a soft
	-- channel-coloured wash behind the label instead of a border.
	-- Labels are left-anchored and the first one sits at the row's left edge, so in
	-- the Gradient style they line up flush with the chat text above. The button is just wide enough
	-- for its label plus a little breathing room for the hover wash.
	local PADDING = 8
	local GAP = 6
	local buttons = BuildButtons()
	RefreshColors(buttons)
	-- The labels hang off this row. In the Gradient style it is the bar itself, so
	-- they stay flush left under the chat text. The Panel style centres a row of
	-- their width in the bordered bar.
	local row = bar
	if panel then
		row = CreateFrame("Frame", nil, bar)
		row:SetHeight(20)
		row:SetPoint("CENTER", bar, "CENTER", 0, 0)
	end
	local x = 0
	for _, data in ipairs(buttons) do
		local button = CreateFrame("Button", nil, bar)
		button:SetHeight(20)

		local text = button:CreateFontString(nil, "OVERLAY")
		K.SetFont(text, 11, K.FontOutlineStyle())
		text:SetPoint("LEFT")
		text:SetText(data[4])
		text:SetTextColor(data[1], data[2], data[3])

		-- Highlight hugs the label itself, not the button, so it stays centred on the
		-- text even though the label is left-anchored for the flush alignment.
		local hover = button:CreateTexture(nil, "ARTWORK")
		hover:SetPoint("LEFT", text, "LEFT", -4, 0)
		hover:SetPoint("RIGHT", text, "RIGHT", 4, 0)
		hover:SetPoint("TOP", button, "TOP")
		hover:SetPoint("BOTTOM", button, "BOTTOM")
		hover:SetColorTexture(data[1], data[2], data[3], 0.2)
		hover:Hide()

		local width = math.ceil(text:GetStringWidth()) + PADDING
		button:SetWidth(width)
		button:SetPoint("LEFT", row, "LEFT", x, 0)
		x = x + width + GAP

		button:SetScript("OnClick", data[5])
		button:SetScript("OnEnter", function()
			hover:Show()
			text:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])
		end)
		button:SetScript("OnLeave", function()
			hover:Hide()
			text:SetTextColor(data[1], data[2], data[3])
		end)
		data.text, data.hover = text, hover
	end

	-- The client fills and changes channel colours through UPDATE_CHAT_COLOR, at
	-- login and whenever a colour is picked in the chat settings.
	bar:RegisterEvent("UPDATE_CHAT_COLOR")
	bar:SetScript("OnEvent", function()
		RefreshColors(buttons)
		for _, data in ipairs(buttons) do
			data.text:SetTextColor(data[1], data[2], data[3])
			data.hover:SetColorTexture(data[1], data[2], data[3], 0.2)
		end
	end)

	-- x ends one GAP past the last button, and each button runs PADDING past its
	-- label, so the labels span x - GAP - PADDING. The Gradient bar keeps the
	-- trailing PADDING as before. The Panel row is the labels alone, so it centres
	-- on the text, and the bar needs an inset of room on each side of it.
	local needed
	if panel then
		local labels = math.max(1, x - GAP - PADDING)
		row:SetWidth(labels)
		needed = labels + inset * 2
	else
		needed = math.max(1, x - GAP)
	end
	bar:SetWidth(needed)
	if panel then
		-- Follow the panel's width, but never narrower than the labels, so a slim
		-- chat window cannot push them out past the border. A watcher frame over the
		-- region sees its size change, the bar's own anchors cannot hold a minimum.
		local region = Module.BackdropRegion(anchor)
		local function Fit(width)
			if width and width > 0 then
				bar:SetWidth(math.max(needed, width))
			end
		end
		local watcher = CreateFrame("Frame", nil, bar)
		watcher:SetAllPoints(region)
		watcher:EnableMouse(false)
		watcher:SetScript("OnSizeChanged", function(_, width)
			Fit(width)
		end)
		-- The chat is already laid out by now, so take its width straight away
		-- rather than wait for the first change.
		Fit(region:GetWidth())
	end
	return bar
end
