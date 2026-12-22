--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/GroupFinder.lua
	Purpose:
		Small additions to the game's group finder (Blizzard_GroupFinder_VanillaStyle).

		Rows. The game shows a level only for solo players and always in grey.
		Group rows get the leader's level too, and every level takes the
		difficulty colour against yours, so a fitting group stands out. The
		activity line gains a short tag for friends or guild members in the group,
		a Note tag when you keep a note on the leader, and how long ago the
		listing went up.

		Whisper text. Send Message on a group can fill in a short request built
		from your level, class, role and the group's activity. It only fills the
		chat box, you still press Enter to send it.

		Rules kept on Blizzard frames:
			- Post hooks only (hooksecurefunc, HookScript).
			- No fields written on Blizzard frames.
			- The result list itself is never changed. The search call is a
			  restricted action, and a list rebuilt by addon code would sit in the
			  same frame the search button reads from.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("GroupFinder")

local _G = _G
local floor = math.floor
local format = string.format
local gsub = string.gsub
local ipairs = ipairs
local pairs = pairs
local tconcat = table.concat
local tostring = tostring
local wipe = wipe

local C_LFGList = C_LFGList
local GetCreatureDifficultyColor = GetCreatureDifficultyColor
local UnitClass = UnitClass
local UnitLevel = UnitLevel
local hooksecurefunc = hooksecurefunc

local IsSecret = K.IsSecret

local AGE_COLOR = "|cff9d9d9d"
local SOCIAL_COLOR = K.RGBToHex(K.Colors.jade[1], K.Colors.jade[2], K.Colors.jade[3])
local ROOM_COLOR = K.RGBToHex(K.Colors.highlight[1], K.Colors.highlight[2], K.Colors.highlight[3])

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------

