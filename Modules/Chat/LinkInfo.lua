--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/LinkInfo.lua
	Purpose:
		Adds the item icon in front of links in loot messages, and the item level
		inside the brackets of weapon and armor links. Both are message filters
		and change only the shown text. Items that are not cached yet are left
		alone.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Chat")

local C_Item = C_Item
local ipairs = ipairs
local format = string.format
local gsub = string.gsub
local IsSecret = K.IsSecret
local select = select

-- Either color form: hex, or the named |cnIQ4: quality token.
local ITEM_LINK = "(|c[^|]+|Hitem:.-|h|r)"
local LEVEL_EVENTS = {
	"CHAT_MSG_LOOT",
	"CHAT_MSG_CHANNEL",
	"CHAT_MSG_SAY",
	"CHAT_MSG_YELL",
	"CHAT_MSG_COMMUNITIES_CHANNEL",
	"CHAT_MSG_GUILD",
	"CHAT_MSG_GUILD_DISCORD",
	"CHAT_MSG_OFFICER",
	"CHAT_MSG_PARTY",
	"CHAT_MSG_PARTY_LEADER",
	"CHAT_MSG_RAID",
	"CHAT_MSG_RAID_LEADER",
	"CHAT_MSG_RAID_WARNING",
	"CHAT_MSG_INSTANCE_CHAT",
	"CHAT_MSG_INSTANCE_CHAT_LEADER",
	"CHAT_MSG_WHISPER",
	"CHAT_MSG_WHISPER_INFORM",
	"CHAT_MSG_BN_WHISPER",
	"CHAT_MSG_BN_WHISPER_INFORM",
}

local function WithIcon(link)
	local icon = C_Item.GetItemIconByID(link)
	if not icon then
		return link
	end
	return format("|T%s:12:12:0:0:64:64:5:59:5:59|t%s", icon, link)
end

-- Blizzard runs a filter for each window showing the line, one straight after the
-- other, so each filter keeps its last line for the next window. The line ID is
-- the 10th value after the text (see CHAT_MSG_SAY).
local iconLine, iconIn, iconOut
local levelLine, levelIn, levelOut

local function LootIconFilter(_, _, msg, ...)
	if not C.Chat.LootIcons or type(msg) ~= "string" or IsSecret(msg) then
		return false
	end
	local lineID = select(10, ...)
	if IsSecret(lineID) then
		lineID = nil
	end
	local out
	if lineID and lineID == iconLine and msg == iconIn then
		out = iconOut
	else
		out = gsub(msg, ITEM_LINK, WithIcon)
		iconLine, iconIn, iconOut = lineID, msg, out
	end
	if out == msg then
		return false
	end
	return false, out, ...
end

local function WithLevel(head, name, tail)
	local link = head .. "[" .. name .. "]" .. tail
	local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(link)
	if classID ~= Enum.ItemClass.Weapon and classID ~= Enum.ItemClass.Armor then
		return link
	end
	local level = C_Item.GetDetailedItemLevelInfo(link)
	if not level or level < 2 then
		return link
	end
	return format("%s[%s %d]%s", head, name, level, tail)
end

local function ItemLevelFilter(_, _, msg, ...)
	if not C.Chat.LinkItemLevel or type(msg) ~= "string" or IsSecret(msg) then
		return false
	end
	-- Only the text inside the brackets changes, so tooltips and clicks still
	-- work.
	local lineID = select(10, ...)
	if IsSecret(lineID) then
		lineID = nil
	end
	local out
	if lineID and lineID == levelLine and msg == levelIn then
		out = levelOut
	else
		out = gsub(msg, "(|Hitem:[^|]+|h)%[([^%]]+)%](|h)", WithLevel)
		levelLine, levelIn, levelOut = lineID, msg, out
	end
	if out == msg then
		return false
	end
	return false, out, ...
end

function Module:SetupLinkInfo()
	ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_LOOT", LootIconFilter)
	for _, event in ipairs(LEVEL_EVENTS) do
		ChatFrameUtil.AddMessageEventFilter(event, ItemLevelFilter)
	end
end
