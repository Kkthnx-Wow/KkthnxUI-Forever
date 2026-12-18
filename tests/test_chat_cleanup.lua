-- Chat cleanup (Modules/Chat/Extras.lua): the extra short lines, learned
-- spells grouped into one line, and coin icons in money amounts.
local env = sandbox.env

-- Every filter the file registers, in order, per event.
local filters = {}
env.ChatFrameUtil = {
	AddMessageEventFilter = function(event, fn)
		filters[event] = filters[event] or {}
		table.insert(filters[event], fn)
	end,
}

-- The game's own text, as the English client has it.
local strings = {
	LOOT_ITEM_SELF = "You receive loot: %s.",
	YOU_LOOT_MONEY = "You loot %s",
	LOOT_MONEY_SPLIT = "Your share of the loot is %s.",
	ERR_QUEST_REWARD_MONEY_S = "Received %s.",
	GOLD_AMOUNT = "%d Gold",
	SILVER_AMOUNT = "%d Silver",
	COPPER_AMOUNT = "%d Copper",
	FACTION_STANDING_INCREASED = "Your reputation with %s has increased by %d.",
	FACTION_STANDING_DECREASED = "Your reputation with %s has decreased by %d.",
	FACTION_STANDING_INCREASED_GENERIC = "Reputation with %s increased.",
	FACTION_STANDING_DECREASED_GENERIC = "Reputation with %s decreased.",
	FACTION_STANDING_INCREASED_BONUS = "Your reputation with %s has increased by %d. (+%.1f Refer-A-Friend bonus)",
	FACTION_STANDING_INCREASED_ACH_BONUS = "Your reputation with %s has increased by %d. (+%.1f bonus)",
	SKILL_RANK_UP = "Your skill in %s has increased to %d.",
	ERR_SKILL_GAINED_S = "You have gained the %s skill.",
	ERR_QUEST_ACCEPTED_S = "Quest accepted: %s",
	ERR_QUEST_COMPLETE_S = "%s completed.",
	MARKED_AFK = "You are now AFK.",
	MARKED_AFK_MESSAGE = "You are now AFK: %s",
	CLEARED_AFK = "You are no longer AFK.",
	MARKED_DND = "You are now DND: %s.",
	CLEARED_DND = "You are no longer marked DND.",
	ERR_FRIEND_ONLINE_SS = "|Hplayer:%s|h[%s]|h has come online.",
	ERR_FRIEND_OFFLINE_S = "%s has gone offline.",
	ERR_ZONE_EXPLORED = "Discovered: %s",
	ERR_ZONE_EXPLORED_XP = "Discovered %s: %d experience gained",
	ERR_LEARN_SPELL_S = "You have learned a new spell: %s.",
	ERR_LEARN_ABILITY_S = "You have learned a new ability: %s.",
	ERR_LEARN_PASSIVE_S = "You have learned a new passive effect: %s.",
	ERR_LEARN_RECIPE_S = "You have learned how to create a new item: %s.",
	ERR_SPELL_UNLEARNED_S = "You have unlearned %s.",
}
for k, v in pairs(strings) do
	env[k] = v
end
env.issecretvalue = function(v)
	return type(v) == "table" and v.secret == true
end
env.ChatTypeInfo = { SYSTEM = { r = 1, g = 1, b = 0 } }

