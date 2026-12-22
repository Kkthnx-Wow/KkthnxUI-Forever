--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/BlockInvites.lua
	Purpose:
		Turn away group invites from people who are not on your friends list, your
		Battle.net friends or your guild, and say who was turned away. Requests to
		join your group, which arrive as a confirmation, can be turned away too.

		Both checks go by the sender's GUID, which cannot be faked by a name that
		looks like a friend's. An invite whose sender cannot be read is left for you
		to decide. Nothing is turned away while you have a group finder application
		or listing, or while LayerWeaver is asking for a layer swap, since those
		invites come from strangers on purpose. Someone you whispered this session
		can invite you too, which is how the Forever Group Finder works.

		Quests a stranger in your group shares can be turned away as well.

		Guild invites and whispers from strangers can be stopped too, each on its
		own option. A guild invite carries only the inviter's name, so it is
		matched by first name against your friends, your Battle.net friends'
		characters and anyone you whispered this session. A whisper carries a
		GUID and gets the same check as a group invite, plus group members and
		anyone you whispered first. Hidden whispers are kept for /kk whispers.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local IsSecret = K.IsSecret
local UnitGUID = UnitGUID
local UnitIsPlayer = UnitIsPlayer
local UnitName = UnitName
local DeclineQuest = _G.DeclineQuest
local Ambiguate = Ambiguate
local C_Timer = C_Timer
local date = date
local format = string.format
local lower = string.lower
local match = string.match
local select = select
local time = time
local tremove = table.remove
local type = type
local wipe = wipe

-- A group finder invite comes from a stranger by design, so while you have an
-- application out or a listing of your own, nothing is turned away.
local function UsingGroupFinder()
	local C_LFGList = C_LFGList
	if C_LFGList.HasActiveEntryInfo and C_LFGList.HasActiveEntryInfo() then
		return true
	end
	-- GetApplications is not in the Forever API docs. Without it a pending
	-- application cannot be told apart, so only a listing of your own counts.
	local applications = C_LFGList.GetApplications and C_LFGList.GetApplications()
	return applications ~= nil and #applications > 0
end

-- A layer swap ask from LayerWeaver draws invites from strangers on purpose,
-- and LayerWeaver picks which of them to take. Only while the ask still waits
-- for an invite, so strangers are turned away again once the swap group is
-- joined. Read at invite time, since it may load after this file or not at all.
local function AskingForLayerSwap()
	local weaver = _G.LayerWeaver
	local waiting = type(weaver) == "table" and weaver.requestAwaitingInvite
	return type(waiting) == "function" and waiting() == true
end

-- First name only, in lower case. A Forever name can carry a surname and a
-- realm, and the formats differ between events, so names are compared on the
-- part they all share. A stranger with a friend's first name gets through, a
-- friend is never turned away.
local function FirstName(name)
	if type(name) ~= "string" or IsSecret(name) then
		return nil
	end
	local first = match(name, "^[^%s%-]+")
	return first and lower(first)
end

-- People you whispered this session, so their answers and their guild invites
-- come through. Bounded by the number of people you write to.
local whisperedName, whisperedFirst, whisperedGUID = {}, {}, {}

local function OnWhisperSent(_, _, ...)
	local target, guid = select(2, ...), select(12, ...)
	if type(target) == "string" and not IsSecret(target) then
		whisperedName[lower(target)] = true
		local first = FirstName(target)
		if first then
			whisperedFirst[first] = true
		end
	end
	if type(guid) == "string" and not IsSecret(guid) and guid ~= "" then
		whisperedGUID[guid] = true
	end
end

-- Shared by the three blocks below. It stays on while any of them runs.
local function WatchOutgoing(module)
	module:RegisterEvent("CHAT_MSG_WHISPER_INFORM", OnWhisperSent)
end

-- Someone you whispered this session. On Forever the Group Finder has no apply
-- step, you whisper the leader, so their invite is one you asked for.
local function Whispered(name, guid)
	if whisperedGUID[guid] then
		return true
	end
	if type(name) == "string" and not IsSecret(name) then
		return whisperedName[lower(name)] or false
	end
	return false
end

-- One line in chat for each player in a while, so someone who asks over and over
-- cannot fill it. The last name of each kind is enough for that.
local REPEAT_QUIET = 60
local lastName, lastTime = {}, {}

