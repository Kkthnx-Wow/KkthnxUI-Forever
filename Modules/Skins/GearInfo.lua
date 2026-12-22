--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/GearInfo.lua
	Purpose:
		Beside each equipment slot on the Character and Inspect windows: a green
		marker on an enchanted slot (the enchant shows on hover), a red one when
		an enchantable slot has none at the level cap, and the gems socketed in
		the item (an empty socket shows as such).

		Forever draws its own socket display only for timerunning characters, so
		normal characters would otherwise see no gems at all. Everything here is
		read from the item link and C_Item, with no tooltip scan, so it needs no
		extra data and nothing here can be secret except the link itself, which is
		checked first.

		Called from CharacterSlots.lua on every slot refresh. All widgets are ours,
		parented to the slot, and no Blizzard table is written to.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("CharacterSlots")

local _G = _G
local setmetatable = setmetatable
local strmatch = string.match
local tonumber = tonumber
local CreateFrame = CreateFrame
local C_Item = C_Item
local Item = Item
local GameTooltip = GameTooltip
local UnitLevel = UnitLevel
local GetInventoryItemLink = GetInventoryItemLink
local GetInventoryItemQuality = GetInventoryItemQuality
local GetMaxLevelForPlayerExpansion = GetMaxLevelForPlayerExpansion
local IsSecret = K.IsSecret

-- Gems still loading, per slot button (weak), so a slot waits once per gem.
local gemWaits = setmetatable({}, { __mode = "k" })
local ipairs = ipairs
local C_TooltipInfo = _G.C_TooltipInfo

local crimson = K.Colors.crimson

local ICON_SIZE = 14
local ICON_GAP = 6
local MAX_GEMS = 3
local MISSING_ICON = 134400 -- inv_misc_questionmark
local EMPTY_SOCKET_ATLAS = "character-emptysocket" -- Blizzard's own, used by the slot socket display

-- Slots that take a permanent enchant, by inventory slot id, as in this era:
-- Enchanting covers back, chest, wrist, hands, feet and weapons, and on Forever
-- the neck and a held off hand too (spells 1249019 and 1219577). An arcanum fits the
-- head and legs, a shoulder enchant the shoulders, and a scope the ranged slot.
-- Rings are left out, ring enchanting came later (the Retail list had them,
-- which flagged every ring). The ranged slot only counts for the items that can
-- carry one, see Enchantable.
local ENCHANTABLE = {
	[1] = "HEADSLOT",
	[2] = "NECKSLOT",
	[3] = "SHOULDERSLOT",
	[15] = "BACKSLOT",
	[5] = "CHESTSLOT",
	[9] = "WRISTSLOT",
	[10] = "HANDSSLOT",
	[7] = "LEGSSLOT",
	[8] = "FEETSLOT",
	[16] = "MAINHANDSLOT",
	[17] = "SECONDARYHANDSLOT",
	[18] = "RANGEDSLOT",
}

-- A scope fits a bow, gun or crossbow, never a wand or a thrown weapon.
local SCOPE_SUBCLASSES = { [2] = true, [3] = true, [18] = true }

-- Whether the item in this slot can carry a permanent enchant. Weapons, shields and
-- held items each have their own, so anything in the off hand can.
local function Enchantable(id, link)
	if not ENCHANTABLE[id] then
		return false
	end
	if id ~= 18 then
		return true
	end
	if not (C_Item.GetItemInfoInstant and Enum.ItemClass) then
		return false
	end
	local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(link)
	return classID == Enum.ItemClass.Weapon and SCOPE_SUBCLASSES[subClassID] == true
end

-- The enchant's own words from the game's tooltip data, "Agility +8" from the
-- "Enchanted: Agility +8" line, read only when the marker is hovered.
-- Pattern characters in another language's string are escaped first, then its
-- %s becomes the capture.
local function LinePattern(line)
	if not line then
		return nil
	end
	local escaped = line:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
	local pattern = escaped:gsub("%%s", "(.+)")
	return "^" .. pattern
end
local ENCHANTED_PATTERN = LinePattern(_G.ENCHANTED_TOOLTIP_LINE)

