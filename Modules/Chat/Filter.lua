--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Filter.lua
	Purpose:
		A light spam filter: drop a message that is identical to one the same
		author sent in the public channels within the last half minute. Only the
		noisy public channels are filtered so guild, party, and whispers are never
		touched.

		Separately, an option hides the "attempts to run away in fear!" emote
		creatures send when they flee at low health.

		Two more filters read their settings on every line, so they follow the
		options without a reload:
		  - gold seller ads: a score built from a web address (also one spelled
		    "dot com" or with spaced letters), real money, "cheap gold" and
		    shop words. One trade word is never enough, a web address with two
		    sales words or real money is. Only strangers are judged.
		  - blocked words: a line with any word from the player's list is hidden.

		Blizzard skips every addon filter for a line carrying a secret value
		(ChatFrameFilters.lua, canaccessvalue), so in a chat lockdown these
		filters never see the line and it is shown as is.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Chat")

local ipairs = ipairs
local pairs = pairs
local type = type
local find = string.find
local gsub = string.gsub
local lower = string.lower
local sub = string.sub
local gmatch = string.gmatch
local char = string.char
local byte = string.byte
local tconcat = table.concat
local wipe = wipe
local GetTime = GetTime
local UnitName = UnitName
local Ambiguate = Ambiguate
local IsSecret = K.IsSecret

local FILTER_EVENTS = {
	"CHAT_MSG_CHANNEL",
	"CHAT_MSG_SAY",
	"CHAT_MSG_YELL",
}

local WINDOW = 30 -- seconds a message counts as a repeat

function Module:EnableFilter()
	local seen = {}
	-- Blizzard runs every filter once per chat window that shows the event, so a
	-- line shown in two windows reaches this function twice. Without a memory of the
	-- first answer the second window would see its own sibling as a repeat and drop
	-- the line. The verdict is kept per line ID so every window gets the same one.
	local verdicts = {}
	local lastSweep = 0
	-- On Forever the sender is "First Surname", so the GUID is compared first;
	-- your own repeated line is never hidden.
	local player, surname = UnitName("player")
	local fullName = player and surname and surname ~= "" and (player .. " " .. surname)
	local playerGUID = UnitGUID("player")

	local function RepeatFilter(_, _, msg, author, _, _, _, _, _, _, _, _, lineID, guid)
		-- Never touch a secret string (cannot be keyed or compared) or your own
		-- messages, so what you send is always shown even if you repeat it.
		if not C.Chat.SpamFilter or IsSecret(msg) or IsSecret(author) or not msg or not author then
			return false
		end
		if playerGUID and not IsSecret(guid) and guid == playerGUID then
			return false
		end
		if player and (author == player or author == fullName or Ambiguate(author, "short") == player) then
			return false
		end

		-- Some events carry 0, which would hand one line's answer to the next.
		if lineID == 0 then
			lineID = nil
		end
		if lineID and verdicts[lineID] ~= nil then
			return verdicts[lineID]
		end

		local now = GetTime()

		-- Sweep expired keys now and then so the tables do not grow all session.
		if now - lastSweep > WINDOW then
			lastSweep = now
			for key, stamp in pairs(seen) do
				if now - stamp >= WINDOW then
					seen[key] = nil
				end
			end
			wipe(verdicts)
		end

		local key = author .. "\001" .. msg
		local repeated = seen[key] and (now - seen[key]) < WINDOW or false
		-- A repeat restarts the window too, so a line spammed every 20 seconds stays
		-- hidden instead of slipping through once each window.
		seen[key] = now
		if lineID then
			verdicts[lineID] = repeated
		end
		return repeated
	end

	for _, event in ipairs(FILTER_EVENTS) do
		ChatFrameUtil.AddMessageEventFilter(event, RepeatFilter)
	end
end

-- Creature emotes arrive with a literal %s where the name goes, and the chat
-- frame fills it in later, so the flee line is one fixed string to match.
-- Other locales can add their own text under this key. Read when the filter is
-- enabled, after every locale file has loaded.
local flee

