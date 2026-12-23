--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Core.lua
	Purpose:
		Skins every chat window, including ones created after login: edit box,
		tabs, font, mouse wheel scrolling, short channel tags, clickable URLs and
		the copy window. It also pins the main window against Edit Mode and sets
		up the tab layout that the installer offers.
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

-- Written to the showTimestamps CVar.
local TIMESTAMP_FORMAT = "%H:%M "

local NUM_FRAMES = Constants.ChatFrameConstants.MaxChatWindows

-- Edit Mode saves the chat anchor by frame name and re-applies it on
-- EDIT_MODE_LAYOUTS_UPDATED, before PLAYER_LOGIN. The holder has to exist at file
-- load, or the client logs "Couldn't find region named KKUI_ChatHolder". OnEnable
-- places it.
local ChatHolder = CreateFrame("Frame", "KKUI_ChatHolder", UIParent)
ChatHolder:SetSize(1, 1)
ChatHolder:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 6, 6)

-- The colored lines of the Gradient style fade out, so they have no end to round.
Module.HAIRLINE = 2

-- The Gradient style: a fade from dark on the left to clear on the right, with a
-- class-colored line on the top and bottom. On a low frame, so messages draw over
-- it.
local function CreateGradient(frame)
	if frame.KKUI_Gradient then
		return frame.KKUI_Gradient
	end
	local color = K.ClassColor

	-- Anchored to the frame's background region. The Combat Log's quick-filter
	-- bar pushes the frame's top down, and Blizzard sizes the region to cover
	-- that bar too.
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
	top:SetHeight(Module.HAIRLINE)
	top:SetPoint("TOPLEFT")
	top:SetPoint("TOPRIGHT")
	top:SetColorTexture(1, 1, 1)
	K.FadeGradient(top, color.r, color.g, color.b, K.GradientAlpha.line)

	local bottom = holder:CreateTexture(nil, "ARTWORK")
	bottom:SetHeight(Module.HAIRLINE)
	bottom:SetPoint("BOTTOMLEFT")
	bottom:SetPoint("BOTTOMRIGHT")
	bottom:SetColorTexture(1, 1, 1)
	K.FadeGradient(bottom, color.r, color.g, color.b, K.GradientAlpha.line)

	frame.KKUI_Gradient = holder
	return holder
end

-- Panel backdrop

-- The window, edit box, side buttons and channel bar wear the gradient fill and
-- border of the rest of the UI. The window panel covers the background region and
-- sits below the chat, so the messages draw over it.
local function IsPanelStyle()
	return C.Chat.Style == "Panel"
end
Module.IsPanelStyle = IsPanelStyle

-- Fill alpha of the small panels, the same as the social button's.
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

-- Kept here so no field is written on Blizzard's edit box.
local editBorders = setmetatable({}, { __mode = "k" })

local function ApplyFont(frame)
	local db = C.Chat
	local font = K.GetFont(db.Font)
	local flag = db.FontOutline and "OUTLINE" or ""
	frame:SetFont(font, db.FontSize, flag)
	frame:SetShadowColor(0, 0, 0, 1)
	frame:SetShadowOffset(1, -1)
end

-- Edit box

-- Tint the box to the channel you are typing in, from Blizzard's ChatTypeInfo. A
-- numbered channel has its own CHANNEL<n> entry. The class color is the fallback.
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
		K.SetBorderColor(border, color.r, color.g, color.b, 1)
		return
	end
	for _, line in ipairs(lines) do
		K.FadeGradient(line, color.r, color.g, color.b, K.GradientAlpha.line)
	end
end

-- Characters left

-- The count of what is left to type warms from gray through gold to red. The
-- limit is the box's visible byte limit (255 for chat): an item link costs its
-- name, not its link code, and an accented letter costs its two or three bytes.

local COUNTER_ROOM = 30 -- right inset kept clear of typed text for the count
local WARN_AT = 60 -- the count starts warming up from here