local function EnchantText(unit, id)
	if not (ENCHANTED_PATTERN and C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then
		return nil
	end
	local data = C_TooltipInfo.GetInventoryItem(unit, id)
	for _, line in ipairs(data and data.lines or {}) do
		local text = line.leftText
		if not IsSecret(text) and text then
			local enchant = text:match(ENCHANTED_PATTERN)
			if enchant then
				return enchant
			end
		end
	end
end

-- The enchanting trade icon for an enchanted slot.
local ENCHANTED_ICON = 136244 -- trade_engraving

-- Which way the strip grows from a slot. Left column slots grow rightward, right
-- column slots leftward, and the weapon row grows rightward above its slots so it
-- never lands on the neighbouring weapon or the popout arrow.
local LEFT_COLUMN = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [9] = true, [15] = true, [19] = true }
local WEAPONS = { [16] = true, [17] = true, [18] = true }

-- Our widgets per slot, kept out of the Blizzard frames.
local overlays = setmetatable({}, { __mode = "k" })

local function Enabled()
	return C.Skins and C.Skins.GearInfo
end

-- ---------------------------------------------------------------------------
-- Widgets
-- ---------------------------------------------------------------------------

local function OnLeave()
	GameTooltip:Hide()
end

local function OnEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if self.gemID then
		GameTooltip:SetHyperlink("item:" .. self.gemID)
	elseif self.isMissing then
		GameTooltip:SetText(_G.ENCHANT_MISSING or "Missing Enchant", crimson[1], crimson[2], crimson[3])
		if self.slotName then
			GameTooltip:AddLine(self.slotName, 1, 1, 1)
		end
	elseif self.isEnchanted then
		local positive = K.Colors.positive
		local text = EnchantText(self.unit, self.slotID)
		GameTooltip:SetText(text or _G.ENCHANTS or "Enchanted", positive[1], positive[2], positive[3])
		if self.slotName then
			GameTooltip:AddLine(self.slotName, 1, 1, 1)
		end
	else
		GameTooltip:SetText(_G.EMPTY_SOCKET_NO_COLOR or "Empty Socket", 1, 1, 1)
	end
	GameTooltip:Show()
end

-- One icon with a one pixel coloured edge. The frame owns the mouse so the
-- tooltip works, and the slot beneath is left alone.
local function NewIcon(slot)
	local frame = CreateFrame("Frame", nil, slot)
	frame:SetSize(ICON_SIZE, ICON_SIZE)
	frame:SetFrameLevel(slot:GetFrameLevel() + 3)
	frame:EnableMouse(true)
	frame:SetScript("OnEnter", OnEnter)
	frame:SetScript("OnLeave", OnLeave)

	frame.edge = frame:CreateTexture(nil, "BACKGROUND")
	frame.edge:SetAllPoints()
	frame.edge:SetColorTexture(0, 0, 0)

	frame.icon = frame:CreateTexture(nil, "ARTWORK")
	frame.icon:SetPoint("TOPLEFT", 1, -1)
	frame.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	frame.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
	frame:Hide()
	return frame
end

local function GetOverlay(slot)
	local overlay = overlays[slot]
	if overlay then
		return overlay
	end
	overlay = { used = 0 }
	for i = 1, MAX_GEMS + 1 do
		overlay[i] = NewIcon(slot)
	end
	overlays[slot] = overlay
	return overlay
end

-- Put the next free widget at the next position along the strip.
local function Place(slot, overlay, id)
	local index = overlay.used + 1
	overlay.used = index
	local frame = overlay[index]
	local step = (index - 1) * (ICON_SIZE + ICON_GAP)
	frame:ClearAllPoints()
	if WEAPONS[id] then
		frame:SetPoint("BOTTOMLEFT", slot, "TOPLEFT", step, ICON_GAP)
	elseif LEFT_COLUMN[id] then
		frame:SetPoint("TOPLEFT", slot, "TOPRIGHT", ICON_GAP + step, -2)
	else
		frame:SetPoint("TOPRIGHT", slot, "TOPLEFT", -ICON_GAP - step, -2)
	end
	frame.gemID, frame.isMissing, frame.isEnchanted, frame.slotName = nil, nil, nil, nil
	-- An empty socket draws an atlas, which leaves the atlas crop on the texture,
	-- and SetTexture keeps it. A reused icon would then show only a corner of
	-- the next gem or enchant icon, so the icon crop goes back first.
	frame.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
	frame:Show()
	return frame
