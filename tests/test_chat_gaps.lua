-- Chat gaps: bare web addresses, guild Discord and community chat in every
-- chat feature, class colours that switch off again, /tt, page scrolling and
-- the switch for watching your own name.
local env = sandbox.env

local filters = {}
env.ChatFrameUtil = {
	AddMessageEventFilter = function(event, fn)
		filters[event] = filters[event] or {}
		table.insert(filters[event], fn)
	end,
}
env.issecretvalue = function(v)
	return type(v) == "table" and v.secret == true
end
env.CHAT_GUILD_DISCORD_GET = "|Hchannel:GUILD_DISCORD|h[Discord]|h %s: "
local names = { player = { "Will", "Stone" }, target = { "Mary", "Hill" } }
local isPlayer = true
env.UnitName = function(unit)
	local n = names[unit]
	if n then
		return n[1], n[2]
	end
end
env.UnitIsPlayer = function()
	return isPlayer
end
env.RegionalUniqueNamesEnabled = function()
	return true
end
env.Constants = {
	ChatFrameConstants = { MaxChatWindows = 2 },
	CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " ", CHARACTERNAME_REALMNAME_SEPARATOR = "-" },
}

env.C_ChatInfo = {} -- filled in by the /tt part below

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.HidesWhisper = function()
	return false
end
sandbox:load("Modules/Chat/Core.lua")
for _, file in ipairs({ "Emojis", "Keywords", "LinkInfo", "Extras" }) do
	sandbox:load("Modules/Chat/" .. file .. ".lua")
end
local Chat = K:GetModule("Chat")

-- ---------------------------------------------------------------------------
-- Web addresses
-- ---------------------------------------------------------------------------
local function Linked(text)
	return Chat.LinkURLs(text):match("|Hkkurl:([^|]+)|h")
end
local links = {
	["join discord.gg/abc123 now"] = "discord.gg/abc123",
	["see wowhead.com/forever/item=1."] = "wowhead.com/forever/item=1",
	["(twitch.tv/bob)"] = "twitch.tv/bob",
	["go to raider.io"] = "raider.io",
	["www.example.com"] = "www.example.com",
	["https://discord.gg/a"] = "https://discord.gg/a",
	["server 10.0.0.1:80"] = "10.0.0.1:80",
	["a.b then curseforge.com/wow"] = "curseforge.com/wow",
}
for text, want in pairs(links) do
	check(Linked(text) == want, text .. " links " .. want .. " (got " .. tostring(Linked(text)) .. ")")
end
for _, text in ipairs({ "e.g. this", "lol.ok", "in IF.Net profit", "bob@example.com", "wait...what", "gz.gg", "v1.15.4", "1.5g", "example.company", "inv.me" }) do
	check(Linked(text) == nil, text .. " is left alone (got " .. tostring(Linked(text)) .. ")")
end
local two = Chat.LinkURLs("discord.gg/a and wowhead.com/b")
check(select(2, two:gsub("|Hkkurl:", "")) == 2, "two addresses in a line both link")

-- ---------------------------------------------------------------------------
-- Every feature covers the same player chat
-- ---------------------------------------------------------------------------
local function Count(event)
	return filters[event] and #filters[event] or 0