-- Color codes, links and texture tags take no room.
local function VisibleBytes(text)
	text = gsub(text, "|c%x%x%x%x%x%x%x%x", "")
	-- Named colors, such as the |cnIQ4: quality token newer clients write.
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

	-- Blizzard shows the Focus textures when the box activates. Left in place,
	-- that glow ghosts over the tabs on a tab switch.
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
		-- keepOffFrame, since the edit box is a Blizzard frame.
		K.CreateGradientBackground(editBox, Module.PANEL_ALPHA, true)
		editBorders[editBox] = K.CreateBorder(editBox, nil, nil, true)
	else
		-- The gradient of the chat and channel bar. ColorEditBox tints the
		-- hairlines.
		local grad = editBox:CreateTexture(nil, "BACKGROUND")
		grad:SetAllPoints()
		grad:SetColorTexture(1, 1, 1)
		K.ShadeGradient(grad)
		editBox.KKUI_Lines = {}
		for _, edge in ipairs({ "TOP", "BOTTOM" }) do
			local line = editBox:CreateTexture(nil, "ARTWORK")
			line:SetHeight(Module.HAIRLINE)
			line:SetPoint(edge .. "LEFT")
			line:SetPoint(edge .. "RIGHT")
			line:SetColorTexture(1, 1, 1)
			editBox.KKUI_Lines[#editBox.KKUI_Lines + 1] = line
		end
	end

	-- Left/right arrows move the cursor instead of cycling chat channels.
	editBox:SetAltArrowKeyMode(false)
	editBox:SetClampedToScreen(true)

	-- Re-applied on every focus, since a tab switch can re-anchor the box.
	local parent = _G[fullName:gsub("EditBox", "")]
	local function Reposition(self)
		if not parent then
			return
		end
		self:ClearAllPoints()
		if panel then
			-- Blizzard runs the background region 15px past the frame on the
			-- right for the scroll bar, so the box is anchored to that region. It
			-- sits 6px higher than the Gradient one, since its border reaches
			-- down toward the tab labels.
			local region = BackdropRegion(parent)
			self:SetPoint("BOTTOMLEFT", region, "TOPLEFT", 0, 29)
			self:SetPoint("BOTTOMRIGHT", region, "TOPRIGHT", 0, 29)
		else
			-- 4px left, as far as the chat and bar gradients reach past the
			-- frame.
			self:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", -4, 26)
			self:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", 0, 26)
		end
		self:SetHeight(22)
	end
	Reposition(editBox)

	-- The box shows only while it has focus. A tab click fades the alpha of an
	-- already-shown box up with no OnShow or focus event, so SetAlpha itself is
	-- hooked. Our own focus-in alpha passes because the box holds focus by then.
	editBox:SetAlpha(0)
	editBox:EnableMouse(false)
	hooksecurefunc(editBox, "SetAlpha", function(self, alpha)
		if alpha > 0 and not self:HasFocus() then
			self:SetAlpha(0)
		end
	end)
	-- Runs on a channel switch, a tab change and the reply cycle. Hooked on the
	-- instance because the global ChatEdit_UpdateHeader is gone in 12.x.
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

-- Tabs

-- Blizzard re-applies tab textures all the time (FCFTab_UpdateColors, hover), so
-- every texture on the tab is blanked rather than named ones.
local function StripTab(tab)
	-- The selected tab's underline is ours and lives on the tab too.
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

local SELECTOR_MARKS = {
	Arrows = { ">", "<" },
	Brackets = { "[", "]" },
}

local function TabLabel(tab)
	return tab and (tab.Text or (tab.GetName and _G[tab:GetName() .. "Text"]))
end

-- Tabs after the Combat Log share what is left of the dock and can be narrower
-- than their name. The marked copy has no width of its own and would spill past
-- the tab, so the name is shortened until both marks fit.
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

-- The marked name is one string drawn over the hidden label, so the font spaces
-- the marks like any other letter. The label keeps its own text, so Blizzard
-- still sizes and renames the tab.
local function SelectorMarks(tab, text)
	local marks = tab.KKUI_Selector
	if marks then
		return marks
	end
	local marked = tab:CreateFontString(nil, "OVERLAY")
	K.SetFont(marked, C.Chat.FontSize, K.FontOutlineStyle())
	marked:SetPoint("CENTER", text, "CENTER", 0, 0)
	-- The line spans the label, not the tab.
	local line = tab:CreateTexture(nil, "OVERLAY")
	K.StyleLine(line, 1, 1, 1)
	line:SetPoint("TOPLEFT", text, "BOTTOMLEFT", -1, -3)
	line:SetPoint("TOPRIGHT", text, "BOTTOMRIGHT", 1, -3)
	marks = { marked = marked, line = line }
	tab.KKUI_Selector = marks
	return marks
end

local function MarkTab(tab, selected)
	local style = C.Chat.TabSelector
	local text = TabLabel(tab)
	-- Marks are made only once a style needs them.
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
		-- The dock colors a tab before it sizes it, so the marks are fitted again
		-- at the new width.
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
		marks.line:SetVertexColor(color.r, color.g, color.b, 0.9)
	end
	marks.line:SetShown(underline)
end

-- Blizzard passes the selected flag to FCFTab_UpdateColors, which this follows.
local function ColorTab(tab, selected)
	local text = TabLabel(tab)
	if not text then
		return
	end
	MarkTab(tab, selected)
	-- The flash hooks read this to restore the right color. A tab that is still
	-- alerting keeps its alert color.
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

-- Blanking the tab textures also removes the glow for a new message, so the label
-- turns orange until the tab is read.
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

-- For a change of the marker style in the options.
function Module:RefreshTabMarkers()
	for i = 1, NUM_FRAMES do
		local tab = _G["ChatFrame" .. i .. "Tab"]
		if tab and tab.KKUI_Selected ~= nil then
			MarkTab(tab, tab.KKUI_Selected)
		end
	end
end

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

-- Channel shortening

-- The tag is shortened after the line is stored. A replaced frame.AddMessage
-- would taint the rest of Blizzard's chat handler (sound, reply target, text to
-- speech). hooksecurefunc runs after the original call, so the handler stays
-- clean.