local function FleeFilter(_, _, msg)
	if not C.Chat.HideFleeEmotes or IsSecret(msg) or not msg then
		return false
	end
	return msg == flee
end

function Module:EnableFleeFilter()
	flee = L["%s attempts to run away in fear!"]
	ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_MONSTER_EMOTE", FleeFilter)
end

-- Someone who is away answers every whisper with the same line. It is shown once,
-- and again after a while.
local AWAY_WINDOW = 300
local MAX_AWAY = 100
local awaySeen, awayCount = {}, 0

local function AwayFilter(_, event, msg, author)
	if not C.Chat.HideRepeatedAway or IsSecret(msg) or IsSecret(author) or not msg or not author then
		return false
	end
	local key = event .. "\001" .. author .. "\001" .. msg
	local last, now = awaySeen[key], GetTime()
	if last and now - last < AWAY_WINDOW then
		-- The clock stands still within a frame, so at the same time it is the same
		-- line, asked about by the next chat window that shows it.
		return now ~= last
	end
	if not last then
		if awayCount >= MAX_AWAY then
			wipe(awaySeen)
			awayCount = 0
		end
		awayCount = awayCount + 1
	end
	awaySeen[key] = now
	return false
end

function Module:EnableAwayFilter()
	for _, event in ipairs({ "CHAT_MSG_AFK", "CHAT_MSG_DND" }) do
		ChatFrameUtil.AddMessageEventFilter(event, AwayFilter)
	end
end

-- ---------------------------------------------------------------------------
-- Gold seller ads and blocked words
-- ---------------------------------------------------------------------------

-- Whispers included: sellers whisper strangers as much as they shout.
local AD_EVENTS = {
	"CHAT_MSG_CHANNEL",
	"CHAT_MSG_SAY",
	"CHAT_MSG_YELL",
	"CHAT_MSG_EMOTE",
	"CHAT_MSG_WHISPER",
}

-- A line scoring this much or more is an ad. A web address alone (3) or real
-- money alone (3) stays below it, so a raid site link or "I paid 15 USD for the
-- sub" is shown. Either of them with two sales words, or a disguised address, is
-- enough.
local AD_THRESHOLD = 5

local function Set(list)
	local set = {}
	for _, v in ipairs(list) do
		set[v] = true
	end
	return set
end

-- Short endings like .me, .to, .us and .in are left out: "pm.me" or "log.in"
-- typed in passing would read as an address.
local TLDS = Set({ "com", "net", "org", "info", "biz", "cn", "ru", "uk", "de", "fr", "eu", "tv", "cc", "vip", "top", "xyz", "shop", "store", "club", "online", "site", "pro", "ws", "su", "icu", "link", "live", "fun", "buzz", "io", "app", "games" })

-- Sites players post for guild, raid and addon talk.
local SAFE_SITES = { "discord.gg", "discord.com", "twitch.tv", "youtube.com", "youtu.be", "wowhead.com", "warcraftlogs.com", "raider.io", "curseforge.com", "wago.io", "battle.net", "blizzard.com", "worldofwarcraft.com", "github.com", "reddit.com", "imgur.com" }

-- Patterns for the words of a list, built once, since each line of chat is tried
-- against all of them.
local function Patterns(list, head, tail)
	local patterns = {}
	for i, word in ipairs(list) do
		patterns[i] = head .. word .. tail
	end
	return patterns
end

local MONEY_WORDS = Patterns({ "usd", "eur", "euro", "euros", "paypal", "venmo", "cashapp", "skrill", "btc", "bitcoin", "usdt", "crypto", "rmt" }, "%f[%w]", "%f[%W]")
local MONEY_PHRASES = { "real money", "irl money", "pay pal" }

