--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/Loot.lua
	Purpose:
		Our own compact loot window in place of the stock pick-up list. Each item is
		one clean row: a quality bordered icon, the name in its quality colour, a
		stack count, a coin and quest marker where they belong, and the window edge
		lit to the best item in the pile. It follows the loot-under-mouse setting,
		moves with a mover, and closes itself the way the default window does.

		Only the manual list is replaced. Group loot rolls (need, greed, pass) have
		their own file, LootRoll.lua. With master loot on, the stock window is used:
		its assign menu reads the slot from that window and nowhere else.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("Loot")

local _G = _G
local next = next
local max = math.max
local gsub = string.gsub

local CreateFrame = CreateFrame
local C_Timer_After = C_Timer.After
local GameTooltip = GameTooltip
local GetCursorPosition = GetCursorPosition
local UIParent = UIParent

local C_PartyInfo = C_PartyInfo
local CloseLoot = CloseLoot
local GetNumLootItems = GetNumLootItems
local GetLootSlotInfo = GetLootSlotInfo
local GetLootSlotLink = GetLootSlotLink
local LootSlot = LootSlot
local IsFishingLoot = IsFishingLoot
local IsInGroup = IsInGroup
local IsModifiedClick = IsModifiedClick
local HandleModifiedItemClick = HandleModifiedItemClick
local UnitExists = UnitExists
local UnitIsDead = UnitIsDead
local UnitIsFriend = UnitIsFriend
local UnitName = UnitName
local CursorUpdate = CursorUpdate
local CursorOnUpdate = CursorOnUpdate
local ResetCursor = ResetCursor
local StaticPopup_Hide = StaticPopup_Hide
local GetCVarBool = C_CVar and C_CVar.GetCVarBool
local GetItemQualityColor = C_Item and C_Item.GetItemQualityColor
local IsSecret = K.IsSecret

local QUEST_BANG = TEXTURE_ITEM_QUEST_BANG
local BAG_ICON = 136511 -- Interface\PaperDoll\UI-PaperDoll-Slot-Bag, used for an empty pile

local frame

-- Name colour for an item quality. Unlike the border every quality keeps its own
-- colour, grey junk included, and a missing one reads as common like the game's.
local function NameColor(quality)
	if IsSecret(quality) or not quality then
		quality = Enum.ItemQuality and Enum.ItemQuality.Common or 1
	end
	if GetItemQualityColor then
		local r, g, b = GetItemQualityColor(quality)
		if r then
			return r, g, b
		end
	end
	return 1, 1, 1
end

-- ---------------------------------------------------------------------------
-- Row scripts
-- ---------------------------------------------------------------------------

local function SlotEnter(slot)
	local id = slot:GetID()
	if GetNumLootItems() >= id then
		GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
		GameTooltip:SetLootItem(id)
		CursorUpdate(slot)
	end
	slot.hover:Show()
end

local function SlotLeave(slot)
	slot.hover:Hide()
	GameTooltip:Hide()
	ResetCursor()
end

local function SlotUpdate(slot)
	if GameTooltip:IsOwned(slot) then
		GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
		GameTooltip:SetLootItem(slot:GetID())
		CursorOnUpdate(slot)
	end
end

local function SlotClick(slot)
	local id = slot:GetID()
	if IsModifiedClick() then
		HandleModifiedItemClick(GetLootSlotLink(id))
	else
		StaticPopup_Hide("CONFIRM_LOOT_DISTRIBUTION")
		LootSlot(id)
	end
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------

local function SizeSlot(slot)
	local size = C.Loot.IconSize
	slot:SetHeight(size)
	slot.iconFrame:SetSize(size, size)
end