-- The leader variants share the plain token (party leader is
-- |Hchannel:PARTY|h[Party Leader]|h), so labels are read from the client's own
-- format strings, which works in any locale.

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
	-- [5. General] becomes [5].
	text = gsub(text, "(|Hchannel:channel:%d+|h)%[(%d+)%. [^%]]+%]|h", "%1[%2]|h")
	-- [Party Leader] becomes [PL].
	return (gsub(text, "|Hchannel:(%u[%u_]+)|h%[([^%]]+)%]|h", ShortTag))
end

Module.ShortenLine = ShortenLine

-- True when any of the name extras in Extras.lua is on.
function Module.DecoratesNames()
	local db = C.Chat
	return db.NameLevels or db.NameClassIcon or db.NameRaceIcon
end

-- Channel tags, name extras and coin icons share one rewrite: with separate
-- hooks, each would compare against a line the other had already changed.
local function RewriteLine(text)
	if C.Chat.ShortenChannels and text:find("|Hchannel:", 1, true) then
		text = ShortenLine(text)
	end
	if Module.DecoratesNames() and Module.DecorateNames and not Module.historyRestoring then
		text = Module.DecorateNames(text)
	end
	-- Another addon's print goes straight to AddMessage, past the message filter
	-- that swaps coins in game lines.
	if C.Chat.CoinIcons and Module.CoinMarkup then
		text = Module.CoinMarkup(text)
	end
	return text
end

local function ShortenNewest(frame, text)
	-- A secret line can be neither read nor compared.
	if type(text) ~= "string" or IsSecret(text) then
		return
	end
	if not (text:find("|Hchannel:", 1, true) or text:find("|Hplayer:", 1, true) or (C.Chat.CoinIcons and (text:find("|T", 1, true) or text:find("|A", 1, true)))) then
		return
	end
	local buffer = frame.historyBuffer
	local entry = buffer and buffer:GetEntryAtIndex(1)
	local message = entry and entry.message
	-- Only the entry this call stored. The secret test comes first, since
	-- comparing a secret errors.
	if IsSecret(message) or not message or message ~= text then
		return
	end
	local short = RewriteLine(text)
	if short == text then
		return
	end
	-- TransformMessages is a secure method that builds the new entry itself.
	-- Writing entry.message would taint a field the chat frame's OnUpdate reads
	-- on every redraw. An older entry with the same text gets the same rewrite.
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

-- Class colored names

-- Blizzard's own class coloring per chat type, so no message is parsed.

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
-- The CHANNEL group only holds the join and leave notices. Speech in a channel
-- takes the setting of that channel's number.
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

-- The game saves these settings itself, so turning the option off has to switch
-- them back. That is done once per character, so a player with the option off can
-- still color a chat type in the game's settings.
function Module:UpdateClassColors()
	local enabled = C.Chat.Enable
	local on = enabled and C.Chat.ClassColorNames and true or false
	local db = _G.KkthnxUIDB
	local key = type(db) == "table" and K.DropLegacyCharEntry({})
	-- With the chat skin off, only our own change is taken back.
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

-- Clickable URLs

-- Links are wrapped in a custom hyperlink. A click opens a small box with the URL
-- selected for copying.

local URL_PATTERNS = {
	"%f[%a]https?://%S+", -- scheme://...
	"%f[%w]www%.[%w_.%-]+%.%a%a+%S*", -- www.something.tld
}

-- Endings taken as a web address without www. or a scheme. The second list holds
-- short words people type after a full stop without a space, so those need a path
-- too: discord.gg/abc links, "wp.gg" does not.
local BARE_ENDINGS = { com = true, net = true, org = true, io = true, tv = true, dev = true, info = true, eu = true, uk = true, de = true, fr = true, ru = true, cn = true }
local PATH_ENDINGS = { gg = true, be = true, me = true, co = true, app = true, gl = true, ly = true, to = true, us = true, link = true, live = true, shop = true, site = true, online = true }

-- The next address without www. or a scheme, such as wowhead.com. An e-mail
-- address is passed over, and so is "IF.Net", a missing space before a new
-- sentence.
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

