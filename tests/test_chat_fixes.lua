-- Chat fixes: text size after Blizzard resets a window, the player's own channels
-- through chat setup, lines that do not belong in whisper windows, keywords, and
-- switching the chat skin off.
local env = sandbox.env

local filters = {}
env.ChatFrameUtil = {
	AddMessageEventFilter = function(event, fn)
		filters[event] = filters[event] or {}
		table.insert(filters[event], fn)
	end,
}
env.issecretvalue = function()
	return false
end
env.Constants = { ChatFrameConstants = { MaxChatWindows = 2 } }
env.ERR_LEARN_SPELL_S = "You have learned a new spell: %s."
env.ERR_FRIEND_ONLINE_SS = "|Hplayer:%s|h[%s]|h has come online."
env.UnitName = function()
	return "Will", "Stone"
end
env.UnitGUID = function()
	return "Player-1-A"
end
env.Ambiguate = function(name)
	return name
end
local timers = {}
env.C_Timer = {
	After = function(_, fn)
		timers[#timers + 1] = fn
	end,
}
local sounds = 0
env.PlaySound = function()
	sounds = sounds + 1
end
local now = 100
env.GetTime = function()
	return now
end
env.SlashCmdList = {}

local cvars = { chatStyle = "im", whisperMode = "popout", showTimestamps = "none" }
local defaults = { chatStyle = "classic", whisperMode = "popout", showTimestamps = "none" }
env.GetCVar = function(name)
	return cvars[name]
end
env.SetCVar = function(name, value)
	cvars[name] = value
end
env.GetCVarDefault = function(name)
	return defaults[name]
end
-- A German client: the game's names differ from the English ones.
env.C_ChatInfo = {
	GetChannelShortcutForChannelID = function(id)
		return ({ [1] = "Allgemein", [2] = "Handel", [26] = "SucheNachGruppe", [46] = "HandelLokal" })[id] or ""
	end,
}
env.GetChatWindowChannels = function(index)
	if index == 1 then
		return "Allgemein", 1, "MyGuildies", 0, "LocalDefense", 22
	end
	return "Handel", 2, "myguildies", 0, "Raiders", 0
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.HidesWhisper = function()
	return false
end
sandbox:load("Modules/Chat/Core.lua")
for _, file in ipairs({ "Keywords", "Extras" }) do
	sandbox:load("Modules/Chat/" .. file .. ".lua")
end
local Chat = K:GetModule("Chat")

-- ---------------------------------------------------------------------------
-- Chat setup
-- ---------------------------------------------------------------------------
local frames = {}
env.CHAT_FRAMES = {}
for i = 1, 3 do
	local frame = env.CreateFrame("Frame", "ChatFrame" .. i)
	frame.GetID = function()
		return i
	end
	frame.channelList, frame.zoneChannelList = {}, {}
	frame.font = { "x", C.Chat.FontSize, "" }
	frame.SetFont = function(self, path, size, flags)
		self.font = { path, size, flags }
	end
	frame.GetFont = function(self)
		return unpack(self.font, 1, 3)
	end
	frame.AddChannel = function(self, name)
		self.channelList[#self.channelList + 1] = name
	end
	frame.RemoveChannel = function(self, name)
		for index, value in pairs(self.channelList) do
			if value:upper() == name:upper() then
				self.channelList[index] = nil
			end
		end
	end
	for _, method in ipairs({ "RemoveAllMessageGroups", "AddMessageGroup", "SetUserPlaced", "AddMessage" }) do
		frame[method] = function() end
	end
	frame.KKUI_Styled = true
	frames[i], env["ChatFrame" .. i], env.CHAT_FRAMES[i] = frame, frame, "ChatFrame" .. i
end
env.DEFAULT_CHAT_FRAME = frames[1]
env.ChatTypeGroup = {}
for _, name in ipairs({ "FCF_SetLocked", "FCF_SetWindowName", "FCF_DockFrame" }) do
	env[name] = function() end
end
env.FCF_OpenNewWindow = function()
	return frames[2]
end
-- As the game does it: empty windows, General's own channels back, size 18.
env.FCF_ResetChatWindows = function()
	for _, frame in ipairs(frames) do
		frame.channelList = {}
		frame.font[2] = 18
	end
	frames[1].channelList = { "Allgemein", "LocalDefense" }
end

local function Has(frame, name)
	local count = 0
	for _, value in pairs(frame.channelList) do
		if value:upper() == name:upper() then
			count = count + 1
		end
	end
	return count
end

Chat:InstallChat()
for i = 1, 3 do
	check(select(2, frames[i]:GetFont()) == C.Chat.FontSize, "window " .. i .. " has our text size after chat setup")
end
check(Has(frames[1], "MyGuildies") == 1 and Has(frames[1], "Raiders") == 1, "channels of the player's own move to General, once each")
check(Has(frames[1], "LocalDefense") == 1, "a channel that is already there is not added twice")
check(Has(frames[1], "Allgemein") == 0 and Has(frames[2], "Allgemein") == 1, "the general channel goes to the Trade tab in any language")
check(Has(frames[2], "Handel") == 1 and Has(frames[2], "HandelLokal") == 1, "so do both trade channels")
check(Has(frames[2], "TradeLocal") == 1, "and Forever's local trade by its English name")
check(cvars.whisperMode == "inline", "an untouched game setting takes our value")
cvars.chatStyle, defaults.chatStyle = "classic", "im"
Chat:InstallChat()
check(cvars.chatStyle == "classic", "one the player chose stays")

-- ---------------------------------------------------------------------------
-- Whisper windows
-- ---------------------------------------------------------------------------
C.Chat.GroupLearned, C.Chat.ShortLines, C.Chat.CoinIcons = true, true, false
C.Chat.RememberSent, C.Chat.ChannelColorMemory, C.Chat.NameLevels = false, false, false
Chat:SetupExtras()

local function Window(whisper)
	local window = { out = {}, privateMessageList = whisper and { ["mary hill"] = true } or nil }
	window.AddMessage = function(_, text)
		table.insert(window.out, text)
	end
	return window
end
local function System(window, text)
	local shown, dropped = text, false
	for _, fn in ipairs(filters.CHAT_MSG_SYSTEM) do
		local drop, new = fn(window, "CHAT_MSG_SYSTEM", shown, "")
		dropped = dropped or drop
		shown = new or shown
	end
	return shown, dropped
end

local general, whisper = Window(false), Window(true)
System(general, "You have learned a new spell: Fireball.")
System(whisper, "You have learned a new spell: Fireball.")
for _, fn in ipairs(timers) do
	fn()
end
check(#general.out == 1, "the learned line is printed where system lines belong")
check(#whisper.out == 0, "and not in a whisper window")
local online = "|Hplayer:Mary Hill|h[Mary Hill]|h has come online."
check(System(whisper, online) == online, "a whisper window gets the online line as the game wrote it")

-- ---------------------------------------------------------------------------
-- Keywords
-- ---------------------------------------------------------------------------
C.Chat.KeywordCount, C.Chat.KeywordList = false, "skull, mary, trade"
Chat:SetupKeywords()
local keyword = filters.CHAT_MSG_CHANNEL[#filters.CHAT_MSG_CHANNEL]
local line = 0
local function Say(window, event, text, author, zoneID, name, sameLine)
	if not sameLine then
		line, now = line + 1, now + 100
	end
	local _, new = keyword(window, event, text, author, "", "1. x", "", "", zoneID or 0, 1, name or "", 0, line, "Player-1-B")
	return new or text
end
local hidden = { channelList = { "General" }, zoneChannelList = { 1 } }
local showing = { channelList = { "Trade" }, zoneChannelList = { 2 } }
local custom = { channelList = { "myguildies" }, zoneChannelList = { 0 } }

Say(hidden, "CHAT_MSG_CHANNEL", "will trade", "Bob Roe", 2, "Trade")
check(sounds == 0, "no sound for a channel this window does not show")
Say(showing, "CHAT_MSG_CHANNEL", "will trade", "Bob Roe", 2, "Trade", true)
check(sounds == 1, "the window that shows it still sounds")
Say(custom, "CHAT_MSG_CHANNEL", "will trade", "Bob Roe", 0, "MyGuildies")
check(sounds == 2, "a custom channel counts by its name")

local skull = Say(showing, "CHAT_MSG_PARTY", "skull: kill {skull} first", "Bob Roe")
check(skull:find("{skull}", 1, true), "a raid icon is left alone")
check(skull:find("^|c"), "the same word beside it is still colored")
local emote = Say(showing, "CHAT_MSG_TEXT_EMOTE", "Mary Hill waves at Mary.", "Mary Hill")
check(emote:find("Mary Hill", 1, true) == 1, "the sender's name in an emote is left for the player link")
check(emote:find("at |c", 1, true), "the rest of the emote is still colored")

C.Chat.KeywordList = "alpha, r, c"
Chat:SetupKeywords()
local letters = Say(showing, "CHAT_MSG_PARTY", "alpha r c", "Bob Roe")
local plain = letters:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", ""):gsub("|r", "")
check(plain == "alpha r c", "single letter keywords do not break the color codes: " .. tostring(plain))

-- ---------------------------------------------------------------------------
-- The chat skin off
-- ---------------------------------------------------------------------------
C.Chat.Enable, C.Chat.Timestamps = true, true
Chat:UpdateTimestamps()
local ours = cvars.showTimestamps
check(ours ~= "none", "with the skin on our timestamps are set")
C.Chat.Enable = false
Chat:UpdateTimestamps()
check(cvars.showTimestamps == "none", "with it off they are taken back")
cvars.showTimestamps = "%I:%M "
Chat:UpdateTimestamps()
check(cvars.showTimestamps == "%I:%M ", "a format the player chose in the game stays")
cvars.showTimestamps = ours
Chat:UpdateTimestamps()
check(cvars.showTimestamps == ours, "even when it is the one we use")

-- ---------------------------------------------------------------------------
-- Sent lines in a whisper window the game uses again
-- ---------------------------------------------------------------------------
C.Chat.RememberSent = true
Chat:SetupExtras()
local function Box()
	local box = { history = {} }
	box.AddHistoryLine = function(self, text)
		table.insert(self.history, text)
	end
	box.ClearHistory = function(self)
		self.history = {}
	end
	return box
end
local first, second = Box(), Box()
Chat:AttachSentLines(first)
first:AddHistoryLine("hello there")
Chat:AttachSentLines(second)
check(second.history[#second.history] == "hello there", "a new window gets the lines sent from another")
second:ClearHistory()
check(second.history[#second.history] == "hello there", "and gets them back after the game clears it")
local count = #second.history
Chat:AttachSentLines(second)
check(#second.history == count, "without doubling them")
