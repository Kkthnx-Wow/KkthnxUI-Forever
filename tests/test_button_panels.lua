-- The panels on the guild, social and character buttons (Modules/Misc/InfoPanel,
-- MicroInfo and GoldLedger): what they list, what they leave to the game, and how
-- gold is booked.
local env = sandbox.env
local SECRET = {}
env.issecretvalue = function(v)
	return v == SECRET
end

-- Text set through SetText, for every visible row of the panel.
local function Shown(needle)
	for _, f in ipairs(sandbox.frames) do
		local t = rawget(f, "__text")
		if t ~= nil and tostring(t):find(needle, 1, true) then
			return tostring(t)
		end
	end
end

local now, clock = 1765000000, 100
env.time = function()
	return now
end
env.date = function(fmt, at)
	return os.date("!" .. fmt, at or now)
end
env.GetTime = function()
	return clock
end
env.GetRealZoneText = function()
	return "Durotar"
end
env.GetQuestDifficultyColor = function()
	return { r = 1, g = 1, b = 0 }
end
env.CLASS_ICON_TCOORDS = {}
env.INVSLOT_FIRST_EQUIPPED, env.INVSLOT_LAST_EQUIPPED = 1, 19
env.BACKPACK_CONTAINER, env.NUM_BAG_SLOTS = 0, 4
env.CHAT_FLAG_AFK, env.CHAT_FLAG_DND = "<AFK>", "<DND>"
env.C_Texture.GetAtlasInfo = function() end

-- Guild
local inGuild, locked = true, false
local members = {
	{ "Zed Far", "Member", 3, 20, "Mage", "Ashenvale", "", "", true, 0, "MAGE" },
	{ "Amy Near", "Officer", 1, 30, "Rogue", "Durotar", "Herbalist", "owes me", true, 1, "ROGUE" },
	{ "Off Line", "Member", 3, 40, "Priest", "Durotar", "", "", false, 0, "PRIEST" },
	{ SECRET, "Member", 3, 40, "Priest", "Durotar", "", "", true, 0, "PRIEST" },
	{ "Tester", "Member", 3, 60, "Warrior", "Durotar", "", "", true, 0, "WARRIOR" },
}
env.IsInGuild = function()
	return inGuild
end
env.GetNumGuildMembers = function()
	return #members, 4
end
env.GetGuildRosterInfo = function(i)
	return unpack(members[i], 1, 11)
end
-- The guild's name is not known for the first few tries.
local unknownFor = 3
env.GetGuildInfo = function()
	if unknownFor > 0 then
		unknownFor = unknownFor - 1
		return nil
	end
	return "Steel", "Member", 3
end
local asked = 0
env.C_GuildInfo = {
	GuildRoster = function()
		asked = asked + 1
	end,
}
env.C_ChatInfo = {
	InChatMessagingLockdown = function()
		return locked
	end,
}

-- Friends
env.BNET_CLIENT_WOW = "WoW"
env.WOW_PROJECT_ID = 18
local accounts = {}
env.BNGetNumFriends = function()
	return #accounts, #accounts
