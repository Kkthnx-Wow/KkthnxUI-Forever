--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Chatbar.lua
	Purpose:
		A row of channel buttons below the chat, each in its channel's color. A
		click opens the edit box on that channel. Whisper replies to the last
		whisper and Roll rolls right away.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local Module = K:GetModule("Chat")

local _G = _G
local GameTooltip = GameTooltip

-- The window on show. Each window has its own edit box, so opening the first
-- window's box under another tab puts two boxes on screen.
local function ShownChatFrame()
	return _G.SELECTED_DOCK_FRAME or _G.ChatFrame1
end

-- The way the game's own chat menu does it. Text already typed is kept.
local function OpenChat(chatType)
	local edit = ChatFrameUtil.OpenChat(nil, ShownChatFrame())
	if not edit then
		return
	end
	edit:SetChatType(chatType)
	edit:UpdateHeader()
end

-- { r, g, b, label, onClick, chatType, tooltip }. The numbers are Blizzard's
-- defaults, used until ChatTypeInfo has an entry. After that a color changed in
-- the chat settings reaches the bar.
local function BuildButtons()
	return {
		{
			1,
			1,
			1,
			L["Say"],
			function()
				OpenChat("SAY")
			end,
			"SAY",
		},
		{
			1,
			0.5,
			1,
			L["Wsp"],
			function()
				ChatFrameUtil.ReplyTell(ShownChatFrame())
			end,
			"WHISPER",
			L["Reply to your last whisper."],
		},
		{
			0.667,
			0.667,
			1,
			L["Party"],
			function()
				OpenChat("PARTY")
			end,
			"PARTY",
		},
		{
			1,
			0.498,
			0,
			L["Raid"],
			function()
				OpenChat("RAID")
			end,
			"RAID",
		},
		{
			1,
			0.498,
			0,
			L["Inst"],
			function()
				OpenChat("INSTANCE_CHAT")
			end,
			"INSTANCE_CHAT",
			L["Instance chat, for groups the game put together."],
		},
		{
			0.251,
			1,
			0.251,
			L["Guild"],
			function()
				OpenChat("GUILD")
			end,
			"GUILD",
		},
		{
			1,
			0.502,
			0.251,
			L["Emote"],
			function()
				OpenChat("EMOTE")
			end,
			"EMOTE",
		},
		{
			1,
			1,
			0,
			L["Roll"],
			function()
				RandomRoll(1, 100)
			end,
			"SYSTEM",
			L["Rolls 1 to 100 right away."],
		},
	}
end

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

	-- Room for the labels inside the Panel style's border.
	local inset = 0
	if panel then
		-- As wide as the window panel and 6px under it. Anchored to the
		-- background region the panel covers, which Blizzard runs past the frame
		-- on the right.
		bar:SetPoint("TOPLEFT", Module.BackdropRegion(anchor), "BOTTOMLEFT", 0, -6)
		K.CreateGradientBackground(bar, Module.PANEL_ALPHA)
		K.CreateBorder(bar)
		inset = 6
	else
		bar:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -12)
		-- The chat window's horizontal gradient. It reaches about 4px left of the
		-- frame, so this one does too and sits flush under it.
		local color = K.ClassColor
		local grad = bar:CreateTexture(nil, "BACKGROUND")
		grad:SetPoint("TOPLEFT", bar, "TOPLEFT", -4, 0)
		grad:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
		grad:SetColorTexture(1, 1, 1)
		K.ShadeGradient(grad)
		for _, edge in ipairs({ "TOP", "BOTTOM" }) do
			local line = bar:CreateTexture(nil, "ARTWORK")
			line:SetHeight(Module.HAIRLINE)
			line:SetPoint(edge .. "LEFT", bar, edge .. "LEFT", -4, 0)
			line:SetPoint(edge .. "RIGHT")
			line:SetColorTexture(1, 1, 1)
			K.FadeGradient(line, color.r, color.g, color.b, K.GradientAlpha.line)
		end
	end

	-- Borderless labels, left-anchored, so in the Gradient style the first one
	-- lines up with the chat text above. Hover shows a wash in the channel's
	-- color.
	local PADDING = 8
	local GAP = 6
	local buttons = BuildButtons()
	RefreshColors(buttons)
	-- The labels hang off this row. In the Gradient style it is the bar itself.
	-- The Panel style centers a row of their width in the bordered bar.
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

		-- Anchored to the label, not the button, so it stays centered on the
		-- text.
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
			-- Only where the label alone leaves out what the click does.
			if data[7] then
				GameTooltip:SetOwner(button, "ANCHOR_TOPLEFT")
				GameTooltip:SetText(data[7], 1, 1, 1)
				GameTooltip:Show()
			end
		end)
		button:SetScript("OnLeave", function()
			hover:Hide()
			text:SetTextColor(data[1], data[2], data[3])
			GameTooltip:Hide()
		end)
		data.text, data.hover = text, hover
	end

	-- Fires at login and whenever a color is picked in the chat settings.
	bar:RegisterEvent("UPDATE_CHAT_COLOR")
	bar:SetScript("OnEvent", function()
		RefreshColors(buttons)
		for _, data in ipairs(buttons) do
			data.text:SetTextColor(data[1], data[2], data[3])
			data.hover:SetColorTexture(data[1], data[2], data[3], 0.2)
		end
	end)

	-- x ends one GAP past the last button and each button runs PADDING past its
	-- label, so the labels span x - GAP - PADDING. The Gradient bar keeps the
	-- trailing PADDING. The Panel row is the labels alone, so they sit centered.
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
		-- Follow the panel's width, but never narrower than the labels, or a slim
		-- chat window pushes them out past the border. Anchors cannot hold a
		-- minimum, so a watcher frame over the region reports size changes.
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
		-- The chat is already laid out, so there is no first change to wait for.
		Fit(region:GetWidth())
	end
	return bar
end