local function Tell(kind, name, text)
	local now = time()
	if lastName[kind] == name and now - lastTime[kind] < REPEAT_QUIET then
		return
	end
	lastName[kind], lastTime[kind] = name, now
	K.Print(text)
end

local blocking = false

-- Whether an invite is turned away for you. The away screen asks as well, so it
-- stays up for one you never see.
function K.DeclinesInvite(name, guid)
	if not blocking or IsSecret(guid) or not guid then
		return false
	end
	return not (UsingGroupFinder() or K.IsKnownPlayer(guid) or Whispered(name, guid) or AskingForLayerSwap())
end

-- Someone invites you.
local function OnInvite(_, _, name, _, _, _, _, _, guid)
	if not K.DeclinesInvite(name, guid) then
		return
	end
	DeclineGroup()
	StaticPopup_Hide("PARTY_INVITE")
	-- An invite that asks for a role opens this window instead of the popup.
	local rolePopup = _G.LFGInvitePopup
	if rolePopup and _G.StaticPopupSpecial_Hide then
		_G.StaticPopupSpecial_Hide(rolePopup)
	end
	name = IsSecret(name) and UNKNOWN or name or UNKNOWN
	Tell("group", name, format(L["Declined a group invite from %s."], name))
end

-- Someone asks to join you.
local function OnRequest()
	if not C.QoL.BlockRequests then
		return
	end
	-- The pending item is an invite token, not a player. The player's GUID is the
	-- third value Blizzard's own dialog reads from GetInviteConfirmationInfo.
	local invite = GetNextPendingInviteConfirmation()
	if not invite then
		return
	end
	local _, _, guid = GetInviteConfirmationInfo(invite)
	if IsSecret(guid) or not guid or UsingGroupFinder() or K.IsKnownPlayer(guid) then
		return
	end
	RespondToInviteConfirmation(invite, false)
	StaticPopup_Hide("GROUP_INVITE_CONFIRMATION")
	Tell("request", guid, L["Declined a request to join your group."])
end

-- A party member shares a quest. The sharer stands in as the quest giver, so
-- the "npc" unit is a player. Auto quest checks the same thing before it
-- accepts, so the two cannot race.
local function OnQuestDetail()
	if not C.QoL.BlockSharedQuests then
		return
	end
	local isPlayer = UnitIsPlayer("npc")
	if IsSecret(isPlayer) or not isPlayer then
		return
	end
	-- A sharer the game will not name could be a friend, so that one is yours.
	local guid = UnitGUID("npc")
	if IsSecret(guid) or not guid or K.IsKnownPlayer(guid) then
		return
	end
	local name = UnitName("npc")
	DeclineQuest()
	name = (not IsSecret(name) and name) and name or UNKNOWN
	Tell("quest", name, format(L["Declined a quest shared by %s."], name))
end

function Module:SetupBlockInvites()
	blocking = true
	WatchOutgoing(self)
	self:RegisterEvent("PARTY_INVITE_REQUEST", OnInvite)
	self:RegisterEvent("GROUP_INVITE_CONFIRMATION", OnRequest)
	-- The game shows waiting requests one at a time and opens the next without
	-- an event, so each one it opens is looked at too, a frame later.
	if _G.UpdateInviteConfirmationDialogs then
		self:SecureHook("UpdateInviteConfirmationDialogs", function()
			K.Coalesce("BlockInvites.Request", 0, OnRequest)
		end)
	end
	self:RegisterEvent("QUEST_DETAIL", OnQuestDetail)
end

function Module:StopBlockInvites()
	blocking = false
	K.CancelCoalesce("BlockInvites.Request")
end

-- ---------------------------------------------------------------------------
-- Guild invites and whispers from strangers
-- ---------------------------------------------------------------------------

-- Someone you whispered, a friend, or a Battle.net friend playing WoW right now,
-- with this first name.
local function IsKnownFirstName(first)
	if whisperedFirst[first] then
		return true
	end
	local friends = C_FriendList
	for i = 1, friends.GetNumFriends() or 0 do
		local info = friends.GetFriendInfoByIndex(i)
		if info and FirstName(info.name) == first then
			return true
		end
	end
	local battleNet = C_BattleNet
	for i = 1, BNGetNumFriends() or 0 do
		for j = 1, battleNet.GetFriendNumGameAccounts(i) or 0 do
			local game = battleNet.GetFriendGameAccountInfo(i, j)
			if game and game.clientProgram == _G.BNET_CLIENT_WOW and FirstName(game.characterName) == first then
				return true
			end
		end
	end
	return false
