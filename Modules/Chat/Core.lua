--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Core.lua
	Purpose:
		Skin the chat: a bordered edit box, clean tabs, our font, mouse wheel
		scrolling, shortened channel prefixes, and a copy button. Applies to every
		chat window, including ones created after login.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("Chat")

local _G = _G
local ipairs = ipairs
local pairs = pairs
local type = type
local tonumber = tonumber
local setmetatable = setmetatable
local hooksecurefunc = hooksecurefunc
local math_ceil = math.ceil
local gsub = string.gsub
local strfind = string.find
local strmatch = string.match
local strlower = string.lower
local strupper = string.upper
local concat = table.concat
local IsSecret = K.IsSecret
local GetCVar = GetCVar
local GetCVarBool = GetCVarBool
local GetCVarDefault = GetCVarDefault
local GetChatWindowChannels = GetChatWindowChannels
local SetCVar = SetCVar

-- The chat timestamp format this module writes to the showTimestamps setting.
local TIMESTAMP_FORMAT = "%H:%M "

local NUM_FRAMES = Constants.ChatFrameConstants.MaxChatWindows

-- The frame the chat window is pinned to. Edit Mode saves the chat anchor by
-- frame name and re-applies it on EDIT_MODE_LAYOUTS_UPDATED, which arrives before
-- PLAYER_LOGIN. Created here at file load so that lookup always finds it. Made
-- in OnEnable it did not exist yet and the client logged "Couldn't find region
-- named KKUI_ChatHolder" on every login. Sized and placed in OnEnable.
local ChatHolder = CreateFrame("Frame", "KKUI_ChatHolder", UIParent)
ChatHolder:SetSize(1, 1)
ChatHolder:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 6, 6)

-- ---------------------------------------------------------------------------
-- Gradient backdrop
-- ---------------------------------------------------------------------------
-- A soft horizontal fade behind the chat (dark at the left, transparent to the
-- right) with a class-coloured accent line along the top and bottom that fades
-- the same way. Kept on the BACKGROUND layer of a low frame so the messages
-- always draw over it.


local function CreateGradient(frame)
	if frame.KKUI_Gradient then
		return frame.KKUI_Gradient
	end
	local color = K.ClassColor

	-- Anchor to the frame's own background region, not the frame. On the Combat Log
	-- the frame's top is pushed down by the quick-filter bar, but Blizzard sizes the
	-- background region to still cover that bar (its top point carries the quick
	-- button height). Tracking that region keeps our gradient covering the full chat
	-- on every tab, so the Combat Log shows no light gap up top. Falls back
	-- to the frame on any window without a background region.
	local region = frame.Background or _G[frame:GetName() .. "Background"] or frame
	local holder = CreateFrame("Frame", nil, frame)
	holder:SetFrameLevel(0)
	holder:SetPoint("TOPLEFT", region, "TOPLEFT", -2, 3)
	holder:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", 2, -3)

	local bg = holder:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 1, 1)
	K.ShadeGradient(bg, C.Chat.BackdropAlpha)
	holder.Shade = bg

	local top = holder:CreateTexture(nil, "ARTWORK")
	top:SetHeight(1)
	top:SetPoint("TOPLEFT")
	top:SetPoint("TOPRIGHT")
	top:SetColorTexture(1, 1, 1)
	K.FadeGradient(top, color.r, color.g, color.b, K.GradientAlpha.line)

	local bottom = holder:CreateTexture(nil, "ARTWORK")
	bottom:SetHeight(1)
	bottom:SetPoint("BOTTOMLEFT")
	bottom:SetPoint("BOTTOMRIGHT")
	bottom:SetColorTexture(1, 1, 1)
	K.FadeGradient(bottom, color.r, color.g, color.b, K.GradientAlpha.line)

	frame.KKUI_Gradient = holder
	return holder
end

-- ---------------------------------------------------------------------------
-- Panel backdrop
-- ---------------------------------------------------------------------------
-- The Panel chat style. The window, edit box, side buttons and channel bar wear
-- the same gradient fill and border as the rest of the UI instead of the fade.
-- The window panel covers the frame's own background region, as the fade does,
-- and sits on a frame below the chat so the messages draw over it.

local function IsPanelStyle()
	return C.Chat.Style == "Panel"
end
Module.IsPanelStyle = IsPanelStyle

-- Fill alpha for the small panels (edit box, side buttons, channel bar), the
-- same one the social button uses.
Module.PANEL_ALPHA = 0.85

-- The region the window backdrop covers. The edit box, side strip and channel
-- bar line up against it in the Panel style.
local function BackdropRegion(frame)
	return frame.Background or _G[frame:GetName() .. "Background"] or frame
end
Module.BackdropRegion = BackdropRegion

local function CreatePanel(frame)
	if frame.KKUI_Panel then
		return frame.KKUI_Panel
	end
	local region = BackdropRegion(frame)
	local holder = CreateFrame("Frame", nil, frame)
	holder:SetFrameLevel(0)
	holder:SetAllPoints(region)
	K.CreateGradientBackground(holder, C.Chat.BackdropAlpha)
	K.CreateBorder(holder)
	frame.KKUI_Panel = holder
	return holder
end

-- Edit box borders, kept here rather than written onto the Blizzard edit box.
local editBorders = setmetatable({}, { __mode = "k" })

-- ---------------------------------------------------------------------------
-- Font
-- ---------------------------------------------------------------------------

local function ApplyFont(frame)
	local db = C.Chat
	local font = K.GetFont(db.Font)
	local flag = db.FontOutline and "OUTLINE" or ""
	frame:SetFont(font, db.FontSize, flag)
	frame:SetShadowColor(0, 0, 0, 1)
	frame:SetShadowOffset(1, -1)
end

-- ---------------------------------------------------------------------------
-- Edit box
-- ---------------------------------------------------------------------------

-- Tint the edit box hairlines to the channel you are typing in (whisper pink, say
-- white, guild green, and so on), read from Blizzard's own ChatTypeInfo, the same
-- way the chat frame carries a class-coloured line. In 12.x the header refreshes
-- through the edit box mixin method UpdateHeader, not the old global, so we read
-- the type and channel off the box the same way it does, GetChatType and, for a
-- numbered channel, its per-channel colour. Falls back to the class colour.
local function ColorEditBox(editBox)
	local lines = editBox.KKUI_Lines
	local border = editBorders[editBox]
	if not lines and not border then
		return
	end

	local chatType = editBox.GetChatType and editBox:GetChatType() or editBox:GetAttribute("chatType")
	local info = chatType and ChatTypeInfo[chatType]
	if chatType == "CHANNEL" then
		local target = editBox.GetChannelTarget and editBox:GetChannelTarget()
		local localID = target and GetChannelName(target)
		if localID and localID > 0 then
			info = ChatTypeInfo["CHANNEL" .. localID] or info
		end
	end

	local color = info or K.ClassColor
	if border then
		-- The Panel style tints its border to the channel instead.
		K.SetBorderColor(border, color.r, color.g, color.b, 1)
		return
	end
	for _, line in ipairs(lines) do
		K.FadeGradient(line, color.r, color.g, color.b, K.GradientAlpha.line)
	end
end

-- ---------------------------------------------------------------------------
-- Characters left
-- ---------------------------------------------------------------------------
-- A count of what is left to type, on the right of the box, that warms from
-- quiet grey through gold to red as the message nears the limit. The limit is
-- the box's own visible byte limit (255 for chat), which counts what you see:
-- an item link costs its name, not its hidden link code, and an accented letter
-- costs the two or three bytes it takes. So the count strips those codes and
-- counts bytes, the same way the box itself does.

local COUNTER_ROOM = 30 -- right inset kept clear of typed text for the count
local WARN_AT = 60 -- the count starts warming up from here

-- Visible bytes in the box. Colour codes, links and texture tags take no room.
local function VisibleBytes(text)
	text = gsub(text, "|c%x%x%x%x%x%x%x%x", "")
	-- Named colours, such as the |cnIQ4: quality token newer clients write.
	text = gsub(text, "|cn[^:]+:", "")
	text = gsub(text, "|r", "")
	text = gsub(text, "|H.-|h", "")
	text = gsub(text, "|h", "")
	text = gsub(text, "|T.-|t", "")
	text = gsub(text, "|A.-|a", "")
	text = gsub(text, "||", "|")
	return #text
end

local function UpdateCounter(editBox)
	local counter = editBox.KKUI_Counter
	if not counter then
		return
	end
	local text = editBox:GetText()
	if not text or text == "" then
		counter:Hide()
		return
	end
	local limit = editBox.GetVisibleTextByteLimit and editBox:GetVisibleTextByteLimit() or 0
	if not limit or limit <= 0 then
		limit = 255
	end
	local left = limit - VisibleBytes(text)
	if left < 0 then
		left = 0
	end
	counter:SetText(left)
	if left > WARN_AT then
		local c = K.Colors.muted
		counter:SetTextColor(c[1], c[2], c[3])
	else
		-- Gold at the warning point, full red at the limit.
		local t = 1 - left / WARN_AT
		local a, b = K.Colors.highlight, K.Colors.negative
		counter:SetTextColor(a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t)
	end
	counter:Show()
end

-- Blizzard sets the right inset on every header refresh, so widen it after.
local function KeepCounterRoom(editBox)
	if not editBox.KKUI_Counter then
		return
	end
	local left, right, top, bottom = editBox:GetTextInsets()
	if left and right and right < COUNTER_ROOM then
		editBox:SetTextInsets(left, COUNTER_ROOM, top or 0, bottom or 0)
	end
end

local function AddCounter(editBox)
	if editBox.KKUI_Counter or not C.Chat.CharacterCount then
		return
	end
	local counter = editBox:CreateFontString(nil, "OVERLAY")
	K.SetFont(counter, (C.Chat.FontSize or 12) - 1, K.FontOutlineStyle())
	counter:SetPoint("RIGHT", editBox, "RIGHT", -6, 0)
	counter:SetJustifyH("RIGHT")
	counter:Hide()
	editBox.KKUI_Counter = counter
	editBox:HookScript("OnTextChanged", UpdateCounter)
	KeepCounterRoom(editBox)
end