-- Four numbers up to 255 with an optional :port. A longer dotted run such as a
-- game build (1.60.1.71139) and a number joined to a word (v1.15.4.56) are passed
-- over.
local function FindIP(text, init)
	while true do
		local s, e, a, b, c, d = text:find(IP_QUAD, init)
		if not s then
			return nil
		end
		if (s == 1 or not text:sub(s - 1, s - 1):find("[%w%.]")) and not text:find("^%.%d", e + 1) and tonumber(a) <= 255 and tonumber(b) <= 255 and tonumber(c) <= 255 and tonumber(d) <= 255 then
			local _, portEnd = text:find("^:%d+", e + 1)
			return s, portEnd or e
		end
		init = s + 1
	end
end

-- Returns the start and end of the earliest link from pos.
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

-- A cheap test, so ordinary lines never reach the matching loop.
local function MayHaveURL(text)
	return text:find("://", 1, true) or text:find("www.", 1, true) or text:find("%w%.%a%a") or text:find("%d%.%d+%.%d+%.%d")
end

-- One pass that takes the earliest match of any pattern. Run one after another, a
-- later pattern would match inside a link already written. A match stops at an
-- escape sequence and sheds trailing punctuation.
local function LinkURLs(text)
	-- A secret string cannot be indexed or searched.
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
			-- Nothing usable, so step past it to keep the loop moving.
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

-- Runs fn over the text outside hyperlinks. Item and player links carry text and
-- data a rewrite must never change. Shared with the keyword highlighter.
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

-- What a rewrite steps over. A raid icon is still written {skull} here, and the
-- game draws it only while the word is untouched. The digits of a color code read
-- as letters.
local CODES = { "^{[^{}%s]+}", "^|c%x%x%x%x%x%x%x%x", "^|cn[^:|]+:", "^|r" }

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

-- A message event filter sees the spoken text before the client adds the player
-- link and channel tag, and keeps our code out of the client's AddMessage call.
-- Blizzard runs it once per window.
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

local urlBox
local function ShowURL(url)
	if not urlBox then
		urlBox = CreateFrame("EditBox", "KKUI_ChatURLBox", UIParent, "InputBoxTemplate")
		urlBox:SetSize(360, 24)
		urlBox:SetPoint("CENTER")
		urlBox:SetFrameStrata("DIALOG")
		urlBox:SetAutoFocus(true)
		-- Hiding drops focus too. The box closes on Ctrl+C, and typing over the
		-- address puts it back.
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

-- Copy window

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
	-- Escape closes the window. The focused edit box handles Escape itself.
	_G.tinsert(_G.UISpecialFrames, "KKUI_ChatCopy")

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)
	K.SkinCloseButton(close)

	local scroll = CreateFrame("ScrollFrame", "KKUI_ChatCopyScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 10, -30)
	scroll:SetPoint("BOTTOMRIGHT", -28, 10)
	K.SkinScrollBar(scroll.ScrollBar)

	-- A fixed size that fills the scroll viewport. The hit rect follows the
	-- scroll offset, so clicks land on the visible part.
	local edit = CreateFrame("EditBox", nil, frame)
	edit:SetMultiLine(true)
	edit:SetMaxLetters(0)
	edit:SetAutoFocus(false)
	edit:EnableMouse(true)
	edit:SetFontObject(ChatFontNormal)
	edit:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])
	-- The window is built on the first click and has no layout yet, so
	-- scroll:GetWidth() would be 0. This is the 700 wide frame minus the insets.
	edit:SetWidth(662)
	edit:SetHeight(360)
	edit:SetScript("OnEscapePressed", function()
		frame:Hide()
	end)
	-- userInput is nil when the text is set from code. Then the newest lines
	-- show.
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
-- box given one refuses the whole text. The BattleTag from the link's account ID
-- stands in.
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

-- Drop textures and atlases, keep the color.
local function CleanMessage(msg, r, g, b)
	-- Emoji and coin icons go back to text.
	if Module.RestoreEmojis then
		msg = Module.RestoreEmojis(msg)
	end
	if Module.RestoreCoins then
		msg = Module.RestoreCoins(msg)
	end
	-- Matched to the nearest closing code: a texture without a size has no colon,
	-- and the match would run on to a later one.
	msg = gsub(msg, "|T.-|t", "")
	msg = gsub(msg, "|A.-|a", "")
	-- The link data holds a protected name too, so only the link's text stays.
	msg = gsub(msg, "|HBNplayer:(.-)|h(.-)|h", UnprotectBNLink)
	msg = gsub(msg, "|K[^|]*|k", "?")
	return K.RGBToHex(r or 1, g or 1, b or 1) .. msg .. "|r"
end