end
env.C_BattleNet = {
	GetFriendAccountInfo = function(i)
		return accounts[i]
	end,
	GetFriendNumGameAccounts = function(i)
		return accounts[i].games and #accounts[i].games or 1
	end,
	GetFriendGameAccountInfo = function(i, j)
		return accounts[i].games and accounts[i].games[j] or accounts[i].gameAccountInfo
	end,
}
local invited, whispered, bnWhispered = {}, {}, {}
env.C_BattleNet.InviteFriend = function(id)
	invited[#invited + 1] = id
end
env.C_PartyInfo = {
	InviteUnit = function(name)
		invited[#invited + 1] = name
	end,
}
env.ChatFrameUtil = {
	SendTell = function(name)
		whispered[#whispered + 1] = name
	end,
	SendBNetTell = function(name)
		bnWhispered[#bnWhispered + 1] = name
	end,
}
env.C_FriendList = {
	GetNumFriends = function()
		return 2
	end,
	GetFriendInfoByIndex = function(i)
		return ({
			{ name = "Bob Both", connected = true, guid = "Player-1-B", className = "Mage", level = 10, area = "Durotar" },
			{ name = "Cat Only", connected = true, guid = "Player-1-C", className = "Mage", level = 11, area = "Durotar", dnd = true },
		})[i]
	end,
}

-- Character
local money = 10000
env.GetMoney = function()
	return money
end
env.GetAverageItemLevel = function()
	return 50, 48.5
end
env.GetInventoryItemDurability = function(slot)
	if slot == 5 then
		return 15, 100
	end
end
env.C_Container.GetContainerNumSlots = function(bag)
	return bag == 0 and 16 or 0
end
env.C_Container.GetContainerNumFreeSlots = function()
	return 7, 0
end
env.UnitXP = function()
	return 250
end
env.UnitXPMax = function()
	return 1000
end
env.GetXPExhaustion = function()
	return 100
end
env.GetRepairAllCost = function()
	return 300
end
env.RepairAllItems = function() end
local guildAllowance, guildBank = 0, 0
env.GetGuildBankWithdrawMoney = function()
	return guildAllowance
end
env.GetGuildBankMoney = function()
	return guildBank
end
env.Enum = env.Enum or {}
env.Enum.PlayerInteractionType = { Merchant = 5, MailInfo = 17, Banker = 8 }

local guildButton = env.CreateFrame("Button", "GuildMicroButton")
local socialButton = env.CreateFrame("Button", "QuickJoinToastButton")
local charButton = env.CreateFrame("Button", "CharacterMicroButton")
for _, button in ipairs({ guildButton, socialButton, charButton }) do
	button.IsEnabled = function()
		return true
	end
	button.IsMouseOver = function(self)
		return rawget(self, "over") or false
	end
	button.GetCenter = function()
		return 100, 100
	end
end
rawset(socialButton, "displayedToast", false)
guildButton.EvaluateTooltipVisibility = function() end
guildButton.tooltipText = "Guild (J)"
local gameTooltipHidden = 0
env.GameTooltip = env.CreateFrame("GameTooltip", "GameTooltip")
env.GameTooltip.Hide = function()
	gameTooltipHidden = gameTooltipHidden + 1
end

-- A font string reports no height or size in the plain fake client.
sandbox.frameIndexNil = {}
local NUMBERS = { GetStringHeight = 12, GetTextScale = 1 }
sandbox.frameIndex = function(self, key)
	if NUMBERS[key] then
		return function()
			return NUMBERS[key]
		end
	end
	return nil
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.IsPlayerAtMaxLevel = function()
	return false
end
K.DB = K.DB or env.KkthnxUIDB
K.DisablePixelSnap = function() end
K.ShrinkToAskedSize = function() end
K.CreateBorder = function() end
K.CreateGradientBackground = function() end
sandbox:load("Modules/Bags/Core.lua")
sandbox:load("Modules/Bags/Gold.lua")
for _, file in ipairs({ "InfoPanel", "MicroInfo", "GoldLedger" }) do
	sandbox:load("Modules/Misc/" .. file .. ".lua")
end
env.CLASS_ICON_TCOORDS.MAGE = { 0.25, 0.5, 0, 0.25 }
check(K.ClassIconMarkup("MAGE", 14):find(":256:256:71:121:7:57|t", 1, true), "the frame painted around a class picture is cut off")
env.CLASS_ICON_TCOORDS.MAGE = nil
local Info, Ledger, Panel = sandbox:module("MicroInfo"), sandbox:module("GoldLedger"), K.InfoPanel
Info:OnEnable()
Ledger:OnEnable()
sandbox:fire("GUILD_MOTD", "Raid at eight")
sandbox:runTimers()
sandbox:fire("PLAYER_ENTERING_WORLD", true, false)
sandbox:runTimers()

local function Hover(button)
	button.over = true
	button:GetScript("OnEnter")(button)
end
local function Leave(button)
	button.over = false
	local frame = env.KKUI_InfoPanel
	local update = frame:GetScript("OnUpdate")
	frame.IsMouseOver = function()
		return false
	end
	for _ = 1, 4 do
		if frame:IsShown() then
			update(frame, 0.1)
		end
	end
end
-- The rows on screen that stand for a player, in order.
local function Entries()
	local list = {}
	for _, f in ipairs(sandbox.frames) do
		local line = rawget(f, "line")
		if line and line.entry and f:IsShown() then
			list[#list + 1] = line
		end
	end
	return list
end
local function Click(line, button)
	line.onClick(button, line)
end

-- Guild

check(asked > 0, "the roster is asked for at login")
check(Shown("4") == "4", "the number of members online is on the button")
Hover(guildButton)
local panel = env.KKUI_InfoPanel
check(panel and panel:IsShown(), "hovering the guild button opens the panel")
check(gameTooltipHidden > 0, "in place of the game's tooltip")
gameTooltipHidden = 0
guildButton:EvaluateTooltipVisibility()
check(gameTooltipHidden == 1, "and stays in its place when the game puts that back up")
check(Shown("4 of 5 online"), "with the online count")
check(Shown("Raid at eight"), "and the message of the day")
check(Shown("Guild (J)"), "and the button's own name and key")
local list = Entries()
check(#list == 3, "members offline or hidden by the game are left out (" .. #list .. ")")
check(list[1].entry.name == "Amy Near" and list[3].entry.name == "Zed Far", "your own zone comes first")
check(list[1].detail:find("Herbalist", 1, true) and list[1].detail:find("owes me", 1, true), "both notes show when a row is pointed at")
check(list[2].entry.name == "Tester" and not list[2].onClick, "your own row does nothing")
Click(list[1], "RightButton")
check(invited[1] == "Amy Near", "right-click invites")
Click(list[1], "LeftButton")
check(whispered[1] == "Amy Near" and not panel:IsShown(), "left-click whispers and closes the panel")

Hover(guildButton)
for _, f in ipairs(sandbox.frames) do
	if rawget(f, "key") == "level" and f:GetScript("OnClick") then
		f:GetScript("OnClick")(f)
	end
end
check(Entries()[1].entry.name == "Tester", "a click on Lvl sorts by level, highest first")

-- A refresh puts another member under a mouse that has not moved.
local top
for _, f in ipairs(sandbox.frames) do
	local line = rawget(f, "line")
	if line and line.entry and line.entry.name == "Tester" then
		top = f
	end
end
top.IsMouseOver = function()
	return true
end
top.IsMouseEnabled = top.IsMouseOver
top:GetScript("OnEnter")(top)
check(not top.hover:IsShown(), "your own row does not light up")
members[2][4] = 70
sandbox:fire("GUILD_ROSTER_UPDATE")
sandbox:runTimers()
check(top.line.entry.name == "Amy Near" and top.hover:IsShown() and Shown("owes me"), "the highlight and the note follow the row's new member")
top.IsMouseOver = nil

-- A boss fight hides names. The last list stays instead of an empty one.
locked = true
members = {}
Leave(guildButton)
check(not panel:IsShown(), "the panel closes a moment after the mouse leaves")
Hover(guildButton)
check(#Entries() == 3, "during a boss fight the last list stays up")
locked = false
Leave(guildButton)

C.MicroInfo.Guild = false
Hover(guildButton)
check(not panel:IsShown(), "with the option off the game's tooltip is left alone")
C.MicroInfo.Guild = true
inGuild = false
Hover(guildButton)
check(not panel:IsShown(), "and without a guild too")
inGuild = true

-- Friends

local retail = { isOnline = true, clientProgram = "WoW", wowProjectID = 1, characterName = "Retail", richPresence = "Retail: Dornogal" }
local forever = { isOnline = true, clientProgram = "WoW", wowProjectID = 18, characterName = "Bob Both", classFilename = "MAGE", characterLevel = 10, areaName = "Durotar", factionName = "Horde", playerGuid = "Player-1-B", gameAccountID = 77 }
accounts = {
	{ battleTag = "App#1", accountName = "AppFriend", gameAccountInfo = { isOnline = true, clientProgram = "App" } },
	{ battleTag = "Two#1", accountName = "TwoGames", isFavorite = true, gameAccountInfo = retail, games = { retail, forever } },
	{ battleTag = "Ret#1", accountName = "RetailFriend", note = "guildie", gameAccountInfo = retail },
	{ battleTag = "Off#1", accountName = "Offline", gameAccountInfo = { isOnline = false } },
}
Hover(socialButton)
check(Shown("Playing WoW Forever") and Shown("In another game") and Shown("In the Battle.net app"), "friends are split by what they play")
check(Shown("4 of 6 online"), "the count covers both friend lists, each person once")
list = Entries()
check(#list == 4, "four rows (" .. #list .. ")")
check(list[1].cells[2]:find("TwoGames", 1, true) and list[1].cells[2]:find("Bob Both", 1, true), "a friend with two games open is listed with the character here")
check(list[1].faction == "Horde" and list[2].faction == nil, "a friend's row knows their faction when the game gives it")
local crests, drawn = 0, 0
for _, f in ipairs(sandbox.frames) do
	local line, crest = rawget(f, "line"), rawget(f, "crest")
	if line and crest and f:IsShown() then
		drawn = drawn + 1
		if crest:IsShown() then
			crests = crests + (line == list[1] and 1 or 100)
		end
	end
end
check(drawn >= 4 and crests == 1, "the crest shows on that row only (" .. crests .. " of " .. drawn .. ")")
check(list[2].entry.name == "Cat Only" and list[2].cells[2]:find("DND", 1, true), "a character friend shows once, with the status")
check(list[3].detail == "guildie", "a note shows when the row is pointed at")
Click(list[1], "RightButton")
check(invited[2] == 77, "inviting a Battle.net friend uses the game account")
Click(list[3], "RightButton")
check(#invited == 2, "somebody in another game cannot be invited")
Click(list[3], "LeftButton")
check(bnWhispered[1] == "RetailFriend", "and is whispered by account")

socialButton.displayedToast = {}
Hover(socialButton)
check(not panel:IsShown(), "a group announcement keeps its own tooltip")
socialButton.displayedToast = false

-- Gold

local tracker = K.DB.goldTracker
local function Book(change)
	money = money + change
	sandbox:fire("PLAYER_MONEY")
end
local function Source(name)
	local s = tracker.session.sources[name] or {}
	return s.earned or 0, s.spent or 0
end

Book(50)
check(Source("loot") == 50, "money with no window open is loot")
sandbox:fire("QUEST_TURNED_IN", 1, 0, 200)
Book(200)
check(Source("quest") == 200 and Source("loot") == 50, "quest money announced first is booked as quests")
Book(120)
sandbox:fire("QUEST_TURNED_IN", 2, 0, 120)
check(Source("quest") == 320 and Source("loot") == 50, "and so is quest money announced after")

sandbox:fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 5)
Book(500)
env.RepairAllItems()
Book(-300)
Book(-40)
check(Source("vendor") == 500 and select(2, Source("vendor")) == 40, "a vendor's gains and buys are its own")
check(select(2, Source("repair")) == 300, "the repair bill is apart")
guildAllowance, guildBank = 100, 0
env.RepairAllItems(true)
Book(-200)
check(select(2, Source("repair")) == 500, "your part of a bill the guild covers in part is a repair")
guildAllowance = -1
env.RepairAllItems(true)
Book(-40)
check(select(2, Source("repair")) == 500 and select(2, Source("vendor")) == 80, "a bill the guild pays in full costs you nothing")
sandbox:fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5)
clock = clock + 1
Book(5)
check(Source("vendor") == 505, "money that lands just after the window closed still belongs to it")
clock = clock + 10
Book(7)
check(Source("loot") == 57, "later money does not")

sandbox:fire("TAXIMAP_OPENED")
sandbox:fire("TAXIMAP_CLOSED")
Book(-110)
check(select(2, Source("taxi")) == 110, "a flight is booked as one, paid as the map closes")
clock = clock + 10

local earned = tracker.session.earned
sandbox:fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 8)
Book(-5000)
Book(5000)
sandbox:fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 8)
check(tracker.session.earned == earned and not tracker.session.sources.bank, "moving gold in and out of a bank is not counted")
clock = clock + 10

local today = tracker.days[env.date("%Y-%m-%d")]
check(today.earned == earned and today.spent == 690, "the day adds up to the session")

C.MicroInfo.Character = false
Book(1000)
C.MicroInfo.Character = true
Book(1)
check(tracker.session.earned == earned + 1, "nothing is counted while the panel is off, and nothing is caught up later")

Hover(charButton)
check(panel:IsShown(), "hovering the character button opens the panel")
check(Shown("48.5") and Shown("15%") and Shown("7 of 16 free") and Shown("25.0%") and Shown("10% rested"), "with gear, bags and experience")
-- Money is drawn in columns: copper at the edge, then silver, then gold.
local function Money(label)
	for _, f in ipairs(sandbox.frames) do
		local line = rawget(f, "line")
		if line and line.left == label then
			local out = {}
			for i, coin in ipairs(f.coins) do
				if coin:IsShown() then
					out[#out + 1] = tostring(coin.amount:GetText()) .. i
				end
			end
			return table.concat(out, " ")
		end
	end
end
check(Money("Earned") == (tracker.session.earned % 100) .. "1 " .. math.floor(tracker.session.earned / 100) .. "2", "money is drawn coin by coin: " .. tostring(Money("Earned")))
check(Money("Repairs"):find("^01 ") and Money("Repairs"):find("-", 1, true), "an amount without copper still ends in copper, its sign on the largest coin: " .. Money("Repairs"))
check(Money("Item level") == "", "a line without money shows no coins")
check(Shown("This session") and Shown("Last 7 days") and Shown("Repairs"), "and the gold")
local chart
for _, f in ipairs(sandbox.frames) do
	local line = rawget(f, "line")
	if line and line.kind == "chart" then
		chart = line.days
	end
end
check(chart and #chart == 7 and chart[7].today and chart[7].value == earned + 1 - 690, "the chart ends with today")
for _, f in ipairs(sandbox.frames) do
	local line = rawget(f, "line")
	if line and line.left and line.left:find("Start over", 1, true) then
		line.onClick("LeftButton", line)
		break
	end
end
check(tracker.session.earned == 0 and today.earned > 0, "starting over clears the session and keeps the days")
Leave(charButton)

-- Just after midnight, the day after the clocks went forward: 24 hours back is
-- two days ago by date. Faked by a date that reads an hour behind before then.
local realDate = env.date
now = now - now % 86400 + 86400 + 1800
env.date = function(fmt, at)
	at = at or now
	return realDate(fmt, at < now - 1800 and at - 3600 or at)
end
Hover(charButton)
local seen, repeated = {}, false
for _, f in ipairs(sandbox.frames) do
	local line = rawget(f, "line")
	if line and line.kind == "chart" then
		for _, day in ipairs(line.days) do
			repeated = repeated or seen[day.label]
			seen[day.label] = true
		end
		local yesterday = tonumber(line.days[7].label) - tonumber(line.days[6].label)
		check(yesterday == 1 or yesterday < 0, "a clock change does not skip a day")
	end
end
check(not repeated, "or show one twice")
Leave(charButton)
env.date = realDate

-- A reload keeps the session, a login starts one, and old days are dropped.
Book(25)
tracker.days["2020-01-01"] = { earned = 1 }
sandbox:load("Modules/Misc/GoldLedger.lua")
Ledger:OnEnable()
sandbox:fire("PLAYER_ENTERING_WORLD", false, true)
check(tracker.session.earned == 25, "a reload keeps the session")
check(tracker.days["2020-01-01"] == nil and tracker.days[env.date("%Y-%m-%d")], "days older than a month are dropped")
sandbox:load("Modules/Misc/GoldLedger.lua")
Ledger:OnEnable()
sandbox:fire("PLAYER_ENTERING_WORLD", true, false)
check(tracker.session.earned == 0, "a login starts a new one")

-- A heading is taller than a row, the rows after it move down with it, and a
-- longer list keeps the panel's size while it scrolls.
Panel.Close()
Panel.Open(guildButton, {
	width = 200,
	maxRows = 4,
	Build = function(_, into)
		into:Section("First")
		into:Pair("a", "1")
		into:Section("Second")
		into:Pair("b", "2")
		into:Pair("c", "3")
		into:Pair("d", "4")
	end,
})
local function Tops()
	local tops = {}
	for _, f in ipairs(sandbox.frames) do
		if rawget(f, "line") and f:IsShown() then
			local _, _, _, _, y = f:GetPoint(1)
			tops[#tops + 1] = -y
		end
	end
	table.sort(tops)
	return tops
end
local tops, tall = Tops(), panel:GetHeight()
check(#tops == 4 and tops[2] - tops[1] == 26 and tops[3] - tops[2] == 18, "a heading has room for its line")
check(panel:GetWidth() == 226, "the scroll bar has room beside the text")
panel:GetScript("OnMouseWheel")(panel, -1)
check(Tops()[1] == tops[1] and panel:GetHeight() == tall, "scrolling keeps the panel's size")