local function CreateSlot(id)
	local slot = CreateFrame("Button", "KKUI_LootSlot" .. id, frame)
	slot:SetPoint("LEFT", 6, 0)
	slot:SetPoint("RIGHT", -6, 0)
	slot:SetID(id)
	slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	slot:SetScript("OnEnter", SlotEnter)
	slot:SetScript("OnLeave", SlotLeave)
	slot:SetScript("OnShow", SlotUpdate)
	slot:SetScript("OnClick", SlotClick)

	-- A soft full-row highlight that only shows on hover.
	local hover = slot:CreateTexture(nil, "BACKGROUND")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, K.GradientAlpha.hover)
	hover:Hide()
	slot.hover = hover

	-- Icon on the left, with our quality border.
	local iconFrame = CreateFrame("Frame", nil, slot)
	iconFrame:SetPoint("LEFT")
	K.CreateBorder(iconFrame)
	slot.iconFrame = iconFrame
	SizeSlot(slot)

	local icon = iconFrame:CreateTexture(nil, "ARTWORK")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	slot.icon = icon

	local count = iconFrame:CreateFontString(nil, "OVERLAY")
	K.SetFont(count, 12, K.FontOutlineStyle())
	count:SetJustifyH("RIGHT")
	count:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", -2, 2)
	slot.count = count

	local quest = iconFrame:CreateTexture(nil, "OVERLAY")
	quest:SetTexture(QUEST_BANG)
	quest:SetPoint("TOPLEFT", 1, -1)
	quest:SetPoint("BOTTOMRIGHT", -1, 1)
	quest:Hide()
	slot.quest = quest

	local name = slot:CreateFontString(nil, "OVERLAY")
	K.SetFont(name, 13, K.FontOutlineStyle())
	name:SetJustifyH("LEFT")
	name:SetPoint("LEFT", iconFrame, "RIGHT", 8, 0)
	name:SetPoint("RIGHT", slot, "RIGHT", -4, 0)
	name:SetNonSpaceWrap(false)
	name:SetWordWrap(false)
	slot.name = name

	frame.slots[id] = slot
	return slot
end

-- Stack the shown rows top to bottom and size the window to fit them.
local function AnchorSlots()
	local size = C.Loot.IconSize
	local shown = 0
	for _, slot in next, frame.slots do
		if slot:IsShown() then
			shown = shown + 1
			slot:ClearAllPoints()
			slot:SetPoint("LEFT", 6, 0)
			slot:SetPoint("RIGHT", -6, 0)
			slot:SetPoint("TOP", frame, "TOP", 0, -6 - (shown - 1) * (size + 4))
		end
	end
	frame:SetHeight(max(shown * (size + 4) + 8, size + 8))
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local Populate

local function ShowLoot(autoLoot)
	frame:Show()
	if not frame:IsShown() then
		CloseLoot(not autoLoot)
		return
	end

	if IsFishingLoot() then
		frame.title:SetText(L["Fishy Loot"])
	elseif UnitExists("target") and not UnitIsFriend("player", "target") and UnitIsDead("target") then
		frame.title:SetText(UnitName("target"))
	else
		frame.title:SetText(LOOT or "Loot")
	end

	-- Open at the cursor when the game's loot-under-mouse setting or ours asks for
	-- it, otherwise sit on the mover.
	frame:ClearAllPoints()
	if C.Loot.UnderMouse or (GetCVarBool and GetCVarBool("lootUnderMouse")) then
		local scale = frame:GetEffectiveScale()
		local x, y = GetCursorPosition()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (x / scale) - 40, (y / scale) + 20)
		frame:Raise()
	elseif frame.KKUI_Mover then
		frame:SetPoint("TOPLEFT", frame.KKUI_Mover, "TOPLEFT")
	end

	Populate()
end