local function SkinEditBox(editBox)
	if editBox.__skinned then
		return
	end
	editBox.__skinned = true

	local fullName = editBox:GetName()

	-- Kill the stock chrome. The Left/Mid/Right backdrop and, crucially, the
	-- FocusLeft/Mid/Right glow Blizzard lights up when the box activates. Left in
	-- place, that glow sits as a faded ghost over the tabs on a tab switch.
	for _, suffix in ipairs({ "Left", "Mid", "Right", "FocusLeft", "FocusMid", "FocusRight" }) do
		local tex = _G[fullName .. suffix]
		if tex then
			tex:SetTexture(nil)
			tex:Hide()
		end
	end
	for _, region in ipairs({ editBox:GetRegions() }) do
		if region.GetObjectType and region:GetObjectType() == "Texture" then
			region:SetAlpha(0)
		end
	end

	local panel = IsPanelStyle()
	if panel then
		-- Panel style. Kept off the edit box itself (keepOffFrame), since it is a
		-- Blizzard frame. ColorEditBox tints the border to the channel.
		K.CreateGradientBackground(editBox, Module.PANEL_ALPHA, true)
		editBorders[editBox] = K.CreateBorder(editBox, nil, nil, true)
	else
		-- Same horizontal gradient the chat and channel bar wear, with a hairline along
		-- the top and bottom that ColorEditBox tints to the channel you are typing in.
		local grad = editBox:CreateTexture(nil, "BACKGROUND")
		grad:SetAllPoints()
		grad:SetColorTexture(1, 1, 1)
		K.ShadeGradient(grad)
		editBox.KKUI_Lines = {}
		for _, edge in ipairs({ "TOP", "BOTTOM" }) do
			local line = editBox:CreateTexture(nil, "ARTWORK")
			line:SetHeight(1)
			line:SetPoint(edge .. "LEFT")
			line:SetPoint(edge .. "RIGHT")
			line:SetColorTexture(1, 1, 1)
			editBox.KKUI_Lines[#editBox.KKUI_Lines + 1] = line
		end
	end

	-- Left/right arrows move the cursor instead of cycling chat channels.
	editBox:SetAltArrowKeyMode(false)
	editBox:SetClampedToScreen(true)

	-- Sit above the chat frame, clearing the tab strip. Re-applied on every focus
	-- because a tab switch can re-anchor the box and drift it out of place.
	local parent = _G[fullName:gsub("EditBox", "")]
	local function Reposition(self)
		if not parent then
			return
		end
		self:ClearAllPoints()
		if panel then
			-- Square with the window panel, so anchored to the same background
			-- region. Blizzard runs that region 15px past the frame on the right for
			-- the scroll bar, which no fixed offset from the frame would follow. The
			-- box sits 6px higher than the Gradient one, since its border reaches
			-- down toward the tab labels and the fade has no border.
			local region = BackdropRegion(parent)
			self:SetPoint("BOTTOMLEFT", region, "TOPLEFT", 0, 29)
			self:SetPoint("BOTTOMRIGHT", region, "TOPRIGHT", 0, 29)
		else
			-- Nudged 4px left so the box gradient lines up with the chat and bar
			-- gradients, which reach the same amount past the frame edge.
			self:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", -4, 26)
			self:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", 0, 26)
		end
		self:SetHeight(22)
	end
	Reposition(editBox)

	-- Visibility is driven purely by focus. The tricky part is that Blizzard
	-- re-activates an already-shown box on a tab click by fading its alpha up, with
	-- no OnShow or focus event to hook, which is what left it faded over the tabs.
	-- So we intercept SetAlpha itself. Any alpha above zero while the box is not
	-- focused is forced back to zero. Our own focus-in alpha is allowed because the
	-- box holds focus by then.
	editBox:SetAlpha(0)
	editBox:EnableMouse(false)
	hooksecurefunc(editBox, "SetAlpha", function(self, alpha)
		if alpha > 0 and not self:HasFocus() then
			self:SetAlpha(0)
		end
	end)
	-- Recolour the border to the active channel whenever the box refreshes its
	-- header (channel switch, tab change, reply cycle). Hooked on the instance
	-- method because the old global ChatEdit_UpdateHeader is gone in 12.x.
	if editBox.UpdateHeader then
		hooksecurefunc(editBox, "UpdateHeader", ColorEditBox)
		hooksecurefunc(editBox, "UpdateHeader", KeepCounterRoom)
	end
	ColorEditBox(editBox)
	AddCounter(editBox)

	editBox:HookScript("OnEditFocusGained", function(self)
		Reposition(self)
		self:EnableMouse(true)
		self:SetAlpha(1)
		ColorEditBox(self)
	end)
	editBox:HookScript("OnEditFocusLost", function(self)
		self:EnableMouse(false)
		self:SetAlpha(0)
	end)
end

-- ---------------------------------------------------------------------------
-- Tabs
-- ---------------------------------------------------------------------------

-- Blizzard re-applies tab textures constantly (FCFTab_UpdateColors, hover), so
-- rather than chase named regions we blank every texture on the tab and keep it
-- blanked. Only the label stays.
local function StripTab(tab)
	-- The selected tab underline is ours and lives on the tab too, so keep it.
	local keep = tab.KKUI_Selector and tab.KKUI_Selector.line
	for _, region in ipairs({ tab:GetRegions() }) do
		if region ~= keep and region.GetObjectType and region:GetObjectType() == "Texture" then
			region:SetTexture(nil)
			region:SetAtlas(nil)
		end
	end
end

local function SkinTab(tab)
	if not tab or tab.__skinned then
		return
	end
	tab.__skinned = true

	StripTab(tab)
	if tab.SetNormalTexture then
		tab:SetNormalTexture(0)
		tab:SetHighlightTexture(0)
		tab:SetPushedTexture(0)
	end

	local text = tab.Text or _G[tab:GetName() .. "Text"]
	if text then
		K.SetFont(text, C.Chat.FontSize, K.FontOutlineStyle())
	end
end

-- The selected tab marker.
local SELECTOR_MARKS = {
	Arrows = { ">", "<" },
	Brackets = { "[", "]" },
}

local function TabLabel(tab)
	return tab and (tab.Text or (tab.GetName and _G[tab:GetName() .. "Text"]))
end

-- Tabs after Combat Log share what is left of the dock and can be narrower
-- than their name, which Blizzard then cuts short. The marked copy has no
-- width, so it spilled past the tab, and the dock's scroll frame clipped the
-- opening mark. Shorten the name between the marks until both fit the tab.
local LAST_CHARACTER = "[%z\1-\127\194-\244][\128-\191]*$"

local function FitMarks(marked, open, name, close, room)
	marked:SetText(open .. name .. close)
	if room <= 0 or IsSecret(name) or marked:GetUnboundedStringWidth() <= room then
		return
	end
	local short = name
	while short ~= "" do
		short = gsub(short, LAST_CHARACTER, "")
		marked:SetText(open .. short .. "..." .. close)
		if marked:GetUnboundedStringWidth() <= room then
			return
		end
	end
end

-- The marked name is drawn as one string over the label, which is hidden while
-- it shows. As one string the font spaces the marks like any other letter, so
-- they sit right against the name whatever its first and last letters are. The
-- label keeps its own text, so the tab still sizes and renames as Blizzard set.
local function SelectorMarks(tab, text)
	local marks = tab.KKUI_Selector
	if marks then
		return marks
	end
	local marked = tab:CreateFontString(nil, "OVERLAY")
	K.SetFont(marked, C.Chat.FontSize, K.FontOutlineStyle())
	marked:SetPoint("CENTER", text, "CENTER", 0, 0)
	-- The line spans the label, not the tab, so it reads as underlining the name.
	local line = tab:CreateTexture(nil, "OVERLAY")
	line:SetHeight(2)
	line:SetPoint("TOPLEFT", text, "BOTTOMLEFT", -1, -5)
	line:SetPoint("TOPRIGHT", text, "BOTTOMRIGHT", 1, -5)
	marks = { marked = marked, line = line }
	tab.KKUI_Selector = marks
	return marks
end

-- Show the chosen marker on the selected tab, in the class colour, and hide it on
-- the rest. Marks are made the first time a tab is selected.
local function MarkTab(tab, selected)
	local style = C.Chat.TabSelector
	local text = TabLabel(tab)
	-- Nothing to draw or hide yet. Marks are made only once a style needs them.
	if not text or (not tab.KKUI_Selector and (not selected or style == "None")) then
		return
	end
	local marks = SelectorMarks(tab, text)
	-- A rename sets new label text, so draw the marked copy again from it.
	if not tab.KKUI_SelectorHooked then
		tab.KKUI_SelectorHooked = true
		hooksecurefunc(tab, "SetText", function(self)
			MarkTab(self, self.KKUI_Selected)
		end)
		-- The dock colours a tab before it sizes it, so fit the marks again once
		-- the tab has its new width.
		tab:HookScript("OnSizeChanged", function(self)
			if self.KKUI_Selected then
				MarkTab(self, true)
			end
		end)
	end
	local glyphs = selected and SELECTOR_MARKS[style]
	local color = K.ClassColor
	if glyphs then
		FitMarks(marks.marked, glyphs[1], text:GetText() or "", glyphs[2], tab:GetWidth() - 4)
		marks.marked:SetTextColor(color.r, color.g, color.b)
	end
	marks.marked:SetShown(glyphs and true or false)
	text:SetAlpha(glyphs and 0 or 1)
	local underline = selected and style == "Underline"
	if underline then
		marks.line:SetColorTexture(color.r, color.g, color.b, 0.9)
	end
	marks.line:SetShown(underline)
end

-- Colour the selected tab in the class colour and dim the rest, so the active
-- tab reads at a glance. Blizzard passes the selected flag to FCFTab_UpdateColors,
-- so we recolour from the same call that repaints the tab.
local function ColorTab(tab, selected)
	local text = TabLabel(tab)
	if not text then
		return
	end
	MarkTab(tab, selected)
	-- Remember the state so the flash hooks can restore the right colour, and so a
	-- tab still flagged as alerting is not overwritten back to grey.
	tab.KKUI_Selected = selected
	if tab.KKUI_Alerting and not selected then
		text:SetTextColor(K.Colors.ember[1], K.Colors.ember[2], K.Colors.ember[3])
		return
	end
	if selected then
		local color = K.ClassColor
		text:SetTextColor(color.r, color.g, color.b)
	else
		text:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	end
end

-- We blank every tab texture, which also blanks the glow the client flashes when
-- an inactive tab gets a new message. Put that unread cue back by lighting the
-- tab label a warm orange while it is alerting, cleared once the tab is read.
local function TabAlertStart(chatFrame)
	local tab = _G[chatFrame:GetName() .. "Tab"]
	local text = tab and (tab.Text or _G[tab:GetName() .. "Text"])
	if text and not tab.KKUI_Selected then
		tab.KKUI_Alerting = true
		text:SetTextColor(K.Colors.ember[1], K.Colors.ember[2], K.Colors.ember[3])
	end
end

local function TabAlertStop(chatFrame)
	local tab = _G[chatFrame:GetName() .. "Tab"]
	if tab then
		tab.KKUI_Alerting = nil
		ColorTab(tab, tab.KKUI_Selected)
	end
end

-- Redraw every tab's marker, for a change to the marker style from the options.
function Module:RefreshTabMarkers()
	for i = 1, NUM_FRAMES do
		local tab = _G["ChatFrame" .. i .. "Tab"]
		if tab and tab.KKUI_Selected ~= nil then
			MarkTab(tab, tab.KKUI_Selected)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Mouse wheel
-- ---------------------------------------------------------------------------

local function OnMouseWheel(frame, delta)
	-- A window that adds new lines at the top scrolls the other way, as in
	-- Blizzard's own wheel handler.
	if frame:GetInsertMode() == _G.SCROLLING_MESSAGE_FRAME_INSERT_MODE_TOP then
		delta = -delta
	end
	if delta > 0 then
		if IsShiftKeyDown() then
			frame:ScrollToTop()
		elseif IsControlKeyDown() then
			frame:PageUp()
		else
			frame:ScrollUp()
		end
	else
		if IsShiftKeyDown() then
			frame:ScrollToBottom()
		elseif IsControlKeyDown() then
			frame:PageDown()
		else
			frame:ScrollDown()
		end
	end
end
Module.OnMouseWheel = OnMouseWheel

-- ---------------------------------------------------------------------------
-- Channel shortening
-- ---------------------------------------------------------------------------
-- The channel tag is shortened after the line is stored, never on the way in.
--
-- Swapping our own function into frame.AddMessage put addon code in the middle
-- of every chat event. Blizzard's handler carries on after AddMessage (sound,
-- reply target, the text to speech observer), and all of that then ran tainted.
-- Blizzard wraps its own message filters in securecallfunction for this reason.
-- hooksecurefunc runs after the original call has finished, so the handler stays
-- clean. The hook then rewrites the text of the line just stored, which is the
-- newest entry in the frame's history buffer.
--
-- Built-in tags are matched on the channel link token and the label inside the
-- brackets. The leader variants share the plain token (party leader is
-- |Hchannel:PARTY|h[Party Leader]|h), so the label is read from the client's own
-- format strings to tell them apart in any locale.

