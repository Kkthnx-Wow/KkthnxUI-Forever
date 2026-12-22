--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Keywords.lua
	Purpose:
		Highlight your name and any keywords you set wherever they show up in chat,
		and play a short sound when one is mentioned so a call-out does not scroll
		past unseen. Built on a message filter, so it only recolours the text and
		never touches the secure or secret parts of the chat.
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
local lower = string.lower
local select = select
local Ambiguate = Ambiguate
local upper = string.upper
local max = math.max
local wipe = wipe
local GetTime = GetTime
local PlaySound = PlaySound
local UnitName = UnitName

local IsSecret = K.IsSecret

-- The chat events worth watching. System and combat text are left alone.
local EVENTS = {
	"CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE",
	"CHAT_MSG_GUILD", "CHAT_MSG_GUILD_DISCORD", "CHAT_MSG_OFFICER",
	"CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
	"CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING",
	"CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
	"CHAT_MSG_CHANNEL", "CHAT_MSG_COMMUNITIES_CHANNEL",
	"CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER",
}

local keywords = {}
local counted = {} -- line IDs already tallied, so a line shown in two windows counts once
local countedSize = 0
local MAX_COUNTED = 200
local lastSound = 0
local mentions = 0
local badge

-- Build a case-insensitive Lua pattern from a plain word, e.g. Foo -> [Ff][Oo][Oo],
-- with magic characters escaped so odd keywords do not break the match.
local function CaseInsensitive(word)
	-- A frontier only works at a letter edge. One in front of [Raid] or after
	-- LFM! could never be crossed, so such a keyword would never match.
	-- Every UTF-8 lead byte is in the head set, so a name that starts with a
	-- three or four byte letter (Chinese, Korean) can still cross it.
	local head = find(word, "^[%w\128-\255]") and "%f[%w\192-\247]" or ""
	local tail = find(word, "[%w\128-\255]$") and "%f[^%w\128-\223]" or ""
	-- Escape the pattern characters first. An unescaped bracket or percent sign in a
	-- keyword is a malformed pattern, which would throw on every chat line.
	word = gsub(word, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
	word = gsub(word, "(%a)", function(letter)
		return "[" .. upper(letter) .. lower(letter) .. "]"
	end)
	-- Whole word only, so a keyword inside a longer word is left alone. %w only
	-- knows ASCII, so the bytes of two byte letters (lead 192-223, continuation
	-- 128-191) count as letters too, which lets an accented name match. Three
	-- byte leads such as the one in a curly apostrophe or an ellipsis still end
	-- the word. Built once here and not on every line.
	return head .. "(" .. word .. ")" .. tail
end

-- Rebuild the watch list from your name, unless that is switched off, plus the
-- configured extras.
function Module:RefreshKeywords()
	wipe(keywords)
	local name = C.Chat.KeywordOwnName and UnitName("player")
	if name then
		keywords[#keywords + 1] = CaseInsensitive(name)
	end
	local list = C.Chat.KeywordList
	if type(list) == "string" and list ~= "" then
		for word in list:gmatch("[^,]+") do
			-- Trim the spaces around each entry but keep spaces inside a phrase, so
			-- "loot council" stays one keyword rather than collapsing to one word.
			word = word:gsub("^%s+", ""):gsub("%s+$", "")
			if word ~= "" then
				keywords[#keywords + 1] = CaseInsensitive(word)
			end
		end
	end
end

-- Reset the unread mention tally and hide the badge. Called when you look at the
-- chat, so the count always reflects mentions you have not seen yet.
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

-- Bump the tally and refresh the badge. The badge only exists while the count
-- feature is on, so a nil badge just means the count is tracked silently.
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

-- The colour escape is rebuilt only when the colour setting changes, not on every
-- line of every window.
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

-- Colour the keywords in one run of text. Handed to OutsideLinks, so item and
-- player links are never reached into and their own colours stay intact.
-- Two bytes stand in for the colour until every keyword is done, or the keyword
-- "r" would match the |r of the one before it.
local function HighlightRun(segment)
	local found = 0
	for _, pattern in ipairs(keywords) do
		local count
		segment, count = gsub(segment, pattern, "\001%1\002")
		found = found + count
	end
	if found == 0 then
		return segment
	end
	return (gsub(gsub(segment, "\001", activeHex), "\002", "|r"))
end

-- A raid icon is still written {skull} here, and the game draws it only while the
-- word between the braces is untouched.
local function Highlight(segment)
	if not find(segment, "{", 1, true) then
		return HighlightRun(segment)
	end
	local out, pos = "", 1
	while true do
		local s, e = find(segment, "{[^{}%s]+}", pos)
		if not s then
			return out .. HighlightRun(sub(segment, pos))
		end
		out = out .. HighlightRun(sub(segment, pos, s - 1)) .. sub(segment, s, e)
		pos = e + 1
	end
end

-- An emote line carries the sender's name in its text, and the game turns that
-- name into the player link after the filters. It is left as it was.
local function HighlightLine(event, message, author)
	if event == "CHAT_MSG_TEXT_EMOTE" and not IsSecret(author) and type(author) == "string" and author ~= "" then
		local s, e = find(message, author, 1, true)
		if s then
			return Module.OutsideLinks(sub(message, 1, s - 1), Highlight) .. sub(message, s, e) .. Module.OutsideLinks(sub(message, e + 1), Highlight)
		end
	end
	return Module.OutsideLinks(message, Highlight)
end

-- The game hands every window every channel line, and each window drops the ones
-- of channels it does not show after the filters. The same test as there.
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

-- The last line highlighted. Blizzard runs the filter for each window showing
-- the line, one straight after the other, so the second window on gets the
-- first one's result instead of running every keyword pattern again.
local cacheLine, cacheIn, cacheOut

local function Filter(frame, event, message, ...)
	-- A plain false leaves the line as it was. Handing it back unchanged would
	-- make Blizzard copy the whole payload again for the filters after this one.
	if not C.Chat.KeywordHighlight or type(message) ~= "string" or IsSecret(message) then
		return false
	end
	-- A hidden whisper is never seen, so it neither chimes nor counts.
	if K.HidesWhisper(event, message, ...) then
		return false
	end

	if event == "CHAT_MSG_CHANNEL" or event == "CHAT_MSG_COMMUNITIES_CHANNEL" then
		local zoneID, _, baseName = select(6, ...)
		if not ShowsChannel(frame, zoneID, baseName) then
			return false
		end
	end

	-- Payload after the text. Author is 1, line ID is 10 (see CHAT_MSG_SAY).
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

	-- Blizzard runs this once per window showing the line, and the sound and the tally
	-- belong to the line, not to each window. Your own lines are not mentions of you.
	-- A line with no ID (0) is told apart by its text and the frame it came in.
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
	-- Your own line is never a mention. The GUID first, since on Forever the
	-- sender is "First Surname", not the plain name.
	if hit then
		local guid = select(11, ...)
		if not IsSecret(guid) and guid and guid == UnitGUID("player") then
			hit = false
		elseif not IsSecret(author) and author then
			local first, surname = UnitName("player")
			if author == first or Ambiguate(author, "short") == first
				or (surname and surname ~= "" and author == first .. " " .. surname) then
				hit = false
			end
		end
	end

	if hit then
		-- A short sound on a mention, throttled so a burst is one chime.
		-- A whisper already chimes from the whisper sound, so a second one for the
		-- same line is skipped.
		local whisper = event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_BN_WHISPER"
		if C.Chat.KeywordSound and not (whisper and C.Chat.WhisperSound) then
			local now = GetTime()
			if now - lastSound > 3 then
				lastSound = now
				PlaySound(SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081, "Master")
			end
		end
		-- Count it as unread until you look at the chat.
		if C.Chat.KeywordCount then
			BumpMentions()
		end
	end

	if not changed then
		return false
	end
	return false, message, ...
end

-- A small badge in the bottom-right corner of the chat that counts keyword
-- mentions you have not read yet. It clears the moment you mouse over the chat
-- or click the badge, so a lingering number always means something new.
local function CreateBadge()
	local anchor = _G.ChatFrame1
	if not anchor or badge then
		return
	end

	-- Not a child of the chat window. The dock hides that one while another tab is
	-- open, and the badge would go with it.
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