-- "<word> gold" reads as selling gold, unless the next word makes it an item.
local GOLD_SALE_LEADS = Patterns({ "buy", "sell", "selling", "cheap", "cheapest", "wow", "wts", "legit" }, "%f[%a]", "%s+gold%f[%A]")
local GOLD_SALE_TAILS = Patterns({ "gold%s+for%s+sale", "gold%s+shop", "gold%s+store", "gold%s+seller" }, "%f[%a]", "%f[%A]")
local GOLD_ITEMS = Set({ "ore", "bar", "bars", "vein", "ring", "rings", "thread", "wire", "necklace", "band", "pearl", "coin", "coins", "dust", "leaf" })

-- One point each, three at most, so a chatty but honest trade line stays shown.
local SALE_WORDS = Patterns({ "cheap", "cheapest", "discount", "discounts", "coupon", "promo", "code", "delivery", "deliver", "instant", "guarantee", "guaranteed", "website", "visit", "stock", "bonus", "lowest", "legit", "powerleveling", "powerlevel" }, "%f[%w]", "%f[%W]")
local SALE_PATTERNS = { "24/7", "%d+%s*%%%s*off%f[%A]", "best%s+prices?%f[%A]", "power%s+level", "%f[%a]safe%s+and%s+fast%f[%A]", "%f[%a]fast%s+and%s+safe%f[%A]" }

-- Remove colour codes, textures and atlases. Links go entirely for the ad score
-- (an item called [Gold Ring] says nothing) but keep their text for blocked words.
local function PlainText(msg, keepLinkText)
	msg = gsub(msg, "|c%x%x%x%x%x%x%x%x", "")
	msg = gsub(msg, "|cn[^:]*:", "")
	msg = gsub(msg, "|r", "")
	msg = gsub(msg, "|H.-|h(.-)|h", keepLinkText and "%1" or " ")
	msg = gsub(msg, "|[TA].-|[ta]", " ")
	return msg
end

-- Full-width letters, digits and signs (U+FF01 to U+FF5E) back to ASCII, so
-- "ｇｏｌｄ．ｃｏｍ" reads as gold.com.
local function HalfWidth(b1, b2)
	local cp = 0xFF00 + (byte(b1) - 0xBC) * 64 + (byte(b2) - 0x80)
	if cp >= 0xFF01 and cp <= 0xFF5E then
		return char(cp - 0xFEE0)
	end
end

-- Characters that stand in for a dot: ideographic full stop, middle dot,
-- bullet and bullet operator.
local DOT_LOOKALIKES = { "\227\128\130", "\194\183", "\226\128\162", "\226\136\153" }