local CHANNEL_SHORT = {
	GUILD = "G",
	GUILD_DISCORD = "D",
	OFFICER = "O",
	PARTY = "P",
	PARTY_LEADER = "PL",
	RAID = "R",
	RAID_LEADER = "RL",
	INSTANCE_CHAT = "I",
	INSTANCE_CHAT_LEADER = "IL",
}

-- token .. label -> short tag, built once from the CHAT_<TYPE>_GET strings.
local tagShort = {}
-- token -> short tag, for a label the client's strings did not cover.
local tokenShort = {}
for chatType, short in pairs(CHANNEL_SHORT) do
	local fmt = _G["CHAT_" .. chatType .. "_GET"]
	local token, label
	if type(fmt) == "string" then
		token, label = fmt:match("|Hchannel:([^|]+)|h%[([^%]]+)%]|h")
	end
	if token then
		tagShort[token .. label] = short
		tokenShort[token] = tokenShort[token] or CHANNEL_SHORT[token]
	end
end

local function ShortTag(token, label)
	local short = tagShort[token .. label] or tokenShort[token]
	if short then
		return "|Hchannel:" .. token .. "|h[" .. short .. "]|h"
	end
end

local function ShortenLine(text)
	-- Numbered custom channels: [5. General] becomes [5].
	text = gsub(text, "(|Hchannel:channel:%d+|h)%[(%d+)%. [^%]]+%]|h", "%1[%2]|h")
	-- Built-in channels by link token and label: [Party Leader] becomes [PL].
	return (gsub(text, "|Hchannel:(%u[%u_]+)|h%[([^%]]+)%]|h", ShortTag))
end

Module.ShortenLine = ShortenLine

-- Any of the name extras (Extras.lua) is on: the level, the class icon or the
-- race icon.
function Module.DecoratesNames()
	local db = C.Chat
	return db.NameLevels or db.NameClassIcon or db.NameRaceIcon
end

-- One rewrite per stored line, for the short channel tags, the levels and icons
-- on names and our coins in place of Blizzard's (Extras.lua). Two hooks would
-- each compare against the line the other had already changed, so they share
-- this one.
local function RewriteLine(text)
	if C.Chat.ShortenChannels and text:find("|Hchannel:", 1, true) then
		text = ShortenLine(text)
	end
	if Module.DecoratesNames() and Module.DecorateNames and not Module.historyRestoring then
		text = Module.DecorateNames(text)
	end
	-- Another addon's print goes straight to AddMessage and never meets the
	-- message filter that swaps coins in game lines, so its coins change here.
	if C.Chat.CoinIcons and Module.CoinMarkup then
		text = Module.CoinMarkup(text)
	end
	return text
end

local function ShortenNewest(frame, text)
	-- A secret line can be neither read nor compared, so it is left as it is.
	if type(text) ~= "string" or IsSecret(text) then
		return
	end
	if not (text:find("|Hchannel:", 1, true) or text:find("|Hplayer:", 1, true) or (C.Chat.CoinIcons and (text:find("|T", 1, true) or text:find("|A", 1, true)))) then
		return
	end
	local buffer = frame.historyBuffer
	local entry = buffer and buffer:GetEntryAtIndex(1)
	local message = entry and entry.message
	-- Only the entry this call stored. Compared only once it is known not to be
	-- secret, since comparing a secret errors.
	if IsSecret(message) or not message or message ~= text then
		return
	end
	local short = RewriteLine(text)
	if short == text then
		return
	end
	-- The stored line is replaced through the frame's own TransformMessages, a
	-- secure method that builds the new entry itself. Writing entry.message from
	-- here would leave an addon-written field in Blizzard's line list, which the
	-- chat frame's OnUpdate reads on every redraw. An older entry with the very
	-- same text gets the same rewrite, which is what it would have had anyway.
	frame:TransformMessages(function(stored)
		return not IsSecret(stored) and stored == text
	end, function(_, ...)
		return short, ...
	end)
end

local shortened = {}

local function HookShortening(frame)
	if shortened[frame] or not frame.historyBuffer or not frame.TransformMessages then
		return
	end
	shortened[frame] = true
	hooksecurefunc(frame, "AddMessage", ShortenNewest)
end
Module.HookShortening = HookShortening

-- ---------------------------------------------------------------------------
-- Class colored names
-- ---------------------------------------------------------------------------
-- Uses Blizzard's own per-group class colouring so it stays correct and needs
-- no message parsing.

