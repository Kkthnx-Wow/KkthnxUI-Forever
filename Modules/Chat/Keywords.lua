--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Keywords.lua
	Purpose:
		Highlights your name and your keywords in chat and plays a short sound on
		a mention. A message filter, so it only recolors text and leaves links and
		secret lines alone.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Chat")
if not Module then
	return
end

local ipairs = ipairs
local pairs = pairs
local type = type
local find = string.find
local gsub = string.gsub
local sub = string.sub
local select = select
local Ambiguate = Ambiguate
local upper = string.upper
local max = math.max
local wipe = wipe
local GetTime = GetTime
local PlaySound = PlaySound
local UnitName = UnitName

local IsSecret = K.IsSecret

local EVENTS = {
	"CHAT_MSG_SAY",
	"CHAT_MSG_YELL",
	"CHAT_MSG_EMOTE",
	"CHAT_MSG_TEXT_EMOTE",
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
	"CHAT_MSG_BN_WHISPER",
}

local keywords = {}
local counted = {} -- line IDs already tallied, for lines shown in two windows
local countedSize = 0
local MAX_COUNTED = 200
local lastSound = 0
local mentions = 0
local badge

-- Both the pattern and the line are lower case, since a pattern cannot match
-- either case of a two byte letter.
local function KeywordPattern(word)
	word = K.Lower(word)
	-- A frontier only works at a letter edge: in front of [Raid] or after LFM! it
	-- would never match. Every UTF-8 lead byte is in the head set, so Chinese and
	-- Korean names match too.
	local head = find(word, "^[%w\128-\255]") and "%f[%w\192-\247]" or ""
	local tail = find(word, "[%w\128-\255]$") and "%f[^%w\128-\223]" or ""
	-- An unescaped bracket or percent sign is a malformed pattern and would throw
	-- on every chat line.
	word = gsub(word, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
	-- Whole words only. %w knows ASCII only, so the bytes of two byte letters
	-- (lead 192-223, continuation 128-191) count as letters. Three byte leads, as
	-- in a curly apostrophe or an ellipsis, still end the word.
	return head .. "(" .. word .. ")" .. tail
end

function Module:RefreshKeywords()
	wipe(keywords)
	local name = C.Chat.KeywordOwnName and UnitName("player")
	if name then
		keywords[#keywords + 1] = KeywordPattern(name)
	end
	local list = C.Chat.KeywordList
	if type(list) == "string" and list ~= "" then
		for word in list:gmatch("[^,]+") do
			-- Spaces inside a phrase stay, so "loot council" is one keyword.
			word = word:gsub("^%s+", ""):gsub("%s+$", "")
			if word ~= "" then
				keywords[#keywords + 1] = KeywordPattern(word)
			end
		end
	end
end

local function ClearMentions()
	mentions = 0
	if badge then
		badge:Hide()
	end
end

-- Core calls this when the mouse enters a chat window.
function Module:ClearMentions()
	if mentions > 0 then
		ClearMentions()
	end
end

-- The badge exists only while the count option is on.
local function BumpMentions()
	mentions = mentions + 1
	if badge then
		local c = C.Chat.KeywordColor
		badge.text:SetText(mentions > 99 and "99+" or mentions)
		badge.text:SetTextColor(c[1] or 1, c[2] or 1, c[3] or 1)
		badge:SetWidth(max(20, badge.text:GetStringWidth() + 10))
		badge:Show()
	end
end

-- Rebuilt only when the color setting changes, not on every line.
local activeHex, hexR, hexG, hexB

local function CurrentHex()
	local c = C.Chat.KeywordColor
	local r, g, b = c[1] or 1, c[2] or 1, c[3] or 1
	if r ~= hexR or g ~= hexG or b ~= hexB then
		hexR, hexG, hexB = r, g, b
		activeHex = K.RGBToHex(r, g, b)
	end
	return activeHex
end

-- Two bytes stand in for the color until every keyword is done, or the keyword
-- "r" would match the |r of the one before it.
local function HighlightRun(segment)
	local found, marked = 0, K.Lower(segment)
	for _, pattern in ipairs(keywords) do
		local count
		marked, count = gsub(marked, pattern, "\001%1\002")
		found = found + count
	end
	if found == 0 or find(segment, "[\001\002]") then
		return segment
	end
	-- Lower case is as long as the original, so the original letters go back in
	-- by position.
	local at = 0
	marked = gsub(marked, "[^\001\002]+", function(run)
		at = at + #run
		return sub(segment, at - #run + 1, at)
	end)
	return (gsub(gsub(marked, "\001", activeHex), "\002", "|r"))
end

local function Highlight(segment)
	return Module.OutsideCodes(segment, HighlightRun)
end

-- The game turns the sender's name in an emote line into the player link after
-- the filters, so the name is left as it is.
local function HighlightLine(event, message, author)
	if event == "CHAT_MSG_TEXT_EMOTE" and not IsSecret(author) and type(author) == "string" and author ~= "" then
		local s, e = find(message, author, 1, true)
		if s then
			return Module.OutsideLinks(sub(message, 1, s - 1), Highlight) .. sub(message, s, e) .. Module.OutsideLinks(sub(message, e + 1), Highlight)
		end
	end
	return Module.OutsideLinks(message, Highlight)
end

-- The game hands every channel line to every window, and each window drops the
-- channels it does not show after the filters. This is the same test.
local function ShowsChannel(frame, zoneID, baseName)
	local list = frame and frame.channelList
	if not list or IsSecret(zoneID) or IsSecret(baseName) or type(baseName) ~= "string" then
		return true
	end
	local zones = frame.zoneChannelList
	for index, name in pairs(list) do
		if type(zoneID) == "number" and zoneID > 0 and zones and zones[index] == zoneID then
			return true
		end
		if upper(name) == upper(baseName) then
			return true
		end
	end
	return false
end

-- Blizzard runs the filter for each window showing the line, one straight after
-- the other, so the next window reuses this result.
local cacheLine, cacheIn, cacheOut

local function Filter(frame, event, message, ...)
	-- A plain false leaves the line as it was, without Blizzard copying the
	-- payload again for the next filters.
	if not C.Chat.KeywordHighlight or type(message) ~= "string" or IsSecret(message) then
		return false
	end
	-- A hidden whisper neither chimes nor counts.
	if K.HidesWhisper(event, message, ...) then
		return false
	end

	if event == "CHAT_MSG_CHANNEL" or event == "CHAT_MSG_COMMUNITIES_CHANNEL" then
		local zoneID, _, baseName = select(6, ...)
		if not ShowsChannel(frame, zoneID, baseName) then
			return false
		end
	end

	-- The payload after the text: author is 1, line ID is 10 (see CHAT_MSG_SAY).
	local author, lineID = select(1, ...), select(10, ...)

	local highlighted
	if lineID and lineID == cacheLine and message == cacheIn then
		highlighted = cacheOut
	else
		CurrentHex()
		highlighted = HighlightLine(event, message, author)
		cacheLine, cacheIn, cacheOut = lineID, message, highlighted
	end
	local changed = highlighted ~= message
	local hit = changed
	message = highlighted

	-- The filter runs once per window, but the sound and the tally belong to the
	-- line. A line with no ID (0) is told apart by its text and frame time.
	if hit and lineID then
		if lineID == 0 then
			lineID = GetTime() .. message
		end
		if counted[lineID] then
			hit = false
		else
			if countedSize >= MAX_COUNTED then
				wipe(counted)
				countedSize = 0
			end
			counted[lineID] = true
			countedSize = countedSize + 1
		end
	end
	-- Your own line is never a mention. The GUID comes first, since on Forever
	-- the sender is "First Surname".
	if hit then
		local guid = select(11, ...)
		if not IsSecret(guid) and guid and guid == UnitGUID("player") then
			hit = false
		elseif not IsSecret(author) and author then
			local first, surname = UnitName("player")
			if author == first or Ambiguate(author, "short") == first or (surname and surname ~= "" and author == first .. " " .. surname) then
				hit = false
			end
		end
	end

	if hit then
		-- One chime per burst. A whisper already chimes from the whisper sound.
		local whisper = event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_BN_WHISPER"
		if C.Chat.KeywordSound and not (whisper and C.Chat.WhisperSound) then
			local now = GetTime()
			if now - lastSound > 3 then
				lastSound = now
				PlaySound(SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081, "Master")
			end
		end
		if C.Chat.KeywordCount then
			BumpMentions()
		end
	end

	if not changed then
		return false
	end
	return false, message, ...
end

-- The badge counts mentions until the mouse is over the chat or the badge is
-- clicked.
local function CreateBadge()
	local anchor = _G.ChatFrame1
	if not anchor or badge then
		return
	end

	-- Not a child of the chat window: the dock hides that one while another tab
	-- is open.
	badge = CreateFrame("Button", "KKUI_KeywordBadge", UIParent)
	badge:SetSize(20, 16)
	badge:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -2, 2)
	badge:SetFrameStrata("HIGH")
	K.IgnoreGamepadNav(badge)
	K.CreateGradientBackground(badge, 0.9)
	K.CreateBorder(badge)
	badge:Hide()

	local text = badge:CreateFontString(nil, "OVERLAY")
	K.SetFont(text, 11, K.FontOutlineStyle())
	text:SetPoint("CENTER")
	badge.text = text

	badge:SetScript("OnClick", ClearMentions)
	badge:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(L["Keyword Mentions"], 1, 1, 1)
		GameTooltip:AddLine(L["Unread mentions of your keywords. Click to clear."], K.Colors.info[1], K.Colors.info[2], K.Colors.info[3], true)
		GameTooltip:Show()
	end)
	badge:SetScript("OnLeave", GameTooltip_Hide)
end

local keywordsReady = false

function Module:SetupKeywords()
	self:RefreshKeywords()
	for _, event in ipairs(EVENTS) do
		ChatFrameUtil.AddMessageEventFilter(event, Filter)
	end
	keywordsReady = true
	self:UpdateKeywordCount()
end

-- Also called when the option changes.
function Module:UpdateKeywordCount()
	if not keywordsReady then
		return
	end
	if C.Chat.KeywordCount then
		CreateBadge()
	else
		ClearMentions()
	end
end
