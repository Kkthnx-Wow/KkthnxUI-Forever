--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Extras.lua
	Purpose:
		Small chat helpers that each stand alone.

		Sent lines are remembered across logins, so the up and down arrows in the
		edit box reach back into the last session. Secure commands are never kept.

		/tt and a message whispers your target. On its own it opens the chat box
		on a whisper to them.

		/gr and a message goes to the group you are in, whichever kind it is.

		/find and a word lists the matching lines of the chat window you are
		looking at in the copy window.

		The longer scrollback option and /cls were removed. SetMaxLines and
		Clear called from addon code replace the chat window's line list under the
		addon's taint. Blizzard's battleground join and leave summary then prints
		into that list from its OnUpdate, turns tainted, and fails every frame when
		it next walks its player table, which spammed "players have joined the
		battle" and the "iterate a table" error.

		Loot, money, currency and experience lines can be shortened, for example
		"Loot: [Linen Cloth] x2" in place of the full sentence. The patterns are
		built from the game's own text, so they follow the client language, and a
		line that does not match is left as it was. Reputation, skill, quest,
		AFK and DND, friend and exploration lines are shortened the same way.

		Money in loot and reward lines can be drawn with coin icons, whether or
		not the line is shortened. A burst of "You have learned" lines from a
		trainer can be printed as one line.

		Channel colours are remembered by channel name. The game keeps colours by
		channel number, and numbers move between sessions, so the colour you gave
		Trade can land on another channel. When a channel turns up under a new
		number its colour is put back.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Chat")

local _G = _G
local ipairs = ipairs
local select = select
local type = type
local format = string.format
local gsub = string.gsub
local match = string.match
local strupper = string.upper
local tconcat = table.concat
local tremove = table.remove
local tonumber = tonumber
local C_Timer = C_Timer
local hooksecurefunc = hooksecurefunc
local UnitGUID = UnitGUID
local UnitLevel = UnitLevel
local UnitIsPlayer = UnitIsPlayer
local IsInGroup = IsInGroup
local IsInRaid = IsInRaid
local IsInGuild = IsInGuild
local GetNumGroupMembers = GetNumGroupMembers
local GetNumGuildMembers = GetNumGuildMembers
local GetGuildRosterInfo = GetGuildRosterInfo
local C_FriendList = C_FriendList
local C_GuildInfo = C_GuildInfo
local C_ChatInfo = C_ChatInfo
local pcall = pcall
local tostring = tostring
local wipe = wipe
local GetPlayerInfoByGUID = GetPlayerInfoByGUID
local C_Texture = C_Texture
local IsSecret = K.IsSecret

local NUM_FRAMES = Constants.ChatFrameConstants.MaxChatWindows
-- The chat edit boxes hold 32 lines of history, so keeping more only saved
-- lines the arrow keys could never reach. Read from the box when it is there.
local SENT_LIMIT = 32

-- Saved under the character key. The old "FirstName - Realm" key was shared by
-- every character with that first name on Forever. An entry still under it is
-- dropped, since it may belong to another character.
local CharKey = K.DropLegacyCharEntry

-- ---------------------------------------------------------------------------
-- Sent line memory
-- ---------------------------------------------------------------------------

local sentLines
local restoringSent, sentReady = false, false

local function IsSecureLine(text)
	local command = match(text, "^(/%S+)")
	return command and _G.IsSecureCmd and _G.IsSecureCmd(command) and true or false
end