-- Fill the rows from the pile, size the window and light its edge. Run on open,
-- and again when the game changes a slot while the window is up.
function Populate()
	local widest, best, rows = 0, 0, 0
	local numItems = GetNumLootItems()
	if numItems > 0 then
		for i = 1, numItems do
			local texture, item, quantity, currencyID, quality, _, isQuestItem, questID, isActive, isCoin = GetLootSlotInfo(i)
			-- A bag of some currency has a name and picture of its own, as in the
			-- game's window.
			if currencyID and CurrencyContainerUtil then
				item, texture, quantity, quality = CurrencyContainerUtil.GetCurrencyContainerInfo(currencyID, quantity, item, texture, quality)
			end
			-- A slot that was already taken has nothing left in it.
			if texture or item then
				local slot = frame.slots[i] or CreateSlot(i)

				-- Coin loot arrives as multi-line text, flatten it to one row.
				if isCoin and type(item) == "string" then
					item = gsub(item, "\n", ", ")
				end

				slot.icon:SetTexture(texture)
				slot.name:SetText(item or "")
				slot.name:SetTextColor(NameColor(quality))
				K.SetQualityBorder(slot.iconFrame.KKUI_Border, quality)

				slot.count:SetShown(quantity and quantity > 1)
				slot.count:SetText(quantity and quantity > 1 and quantity or "")

				-- A quest item that starts a quest shows the bang, plain quest items just
				-- keep the quality edge.
				slot.quest:SetShown(questID and not isActive and true or false)
				if questID or isQuestItem then
					K.SetBorderColor(slot.iconFrame.KKUI_Border, K.Colors.gold[1], K.Colors.gold[2], K.Colors.gold[3])
				end

				widest = max(widest, slot.name:GetStringWidth())
				if not IsSecret(quality) and quality then
					best = max(best, quality)
				end

				slot:Enable()
				slot:Show()
				rows = rows + 1
			elseif frame.slots[i] then
				frame.slots[i]:Hide()
			end
		end
	end
	if rows == 0 then
		-- Nothing to take (a full bag, or an empty pile). Show one disabled row.
		local slot = frame.slots[1] or CreateSlot(1)
		local r, g, b = K.ItemQualityColor(0)
		slot.icon:SetTexture(BAG_ICON)
		K.ResetBorderColor(slot.iconFrame.KKUI_Border)
		slot.name:SetText(L["Nothing to loot"])
		slot.name:SetTextColor(r, g, b)
		slot.count:Hide()
		slot.quest:Hide()
		widest = max(widest, slot.name:GetStringWidth())
		slot:Disable()
		slot:Show()
	end

	AnchorSlots()
	frame:SetWidth(max(widest + C.Loot.IconSize + 40, C.Loot.Width))

	-- Light the window edge to the best quality in the pile.
	if frame.KKUI_Border then
		K.SetQualityBorder(frame.KKUI_Border, best)
	end
end

-- The window sizes itself each time it fills, so only the rows made so far, the
-- mover and a window that is up right now need a hand.
local function ApplyNow()
	for _, slot in next, frame.slots do
		SizeSlot(slot)
	end
	if frame.KKUI_Mover then
		frame.KKUI_Mover:SetSize(C.Loot.Width, C.Loot.IconSize + 8)
	end
	if frame:IsShown() then
		Populate()
	end
end

-- Called by the options after a change. A slider calls this on every step, so
-- a burst is applied once a frame.
function Module:ApplySettings()
	if frame then
		K.Coalesce("Loot.Settings", 0, ApplyNow)
	end
end

-- True while the game still has something in the pile to take.
local function HasLootLeft()
	for i = 1, GetNumLootItems() do
		local texture, item = GetLootSlotInfo(i)
		if texture or item then
			return true
		end
	end
	return false
end

-- Faster Auto Loot takes the pile as LOOT_READY fires, just before this. The
-- window waits a moment so it never flashes up for loot that is already on its
-- way, and only opens if something is left, such as when the bags are full.
local FAST_LOOT_WAIT = 0.25
-- True while the stock window has the loot, as it does under master loot.
local stockWindow = false
local lootOpen = false
local openCount = 0

-- The stock window plays these as it opens, and ours takes its place.
local function PlayOpenSound(fromItem, takenFast)
	if fromItem then
		PlaySound(SOUNDKIT.UI_CONTAINER_ITEM_OPEN)
	elseif IsFishingLoot() then
		PlaySound(SOUNDKIT.FISHING_REEL_IN)
	elseif not takenFast and GetNumLootItems() == 0 then
		PlaySound(SOUNDKIT.LOOT_WINDOW_OPEN_EMPTY)
	end
end

function Module:LOOT_OPENED(_, autoLoot, fromItem)
	if stockWindow then
		return
	end
	lootOpen = true
	openCount = openCount + 1
	local takenFast = autoLoot and C.QoL.FastLoot
	PlayOpenSound(fromItem, takenFast)
	if takenFast then
		local this = openCount
		C_Timer_After(FAST_LOOT_WAIT, function()
			if this ~= openCount or not lootOpen or stockWindow then
				return
			end
			if HasLootLeft() then
				ShowLoot(autoLoot)
			else
				-- Nothing in it, so no window whose closing would end the loot.
				CloseLoot()
			end
		end)
		return
	end
	ShowLoot(autoLoot)
end

