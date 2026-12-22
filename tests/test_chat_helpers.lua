-- The new message button, names coloured inside messages, repeated away replies
-- and /gr.
local env = sandbox.env

local filters = {}
env.ChatFrameUtil = {
	AddMessageEventFilter = function(event, fn)
		filters[event] = fn
	end,
}
env.issecretvalue = function(v)
	return type(v) == "table" and v.secret == true
end
local units = {
	party1 = { "Anna", "MAGE" },
	party2 = { "Bo", "PRIEST" },
	party3 = { { secret = true }, "ROGUE" },
}
env.UnitName = function(unit)
	return units[unit] and units[unit][1]
end
env.UnitClass = function(unit)
	return "x", units[unit] and units[unit][2]
end
env.UnitIsUnit = function()
	return false
end
env.GetNumGroupMembers = function()
	return 3
end
local raid, party, instance = false, true, false
env.IsInRaid = function()
	return raid
end
env.LE_PARTY_CATEGORY_INSTANCE = 2
env.IsInGroup = function(category)
	if category == 2 then
		return instance
	end
	return party
end
env.Constants = {
	ChatFrameConstants = { MaxChatWindows = 2 },
	CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " ", CHARACTERNAME_REALMNAME_SEPARATOR = "-" },
}
local sent, opened, locked = nil, nil, false
env.C_ChatInfo = {
	InChatMessagingLockdown = function()
		return locked
	end,
	SendChatMessage = function(msg, kind)
		sent = kind .. ">" .. msg
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/Chat/Core.lua")
for _, file in ipairs({ "Filter", "Mentions", "Reminder", "Extras" }) do
	sandbox:load("Modules/Chat/" .. file .. ".lua")
end
local Chat = K:GetModule("Chat")

-- ---------------------------------------------------------------------------
-- Names in messages
-- ---------------------------------------------------------------------------
Chat:SetupMentions()
sandbox:runTimers()
local function Say(text)
	local hide, out = filters.CHAT_MSG_PARTY(nil, "CHAT_MSG_PARTY", text, "Someone")
	check(hide == false, "a name never hides a line")
	return out or text
end
local anna = K.ClassColorText("MAGE", "anna")
check(Say("heal anna, now") == "heal " .. anna .. ", now", "a member's name takes its class colour, in any case")
check(Say("Annas pet") == "Annas pet", "part of a word is left alone")
check(Say("kill {anna}") == "kill {anna}", "a raid icon's code is left alone")
check(Say("{anna} anna") == "{anna} " .. anna, "and a name after it is coloured")
check(Say("|cffffffffanna|r") == "|cffffffff" .. anna .. "|r", "a name right after a colour code is found")
units.party2 = { "Abe", "PRIEST" }
Chat:SetupMentions()
sandbox:runTimers()
check(Say("|cff12abe0x|r") == "|cff12abe0x|r", "a colour code is never a name")
units.party2 = { "Anna", "PRIEST" }
Chat:SetupMentions()
sandbox:runTimers()
check(Say("heal anna") == "heal anna", "a name two classes share is left alone")
units.party2 = { "Bo", "PRIEST" }
sandbox:fire("UNIT_NAME_UPDATE", "party2")
sandbox:runTimers()
check(Say("heal anna") == "heal " .. anna, "a name that arrives late is read")
check(Say("bo is down") == "bo is down", "a two letter name is left alone")
check(Say("|Hitem:1|h[anna]|h") == "|Hitem:1|h[anna]|h", "a link is left alone")
check(Say("|TInterface\\anna.tga:0|t") == "|TInterface\\anna.tga:0|t", "an icon's path is left alone")
check(filters.CHAT_MSG_PARTY(nil, "CHAT_MSG_PARTY", { secret = true }) == false, "a secret line is left alone")
C.Chat.ColorMentions = false
check(Say("heal anna") == "heal anna", "off is off, at once")

-- ---------------------------------------------------------------------------
-- Away replies
-- ---------------------------------------------------------------------------
Chat:EnableAwayFilter()
local now = 1000
env.GetTime = function()
	return now
end
sandbox:load("Modules/Chat/Filter.lua") -- the clock is cached at load
Chat:EnableAwayFilter()
local function Away(text, author)
	return filters.CHAT_MSG_AFK(nil, "CHAT_MSG_AFK", text, author or "Bob")
end
check(Away("Away") == false, "the first reply shows")
check(Away("Away") == false, "in every window that shows it")
now = now + 5
check(Away("Away") == true, "the next one is hidden")
check(Away("Lunch") == false, "another text shows")
check(Away("Away", "Eve") == false, "and so does another player's")
check(Away({ secret = true }) == false, "a secret reply shows")
now = now + 301
check(Away("Away") == false, "it shows again after five minutes")
C.Chat.HideRepeatedAway = false
check(Away("Away") == false, "off is off, at once")

-- ---------------------------------------------------------------------------
-- New message button
-- ---------------------------------------------------------------------------
for _, name in ipairs({ "SkinButton", "SetFont" }) do
	K[name] = function() end
end
local frame = sandbox.newFrame(sandbox, "Frame", "TestChat")
local bottom, refreshed = true, nil
frame.AtBottom = function()
	return bottom
end
frame.AddMessage = function() end
frame.ScrollToBottom = function()
	bottom = true
end
frame.AddOnDisplayRefreshedCallback = function(_, fn)
	refreshed = fn
end
local made
local create = env.CreateFrame
env.CreateFrame = function(...)
	made = create(...)
	return made
end
sandbox:load("Modules/Chat/Reminder.lua")
Chat:WatchScrolling(frame)
frame:AddMessage("one")
refreshed(frame)
check(not made, "nothing is made while the chat is at its end")
bottom = false
refreshed(frame)
check(not made, "or for scrolling alone")
frame:AddMessage("two")
frame:AddMessage("three")
refreshed(frame)
check(made and made:IsShown() and made.count == 2, "new lines are counted while scrolled up")
made:GetScript("OnClick")(made)
refreshed(frame)
check(bottom and not made:IsShown(), "a click goes down and the button leaves")
bottom = false
frame:AddMessage("four")
refreshed(frame)
check(made:IsShown() and made.count == 1, "the count starts over")
C.Chat.ScrollReminder = false
Chat:UpdateScrollReminder()
check(not made:IsShown(), "turning the option off takes the button away")

-- ---------------------------------------------------------------------------
-- /gr
-- ---------------------------------------------------------------------------
env.ChatFrameUtil.OpenChat = function(text)
	opened = text
end
env.SLASH_PARTY1, env.SLASH_RAID1 = "/p", "/raid"
local printed
K.Print = function(msg)
	printed = msg
end
env.SlashCmdList = {}
for _, key in ipairs({ "RememberSent", "ChannelColorMemory", "NameLevels", "GroupLearned" }) do
	C.Chat[key] = false
end
Chat:SetupExtras()
local function Group(msg)
	sent, opened, printed = nil, nil, nil
	env.SlashCmdList.KKUI_GROUPCHAT(msg)
	sandbox:runTimers()
end
Group(" hi ")
check(sent == "PARTY>hi", "/gr goes to the party")
raid = true
Group("hi")
check(sent == "RAID>hi", "to the raid in a raid")
instance = true
Group("hi")
check(sent == "INSTANCE_CHAT>hi", "and to the instance group first")
instance, raid = false, false
Group("")
check(opened == "/p " and not sent, "alone it opens the chat box")
locked = true
Group("hi")
check(opened == "/p hi" and not sent, "while chat is locked the line is left in the box")
locked, party = false, false
Group("hi")
check(printed and not sent and not opened, "without a group it says so")
