--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/SocialColors.lua
	Purpose:
		Class-colored player names and difficulty-colored levels in the Friends
		list (WoW and Battle.net friends) and the /who results. The guild roster
		lives in Communities on Forever, which colors names by class on its own.

		Colors come from K.ClassColors, so a name reads the same shade as on the
		unit frames and nameplates. Every hook target is checked, so the module
		stays quiet where a frame or API is missing.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("SocialColors")

local _G = _G
local setmetatable = setmetatable
local format = string.format

local RGBToHex = K.RGBToHex
local Colors = K.Colors

local GetAreaText = GetAreaText
local GetGuildInfo = GetGuildInfo
local UnitRace = UnitRace
local GetQuestDifficultyColor = GetQuestDifficultyColor
local C_FriendList = C_FriendList
local C_BattleNet = C_BattleNet

local WHITE = "|cffffffff"
-- Flags a friend or guildmate who shares your zone or guild.
local JADE = RGBToHex(Colors.jade[1], Colors.jade[2], Colors.jade[3])
local ONLINE_JADE = JADE .. "%s|r"

local function ShouldShow()
	return C.Skins and C.Skins.SocialColors
end

-- Colors

-- Takes a class token or a localized class name.
local function ClassColorStr(class)
	return K.ClassColorHex(K.ClassFileFromName(class))
end

-- As r, g, b for SetTextColor. Falls back to white.
local function ClassColorRGB(class)
	return K.ClassColorRGB(K.ClassFileFromName(class))
end

local function DiffColor(level)
	local color = GetQuestDifficultyColor(level)
	return RGBToHex(color.r, color.g, color.b)
end

-- The game's line uses %d, and a colored level is a string.
local levelTemplate
local function GetLevelTemplate()
	if not levelTemplate then
		local raw = _G.FRIENDS_LEVEL_TEMPLATE or "Level %d %s"
		levelTemplate = raw:gsub("%%d", "%%s"):gsub("%$d", "%$s")
	end
	return levelTemplate
end

-- Runs through the scroll box's OnInitializedFrame callback, right after
-- Blizzard's FriendsFrame_UpdateFriendButton drew the row. Every redraw passes
-- through there, so no row is left in Blizzard's colors.
local function ColorFriendButton(_, button)
	if not ShouldShow() or not (button and button.name) then
		return
	end
	local nameText, infoText
	local playerArea = GetAreaText()

	if button.buttonType == _G.FRIENDS_BUTTON_TYPE_WOW then
		local info = C_FriendList.GetFriendInfoByIndex(button.id)
		if info and info.connected and info.name then
			local level = info.level and info.level > 0 and (DiffColor(info.level) .. info.level .. "|r") or ""
			nameText = ClassColorStr(info.className) .. info.name .. "|r, " .. format(GetLevelTemplate(), level, info.className or "")
			if info.area and info.area == playerArea then
				infoText = format(ONLINE_JADE, info.area)
			end
		end
	elseif button.buttonType == _G.FRIENDS_BUTTON_TYPE_BNET then
		local accountInfo = C_BattleNet.GetFriendAccountInfo(button.id)
		local game = accountInfo and accountInfo.gameAccountInfo
		-- Only a friend in this same game, the ones Blizzard draws in its WoW
		-- color. Someone on another WoW flavor keeps the game's gray label.
		local sameGame = game and game.isOnline and game.clientProgram == _G.BNET_CLIENT_WOW and (not _G.CanCooperateWithGameAccount or _G.CanCooperateWithGameAccount(accountInfo))
		if sameGame and game.characterName and game.characterName ~= "" then
			local account = _G.BNet_GetBNetAccountName and _G.BNet_GetBNetAccountName(accountInfo) or accountInfo.accountName
			if account then
				local wow = _G.FRIENDS_WOW_NAME_COLOR_CODE or WHITE
				nameText = account .. " " .. wow .. "(" .. ClassColorStr(game.className) .. game.characterName .. wow .. ")|r"
				if game.areaName and game.areaName == playerArea then
					infoText = format(ONLINE_JADE, game.areaName)
				end
			end
		end
	end

	if nameText then
		button.name:SetText(nameText)
		-- Blizzard placed the favorite star at the end of its own text.
		local star = button.Favorite
		if star and star:IsShown() then
			star:ClearAllPoints()
			star:SetPoint("TOPLEFT", button.name, "TOPLEFT", button.name:GetStringWidth(), 0)
		end
	end
	if infoText and button.info then
		button.info:SetText(infoText)
	end
