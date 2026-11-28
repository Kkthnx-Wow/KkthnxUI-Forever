--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/VersionCheck.lua
	Purpose:
		Tells you when someone in your guild or group runs a newer KkthnxUI.

		Each copy sends its version as a hidden addon message to the guild at
		login and to the group when you join one. A copy that hears an older
		version answers on the same channel, so the older copy learns about the
		newer one too. Only one answer goes out per channel: answers wait a short
		random moment, and one that hears an equal or newer version in the
		meantime stays quiet.

		Nothing is sent in combat or while the game locks addon messages, and
		every channel is throttled. A send the game refuses is tried again later.
		The notice is a single chat line, and only again for a version newer than
		the one already announced. A version more than one major number ahead of
		ours is ignored, so a made up "99.0.0" from someone in the guild does not
		reach everyone.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("VersionCheck")

local next = next
local pairs = pairs
local wipe = wipe
local tonumber = tonumber
local type = type
local strmatch = string.match
local strsplit = strsplit
local random = math.random
local GetTime = GetTime
local IsInGuild = IsInGuild
local IsInGroup = IsInGroup
local IsInRaid = IsInRaid
local InCombatLockdown = InCombatLockdown
local C_ChatInfo = C_ChatInfo
local C_Timer = C_Timer
local IsSecret = K.IsSecret

-- At most 16 characters. The leading number is the message format, so a later
-- change to it can be told apart from this one.
local PREFIX = "KKUIForever"
local FORMAT = "1"

-- Seconds before the same channel is sent to again.
local THROTTLE = 60
-- Answers wait between these many seconds, so several newer copies do not all
-- answer the same message.
local REPLY_MIN, REPLY_MAX = 2, 6
-- Seconds before a send held back by a lockdown outside combat is tried again.
local RETRY = 15

local lastSent = {}
local replyTimers = {}
local announced -- the newest version already announced, parsed
local pending = {}
local retryQueued = false

-- ---------------------------------------------------------------------------
-- Version comparison
-- ---------------------------------------------------------------------------

-- "1.1.2", "1.0.0-beta7" or "1.1.2-test1" into a comparable table. A build with
-- a suffix is older than the same numbers without one, since it came before
-- that release. Anything else, such as "dev", is nil and never compared.
local function Parse(version)
	if type(version) ~= "string" then
		return nil
	end
	local major, minor, patch, suffix = strmatch(version, "^(%d+)%.(%d+)%.(%d+)(.*)$")
	if not major then
		return nil
	end
	local tag, num
	if suffix ~= "" then
		tag, num = strmatch(suffix, "^%-(%a+)(%d*)$")
		if not tag then
			return nil
		end
		tag = tag:lower()
		num = tonumber(num) or 0
	end
	return { tonumber(major), tonumber(minor), tonumber(patch), tag = tag, num = num }
end

-- Negative when a is older than b, zero when equal, positive when newer.
local function Compare(a, b)
	for i = 1, 3 do
		if a[i] ~= b[i] then
			return a[i] - b[i]
		end
	end
	if a.tag == b.tag then
		return (a.num or 0) - (b.num or 0)
	end
	-- A release beats any test or beta build of the same numbers.
	if not a.tag then
		return 1
	elseif not b.tag then
		return -1
	end
	return a.tag < b.tag and -1 or 1
end
Module.Parse = Parse
Module.Compare = Compare

-- ---------------------------------------------------------------------------
-- Sending
-- ---------------------------------------------------------------------------

local function CanSend()
	if InCombatLockdown() then
		return false
	end
	if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
		return false
	end
	return true
end

-- The group channel to use, or nil when not in a group. An instance group gets
-- its own channel, a raid or party the usual one.
local function GroupChannel()
	if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
		return "INSTANCE_CHAT"
	elseif IsInRaid() then
		return "RAID"
	elseif IsInGroup() then
		return "PARTY"
	end
end

-- Sent once combat ends, or after a short wait when the lock is not combat,
-- since then PLAYER_REGEN_ENABLED may not come for a long time.
local function Queue(channel)
	pending[channel] = true
	Module:RegisterEvent("PLAYER_REGEN_ENABLED", "FlushPending")
	if not retryQueued then
		retryQueued = true
		C_Timer.After(RETRY, function()
			retryQueued = false
			Module:FlushPending()
		end)
	end