-- The words on screen in lower case, without color codes, link data or icons.
local function PlainText(msg)
	-- Coin icons stand for words, so "/find gold" still finds money lines.
	if Module.RestoreCoins then
		msg = Module.RestoreCoins(msg)
	end
	msg = gsub(msg, "|c%x%x%x%x%x%x%x%x", "")
	-- Named colors, such as |cnIQ4:.
	msg = gsub(msg, "|cn[^:]+:", "")
	msg = gsub(msg, "|r", "")
	msg = gsub(msg, "|H.-|h", "")
	msg = gsub(msg, "|h", "")
	msg = gsub(msg, "|T.-|t", "")
	msg = gsub(msg, "|A.-|a", "")
	return K.Lower(msg)
end

-- With a search word only matching lines are shown, and the title gives the word
-- and the number of lines.
function Module:CopyChat(chatFrame, search)
	if not self.copyFrame then
		self:CreateCopyWindow()
	end
	chatFrame = chatFrame or _G.SELECTED_DOCK_FRAME or _G.SELECTED_CHAT_FRAME or _G.ChatFrame1
	local needle = search and search ~= "" and K.Lower(search) or nil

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

-- Social button

-- The quick-join button is moved above the chat. Hiding it would also hide the
-- toasts other features fire.

-- The button, the Battle.net toast and the other chat alerts are one stack the
-- game owns (ChatAlertFrame) and re-anchors from its base on every alert. So the
-- base is moved, never the button. The stock base sits on the chat's button
-- strip, off screen left of the window.

-- The icon art has some clear space of its own, so the right side gets a little
-- more to make both edges look even.
local SOCIAL_ICON = 24
local SOCIAL_ICON_X = 0
-- The art sits a pixel low in its box.
local SOCIAL_ICON_Y = 1
local SOCIAL_TEXT_GAP = 0
-- The icon is raised a pixel, so the count is lowered to meet its middle.
local SOCIAL_TEXT_Y = -1
local SOCIAL_RIGHT = 5

-- The width follows the count's text, so one to three digits keep the same space
-- on both sides.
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

	-- Icon and count side by side: a 24px square leaves no room for two digits.
	button:SetHeight(24)
	local alerts = _G.ChatAlertFrame
	if alerts then
		alerts:ClearAllPoints()
		alerts:SetPoint("BOTTOMLEFT", _G.ChatFrame1, "TOPLEFT", 0, 60)
		if alerts.UpdateAnchors then
			alerts:UpdateAnchors()
		end
	end

	-- Blizzard's code only swaps the atlas of these regions and animates their
	-- alpha. Nothing shows or hides them, so one Hide lasts. The group toast
	-- (Toast, Toast2) stays, since it announces a joinable group.
	for _, key in next, { "FriendsButton", "QueueButton", "FlashingLayer", "QueueCount" } do
		local region = button[key]
		if region then
			region:Hide()
		end
	end

	-- On a frame above the button. It takes no mouse input, so the button keeps
	-- its clicks.
	if not button.KKUI_Skin then
		local skin = CreateFrame("Frame", nil, button)
		skin:SetAllPoints(button)
		skin:SetFrameLevel(button:GetFrameLevel() + 5)
		K.CreateGradientBackground(skin, 0.85)
		K.CreateBorder(skin)

		local icon = skin:CreateTexture(nil, "ARTWORK")
		icon:SetPoint("LEFT", skin, "LEFT", SOCIAL_ICON_X, SOCIAL_ICON_Y)
		icon:SetAtlas("friends-icon-tab-friends", false)
		icon:SetSize(SOCIAL_ICON, SOCIAL_ICON)

		-- Blizzard's highlight is on the button, under our overlay, so hover and
		-- press are drawn here and follow the button's mouse. A disabled button,
		-- while a full screen panel is open, does not light.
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
		-- The HIGHLIGHT layer only draws on a frame that takes the mouse, and the
		-- overlay does not. Under the count (OVERLAY 7).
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

		-- On the overlay, so the count draws over our skin.
		if button.FriendCount then
			button.FriendCount:SetParent(skin)
			button.FriendCount:ClearAllPoints()
			-- One anchor, so the text sizes itself. Pinned on both sides it is
			-- squeezed to 19px and cut to "...".
			button.FriendCount:SetPoint("LEFT", icon, "RIGHT", SOCIAL_TEXT_GAP, SOCIAL_TEXT_Y)
			button.FriendCount:SetWordWrap(false)
			-- White, not gold: the icon is already yellow.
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

-- Combat log

-- The addon shows the frame's own background again when it loads, so the frame is
-- styled a second time here.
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

	-- Loading the addon calls FCF_SetWindowAlpha on this frame, which shows the
	-- stock backdrop and border behind our gradient again.
	self:StyleFrame(2)
end

function Module:SetupCombatLog()
	K.OnAddOnLoaded("Blizzard_CombatLog", function()
		Module:StyleCombatLog()
	end)
end

-- Window style

-- DisableDrawLayer does most of this. The Combat Log shows its textures again on
-- load, so they are hidden directly too.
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