local function RememberSent(_, text)
	if restoringSent or type(text) ~= "string" or IsSecret(text) or text == "" then
		return
	end
	if IsSecureLine(text) then
		return
	end
	if sentLines[#sentLines] == text then
		return
	end
	sentLines[#sentLines + 1] = text
	while #sentLines > SENT_LIMIT do
		tremove(sentLines, 1)
	end
end

-- The saved lines, oldest first so the newest is one arrow press away.
local function FillHistory(editBox)
	restoringSent = true
	for _, line in ipairs(sentLines) do
		if type(line) == "string" then
			editBox:AddHistoryLine(line)
		end
	end
	restoringSent = false
end

-- Gives an edit box the saved lines and remembers what is sent from it. Every
-- window has its own box and its own history. Also called for each whisper window as it is styled.
function Module:AttachSentLines(editBox)
	if not sentReady or not editBox or editBox.KKUI_SentLines or not editBox.AddHistoryLine then
		return
	end
	editBox.KKUI_SentLines = true
	FillHistory(editBox)
	hooksecurefunc(editBox, "AddHistoryLine", RememberSent)
	-- The game empties the history of a whisper window it uses again.
	hooksecurefunc(editBox, "ClearHistory", FillHistory)
end

local function SetupSentMemory()
	local db = _G.KkthnxUIDB
	if type(db) ~= "table" then
		return
	end
	db.chatSent = db.chatSent or {}
	local key = CharKey(db.chatSent)
	if not key then
		return
	end
	db.chatSent[key] = db.chatSent[key] or {}
	sentLines = db.chatSent[key]

	local mainBox = _G.ChatFrame1EditBox
	local boxLines = mainBox and mainBox.GetHistoryLines and mainBox:GetHistoryLines()
	if type(boxLines) == "number" and boxLines > 0 then
		SENT_LIMIT = boxLines
	end
	-- Lists saved under the old, larger limit are trimmed to the newest lines.
	while #sentLines > SENT_LIMIT do
		tremove(sentLines, 1)
	end

	sentReady = true
	for i = 1, NUM_FRAMES do
		Module:AttachSentLines(_G["ChatFrame" .. i .. "EditBox"])
	end
end

-- With the option off, the lines this character had saved are dropped, so
-- turning it off also forgets them.
local function ForgetSentLines()
	local db = _G.KkthnxUIDB
	if type(db) ~= "table" or type(db.chatSent) ~= "table" then
		return
	end
	local key = CharKey(db.chatSent)
	if key then
		db.chatSent[key] = nil
	end
end

-- ---------------------------------------------------------------------------
-- Finding lines
-- ---------------------------------------------------------------------------

local function SetupFindCommand()
	-- /find words: the lines in the window you are looking at that contain them,
	-- in the copy window, where they can be read, scrolled and copied.
	_G.SLASH_KKUI_FINDCHAT1 = "/find"
	_G.SlashCmdList.KKUI_FINDCHAT = function(msg)
		msg = msg and msg:match("^%s*(.-)%s*$") or ""
		if msg == "" then
			K.Print(L["Type /find and a word to search the chat window you are looking at."])
			return
		end
		Module:CopyChat(nil, msg)
	end
end

-- ---------------------------------------------------------------------------
-- Whisper your target
-- ---------------------------------------------------------------------------

-- The target's name as a whisper needs it. First names are not unique on
-- Forever, so the surname is joined on. nil when there is no player targeted or
-- the game hides the name.
local function TargetWhisperName()
	local isPlayer = UnitIsPlayer("target")
	if IsSecret(isPlayer) or not isPlayer then
		return nil
	end
	local name, second = _G.UnitName("target")
	if IsSecret(name) or IsSecret(second) or not name then
		return nil
	end
	if not second or second == "" then
		return name
	end
	local separators = _G.Constants.CharacterNameSeparatorConsts
	local unique = _G.RegionalUniqueNamesEnabled and _G.RegionalUniqueNamesEnabled()
	return name .. (unique and separators.CHARACTERNAME_SURNAME_SEPARATOR or separators.CHARACTERNAME_REALMNAME_SEPARATOR) .. second
end

local function SetupTellTarget()
	_G.SLASH_KKUI_TELLTARGET1 = "/tt"
	_G.SlashCmdList.KKUI_TELLTARGET = function(msg)
		local name = TargetWhisperName()
		if not name then
			K.Print(L["Target a player first, then type /tt and your message."])
			return
		end
		msg = msg and msg:match("^%s*(.-)%s*$") or ""
		-- Addons cannot send while the game locks chat, so the whisper is left in
		-- the chat box for the player to send.
		if msg ~= "" and not C_ChatInfo.InChatMessagingLockdown() then
			C_ChatInfo.SendChatMessage(msg, "WHISPER", nil, name)
			return
		end
		-- The game clears and closes the chat box right after a slash command, so
		-- it is opened again on the next frame.
		C_Timer.After(0, function()
			_G.ChatFrameUtil.SendTellWithMessage(name, msg, _G.SELECTED_DOCK_FRAME)
		end)
	end
end

-- ---------------------------------------------------------------------------
-- Whatever group you are in
-- ---------------------------------------------------------------------------

local function SetupGroupChat()
	_G.SLASH_KKUI_GROUPCHAT1 = "/gr"
	_G.SlashCmdList.KKUI_GROUPCHAT = function(msg)
		local chatType = (IsInGroup(_G.LE_PARTY_CATEGORY_INSTANCE) and "INSTANCE_CHAT") or (IsInRaid() and "RAID") or (IsInGroup() and "PARTY")
		if not chatType then
			K.Print(L["You are not in a group."])
			return
		end
		msg = msg and msg:match("^%s*(.-)%s*$") or ""
		if msg ~= "" and not C_ChatInfo.InChatMessagingLockdown() then
			C_ChatInfo.SendChatMessage(msg, chatType)
			return
		end
		-- As with /tt, left in the chat box when addons cannot send.
		C_Timer.After(0, function()
			_G.ChatFrameUtil.OpenChat(_G["SLASH_" .. chatType .. "1"] .. " " .. msg, _G.SELECTED_DOCK_FRAME)
		end)
	end
end

-- ---------------------------------------------------------------------------
-- Short system lines
-- ---------------------------------------------------------------------------

-- A string with numbered arguments gives no pattern, and its lines stay long.
-- The reputation bonus lines print the bonus as %.1f, which FormatToPattern
-- does not know, so it is read as text here.
local function Compile(global)
	local text = _G[global]
	if type(text) == "string" then
		text = gsub(text, "%%%.%d+f", "%%s")
	end
	return K.FormatToPattern(text)
end

-- Tried in order, the longer forms first, since "You receive loot: %s" would
-- also take a line meant for "You receive loot: %sx%d". The quest complete
-- line is only "%s completed.", which reads almost anything, so it goes last.
-- Templates without words are not translated.
local RULES = {
	{ "FACTION_STANDING_INCREASED_BONUS", "+%2$s %1$s (+%3$s)", true },
	{ "FACTION_STANDING_INCREASED_ACH_BONUS", "+%2$s %1$s (+%3$s)", true },
	{ "FACTION_STANDING_INCREASED", "+%2$s %1$s", true },
	{ "FACTION_STANDING_DECREASED", "-%2$s %1$s", true },
	{ "FACTION_STANDING_INCREASED_GENERIC", "+ %s", true },
	{ "FACTION_STANDING_DECREASED_GENERIC", "- %s", true },
	{ "SKILL_RANK_UP", "%s %s", true },
	{ "ERR_SKILL_GAINED_S", "New skill: %s" },
	{ "ERR_QUEST_ACCEPTED_S", "Quest: %s" },
	{ "MARKED_AFK_MESSAGE", "AFK: %s" },
	{ "MARKED_AFK", "AFK" },
	{ "CLEARED_AFK", "No longer AFK" },
	{ "MARKED_DND", "DND: %s" },
	{ "CLEARED_DND", "No longer DND" },
	-- The name stays a player link, so it can still be clicked to whisper.
	{ "ERR_FRIEND_ONLINE_SS", "|Hplayer:%1$s|h[%2$s]|h online" },
	{ "ERR_FRIEND_OFFLINE_S", "%s offline" },
	{ "ERR_ZONE_EXPLORED_XP", "Discovered: %s (+%s XP)" },
	{ "ERR_ZONE_EXPLORED", "Discovered: %s" },
	{ "LOOT_ITEM_SELF_MULTIPLE", "Loot: %s x%s" },
	{ "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "Loot: %s x%s" },
	{ "LOOT_ITEM_CREATED_SELF_MULTIPLE", "Created: %s x%s" },
	{ "LOOT_ITEM_SELF", "Loot: %s" },
	{ "LOOT_ITEM_PUSHED_SELF", "Loot: %s" },
	{ "LOOT_ITEM_CREATED_SELF", "Created: %s" },
	{ "LOOT_ITEM_MULTIPLE", "%s looted %s x%s" },
	{ "LOOT_ITEM", "%s looted %s" },
	{ "CURRENCY_GAINED_MULTIPLE", "Currency: %s x%s" },
	{ "CURRENCY_GAINED", "Currency: %s" },
	{ "YOU_LOOT_MONEY", "Money: %s" },
	{ "LOOT_MONEY_SPLIT", "Money: %s" },
	{ "ERR_QUEST_REWARD_MONEY_S", "Money: %s" },
	{ "ERR_QUEST_REWARD_EXP_I", "XP: +%s" },
	{ "COMBATLOG_XPGAIN_EXHAUSTION1_GROUP", "XP: +%2$s (%1$s, %3$s %4$s, +%5$s group)" },
	{ "COMBATLOG_XPGAIN_EXHAUSTION1", "XP: +%2$s (%1$s, %3$s %4$s)" },
	{ "COMBATLOG_XPGAIN_FIRSTPERSON_GROUP", "XP: +%2$s (%1$s, +%3$s group)" },
	{ "COMBATLOG_XPGAIN_FIRSTPERSON", "XP: +%2$s (%1$s)" },
	{ "COMBATLOG_XPGAIN_FIRSTPERSON_UNNAMED_GROUP", "XP: +%s (+%s group)" },
	{ "COMBATLOG_XPGAIN_FIRSTPERSON_UNNAMED", "XP: +%s" },
	{ "ERR_QUEST_COMPLETE_S", "Completed: %s" },
}

local compiled

-- Lua 5.1 format has no numbered arguments, so the reordered templates are
-- filled by hand. Filled by hand in every case, so a translation with more
-- %s than the line has captures gets blanks instead of an error.
local function Fill(template, ...)
	local args = { ... }
	if template:find("%$") then
		return (gsub(template, "%%(%d)%$s", function(n)
			return args[n + 0] or ""
		end))
	end
	local i = 0
	return (gsub(template, "%%s", function()
		i = i + 1
		return args[i] or ""
	end))
end

local function ShortText(msg)
	-- Captures go straight into locals, so a line that matches no rule, which
	-- is most of them, makes no table. Five is the most any rule captures.
	for _, rule in ipairs(compiled) do
		local a, b, c, d, e = match(msg, rule[1])
		if a then
			return Fill(rule[2], a, b, c, d, e)
		end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Coin icons
-- ---------------------------------------------------------------------------

-- Money in these lines is the game's "%d Gold" strings joined by commas or
-- spaces. Each amount gets the coin picture after its number, and the commas
-- between coins go, since the pictures already set them apart.
local COINS = {
	{ "GOLD_AMOUNT", "Coin_Gold.tga" },
	{ "SILVER_AMOUNT", "Coin_Silver.tga" },
	{ "COPPER_AMOUNT", "Coin_Copper.tga" },
}

-- The game's amount string for each coin picture, to turn it back into words.
local COIN_WORDS = {
	Gold = "GOLD_AMOUNT",
	Silver = "SILVER_AMOUNT",
	Copper = "COPPER_AMOUNT",
}

local coinPatterns

local function BuildCoins()
	coinPatterns = {}
	for _, coin in ipairs(COINS) do
		local text = _G[coin[1]]
		-- A client without the string, or with one that has no number in it,
		-- keeps that coin as text.
		if type(text) == "string" and not IsSecret(text) and (text:find("%%d") or text:find("%%s")) then
			local pattern = gsub(text, "%%[ds]", "\001")
			pattern = gsub(pattern, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
			pattern = gsub(pattern, "\001", "(%%d+)")
			coinPatterns[#coinPatterns + 1] = { pattern, "%1|T" .. K.MediaFolder .. "Textures\\" .. coin[2] .. ":0|t" }
		end
	end
end

local CoinMarkup = K.CoinMarkup
Module.CoinMarkup = CoinMarkup

local function CoinText(text)
	if not coinPatterns then
		BuildCoins()
	end
	text = CoinMarkup(text)
	local changed = false
	for _, coin in ipairs(coinPatterns) do
		local count
		text, count = gsub(text, coin[1], coin[2])
		changed = changed or count > 0
	end
	if changed then
		text = gsub(text, "(Coin_%a+%.tga:0|t),%s*(%d)", "%1 %2")
	end
	return text
end
Module.CoinText = CoinText

-- Copy Chat and /find drop every texture, so a coin line would read as bare
-- numbers. Each "5<gold picture>" goes back to the game's "5 Gold".
local function CoinWords(count, kind)
	local text = _G[COIN_WORDS[kind]]
	if type(text) ~= "string" or IsSecret(text) then
		return nil
	end
	return (gsub(text, "%%[ds]", count, 1))
end

function Module.RestoreCoins(text)
	if not text:find("Coin_", 1, true) then
		return text
	end
	return (gsub(text, "(%d+)|T[^|]-Coin_(%a+)%.tga:0|t", CoinWords))
end

-- ---------------------------------------------------------------------------
-- The rewrite filter
-- ---------------------------------------------------------------------------

-- Money turns up in looted coins and splits, and in quest rewards.
local COIN_EVENTS = {
	CHAT_MSG_MONEY = true,
	CHAT_MSG_SYSTEM = true,
}

-- Short lines and coin icons are one filter, so the order is fixed: the line
-- is shortened first and the money in the result gets its icons. Two filters
-- would each see the other's output. On loot lines the link filters
-- (LinkInfo.lua) have already run, so the link can carry an icon in front and
-- an item level inside its brackets. That only works because K.FormatToPattern
-- turns each %s into a loose (.-): a tighter capture would stop loot lines
-- shortening.
local function Rewrite(frame, event, msg, ...)
	if type(msg) ~= "string" or IsSecret(msg) then
		return false
	end
	-- A whisper window keeps only the system lines about its own player, and finds
	-- them by their full text.
	if event == "CHAT_MSG_SYSTEM" and frame and frame.privateMessageList then
		return false
	end
	local db = C.Chat
	-- With short lines off, coins are only looked for where money turns up.
	if not db.ShortLines and not COIN_EVENTS[event] then
		return false
	end
	local text = db.ShortLines and compiled and ShortText(msg) or msg
	if db.CoinIcons then
		text = CoinText(text)
	end
	if text == msg then
		return false
	end
	return false, text, ...
end

local SHORT_EVENTS = {
	"CHAT_MSG_LOOT",
	"CHAT_MSG_CURRENCY",
	"CHAT_MSG_MONEY",
	"CHAT_MSG_COMBAT_XP_GAIN",
	"CHAT_MSG_COMBAT_FACTION_CHANGE",
	"CHAT_MSG_SKILL",
	"CHAT_MSG_SYSTEM",
}

local function SetupRewrite()
	compiled = {}
	for _, rule in ipairs(RULES) do
		local pattern = Compile(rule[1])
		if pattern then
			compiled[#compiled + 1] = { pattern, rule[3] and rule[2] or L[rule[2]] }
		end
	end
	for _, event in ipairs(SHORT_EVENTS) do
		_G.ChatFrameUtil.AddMessageEventFilter(event, Rewrite)
	end
end

-- ---------------------------------------------------------------------------
-- Learned spells
-- ---------------------------------------------------------------------------

-- A trainer visit prints a line per spell. Those lines are held back and,
-- once none has come for half a second, printed as one: "Learned: [a], [b]".
-- Every chat window that shows system lines runs the filter for the same line,
-- so each window keeps its own list and gets its own combined line.
local LEARN_DELAY = 0.5

local LEARN_RULES = {
	{ "ERR_LEARN_SPELL_S", "learned" },
	{ "ERR_LEARN_ABILITY_S", "learned" },
	{ "ERR_LEARN_PASSIVE_S", "learned" },
	{ "ERR_LEARN_RECIPE_S", "learned" },
	{ "ERR_SPELL_UNLEARNED_S", "unlearned" },
}

local learnPatterns
-- Windows in the order they first got a line, each with its lists by kind.
local learnFrames, learnLists = {}, {}
local learnBurst = 0

local function PrintLearned()
	local info = _G.ChatTypeInfo and _G.ChatTypeInfo.SYSTEM
	local r, g, b = info and info.r or 1, info and info.g or 1, info and info.b or 0
	for _, frame in ipairs(learnFrames) do
		local lists = learnLists[frame]
		if lists.learned then
			frame:AddMessage(format(L["Learned: %s"], tconcat(lists.learned, ", ")), r, g, b)
		end
		if lists.unlearned then
			frame:AddMessage(format(L["Unlearned: %s"], tconcat(lists.unlearned, ", ")), r, g, b)
		end
	end
	wipe(learnFrames)
	wipe(learnLists)
end

local function Hold(frame, kind, name)
	local lists = learnLists[frame]
	if not lists then
		lists = {}
		learnLists[frame] = lists
		learnFrames[#learnFrames + 1] = frame
	end
	local list = lists[kind]
	if not list then
		list = {}
		lists[kind] = list
	end
	-- A spell the window already holds is not listed twice.
	for _, held in ipairs(list) do
		if held == name then
			return
		end
	end
	list[#list + 1] = name
end

local function GroupLearned(frame, _, msg)
	if not C.Chat.GroupLearned or type(msg) ~= "string" or IsSecret(msg) then
		return false
	end
	-- A whisper window drops these lines by itself, after the filters. Held and
	-- printed by us they would show up in it.
	if frame and frame.privateMessageList then
		return false
	end
	for _, rule in ipairs(learnPatterns) do
		local name = match(msg, rule[1])
		if name then
			Hold(frame or _G.DEFAULT_CHAT_FRAME, rule[2], name)
			-- Each line starts the wait again, and only the timer of the last
			-- line in the burst prints.
			learnBurst = learnBurst + 1
			local burst = learnBurst
			C_Timer.After(LEARN_DELAY, function()
				if burst == learnBurst then
					PrintLearned()
				end
			end)
			return true
		end
	end
	return false
end

local function SetupGroupLearned()
	learnPatterns = {}
	for _, rule in ipairs(LEARN_RULES) do
		local pattern = K.FormatToPattern(_G[rule[1]])
		if pattern then
			learnPatterns[#learnPatterns + 1] = { pattern, rule[2] }
		end
	end
	if #learnPatterns > 0 then
		_G.ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_SYSTEM", GroupLearned)
	end
end

-- ---------------------------------------------------------------------------
-- Channel colours by name
-- ---------------------------------------------------------------------------

local channelColors

-- "General - Elwynn Forest" and "General - Westfall" are the same channel to
-- the player, so the zone part is left off the key.
local function ChannelKey(name)
	if type(name) ~= "string" or IsSecret(name) or name == "" then
		return nil
	end
	return (match(name, "^(.-) %- ") or name)
end

local function ForEachChannel(callback)
	local list = { _G.GetChannelList() }
	for i = 1, #list, 3 do
		local id, name = list[i], list[i + 1]
		local key = ChannelKey(name)
		if type(id) == "number" and key then
			callback(id, key)
		end
	end
end

-- The colour comes from the event itself. ChatTypeInfo is only updated by the
-- chat frame's own handler, which may run after ours.
local function SaveColor(key, r, g, b)
	if type(r) == "number" and type(g) == "number" and type(b) == "number" then
		channelColors[key] = { r, g, b }
	end
end

-- Put each known channel's colour back on whatever number it has now. A channel
-- seen for the first time keeps the colour the game gave it, and that becomes
-- its remembered colour.
local function ApplyColors()
	ForEachChannel(function(id, key)
		local saved = channelColors[key]
		local info = _G.ChatTypeInfo and _G.ChatTypeInfo["CHANNEL" .. id]
		if saved and info and info.r then
			if info.r ~= saved[1] or info.g ~= saved[2] or info.b ~= saved[3] then
				_G.ChangeChatColor("CHANNEL" .. id, saved[1], saved[2], saved[3])
			end
		elseif not saved and info then
			SaveColor(key, info.r, info.g, info.b)
		end
	end)
end

local function QueueApply()
	K.Coalesce("Chat.ApplyColors", 1, ApplyColors)
end

local function OnColorEvent(_, event, chatType, r, g, b)
	if event == "UPDATE_CHAT_COLOR" then
		-- A colour picked in the chat settings, remembered under the channel's
		-- name so it follows the channel to its next number. The game also sends
		-- this while loading its colours by number at login, which is exactly the
		-- mix-up being undone, so only a change made with the colour picker open
		-- counts as the player's choice.
		local picker = _G.ColorPickerFrame
		if not (picker and picker:IsShown()) then
			return
		end
		-- Blizzard upper-cases the type before using it, so the match does too.
		local id = type(chatType) == "string" and not IsSecret(chatType) and tonumber(match(strupper(chatType), "^CHANNEL(%d+)$"))
		if id then
			local name = select(2, _G.GetChannelName(id))
			local key = ChannelKey(name)
			if key then
				SaveColor(key, r, g, b)
			end
		end
		return
	end
	QueueApply()
end

local function SetupChannelColors()
	local db = _G.KkthnxUIDB
	if type(db) ~= "table" or not _G.GetChannelList or not _G.ChangeChatColor then
		return
	end
	db.chatChannelColors = db.chatChannelColors or {}
	channelColors = db.chatChannelColors

	Module:RegisterEvent("CHANNEL_UI_UPDATE", OnColorEvent)
	Module:RegisterEvent("CHAT_MSG_CHANNEL_NOTICE", OnColorEvent)
	Module:RegisterEvent("UPDATE_CHAT_COLOR", OnColorEvent)
	QueueApply()
end

-- ---------------------------------------------------------------------------
-- Levels and icons on names
-- ---------------------------------------------------------------------------

-- A player's level in front of their name, [42:Bob], coloured by how it
-- compares to yours, and optionally their race and class icons in front of the
-- brackets. The icons come from the sender's GUID, which the game can describe
-- for anyone who speaks. The level comes from the same call when the game fills
-- it in, and otherwise from the players it tells us about: your group, your
-- guild, your friends, and anyone you target or point at. A name with nothing
-- to add is left as it is.
--
-- Everything is keyed by GUID, read from the chat line itself, so two players
-- with the same first name never swap levels.
local MAX_KNOWN = 2000
local levels, knownCount = {}, 0

local function Remember(guid, level)
	if IsSecret(guid) or not guid or type(level) ~= "number" or IsSecret(level) or level <= 0 then
		return
	end
	if levels[guid] == nil then
		knownCount = knownCount + 1
		if knownCount > MAX_KNOWN then
			wipe(levels)
			knownCount = 1
		end
	end
	levels[guid] = level
end

local function RememberUnit(unit)
	local isPlayer = UnitIsPlayer(unit)
	if not IsSecret(isPlayer) and isPlayer then
		Remember(UnitGUID(unit), UnitLevel(unit))
	end
end

local function ReadGroup()
	RememberUnit("player")
	local prefix = IsInRaid() and "raid" or "party"
	for i = 1, GetNumGroupMembers() do
		RememberUnit(prefix .. i)
	end
end

-- The roster walk is not documented for this client, so it may be missing.
local function ReadGuild()
	if not GetGuildRosterInfo then
		return
	end
	for i = 1, GetNumGuildMembers() do
		local _, _, _, level, _, _, _, _, _, _, _, _, _, _, _, _, guid = GetGuildRosterInfo(i)
		Remember(guid, level)
	end
end

local function ReadFriends()
	for i = 1, C_FriendList.GetNumFriends() do
		local info = C_FriendList.GetFriendInfoByIndex(i)
		if info and info.connected then
			Remember(info.guid, info.level)
		end
	end
end

local function OnLevelEvent(_, event, unit)
	if event == "PLAYER_LEVEL_UP" then
		-- The new level is in the event. UnitLevel can still give the old one here.
		Remember(UnitGUID("player"), unit)
	elseif event == "GUILD_ROSTER_UPDATE" then
		-- Roster updates come in bursts and a big guild is a long walk, so a burst
		-- is read once.
		K.Coalesce("Chat.ReadGuild", 2, ReadGuild)
	elseif event == "FRIENDLIST_UPDATE" then
		ReadFriends()
	elseif event == "PLAYER_TARGET_CHANGED" then
		RememberUnit("target")
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		RememberUnit("mouseover")
	elseif event == "UNIT_LEVEL" and type(unit) == "string" then
		RememberUnit(unit)
	else
		ReadGroup()
	end
end

local function LevelText(level)
	local color = _G.GetCreatureDifficultyColor and _G.GetCreatureDifficultyColor(level)
	if color and color.r then
		return format("|cff%02x%02x%02x%d|r", color.r * 255, color.g * 255, color.b * 255, level)
	end
	return tostring(level)
end

-- Atlas markup for an icon the client has, or nil. "0:0" sizes it to the line's
-- text. Looked up once per atlas name.
local iconMarkup = {}
local function AtlasIcon(atlas)
	local markup = iconMarkup[atlas]
	if markup == nil then
		markup = (C_Texture and C_Texture.GetAtlasInfo(atlas)) and ("|A:" .. atlas .. ":0:0|a") or false
		iconMarkup[atlas] = markup
	end
	return markup or nil
end

-- The class picture sized to the line's text (K.ClassIconMarkup, Core/Palette.lua).
local function ClassIcon(class)
	return K.ClassIconMarkup(class, 0)
end

-- Sex 3 is female, everything else uses the male art. GetRaceAtlas maps the
-- few race tokens whose art has a shorter name, such as Scourge to undead.
local function RaceIcon(race, sex)
	if not _G.GetRaceAtlas then
		return nil
	end
	return AtlasIcon(_G.GetRaceAtlas(race:lower(), sex == 3 and "female" or "male"))
end

-- Everything the game says about a sender. The level is the last value and
-- may be missing, so it only counts when the last value is a number. Read from
-- the values themselves rather than a table: a nil in the middle (no realm)
-- makes a table's length unreliable, and this runs for every name in chat.
local function PickInfo(...)
	local count = select("#", ...)
	if count == 0 then
		return nil
	end
	local _, class, _, race, sex = ...
	return class, race, sex, (select(count, ...))
end

local function SenderInfo(guid)
	local class, race, sex, level = PickInfo(GetPlayerInfoByGUID(guid))
	if type(level) ~= "number" or IsSecret(level) or level <= 0 then
		level = nil
	end
	if IsSecret(class) or type(class) ~= "string" then
		class = nil
	end
	if IsSecret(race) or type(race) ~= "string" then
		race = nil
	end
	if IsSecret(sex) then
		sex = nil
	end
	return class, race, sex, level
end

local function Decorate(data, display)
	local lineID = tonumber(match(data, "^[^:]*:(%d+)"))
	if not lineID then
		return nil
	end
	local ok, guid = pcall(C_ChatInfo.GetChatLineSenderGUID, lineID)
	if not ok or IsSecret(guid) or not guid then
		return nil
	end
	local inner = match(display, "^%[(.*)%]$")
	if not inner then
		return nil
	end

	local db = C.Chat
	local class, race, sex, known = SenderInfo(guid)
	local level = db.NameLevels and (levels[guid] or known) or nil
	-- Each icon is followed by a space, the same gap the last one leaves before
	-- the name, so the two icons do not touch.
	local icons = ""
	local raceIcon = db.NameRaceIcon and race and RaceIcon(race, sex)
	if raceIcon then
		icons = raceIcon .. " "
	end
	local classIcon = db.NameClassIcon and class and ClassIcon(class)
	if classIcon then
		icons = icons .. classIcon .. " "
	end
	if not level and icons == "" then
		return nil
	end

	local name = level and (LevelText(level) .. ":" .. inner) or inner
	-- The icons go in front of the link, not inside it. Inside, the client drew
	-- only one of the two when race and class were both on. In plain text both
	-- draw side by side.
	return icons .. "|Hplayer:" .. data .. "|h[" .. name .. "]|h"
end

-- Rewrites the player names in one stored chat line. Used by the chat window's
-- line rewrite in Core.lua, after the line is stored, so nothing runs inside
-- Blizzard's own chat handling.
function Module.DecorateNames(text)
	if not text:find("|Hplayer:", 1, true) then
		return text
	end
	-- A nil from Decorate keeps the original match.
	return (gsub(text, "|Hplayer:([^|]+)|h(.-)|h", Decorate))
end

local function SetupNameLevels()
	for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "UNIT_LEVEL", "PLAYER_LEVEL_UP", "GUILD_ROSTER_UPDATE", "FRIENDLIST_UPDATE", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT" }) do
		Module:RegisterEvent(event, OnLevelEvent)
	end
	ReadGroup()
	ReadFriends()
	if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then
		C_GuildInfo.GuildRoster()
	end
end

-- ---------------------------------------------------------------------------

local extrasReady = false

function Module:SetupExtras()
	SetupFindCommand()
	SetupTellTarget()
	SetupGroupChat()
	if C.Chat.RememberSent then
		SetupSentMemory()
	else
		ForgetSentLines()
	end
	SetupRewrite()
	SetupGroupLearned()
	extrasReady = true
	self:UpdateExtras()
end

-- Also called when one of these two options changes.
function Module:UpdateExtras()
	if not extrasReady then
		return
	end
	if C.Chat.ChannelColorMemory then
		self:StartFeature("ChannelColors", SetupChannelColors)
	elseif self:StopFeature("ChannelColors") then
		K.CancelCoalesce("Chat.ApplyColors")
	end
	if C.Chat.NameLevels then
		self:StartFeature("NameLevels", SetupNameLevels)
	elseif self:StopFeature("NameLevels") then
		K.CancelCoalesce("Chat.ReadGuild")
	end
end