-- A slot's contents or state changed with the window open (a partial pickup,
-- a coin amount). Blizzard's window redraws the row, so ours does too.
function Module:LOOT_SLOT_CHANGED()
	if frame:IsShown() then
		Populate()
	end
end

function Module:LOOT_SLOT_CLEARED(_, id)
	if not frame:IsShown() then
		return
	end
	local slot = frame.slots[id]
	if slot then
		slot:Hide()
	end
	AnchorSlots()
end

function Module:LOOT_CLOSED()
	lootOpen = false
	StaticPopup_Hide("LOOT_BIND")
	frame:Hide()
	for _, slot in next, frame.slots do
		slot:Hide()
	end
end

-- Hands the loot events to the stock window under master loot, and takes them
-- back after. It registers its slot events itself each time it opens.
local function UpdateOwner()
	local stock = _G.LootFrame
	if not stock then
		return
	end
	local grouped = IsInGroup()
	local method = grouped and C_PartyInfo and C_PartyInfo.GetLootMethod and C_PartyInfo.GetLootMethod()
	local master = method and Enum.LootMethod and method == Enum.LootMethod.Masterlooter
	-- A corpse may keep the loot method it died under, so once a group has used
	-- master loot the stock window stays until you leave that group.
	local wanted = master or (stockWindow and grouped) or false
	if wanted == stockWindow then
		return
	end
	if wanted then
		stockWindow = true
		stock:RegisterEvent("LOOT_OPENED")
		stock:RegisterEvent("LOOT_CLOSED")
		-- An item clicked in ours would open the assign menu on the wrong slot.
		-- Closing it ends the loot, and the corpse opens again in the stock one.
		frame:Hide()
	elseif not stock:IsShown() then
		-- Still up, it closes the loot as it fades, so this waits for its hide.
		stockWindow = false
		stock:UnregisterEvent("LOOT_OPENED")
		stock:UnregisterEvent("LOOT_CLOSED")
	end
end
Module.UpdateLootOwner = UpdateOwner

-- ---------------------------------------------------------------------------
-- Enable
-- ---------------------------------------------------------------------------

function Module:OnEnable()
	if not C.Loot.Enable then
		return
	end
	-- The Gamepad UI drives Blizzard's own loot window, and ours cannot be reached
	-- by the controller. With it on, the stock window keeps its events.
	if K.IsGamepadUI() then
		return
	end

	frame = CreateFrame("Frame", "KKUI_LootFrame", UIParent)
	frame:SetSize(C.Loot.Width, C.Loot.IconSize + 8)
	frame:SetClampedToScreen(true)
	frame:SetToplevel(true)
	frame:SetFrameStrata("HIGH")
	frame:Hide()
	K.CreateGradientBackground(frame, 0.95)
	K.CreateBorder(frame)
	frame.slots = {}

	local title = frame:CreateFontString(nil, "OVERLAY")
	K.SetFont(title, 13, K.FontOutlineStyle())
	title:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 2, 4)
	frame.title = title

	frame:SetScript("OnHide", function()
		StaticPopup_Hide("CONFIRM_LOOT_DISTRIBUTION")
		CloseLoot()
	end)

	-- Placed from the Move UI panel, so the spot survives a reload.
	K.CreateMover(frame, "LootFrame", L["Loot Frame"], { "TOPLEFT", UIParent, "TOPLEFT", 420, -240 }, C.Loot.Width, C.Loot.IconSize + 8)

	-- Take the loot events off the stock window and onto ours. Escape still closes
	-- our window because it is registered as a special frame.
	if _G.LootFrame then
		_G.LootFrame:UnregisterAllEvents()
	end
	self:RegisterEvent("LOOT_OPENED")
	self:RegisterEvent("LOOT_SLOT_CLEARED")
	self:RegisterEvent("LOOT_SLOT_CHANGED")
	self:RegisterEvent("LOOT_CLOSED")
	self:RegisterEvent("PARTY_LOOT_METHOD_CHANGED", UpdateOwner)
	if _G.EventRegistry then
		_G.EventRegistry:RegisterCallback("LootFrame.Hide", UpdateOwner, self)
	end
	self:RegisterEvent("GROUP_ROSTER_UPDATE", UpdateOwner)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", UpdateOwner)

	tinsert(_G.UISpecialFrames, "KKUI_LootFrame")
end