-- Temporary windows are passed in as target, since their index cannot be guessed.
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

	-- frame.oldAlpha is left alone: it is Blizzard's field and our value would be
	-- tainted. With the Gamepad UI on, FocusGamepad reads it through
	-- FCF_FadeInChatFrame before it activates bindings, which ends in a forbidden
	-- SetPreferredGamepadInteractTarget call. The fade helpers fall back to
	-- DEFAULT_CHATFRAME_ALPHA when it is nil.

	-- The Combat Log shows its textures again when its addon loads, so this is
	-- repeated on every show.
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

	-- Scrolling is on the mouse wheel and the side strip has its own button for
	-- the newest line. The game fades the bar back in when the mouse is over the
	-- chat, so hiding it does not last. On the hidden parent nothing draws and
	-- the game's own calls still work.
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

	-- The side strip has its own copy button.
	if db.CopyButton and not db.SideButtons and not frame.KKUI_Copy then
		frame.KKUI_Copy = AddCopyButton(frame)
	end

	-- The Combat Log (window 2) prints a line per event and none of it is player
	-- chat, so the rewrite and the history stay off it.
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

-- The public channels for the Trade tab, by the game's channel ID, with the
-- English name for when it has none. LocalDefense and WorldDefense stay in
-- General. Adding or removing a channel the server lacks is harmless.
local PUBLIC_CHANNELS = {
	{ 2, TRADE or "Trade" },
	{ 1, GENERAL or "General" },
	{ 26, "LookingForGroup" },
	{ 25, "GuildRecruitment" },
	{ 42, "Services" },
}

-- Returns the names in the client's language and a set to look one up in.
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
	-- Forever's "Trade (Local)". Channel 46 is inferred, not documented, so it
	-- only counts when its name says trade.
	Add("TradeLocal")
	local localTrade = shortcut and shortcut(46)
	if type(localTrade) == "string" and strfind(localTrade, names[1], 1, true) then
		Add(localTrade)
	end
	return names, known
end

-- Channels in any chat window besides the public ones. The reset takes every
-- channel out of every window, and a channel in no window is joined but never
-- seen.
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

-- A CVar the player has changed stays as it is.
local function SetUntouched(cvar, value)
	if GetCVar(cvar) == GetCVarDefault(cvar) then
		SetCVar(cvar, value)
	end
end

-- Blizzard puts its saved font size back when windows are reset, reused for a
-- whisper or updated.
local function RestoreFonts()
	for _, name in ipairs(_G.CHAT_FRAMES) do
		local frame = _G[name]
		if frame and frame.KKUI_Styled then
			ApplyFont(frame)
		end
	end
end

-- A group this client does not know is skipped.
local function AddGroups(frame, groups)
	for _, group in ipairs(groups) do
		if ChatTypeGroup[group] then
			frame:AddMessageGroup(group)
		end
	end
end

-- Live settings

-- idleFadeOn keeps the option as it was at load, since that is what is running.
local idleFadeOn, idleGlide, idleWatch
local chatReady = false
local appliedWidth, appliedHeight

local function IdleAlpha()
	return C.Chat.IdleFadeAlpha or 0.25
end

-- The built-in fade drops old lines. It stays off while the idle fade dims the
-- whole frame.
function Module:ApplyFading(frame)
	local db = C.Chat
	frame:SetFading(db.Fade and not idleFadeOn)
	if db.Fade then
		frame:SetTimeVisible(db.FadeTime)
	end
end

-- The game reads this CVar for each new line and offers the same format in its
-- own settings. What we set is noted per character, and only that is taken back.
-- A format the player chose stays.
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

-- The chat window hangs off the holder by two corners, so sizing the holder sizes
-- the window and everything docked in it.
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
	-- Blizzard re-applies its saved size, so that has to match ours.
	if _G.FCF_SavePositionAndDimensions then
		_G.FCF_SavePositionAndDimensions(_G.ChatFrame1)
	end
end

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
	-- The client's own list, so whisper windows opened later are in it.
	for _, name in ipairs(_G.CHAT_FRAMES) do
		local frame = _G[name]
		if frame and frame.KKUI_Styled then
			ApplyWindow(frame)
		end
	end
	-- The marks are cut to fit the tab, so the new font needs a new fit.
	Module:RefreshTabMarkers()
	if idleGlide and not idleWatch.over then
		idleGlide:SetTarget(IdleAlpha())
	end
end

-- A slider calls this on every step, so a burst is applied once a frame.
function Module:ApplySettings()
	if chatReady then
		K.Coalesce("Chat.Settings", 0, ApplyNow)
	end
end

