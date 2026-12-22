-- Gold seller ads, blocked words and the senders never judged (Modules/Chat/Filter.lua).
local env = sandbox.env

-- Capture what the file registers with the chat filter system.
local registered = {}
env.ChatFrameUtil = {
	AddMessageEventFilter = function(event, fn)
		registered[event] = fn
	end,
}

local PLAYER_GUID = "Player-1-00000001"
local FRIEND_GUID = "Player-1-00000002"
local GUILD_GUID = "Player-1-00000003"
local GROUP_GUID = "Player-1-00000004"
local BNET_GUID = "Player-1-00000005"
local STRANGER_GUID = "Player-1-00000009"

env.UnitGUID = function(unit)
	return unit == "player" and PLAYER_GUID or nil
end
env.UnitName = function(unit)
	if unit == "player" then
		return "Elise", "Dupont"
	end
end
env.Ambiguate = function(name)
	return (name:gsub("%-.*$", ""))
end
env.issecretvalue = function(v)
	return type(v) == "table" and v.secret == true
end
env.C_FriendList = {
	IsFriend = function(guid)
		return guid == FRIEND_GUID
	end,
}
env.C_BattleNet = {
	GetAccountInfoByGUID = function(guid)
		return guid == BNET_GUID and {} or nil
	end,
}
env.IsGuildMember = function(guid)
	return guid == GUILD_GUID