end

-- The invite window plays the menu close sound (sound kit 851) whenever it
-- hides, which made a turned away invite audible. That file is muted around
-- the hide. MuteSoundFile is not in the Forever API docs, so it is checked.
local CLOSE_SOUND_FILE = 567464

local function UnmuteCloseSound()
	local unmute = _G.UnmuteSoundFile
	if unmute then
		unmute(CLOSE_SOUND_FILE)
	end
end

-- The game's invite window declines when it hides without an accept, so hiding
-- it turns the invite away through the game's own path. This runs a frame after
-- the invite, so the window has seen the event whichever of us heard it first.
-- With no window up, the invite is declined directly.
local function DeclineGuildInvite()
	local frame = _G.GuildInviteFrame
	if frame and frame:IsShown() then
		local mute = _G.MuteSoundFile
		if mute then
			mute(CLOSE_SOUND_FILE)
			C_Timer.After(0.2, UnmuteCloseSound)
		end
		frame:Hide()
	else
		_G.DeclineGuild()
	end
end

-- The invite gives only the inviter's name. A name that cannot be read is left
-- for you to decide.
local function OnGuildInvite(_, _, inviter, guildName)
	if not C.QoL.BlockGuildInvites then
		return
	end
	local first = FirstName(inviter)
	if not first or IsKnownFirstName(first) then
		return
	end
	C_Timer.After(0, DeclineGuildInvite)
	if type(guildName) ~= "string" or IsSecret(guildName) or guildName == "" then
		guildName = UNKNOWN
	end
	Tell("guild", inviter, format(L["Declined a guild invite from %s to %s."], Ambiguate(inviter, "none"), guildName))
end

-- The server also posts "[Name] invites you to join Guild." as a system line.
-- Our own decline line replaces it, so it is hidden for the same inviters.
-- Nil where the client language reorders the string, and then it is kept.
local invitePattern

local function GuildInviteLineFilter(_, _, msg)
	if not invitePattern or type(msg) ~= "string" or IsSecret(msg) then
		return false
	end
	local inviter = match(msg, invitePattern)
	if not inviter then
		return false
	end
	-- The first argument is the player link's target, the full name.
	local first = FirstName(inviter)
	return first ~= nil and not IsKnownFirstName(first)
end

local whisperBlocking = false

-- Friends, Battle.net friends, guild members, group members and anyone you
-- whispered get through. So does everyone while you have a group finder
-- application or listing, since its leaders and applicants are strangers on
-- purpose. A GM, and a sender that cannot be read, always get through.
local function IsStrangerWhisper(sender, flags, guid)
	-- Called from a raw event handler, which Blizzard's filter gate does not
	-- guard, so a secret flag must not be compared.
	if IsSecret(flags) then
		return false
	end
	if flags == "GM" or flags == "DEV" then
		return false
	end
	if type(sender) ~= "string" or IsSecret(sender) or type(guid) ~= "string" or IsSecret(guid) or guid == "" then
		return false
	end
	if guid == UnitGUID("player") or whisperedGUID[guid] or whisperedName[lower(sender)] then
		return false
	end
	if K.IsKnownPlayer(guid) then
		return false
	end
	-- Your home group and a group the game made are asked apart. With no category
	-- only the active one is checked, which in a dungeon finder group would miss
	-- your own party.
	local party = C_PartyInfo
	local inGroup = party and party.IsGUIDInGroup
	if inGroup and (inGroup(guid, _G.LE_PARTY_CATEGORY_HOME) or inGroup(guid, _G.LE_PARTY_CATEGORY_INSTANCE)) then
		return false
	end
	return not UsingGroupFinder()
end

-- Every chat window that shows whispers runs the filter and our own listeners
-- ask as well, so the answer is kept per line and every caller gets the same.
local VERDICT_MAX = 50
local verdicts, verdictCount = {}, 0

-- True when this whisper is from a stranger and is being hidden.
local function HidesStranger(event, ...)
	if not (whisperBlocking and C.QoL.BlockWhispers) or event ~= "CHAT_MSG_WHISPER" then
		return false
	end
	local lineID = select(11, ...)
	if IsSecret(lineID) then
		lineID = nil
	end
	if lineID and verdicts[lineID] ~= nil then
		return verdicts[lineID]
	end
	local verdict = IsStrangerWhisper(select(2, ...), select(6, ...), select(12, ...))
	if lineID then
		if verdictCount >= VERDICT_MAX then
			wipe(verdicts)
			verdictCount = 0
		end
		verdicts[lineID] = verdict
		verdictCount = verdictCount + 1
	end
	return verdict