-- Resets to one window, then docks General, Combat Log, Whispers, Trade and Loot
-- tabs with their message groups and sets a few chat CVars.
function Module:InstallChat()
	local channels, public = PublicChannels()
	local own = OwnChannels(public)
	FCF_ResetChatWindows()
	FCF_SetLocked(_G.ChatFrame1, true)
	FCF_SetWindowName(_G.ChatFrame1, GENERAL or "General")
	_G.ChatFrame1:Show()

	-- General takes everything but the public channels. LocalDefense stays here,
	-- since a town under attack matters wherever you are reading.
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

	-- The game resets this tab with gains and crafting lines, which the Loot tab
	-- carries, so only the combat groups stay.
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

	local trade = FCF_OpenNewWindow(L["Trade"])
	FCF_SetLocked(trade, true)
	FCF_DockFrame(trade)
	trade:RemoveAllMessageGroups()
	-- The global channel functions are deprecated in favor of these methods.
	for _, channel in ipairs(channels) do
		trade:AddChannel(channel)
	end

	local loot = FCF_OpenNewWindow(L["Loot"])
	FCF_SetLocked(loot, true)
	FCF_DockFrame(loot)
	loot:RemoveAllMessageGroups()
	AddGroups(loot, { "COMBAT_XP_GAIN", "COMBAT_HONOR_GAIN", "COMBAT_FACTION_CHANGE", "LOOT", "CURRENCY", "MONEY", "SKILL", "TRADESKILLS", "OPENING" })

	SetCVar("chatMouseScroll", 1)
	SetUntouched("chatStyle", "im")
	SetUntouched("whisperMode", "inline")

	_G.ChatFrame1:SetUserPlaced(true)
	RestoreFonts()
	K.Print(L["Chat layout applied."])
end

-- Asks first, since the player's own tabs are lost. onDone runs once the windows
-- are set up.
function K.InstallChat(onDone)
	K.Confirm(L["Set up the chat windows? This replaces your chat tabs and what each one shows. Channels of your own move to General."], function()
		Module:InstallChat()
		-- The channel lists we filled stay tainted until a reload, and the game
		-- reads them for every channel line. The installer asks at its end.
		Module.setupNeedsReload = true
		if onDone then
			onDone()
		else
			K.Confirm(L["Reload the UI now to apply this?"], ReloadUI)
		end
	end)
end