-- The same test the game uses to grey out a row that no longer matches the
-- activity filter, so our colours never brighten a row it dimmed.
local function MatchesFilters(info)
	local dropdown = _G.LFGBrowseFrame and _G.LFGBrowseFrame.ActivityDropdown
	if not (dropdown and dropdown.selectedValues and #dropdown.selectedValues > 0) then
		return true
	end
	for _, activityID in ipairs(info.activityIDs) do
		if dropdown:ValueIsSelected(activityID) then
			return true
		end
	end
	return false
end

local function ColorLevel(fontString, level)
	local color = GetCreatureDifficultyColor and GetCreatureDifficultyColor(level)
	if color then
		fontString:SetTextColor(color.r, color.g, color.b)
	end
end

-- "new", "12m", "3h". Listings live for hours at most, so days never show.
local function FormatAge(seconds)
	if IsSecret(seconds) or not seconds then
		return nil
	end
	if seconds < 60 then
		return _G.NEW or "New"
	elseif seconds < 3600 then
		return format("%dm", floor(seconds / 60))
	end
	return format("%dh", floor(seconds / 3600))
end

-- The player's roles from the group finder's own role picker, or nil.
local function MyRoles()
	local api = _G.C_LFGListRoles
	return api and api.GetRoles and api.GetRoles() or nil
end

-- The game expects one tank, one healer and three damage in a five player
-- group (the same numbers its own browse panel uses), so what is missing from
-- a five player listing is known. Larger groups have no fixed mix.
local EXPECTED = { TANK = 1, HEALER = 1, DAMAGER = 3 }
local ROLE_KEY = { tank = "TANK", healer = "HEALER", dps = "DAMAGER" }

local function HasRoomForMe(resultID, info)
	if info.numMembers >= 5 then
		return false
	end
	local activity = info.activityIDs[1] and C_LFGList.GetActivityInfoTable(info.activityIDs[1])
	if not activity or activity.maxNumPlayers ~= 5 then
		return false
	end
	local roles = MyRoles()
	local counts = roles and C_LFGList.GetSearchResultMemberCounts(resultID)
	if not counts then
		return false
	end
	for role, key in pairs(ROLE_KEY) do
		local have = counts[key]
		if roles[role] and not IsSecret(have) and have and have < EXPECTED[key] then
			return true
		end
	end
	return false
end

local tagParts = {}

local function ActivityTag(resultID, info)
	wipe(tagParts)
	if info.numMembers > 1 and HasRoomForMe(resultID, info) then
		tagParts[#tagParts + 1] = ROOM_COLOR .. L["Room for you"] .. "|r"
	end
	local notes = K.PlayerNotes
	local leader = info.leaderName
	if notes and not IsSecret(leader) and leader then
		local tag = notes.Tag(leader)
		if tag ~= "" then
			tagParts[#tagParts + 1] = tag
		end
	end
	local friends = (info.numCharFriends or 0) + (info.numBNetFriends or 0)
	if friends > 0 then
		tagParts[#tagParts + 1] = SOCIAL_COLOR .. (_G.FRIENDS or "Friends") .. " " .. friends .. "|r"
	end
	local guild = info.numGuildMates or 0
	if guild > 0 then
		tagParts[#tagParts + 1] = SOCIAL_COLOR .. (_G.GUILD or "Guild") .. " " .. guild .. "|r"
	end
	local age = FormatAge(info.age)
	if age then
		tagParts[#tagParts + 1] = AGE_COLOR .. age .. "|r"
	end
	if #tagParts == 0 then
		return nil
	end
	return tconcat(tagParts, "  ")
end

local function UpdateRow(row)
	if not C.GroupTools.FinderRows then
		return
	end
	local resultID = row.resultID
	local info = resultID and C_LFGList.GetSearchResultInfo(resultID)
	-- During a boss fight the game hides every listing from addons, all of its
	-- fields at once. Comparing any of them would error, so the row is left as
	-- the game drew it.
	if not info or IsSecret(info.numMembers) or IsSecret(info.isDelisted) or info.hasSelf then
		return
	end
	local dimmed = info.isDelisted or not MatchesFilters(info)
	local isSolo = info.numMembers == 1

	if not isSolo then
		local leader = C_LFGList.GetSearchResultLeaderInfo(resultID)
		local level = leader and leader.level
		if not IsSecret(level) and level and row.Level then
			row.Level:SetText((_G.LEVEL_ABBR or "Lvl") .. " " .. level)
			row.Level:Show()
			-- The game sizes the name for a row with no level, so give the level its
			-- room back and keep the new player icon from sitting on top of it.
			local room = (row.NameMaxWidth or 200) - row.Level:GetStringWidth() - 4
			if info.newPlayerFriendly and row.NewPlayerFriendlyIcon then
				room = room - row.NewPlayerFriendlyIcon:GetWidth() - 2
			end
			if row.DiscordIcon and row.DiscordIcon:IsShown() then
				room = room - row.DiscordIcon:GetWidth() - 4
			end
			if row.Name:GetWidth() > room then
				row.Name:SetWidth(room)
			end
			if info.newPlayerFriendly and row.NewPlayerFriendlyIcon then
				row.NewPlayerFriendlyIcon:SetPoint("LEFT", row.Level, "RIGHT", 2, 0)
			end
			if not dimmed then
				ColorLevel(row.Level, level)
			end
		end
	elseif not dimmed and row.Level and row.Level:IsShown() then
		local member = C_LFGList.GetSearchResultPlayerInfo(resultID, 1)
		local level = member and member.level
		if not IsSecret(level) and level then
			ColorLevel(row.Level, level)
		end
	end

	local activity = row.ActivityName
	local tag = activity and not dimmed and ActivityTag(resultID, info)
	if tag then
		local text = activity:GetText()
		if not IsSecret(text) and text then
			activity:SetText(text .. "  " .. tag)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Whisper text
-- ---------------------------------------------------------------------------

local function RoleText()
	local roles = MyRoles()
	if not roles then
		return ""
	end
	local names = {}
	if roles.tank then
		names[#names + 1] = _G.TANK or "Tank"
	end
	if roles.healer then
		names[#names + 1] = _G.HEALER or "Healer"
	end
	if roles.dps then
		names[#names + 1] = _G.DAMAGER or "Damage"
	end
	return tconcat(names, "/"):lower()
end

local function Contains(list, value)
	for _, item in ipairs(list) do
		if item == value then
			return true
		end
	end
	return false
end

-- The activity the request is about. One activity is named as is. A group
-- listing several is named by the first one you also listed for, otherwise by
-- its first.
local function ActivityText(info)
	local ids = info.activityIDs
	local pick = ids[1]
	local active = C_LFGList.GetActiveEntryInfo and C_LFGList.GetActiveEntryInfo()
	if active and active.activityIDs then
		for _, mine in ipairs(active.activityIDs) do
			if Contains(ids, mine) then
				pick = mine
				break
			end
		end
	end
	local activity = pick and C_LFGList.GetActivityInfoTable(pick)
	if not activity then
		return ""
	end
	if _G.LFGUtil_GetActivityInfoName then
		return _G.LFGUtil_GetActivityInfoName(activity) or ""
	end
	return activity.fullName or ""
end

-- A % in a replacement means a capture to gsub, so values are escaped first.
local function Literal(value)
	return (gsub(value or "", "%%", "%%%%"))
end

-- Fill the placeholders, then tidy the gaps an empty one leaves behind.
function Module.BuildWhisper(template, level, class, role, activity)
	local text = template
	text = gsub(text, "{level}", Literal(level))
	text = gsub(text, "{class}", Literal(class))
	text = gsub(text, "{role}", Literal(role))
	text = gsub(text, "{activity}", Literal(activity))
	text = gsub(text, "  +", " ")
	text = gsub(text, " ([%.,%?!])", "%1")
	text = gsub(text, "^ +", "")
	text = gsub(text, " +$", "")
	return text
end

-- The filled in request for an activity name, or nil when the option is off or
-- the text is empty.
function Module.RequestText(activity)
	local template = C.GroupTools.FinderWhisper and C.GroupTools.FinderWhisperText
	if not template or template == "" then
		return nil
	end
	local text = Module.BuildWhisper(template, tostring(UnitLevel("player")), (UnitClass("player")), RoleText(), activity)
	return text ~= "" and text or nil
end

local function OnSendMessage()
	if not C.GroupTools.FinderWhisper then
		return
	end
	local browse = _G.LFGBrowseFrame
	local selection = browse and browse.selectionBehavior
	local selected = selection and selection:HasSelection() and selection:GetSelectedElementData()[1]
	local resultID = selected and selected.data and selected.data.resultID
	local info = resultID and C_LFGList.GetSearchResultInfo(resultID)
	-- Solo rows are players looking for a group, a request to join them makes no
	-- sense, so the plain whisper the game opened is left alone.
	-- Secret during a boss fight, the leader's name too, and a whisper to a
	-- secret name is refused.
	if not info or IsSecret(info.numMembers) or IsSecret(info.leaderName) or info.numMembers <= 1 or not info.leaderName then
		return
	end
	local text = Module.RequestText(ActivityText(info))
	if text then
		_G.ChatFrameUtil.SendTellWithMessage(info.leaderName, text)
	end
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

-- Both are always hooked and read their own option, so they switch at once.
local function Install()
	if _G.LFGBrowseSearchEntry_Update then
		hooksecurefunc("LFGBrowseSearchEntry_Update", UpdateRow)
	end
	local button = _G.LFGBrowseFrame and _G.LFGBrowseFrame.SendMessageButton
	if button and _G.ChatFrameUtil and _G.ChatFrameUtil.SendTellWithMessage then
		button:HookScript("OnClick", OnSendMessage)
	end
end

function Module:OnEnable()
	if self.installed then
		return
	end
	self.installed = true
	if _G.EventUtil and _G.EventUtil.ContinueOnAddOnLoaded then
		_G.EventUtil.ContinueOnAddOnLoaded("Blizzard_GroupFinder_VanillaStyle", Install)
	end
end