-- "g o l d 4 u . c o m" back to "gold4u.com": a run of four or more one
-- character words is joined. Shorter runs ("a 5 g tip") are left as they are.
local function JoinSpacedLetters(text)
	local out, run = {}, {}
	local function flush()
		if #run >= 4 then
			out[#out + 1] = tconcat(run)
		else
			for _, t in ipairs(run) do
				out[#out + 1] = t
			end
		end
		wipe(run)
	end
	for token in gmatch(text, "%S+") do
		if #token == 1 then
			run[#run + 1] = token
		else
			flush()
			out[#out + 1] = token
		end
	end
	flush()
	return tconcat(out, " ")
end

-- The disguises sellers use for a web address, undone.
local function Deobfuscate(text)
	text = JoinSpacedLetters(text)
	for _, dot in ipairs(DOT_LOOKALIKES) do
		text = gsub(text, dot, ".")
	end
	text = gsub(text, "%s*[%(%[{<]%s*d[o0]t%s*[%)%]}>]%s*", ".")
	text = gsub(text, "(%w)%s+d[o0]t%s+(%w)", "%1.%2")
	-- A space before the dot ("gold4u .com") is how a seller writes it, not how a
	-- sentence ends, so "in IF. Net profit" is left alone.
	text = gsub(text, "(%w)%s+%.%s*(%a)", "%1.%2")
	text = gsub(text, "(%w)%s*,%s*(com)%f[%W]", "%1.%2")
	text = gsub(text, "(%w)%s*,%s*(net)%f[%W]", "%1.%2")
	text = gsub(text, "%.c0m%f[%W]", ".com")
	return text
end

local function IsSafeSite(domain)
	for _, site in ipairs(SAFE_SITES) do
		if domain == site or sub(domain, -(#site + 1)) == "." .. site then
			return true
		end
	end
	return false
end

-- The first web address in a lowercased text, nil when there is none.
local function FindSite(text)
	for domain in gmatch(text, "[%w%-]+%.[%w%.%-]+") do
		domain = gsub(domain, "[%.%-]+$", "")
		local tld = domain:match("%.(%a%a+)$")
		local host = domain:match("([%w%-]+)%.%a+$")
		if tld and TLDS[tld] and host and #host >= 2 and not IsSafeSite(domain) then
			return domain
		end
	end
end

local function HasRealMoney(text)
	if find(text, "%$%s*%d") or find(text, "%d%s*%$") or find(text, "\226\130\172", 1, true) or find(text, "\194\163", 1, true) then
		return true
	end
	for _, pattern in ipairs(MONEY_WORDS) do
		if find(text, pattern) then
			return true
		end
	end
	for _, phrase in ipairs(MONEY_PHRASES) do
		if find(text, phrase, 1, true) then
			return true
		end
	end
	return false
end

-- "100g", "50k gold" and the like.
local function HasGoldAmount(text)
	return find(text, "%d%s*k?%s*g%f[%A]") ~= nil or find(text, "%d%s*k?%s*gold%f[%A]") ~= nil
end

local function SellsGold(text)
	for _, pattern in ipairs(GOLD_SALE_LEADS) do
		local init = 1
		while true do
			local _, stop = find(text, pattern, init)
			if not stop then
				break
			end
			local nextWord = text:match("^%s+(%a+)", stop + 1)
			if not (nextWord and GOLD_ITEMS[nextWord]) then
				return true
			end
			init = stop + 1
		end
	end
	for _, pattern in ipairs(GOLD_SALE_TAILS) do
		if find(text, pattern) then
			return true
		end
	end
	return false
end

local function SaleWordPoints(text)
	local points = 0
	for _, pattern in ipairs(SALE_WORDS) do
		if find(text, pattern) then
			points = points + 1
		end
	end
	for _, pattern in ipairs(SALE_PATTERNS) do
		if find(text, pattern) then
			points = points + 1
		end
	end
	return points > 3 and 3 or points
end

-- Arrows, shapes, stars, hearts and dingbats (U+2180 to U+27BF): three or more in a line
-- is how ads catch the eye.
local function DecorationCount(text)
	local _, count = gsub(text, "\226[\134-\158][\128-\191]", "")
	return count
end

-- Score one message. Pure, so the tests call it with plain strings.
function Module.ScoreAd(msg)
	if type(msg) ~= "string" or msg == "" then
		return 0
	end
	local plain = lower(gsub(PlainText(msg, false), "\239([\188\189])([\128-\191])", HalfWidth))
	local score = 0

	local site = FindSite(plain)
	if site then
		score = score + 3
	else
		site = FindSite(Deobfuscate(plain))
		if site then
			-- Nobody disguises an address they are happy to have read.
			score = score + 5
		end
	end
	if site and (find(plain, "www", 1, true) or find(plain, "http", 1, true)) then
		score = score + 1
	end

	local money = HasRealMoney(plain)
	if money then
		score = score + 3
		if HasGoldAmount(plain) then
			score = score + 2
		end
	end
	if SellsGold(plain) then
		score = score + 3
	end
	score = score + SaleWordPoints(plain)
	if DecorationCount(plain) >= 3 then
		score = score + 1
	end
	return score
end

function Module.IsAd(msg)
	return Module.ScoreAd(msg) >= AD_THRESHOLD
end

-- One case-insensitive pattern per entry. A word only matches whole, so "ass"
-- does not hide "class". Every UTF-8 byte counts as a letter for that edge, so
-- an accented word is matched whole too. Spaces inside a phrase match any run
-- of spaces.
local WORD_CHARS = "%w\128-\255"
function Module.ParseBlockedWords(text)
	local patterns = {}
	if type(text) ~= "string" then
		return patterns
	end
	for entry in gmatch(text, "[^,]+") do
		entry = lower(gsub(gsub(entry, "^%s+", ""), "%s+$", ""))
		if entry ~= "" then
			local head = find(entry, "^[" .. WORD_CHARS .. "]") and "%f[" .. WORD_CHARS .. "]" or ""
			local tail = find(entry, "[" .. WORD_CHARS .. "]$") and "%f[^" .. WORD_CHARS .. "]" or ""
			local body = gsub(entry, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
			body = gsub(body, "%s+", "%%s+")
			patterns[#patterns + 1] = head .. body .. tail
		end
	end
	return patterns
end

function Module.HasBlockedWord(msg, patterns)
	if type(msg) ~= "string" or not patterns or not patterns[1] then
		return false
	end
	local text = lower(PlainText(msg, true))
	for _, pattern in ipairs(patterns) do
		if find(text, pattern) then
			return true
		end
	end
	return false
end

-- Friends, Battle.net friends, guild, group, GMs and you are never judged.
-- Ownership goes by GUID so a look-alike name cannot pass. A secret GUID tells
-- nothing, so the line is judged by its text alone.
function Module.IsExemptSender(author, flags, guid)
	if flags == "GM" or flags == "DEV" then
		return true
	end
	if not IsSecret(guid) and guid and guid ~= "" then
		if guid == _G.UnitGUID("player") or K.IsKnownPlayer(guid) then
			return true
		end
		local partyInfo = _G.C_PartyInfo
		if partyInfo and partyInfo.IsGUIDInGroup and partyInfo.IsGUIDInGroup(guid) then
			return true
		end
	end
	if type(author) == "string" and not IsSecret(author) then
		-- On Forever the sender is "First Surname", elsewhere "Name-Realm".
		local first, surname = UnitName("player")
		if author == first or (surname and author == first .. " " .. surname) or Ambiguate(author, "short") == first then
			return true
		end
	end
	return false
end

-- The blocked list is rebuilt only when its text changes.
local blockedSource, blockedPatterns
local function BlockedPatterns(text)
	if type(text) ~= "string" or text == "" then
		return nil
	end
	if text ~= blockedSource then
		blockedSource = text
		blockedPatterns = Module.ParseBlockedWords(text)
	end
	return blockedPatterns[1] and blockedPatterns or nil
end

-- Same answer for every chat window showing the line, worked out once.
local adVerdicts, adVerdictCount = {}, 0
local MAX_VERDICTS = 200

function Module.AdMessageFilter(_, _, msg, author, _, _, _, flags, _, _, _, _, lineID, guid)
	local chat = C.Chat
	if not chat or not chat.Enable then
		return false
	end
	local ads = chat.GoldSpamFilter
	local words = BlockedPatterns(chat.BlockedWords)
	if not ads and not words then
		return false
	end
	if type(msg) ~= "string" or IsSecret(msg) or IsSecret(author) then
		return false
	end
	-- Some events carry 0 or no line ID: those are judged every time, never cached.
	local cacheable = type(lineID) == "number" and lineID > 0
	if cacheable and adVerdicts[lineID] ~= nil then
		return adVerdicts[lineID]
	end

	local hide = false
	if not Module.IsExemptSender(author, flags, guid) then
		hide = (words and Module.HasBlockedWord(msg, words)) or (ads and Module.IsAd(msg)) or false
	end

	if cacheable then
		if adVerdictCount >= MAX_VERDICTS then
			wipe(adVerdicts)
			adVerdictCount = 0
		end
		adVerdicts[lineID] = hide
		adVerdictCount = adVerdictCount + 1
	end
	return hide
end

-- Registered once at load and always on: the settings are read per line, so
-- turning either option on or off needs no reload.
local ChatFrameUtil = _G.ChatFrameUtil
if ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter then
	for _, event in ipairs(AD_EVENTS) do
		ChatFrameUtil.AddMessageEventFilter(event, Module.AdMessageFilter)
	end
end
