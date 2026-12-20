--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/MicroInfo.lua
	Purpose:
		What the guild and social buttons show. The guild button carries the
		number of members online, and both open a list on hover: who is on, their
		class, level, zone and status, sorted by clicking a heading. Left-click
		whispers, right-click invites.

		The social button is the one the game puts by the chat window (it has no
		place in this client's micro menu). It already shows its own count.

		The lists are only read while they are open. During a boss fight the game
		hides chat and community names from addons, so the last list stays up.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("MicroInfo")

local _G = _G
local concat = table.concat
local format = string.format
local ipairs = ipairs
local sort = table.sort
local wipe = wipe

local BNGetNumFriends = BNGetNumFriends
local C_BattleNet = C_BattleNet
local C_FriendList = C_FriendList
local C_GuildInfo = C_GuildInfo
local C_PartyInfo = C_PartyInfo
local CreateFrame = CreateFrame
local GetGuildInfo = GetGuildInfo
local GetGuildRosterInfo = GetGuildRosterInfo
local GetNumGuildMembers = GetNumGuildMembers
local GetQuestDifficultyColor = GetQuestDifficultyColor
local GetRealZoneText = GetRealZoneText
local IsInGuild = IsInGuild

local Panel = K.InfoPanel
local IsReadable = K.IsReadable

-- nil for anything the game is hiding, so nothing below compares a secret.
local function Read(value)
	if IsReadable(value) then
		return value
	end
end

-- ---------------------------------------------------------------------------
-- Shared by both lists
-- ---------------------------------------------------------------------------

local function LevelText(level)
	if not level or level <= 0 then
		return ""
	end
	local color = GetQuestDifficultyColor(level)
	return K.RGBToHex(color.r, color.g, color.b) .. level .. "|r"
end

-- Your own zone stands out, those are the people you can meet up with.
local function ZoneText(zone, here)
	if not zone or zone == "" then
		return ""
	end
	return K.ColorText(zone == here and "positive" or "muted", zone)
end

local function StatusText(away, busy)
	if busy then
		return " " .. K.ColorText("negative", _G.CHAT_FLAG_DND or "<DND>")
	elseif away then
		return " " .. K.ColorText("warning", _G.CHAT_FLAG_AFK or "<AFK>")
	end
	return ""
end

local function Whisper(name)
	Panel.Close()
	_G.ChatFrameUtil.SendTell(name)
end

-- Entries with a missing value go last, and the name settles a tie, so the
-- order never jumps between two refreshes.
local function Sorter(key, high)
	return function(a, b)
		local x, y = a[key], b[key]
		if x ~= y then
			if x == nil then
				return false
			elseif y == nil then
				return true
			elseif high then
				return x > y
			end
			return x < y
		end
		return (a.name or "") < (b.name or "")
	end
end

-- ---------------------------------------------------------------------------
-- Guild
-- ---------------------------------------------------------------------------

local Guild = {
	width = 468,
	maxRows = 18,
	sort = "zoneOrder",
	columns = {
		{ key = "level", x = 16, width = 24, justify = "RIGHT", label = L["Lvl"] },
		{ key = "name", x = 48, width = 176, label = L["Name"] },
		{ key = "zoneOrder", x = 232, width = 136, label = L["Zone"] },
		{ key = "rankIndex", x = 374, width = 94, label = L["Rank"] },
	},
}

local roster = {}
local guildTotal, guildOnline = 0, 0

local guildSorters = {
	level = Sorter("level", true),
	name = Sorter("name"),
	zoneOrder = Sorter("zoneOrder"),
	rankIndex = Sorter("rankIndex"),
}

function Guild:SetSort(key)
	self.sort = key
end

local function ReadRoster()
	if K.ChatLocked() then
		return
	end
	wipe(roster)
	local here = Read(GetRealZoneText())
	local total = GetNumGuildMembers() or 0
	for i = 1, total do
		local name, rank, rankIndex, level, _, zone, note, officerNote, online, status, class = GetGuildRosterInfo(i)
		name = Read(name)
		if name and Read(online) then
			zone = Read(zone)
			status = Read(status)
			roster[#roster + 1] = {
				name = name,
				rank = Read(rank),
				rankIndex = Read(rankIndex),
				level = Read(level),
				zone = zone,
				-- Your own zone first, then the rest by name.
				zoneOrder = zone and (zone == here and "" or zone) or nil,
				note = Read(note),
				officerNote = Read(officerNote),
				away = status == 1,
				busy = status == 2,
				class = Read(class),
			}
		end
	end
end

-- The message of the day can only be asked for by the game's own code, but it is
-- sent around in an event at login. It is kept, because a reload sends nothing.
local function KeptMotd()
	local kept = K.DB and K.DB.guildMotd
	local guild = Read((GetGuildInfo("player")))
	if kept and guild and kept.guild == guild and kept.text ~= "" then
		return kept.text
	end
end

local function NoteDetail(entry)
	local parts = {}
	if entry.note and entry.note ~= "" then
		parts[1] = entry.note
	end
	if entry.officerNote and entry.officerNote ~= "" then
		parts[#parts + 1] = K.ColorText("highlight", entry.officerNote)
	end
	return #parts > 0 and concat(parts, "  ") or nil
end

local function GuildClick(button, line)
	if button == "RightButton" then
		C_PartyInfo.InviteUnit(line.entry.name)
	else
		Whisper(line.entry.name)
	end
end

function Guild:Build(panel)
	ReadRoster()
	sort(roster, guildSorters[self.sort])
	local guild, rank = GetGuildInfo("player")
	panel:SetTitle(Read(guild), format(L["%d of %d online"], guildOnline, guildTotal))
	panel:SetNote(KeptMotd())
	panel:SetHint(L["Left-click to whisper, right-click to invite"])
	local here, me = Read(GetRealZoneText()), K.PlayerFullName()
	for _, entry in ipairs(roster) do
		panel:Row({
			entry = entry,
			onClick = entry.name ~= me and GuildClick or nil,
			detail = NoteDetail(entry),
			icon = { class = entry.class },
			cells = {
				LevelText(entry.level),
				K.ClassColorText(entry.class, entry.name) .. StatusText(entry.away, entry.busy),
				ZoneText(entry.zone, here),
				K.ColorText(entry.rank == Read(rank) and "secondary" or "muted", entry.rank or ""),
			},
		})
	end
end

-- The server sends the roster again only when asked, and at most every ten
-- seconds.
local function AskRoster()
	if C.MicroInfo.Guild and IsInGuild() then
		C_GuildInfo.GuildRoster()
	end
end

function Guild:OnOpen()
	AskRoster()
end

-- ---------------------------------------------------------------------------
-- The number on the guild button
-- ---------------------------------------------------------------------------

local badge

local function CreateBadge(button)
	badge = CreateFrame("Frame", nil, button)
	badge:SetAllPoints()
	badge:SetFrameLevel(button:GetFrameLevel() + 2)
	local shade = badge:CreateTexture(nil, "ARTWORK")
	shade:SetPoint("BOTTOMLEFT")
	shade:SetPoint("BOTTOMRIGHT")
	shade:SetPoint("TOP", button, "CENTER", 0, 2)
	shade:SetColorTexture(1, 1, 1)
	shade:SetGradient("VERTICAL", _G.CreateColor(0, 0, 0, 0.85), _G.CreateColor(0, 0, 0, 0))
	badge.text = badge:CreateFontString(nil, "OVERLAY")
	K.SetFont(badge.text, 11, "OUTLINE")
	K.ShrinkToAskedSize(badge.text, 11)
	badge.text:SetPoint("BOTTOM", 0, 2)
	local color = K.Colors.highlight
	badge.text:SetTextColor(color[1], color[2], color[3])
end

local function UpdateGuild()
	local button = _G.GuildMicroButton
	if not button then
		return
	end
	local total, online = GetNumGuildMembers()
	guildTotal, guildOnline = Read(total) or 0, Read(online) or 0
	local show = C.MicroInfo.Guild and IsInGuild() and guildOnline > 0
	if show and not badge then
		CreateBadge(button)
	end
	if badge then
		badge:SetShown(show)
		badge.text:SetText(guildOnline)
	end
	Panel.Refresh(Guild)
end

-- ---------------------------------------------------------------------------
-- Friends
-- ---------------------------------------------------------------------------

local Friends = {
	width = 498,
	maxRows = 18,
	-- The faction crest goes between the level and the name.
	crestX = 48,
	columns = {
		{ x = 16, width = 24, justify = "RIGHT" },
		{ x = 66, width = 264 },
		{ x = 338, width = 160 },
	},
}
-- Outside WoW Forever there is no level, so the name follows the icon.
local ELSEWHERE = {
	{ x = 20, width = 310 },
	{ x = 338, width = 160 },
}

local APP_CLIENTS = { App = true, BSAp = true, CLNT = true }

local function IsForever(game)
	local project = Read(game.wowProjectID)
	return Read(game.clientProgram) == _G.BNET_CLIENT_WOW and (project == nil or project == _G.WOW_PROJECT_ID) and Read(game.characterName) ~= nil and game.characterName ~= ""
end

-- A friend can have several games open. Someone playing here is listed here,
-- whichever of their games is in front.
local function PickGame(index, info)
	local game = info.gameAccountInfo
	if not game or IsForever(game) then
		return game
	end
	for i = 1, C_BattleNet.GetFriendNumGameAccounts(index) or 0 do
		local other = C_BattleNet.GetFriendGameAccountInfo(index, i)
		if other and Read(other.isOnline) and IsForever(other) then
			return other
		end
	end
	return game
end

local function AccountName(info)
	local name = Read(info.accountName)
	if name and name ~= "" then
		return name
	end
	-- Without one, the BattleTag less its number.
	return ((Read(info.battleTag) or ""):gsub("#.*$", ""))
end

local function ReadBattleNet(here, elsewhere, app, seen)
	local count = BNGetNumFriends() or 0
	for i = 1, count do
		local info = C_BattleNet.GetFriendAccountInfo(i)
		local game = info and PickGame(i, info)
		if game and Read(game.isOnline) then
			local entry = {
				-- The account name is a protected code that cannot be compared, the
				-- BattleTag can.
				name = Read(info.battleTag) or "",
				account = AccountName(info),
				accountRaw = info.accountName,
				note = Read(info.note),
				message = Read(info.customMessage),
				favorite = Read(info.isFavorite) and 0 or 1,
				away = Read(info.isAFK) or Read(game.isGameAFK),
				busy = Read(info.isDND) or Read(game.isGameBusy),
				client = Read(game.clientProgram),
				presence = Read(game.richPresence),
			}
			if IsForever(game) then
				entry.character = game.characterName
				entry.class = K.ClassFileFromName(Read(game.classFilename) or Read(game.className))
				entry.level = Read(game.characterLevel)
				-- "Horde" or "Alliance" in every language.
				entry.faction = Read(game.factionName)
				entry.zone = Read(game.areaName)
				entry.gameID = game.gameAccountID
				entry.guid = Read(game.playerGuid)
				if entry.guid then
					seen[entry.guid] = true
				end
				here[#here + 1] = entry
			elseif APP_CLIENTS[entry.client or "App"] then
				app[#app + 1] = entry
			else
				elsewhere[#elsewhere + 1] = entry
			end
		end
	end
	return count
end

local function ReadCharacters(here, seen)
	if C_FriendList.IsLegacyFriendSystemEnabled and not C_FriendList.IsLegacyFriendSystemEnabled() then
		return 0
	end
	local count = C_FriendList.GetNumFriends() or 0
	for i = 1, count do
		local info = C_FriendList.GetFriendInfoByIndex(i)
		local name = info and Read(info.name)
		local guid = info and Read(info.guid)
		-- Somebody who is also a Battle.net friend is in the list already.
		if name and Read(info.connected) and not (guid and seen[guid]) then
			here[#here + 1] = {
				name = name,
				character = name,
				class = K.ClassFileFromName(Read(info.className)),
				level = Read(info.level),
				zone = Read(info.area),
				note = Read(info.notes),
				favorite = 1,
				away = Read(info.afk),
				busy = Read(info.dnd),
			}
		end
	end
	return count
end

local function FriendClick(button, line)
	local entry = line.entry
	if button == "RightButton" then
		if not entry.character then
			return
		elseif not entry.gameID then
			C_PartyInfo.InviteUnit(entry.name)
		elseif entry.guid and _G.GetDisplayedInviteType and _G.GetDisplayedInviteType(entry.guid) == "REQUEST_INVITE" then
			-- They are in a group already, so ask to join it.
			_G.BNRequestInviteFriend(entry.gameID)
		else
			C_BattleNet.InviteFriend(entry.gameID)
		end
	elseif entry.accountRaw then
		Panel.Close()
		_G.ChatFrameUtil.SendBNetTell(entry.accountRaw)
	else
		Whisper(entry.name)
	end
end

local function FriendDetail(entry)
	local parts = {}
	if entry.note and entry.note ~= "" then
		parts[1] = entry.note
	end
	if entry.message and entry.message ~= "" then
		parts[#parts + 1] = K.ColorText("info", entry.message)
	end
	return #parts > 0 and concat(parts, "  ") or nil
end

local function AddFriends(panel, title, list, zone)
	if #list == 0 then
		return
	end
	sort(list, Sorter("order"))
	panel:Section(title, #list)
	for _, entry in ipairs(list) do
		local who, where = entry.account, entry.presence
		if entry.character then
			local character = K.ClassColorText(entry.class, entry.character)
			who = entry.account and (entry.account .. " " .. K.ColorText("muted", "(") .. character .. K.ColorText("muted", ")")) or character
			where = ZoneText(entry.zone, zone)
		elseif where then
			where = K.ColorText("muted", where)
		end
		who = who .. StatusText(entry.away, entry.busy)
		-- The heading says they are in the app, their row need not.
		local inApp = not entry.character and APP_CLIENTS[entry.client or "App"]
		panel:Row({
			entry = entry,
			onClick = FriendClick,
			detail = FriendDetail(entry),
			faction = entry.faction,
			dim = inApp,
			icon = { class = entry.class, client = entry.client or "App" },
			columns = not entry.character and ELSEWHERE or nil,
			cells = entry.character and { LevelText(entry.level), who, where or "" } or { who, not inApp and where or "" },
		})
	end
end

function Friends:Build(panel)
	local here, elsewhere, app, seen = {}, {}, {}, {}
	local total = ReadBattleNet(here, elsewhere, app, seen)
	total = total + ReadCharacters(here, seen)
	local zone = Read(GetRealZoneText())
	for _, list in ipairs({ here, elsewhere, app }) do
		for _, entry in ipairs(list) do
			-- Favourites first, then people in your zone.
			entry.order = entry.favorite * 2 + ((zone and entry.zone == zone) and 0 or 1)
		end
	end

	self.name = _G.MicroButtonTooltipText and _G.MicroButtonTooltipText(_G.SOCIAL_BUTTON or "", "TOGGLESOCIAL")
	local online = #here + #elsewhere + #app
	panel:SetTitle(L["Friends"], format(L["%d of %d online"], online, total))
	panel:SetHint(L["Left-click to whisper, right-click to invite"])
	if online == 0 then
		panel:Pair(total == 0 and L["Your friends list is empty."] or L["No friends are online."])
		return
	end
	AddFriends(panel, L["Playing WoW Forever"], here, zone)
	AddFriends(panel, L["In another game"], elsewhere, zone)
	AddFriends(panel, L["In the Battle.net app"], app, zone)
end

local function FriendsChanged()
	if Panel.IsOpen(Friends) then
		K.Coalesce("MicroInfoFriends", 0.5, function()
			Panel.Refresh(Friends)
		end)
	end
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

-- The option handler: the number appears or goes at once, the panels check their
-- option each time the mouse comes over.
function Module:Refresh()
	Panel.Close()
	AskRoster()
	UpdateGuild()
end

function Module:OnEnable()
	local guild = _G.GuildMicroButton
	if guild then
		Panel.Attach(guild, Guild, function(button)
			-- A disabled button's own tooltip says why it is.
			return C.MicroInfo.Guild and IsInGuild() and button:IsEnabled()
		end)
		self:RegisterEvent("GUILD_ROSTER_UPDATE", function(_, _, canAsk)
			K.Coalesce("MicroInfoGuild", 0.5, UpdateGuild)
			-- true means the server has something newer.
			if Read(canAsk) then
				K.Coalesce("MicroInfoGuildAsk", 10, AskRoster)
			end
		end)
		self:RegisterEvent("PLAYER_GUILD_UPDATE", function()
			K.Coalesce("MicroInfoGuild", 0.5, UpdateGuild)
		end)
		self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
			AskRoster()
			UpdateGuild()
		end)
	end

	local social = _G.QuickJoinToastButton
	if social then
		Panel.Attach(social, Friends, function(button)
			-- While it announces a group to join, that is what its tooltip is about.
			return C.MicroInfo.Friends and button:IsEnabled() and not button.displayedToast
		end)
		for _, event in ipairs({ "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_ACCOUNT_OFFLINE", "BN_FRIEND_LIST_SIZE_CHANGED" }) do
			self:RegisterEvent(event, FriendsChanged)
		end
	end
end

local MOTD_TRIES = 10

-- Registered while the file loads: the game can send this before PLAYER_LOGIN.
local motd = CreateFrame("Frame")
motd:RegisterEvent("GUILD_MOTD")
motd:SetScript("OnEvent", function(_, _, text)
	text = Read(text)
	if not text then
		return
	end
	-- The guild's name can come later than its message, and the message is sent once.
	local tries = 0
	local function Keep()
		local guild = Read((GetGuildInfo("player")))
		tries = tries + 1
		if guild and K.DB then
			K.DB.guildMotd = { guild = guild, text = text }
			Panel.Refresh(Guild)
		elseif tries < MOTD_TRIES then
			K.Coalesce("MicroInfoMotd", 2, Keep)
		end
	end
	K.Coalesce("MicroInfoMotd", 2, Keep)
end)
