--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/LFGBoard.lua
	Purpose:
		The group board. A window that gathers group posts from chat and sorts
		them by dungeon, so "who wants Deadmines at my level" is one look.

		Collecting. Lines from the LookingForGroup channel, and from General,
		Trade and a custom World channel when that option is on, go through the
		parser (LFGBoardParse.lua). A post that names a known dungeon or raid and
		reads as LFM or LFG is kept, one entry per player. A new post from the
		same player replaces their old one and counts up. Entries leave after
		the chosen number of minutes, and the list never holds more than
		MAX_ENTRIES.

		Window. Dungeons with posts on the left, with counts, posts on the right,
		newest first. Left-click a post to whisper, right-click to invite,
		remove it or set a player note (PlayerNotes.lua). LFM, LFG and Fits My Level filter the list.

		Opening it. /kk lfg, the key binding, or the minimap right-click menu.
		It collects while closed, and posts are kept across a reload or relog
		until they expire.

		The LookingForGroup channel. Forever does not put new characters in it,
		and most posts go there, so the window says when you are not in it and
		offers a Join button that does what /join does.

		Alerts. Pick dungeons in the Alerts menu and a new post for one of them
		prints a line and plays a sound, when it is one you can act on.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("LFGBoard")
local Parse = K.LFGBoardParse
local Notes = K.PlayerNotes

Parse.questLabel = L["Quests"]

local _G = _G
local ceil = math.ceil
local floor = math.floor
local format = string.format
local gsub = string.gsub
local ipairs = ipairs
local pcall = pcall
local lower = string.lower
local match = string.match
local upper = string.upper
local max = math.max
local min = math.min
local next = next
local pairs = pairs
local select = select
local sort = table.sort
local tinsert = table.insert
local tremove = table.remove
local time = time
local type = type
local wipe = wipe

local C_LFGList = C_LFGList
local C_Timer = C_Timer
local CreateFrame = CreateFrame
local GetPlayerInfoByGUID = GetPlayerInfoByGUID
local GetTime = GetTime
local PlaySound = PlaySound
local GetNumGroupMembers = GetNumGroupMembers
local GetNumSubgroupMembers = GetNumSubgroupMembers
local IsInGroup = IsInGroup
local IsInInstance = IsInInstance
local IsInRaid = IsInRaid
local UnitIsGroupAssistant = UnitIsGroupAssistant
local UnitIsGroupLeader = UnitIsGroupLeader
local UIParent = UIParent
local UnitGUID = UnitGUID
local UnitLevel = UnitLevel
local UnitName = UnitName

local IsSecret = K.IsSecret

local MAX_ENTRIES = 200
-- Layout. Everything is placed from these, so the panes, the toggle row and
-- the header line up with each other.
local WIDTH, HEIGHT = 760, 440
local PAD = 12 -- window edge to the panes
local HEADER = 42 -- the title band. Title, buttons and close share its middle.
local GAP = 6 -- between bordered neighbours
local SIDE_WIDTH = 190
local TOGGLE_HEIGHT = 16 -- a skinned check box
local HEADER_BUTTON_HEIGHT = 22 -- the skinned close button's height
local ROW_HEIGHT = 36
local LINE_HEIGHT = 16 -- each of a row's two text lines
local BUCKET_HEIGHT = 20
local INSET = 4 -- pane edge to its rows
local ACTION_WIDTH = 56
-- Room for "LFM" with its outline. At 30 the text was cut to "L...".
local KIND_WIDTH = 36
-- The dungeon and age are right aligned, so they line up from row to row. The
-- age column is measured from its widest text when the first row is made. The
-- name and the dungeon share what is left of the line: the name takes what it
-- needs and the dungeon the rest, never less than WHERE_MIN, so a wing such as
-- "Scarlet Monastery - Cathedral" shows whole beside a short name.
local WHERE_MIN = 110
local AGE_WIDTH = 28 -- used only if the font cannot be measured
local ageWidth
-- Pane heights from the window size. Read before the first layout pass, the
-- anchored panes would report 0.
local SIDE_HEIGHT = HEIGHT - HEADER - PAD
local LIST_TOP = TOGGLE_HEIGHT + GAP
local LIST_HEIGHT = SIDE_HEIGHT - LIST_TOP
-- A row's top line, less the kind, the action button, the age and the gaps.
-- Taken from the sizes, since a row has no width before its first layout.
local ROW_WIDTH = WIDTH - PAD * 2 - SIDE_WIDTH - GAP - INSET * 2
local TOP_LINE_ROOM = ROW_WIDTH - (INSET + KIND_WIDTH + 2) - (INSET + ACTION_WIDTH + 8) - 8 - 8

-- Group finder categories on Forever (GroupFinderCategory): 2 dungeons, 114 raids.
local CATEGORIES = { [2] = false, [114] = true }

-- zoneChannelID from ChatChannels: 1 General, 2 Trade, 26 LookingForGroup,
-- 46 Trade (Local). Custom channels report 0 and are matched by name.
local LFG_CHANNEL = 26
local SHARED_CHANNELS = { [1] = true, [2] = true, [46] = true }
local CUSTOM_CHANNELS = { world = true, global = true, lfg = true }

local entries = {} -- newest last
local byName = {}
-- Read only, for /dump while testing in game. The table is never replaced.
Module.entries = entries
local playerGUID

-- ---------------------------------------------------------------------------
-- Dungeon list
-- ---------------------------------------------------------------------------

-- What the group finder offers now, plus every dungeon and raid in the data,
-- since chat names raids the finder does not list.
local function ReadActivities()
	if not (C_LFGList and C_LFGList.GetActivityInfoTable) then
		return false
	end
	local list, seen = {}, {}
	local function Add(activityID, raid)
		if seen[activityID] then
			return
		end
		seen[activityID] = true
		local info = C_LFGList.GetActivityInfoTable(activityID)
		if info and info.fullName then
			list[#list + 1] = {
				id = activityID,
				name = info.fullName,
				shortName = info.shortName,
				minLevel = info.minLevel,
				maxLevel = info.maxLevelSuggestion,
				raid = raid,
			}
		end
	end
	if C_LFGList.GetAvailableCategories and C_LFGList.GetAvailableActivities then
		for _, categoryID in ipairs(C_LFGList.GetAvailableCategories() or {}) do
			local raid = CATEGORIES[categoryID]
			if raid ~= nil then
				for _, activityID in ipairs(C_LFGList.GetAvailableActivities(categoryID) or {}) do
					Add(activityID, raid)
				end
			end
		end
	end
	for _, activityID in ipairs(Parse.KNOWN_DUNGEONS) do
		Add(activityID, false)
	end
	for _, activityID in ipairs(Parse.KNOWN_RAIDS) do
		Add(activityID, true)
	end
	if #list == 0 then
		return false
	end
	Parse.SetActivities(list)
	return true