-- Chat frames that keep what they are handed.
local function NewChatFrame(name)
	local frame = { name = name, lines = {} }
	function frame:AddMessage(text, r, g, b)
		self.lines[#self.lines + 1] = { text = text, r = r, g = g, b = b }
	end
	return frame
end
local chat1, chat2 = NewChatFrame("ChatFrame1"), NewChatFrame("ChatFrame2")
env.DEFAULT_CHAT_FRAME = chat1

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K:NewModule("Chat")
sandbox:load("Modules/Chat/Extras.lua")
local Chat = K:GetModule("Chat")

check(C.Chat.GroupLearned == true, "grouping learned spells is on by default")
check(C.Chat.CoinIcons == true, "coin icons are on by default")

-- Only the parts under test.
C.Chat.RememberSent = false
C.Chat.ChannelColorMemory = false
C.Chat.NameLevels = false
C.Chat.ShortLines = true
C.Chat.GroupLearned = true
C.Chat.CoinIcons = true
Chat:SetupExtras()

-- Runs a line through every filter registered for its event, the way the chat
-- frame does: a true result hides it, a new message replaces it for the rest.
local function Run(event, msg, frame)
	frame = frame or chat1
	for _, fn in ipairs(filters[event] or {}) do
		local hide, newMsg = fn(frame, event, msg, "", "", "", "", "", 0, 0, "", 0, 1, "")
		if hide then
			return nil
		end
		if newMsg then
			msg = newMsg
		end
	end
	return msg
end

local MEDIA = "Interface\\AddOns\\KkthnxUI\\Media\\Textures\\"
local GOLD = "|T" .. MEDIA .. "Coin_Gold.tga:0|t"
local SILVER = "|T" .. MEDIA .. "Coin_Silver.tga:0|t"
local COPPER = "|T" .. MEDIA .. "Coin_Copper.tga:0|t"

-- ---------------------------------------------------------------------------
-- Registration
-- ---------------------------------------------------------------------------
check(filters.CHAT_MSG_COMBAT_FACTION_CHANGE ~= nil, "reputation lines are filtered")
check(filters.CHAT_MSG_SKILL ~= nil, "skill lines are filtered")
check(filters.CHAT_MSG_SYSTEM ~= nil, "system lines are filtered")
check(filters.CHAT_MSG_MONEY ~= nil, "money lines are filtered")

-- ---------------------------------------------------------------------------
-- More short lines
-- ---------------------------------------------------------------------------
local REP = "CHAT_MSG_COMBAT_FACTION_CHANGE"
check(Run(REP, "Your reputation with Stormwind has increased by 25.") == "+25 Stormwind", "reputation up")
check(Run(REP, "Your reputation with Stormwind has decreased by 25.") == "-25 Stormwind", "reputation down")
check(Run(REP, "Reputation with Stormwind increased.") == "+ Stormwind", "reputation up without an amount")
check(Run(REP, "Reputation with Stormwind decreased.") == "- Stormwind", "reputation down without an amount")
check(Run(REP, "Your reputation with Stormwind has increased by 25. (+2.5 Refer-A-Friend bonus)") == "+25 Stormwind (+2.5)", "reputation up with a bonus: " .. tostring(Run(REP, "Your reputation with Stormwind has increased by 25. (+2.5 Refer-A-Friend bonus)")))
check(Run(REP, "Your reputation with Stormwind has increased by 25. (+6.3 bonus)") == "+25 Stormwind (+6.3)", "reputation up with an achievement bonus")

check(Run("CHAT_MSG_SKILL", "Your skill in Mining has increased to 75.") == "Mining 75", "skill up")
check(Run("CHAT_MSG_SKILL", "You have gained the Mining skill.") == "New skill: Mining", "new skill")

local SYS = "CHAT_MSG_SYSTEM"
check(Run(SYS, "Quest accepted: The Fargodeep Mine") == "Quest: The Fargodeep Mine", "quest accepted")
check(Run(SYS, "The Fargodeep Mine completed.") == "Completed: The Fargodeep Mine", "quest complete")
check(Run(SYS, "You are now AFK: Away from Keyboard") == "AFK: Away from Keyboard", "AFK with a message")
check(Run(SYS, "You are now AFK.") == "AFK", "AFK without a message")
check(Run(SYS, "You are no longer AFK.") == "No longer AFK", "back from AFK")
check(Run(SYS, "You are now DND: Raiding.") == "DND: Raiding", "DND with a message")
check(Run(SYS, "You are no longer marked DND.") == "No longer DND", "back from DND")

local online = "|Hplayer:Bob-Realm|h[Bob]|h has come online."
check(Run(SYS, online) == "|Hplayer:Bob-Realm|h[Bob]|h online", "friend online keeps the clickable name: " .. tostring(Run(SYS, online)))
check(Run(SYS, "Bob has gone offline.") == "Bob offline", "friend offline")
check(Run(SYS, "Discovered Goldshire: 85 experience gained") == "Discovered: Goldshire (+85 XP)", "zone discovered with XP")
check(Run(SYS, "Discovered: Goldshire") == "Discovered: Goldshire", "zone discovered without XP")
check(Run(SYS, "Welcome to World of Warcraft!") == "Welcome to World of Warcraft!", "other system lines are left alone")
check(Run(SYS, { secret = true }) ~= nil, "a secret line is not hidden")

-- ---------------------------------------------------------------------------
-- Coin icons
-- ---------------------------------------------------------------------------
check(Chat.CoinText("12 Gold, 34 Silver, 56 Copper") == "12" .. GOLD .. " 34" .. SILVER .. " 56" .. COPPER, "comma separated money: " .. tostring(Chat.CoinText("12 Gold, 34 Silver, 56 Copper")))
check(Chat.CoinText("34 Silver 56 Copper") == "34" .. SILVER .. " 56" .. COPPER, "space separated money")
check(Chat.CoinText("7 Copper") == "7" .. COPPER, "copper only")
check(Chat.CoinText("You receive loot: [Goldthorn].") == "You receive loot: [Goldthorn].", "an item name with Gold in it is left alone")

-- Blizzard's own coin markup, as GetCoinTextureString and other addons print it,
-- takes our pictures whatever its case and size arguments.
local blizz = "5|TInterface\\MoneyFrame\\UI-GoldIcon:14:14:2:0|t 3|Tinterface\\moneyframe\\ui-silvericon:0:0:2:0|t 1|TInterface/MoneyFrame/UI-CopperIcon:12|t"
check(Chat.CoinText(blizz) == "5" .. GOLD .. " 3" .. SILVER .. " 1" .. COPPER, "Blizzard's coin markup swapped: " .. tostring(Chat.CoinText(blizz)))
check(Chat.CoinMarkup("Repair: 2|TINTERFACE\\MONEYFRAME\\UI-COPPERICON.BLP:0:0:2:0|t") == "Repair: 2" .. COPPER, "upper case markup with an extension")
check(Chat.CoinMarkup("|TInterface\\Icons\\INV_Misc_Coin_01:0|t") == "|TInterface\\Icons\\INV_Misc_Coin_01:0|t", "other icons are left alone")
check(Run(SYS, "Received " .. blizz .. ".") == "Money: 5" .. GOLD .. " 3" .. SILVER .. " 1" .. COPPER or Run(SYS, "Received " .. blizz .. ".") == "Received 5" .. GOLD .. " 3" .. SILVER .. " 1" .. COPPER .. ".", "markup in a filtered line is swapped: " .. tostring(Run(SYS, "Received " .. blizz .. ".")))

-- Short Lines on: the short line with icons.
check(Run("CHAT_MSG_MONEY", "You loot 1 Gold, 2 Silver") == "Money: 1" .. GOLD .. " 2" .. SILVER, "short money line has icons: " .. tostring(Run("CHAT_MSG_MONEY", "You loot 1 Gold, 2 Silver")))
check(Run(SYS, "Received 3 Silver, 4 Copper.") == "Money: 3" .. SILVER .. " 4" .. COPPER, "short quest money has icons")
check(Run("CHAT_MSG_MONEY", "Your share of the loot is 9 Copper.") == "Money: 9" .. COPPER, "short money split has icons")

-- Short Lines off: the full sentence with icons.
C.Chat.ShortLines = false
check(Run("CHAT_MSG_MONEY", "You loot 1 Gold, 2 Silver") == "You loot 1" .. GOLD .. " 2" .. SILVER, "full money line has icons")
check(Run(SYS, "Received 3 Silver, 4 Copper.") == "Received 3" .. SILVER .. " 4" .. COPPER .. ".", "full quest money has icons")
check(Run(SYS, "Quest accepted: The Fargodeep Mine") == "Quest accepted: The Fargodeep Mine", "short lines off leaves quest lines long")
C.Chat.CoinIcons = false
check(Run("CHAT_MSG_MONEY", "You loot 1 Gold, 2 Silver") == "You loot 1 Gold, 2 Silver", "coin icons off leaves money as text")
C.Chat.ShortLines = true
check(Run("CHAT_MSG_MONEY", "You loot 1 Gold, 2 Silver") == "Money: 1 Gold, 2 Silver", "short line without icons when they are off")
C.Chat.CoinIcons = true

-- ---------------------------------------------------------------------------
-- Learned spells grouped
-- ---------------------------------------------------------------------------
local FIREBALL = "|cff71d5ff|Hspell:133:0|h[Fireball]|h|r"
local FROSTBOLT = "|cff71d5ff|Hspell:116:0|h[Frostbolt]|h|r"
local ARMOR = "|cff71d5ff|Hspell:168:0|h[Frost Armor]|h|r"

-- A trainer visit: each line goes to both windows that show system lines.
for _, line in ipairs({
	"You have learned a new spell: " .. FIREBALL .. ".",
	"You have learned a new ability: " .. FROSTBOLT .. ".",
	"You have learned a new passive effect: " .. ARMOR .. ".",
}) do
	check(Run(SYS, line, chat1) == nil, "learned line held back in window 1")
	check(Run(SYS, line, chat2) == nil, "learned line held back in window 2")
end
check(#chat1.lines == 0 and #chat2.lines == 0, "nothing printed before the burst ends")
sandbox:runTimers()
local want = "Learned: " .. FIREBALL .. ", " .. FROSTBOLT .. ", " .. ARMOR
check(#chat1.lines == 1 and chat1.lines[1].text == want, "one combined line in window 1: " .. tostring(chat1.lines[1] and chat1.lines[1].text))
check(#chat2.lines == 1 and chat2.lines[1].text == want, "one combined line in window 2")
check(chat1.lines[1].r == 1 and chat1.lines[1].g == 1 and chat1.lines[1].b == 0, "printed in the system colour")

-- A single line still prints, shortened.
chat1.lines, chat2.lines = {}, {}
check(Run(SYS, "You have learned how to create a new item: " .. FIREBALL .. ".", chat1) == nil, "recipe line held back")
sandbox:runTimers()
check(#chat1.lines == 1 and chat1.lines[1].text == "Learned: " .. FIREBALL, "single learned line shortened")
check(#chat2.lines == 0, "a window that did not get the line prints nothing")

-- The same line twice in one window is listed once.
chat1.lines = {}
Run(SYS, "You have learned a new spell: " .. FIREBALL .. ".", chat1)
Run(SYS, "You have learned a new spell: " .. FIREBALL .. ".", chat1)
sandbox:runTimers()
check(#chat1.lines == 1 and chat1.lines[1].text == "Learned: " .. FIREBALL, "a repeated spell is listed once")

-- Unlearned lines group on their own line.
chat1.lines = {}
Run(SYS, "You have unlearned " .. FIREBALL .. ".", chat1)
Run(SYS, "You have unlearned " .. FROSTBOLT .. ".", chat1)
Run(SYS, "You have learned a new spell: " .. ARMOR .. ".", chat1)
sandbox:runTimers()
check(#chat1.lines == 2, "learned and unlearned make two lines")
check(chat1.lines[1].text == "Learned: " .. ARMOR, "learned line first")
check(chat1.lines[2].text == "Unlearned: " .. FIREBALL .. ", " .. FROSTBOLT, "unlearned grouped")

-- A burst that keeps going is printed once, after its last line.
chat1.lines = {}
Run(SYS, "You have learned a new spell: " .. FIREBALL .. ".", chat1)
local queued = sandbox.timers and #sandbox.timers or 0
Run(SYS, "You have learned a new spell: " .. FROSTBOLT .. ".", chat1)
check((sandbox.timers and #sandbox.timers or 0) >= queued, "a later line restarts the wait")
sandbox:runTimers()
check(#chat1.lines == 1 and chat1.lines[1].text == "Learned: " .. FIREBALL .. ", " .. FROSTBOLT, "stale timers print nothing extra")

-- No frame given: the default chat frame.
chat1.lines = {}
local hide = false
for _, fn in ipairs(filters[SYS]) do
	if fn(nil, SYS, "You have learned a new spell: " .. FIREBALL .. ".") then
		hide = true
	end
end
sandbox:runTimers()
check(hide == true and #chat1.lines == 1, "a line with no frame goes to the default chat frame")

-- Off: learned lines pass through untouched.
C.Chat.GroupLearned = false
chat1.lines = {}
check(Run(SYS, "You have learned a new spell: " .. FIREBALL .. ".") == "You have learned a new spell: " .. FIREBALL .. ".", "grouping off leaves the line alone")
sandbox:runTimers()
check(#chat1.lines == 0, "grouping off prints nothing extra")
C.Chat.GroupLearned = true