end

-- The same, or hidden by the chat filter as a gold seller's ad or for a blocked
-- word. Takes the event and its payload as the game sends them, so any whisper
-- listener can stay quiet for a line the chat never shows.
function K.HidesWhisper(event, ...)
	if event ~= "CHAT_MSG_WHISPER" then
		return false
	end
	local chat = K:GetModule("Chat", true)
	if chat and chat.AdMessageFilter and chat.AdMessageFilter(nil, event, ...) then
		return true
	end
	return HidesStranger(event, ...)
end

local HIDDEN_MAX = 20 -- newest hidden whispers kept for /kk whispers
local NOTICE_QUIET = 60 -- seconds between notices, so a wave of spam is one line
local hidden = {}
local noticeOpen, noticeCount = false, 0

local function FlushNotice()
	if noticeCount == 0 then
		noticeOpen = false
		return
	end
	if noticeCount == 1 then
		K.Print(format(L["Hid 1 more whisper from a stranger. Type %s to read it."], "/kk whispers"))
	else
		K.Print(format(L["Hid %d more whispers from strangers. Type %s to read them."], noticeCount, "/kk whispers"))
	end
	noticeCount = 0
	C_Timer.After(NOTICE_QUIET, FlushNotice)
end

-- The first hidden whisper is named at once. Any more within the quiet time
-- are counted into one line when it ends.
local function RememberHidden(sender, text)
	if type(text) ~= "string" or IsSecret(text) then
		text = ""
	end
	hidden[#hidden + 1] = { when = time(), sender = sender, text = text }
	if #hidden > HIDDEN_MAX then
		tremove(hidden, 1)
	end
	if noticeOpen then
		noticeCount = noticeCount + 1
		return
	end
	noticeOpen = true
	K.Print(format(L["Hid a whisper from %s, who is not a friend. Type %s to read hidden whispers."], Ambiguate(sender, "none"), "/kk whispers"))
	C_Timer.After(NOTICE_QUIET, FlushNotice)
end

-- Once per whisper, unlike the filter, which runs once per chat window.
local function OnWhisper(_, event, ...)
	if HidesStranger(event, ...) then
		RememberHidden(select(2, ...), (...))
	end
end

local function WhisperFilter(_, event, ...)
	return HidesStranger(event, ...)
end

-- /kk whispers lists what was hidden this session, oldest first. Names are
-- player links, so you can whisper back, and a reply lets that player through.
function Module:ShowHiddenWhispers()
	if #hidden == 0 then
		K.Print(L["No whispers have been hidden this session."])
		return
	end
	K.Print(L["Whispers hidden this session, oldest first."])
	local GetPlayerLink = _G.GetPlayerLink
	for i = 1, #hidden do
		local entry = hidden[i]
		local display = "[" .. Ambiguate(entry.sender, "none") .. "]"
		local name = GetPlayerLink and GetPlayerLink(entry.sender, display) or display
		K.PrintRaw(format("%s %s %s", K.ColorText("muted", date("%H:%M", entry.when)), name, entry.text))
	end
end

function Module:SetupBlockGuildInvites()
	WatchOutgoing(self)
	self:RegisterEvent("GUILD_INVITE_REQUEST", OnGuildInvite)
	invitePattern = K.FormatToPattern(_G.ERR_INVITED_TO_GUILD_SSS)
	if invitePattern then
		ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_SYSTEM", GuildInviteLineFilter)
	end
end

function Module:StopBlockGuildInvites()
	ChatFrameUtil.RemoveMessageEventFilter("CHAT_MSG_SYSTEM", GuildInviteLineFilter)
end

function Module:SetupBlockWhispers()
	WatchOutgoing(self)
	whisperBlocking = true
	self:RegisterEvent("CHAT_MSG_WHISPER", OnWhisper)
	ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_WHISPER", WhisperFilter)
end

function Module:StopBlockWhispers()
	whisperBlocking = false
	ChatFrameUtil.RemoveMessageEventFilter("CHAT_MSG_WHISPER", WhisperFilter)
end