end

-- The top level bucket for a post, so wings count toward their parent.
local function TopBucket(key)
	local bucket = Parse.buckets[key]
	return bucket and bucket.parent or key
end

-- A quest post fits by its quest's level when the link carried one.
local function FitsLevel(key, entry)
	local bucket = Parse.buckets[key]
	local level = UnitLevel("player")
	if bucket and bucket.quest then
		local questLevel = entry and entry.questLevel
		return not questLevel or (level >= questLevel - 3 and level <= questLevel + 5)
	end
	if not bucket or not bucket.minLevel then
		return true
	end
	return level >= bucket.minLevel - 2 and level <= (bucket.maxLevel or bucket.minLevel) + 3
end

-- ---------------------------------------------------------------------------
-- Collecting
-- ---------------------------------------------------------------------------

local function Expired(entry, now)
	return now - entry.time > (C.GroupTools.BoardMinutes or 15) * 60
end

local function Prune(now)
	for i = #entries, 1, -1 do
		local entry = entries[i]
		if Expired(entry, now) then
			byName[entry.sender] = nil
			tremove(entries, i)
		end
	end
	while #entries > MAX_ENTRIES do
		byName[entries[1].sender] = nil
		tremove(entries, 1)
	end
end

-- Class and level from GetPlayerInfoByGUID's values, read in one call. The
-- level is the last value and may be missing, so it only counts when the last
-- value is a number.
local function ClassAndLevel(...)
	local count = select("#", ...)
	if count == 0 then
		return nil, nil
	end
	local _, class = ...
	local level = select(count, ...)
	if IsSecret(class) or type(class) ~= "string" then
		class = nil
	end
	if type(level) ~= "number" or IsSecret(level) or level <= 0 then
		level = nil
	end
	return class, level
end

local function SenderInfo(guid)
	if not guid or IsSecret(guid) then
		return nil, nil
	end
	return ClassAndLevel(GetPlayerInfoByGUID(guid))
end

-- Forever names are "Firstname Surname" with no realm, and chat hands them in
-- the link form "Firstname-Surname". Shown with the space back.
local function DisplayName(sender)
	return (gsub(sender, "%-", " "))
end

-- "guild" or "friend" for someone you know, else nil. Guild wins when both.
local function Relation(guid)
	if not guid or IsSecret(guid) then
		return nil
	end
	if _G.IsGuildMember and _G.IsGuildMember(guid) then
		return "guild"
	end
	local friends = _G.C_FriendList
	if friends and friends.IsLegacyFriendSystemEnabled and friends.IsLegacyFriendSystemEnabled() and friends.IsFriend(guid) then
		return "friend"
	end
	return nil
end

local function WantChannel(zoneChannelID, baseName)
	if IsSecret(zoneChannelID) then
		return false
	end
	if zoneChannelID == LFG_CHANNEL then
		return true
	end
	if not C.GroupTools.BoardSharedChannels then
		return false
	end
	if SHARED_CHANNELS[zoneChannelID] then
		return true
	end
	return zoneChannelID == 0 and type(baseName) == "string" and not IsSecret(baseName) and CUSTOM_CHANNELS[lower(baseName)] == true
end

local Alert -- set further down, once the window helpers it uses exist

-- The parser asks for the poster's level only for a short form shared by two
-- places ("DM"), so the lookup is skipped for every other line.
local posterGUID
local function PosterLevel()
	local _, level = SenderInfo(posterGUID)
	return level
end

-- Classes with no tank or healer talents on Forever.
local DPS_ONLY = { HUNTER = true, ROGUE = true, MAGE = true, WARLOCK = true }

