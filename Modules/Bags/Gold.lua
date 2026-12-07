--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Gold.lua
	Purpose:
		Track gold on every character on the account and show the running total in a
		tooltip on the bag and bank money text.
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
local UnitName = UnitName
local UnitClass = UnitClass
local UnitFactionGroup = UnitFactionGroup
local GetCoinTextureString = C_CurrencyInfo.GetCoinTextureString
local CreateFrame = CreateFrame
local CreateAtlasMarkup = CreateAtlasMarkup
local GetAtlasInfo = C_Texture.GetAtlasInfo

-- Account wide store, kept on the saved variable so every character sees the same
-- ledger. { chars = { [key] = { gold, class, faction, updated } } }
local function DB()
	local root = _G.KkthnxUIDB
	if not root then
		return nil
	end
	root.goldTracker = root.goldTracker or { chars = {} }
	root.goldTracker.chars = root.goldTracker.chars or {}
	return root.goldTracker
end

-- First name and surname, the way the game shows a Forever name.
local function FullName()
	local first, surname = UnitName("player")
	if surname and surname ~= "" then
		return first .. " " .. surname
	end
	return first
end

-- The stored name, or the name part of an entry still under an old key.
local function DisplayName(key, data)
	return data.name or key:match("^(.-) %- ") or key
end

-- Record this character's gold.
function Module:CaptureGold()
	local db = DB()
	if not db then
		return
	end

	local _, class = UnitClass("player")
	-- Entries were once keyed "FirstName - Realm". Forever first names are not
	-- unique, so two characters sharing one overwrote each other's gold. They are
	-- keyed by the character key now and carry their full name for the tooltip.
	-- The old entry may hold another character's gold under the same first name,
	-- so it is dropped rather than moved. That character is written again under its
	-- own key at its next login.
	local key = K.DropLegacyCharEntry(db.chars)
	db.chars[key] = {
		name = FullName(),
		gold = GetMoney(),
		class = class,
		faction = UnitFactionGroup("player"),
		updated = time(),
	}
end

-- ---------------------------------------------------------------------------
-- Tooltip
-- ---------------------------------------------------------------------------

-- The green dot the friends list uses, in front of the character you are on.
-- The atlas is checked once, with the friends list's own file as the fallback.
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

local function ShowGoldTooltip(anchor, point)
	local db = DB()
	if not db then
		return
	end

	GameTooltip:SetOwner(anchor, point or "ANCHOR_RIGHT")
	GameTooltip:AddLine(L["Gold"], 1, 1, 1)
	GameTooltip:AddLine(" ")

	-- Sort characters by gold, richest first.
	local list, total = {}, 0
	local current = K.GetCharKey()
	for key, data in pairs(db.chars) do
		list[#list + 1] = { name = DisplayName(key, data), gold = data.gold or 0, class = data.class, online = key == current }
		total = total + (data.gold or 0)
	end
	tsort(list, function(a, b)
		return a.gold > b.gold
	end)

	for _, entry in ipairs(list) do
		local name = K.ClassColorText(entry.class, entry.name)
		GameTooltip:AddDoubleLine(
			entry.online and (OnlineMark() .. name) or name,
			GetCoinTextureString(entry.gold), 1, 1, 1, 1, 1, 1
		)
	end

	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine(L["Total"], GetCoinTextureString(total), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:Show()
end

-- Put an invisible mouse catcher over a money font string so it can carry the
-- tooltip, since a font string takes no mouse of its own.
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