function Module:OnEnable()
	-- Both also undo what they set in the game when the skin is off.
	self:UpdateTimestamps()
	self:UpdateClassColors()
	if not C.Chat.Enable then
		return
	end

	idleFadeOn, chatReady = C.Chat.IdleFade, true

	-- The game chimes on the effects channel for a whisper after five quiet
	-- minutes. Ours stays out of that one unless effects are muted. A burst is
	-- one chime. The taskbar flash is for a game in the background.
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

	-- The social button is not in this list, since hiding it also hides the
	-- toasts other features rely on.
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

	-- Edit Mode keeps placing the default chat frame, but it is not a managed
	-- frame on this client (no isManagedFrame), so there is no container to
	-- detach it from. No field is written on ChatFrame1, which secure gamepad
	-- chat focus reads.

	-- The window is stretched across a holder of ours by two opposite corners.
	-- The client restores geometry with SetSize as well as SetPoint, and with two
	-- corners a SetSize changes nothing on screen. The bottom offset leaves room
	-- for the channel bar.
	local bottom = C.Chat.ChatBar and 34 or 6
	local holder = ChatHolder
	holder:ClearAllPoints()
	appliedWidth, appliedHeight = C.Chat.Width, C.Chat.Height
	holder:SetSize(appliedWidth, appliedHeight)
	holder:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 6, bottom)

	-- The chat template is clamped to the screen, and Edit Mode's
	-- UpdateClampOffsets sets the clamp insets to the Selection overlay's rect:
	-- 32 left, 32 below and 60 above the window. A chat closer than that to an
	-- edge is pushed in, whatever our anchors say. Zero insets clamp the window
	-- itself.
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

		-- The state we leave behind. A later event snapshot shows what survived.
		local stream = K.Debug and K.Debug.Get("chat")
		if stream then
			stream:SnapshotSettled(frame, "after AnchorChat")
		end
	end
	AnchorChat()

	-- The client calls this to restore a window's saved position. It returns
	-- early for the default frame, but the call still happens, and it is the
	-- earliest reliable point to pin from.
	if _G.FCF_RestorePositionAndDimensions then
		hooksecurefunc("FCF_RestorePositionAndDimensions", AnchorChat)
	end

	-- The client never touches the holder, so a dragged position holds.
	K.CreateMover(holder, "Chat", L["Chat"], { "BOTTOMLEFT", UIParent, "BOTTOMLEFT", 6, bottom }, C.Chat.Width, C.Chat.Height)
	hooksecurefunc(_G.ChatFrame1, "SetPoint", AnchorChat)
	-- Edit Mode's own anchor puts the window back under the frame manager.
	if _G.ChatFrame1.ApplySystemAnchor then
		hooksecurefunc(_G.ChatFrame1, "ApplySystemAnchor", AnchorChat)
	end
	-- UpdateLayoutInfo runs on EDIT_MODE_LAYOUTS_UPDATED and when the game swaps
	-- to an override layout, as a teleport into an instance does.
	-- InitSystemAnchors resets every system to UIParent's TOPLEFT and
	-- UpdateSystems calls ApplySystemAnchor for each, ChatFrame1 included
	-- (EditModeChatFrameSystemTemplate). This hook pins once after the whole
	-- pass, so nothing later in it can undo that.
	if _G.EditModeManagerFrame then
		hooksecurefunc(_G.EditModeManagerFrame, "UpdateLayoutInfo", AnchorChat)
	end
	-- UpdateSystem runs ApplySystemAnchor and then AnchorSelectionFrame, which
	-- sets the insets through this call, after our anchor pass.
	if _G.ChatFrame1.UpdateClampOffsets then
		hooksecurefunc(_G.ChatFrame1, "UpdateClampOffsets", ClearClampInsets)
	end
	self:RegisterEvent("PLAYER_ENTERING_WORLD", AnchorChat)
	-- A scale change derives the window again from Blizzard's stored fractions.
	self:RegisterEvent("UI_SCALE_CHANGED", AnchorChat)
	-- Both events fire on a zone change and run FloatingChatFrame_Update, which
	-- moves and resizes the window to the client's stored geometry. A SetPoint
	-- hook does not see the resize.
	self:RegisterEvent("UPDATE_CHAT_WINDOWS", function()
		AnchorChat()
		-- A frame later, since each window handles the same event for itself.
		K.Coalesce("Chat.Fonts", 0, RestoreFonts)
	end)
	self:RegisterEvent("UPDATE_FLOATING_CHAT_WINDOWS", AnchorChat)

	-- Saved to Blizzard's own chat settings, or the client keeps deriving a
	-- position from its old values.
	if _G.FCF_SavePositionAndDimensions then
		_G.FCF_SavePositionAndDimensions(_G.ChatFrame1)
	end

	-- Room between the tabs and the messages. The guard stops the hook from
	-- re-entering.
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

	-- Blizzard sets tab textures again on color and hover updates.
	if _G.FCFTab_UpdateColors then
		hooksecurefunc("FCFTab_UpdateColors", function(tab, selected)
			StripTab(tab)
			ColorTab(tab, selected)
		end)
	end

	if _G.FCF_StartAlertFlash then
		hooksecurefunc("FCF_StartAlertFlash", TabAlertStart)
	end
	if _G.FCF_StopAlertFlash then
		hooksecurefunc("FCF_StopAlertFlash", TabAlertStop)
	end

	-- Blizzard_CombatLog loads the first time its tab is opened, so its
	-- quick-filter bar does not exist yet.
	self:SetupCombatLog()

	for i = 1, NUM_FRAMES do
		self:StyleFrame(i)
	end

	-- Styles whisper windows and ones the user opens. A post-hook cannot read the
	-- window the call returned, and FCF_GetCurrentChatFrame only tracks the
	-- window under an FCF config action, so the client's list is walked. Styled
	-- windows are flagged and skipped.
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

	for _, event in ipairs(URL_EVENTS) do
		ChatFrameUtil.AddMessageEventFilter(event, URLFilter)
	end
	-- A registered handler answers the click as handled, so SetItemRef stops
	-- there. A plain hook runs after SetItemRef has already opened an empty
	-- ItemRefTooltip for the unknown link type.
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
	-- Each filter is added once, in this order, and reads its own option on each
	-- line, so a toggle works at once and keeps the order.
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

	-- Idle fade covers our own frames only: the message frames and the channel
	-- bar. Writing tab alpha taints the dock update on 12.1.
	if C.Chat.IdleFade then
		-- Every docked window gets the same alpha, since each tab is its own
		-- frame and only one is on screen. A window pulled out of the dock stays
		-- at full alpha.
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
		-- The glide keeps the alpha it set. GetAlpha returns a rounded value, so
		-- 0.25 never compares equal and every window would be set again each
		-- frame.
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

		-- A focused edit box, the shown tab, the tab dock and the channel bar all
		-- count as hover.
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
			for _, f in ipairs(windows) do
				if not IsDocked(f) and f:GetAlpha() ~= 1 then
					f:SetAlpha(1)
				end
			end
			-- A temporary window (a whisper tab) is not in the list above and may
			-- still hold the alpha it was left at. Set once per tab change or
			-- alpha step.
			local shown = _G.SELECTED_DOCK_FRAME or main
			if shown ~= main and lastShown ~= shown then
				lastShown = shown
				shown:SetAlpha(glide.current)
			end
		end)
	end
end