local function OnChannelMessage(_, _, text, sender, _, channelName, _, _, zoneChannelID, _, baseName, _, _, guid)
	if IsSecret(text) or IsSecret(sender) or type(sender) ~= "string" then
		return
	end
	if not WantChannel(zoneChannelID, baseName) then
		return
	end
	if guid and not IsSecret(guid) then
		if guid == playerGUID then
			return
		end
		local friends = _G.C_FriendList
		if friends and friends.IsIgnoredByGuid and friends.IsIgnoredByGuid(guid) then
			return
		end
	end
	posterGUID = guid
	local kind, bucket, roles, questName, questLevel = Parse.Read(text, PosterLevel)
	if not kind then
		return
	end

	local now = GetTime()
	local entry = byName[sender]
	-- The same post again only counts up. A new kind or place is worth an alert.
	local fresh = not entry or entry.kind ~= kind or TopBucket(entry.bucket) ~= TopBucket(bucket)
	if entry then
		entry.count = entry.count + 1
		-- Move it to the end, the newest spot.
		for i = #entries, 1, -1 do
			if entries[i] == entry then
				tremove(entries, i)
				break
			end
		end
	else
		local class, level = SenderInfo(guid)
		entry = { sender = sender, name = DisplayName(sender), class = class, level = level, relation = Relation(guid), count = 1 }
		byName[sender] = entry
	end
	entry.text = text
	entry.kind = kind
	entry.bucket = bucket
	entry.questName, entry.questLevel = questName, questLevel
	entry.tank, entry.healer, entry.dps = roles.tank, roles.healer, roles.dps
	entry.need, entry.have, entry.size = roles.need, roles.have, roles.size
	-- A player who names no role but can only deal damage is shown as one.
	entry.roleGuess = nil
	if kind == "LFG" and not (entry.tank or entry.healer or entry.dps) and DPS_ONLY[entry.class] then
		entry.dps, entry.roleGuess = true, true
	end
	entry.time = now
	entry.channel = (type(channelName) == "string" and not IsSecret(channelName)) and channelName or nil
	entries[#entries + 1] = entry
	Prune(now)
	if fresh then
		Alert(entry)
	end
	Module:QueueRefresh()
end

-- ---------------------------------------------------------------------------
-- Keeping posts across a reload
-- ---------------------------------------------------------------------------

local SAVE_FIELDS = { "sender", "name", "class", "level", "relation", "count", "text", "kind", "bucket", "tank", "healer", "dps", "channel", "contacted", "questName", "questLevel", "need", "have", "size", "roleGuess" }

-- GetTime does not carry over a relog, so each post is saved with its age and
-- the save with the clock time.
local function SaveEntries()
	local db = _G.KkthnxUIDB
	if not db then
		return
	end
	if #entries == 0 then
		db.lfgBoard = nil
		return
	end
	local now = GetTime()
	local list = {}
	for i, entry in ipairs(entries) do
		local copy = { age = now - entry.time }
		for _, field in ipairs(SAVE_FIELDS) do
			copy[field] = entry[field]
		end
		list[i] = copy
	end
	db.lfgBoard = { saved = time(), list = list }
end

local function RestoreEntries()
	local db = _G.KkthnxUIDB
	local saved = db and db.lfgBoard
	if db then
		db.lfgBoard = nil
	end
	if type(saved) ~= "table" or type(saved.list) ~= "table" or type(saved.saved) ~= "number" then
		return
	end
	local now = GetTime()
	local away = max(0, time() - saved.saved)
	for _, copy in ipairs(saved.list) do
		local valid = type(copy) == "table" and type(copy.sender) == "string" and type(copy.text) == "string" and type(copy.bucket) == "string" and type(copy.age) == "number"
		if valid and (copy.kind == "LFM" or copy.kind == "LFG") and not byName[copy.sender] then
			local entry = {}
			for _, field in ipairs(SAVE_FIELDS) do
				entry[field] = copy[field]
			end
			entry.name = type(entry.name) == "string" and entry.name or DisplayName(entry.sender)
			entry.count = type(entry.count) == "number" and entry.count or 1
			entry.time = now - copy.age - away
			entries[#entries + 1] = entry
			byName[entry.sender] = entry
		end
	end
	Prune(now)
end

-- ---------------------------------------------------------------------------
-- The LookingForGroup channel
-- ---------------------------------------------------------------------------

-- Its name in the client's language, "LookingForGroup" in English.
local function LFGChannelName()
	local info = _G.C_ChatInfo
	local name = info and info.GetChannelShortcutForChannelID and info.GetChannelShortcutForChannelID(LFG_CHANNEL)
	if type(name) ~= "string" or IsSecret(name) or name == "" then
		name = "LookingForGroup"
	end
	return name
end

local function InLFGChannel()
	local id = _G.GetChannelName and _G.GetChannelName(LFGChannelName())
	return type(id) == "number" and id > 0
end

-- Join the channel for the main chat window. The window's own channel list is
-- left alone: writing it from here would taint a table Blizzard reads for every
-- channel line, and the client fills it from the saved window channels.
local function JoinLFGChannel()
	local chat = _G.DEFAULT_CHAT_FRAME
	if not (_G.JoinPermanentChannel and chat) then
		return
	end
	local name = LFGChannelName()
	local zoneChannel = _G.JoinPermanentChannel(name, nil, chat:GetID(), 1)
	if not zoneChannel then
		K.Print(format(L["Could not join %s. Try /join %s."], name, name))
		return
	end
	Module:QueueRefresh()
end

-- ---------------------------------------------------------------------------
-- Window helpers
-- ---------------------------------------------------------------------------

local function Color(fs, color)
	fs:SetTextColor(color[1], color[2], color[3])
end

local function NewText(parent, size, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	K.SetFont(fs, size, K.FontOutlineStyle())
	fs:SetWordWrap(false)
	return fs
end

local function AgeText(seconds)
	if seconds < 60 then
		return L["now"]
	elseif seconds < 3600 then
		return format("%dm", floor(seconds / 60))
	end
	return format("%dh", floor(seconds / 3600))
end

local ROLE_ATLAS = {
	tank = "groupfinder-icon-role-micro-tank",
	healer = "groupfinder-icon-role-micro-heal",
	dps = "groupfinder-icon-role-micro-dps",
}

local ROLE_ORDER = { "tank", "healer", "dps" }

local function RoleMarkup(entry)
	local text = ""
	for _, role in ipairs(ROLE_ORDER) do
		if entry[role] then
			text = text .. "|A:" .. ROLE_ATLAS[role] .. ":14:14|a"
		end
	end
	return text
end

local SIZE_COLOR = K.RGBToHex(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])

-- "3/5" when the post gave the group's size, "need 2" when it only gave a count.
local function SizeText(entry)
	if entry.have and entry.size then
		return SIZE_COLOR .. entry.have .. "/" .. entry.size .. "|r"
	elseif entry.need then
		return SIZE_COLOR .. format(L["need %d"], entry.need) .. "|r"
	end
	return ""
end

-- The Friends window's own tab icons, checked once in case the client lacks one.
local RELATION_ATLAS = { guild = "friends-icon-tab-guildmates", friend = "friends-icon-tab-friends" }
local relationMarkup = {}

local function RelationIcon(relation)
	local markup = relationMarkup[relation]
	if markup == nil then
		local atlas = RELATION_ATLAS[relation]
		markup = (atlas and _G.C_Texture and _G.C_Texture.GetAtlasInfo(atlas)) and ("|A:" .. atlas .. ":14:14|a ") or false
		relationMarkup[relation] = markup
	end
	return markup or ""
end

-- The group finder's round class icons, which sit well beside its role icons.
-- A class without one falls back to the class sheet picture.
local classMarkup = {}

local function ClassIcon(class)
	local markup = classMarkup[class]
	if markup == nil then
		local atlas = "groupfinder-icon-class-" .. lower(class)
		if _G.C_Texture and _G.C_Texture.GetAtlasInfo(atlas) then
			markup = "|A:" .. atlas .. ":14:14|a"
		else
			markup = K.ClassIconMarkup and K.ClassIconMarkup(class, 14) or false
		end
		classMarkup[class] = markup
	end
	return markup or nil
end

local function NameText(entry)
	local name = K.ClassColorHex(entry.class) .. entry.name .. "|r"
	local icon = type(entry.class) == "string" and ClassIcon(entry.class)
	if icon then
		name = icon .. " " .. name
	end
	if entry.relation then
		name = RelationIcon(entry.relation) .. name
	end
	if entry.level then
		local color = _G.GetCreatureDifficultyColor and _G.GetCreatureDifficultyColor(entry.level)
		local hex = color and K.RGBToHex(color.r, color.g, color.b) or "|cffffffff"
		name = hex .. entry.level .. "|r " .. name
	end
	return name
end

-- The dungeon's name, or the quest's for a quest post.
local function WhereText(entry)
	local bucket = Parse.buckets[entry.bucket]
	if bucket and bucket.quest and entry.questName then
		return entry.questName
	end
	return bucket and bucket.name or entry.bucket or ""
end

-- The way players write a wing, "SM Cathedral" or "DM East", for a row too
-- narrow for "Scarlet Monastery - Cathedral". nil when the place has no wing.
local function ShortWhereText(entry)
	local bucket = Parse.buckets[entry.bucket]
	if not bucket or not bucket.parent or bucket.quest then
		return nil
	end
	if bucket.short == nil then
		local wing = match(bucket.name, " %- (.+)$") or match(bucket.name, "%((.-)%)")
		local initials = upper(gsub(bucket.parent, "(%S)%S*%s*", "%1"))
		bucket.short = wing and (initials .. " " .. wing) or false
	end
	return bucket.short or nil
end

-- ---------------------------------------------------------------------------
-- Filtering
-- ---------------------------------------------------------------------------

local filters = { LFM = true, LFG = true, fits = true, role = false }

-- The toggles are kept for the account, so a filter turned off stays off.
local function LoadFilters()
	local saved = _G.KkthnxUIDB and _G.KkthnxUIDB.lfgBoardFilters
	if type(saved) ~= "table" then
		return
	end
	for key in pairs(filters) do
		if type(saved[key]) == "boolean" then
			filters[key] = saved[key]
		end
	end
end

local function SaveFilter(key, value)
	local db = _G.KkthnxUIDB
	if not db then
		return
	end
	if type(db.lfgBoardFilters) ~= "table" then
		db.lfgBoardFilters = {}
	end
	db.lfgBoardFilters[key] = value
end

-- The roles ticked in the group finder, or nil when none are, so the filter
-- then lets everything through.
local function MyRoles()
	local api = _G.C_LFGListRoles
	local roles = api and api.GetRoles and api.GetRoles()
	if type(roles) ~= "table" or not (roles.tank or roles.healer or roles.dps) then
		return nil
	end
	return roles
end

-- A group that names the roles it wants passes when one of them is yours. A
-- group that names none, and every player post, always passes.
local function WantsMyRole(entry)
	if entry.kind ~= "LFM" or not (entry.tank or entry.healer or entry.dps) then
		return true
	end
	local mine = MyRoles()
	if not mine then
		return true
	end
	return (mine.tank and entry.tank) or (mine.healer and entry.healer) or (mine.dps and entry.dps) or false
end
local selected = nil -- top level bucket key, nil for all
local visible = {}
local counts = {}
local bucketOrder = {}

local function Passes(entry)
	if not filters[entry.kind] then
		return false
	end
	if filters.fits and not FitsLevel(entry.bucket, entry) then
		return false
	end
	if filters.role and not WantsMyRole(entry) then
		return false
	end
	return true
end

-- Quests first, then dungeons, then raids, each by level.
local function BucketSort(a, b)
	local ba, bb = Parse.buckets[a], Parse.buckets[b]
	local ra = ba and (ba.quest and 0 or (ba.raid and 2 or 1)) or 1
	local rb = bb and (bb.quest and 0 or (bb.raid and 2 or 1)) or 1
	if ra ~= rb then
		return ra < rb
	end
	local la, lb = ba and ba.minLevel or 0, bb and bb.minLevel or 0
	if la ~= lb then
		return la < lb
	end
	return a < b
end

local function Gather()
	wipe(visible)
	wipe(counts)
	wipe(bucketOrder)
	local total = 0
	for i = #entries, 1, -1 do
		local entry = entries[i]
		if Passes(entry) then
			local top = TopBucket(entry.bucket)
			if not counts[top] then
				counts[top] = 0
				bucketOrder[#bucketOrder + 1] = top
			end
			counts[top] = counts[top] + 1
			total = total + 1
			if not selected or selected == top then
				visible[#visible + 1] = entry
			end
		end
	end
	sort(bucketOrder, BucketSort)
	return total
end

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------

local frame
local offset = 0

local function Whisper(entry)
	if _G.ChatFrameUtil and _G.ChatFrameUtil.SendTell then
		_G.ChatFrameUtil.SendTell(entry.sender)
	end
end

local function Remove(entry)
	byName[entry.sender] = nil
	for i = #entries, 1, -1 do
		if entries[i] == entry then
			tremove(entries, i)
			break
		end
	end
	Module:Refresh()
end

local function CanInvite()
	return not IsInGroup() or UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
end

local function Invite(entry)
	if _G.C_PartyInfo and _G.C_PartyInfo.InviteUnit then
		_G.C_PartyInfo.InviteUnit(entry.sender)
		entry.contacted = true
		Module:Refresh()
	end
end

-- ---------------------------------------------------------------------------
-- Alerts
-- ---------------------------------------------------------------------------

-- Watched buckets, kept for the account: { [bucket key] = true }.
local function IsWatched(key)
	local db = _G.KkthnxUIDB
	return key ~= nil and db ~= nil and type(db.lfgBoardWatch) == "table" and db.lfgBoardWatch[key] == true
end

local function SetWatched(key, on)
	local db = _G.KkthnxUIDB
	if not db then
		return
	end
	if on then
		if type(db.lfgBoardWatch) ~= "table" then
			db.lfgBoardWatch = {}
		end
		db.lfgBoardWatch[key] = true
	elseif type(db.lfgBoardWatch) == "table" then
		db.lfgBoardWatch[key] = nil
		if next(db.lfgBoardWatch) == nil then
			db.lfgBoardWatch = nil
		end
	end
end

local lastSound = 0

-- Only a post you can act on: a group asking for players while you have no
-- group, or a player asking for a group while you are in one and can invite.
function Alert(entry)
	-- Nothing inside a dungeon or raid, and nothing for a group already asked.
	if entry.contacted or not IsWatched(TopBucket(entry.bucket)) or IsInInstance() then
		return
	end
	local useful
	if entry.kind == "LFM" then
		useful = not IsInGroup()
	else
		useful = IsInGroup() and CanInvite()
	end
	if not useful then
		return
	end
	K.Print(format(L["Group Board: %s, %s %s. Type /kk lfg to see it."], NameText(entry), entry.kind, WhereText(entry)))
	-- One sound for a burst of posts.
	local now = GetTime()
	if now - lastSound > 10 then
		lastSound = now
		PlaySound(_G.SOUNDKIT and _G.SOUNDKIT.TELL_MESSAGE or 3081, "Master")
	end
end

local function OpenAlerts(owner)
	if not (_G.MenuUtil and _G.MenuUtil.CreateContextMenu) then
		return
	end
	_G.MenuUtil.CreateContextMenu(owner, function(_, root)
		if root.SetScrollMode then
			root:SetScrollMode(460)
		end
		root:CreateTitle(L["Alert me for"])
		-- Wings are covered by their parent. Only what fits your level is offered,
		-- plus anything already picked so it can be turned off.
		local keys = {}
		for key, bucket in pairs(Parse.buckets) do
			if not bucket.parent and (IsWatched(key) or FitsLevel(key)) then
				keys[#keys + 1] = key
			end
		end
		sort(keys, BucketSort)
		for _, key in ipairs(keys) do
			root:CreateCheckbox(Parse.buckets[key].name, function()
				return IsWatched(key)
			end, function()
				SetWatched(key, not IsWatched(key))
				Module:QueueRefresh()
			end)
		end
	end)
end

-- Asking a group to take you. With Whisper Request on, the chat box opens with
-- that text filled in for this dungeon, otherwise as an empty whisper. Either
-- way you press Enter yourself.
local function Ask(entry)
	local finder = K:GetModule("GroupFinder", true)
	local text = finder and finder.RequestText and finder.RequestText(WhereText(entry))
	local chat = _G.ChatFrameUtil
	if text and chat and chat.SendTellWithMessage then
		chat.SendTellWithMessage(entry.sender, text)
	else
		Whisper(entry)
	end
	entry.contacted = true
	Module:Refresh()
end

local function ActionOnClick(button)
	local entry = button:GetParent().entry
	if not entry then
		return
	end
	if entry.kind == "LFM" then
		Ask(entry)
	else
		Invite(entry)
	end
end

local function ActionOnEnter(button)
	local entry = button:GetParent().entry
	if not entry then
		return
	end
	local tip = _G.GameTooltip
	tip:SetOwner(button, "ANCHOR_RIGHT")
	if entry.kind == "LFM" then
		tip:AddLine(L["Ask to join"])
		tip:AddLine(C.GroupTools.FinderWhisper and L["Opens a whisper with your Whisper Request text. Press Enter to send it."] or L["Opens a whisper to them. Turn on Whisper Request to have the text filled in."], 1, 1, 1, true)
	else
		tip:AddLine(_G.INVITE or "Invite")
	end
	if entry.contacted then
		tip:AddLine(L["You already did this once."], K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	end
	tip:Show()
end

local function HideTooltip()
	_G.GameTooltip:Hide()
end

local function OpenMenu(row, entry)
	if not (_G.MenuUtil and _G.MenuUtil.CreateContextMenu) then
		return
	end
	_G.MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(entry.name)
		root:CreateButton(_G.WHISPER or "Whisper", function()
			Whisper(entry)
		end)
		root:CreateButton(_G.INVITE or "Invite", function()
			Invite(entry)
		end)
		root:CreateButton(L["Remove From Board"], function()
			Remove(entry)
		end)
		local friends = _G.C_FriendList
		if friends and friends.AddIgnore then
			root:CreateButton(_G.IGNORE_PLAYER or L["Ignore Player"], function()
				friends.AddIgnore(entry.sender)
				Remove(entry)
			end)
		end
		if Notes and C.GroupTools.PlayerNotes then
			root:CreateDivider()
			root:CreateButton(Notes.Get(entry.name) and L["Edit Note"] or L["Set Note"], function()
				Notes.Edit(entry.name)
			end)
		end
	end)
end

local function RowOnEnter(row)
	local entry = row.entry
	if not entry then
		return
	end
	row.hover:Show()
	local tip = _G.GameTooltip
	tip:SetOwner(row, "ANCHOR_RIGHT")
	tip:AddLine(NameText(entry))
	local bucket = Parse.buckets[entry.bucket]
	if bucket and bucket.quest then
		local level = entry.questLevel and (" (" .. entry.questLevel .. ")") or ""
		tip:AddLine(bucket.name .. ": " .. WhereText(entry) .. level, K.Colors.secondary[1], K.Colors.secondary[2], K.Colors.secondary[3])
	elseif bucket then
		local range = bucket.minLevel and (" (" .. bucket.minLevel .. "-" .. (bucket.maxLevel or bucket.minLevel) .. ")") or ""
		tip:AddLine(bucket.name .. range, K.Colors.secondary[1], K.Colors.secondary[2], K.Colors.secondary[3])
	end
	tip:AddLine(entry.text, 1, 1, 1, true)
	local note = Notes and Notes.Line(entry.name)
	if note then
		tip:AddLine(note, 1, 1, 1, true)
	end
	local ago = AgeText(GetTime() - entry.time)
	local line = entry.count > 1 and format(L["Posted %d times, last %s ago"], entry.count, ago) or format(L["Posted %s ago"], ago)
	if entry.channel then
		line = line .. "  " .. entry.channel
	end
	tip:AddLine(line, K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	tip:AddLine(L["Left-click to whisper. Right-click to invite, remove or set a note."], K.Colors.info[1], K.Colors.info[2], K.Colors.info[3])
	if entry.relation then
		tip:AddLine(entry.relation == "guild" and (_G.LFG_LIST_GUILD_MEMBER or L["Guild member"]) or (_G.LFG_LIST_FRIEND or L["Friend"]), K.Colors.positive[1], K.Colors.positive[2], K.Colors.positive[3])
	end
	tip:Show()
end

local function RowOnLeave(row)
	row.hover:Hide()
	_G.GameTooltip:Hide()
end

-- A quest, item or spell link in a post shows its own tooltip under the cursor.
-- Leaving it brings the post's tooltip back.
local LINK_TOOLTIP = { item = true, quest = true, spell = true, enchant = true }

local function RowOnHyperlinkEnter(row, link)
	if IsSecret(link) then
		return
	end
	local kind = link:match("^(%a+):")
	if not LINK_TOOLTIP[kind] then
		return
	end
	local tip = _G.GameTooltip
	tip:SetOwner(row, "ANCHOR_CURSOR")
	if pcall(tip.SetHyperlink, tip, link) then
		tip:Show()
	else
		tip:Hide()
	end
end

local function RowOnHyperlinkLeave(row)
	if row:IsMouseOver() then
		RowOnEnter(row)
	else
		RowOnLeave(row)
	end
end

local function RowOnClick(row, button)
	local entry = row.entry
	if not entry then
		return
	end
	if button == "RightButton" then
		OpenMenu(row, entry)
	else
		Whisper(entry)
	end
end

local function CreateRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(ROW_HEIGHT)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	-- Every other row is a shade lighter, so a long list reads across.
	local stripe = row:CreateTexture(nil, "BACKGROUND", nil, -1)
	stripe:SetAllPoints()
	stripe:SetColorTexture(K.Colors.raised[1], K.Colors.raised[2], K.Colors.raised[3], 0.3)
	stripe:Hide()
	row.stripe = stripe

	local hover = row:CreateTexture(nil, "BACKGROUND")
	hover:SetAllPoints()
	hover:SetColorTexture(K.Colors.raised[1], K.Colors.raised[2], K.Colors.raised[3], 0.8)
	hover:Hide()
	row.hover = hover

	local line = row:CreateTexture(nil, "BORDER")
	line:SetHeight(1)
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	line:SetColorTexture(K.Colors.line[1], K.Colors.line[2], K.Colors.line[3], 0.6)

	-- The top line's texts share one height and are centred in it, so their
	-- different font sizes and the icons sit on one line.
	row.kind = NewText(row, 11)
	row.kind:SetPoint("TOPLEFT", INSET, -2)
	row.kind:SetSize(KIND_WIDTH, LINE_HEIGHT)
	row.kind:SetJustifyH("LEFT")
	row.kind:SetJustifyV("MIDDLE")

	-- Ask on a group's post, Invite on a player's. One slot, so the columns to
	-- its left stay lined up whichever it shows.
	local action = CreateFrame("Button", nil, row)
	action:SetSize(ACTION_WIDTH, 20)
	action:SetPoint("RIGHT", -INSET, 0)
	if K.SkinButton then
		K.SkinButton(action)
	end
	action.label = NewText(action, 11)
	action.label:SetPoint("CENTER")
	action:SetScript("OnClick", ActionOnClick)
	action:SetScript("OnEnter", ActionOnEnter)
	action:SetScript("OnLeave", HideTooltip)
	row.action = action

	row.age = NewText(row, 11)
	row.age:SetPoint("TOPRIGHT", -(INSET + ACTION_WIDTH + 8), -2)
	if not ageWidth then
		ageWidth = AGE_WIDTH
		if row.age.GetUnboundedStringWidth then
			for _, sample in ipairs({ L["now"], "59m", "23h" }) do
				row.age:SetText(sample)
				ageWidth = max(ageWidth, ceil(row.age:GetUnboundedStringWidth()) + 2)
			end
		end
	end
	row.age:SetSize(ageWidth, LINE_HEIGHT)
	row.age:SetJustifyH("RIGHT")
	row.age:SetJustifyV("MIDDLE")
	Color(row.age, K.Colors.muted)

	row.where = NewText(row, 11)
	row.where:SetPoint("RIGHT", row.age, "LEFT", -8, 0)
	row.where:SetSize(WHERE_MIN, LINE_HEIGHT)
	row.where:SetJustifyH("RIGHT")
	row.where:SetJustifyV("MIDDLE")
	Color(row.where, K.Colors.secondary)

	row.name = NewText(row, 12)
	row.name:SetPoint("TOPLEFT", row.kind, "TOPRIGHT", 2, 0)
	row.name:SetPoint("RIGHT", row.where, "LEFT", -8, 0)
	row.name:SetHeight(LINE_HEIGHT)
	row.name:SetJustifyH("LEFT")
	row.name:SetJustifyV("MIDDLE")

	-- The message starts under the name and ends under the age.
	row.text = NewText(row, 11)
	row.text:SetPoint("BOTTOMLEFT", INSET + KIND_WIDTH + 2, 2)
	row.text:SetPoint("BOTTOMRIGHT", -(INSET + ACTION_WIDTH + 8), 2)
	row.text:SetHeight(LINE_HEIGHT)
	row.text:SetJustifyH("LEFT")
	row.text:SetJustifyV("MIDDLE")
	Color(row.text, K.Colors.muted)

	row:SetScript("OnEnter", RowOnEnter)
	row:SetScript("OnLeave", RowOnLeave)
	row:SetScript("OnClick", RowOnClick)
	row:SetHyperlinksEnabled(true)
	row:SetScript("OnHyperlinkEnter", RowOnHyperlinkEnter)
	row:SetScript("OnHyperlinkLeave", RowOnHyperlinkLeave)
	return row
end

-- Left-click shows a dungeon's posts, right-click turns its alerts on or off.
local function BucketOnClick(button, mouse)
	if mouse == "RightButton" then
		if button.key then
			SetWatched(button.key, not IsWatched(button.key))
			Module:Refresh()
			if button:IsMouseOver() then
				button:GetScript("OnEnter")(button)
			end
		end
		return
	end
	selected = button.key
	offset = 0
	Module:Refresh()
end

local function BucketOnEnter(button)
	local bucket = button.key and Parse.buckets[button.key]
	if not bucket then
		return
	end
	local tip = _G.GameTooltip
	tip:SetOwner(button, "ANCHOR_RIGHT")
	tip:AddLine(bucket.name)
	if bucket.minLevel then
		tip:AddLine(format(L["Levels %d-%d"], bucket.minLevel, bucket.maxLevel or bucket.minLevel), K.Colors.secondary[1], K.Colors.secondary[2], K.Colors.secondary[3])
	end
	if IsWatched(button.key) then
		tip:AddLine(L["Alerts on. Right-click to turn them off."], K.Colors.highlight[1], K.Colors.highlight[2], K.Colors.highlight[3])
	else
		tip:AddLine(L["Right-click to get an alert for new posts."], K.Colors.info[1], K.Colors.info[2], K.Colors.info[3])
	end
	tip:Show()
end

local function CreateBucketButton(parent)
	local button = CreateFrame("Button", nil, parent)
	button:SetHeight(BUCKET_HEIGHT)

	local back = button:CreateTexture(nil, "BACKGROUND")
	back:SetAllPoints()
	back:SetColorTexture(K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3], 0.25)
	back:Hide()
	button.selectedBack = back

	local hl = button:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(K.Colors.raised[1], K.Colors.raised[2], K.Colors.raised[3], 0.8)

	button.count = NewText(button, 11)
	button.count:SetPoint("RIGHT", -INSET, 0)
	button.count:SetJustifyH("RIGHT")
	Color(button.count, K.Colors.muted)

	button.label = NewText(button, 12)
	button.label:SetPoint("LEFT", INSET, 0)
	button.label:SetPoint("RIGHT", button.count, "LEFT", -INSET, 0)
	button.label:SetJustifyH("LEFT")

	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:SetScript("OnClick", BucketOnClick)
	button:SetScript("OnEnter", BucketOnEnter)
	button:SetScript("OnLeave", HideTooltip)
	return button
end

local function CreateToggle(parent, label, key, tooltip)
	local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	check:SetSize(20, 20)
	K.SkinCheckBox(check)
	check:SetChecked(filters[key])
	check:SetScript("OnClick", function(self)
		filters[key] = self:GetChecked() and true or false
		SaveFilter(key, filters[key])
		offset = 0
		Module:Refresh()
	end)
	local text = NewText(check, 12)
	text:SetPoint("LEFT", check, "RIGHT", 4, 0)
	text:SetText(label)
	check.label = text
	if tooltip then
		check:SetScript("OnEnter", function(self)
			local tip = _G.GameTooltip
			tip:SetOwner(self, "ANCHOR_BOTTOM")
			tip:AddLine(label)
			tip:AddLine(tooltip, 1, 1, 1, true)
			tip:Show()
		end)
		check:SetScript("OnLeave", HideTooltip)
	end
	return check
end

local function HeaderButton(parent, text)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetHeight(HEADER_BUTTON_HEIGHT)
	button:SetText(text)
	K.SkinButton(button)
	local label = button:GetFontString()
	K.SetFont(label, 11, "")
	button:SetWidth(label:GetStringWidth() + 20)
	return button
end

local function Inset(parent)
	local box = CreateFrame("Frame", nil, parent)
	K.CreateBackground(box, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.85)
	K.CreateBorder(box)
	return box
end

function Module:Build()
	frame = CreateFrame("Frame", "KKUI_LFGBoard", UIParent)
	frame:SetSize(WIDTH, HEIGHT)
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	K.CreateGradientBackground(frame, 0.96)
	K.CreateBorder(frame)
	frame:Hide()
	tinsert(_G.UISpecialFrames, "KKUI_LFGBoard")
	K.MakeWindowDraggable(frame, "LFGBoard", { "CENTER", UIParent, "CENTER", 0, 60 })

	local title = NewText(frame, 15)
	title:SetPoint("LEFT", frame, "TOPLEFT", PAD, -HEADER / 2)
	Color(title, K.Colors.accent)
	title:SetText(L["Group Board"])

	local sub = NewText(frame, 11)
	sub:SetPoint("LEFT", title, "RIGHT", 10, 0)
	sub:SetJustifyH("LEFT")
	Color(sub, K.Colors.muted)
	frame.sub = sub

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	K.SkinCloseButton(close)
	close:SetPoint("RIGHT", frame, "TOPRIGHT", -PAD, -HEADER / 2)

	local alerts = HeaderButton(frame, L["Alerts"])
	alerts:SetPoint("RIGHT", close, "LEFT", -GAP, 0)
	alerts:SetScript("OnClick", OpenAlerts)
	alerts:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(L["Alerts"])
		tip:AddLine(L["Pick dungeons to hear about. A new post for one prints a line in chat and plays a sound: groups asking for players while you have no group, and players asking for a group while you can invite."], 1, 1, 1, true)
		tip:Show()
	end)
	alerts:SetScript("OnLeave", HideTooltip)
	frame.alerts = alerts

	local join = HeaderButton(frame, format(L["Join %s"], LFGChannelName()))
	join:SetPoint("RIGHT", alerts, "LEFT", -GAP, 0)
	join:SetScript("OnClick", JoinLFGChannel)
	join:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(format(L["Join %s"], LFGChannelName()))
		tip:AddLine(L["Most group posts go to this channel, and new characters are not in it. Joining shows it in your main chat window, the same as typing /join."], 1, 1, 1, true)
		tip:Show()
	end)
	join:SetScript("OnLeave", HideTooltip)
	frame.join = join

	local side = Inset(frame)
	side:SetPoint("TOPLEFT", PAD, -HEADER)
	side:SetPoint("BOTTOMLEFT", PAD, PAD)
	side:SetWidth(SIDE_WIDTH)
	frame.side = side
	frame.buckets = {}

	LoadFilters()
	local lfm = CreateToggle(frame, "LFM", "LFM")
	lfm:SetPoint("TOPLEFT", side, "TOPRIGHT", GAP, 0)
	local lfg = CreateToggle(frame, "LFG", "LFG")
	lfg:SetPoint("LEFT", lfm.label, "RIGHT", 14, 0)
	local fits = CreateToggle(frame, L["Fits My Level"], "fits")
	fits:SetPoint("LEFT", lfg.label, "RIGHT", 14, 0)
	local role = CreateToggle(frame, L["My Role"], "role", L["Hide groups that ask only for roles you did not pick in the group finder. Groups that name no role stay."])
	role:SetPoint("LEFT", fits.label, "RIGHT", 14, 0)

	local list = Inset(frame)
	list:SetPoint("TOPLEFT", side, "TOPRIGHT", GAP, -LIST_TOP)
	list:SetPoint("BOTTOMRIGHT", -PAD, PAD)
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(_, delta)
		offset = offset - delta
		Module:Refresh()
	end)
	frame.list = list
	frame.rows = {}

	local empty = NewText(list, 12)
	empty:SetPoint("TOPLEFT", 16, -16)
	empty:SetPoint("BOTTOMRIGHT", -16, 16)
	empty:SetWordWrap(true)
	empty:SetJustifyH("CENTER")
	empty:SetJustifyV("MIDDLE")
	Color(empty, K.Colors.muted)
	frame.empty = empty

	local more = NewText(list, 11)
	more:SetPoint("BOTTOMRIGHT", -GAP, INSET)
	Color(more, K.Colors.muted)
	frame.more = more

	frame:SetScript("OnShow", function()
		Module:Refresh()
		Module.ticker = C_Timer.NewTicker(15, function()
			Module:QueueRefresh()
		end)
	end)
	frame:SetScript("OnHide", function()
		if Module.ticker then
			Module.ticker:Cancel()
			Module.ticker = nil
		end
	end)
end

local function LayoutBuckets(total)
	local side = frame.side
	local maxButtons = floor((SIDE_HEIGHT - INSET * 2) / BUCKET_HEIGHT)
	local index = 0
	local function Place(key, label, count, fits, watched)
		index = index + 1
		if index > maxButtons then
			return
		end
		local button = frame.buckets[index]
		if not button then
			button = CreateBucketButton(side)
			button:SetPoint("TOPLEFT", INSET, -INSET - (index - 1) * BUCKET_HEIGHT)
			button:SetPoint("RIGHT", -INSET, 0)
			frame.buckets[index] = button
		end
		button.key = key
		button.label:SetText(label)
		Color(button.label, watched and K.Colors.highlight or (fits and K.Colors.text or K.Colors.muted))
		button.count:SetText(count)
		button.selectedBack:SetShown(selected == key)
		button:Show()
	end
	Place(nil, _G.ALL or "All", total, true)
	for _, key in ipairs(bucketOrder) do
		local bucket = Parse.buckets[key]
		Place(key, bucket and bucket.name or key, counts[key], FitsLevel(key), IsWatched(key))
	end
	for i = index + 1, #frame.buckets do
		frame.buckets[i]:Hide()
	end
end

local function LayoutRows()
	local list = frame.list
	-- Room is kept under the rows for the "1-9 of 20" line.
	local perPage = max(1, floor((LIST_HEIGHT - INSET * 2 - LINE_HEIGHT) / ROW_HEIGHT))
	offset = max(0, min(offset, #visible - perPage))
	local now = GetTime()
	for i = 1, perPage do
		local row = frame.rows[i]
		local entry = visible[i + offset]
		if entry then
			if not row then
				row = CreateRow(list)
				row:SetPoint("TOPLEFT", INSET, -INSET - (i - 1) * ROW_HEIGHT)
				row:SetPoint("RIGHT", -INSET, 0)
				row.stripe:SetShown(i % 2 == 0)
				frame.rows[i] = row
			end
			row.entry = entry
			row.kind:SetText(entry.kind)
			Color(row.kind, entry.kind == "LFM" and K.Colors.positive or K.Colors.highlight)
			local tag = Notes and Notes.Tag(entry.name) or ""
			local name = NameText(entry)
			local roles, size = RoleMarkup(entry), SizeText(entry)
			if tag ~= "" then
				name = name .. " " .. tag
			end
			if roles ~= "" then
				name = name .. " " .. roles
			end
			if size ~= "" then
				name = name .. " " .. size
			end
			row.name:SetText(name)
			row.where:SetText(WhereText(entry))
			if row.where.GetUnboundedStringWidth then
				local room = max(TOP_LINE_ROOM - ageWidth - ceil(row.name:GetUnboundedStringWidth()) - 2, WHERE_MIN)
				local whereWidth = ceil(row.where:GetUnboundedStringWidth()) + 2
				local short = whereWidth > room and ShortWhereText(entry)
				if short then
					row.where:SetText(short)
					whereWidth = ceil(row.where:GetUnboundedStringWidth()) + 2
				end
				row.where:SetWidth(min(whereWidth, room))
			end
			row.age:SetText(AgeText(now - entry.time))
			row.text:SetText(entry.text)
			local asking = entry.kind == "LFM"
			if asking or CanInvite() then
				if asking then
					row.action.label:SetText(entry.contacted and L["Asked"] or L["Ask"])
				else
					row.action.label:SetText(entry.contacted and L["Invited"] or (_G.INVITE or "Invite"))
				end
				Color(row.action.label, entry.contacted and K.Colors.muted or K.Colors.text)
				row.action:Show()
			else
				row.action:Hide()
			end
			row:Show()
		elseif row then
			row.entry = nil
			row:Hide()
		end
	end
	for i = perPage + 1, #frame.rows do
		frame.rows[i].entry = nil
		frame.rows[i]:Hide()
	end
	if #visible > perPage then
		frame.more:SetText(format(L["%d-%d of %d"], offset + 1, min(offset + perPage, #visible), #visible))
	else
		frame.more:SetText("")
	end
end

function Module:Refresh()
	if not (frame and frame:IsShown()) then
		return
	end
	Prune(GetTime())
	if selected and not Parse.buckets[selected] then
		selected = nil
	end
	local total = Gather()
	if selected and not counts[selected] then
		selected = nil
		total = Gather()
	end
	LayoutBuckets(total)
	LayoutRows()

	local joined = InLFGChannel()
	frame.join:SetShown(not joined)
	frame.sub:SetPoint("RIGHT", joined and frame.alerts or frame.join, "LEFT", -8, 0)
	if joined then
		frame.sub:SetText(C.GroupTools.BoardSharedChannels and L["From LookingForGroup, General and Trade chat"] or L["From LookingForGroup chat"])
		Color(frame.sub, K.Colors.muted)
	else
		frame.sub:SetText(format(L["Not in %s"], LFGChannelName()))
		Color(frame.sub, K.Colors.highlight)
	end
	if #visible == 0 then
		if not joined and #entries == 0 then
			frame.empty:SetText(format(L["You are not in the %s channel, where most group posts go. Press Join at the top, or type /join %s."], LFGChannelName(), LFGChannelName()))
		elseif #entries == 0 then
			frame.empty:SetText(L["No group posts yet. Posts that name a dungeon or raid and say LFM or LFG show up here as people send them, even while this window is closed."])
		else
			frame.empty:SetText(L["No posts match these filters. Turn off Fits My Level or pick All to see more."])
		end
		frame.empty:Show()
	else
		frame.empty:Hide()
	end
end

-- Rows do not move under the cursor, so a queued redraw waits until it leaves
-- the list. The queue stays marked meanwhile, so only one wait runs.
local function RunQueued()
	if frame and frame:IsShown() and frame.list:IsMouseOver() then
		C_Timer.After(0.5, RunQueued)
		return
	end
	Module.refreshQueued = false
	Module:Refresh()
end

-- Many lines can arrive in one burst, so redraw once for all of them.
function Module:QueueRefresh()
	if self.refreshQueued or not (frame and frame:IsShown()) then
		return
	end
	self.refreshQueued = true
	C_Timer.After(0.25, RunQueued)
end

function Module:Toggle()
	if not C.GroupTools.BoardEnable then
		K.Print(L["The group board is off. Turn on Group Board in the Group Tools options."])
		return
	end
	if not frame then
		self:Build()
	end
	frame:SetShown(not frame:IsShown())
end

function K.ToggleLFGBoard()
	Module:Toggle()
end

-- A player note changed, so tags on the rows may have too.
function K.RefreshLFGBoard()
	Module:QueueRefresh()
end

_G.BINDING_NAME_KKUI_LFGBOARD = L["Toggle Group Board"]

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

-- Someone who joined your group is no longer looking.
local groupNames = {}

local function DropGroupMembers()
	if not IsInGroup() then
		return
	end
	wipe(groupNames)
	local raid = IsInRaid()
	local prefix = raid and "raid" or "party"
	for i = 1, raid and GetNumGroupMembers() or GetNumSubgroupMembers() do
		local name, surname = UnitName(prefix .. i)
		-- The notes module spells a name the way the board does, "First Surname",
		-- whether the surname comes apart or is already in the name.
		if Notes and Notes.NameOf then
			name = Notes.NameOf(name, surname)
		elseif type(name) == "string" and not IsSecret(name) then
			if type(surname) == "string" and not IsSecret(surname) and surname ~= "" then
				name = name .. " " .. surname
			end
		else
			name = nil
		end
		if name then
			groupNames[name] = true
		end
	end
	local removed = false
	for i = #entries, 1, -1 do
		local entry = entries[i]
		if groupNames[entry.name] then
			byName[entry.sender] = nil
			tremove(entries, i)
			removed = true
		end
	end
	if removed then
		Module:QueueRefresh()
	end
end

local function OnActivities()
	if ReadActivities() then
		Module:QueueRefresh()
	end
end

function Module:OnEnable()
	if not C.GroupTools.BoardEnable or not Parse then
		-- Posts saved while the board was on are stale by the time it is back on.
		local db = _G.KkthnxUIDB
		if db then
			db.lfgBoard = nil
		end
		return
	end
	playerGUID = UnitGUID("player")
	ReadActivities()
	RestoreEntries()
	self:RegisterEvent("PLAYER_LOGOUT", SaveEntries)
	-- Joining or leaving a channel changes the header and the empty text.
	self:RegisterEvent("CHAT_MSG_CHANNEL_NOTICE", function()
		Module:QueueRefresh()
	end)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", OnActivities)
	self:RegisterEvent("LFG_LIST_AVAILABILITY_UPDATE", OnActivities)
	self:RegisterEvent("GROUP_ROSTER_UPDATE", DropGroupMembers)
	self:RegisterEvent("PLAYER_LEVEL_UP", function()
		Module:QueueRefresh()
	end)
	self:RegisterEvent("CHAT_MSG_CHANNEL", OnChannelMessage)
end
