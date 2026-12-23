--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/CharacterSlots.lua
	Purpose:
		Equipment slots on the Character and Inspect frames, in our look: a square
		icon in our border, tinted by item quality, with the item level on it.

		It only restyles the regions of each slot and reacts to the game's own
		slot update, so it never touches secure state. Inspect is load on
		demand, so its slots are picked up when its addon loads.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("CharacterSlots")

local _G = _G
local ipairs = ipairs
local strfind = string.find
local hooksecurefunc = hooksecurefunc
local GetInventoryItemLink = GetInventoryItemLink
local GetInventoryItemQuality = GetInventoryItemQuality
local C_Item = C_Item
local IsSecret = K.IsSecret

local SLOT_NAMES = {
	"Head",
	"Neck",
	"Shoulder",
	"Back",
	"Chest",
	"Shirt",
	"Tabard",
	"Wrist",
	"Hands",
	"Waist",
	"Legs",
	"Feet",
	"Finger0",
	"Finger1",
	"Trinket0",
	"Trinket1",
	"MainHand",
	"SecondaryHand",
	"Ranged",
	"Ammo",
}

-- The game's bag bar and profession gear buttons run the same
-- PaperDollItemSlotButton_Update, so the hook has to skip them.
local OUR_SLOTS = {}
for _, prefix in ipairs({ "Character", "Inspect" }) do
	for _, name in ipairs(SLOT_NAMES) do
		OUR_SLOTS[prefix .. name .. "Slot"] = true
	end
end

-- Shirt and tabard have no meaningful item level. Ammo is ID 0 and stacks.
local NO_LEVEL = { [0] = true, [4] = true, [19] = true }

local ILVL_SIZE = 11
-- Three digits, the most the game shows here, fit in the small ammo slot.
local AMMO_COUNT_SIZE = 11

local function Enabled()
	return C.Skins and C.Skins.CharacterSlots
end

-- Blizzard's slot update calls SetItemButtonTexture, which resets the crop, so
-- this runs on every refresh.
local function CropIcon(slot)
	local icon = slot.icon or (slot:GetName() and _G[slot:GetName() .. "IconTexture"])
	if icon then
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
end

-- Runs once per slot. The icon is kept, since the game draws the item into it.
local function Style(slot)
	if slot.KKUI_Styled then
		return
	end
	slot.KKUI_Styled = true

	if slot.SetNormalTexture then
		slot:SetNormalTexture(0)
	end
	local normal = slot.GetNormalTexture and slot:GetNormalTexture()
	if normal then
		normal:SetAlpha(0)
	end
	if slot.IconBorder then
		slot.IconBorder:Hide()
	end
	if slot.IconOverlay then
		slot.IconOverlay:Hide()
	end
	-- Forever draws the ornate slot frame on a child frame.
	if slot.BorderFrame then
		slot.BorderFrame:SetAlpha(0)
	end
	-- The ammo slot has no BorderFrame. Its frame art is a texture on the
	-- button, so any slot art of that family is found by atlas name.
	for _, region in ipairs({ slot:GetRegions() }) do
		local atlas = region.GetAtlas and region:GetAtlas()
		if atlas and strfind(atlas, "UI%-Character%-Info%-GearSlot") then
			region:SetAlpha(0)
		end
	end

	local icon = slot.icon or (slot:GetName() and _G[slot:GetName() .. "IconTexture"])
	if icon then
		-- The template rounds the icon with a mask, which reads as a second
		-- frame inside our square border.
		if slot.Mask and icon.RemoveMaskTexture then
			icon:RemoveMaskTexture(slot.Mask)
		end
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", slot, "TOPLEFT", 1, -1)
		icon:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -1, 1)
	end

	K.CreateBackground(slot, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.CreateBorder(slot)

	local level = slot:CreateFontString(nil, "OVERLAY")
	K.SetFont(level, ILVL_SIZE, K.FontOutlineStyle())
	level:SetWordWrap(false)
	level:SetPoint("TOPLEFT", slot, "TOPLEFT", 3, -3)
	slot.KKUI_ItemLevel = level

	-- The stock count is wider than the slot from three digits on.
	if slot.Count and strfind(slot:GetName() or "", "AmmoSlot$") then
		slot.Count:SetDrawLayer("OVERLAY", 7)
		K.SetFont(slot.Count, AMMO_COUNT_SIZE, K.FontOutlineStyle())
		-- At a low UI scale the game draws small fonts larger, which cuts digits off.
		K.ShrinkToAskedSize(slot.Count, AMMO_COUNT_SIZE)
		slot.Count:ClearAllPoints()
		slot.Count:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -1, 2)
	end
end

-- Refresh

local function SlotUnit(slot)
	local name = slot:GetName() or ""
	if strfind(name, "^Inspect") then
		return _G.InspectFrame and _G.InspectFrame.unit
	end
	return "player"
end

local function Refresh(slot)
	if not slot or not Enabled() or not OUR_SLOTS[slot:GetName() or ""] then
		return
	end
	Style(slot)
	CropIcon(slot)

	-- The game shows its own quality frame every time it updates the slot.
	if slot.IconBorder then
		slot.IconBorder:Hide()
	end

	local unit = SlotUnit(slot)
	local id = slot:GetID()
	local link = unit and GetInventoryItemLink(unit, id)

	-- Gems and the missing enchant marker (GearInfo.lua).
	if Module.UpdateGear then
		Module.UpdateGear(slot, unit, id, not IsSecret(link) and link and link or nil)
	end

	local border = slot.KKUI_Border
	local level = slot.KKUI_ItemLevel
	if IsSecret(link) or not link then
		if border then
			K.ResetBorderColor(border)
		end
		if level then
			level:SetText("")
		end
		return
	end

	local quality = GetInventoryItemQuality(unit, id)
	K.SetQualityBorder(border, quality)
	-- The item level reads in the quality color, white for common.
	local r, g, b, isQuality = K.ItemQualityColor(quality)
	if not isQuality then
		r, g, b = 1, 1, 1
	end

	if level then
		local ilvl = not NO_LEVEL[id] and C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
		if not IsSecret(ilvl) and ilvl and ilvl > 1 then
			level:SetText(ilvl)
			level:SetTextColor(r, g, b)
		else
			level:SetText("")
		end
	end
end

local function RefreshAll(prefix)
	for _, name in ipairs(SLOT_NAMES) do
		local slot = _G[prefix .. name .. "Slot"]
		if slot then
			Refresh(slot)
		end
	end
end

-- Hooks

local inspectHooked = false

local function HookInspect()
	if inspectHooked or not _G.InspectPaperDollItemSlotButton_Update then
		return
	end
	inspectHooked = true
	hooksecurefunc("InspectPaperDollItemSlotButton_Update", Refresh)
	-- Item data for another player arrives a moment after the frame opens, so
	-- the first pass can miss levels.
	if _G.InspectFrame then
		_G.InspectFrame:HookScript("OnShow", function()
			C_Timer.After(0.5, function()
				RefreshAll("Inspect")
			end)
		end)
	end
	RefreshAll("Inspect")
end

function Module:OnEnable()
	if not Enabled() then
		return
	end

	if _G.PaperDollItemSlotButton_Update then
		hooksecurefunc("PaperDollItemSlotButton_Update", Refresh)
	end
	RefreshAll("Character")

	K.OnAddOnLoaded("Blizzard_InspectUI", HookInspect)
end