end

local function Send(channel)
	if not channel then
		return
	end
	local now = GetTime()
	if lastSent[channel] and now - lastSent[channel] < THROTTLE then
		return
	end
	if not CanSend() then
		Queue(channel)
		return
	end
	-- The game answers with a result code rather than an error. Success marks
	-- the channel sent. A throttle or lockdown is tried again shortly, since the
	-- login broadcast is sent only once. Anything else (not in a group or guild)
	-- is dropped until the next natural chance.
	local result = C_ChatInfo.SendAddonMessage(PREFIX, FORMAT .. ":" .. K.Version, channel)
	local codes = Enum.SendAddonMessageResult
	if result == nil or result == (codes and codes.Success or 0) then
		lastSent[channel] = now
	elseif codes and (result == codes.AddonMessageThrottle or result == codes.ChannelThrottle or result == codes.AddOnMessageLockdown) then
		Queue(channel)
	end
end

function Module:FlushPending()
	self:UnregisterEvent("PLAYER_REGEN_ENABLED", "FlushPending")
	if not next(pending) then
		return
	end
	-- Taken out first, since Send can queue a channel again and a table must
	-- not gain keys while pairs walks it.
	local channels = {}
	for channel in pairs(pending) do
		channels[#channels + 1] = channel
	end
	wipe(pending)
	for i = 1, #channels do
		Send(channels[i])
	end
end

local function CancelReply(channel)
	local timer = replyTimers[channel]
	if timer then
		timer:Cancel()
		replyTimers[channel] = nil
	end
end

-- ---------------------------------------------------------------------------
-- Receiving
-- ---------------------------------------------------------------------------

local function Notify(version, parsed)
	if announced and Compare(parsed, announced) <= 0 then
		return
	end
	announced = parsed
	K.Print(L["A newer KkthnxUI is out, %s. You have %s. Get it from CurseForge or GitHub."], version, K.Version)
end

function Module:CHAT_MSG_ADDON(_, prefix, text, channel)
	-- Checked for secrecy before any comparison, which a secret value refuses.
	if IsSecret(prefix) or IsSecret(text) or IsSecret(channel) or prefix ~= PREFIX then
		return
	end
	local msgFormat, version = strsplit(":", text, 2)
	if msgFormat ~= FORMAT then
		return
	end
	local theirs, mine = Parse(version), self.mine
	if not theirs then
		return
	end

	-- More than one major number ahead is not a real release yet.
	if theirs[1] > mine[1] + 1 then
		return
	end

	local diff = Compare(theirs, mine)
	if diff > 0 then
		Notify(version, theirs)
	end
	if diff >= 0 then
		-- Someone equal or newer is on this channel, so they can answer.
		CancelReply(channel)
		return
	end

	-- Older. Answer after a short random wait, unless someone else does first.
	-- Only the channels a broadcast arrives on are answered.
	if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" and channel ~= "INSTANCE_CHAT" then
		return
	end
	if replyTimers[channel] then
		return
	end
	replyTimers[channel] = C_Timer.NewTimer(REPLY_MIN + random() * (REPLY_MAX - REPLY_MIN), function()
		replyTimers[channel] = nil
		-- The answer must get through even if this channel was used a moment
		-- ago, or an older copy that logs in right after us never hears back.
		lastSent[channel] = nil
		Send(channel)
	end)
end

-- ---------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------

function Module:OnGroupChanged()
	Send(GroupChannel())
end

function Module:OnEnable()
	if not C.General.VersionCheck then
		return
	end
	self.mine = Parse(K.Version)
	-- A development copy has no version to compare, so it stays out of it.
	if not self.mine or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then
		return
	end
	C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
	self:RegisterEvent("CHAT_MSG_ADDON")
	self:RegisterEvent("GROUP_ROSTER_UPDATE", "OnGroupChanged")

	-- The guild roster and group state settle a few seconds after login.
	C_Timer.After(10, function()
		if IsInGuild() then
			Send("GUILD")
		end
		Send(GroupChannel())
	end)
end