end
env.C_PartyInfo = {
	IsGUIDInGroup = function(guid)
		return guid == GROUP_GUID
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K:NewModule("Chat")
sandbox:load("Modules/Chat/Filter.lua")
local Chat = K:GetModule("Chat")

C.Chat.Enable = true
C.Chat.GoldSpamFilter = true
C.Chat.BlockedWords = ""

-- ---------------------------------------------------------------------------
-- Registration
-- ---------------------------------------------------------------------------
for _, event in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_WHISPER" }) do
	check(registered[event] == Chat.AdMessageFilter, "ad filter registered for " .. event)
end
check(registered.CHAT_MSG_GUILD == nil, "guild chat is not filtered")
check(registered.CHAT_MSG_PARTY == nil, "party chat is not filtered")

-- ---------------------------------------------------------------------------
-- Spam that must be caught
-- ---------------------------------------------------------------------------
local spam = {
	"WWW.G4MERSHOP.COM - Cheapest WoW Gold, fast delivery, 10% off with code KK",
	"Cheap gold! visit mmogoldz.com for instant delivery",
	"Selling gold cheap, fast delivery 24/7, best price on the server",
	"wts gold 1000g = 5$ paypal, pst",
	"1000g for 9.99 USD, safe and fast, whisper me",
	"gold4cheap (dot) com use code VIP for bonus",
	"g o l d 4 u . c o m cheap gold",
	"Buy wow gold at goldkingz [dot] net",
	"Visit G4MERUSH dot COM, 15% off all gold",
	"\239\189\135\239\189\143\239\189\140\239\189\132\239\189\147\239\189\136\239\189\143\239\189\144\239\188\142\239\189\131\239\189\143\239\189\141 cheap gold",
	"\226\152\133\226\152\133\226\152\133 MMOGOLD\227\128\130COM \226\152\133\226\152\133\226\152\133 cheapest gold, instant delivery",
	"Hello friend, power leveling 1-60 in 3 days, legit and safe, 50 euros, visit lvlboost.xyz",
	"gamegold.vip - cheap gold, discount code WOW",
	"Cheapest gold on the market, 100k gold 20$, skype me",
	"wow gold shop: goldz , com - lowest prices guaranteed",
	"Real money for your gold! contact rmtking.ru",
}
for _, line in ipairs(spam) do
	check(Chat.IsAd(line), "ad caught: " .. line .. " (score " .. Chat.ScoreAd(line) .. ")")
end

-- ---------------------------------------------------------------------------
-- Normal chat that must be shown
-- ---------------------------------------------------------------------------
local ham = {
	"WTS [Arcanite Bar] 5g each, cheap, pst",
	"WTS |cff1eff00|Hitem:12360::::::::60:::::|h[Arcanite Bar]|h|r 5g, pst",
	"WTB Gold Ore 1g each, paying well",
	"selling gold bars and gold ore, pst",
	"LFM ZG, need tank and heals, logs on warcraftlogs.com",
	"Join our guild discord: discord.gg/abcdef, fast sign ups",
	"check raider.io for my score",
	"check raider dot io lol",
	"anyone know a cheap way to make gold?",
	"I paid 15 USD for the sub this month",
	"lf enchanter for crusader, tip 5g, cheap mats provided",
	"WTS mage portals, safe and fast, 1g tip",
	"Selling stuff in IF. Net profit is great today",
	"5g. Come to Ironforge bank",
	"the auction house is in stock of everything, best price today",
	"wowhead.com/item=19019 is the link you want",
	"guild recruiting! visit our website for info",
	"WTS [Lionheart Helm] 400g, can show stats",
	"LF boost through Deadmines, paying 5g",
	"I'm a dot com era kid",
	"e.g. take the boat to Menethil",
	"Élise Dupont ты где? жду у банка",
	"OMG $$$ this drop rate lol",
	"",
}
for _, line in ipairs(ham) do
	check(not Chat.IsAd(line), "normal chat shown: " .. line .. " (score " .. Chat.ScoreAd(line) .. ")")
end
check(Chat.ScoreAd(nil) == 0, "nil message scores 0")

-- ---------------------------------------------------------------------------
-- Blocked words
-- ---------------------------------------------------------------------------
local words = Chat.ParseBlockedWords(" boost ,  carry run, ass,[Hand of Ragnaros], Élise , , ")
check(#words == 5, "five entries parsed, blanks dropped")
check(Chat.HasBlockedWord("Selling BOOST through SM", words), "blocked word matches ignoring case")
check(Chat.HasBlockedWord("cheap carry   run today", words), "phrase matches across extra spaces")
check(not Chat.HasBlockedWord("this class is fun", words), "a blocked word inside a longer word is not hit")
check(not Chat.HasBlockedWord("boosting is fine", words), "only whole words match")
check(Chat.HasBlockedWord("boost!", words), "punctuation ends a word")
check(Chat.HasBlockedWord("WTS [Hand of Ragnaros] 2000g", words), "magic characters are escaped")
check(Chat.HasBlockedWord("WTS |cffa335ee|Hitem:17182::::::::60:::::|h[Hand of Ragnaros]|h|r", words), "link text is matched")
check(Chat.HasBlockedWord("hi Élise", words), "accented word matches")
check(not Chat.HasBlockedWord("hi Élisette", words), "accented word only matches whole")
check(not Chat.HasBlockedWord("nothing to see", words), "clean line passes")
check(not Chat.HasBlockedWord("boost", {}), "empty list blocks nothing")
check(#Chat.ParseBlockedWords("") == 0, "empty text gives no patterns")
check(#Chat.ParseBlockedWords(nil) == 0, "nil text gives no patterns")
local odd = Chat.ParseBlockedWords("100%, (lol, ^^")
check(Chat.HasBlockedWord("it is 100% done", odd), "percent entry matches literally")
check(Chat.HasBlockedWord("(lol) ok", odd), "bracket entry matches literally")
check(Chat.HasBlockedWord("^^ hehe", odd), "caret entry matches literally")

-- The starter list: seller lines the ad score lets through are hidden, and no
-- normal line above is.
local starter = Chat.ParseBlockedWords(K.ConfigDefaults.Chat.BlockedWords)
check(#starter > 0, "the list starts filled")
for _, line in ipairs({
	"WTS account 60 rogue full epic, pst",
	"Selling my account, 60 mage",
	"Powerleveling 1-60, whisper me",
	"power  leveling all classes, pst",
	"Best boosting service on the server",
	"Come play at our casino, x2 payouts",
}) do
	check(not Chat.IsAd(line), "the ad score alone lets it through: " .. line)
	check(Chat.HasBlockedWord(line, starter), "the starter list hides: " .. line)
end
for _, line in ipairs(ham) do
	check(not Chat.HasBlockedWord(line, starter), "the starter list leaves: " .. line)
end
for _, line in ipairs({ "WTS boost SM cath, 3g a run", "LF someone leveling in Westfall", "is this account wide?", "WTS Gold Ring" }) do
	check(not Chat.HasBlockedWord(line, starter), "the starter list leaves: " .. line)
end

-- ---------------------------------------------------------------------------
-- Senders never judged
-- ---------------------------------------------------------------------------
check(Chat.IsExemptSender("Elise Dupont", "", PLAYER_GUID), "you are exempt")
check(Chat.IsExemptSender("Elise Dupont", "", nil), "you are exempt by full name without a GUID")
check(Chat.IsExemptSender("Some One", "", FRIEND_GUID), "a friend is exempt")
check(Chat.IsExemptSender("Some One", "", BNET_GUID), "a Battle.net friend is exempt")
check(Chat.IsExemptSender("Some One", "", GUILD_GUID), "a guild member is exempt")
check(Chat.IsExemptSender("Some One", "", GROUP_GUID), "a group member is exempt")
check(Chat.IsExemptSender("Game Master", "GM", STRANGER_GUID), "a GM is exempt")
check(Chat.IsExemptSender("Dev Person", "DEV", STRANGER_GUID), "a developer is exempt")
check(not Chat.IsExemptSender("Gold Seller", "", STRANGER_GUID), "a stranger is judged")
check(not Chat.IsExemptSender("Gold Seller", "", { secret = true }), "a secret GUID gives no exemption")
check(not Chat.IsExemptSender("Elise Martin", "", STRANGER_GUID), "same first name, other surname is a stranger")

-- ---------------------------------------------------------------------------
-- The filter as Blizzard calls it: (frame, event, msg, author, ..., flags 6th, lineID 11th, guid 12th)
-- ---------------------------------------------------------------------------
local AD = "Cheapest gold! visit mmogoldz.com for instant delivery"
local lineID = 100
local function Run(event, msg, author, flags, guid)
	lineID = lineID + 1
	return Chat.AdMessageFilter(nil, event, msg, author, "", "", "", flags or "", 0, 0, "", 0, lineID, guid)
end

check(Run("CHAT_MSG_CHANNEL", AD, "Gold Seller", "", STRANGER_GUID) == true, "stranger's ad in a channel is hidden")
check(Run("CHAT_MSG_WHISPER", AD, "Gold Seller", "", STRANGER_GUID) == true, "stranger's ad by whisper is hidden")
check(Run("CHAT_MSG_SAY", "WTS [Arcanite Bar] 5g", "Trader Joe", "", STRANGER_GUID) == false, "normal trade line is shown")
check(Run("CHAT_MSG_CHANNEL", AD, "Some One", "", FRIEND_GUID) == false, "friend's line is never hidden")
check(Run("CHAT_MSG_CHANNEL", AD, "Some One", "", GUILD_GUID) == false, "guild member's line is never hidden")
check(Run("CHAT_MSG_CHANNEL", AD, "Some One", "", GROUP_GUID) == false, "group member's line is never hidden")
check(Run("CHAT_MSG_CHANNEL", AD, "Elise Dupont", "", PLAYER_GUID) == false, "your own line is never hidden")
check(Run("CHAT_MSG_YELL", AD, "Game Master", "GM", STRANGER_GUID) == false, "GM line is never hidden")
check(Run("CHAT_MSG_CHANNEL", { secret = true }, "Gold Seller", "", STRANGER_GUID) == false, "secret text is left alone")
check(Run("CHAT_MSG_CHANNEL", AD, { secret = true }, "", STRANGER_GUID) == false, "secret author is left alone")

-- Same verdict for every window showing one line.
local first = Chat.AdMessageFilter(nil, "CHAT_MSG_CHANNEL", AD, "Gold Seller", "", "", "", "", 0, 0, "", 0, 9001, STRANGER_GUID)
local second = Chat.AdMessageFilter(nil, "CHAT_MSG_CHANNEL", AD, "Gold Seller", "", "", "", "", 0, 0, "", 0, 9001, STRANGER_GUID)
check(first == true and second == true, "two windows get the same verdict")

-- Line ID 0 (or none) is never cached: an ad then a clean line both on ID 0 get their own verdicts.
check(Chat.AdMessageFilter(nil, "CHAT_MSG_CHANNEL", AD, "Gold Seller", "", "", "", "", 0, 0, "", 0, 0, STRANGER_GUID) == true, "ad on line ID 0 is hidden")
check(Chat.AdMessageFilter(nil, "CHAT_MSG_CHANNEL", "WTS [Arcanite Bar] 5g", "Trader Joe", "", "", "", "", 0, 0, "", 0, 0, STRANGER_GUID) == false, "clean line on line ID 0 is not given the cached ad verdict")
check(Chat.AdMessageFilter(nil, "CHAT_MSG_CHANNEL", "WTS [Arcanite Bar] 5g", "Trader Joe", "", "", "", "", 0, 0, "", 0, nil, STRANGER_GUID) == false, "line without an ID is judged on its own")

-- Live settings.
C.Chat.GoldSpamFilter = false
check(Run("CHAT_MSG_CHANNEL", AD, "Gold Seller", "", STRANGER_GUID) == false, "ad shown with the option off")
C.Chat.BlockedWords = "boost, carry"
check(Run("CHAT_MSG_CHANNEL", "WTS Boost through SM", "Trader Joe", "", STRANGER_GUID) == true, "blocked word hides a stranger's line")
check(Run("CHAT_MSG_WHISPER", "need a carry?", "Trader Joe", "", STRANGER_GUID) == true, "blocked word hides a whisper")
check(Run("CHAT_MSG_CHANNEL", "WTS Boost through SM", "Some One", "", GUILD_GUID) == false, "blocked word never hides a guild member")
check(Run("CHAT_MSG_CHANNEL", "WTS Boost through SM", "Elise Dupont", "", PLAYER_GUID) == false, "blocked word never hides your own line")
C.Chat.BlockedWords = "carry"
check(Run("CHAT_MSG_CHANNEL", "WTS Boost through SM", "Trader Joe", "", STRANGER_GUID) == false, "list change takes effect without a reload")
C.Chat.BlockedWords = ""
C.Chat.GoldSpamFilter = true
C.Chat.Enable = false
check(Run("CHAT_MSG_CHANNEL", AD, "Gold Seller", "", STRANGER_GUID) == false, "nothing hidden with the chat module off")
C.Chat.Enable = true

-- ---------------------------------------------------------------------------
-- Repeated lines: a line ID of 0 is no line ID
-- ---------------------------------------------------------------------------
env.GetTime = function()
	return 1000
end
C.Chat.SpamFilter = true
Chat:EnableFilter()
local repeats = registered.CHAT_MSG_CHANNEL
local function Line(text, id)
	return repeats(nil, "CHAT_MSG_CHANNEL", text, "Some One", "", "", "", "", 0, 0, "", 0, id, STRANGER_GUID)
end
check(not Line("first text", 0), "a new line shows")
check(Line("first text", 0), "its repeat is hidden")
check(not Line("second text", 0), "another line with ID 0 is judged on its own")
check(not Line("third text", 7) and not Line("third text", 7), "one line asked twice by two windows gets one answer")