local COLOR_GROUPS = {
	"SAY",
	"YELL",
	"EMOTE",
	"GUILD",
	"GUILD_DISCORD",
	"OFFICER",
	"WHISPER",
	"BN_WHISPER",
	"PARTY",
	"PARTY_LEADER",
	"RAID",
	"RAID_LEADER",
	"RAID_WARNING",
	"INSTANCE_CHAT",
	"INSTANCE_CHAT_LEADER",
	"CHANNEL",
	"COMMUNITIES_CHANNEL",
}
-- The CHANNEL group above only holds the join and leave notices. What people
-- say in a channel takes the setting of that channel's own number.
for i = 1, 20 do
	COLOR_GROUPS[#COLOR_GROUPS + 1] = "CHANNEL" .. i
end

local function SetClassColors(on)
	if not ToggleChatColorNamesByClassGroup then
		return
	end
	for _, group in ipairs(COLOR_GROUPS) do
		ToggleChatColorNamesByClassGroup(on, group)
	end
end

-- The game saves these settings itself, so turning our option off has to switch
-- them back. That is done once per character and then remembered, so a player
-- with the option off can still color a chat type in the game's own settings.
function Module:UpdateClassColors()
	local enabled = C.Chat.Enable
	local on = enabled and C.Chat.ClassColorNames and true or false
	local db = _G.KkthnxUIDB
	local key = type(db) == "table" and K.DropLegacyCharEntry({})
	-- With the chat skin off only our own change is taken back.
	if not enabled and not (key and db.chatClassColors and db.chatClassColors[key]) then
		return
	end
	if key then
		db.chatClassColors = db.chatClassColors or {}
		if not on and db.chatClassColors[key] == false then
			return
		end
		db.chatClassColors[key] = on
	end
	SetClassColors(on)
end

-- ---------------------------------------------------------------------------
-- Clickable URLs
-- ---------------------------------------------------------------------------
-- Wrap anything that looks like a link in a custom hyperlink, clicking it opens
-- a small box with the URL selected for copying.

local URL_PATTERNS = {
	"%f[%a]https?://%S+", -- scheme://...
	"%f[%w]www%.[%w_.%-]+%.%a%a+%S*", -- www.something.tld
}

-- Endings taken as a web address when there is no www. or scheme in front. The
-- second list has short words people type after a full stop without a space, so
-- those need a path too: discord.gg/abc links, "wp.gg" does not.
local BARE_ENDINGS = { com = true, net = true, org = true, io = true, tv = true, dev = true, info = true, eu = true, uk = true, de = true, fr = true, ru = true, cn = true }
local PATH_ENDINGS = { gg = true, be = true, me = true, co = true, app = true, gl = true, ly = true, to = true, us = true, link = true, live = true, shop = true, site = true, online = true }

-- The next address written without www. or a scheme, such as wowhead.com or
-- discord.gg/abc. An e-mail address is passed over, and so is "IF.Net", a
-- missing space before a new sentence.
local function FindBareURL(text, init)
	while true do
		local s, e = text:find("%f[%w][%w%-]+%.[%w%.%-]*%w", init)
		if not s then
			return nil
		end
		local ending = text:sub(s, e):match("%.(%a+)$")
		local before, after = text:sub(s - 1, s - 1), text:sub(e + 1, e + 1)
		if ending and (s == 1 or not before:find("[@%.%-_]")) and after ~= "@" and not ending:find("^%u%l") then
			ending = strlower(ending)
			local _, tail = text:find("^:?%d*[/%?#]%S*", e + 1)
			if BARE_ENDINGS[ending] or (tail and PATH_ENDINGS[ending]) then
				return s, tail or e
			end
		end
		init = e + 1
	end
end

local IP_QUAD = "%f[%d](%d%d?%d?)%.(%d%d?%d?)%.(%d%d?%d?)%.(%d%d?%d?)%f[%D]"

-- An address is four numbers up to 255 with an optional :port. A longer dotted
-- run, like a game version or build (1.60.1.71139), is not one, and neither is
-- a number joined to a word (v1.15.4.56), so those matches are passed over.
local function FindIP(text, init)
	while true do
		local s, e, a, b, c, d = text:find(IP_QUAD, init)
		if not s then
			return nil
		end
		if (s == 1 or not text:sub(s - 1, s - 1):find("[%w%.]")) and not text:find("^%.%d", e + 1)
			and tonumber(a) <= 255 and tonumber(b) <= 255 and tonumber(c) <= 255 and tonumber(d) <= 255 then
			local _, portEnd = text:find("^:%d+", e + 1)
			return s, portEnd or e
		end
		init = s + 1
	end
end

-- The earliest link from pos, with its end.
local function FindLink(text, pos)
	local first, last
	for _, pattern in ipairs(URL_PATTERNS) do
		local s, e = text:find(pattern, pos)
		if s and (not first or s < first) then
			first, last = s, e
		end
	end
	local s, e = FindIP(text, pos)
	if s and (not first or s < first) then
		first, last = s, e
	end
	s, e = FindBareURL(text, pos)
	if s and (not first or s < first) then
		first, last = s, e
	end
	return first, last
end

-- Cheap test so ordinary chat lines never reach the matching loop.
local function MayHaveURL(text)
	return text:find("://", 1, true) or text:find("www.", 1, true) or text:find("%w%.%a%a") or text:find("%d%.%d+%.%d+%.%d")
end

-- One left to right pass that takes the earliest match of any pattern. Running
-- the patterns one after another let a later pattern match inside the link the
-- earlier one had just written, which broke the hyperlink. A match stops at any
-- escape sequence and sheds trailing punctuation, so "see www.x.com." links
-- the address and not the full stop.
local function LinkURLs(text)
	-- A secret chat string cannot be indexed or searched, so pass it through as is.
	if type(text) ~= "string" or IsSecret(text) or not MayHaveURL(text) then
		return text
	end

	local info = K.ColorHex("info")
	local out, pos = {}, 1
	while true do
		local first, last = FindLink(text, pos)
		if not first then
			break
		end

		local url = text:sub(first, last)
		url = url:match("^[^|]+") or ""
		url = url:gsub("[%.,;:!%?%)%]]+$", "")

		if url == "" then
			-- Nothing usable here, step past it so the loop always advances.
			out[#out + 1] = text:sub(pos, first)
			pos = first + 1
		else
			out[#out + 1] = text:sub(pos, first - 1)
			out[#out + 1] = info .. "|Hkkurl:" .. url .. "|h[" .. url .. "]|h|r"
			pos = first + #url
		end
	end
	out[#out + 1] = text:sub(pos)
	return concat(out)
end

Module.LinkURLs = LinkURLs

-- Run fn over the parts of a chat string that sit outside hyperlinks, leaving every
-- |H...|h...|h span untouched. Item links and player links carry text and data a
-- rewrite must never reach into. Shared with the keyword highlighter.
function Module.OutsideLinks(text, fn)
	if not text:find("|H", 1, true) then
		return fn(text)
	end
	local out, pos = {}, 1
	while true do
		local s, e = text:find("|H.-|h.-|h", pos)
		if not s then
			break
		end
		out[#out + 1] = fn(text:sub(pos, s - 1))
		out[#out + 1] = text:sub(s, e)
		pos = e + 1
	end
	out[#out + 1] = fn(text:sub(pos))
	return concat(out)
end

-- What a rewrite steps over inside a run of text. A raid icon is still written
-- {skull} there, and the game draws it only while the word between the braces is
-- untouched. The digits of a colour code read as letters.
local CODES = { "^{[^{}%s]+}", "^|c%x%x%x%x%x%x%x%x", "^|cn[^:|]+:", "^|r" }

-- Run fn over the text between those codes.
function Module.OutsideCodes(text, fn)
	if not text:find("[{|]") then
		return fn(text)
	end
	local out, from, pos = {}, 1, 1
	while true do
		local s = text:find("[{|]", pos)
		if not s then
			break
		end
		pos = s + 1
		for _, code in ipairs(CODES) do
			local _, e = text:find(code, s)
			if e then
				if s > from then
					out[#out + 1] = fn(text:sub(from, s - 1))
				end
				out[#out + 1] = text:sub(s, e)
				from, pos = e + 1, e + 1
				break
			end
		end
	end
	if from <= #text then
		out[#out + 1] = fn(text:sub(from))
	end
	return concat(out)
end

-- A message event filter, not an AddMessage wrapper. The filter sees the spoken
-- text before the client adds the player link and channel prefix, so it can link a
-- URL in any line, and it keeps our code out of the call path of the client's own
-- AddMessage. Blizzard runs it once per window, which is cheap because of the
-- MayHaveURL test.
local URL_EVENTS = {
	"CHAT_MSG_SAY",
	"CHAT_MSG_YELL",
	"CHAT_MSG_EMOTE",
	"CHAT_MSG_GUILD",
	"CHAT_MSG_GUILD_DISCORD",
	"CHAT_MSG_OFFICER",
	"CHAT_MSG_PARTY",
	"CHAT_MSG_PARTY_LEADER",
	"CHAT_MSG_RAID",
	"CHAT_MSG_RAID_LEADER",
	"CHAT_MSG_RAID_WARNING",
	"CHAT_MSG_INSTANCE_CHAT",
	"CHAT_MSG_INSTANCE_CHAT_LEADER",
	"CHAT_MSG_CHANNEL",
	"CHAT_MSG_COMMUNITIES_CHANNEL",
	"CHAT_MSG_WHISPER",
	"CHAT_MSG_WHISPER_INFORM",
	"CHAT_MSG_BN_WHISPER",
	"CHAT_MSG_BN_WHISPER_INFORM",
}
Module.URL_EVENTS = URL_EVENTS

local function URLFilter(_, _, text, ...)
	if not C.Chat.URLLinks or type(text) ~= "string" or IsSecret(text) or not MayHaveURL(text) then
		return false
	end
	local linked = Module.OutsideLinks(text, LinkURLs)
	if linked == text then
		return false
	end
	return false, linked, ...
end

-- One shared box for copying a clicked URL.
local urlBox
local function ShowURL(url)
	if not urlBox then
		urlBox = CreateFrame("EditBox", "KKUI_ChatURLBox", UIParent, "InputBoxTemplate")
		urlBox:SetSize(360, 24)
		urlBox:SetPoint("CENTER")
		urlBox:SetFrameStrata("DIALOG")
		urlBox:SetAutoFocus(true)
		-- Hiding drops focus too. Closing on Ctrl+C means the box is gone as soon as
		-- the address is copied, and the text is put back if someone types over it.
		urlBox:SetScript("OnEscapePressed", urlBox.Hide)
		urlBox:SetScript("OnEnterPressed", urlBox.Hide)
		urlBox:SetScript("OnEditFocusLost", urlBox.Hide)
		urlBox:SetScript("OnKeyUp", function(self, key)
			if key == "C" and IsControlKeyDown() then
				self:Hide()
			end
		end)
		urlBox:SetScript("OnTextChanged", function(self, userInput)
			if userInput and self.KKUI_URL then
				self:SetText(self.KKUI_URL)
				self:HighlightText()
			end
		end)
		K.SkinEditBox(urlBox)
	end
	urlBox.KKUI_URL = url
	urlBox:SetText(url)
	urlBox:HighlightText()
	urlBox:Show()
	urlBox:SetFocus()
end

-- ---------------------------------------------------------------------------
-- Copy button
-- ---------------------------------------------------------------------------

function Module:CreateCopyWindow()
	local frame = CreateFrame("Frame", "KKUI_ChatCopy", UIParent)
	frame:SetSize(700, 400)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", K.StopDrag)
	K.CreateBackground(frame, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.95)
	K.CreateBorder(frame)
	frame:Hide()
	-- Escape closes it while the text box is not focused. The box handles Escape
	-- itself while it is.
	_G.tinsert(_G.UISpecialFrames, "KKUI_ChatCopy")

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)
	K.SkinCloseButton(close)

	local scroll = CreateFrame("ScrollFrame", "KKUI_ChatCopyScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 10, -30)
	scroll:SetPoint("BOTTOMRIGHT", -28, 10)
	K.SkinScrollBar(scroll.ScrollBar)

	-- The edit box is a fixed size that fills the scroll viewport (its own name so
	-- the mouse wheel and scroll bar drive it). Multi-line text is laid out inside
	-- it and the visible slice is controlled by the hit-rect insets on scroll, the
	-- way the reference UIs do it, so the whole log shows and scrolls cleanly.
	local edit = CreateFrame("EditBox", nil, frame)
	edit:SetMultiLine(true)
	edit:SetMaxLetters(0)
	edit:SetAutoFocus(false)
	edit:EnableMouse(true)
	edit:SetFontObject(ChatFontNormal)
	edit:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])
	-- Explicit size, not scroll:GetWidth(). The window is built on first click and
	-- is not laid out yet, so GetWidth would be 0 and the text would have nowhere to
	-- draw (which is why the copy box looked empty). 700 wide frame minus the insets.
	edit:SetWidth(662)
	edit:SetHeight(360)
	edit:SetScript("OnEscapePressed", function()
		frame:Hide()
	end)
	-- Show the newest lines when fresh text is set (userInput is nil then). One jump
	-- to the end of the range rather than a mouse wheel step per unit.
	edit:SetScript("OnTextChanged", function(_, userInput)
		if userInput then
			return
		end
		local _, maxVal = scroll.ScrollBar:GetMinMaxValues()
		scroll.ScrollBar:SetValue(maxVal)
	end)
	scroll:SetScrollChild(edit)
	scroll:HookScript("OnVerticalScroll", function(self, offset)
		edit:SetHitRectInsets(0, 0, offset, (edit:GetHeight() - offset - self:GetHeight()))
	end)

	self.copyFrame = frame
	self.copyEdit = edit
	return frame
end

-- Battle.net names are protected |K codes that addons cannot read, and an edit
-- box given any of them refuses the whole text, which left the copy window empty
-- after a friend came online. The BattleTag from the link's account ID stands in.
local function BattleTagFor(id)
	local info = id and C_BattleNet.GetAccountInfoByID(tonumber(id))
	local tag = info and info.battleTag
	if type(tag) == "string" and not IsSecret(tag) then
		return (gsub(tag, "#%d+$", ""))
	end
	return "?"
end

-- The link data is name:accountID:lineID:chatType:chatTarget.
local function UnprotectBNLink(data, text)
	local id = strmatch(data, "^[^:]*:(%d+)")
	return (gsub(text, "|K[^|]*|k", function()
		return BattleTagFor(id)
	end))
end

-- Drop textures and atlases so the copied text is clean, keeping the colour.
local function CleanMessage(msg, r, g, b)
	-- Emoji and coin icons go back to text rather than vanishing.
	if Module.RestoreEmojis then
		msg = Module.RestoreEmojis(msg)
	end
	if Module.RestoreCoins then
		msg = Module.RestoreCoins(msg)
	end
	-- Matched to the nearest closing code, since a texture with no size has no
	-- colon and would otherwise eat text up to a later one.
	msg = gsub(msg, "|T.-|t", "")
	msg = gsub(msg, "|A.-|a", "")
	-- The link data holds a protected name too, so the link is reduced to its text.
	msg = gsub(msg, "|HBNplayer:(.-)|h(.-)|h", UnprotectBNLink)
	msg = gsub(msg, "|K[^|]*|k", "?")
	return K.RGBToHex(r or 1, g or 1, b or 1) .. msg .. "|r"
end

-- The words a reader sees, without colour codes, link data or icons, lower case,
-- so a search matches what is on screen and not the markup around it.
local function PlainText(msg)
	-- Coin icons stand for words, so "/find gold" still finds money lines.
	if Module.RestoreCoins then
		msg = Module.RestoreCoins(msg)
	end
	msg = gsub(msg, "|c%x%x%x%x%x%x%x%x", "")
	-- Named colours, such as the |cnIQ4: quality token newer clients write.
	msg = gsub(msg, "|cn[^:]+:", "")
	msg = gsub(msg, "|r", "")
	msg = gsub(msg, "|H.-|h", "")
	msg = gsub(msg, "|h", "")
	msg = gsub(msg, "|T.-|t", "")
	msg = gsub(msg, "|A.-|a", "")
	return strlower(msg)
end

-- With a search word, only the lines that contain it are shown, and the window
-- title says what was searched and how many lines matched.
function Module:CopyChat(chatFrame, search)
	if not self.copyFrame then
		self:CreateCopyWindow()
	end
	chatFrame = chatFrame or _G.SELECTED_DOCK_FRAME or _G.SELECTED_CHAT_FRAME or _G.ChatFrame1
	local needle = search and search ~= "" and strlower(search) or nil

	local lines = {}
	for i = 1, chatFrame:GetNumMessages() do
		local msg, r, g, b = chatFrame:GetMessageInfo(i)
		if not IsSecret(msg) and msg and (not needle or strfind(PlainText(msg), needle, 1, true)) then
			lines[#lines + 1] = CleanMessage(msg, r, g, b)
		end
	end

	local title = self.copyTitle
	if not title then
		title = self.copyFrame:CreateFontString(nil, "OVERLAY")
		K.SetFont(title, 12, K.FontOutlineStyle())
		title:SetPoint("TOPLEFT", 12, -10)
		title:SetTextColor(K.Colors.highlight[1], K.Colors.highlight[2], K.Colors.highlight[3])
		self.copyTitle = title
	end
	if needle then
		title:SetFormattedText(L["Search: %s (%d found)"], search, #lines)
	else
		title:SetText("")
	end

	self.copyFrame:Show()
	self.copyEdit:SetText(concat(lines, "\n"))
	if not needle then
		self.copyEdit:HighlightText()
	end
end

local function AddCopyButton(chatFrame)
	local button = CreateFrame("Button", nil, chatFrame)
	button:SetSize(20, 20)
	button:SetPoint("TOPRIGHT", chatFrame, "TOPRIGHT", -2, 20)
	button:SetAlpha(0)
	K.CreateBackground(button, K.Colors.panel[1], K.Colors.panel[2], K.Colors.panel[3], 0.8)
	K.CreateBorder(button)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexture("Interface\\BUTTONS\\UI-GuildButton-PublicNote-Up")
	button:SetScript("OnEnter", function(self)
		self:SetAlpha(1)
	end)
	button:SetScript("OnLeave", function(self)
		self:SetAlpha(0)
	end)
	button:SetScript("OnClick", function()
		Module:CopyChat(chatFrame)
	end)
	K.IgnoreGamepadNav(button)
	return button
end

-- ---------------------------------------------------------------------------
-- Social (quick-join) button
-- ---------------------------------------------------------------------------

-- Reskin the quick-join toast button and move it above the chat. It is kept
-- rather than hidden because hiding it also hides the toasts other features fire.
--
-- The button, the Battle.net toast and the other chat alerts are one stack the
-- game owns (ChatAlertFrame), re-anchored from its base every time an alert
-- shows. So the base is moved, never the button: a button moved by hand was
-- pulled back to the stock base on the next friend toast, and that base sits
-- on the chat's button strip, which we hide left of the window, off screen.
-- Spacing inside the social button. The icon art carries a little clear space
-- of its own, so the gap to the count is pulled in by a pixel and the right
-- side gets a little more, which leaves the two outer edges looking even.
local SOCIAL_ICON = 24
local SOCIAL_ICON_X = 0
-- The art sits a pixel low in its box.
local SOCIAL_ICON_Y = 1
local SOCIAL_TEXT_GAP = 0
-- The icon is raised a pixel, so the count is lowered to meet its middle.
local SOCIAL_TEXT_Y = -1
local SOCIAL_RIGHT = 5

-- Width from the count's own text, so one, two or three digits all sit with
-- the same space on both sides.
local function FitSocialButton(button)
	local count = button.FriendCount
	local textWidth = count and count:IsShown() and count:GetUnboundedStringWidth() or 0
	button:SetWidth(math_ceil(SOCIAL_ICON_X + SOCIAL_ICON + SOCIAL_TEXT_GAP + textWidth + SOCIAL_RIGHT))
end

function Module:SkinSocialButton()
	local button = _G.QuickJoinToastButton
	if not button or button.KKUI_Skinned then
		return
	end
	button.KKUI_Skinned = true

	-- Icon and online count side by side. In a 24px square a two digit count
	-- covered most of the icon. The width follows the count (FitSocialButton).
	button:SetHeight(24)
	local alerts = _G.ChatAlertFrame
	if alerts then
		alerts:ClearAllPoints()
		alerts:SetPoint("BOTTOMLEFT", _G.ChatFrame1, "TOPLEFT", 0, 60)
		if alerts.UpdateAnchors then
			alerts:UpdateAnchors()
		end
	end

	-- The stock art: the friends icon (stretched over the whole button), the
	-- queue icon and its flash, and the queue count. Blizzard's code only swaps
	-- their atlas and its animations only fade their alpha, nothing ever shows
	-- or hides them, so hiding them once keeps them gone for good. Fading them
	-- out left them showing through our skin. The group toast (Toast, Toast2)
	-- stays, it is how a joinable group is announced.
	for _, key in next, { "FriendsButton", "QueueButton", "FlashingLayer", "QueueCount" } do
		local region = button[key]
		if region then
			region:Hide()
		end
	end

	-- Our skin lives on an overlay frame a few levels above the button, so it is
	-- always on top. The button keeps its mouse and click behaviour underneath
	-- (the overlay takes no mouse input).
	if not button.KKUI_Skin then
		local skin = CreateFrame("Frame", nil, button)
		skin:SetAllPoints(button)
		skin:SetFrameLevel(button:GetFrameLevel() + 5)
		K.CreateGradientBackground(skin, 0.85)
		K.CreateBorder(skin)

		-- The friends list tab icon, on the left.
		local icon = skin:CreateTexture(nil, "ARTWORK")
		icon:SetPoint("LEFT", skin, "LEFT", SOCIAL_ICON_X, SOCIAL_ICON_Y)
		icon:SetAtlas("friends-icon-tab-friends", false)
		icon:SetSize(SOCIAL_ICON, SOCIAL_ICON)

		-- Hover and press, the same as the UI's other buttons. Blizzard's own
		-- highlight is on the button, under our overlay, so these live on the
		-- overlay and follow the button's mouse. A disabled button (while a
		-- full screen panel is open) does not light.
		K.AddBorderHover(skin, 1, 1, 1, 0.5, button)
		local function State(media, blend, layer, sublevel, alpha)
			local texture = skin:CreateTexture(nil, layer, nil, sublevel)
			texture:SetTexture(K.GetBorderMedia(media))
			texture:SetBlendMode(blend)
			texture:SetVertexColor(1, 1, 1, alpha)
			texture:SetPoint("TOPLEFT", skin, "TOPLEFT", 1, -1)
			texture:SetPoint("BOTTOMRIGHT", skin, "BOTTOMRIGHT", -1, 1)
			texture:Hide()
			return texture
		end
		-- OVERLAY, not HIGHLIGHT: that layer only draws on a frame that takes
		-- the mouse, and the overlay does not. Under the count (OVERLAY 7).
		local hover = State("ButtonHighlight", "ADD", "OVERLAY", -1, 0.5)
		local pushed = State("ButtonPushed", "BLEND", "ARTWORK", 7, 1)
		button:HookScript("OnEnter", function(self)
			hover:SetShown(self:IsEnabled())
		end)
		button:HookScript("OnLeave", function()
			hover:Hide()
			pushed:Hide()
		end)
		button:HookScript("OnMouseDown", function(self)
			pushed:SetShown(self:IsEnabled())
		end)
		button:HookScript("OnMouseUp", function()
			pushed:Hide()
		end)

		button.KKUI_Skin = skin
		button.KKUI_Icon = icon

		-- Move the online friend count onto the overlay so it reads over our skin.
		if button.FriendCount then
			button.FriendCount:SetParent(skin)
			button.FriendCount:ClearAllPoints()
			-- One anchor, so the text sizes itself. Pinned on both sides it was
			-- squeezed to 19px and cut to "...".
			button.FriendCount:SetPoint("LEFT", icon, "RIGHT", SOCIAL_TEXT_GAP, SOCIAL_TEXT_Y)
			button.FriendCount:SetWordWrap(false)
			-- Our outlined font in the UI's text colour, on the overlay layer so
			-- nothing draws over it. White, not gold: the icon is already yellow.
			K.SetFont(button.FriendCount, 12, K.FontOutlineStyle())
			button.FriendCount:SetTextColor(K.Colors.text[1], K.Colors.text[2], K.Colors.text[3])
			button.FriendCount:SetDrawLayer("OVERLAY", 7)
			-- The game sets the count whenever friends log on or off.
			hooksecurefunc(button.FriendCount, "SetText", function()
				FitSocialButton(button)
			end)
		end
		FitSocialButton(button)
	end
end

-- ---------------------------------------------------------------------------
-- Combat log (load-on-demand)
-- ---------------------------------------------------------------------------

-- Skin the Combat Log once its addon is present, strip and reskin the quick
-- filter bar, and re-hide the combat-log frame's own background, which the addon
-- re-shows when it loads (this is what washed our gradient out on that tab).
function Module:StyleCombatLog()
	local quickButtons = _G.CombatLogQuickButtonFrame_Custom
	if not quickButtons or quickButtons.KKUI_Skinned then
		return
	end
	quickButtons.KKUI_Skinned = true

	local function StripQuickButtons()
		for _, region in ipairs({ quickButtons:GetRegions() }) do
			if region.GetObjectType and region:GetObjectType() == "Texture" then
				region:SetTexture(nil)
				region:SetAtlas(nil)
			end
		end
		if _G.CombatLogQuickButtonFrame_CustomTexture then
			_G.CombatLogQuickButtonFrame_CustomTexture:SetTexture(nil)
			_G.CombatLogQuickButtonFrame_CustomTexture:Hide()
		end
	end
	StripQuickButtons()
	quickButtons:HookScript("OnShow", StripQuickButtons)
	if _G.CombatLogQuickButtonFrame_CustomTexture then
		hooksecurefunc(_G.CombatLogQuickButtonFrame_CustomTexture, "SetTexture", function(self, tex)
			if tex then
				self:SetTexture(nil)
			end
		end)
	end

	K.CreateBackground(quickButtons, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.85)
	K.CreateBorder(quickButtons)
	local progress = _G.CombatLogQuickButtonFrame_CustomProgressBar
	if progress then
		progress:SetStatusBarTexture(0)
		progress:SetAlpha(0)
	end

	local filterButton = _G.CombatLogQuickButtonFrame_CustomAdditionalFilterButton
	if filterButton then
		StripTab(filterButton)
	end

	-- Loading the addon calls FCF_SetWindowAlpha on the combat-log frame, which
	-- re-shows the stock backdrop and border behind our gradient. Re-run the skin,
	-- which kills those textures again and keeps them killed through its show hook.
	self:StyleFrame(2)
end

-- Run the combat-log skin now if its addon is already up, otherwise wait for it.
function Module:SetupCombatLog()
	K.OnAddOnLoaded("Blizzard_CombatLog", function()
		Module:StyleCombatLog()
	end)
end

-- ---------------------------------------------------------------------------
-- Enable
-- ---------------------------------------------------------------------------

-- Blank the frame's own stock backdrop and border textures. DisableDrawLayer does
-- most of it, but hide the textures directly too so nothing lingers if the Combat
-- Log re-shows them on load.
local function KillFrameTextures(frame)
	for _, region in ipairs({ frame:GetRegions() }) do
		if region.GetObjectType and region:GetObjectType() == "Texture" then
			local layer = region:GetDrawLayer()
			if layer == "BACKGROUND" or layer == "BORDER" then
				region:SetAlpha(0)
				region:Hide()
			end
		end
	end
end

-- Style one window. The frame is passed in for temporary windows, which are found by
-- walking the client's own window list rather than guessed from an index.
function Module:StyleFrame(index, target)
	local frame = target or _G["ChatFrame" .. index]
	if not frame then
		return
	end
	local name = frame:GetName()
	local db = C.Chat
	frame.KKUI_Styled = true

	ApplyFont(frame)

	if not frame.KKUI_Hooked then
		frame.KKUI_Hooked = true
		-- The scroll button strip beside the window.
		local buttonFrame = _G[name .. "ButtonFrame"]
		if buttonFrame then
			buttonFrame:Hide()
			buttonFrame:HookScript("OnShow", buttonFrame.Hide)
		end
		-- Looking at any chat window counts as reading the mentions.
		frame:HookScript("OnEnter", function()
			Module:ClearMentions()
		end)
	end
	if Module.AttachSentLines then
		Module:AttachSentLines(_G[name .. "EditBox"])
	end

	-- frame.oldAlpha is deliberately not seeded here. It is Blizzard's field, and a
	-- value written by us is tainted. FocusGamepad reads it through
	-- FCF_FadeInChatFrame and then activates the chat footer bindings, so with the
	-- Gamepad UI on that one write tainted the gamepad binding state and ended in a
	-- forbidden SetPreferredGamepadInteractTarget call. The fade helpers on this
	-- client already fall back to DEFAULT_CHATFRAME_ALPHA when it is nil.

	-- Blank the stock backdrop and border. The Combat Log re-shows its frame
	-- textures when its addon loads, so re-apply this on every show as well.
	frame:DisableDrawLayer("BACKGROUND")
	frame:DisableDrawLayer("BORDER")
	frame:SetClampRectInsets(0, 0, 0, 0)
	KillFrameTextures(frame)

	if not frame.KKUI_BackdropGuard then
		frame.KKUI_BackdropGuard = true
		frame:HookScript("OnShow", function(self)
			self:DisableDrawLayer("BACKGROUND")
			self:DisableDrawLayer("BORDER")
			KillFrameTextures(self)
		end)
	end

	-- Park the minimal scroll bar and the jump-to-bottom button on the hidden
	-- parent. Scrolling is on the mouse wheel and the side strip has its own
	-- jump-to-newest button, so both are just clutter down the right edge of the
	-- messages. Hiding or zeroing their alpha was not enough, the game fades the
	-- bar back in whenever the mouse is over the chat. On the hidden parent they
	-- are never drawn, and the game's own calls on them still work.
	if frame.ScrollBar then
		frame.ScrollBar:SetParent(K.HiddenParent)
	end
	if frame.ScrollToBottomButton then
		frame.ScrollToBottomButton:SetParent(K.HiddenParent)
	end

	SkinTab(_G[name .. "Tab"])
	SkinEditBox(_G[name .. "EditBox"])

	-- The scroll methods are in the frame's secure mixin, so they run untainted
	-- when called from here.
	if db.MouseWheelScroll then
		frame:SetScript("OnMouseWheel", OnMouseWheel)
		frame:EnableMouseWheel(true)
	end

	Module:ApplyFading(frame)

	-- The side strip carries its own copy button, so the per window one is only
	-- added when the strip is off.
	if db.CopyButton and not db.SideButtons and not frame.KKUI_Copy then
		frame.KKUI_Copy = AddCopyButton(frame)
	end

	-- The Combat Log (window 2) prints a line per event and its text is not player
	-- chat, so the rewrite and the history capture stay off it.
	if name ~= "ChatFrame2" then
		HookShortening(frame)
		if Module.WatchScrolling then
			Module:WatchScrolling(frame)
		end

		if Module.HookHistoryFrame then
			Module:HookHistoryFrame(frame)
		end
	end

	if db.GradientBackdrop then
		if IsPanelStyle() then
			CreatePanel(frame)
		else
			CreateGradient(frame)
		end
	end

	Module:HookHyperlinkFrame(frame)
end

-- The public channels that go to the Trade tab instead of General, by the game's
-- channel ID, with the English name for when it has none. LocalDefense and
-- WorldDefense stay in General. Removing or adding a channel the server does not
-- have is harmless.
local PUBLIC_CHANNELS = {
	{ 2, TRADE or "Trade" },
	{ 1, GENERAL or "General" },
	{ 26, "LookingForGroup" },
	{ 25, "GuildRecruitment" },
	{ 42, "Services" },
}

-- Their names in the client's language, with a set to look one up in.
local function PublicChannels()
	local names, known = {}, {}
	local function Add(name)
		if type(name) == "string" and name ~= "" and not known[strupper(name)] then
			names[#names + 1] = name
			known[strupper(name)] = true
		end
	end
	local shortcut = C_ChatInfo.GetChannelShortcutForChannelID
	for _, channel in ipairs(PUBLIC_CHANNELS) do
		local name = shortcut and shortcut(channel[1])
		Add(name ~= "" and name or channel[2])
	end
	-- Forever's "Trade (Local)". Channel 46 only counts when its name says trade,
	-- since that number was worked out and not read anywhere.
	Add("TradeLocal")
	local localTrade = shortcut and shortcut(46)
	if type(localTrade) == "string" and strfind(localTrade, names[1], 1, true) then
		Add(localTrade)
	end
	return names, known
end

-- The channels the player has in any chat window, besides the public ones. The
-- reset takes every channel out of every window, and a channel in no window is
-- joined but never seen.
local function OwnChannels(public)
	local own, seen = {}, {}
	for i = 1, NUM_FRAMES do
		local raw = { GetChatWindowChannels(i) }
		for j = 1, #raw, 2 do
			local name = raw[j]
			if type(name) == "string" and name ~= "" and not public[strupper(name)] and not seen[strupper(name)] then
				seen[strupper(name)] = true
				own[#own + 1] = name
			end
		end
	end
	return own
end

-- A game setting the player has not touched takes our value, one they chose stays.
local function SetUntouched(cvar, value)
	if GetCVar(cvar) == GetCVarDefault(cvar) then
		SetCVar(cvar, value)
	end
end

-- Blizzard puts its own saved size on the chat text when windows are reset,
-- reused for a whisper, or updated. Every styled window gets ours back.
local function RestoreFonts()
	for _, name in ipairs(_G.CHAT_FRAMES) do
		local frame = _G[name]
		if frame and frame.KKUI_Styled then
			ApplyFont(frame)
		end
	end
end

-- Adds only the groups this client knows, so a group missing on Forever is
-- skipped rather than registered as nothing.
local function AddGroups(frame, groups)
	for _, group in ipairs(groups) do
		if ChatTypeGroup[group] then
			frame:AddMessageGroup(group)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Settings that apply at once
-- ---------------------------------------------------------------------------

-- Set in OnEnable: idle fade as it was at load, since that is what is running,
-- and the parts behind it.
local idleFadeOn, idleGlide, idleWatch
local chatReady = false
local appliedWidth, appliedHeight

local function IdleAlpha()
	return C.Chat.IdleFadeAlpha or 0.25
end

-- Fade idle windows using the built-in fade timers. Skipped when our own idle
-- fade is on, since that dims the whole frame instead of dropping old lines.
function Module:ApplyFading(frame)
	local db = C.Chat
	frame:SetFading(db.Fade and not idleFadeOn)
	if db.Fade then
		frame:SetTimeVisible(db.FadeTime)
	end
end

-- Timestamps through the built-in CVar (24h HH:MM). With the option off, our
-- own format is put back to the game's default, a format the player chose
-- in the game's settings is left alone. The game reads it for each new line.
-- The game offers the same format in its own settings, so what we set is noted per
-- character and only that is taken back.
local stampsSet
function Module:UpdateTimestamps()
	local db = _G.KkthnxUIDB
	local key = type(db) == "table" and K.DropLegacyCharEntry({})
	if C.Chat.Enable and C.Chat.Timestamps then
		SetCVar("showTimestamps", TIMESTAMP_FORMAT)
		stampsSet = true
		if key then
			db.chatTimestamps = db.chatTimestamps or {}
			db.chatTimestamps[key] = true
		end
	elseif stampsSet or (key and db.chatTimestamps and db.chatTimestamps[key]) then
		stampsSet = nil
		if key and db.chatTimestamps then
			db.chatTimestamps[key] = nil
		end
		if GetCVar("showTimestamps") == TIMESTAMP_FORMAT then
			SetCVar("showTimestamps", "none")
		end
	end
end

-- The chat window hangs off the holder by two corners, so sizing the holder
-- sizes the window and everything docked in it.
local function ApplySize()
	local width, height = C.Chat.Width, C.Chat.Height
	if appliedWidth == width and appliedHeight == height then
		return
	end
	appliedWidth, appliedHeight = width, height
	ChatHolder:SetSize(width, height)
	if ChatHolder.KKUI_Mover then
		ChatHolder.KKUI_Mover:SetSize(width, height)
	end
	-- Blizzard re-applies the size it has saved, so that has to match ours.
	if _G.FCF_SavePositionAndDimensions then
		_G.FCF_SavePositionAndDimensions(_G.ChatFrame1)
	end
end

-- The fonts and backdrop of one styled window, with its tab and edit box.
local function ApplyWindow(frame)
	local name, db = frame:GetName(), C.Chat
	ApplyFont(frame)
	Module:ApplyFading(frame)

	local tab = _G[name .. "Tab"]
	local label = TabLabel(tab)
	if label then
		K.SetFont(label, db.FontSize, K.FontOutlineStyle())
	end
	if tab and tab.KKUI_Selector then
		K.SetFont(tab.KKUI_Selector.marked, db.FontSize, K.FontOutlineStyle())
	end
	local editBox = _G[name .. "EditBox"]
	if editBox and editBox.KKUI_Counter then
		K.SetFont(editBox.KKUI_Counter, db.FontSize - 1, K.FontOutlineStyle())
	end

	if frame.KKUI_Gradient then
		K.ShadeGradient(frame.KKUI_Gradient.Shade, db.BackdropAlpha)
	end
	if frame.KKUI_Panel then
		K.ApplyGradient(frame.KKUI_Panel.KKUI_Background, "panel", db.BackdropAlpha)
	end
end

local function ApplyNow()
	ApplySize()
	-- The client's own list, so whisper windows opened later are in it too.
	for _, name in ipairs(_G.CHAT_FRAMES) do
		local frame = _G[name]
		if frame and frame.KKUI_Styled then
			ApplyWindow(frame)
		end
	end
	-- The marks are cut to fit the tab, so they are fitted again for the new font.
	Module:RefreshTabMarkers()
	if idleGlide and not idleWatch.over then
		idleGlide:SetTarget(IdleAlpha())
	end
end

-- Called by the options after a change. A slider calls this on every step, so
-- a burst is applied once a frame.
function Module:ApplySettings()
	if chatReady then
		K.Coalesce("Chat.Settings", 0, ApplyNow)
	end
end

-- One-click chat layout. Reset to a single window,
-- then dock General, Combat Log, Whispers, Trade, and Loot tabs with sensible
-- message groups, and set a few chat CVars. Run from the installer or /kk.
function Module:InstallChat()
	local channels, public = PublicChannels()
	local own = OwnChannels(public)
	FCF_ResetChatWindows()
	FCF_SetLocked(_G.ChatFrame1, true)
	FCF_SetWindowName(_G.ChatFrame1, GENERAL or "General")
	_G.ChatFrame1:Show()

	-- General. Everything but the public chat channels, which get their own tab.
	-- LocalDefense stays here, since a town under attack matters wherever you are
	-- reading.
	_G.ChatFrame1:RemoveAllMessageGroups()
	for _, channel in ipairs(channels) do
		_G.ChatFrame1:RemoveChannel(channel)
	end
	local has = {}
	for _, name in pairs(_G.ChatFrame1.channelList or {}) do
		has[strupper(name)] = true
	end
	for _, name in ipairs(own) do
		if not has[strupper(name)] then
			_G.ChatFrame1:AddChannel(name)
		end
	end
	local general = {
		"SAY",
		"EMOTE",
		"YELL",
		"GUILD",
		"OFFICER",
		"GUILD_DISCORD", -- guild chat relayed from the guild's Discord server
		"GUILD_ACHIEVEMENT",
		"MONSTER_SAY",
		"MONSTER_EMOTE",
		"MONSTER_YELL",
		"MONSTER_WHISPER",
		"MONSTER_BOSS_EMOTE",
		"MONSTER_BOSS_WHISPER",
		"PARTY",
		"PARTY_LEADER",
		"RAID",
		"RAID_LEADER",
		"RAID_WARNING",
		"INSTANCE_CHAT",
		"INSTANCE_CHAT_LEADER",
		"BG_HORDE",
		"BG_ALLIANCE",
		"BG_NEUTRAL",
		"SYSTEM",
		"ERRORS",
		"AFK",
		"DND",
		"IGNORED",
		"ACHIEVEMENT",
		"CHANNEL", -- joined and left channel notices
		"BN_INLINE_TOAST_ALERT", -- Battle.net friends coming online and going offline
		"TARGETICONS", -- raid marker changes
		"PING",
	}
	AddGroups(_G.ChatFrame1, general)

	-- Combat log stays docked as the second tab. The game resets it with gains
	-- and crafting lines too, which the Loot tab now carries, so only the combat
	-- side stays.
	FCF_DockFrame(_G.ChatFrame2)
	FCF_SetLocked(_G.ChatFrame2, true)
	FCF_SetWindowName(_G.ChatFrame2, COMBAT_LOG or "Combat Log")
	_G.ChatFrame2:RemoveAllMessageGroups()
	AddGroups(_G.ChatFrame2, { "COMBAT_MISC_INFO", "PET_INFO" })
	_G.ChatFrame2:Show()

	local whispers = FCF_OpenNewWindow(L["Whispers"])
	FCF_SetLocked(whispers, true)
	FCF_DockFrame(whispers)
	whispers:RemoveAllMessageGroups()
	AddGroups(whispers, { "WHISPER", "BN_WHISPER" })

	-- Trade, General and the other public channels.
	local trade = FCF_OpenNewWindow(L["Trade"])
	FCF_SetLocked(trade, true)
	FCF_DockFrame(trade)
	trade:RemoveAllMessageGroups()
	-- The frame carries the channel methods now, the old global wrappers are deprecated.
	for _, channel in ipairs(channels) do
		trade:AddChannel(channel)
	end

	-- Loot, money, gains, and what you make or open.
	local loot = FCF_OpenNewWindow(L["Loot"])
	FCF_SetLocked(loot, true)
	FCF_DockFrame(loot)
	loot:RemoveAllMessageGroups()
	AddGroups(loot, { "COMBAT_XP_GAIN", "COMBAT_HONOR_GAIN", "COMBAT_FACTION_CHANGE", "LOOT", "CURRENCY", "MONEY", "SKILL", "TRADESKILLS", "OPENING" })

	-- Chat behaviour CVars.
	SetCVar("chatMouseScroll", 1)
	SetUntouched("chatStyle", "im")
	SetUntouched("whisperMode", "inline")

	_G.ChatFrame1:SetUserPlaced(true)
	RestoreFonts()
	K.Print(L["Chat layout applied."])
end

-- Asks first, since the player's own tabs are gone after it. onDone runs once the
-- windows are set up.
function K.InstallChat(onDone)
	K.Confirm(L["Set up the chat windows? This replaces your chat tabs and what each one shows. Channels of your own move to General."], function()
		Module:InstallChat()
		if onDone then
			onDone()
		end
	end)
end

function Module:OnEnable()
	-- Both also take back what they set in the game while the skin is off.
	self:UpdateTimestamps()
	self:UpdateClassColors()
	if not C.Chat.Enable then
		return
	end

	idleFadeOn, chatReady = C.Chat.IdleFade, true

	-- A soft sound on an incoming whisper, throttled so a burst is one chime, and a
	-- taskbar flash so a whisper still lands while the game is in the background.
	-- The game chimes by itself, on the effects channel, for a whisper after five
	-- quiet minutes. Ours stays out of that one, so the first whisper does not
	-- chime twice, unless effects are muted and the game's chime would be silent.
	local constants = _G.ChatFrameConstants
	local gameQuiet = constants and constants.WhisperSoundAlertCooldown or 300
	local lastPlay, lastWhisper = 0, nil
	local function OnWhisper(_, event, ...)
		if K.HidesWhisper(event, ...) then
			return
		end
		local now = GetTime()
		local gameChimes = (not lastWhisper or now > lastWhisper + gameQuiet) and GetCVarBool("Sound_EnableSFX")
		lastWhisper = now
		if not C.Chat.WhisperSound then
			return
		end
		if now - lastPlay > 3 then
			lastPlay = now
			if not gameChimes then
				PlaySound(SOUNDKIT.TELL_MESSAGE, "Master")
			end
		end
		if FlashClientIcon then
			FlashClientIcon()
		end
	end
	self:RegisterEvent("CHAT_MSG_WHISPER", OnWhisper)
	self:RegisterEvent("CHAT_MSG_BN_WHISPER", OnWhisper)

	-- Remove the stock chat clutter around the frames. The quick-join social button
	-- is kept and skinned instead, since hiding it also hides the toasts other
	-- features rely on.
	for _, name in ipairs({
		"ChatFrameMenuButton",
		"ChatFrameChannelButton",
		"ChatFrameToggleVoiceDeafenButton",
		"ChatFrameToggleVoiceMuteButton",
	}) do
		local frame = _G[name]
		if frame then
			frame:Hide()
			frame:HookScript("OnShow", frame.Hide)
		end
	end

	self:SkinSocialButton()

	-- Pin the chat to the bottom-left corner. Edit Mode keeps trying to place it,
	-- so we hook SetPoint and re-apply, guarded against re-entry. The y offset
	-- leaves room for the quick-bar that sits just below the frame.
	-- Edit Mode owns the default chat frame (FCF_RestorePositionAndDimensions
	-- bails out for it). The chat window is not one of Edit Mode's managed
	-- frames on this client (no isManagedFrame), so nothing has to be detached
	-- from a container, and no field is written on ChatFrame1, which secure
	-- gamepad chat focus reads.

	-- A frame of ours that owns the spot, with the chat window stretched across it.
	-- Chasing the chat's own single anchor never held, because the client restores
	-- geometry with SetSize as well as SetPoint and a SetPoint hook cannot see a
	-- resize. Pinned by two opposing corners the size is derived from the anchors
	-- instead of stored on the frame, so a SetSize behind our back changes nothing
	-- on screen and there is only one thing left to defend.
	local bottom = C.Chat.ChatBar and 34 or 6
	local holder = ChatHolder
	holder:ClearAllPoints()
	appliedWidth, appliedHeight = C.Chat.Width, C.Chat.Height
	holder:SetSize(appliedWidth, appliedHeight)
	holder:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 6, bottom)

	-- Edit Mode owns the chat frame's clamp insets and rewrites them on every system
	-- update (a teleport, a layout swap, anything that reapplies the layout), the
	-- chat template is clamped to the screen, and UpdateClampOffsets sets the insets
	-- to the Selection overlay's rect, which reaches 32 out to the left, 32 below
	-- and 60 above the window. The engine then keeps that whole rect on screen, so a
	-- chat sitting closer than that to an edge is pushed in to roughly Blizzard's own
	-- default spot, whatever our anchors say. Insets of zero make the clamp use the
	-- window itself, which is what the anchors describe.
	local function ClearClampInsets()
		local frame = _G.ChatFrame1
		local l, r, t, b = frame:GetClampRectInsets()
		if l ~= 0 or r ~= 0 or t ~= 0 or b ~= 0 then
			local stream = K.Debug and K.Debug.Get("chat")
			if stream then
				stream:Log("clamp insets were %s %s %s %s, cleared", l, r, t, b)
			end
			frame:SetClampRectInsets(0, 0, 0, 0)
		end
	end

	local anchoring
	local function AnchorChat()
		if anchoring then
			return
		end
		anchoring = true
		ClearClampInsets()
		local frame = _G.ChatFrame1
		frame:SetUserPlaced(true)
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
		frame:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, 0)
		anchoring = false

		-- Record the state we actually leave behind. An event snapshot later shows
		-- what survived, which is not the same thing.
		local stream = K.Debug and K.Debug.Get("chat")
		if stream then
			stream:SnapshotSettled(frame, "after AnchorChat")
		end
	end
	AnchorChat()

	-- The function the client calls to put a chat window back where its saved
	-- settings say. It returns early for the default frame, but the call still
	-- happens, so it is the earliest reliable point to re-assert from.
	if _G.FCF_RestorePositionAndDimensions then
		hooksecurefunc("FCF_RestorePositionAndDimensions", AnchorChat)
	end

	-- Moving the holder moves the chat, and the client never touches the holder, so
	-- a dragged position is the one thing here that cannot be fought over.
	K.CreateMover(holder, "Chat", L["Chat"], { "BOTTOMLEFT", UIParent, "BOTTOMLEFT", 6, bottom }, C.Chat.Width, C.Chat.Height)
	hooksecurefunc(_G.ChatFrame1, "SetPoint", AnchorChat)
	-- Re-pin straight after Edit Mode re-applies its own anchor, since that call
	-- puts the window back under the frame manager.
	if _G.ChatFrame1.ApplySystemAnchor then
		hooksecurefunc(_G.ChatFrame1, "ApplySystemAnchor", AnchorChat)
	end
	-- The pass that actually moved the window is EditModeManagerFrame:UpdateLayoutInfo.
	-- It runs on EDIT_MODE_LAYOUTS_UPDATED and whenever the game swaps to an
	-- override layout, which is what a teleport into an instance does. Inside it,
	-- InitSystemAnchors resets every system with ClearAllPoints followed by
	-- SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0), and UpdateSystems then calls
	-- ApplySystemAnchor for each one. ChatFrame1 is an Edit Mode system frame
	-- (EditModeChatFrameSystemTemplate), so it is caught by both.
	--
	-- Hooking UpdateLayoutInfo re-pins once, after the whole layout pass has
	-- finished, so nothing later in the pass can undo it.
	if _G.EditModeManagerFrame then
		hooksecurefunc(_G.EditModeManagerFrame, "UpdateLayoutInfo", AnchorChat)
	end
	-- The call that rewrites the insets. UpdateSystem runs ApplySystemAnchor (hooked
	-- above) and then AnchorSelectionFrame, which lands on this, so the insets are
	-- set after our anchor pass and need clearing again right behind it.
	if _G.ChatFrame1.UpdateClampOffsets then
		hooksecurefunc(_G.ChatFrame1, "UpdateClampOffsets", ClearClampInsets)
	end
	self:RegisterEvent("PLAYER_ENTERING_WORLD", AnchorChat)
	-- A scale change re-derives the window from Blizzard's stored fractions, so it
	-- has to be pinned again afterwards.
	self:RegisterEvent("UI_SCALE_CHANGED", AnchorChat)
	-- The two that were actually letting it drift. Both fire on a zone change and
	-- both run FloatingChatFrame_Update, which re-applies the window geometry the
	-- client has stored. That path resizes as well as moves, so a SetPoint hook
	-- never sees half of it.
	self:RegisterEvent("UPDATE_CHAT_WINDOWS", function()
		AnchorChat()
		-- A frame later, since each window handles the same event for itself.
		K.Coalesce("Chat.Fonts", 0, RestoreFonts)
	end)
	self:RegisterEvent("UPDATE_FLOATING_CHAT_WINDOWS", AnchorChat)

	-- Write the result into Blizzard's own saved chat settings. Without this the
	-- client keeps re-deriving a position from its stored values and we spend the
	-- session correcting it.
	if _G.FCF_SavePositionAndDimensions then
		_G.FCF_SavePositionAndDimensions(_G.ChatFrame1)
	end

	-- Lift the tab dock off the chat frame's top edge so the tabs are not
	-- crammed against the messages. Guarded against the hook re-entering.
	local dock = _G.GeneralDockManager
	if dock then
		local fixing
		local function LiftDock()
			if fixing then
				return
			end
			fixing = true
			dock:ClearAllPoints()
			dock:SetPoint("BOTTOMLEFT", _G.ChatFrame1, "TOPLEFT", 0, 6)
			dock:SetPoint("BOTTOMRIGHT", _G.ChatFrame1, "TOPRIGHT", 0, 6)
			fixing = false
		end
		LiftDock()
		hooksecurefunc(dock, "SetPoint", LiftDock)
	end

	-- Blizzard re-textures tabs on colour/hover updates, keep them blanked and
	-- recolour the label so the selected tab stands out.
	if _G.FCFTab_UpdateColors then
		hooksecurefunc("FCFTab_UpdateColors", function(tab, selected)
			StripTab(tab)
			ColorTab(tab, selected)
		end)
	end

	-- The stripped tab glow was the unread cue, so give that cue back here.
	if _G.FCF_StartAlertFlash then
		hooksecurefunc("FCF_StartAlertFlash", TabAlertStart)
	end
	if _G.FCF_StopAlertFlash then
		hooksecurefunc("FCF_StopAlertFlash", TabAlertStop)
	end


	-- The Combat Log lives in a load-on-demand addon (Blizzard_CombatLog) that only
	-- loads the first time its tab is opened, well after we skin the chat. So its
	-- quick-filter bar and the combat-log frame's own washed background do not exist
	-- yet here. Defer that work until the addon loads.
	self:SetupCombatLog()

	for i = 1, NUM_FRAMES do
		self:StyleFrame(i)
	end

	-- Style temporary (whisper) windows and permanent ones the user opens, as they
	-- appear. A post-hook cannot read the window the call returned, and
	-- FCF_GetCurrentChatFrame only tracks the window under an FCF config action, so
	-- instead walk the client's list of windows and style any we have not seen. The
	-- walk is cheap and a styled window is flagged, so repeat calls do nothing.
	local function StyleNewWindows()
		RestoreFonts()
		local list = _G.CHAT_FRAMES
		if list then
			for _, frameName in ipairs(list) do
				local frame = _G[frameName]
				if frame and not frame.KKUI_Styled then
					Module:StyleFrame(frame:GetID(), frame)
				end
			end
		else
			for i = NUM_FRAMES + 1, NUM_FRAMES + 10 do
				local frame = _G["ChatFrame" .. i]
				if frame and not frame.KKUI_Styled then
					Module:StyleFrame(i, frame)
				end
			end
		end
	end
	hooksecurefunc("FCF_OpenTemporaryWindow", StyleNewWindows)
	if _G.FCF_OpenNewWindow then
		hooksecurefunc("FCF_OpenNewWindow", StyleNewWindows)
	end

	-- Link URLs in chat text through a filter, and open a copy box when one of our
	-- links is clicked.
	for _, event in ipairs(URL_EVENTS) do
		ChatFrameUtil.AddMessageEventFilter(event, URLFilter)
	end
	-- A registered handler answers the click as handled, so SetItemRef stops
	-- there. A plain hook ran after SetItemRef had already opened an empty
	-- ItemRefTooltip for a link type the client did not know.
	local LinkUtil = LinkUtil
	if LinkUtil and LinkUtil.RegisterLinkHandler and LinkProcessorResponse then
		if not LinkUtil.IsLinkHandlerRegistered("kkurl") then
			LinkUtil.RegisterLinkHandler("kkurl", function(link)
				local url = link:match("^kkurl:(.+)")
				if url then
					ShowURL(url)
				end
				return LinkProcessorResponse.Handled
			end)
		end
	else
		hooksecurefunc("SetItemRef", function(link)
			local url = link:match("^kkurl:(.+)")
			if url then
				ShowURL(url)
			end
		end)
	end

	self:EnableHyperlinkTooltips()
	if C.Chat.ChatBar then
		self:CreateChatBar()
	end
	if C.Chat.SideButtons then
		self:CreateSideButtons()
	end
	-- Every filter is added once, in this order, and reads its own option on each
	-- line, so a toggle works at once and never changes the order they run in.
	self:EnableFilter()
	self:EnableFleeFilter()
	self:EnableAwayFilter()
	if C.Chat.SkinBubbles then
		self:SetupBubbles()
	end
	if self.SetupLinkInfo then
		self:SetupLinkInfo()
	end
	if self.SetupKeywords then
		self:SetupKeywords()
	end
	if self.SetupMentions then
		self:SetupMentions()
	end
	if self.SetupEmojis then
		self:SetupEmojis()
	end
	if self.SetupExtras then
		self:SetupExtras()
	end
	if self.SetupHistory then
		self:SetupHistory()
	end
	if self.SetupLeaveChannel then
		self:SetupLeaveChannel()
	end

	-- Idle fade. Dim the whole chat to a resting alpha when the mouse is away and
	-- lift it back on hover or while the edit box is focused. Only our own frames
	-- are faded (the message frame and the channel bar) - the tab dock is left to
	-- Blizzard, since writing tab alpha taints the dock update on 12.1.
	if C.Chat.IdleFade then
		-- Every docked window gets the same alpha, since each tab is its own frame and
		-- only one is on screen. Hover is read off the tab you are looking at, so a
		-- window pulled out of the dock is left at full alpha.
		local main = _G.ChatFrame1
		local windows = {}
		for i = 1, NUM_FRAMES do
			windows[#windows + 1] = _G["ChatFrame" .. i]
		end
		local bar = C.Chat.ChatBar and _G.KKUI_ChatBar
		local function IsDocked(f)
			return f == main or f.isDocked
		end
		local STEP = 3 -- alpha per second
		local lastShown
		-- The glide keeps the alpha it set, not read back. GetAlpha returns a
		-- rounded value, so a resting alpha like 0.25 never compared equal and
		-- every chat window was set again on every frame while idle. It only runs
		-- while the alpha is moving.
		local glide = K.NewGlide(function(alpha)
			for _, f in ipairs(windows) do
				if IsDocked(f) then
					f:SetAlpha(alpha)
				end
			end
			if bar then
				bar:SetAlpha(alpha)
			end
			lastShown = nil
		end, STEP, main:GetAlpha())

		-- Hover through the shared poll (Core/HoverWatch.lua). A focused edit box,
		-- the tab you are looking at, the tab dock and the channel bar all count.
		idleGlide = glide
		idleWatch = K.WatchHover(function()
			-- The box being typed in, a whisper window's too.
			local editBox = ChatFrameUtil.GetActiveWindow()
			if editBox and editBox:HasFocus() then
				return true
			end
			local shown = _G.SELECTED_DOCK_FRAME or main
			if shown:IsMouseOver() or (dock and dock:IsMouseOver()) then
				return true
			end
			return _G.KKUI_ChatBar and _G.KKUI_ChatBar:IsMouseOver() or false
		end, function(over)
			glide:SetTarget(over and 1 or IdleAlpha())
		end, function()
			-- A window pulled out of the dock stays at full alpha.
			for _, f in ipairs(windows) do
				if not IsDocked(f) and f:GetAlpha() ~= 1 then
					f:SetAlpha(1)
				end
			end
			-- A temporary window (a whisper tab) sits past the permanent ones, and
			-- one selected again may still hold the alpha it was left at. Set once
			-- per tab change or alpha step, not on every pass.
			local shown = _G.SELECTED_DOCK_FRAME or main
			if shown ~= main and lastShown ~= shown then
				lastShown = shown
				shown:SetAlpha(glide.current)
			end
		end)
	end
end