end

-- The Variable column's own color, per font string, kept outside Blizzard's frames.
local variableColor = setmetatable({}, { __mode = "k" })

-- Forever draws /who results in the group finder's Who tab (LFGWhoListFrame,
-- Blizzard_GroupFinder_VanillaStyle), never in WhoFrame. Runs right after
-- LFGWhoListButtonMixin:InitButton. The Variable column (zone, guild or race)
-- turns green where it matches your own. SetTextColor, not escapes, so a redraw
-- never stacks codes.
local function ColorWhoButton(_, button, elementData)
	if not ShouldShow() or not button then
		return
	end
	local info = elementData and elementData.info
	if not info and button.index then
		info = C_FriendList.GetWhoInfo(button.index)
	end
	if not info then
		return
	end
	local r, g, b = ClassColorRGB(info.filename)
	if button.Name then
		button.Name:SetTextColor(r, g, b)
	end
	if button.Class and info.filename then
		button.Class:SetTextColor(r, g, b)
	end
	if button.Level and info.level then
		local color = GetQuestDifficultyColor(info.level)
		button.Level:SetTextColor(color.r, color.g, color.b)
	end
	local variable = button.Variable
	if variable then
		local base = variableColor[variable]
		if not base then
			base = { variable:GetTextColor() }
			variableColor[variable] = base
		end
		local text = variable:GetText()
		if text and text ~= "" and (text == GetAreaText() or text == GetGuildInfo("player") or text == UnitRace("player")) then
			variable:SetTextColor(Colors.jade[1], Colors.jade[2], Colors.jade[3])
		else
			variable:SetTextColor(base[1], base[2], base[3])
		end
	end
end

-- For the headless tests.
Module.ColorFriendButton = ColorFriendButton
Module.ColorWhoButton = ColorWhoButton

-- Hooks

-- Rows already on screen are painted once when the hook goes in. ForEachFrame
-- hands over (frame, elementData) without the owner the callback gets later.
local function OnEachRow(scrollBox, callback)
	if not (_G.ScrollUtil and _G.ScrollUtil.AddInitializedFrameCallback) then
		return
	end
	_G.ScrollUtil.AddInitializedFrameCallback(scrollBox, callback, Module)
	if scrollBox.ForEachFrame then
		scrollBox:ForEachFrame(function(frame, elementData)
			callback(nil, frame, elementData)
		end)
	end
end

local function HookFriends()
	local frame = _G.FriendsListFrame
	if frame and frame.ScrollBox then
		OnEachRow(frame.ScrollBox, ColorFriendButton)
	end
end

local whoHooked = false
local function HookWho()
	local frame = _G.LFGWhoListFrame
	if whoHooked or not (frame and frame.ScrollBox) then
		return
	end
	whoHooked = true
	OnEachRow(frame.ScrollBox, ColorWhoButton)
end

function Module:OnEnable()
	if not ShouldShow() or self.hooksInstalled then
		return
	end
	self.hooksInstalled = true

	HookFriends()
	-- The Who tab is load on demand.
	if _G.EventUtil and _G.EventUtil.ContinueOnAddOnLoaded then
		_G.EventUtil.ContinueOnAddOnLoaded("Blizzard_GroupFinder_VanillaStyle", HookWho)
	else
		HookWho()
	end
end