end
C.Chat.KeywordCount = false
Chat:SetupEmojis()
Chat:SetupKeywords()
C.Chat.LootIcons = false
C.Chat.LinkItemLevel = true
Chat:SetupLinkInfo()
for _, event in ipairs({ "CHAT_MSG_GUILD", "CHAT_MSG_GUILD_DISCORD", "CHAT_MSG_COMMUNITIES_CHANNEL", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_BN_WHISPER" }) do
	check(Count(event) == 3, event .. " gets emojis, keywords and item levels (got " .. Count(event) .. ")")
end
check(Count("CHAT_MSG_BN_WHISPER_INFORM") == 2, "your own Battle.net whispers get item levels")
local urlEvents = {}
for _, event in ipairs(Chat.URL_EVENTS) do
	urlEvents[event] = true
end
check(urlEvents.CHAT_MSG_GUILD_DISCORD and urlEvents.CHAT_MSG_COMMUNITIES_CHANNEL, "links work in Discord and community chat")

check(Chat.ShortenLine("|Hchannel:GUILD_DISCORD|h[Discord]|h hi") == "|Hchannel:GUILD_DISCORD|h[D]|h hi", "the Discord tag is shortened")

-- ---------------------------------------------------------------------------
-- Your own name as a keyword
-- ---------------------------------------------------------------------------
local lineID = 0
local function Keyword(msg, id)
	local out = msg
	lineID = lineID + 1
	for _, fn in ipairs(filters.CHAT_MSG_PARTY) do
		local _, new = fn(nil, "CHAT_MSG_PARTY", out, "Bob", "", "", "", "", 0, 0, "", 0, id or lineID, "guid-bob")
		out = new or out
	end
	return out ~= msg
end
check(C.Chat.KeywordOwnName == true, "your own name is watched by default")
C.Chat.KeywordList = "healer"
Chat:RefreshKeywords()
check(Keyword("I will go"), "your name is highlighted")
C.Chat.KeywordOwnName = false
Chat:RefreshKeywords()
check(not Keyword("I will go"), "with the option off it is not")
check(Keyword("need healer"), "your other keywords still are")

-- Lines without an ID are separate lines, not one line seen again.
C.Chat.KeywordSound = true
C.Chat.WhisperSound = false
local now, sounds = 100, 0
env.GetTime = function()
	return now
end
env.PlaySound = function()
	sounds = sounds + 1
end
sandbox:load("Modules/Chat/Keywords.lua")
filters.CHAT_MSG_PARTY = {}
Chat:SetupKeywords()
Keyword("healer one", 0)
Keyword("healer one", 0)
now = 110
Keyword("healer two", 0)
check(sounds == 2, "a later line with no ID still chimes (got " .. sounds .. ")")

-- ---------------------------------------------------------------------------
-- Class colours switch on and off
-- ---------------------------------------------------------------------------
local colored = {}
env.ToggleChatColorNamesByClassGroup = function(on, group)
	colored[group] = on
end
env.KkthnxUIDB = env.KkthnxUIDB or {}
C.Chat.ClassColorNames = true
Chat:UpdateClassColors()
check(colored.SAY and colored.EMOTE and colored.GUILD_DISCORD and colored.COMMUNITIES_CHANNEL, "emotes, Discord and communities are coloured too")
check(colored.CHANNEL1 and colored.CHANNEL20, "numbered channels are coloured")
C.Chat.ClassColorNames = false
Chat:UpdateClassColors()
check(colored.SAY == false and colored.CHANNEL1 == false, "turning the option off puts the names back")
colored = {}
Chat:UpdateClassColors()
check(next(colored) == nil, "once off, the game's own setting is left to the player")
C.Chat.ClassColorNames = true
Chat:UpdateClassColors()
C.Chat.ClassColorNames = false
Chat:UpdateClassColors()
check(colored.SAY == false, "on and off again works a second time")

-- ---------------------------------------------------------------------------
-- Wheel
-- ---------------------------------------------------------------------------
local shift, ctrl, did
env.IsShiftKeyDown = function()
	return shift
end
env.IsControlKeyDown = function()
	return ctrl
end
local wheel = { GetInsertMode = function() end }
for _, name in ipairs({ "ScrollUp", "ScrollDown", "PageUp", "PageDown", "ScrollToTop", "ScrollToBottom" }) do
	wheel[name] = function()
		did = name
	end
end
local function Wheel(delta, s, c)
	shift, ctrl, did = s, c, nil
	Chat.OnMouseWheel(wheel, delta)
	return did
end
check(Wheel(1) == "ScrollUp" and Wheel(-1) == "ScrollDown", "the plain wheel scrolls a line")
check(Wheel(1, false, true) == "PageUp" and Wheel(-1, false, true) == "PageDown", "Ctrl scrolls a page")
check(Wheel(1, true) == "ScrollToTop" and Wheel(-1, true) == "ScrollToBottom", "Shift jumps to the end")

-- ---------------------------------------------------------------------------
-- /tt
-- ---------------------------------------------------------------------------
local sent, opened, printed, locked
env.C_ChatInfo.SendChatMessage = function(msg, kind, _, target)
	sent = kind .. ">" .. target .. ">" .. msg
end
env.C_ChatInfo.InChatMessagingLockdown = function()
	return locked
end
env.ChatFrameUtil.SendTellWithMessage = function(name, text)
	opened = name .. ">" .. text
end
K.Print = function(msg)
	printed = msg
end
env.SlashCmdList = {}
C.Chat.RememberSent = false
C.Chat.ChannelColorMemory = false
C.Chat.NameLevels = false
C.Chat.GroupLearned = false
Chat:SetupExtras()
local function TT(msg)
	sent, opened, printed = nil, nil, nil
	env.SlashCmdList.KKUI_TELLTARGET(msg)
	sandbox:runTimers()
end
check(env.SLASH_KKUI_TELLTARGET1 == "/tt", "the command is /tt")
TT("  hello there ")
check(sent == "WHISPER>Mary Hill>hello there", "/tt whispers the target by both names (got " .. tostring(sent) .. ")")
TT("")
check(opened == "Mary Hill>" and not sent, "/tt alone opens a whisper to the target")
locked = true
TT("hello")
check(opened == "Mary Hill>hello" and not sent, "while chat is locked the whisper is left in the box to send")
locked = false
isPlayer = false
TT("hello")
check(not sent and not opened and printed, "without a player target it says so")
isPlayer = true
names.target = { { secret = true } }
TT("hello")
check(not sent and not opened and printed, "a hidden name is not whispered")