end

-- ---------------------------------------------------------------------------
-- Update
-- ---------------------------------------------------------------------------

local function EnchantID(link)
	local text = strmatch(link, "item:%d+:(%d*)")
	local id = text and tonumber(text)
	return id and id > 0 and id or nil
end

-- A missing enchant is only worth a warning on a character at the level cap.
-- While leveling nearly every slot is unenchanted and the paper doll filled with
-- red markers. An unknown or hidden level counts as not at the cap.
local function AtLevelCap(unit)
	local level = unit and UnitLevel(unit)
	if IsSecret(level) or not level then
		return false
	end
	return level >= GetMaxLevelForPlayerExpansion()
end

-- Grey and white gear is about to be replaced, so nobody enchants it. An unknown
-- quality still gets the warning.
local function WorthEnchanting(unit, id)
	local quality = GetInventoryItemQuality(unit, id)
	if IsSecret(quality) or not quality then
		return true
	end
	return quality >= 2
end

local function Clear(overlay)
	overlay.used = 0
	for i = 1, MAX_GEMS + 1 do
		overlay[i].gemID = nil
		overlay[i]:Hide()
	end
end

-- Called with the link of the item in the slot, or nil when the slot is empty.
function Module.UpdateGear(slot, unit, id, link)
	if not Enabled() then
		return
	end
	local overlay = GetOverlay(slot)
	Clear(overlay)
	if not link then
		return
	end

	local slotGlobal = ENCHANTABLE[id]
	if Enchantable(id, link) then
		if EnchantID(link) then
			-- An enchanted slot shows so, the enchant itself on hover.
			local frame = Place(slot, overlay, id)
			local positive = K.Colors.positive
			frame.isEnchanted = true
			frame.unit, frame.slotID = unit, id
			frame.slotName = _G[slotGlobal]
			frame.edge:SetColorTexture(positive[1], positive[2], positive[3])
			frame.icon:SetTexture(ENCHANTED_ICON)
			frame.icon:SetVertexColor(1, 1, 1)
		elseif AtLevelCap(unit) and WorthEnchanting(unit, id) then
			local frame = Place(slot, overlay, id)
			frame.isMissing = true
			frame.slotName = _G[slotGlobal]
			frame.edge:SetColorTexture(crimson[1], crimson[2], crimson[3])
			frame.icon:SetTexture(MISSING_ICON)
			frame.icon:SetVertexColor(crimson[1], crimson[2], crimson[3])
		end
	end

	local sockets = C_Item.GetItemNumSockets and C_Item.GetItemNumSockets(link) or 0
	for socket = 1, sockets > MAX_GEMS and MAX_GEMS or sockets do
		local frame = Place(slot, overlay, id)
		frame.edge:SetColorTexture(0, 0, 0)
		frame.icon:SetVertexColor(1, 1, 1)

		local gemID = C_Item.GetItemGemID and C_Item.GetItemGemID(link, socket)
		if not IsSecret(gemID) and gemID then
			frame.gemID = gemID
			local texture = C_Item.GetItemIconByID(gemID)
			if texture then
				frame.icon:SetTexture(texture)
			else
				-- The gem is not cached yet. Show a placeholder and refresh the
				-- slot once its data arrives, as Blizzard's socket display does.
				frame.icon:SetTexture(MISSING_ICON)
				-- One wait per slot and gem, however often the slot redraws meanwhile.
				local waits = gemWaits[slot]
				if not waits then
					waits = {}
					gemWaits[slot] = waits
				end
				if not waits[gemID] then
					waits[gemID] = true
					Item:CreateFromItemID(gemID):ContinueOnItemLoad(function()
						waits[gemID] = nil
						-- The slot may show another item or another player by now.
						local now = GetInventoryItemLink(unit, id)
						if not IsSecret(now) and now and now == link then
							Module.UpdateGear(slot, unit, id, link)
						end
					end)
				end
			end
		else
			frame.icon:SetAtlas(EMPTY_SOCKET_ATLAS)
		end
	end
end
