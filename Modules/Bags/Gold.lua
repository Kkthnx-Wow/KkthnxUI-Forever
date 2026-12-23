--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Gold.lua
	Purpose:
		Tracks gold on every character on the account and shows the total in a tooltip
		on the bag and bank money text.
-----------------------------------------------------------------------------]]

local K, _, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Bags")
if not Module then
	return
end

local _G = _G
local ipairs = ipairs
local pairs = pairs
local tsort = table.sort
local time = time

local GetMoney = GetMoney
local UnitClass = UnitClass
local UnitFactionGroup = UnitFactionGroup
local CoinString = K.CoinString
local CreateFrame = CreateFrame
local CreateAtlasMarkup = CreateAtlasMarkup
local GetAtlasInfo = C_Texture.GetAtlasInfo

-- Account wide, as { chars = { [key] = entry } }. An entry holds name, gold,
-- class, faction and updated.
local function DB()
	local root = _G.KkthnxUIDB
	if not root then
		return nil
	end
	root.goldTracker = root.goldTracker or { chars = {} }
	root.goldTracker.chars = root.goldTracker.chars or {}
	return root.goldTracker
end

-- The stored name, or the name part of an entry still under an old key.
local function DisplayName(key, data)
	return data.name or key:match("^(.-) %- ") or key
end

function Module:CaptureGold()
	local db = DB()
	if not db then
		return
	end

	local _, class = UnitClass("player")
	-- An entry under the old "FirstName - Realm" key is dropped, not moved.
	-- Forever first names are not unique, so its gold may belong to another
	-- character.
	local key = K.DropLegacyCharEntry(db.chars)
	db.chars[key] = {
		name = K.PlayerFullName(),
		gold = GetMoney(),
		class = class,
		faction = UnitFactionGroup("player"),
		updated = time(),
	}
end

-- Tooltip

-- The green dot the friends list uses, for the character you are on, with the
-- friends list's own file as the fallback.
local onlineMark
local function OnlineMark()
	if not onlineMark then
		if GetAtlasInfo("friends-status-online") then
			onlineMark = CreateAtlasMarkup("friends-status-online", 14, 14) .. " "
		else
			onlineMark = "|TInterface\\FriendsFrame\\StatusIcon-Online:14:14|t "
		end
	end
	return onlineMark
end

-- Every character's gold, richest first, and the sum.
function Module:GoldList()
	local list, total = {}, 0
	local db = DB()
	local current = K.GetCharKey()
	for key, data in pairs(db and db.chars or {}) do
		list[#list + 1] = { key = key, name = DisplayName(key, data), gold = data.gold or 0, class = data.class, online = key == current }
		total = total + (data.gold or 0)
	end
	tsort(list, function(a, b)
		return a.gold > b.gold
	end)
	return list, total
end

local function ShowGoldTooltip(anchor, point)
	if not DB() then
		return
	end

	GameTooltip:SetOwner(anchor, point or "ANCHOR_RIGHT")
	GameTooltip:AddLine(L["Gold"], 1, 1, 1)
	GameTooltip:AddLine(" ")

	local list, total = Module:GoldList()
	for _, entry in ipairs(list) do
		local name = K.ClassColorText(entry.class, entry.name)
		GameTooltip:AddDoubleLine(entry.online and (OnlineMark() .. name) or name, CoinString(entry.gold), 1, 1, 1, 1, 1, 1)
	end

	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine(L["Total"], CoinString(total), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:Show()
end

-- An invisible mouse catcher over a window's money line carries the tooltip.
function Module:AttachGoldTooltip(f)
	if not f or not f.Money or f.MoneyHover then
		return
	end
	local hover = CreateFrame("Button", nil, f)
	hover:SetPoint("TOPLEFT", f.Money, "TOPLEFT", -2, 2)
	hover:SetPoint("BOTTOMRIGHT", f.Money, "BOTTOMRIGHT", 2, -2)
	hover:SetScript("OnEnter", function(self)
		ShowGoldTooltip(self)
	end)
	hover:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	f.MoneyHover = hover
end
