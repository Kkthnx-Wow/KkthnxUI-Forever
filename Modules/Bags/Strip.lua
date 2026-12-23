--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Strip.lua
	Purpose:
		A row of the character's equipped bag slots below the bag window, folded out
		from the toolbar toggle. Each slot shows its bag and free count, takes a bag
		dropped onto it to swap it in, or any other item to put it in that bag. A
		quiver or ammo pouch counts its ammo and a soul bag its shards. A right click
		opens the game's own bag options.

		Where the game has a keyring, the strip carries it too. The ammo slot is left
		to the character frame. Swapping goes through the cursor and is blocked in
		combat.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Bags")
if not Module then
	return
end

local ipairs = ipairs
local pcall = pcall
local select = select
local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local CursorHasItem = CursorHasItem
local PickupInventoryItem = PickupInventoryItem
local PutItemInBackpack = PutItemInBackpack
local PutItemInBag = PutItemInBag
local GetInventoryItemTexture = GetInventoryItemTexture
local GetInventoryItemQuality = GetInventoryItemQuality
local GetInventoryItemLink = GetInventoryItemLink
local GetInventorySlotInfo = C_PaperDollInfo.GetInventorySlotInfo
local GetCVarBool = GetCVarBool
local C_Container = C_Container
local C_Item = C_Item
local IsSecret = K.IsSecret

local SLOT = 28
local PAD = 6
-- The stock keyring slot is narrower than a bag slot (33 against 45).
local KEYRING_WIDTH = math.floor(SLOT * 33 / 45 + 0.5)
-- Used for the backpack.
local DEFAULT_ICON = 133633

-- The keyring art of the game's own bag bar: the key once the player has held
-- one (the showKeyring setting), the plain small slot frame before that. Both
-- are 27 by 40.
local KEYRING_ATLAS = "UI-HUD-ActionBar-Keyring-Small"
local KEYRING_EMPTY_ATLAS = "UI-HUD-ActionBar-IconFrame-Slot-Small"
local KEYRING_ASPECT = 27 / 40

-- The inventory slot name of each carried bag id. GetInventorySlotInfo returns
-- the empty slot texture the character frame uses for it.
local BAG_SLOT_NAME = {
	[1] = "Bag0Slot",
	[2] = "Bag1Slot",
	[3] = "Bag2Slot",
	[4] = "Bag3Slot",
	[5] = "ReagentBag0Slot",
}

local emptyArt = {}

-- Empty slot art from the game, looked up once. Returns nil if the client has no
-- slot of that name, and the caller falls back to the plain bag icon.
local function EmptyArt(slotName)
	if emptyArt[slotName] == nil then
		local ok, _, texture = pcall(GetInventorySlotInfo, slotName)
		emptyArt[slotName] = ok and texture or false
	end
	return emptyArt[slotName] or nil
end

-- Outer height of the attached strip panel.
Module.BagStripHeight = SLOT + PAD * 2

-- Backpack, the four carried bags, the reagent pouch and the keyring. Whether
-- the keyring exists can change, so its button is always built.
local function StripBags()
	return { 0, 1, 2, 3, 4, 5, Module.KeyringBag }
end

-- Told apart by item class, the same test the game's own bag buttons use.
local function IsQuiverLink(link)
	local classID = link and select(6, C_Item.GetItemInfoInstant(link))
	return classID ~= nil and classID == Enum.ItemClass.Quiver
end

local function EquippedBagLink(bag)
	local inv = C_Container.ContainerIDToInventoryID(bag)
	return inv and GetInventoryItemLink("player", inv) or nil
end

-- A soul bag, by its bag family (the soul shard bit), as the game marks it.
local SOUL_FAMILY = 4
local function IsSoulBag(bag)
	local _, family = C_Container.GetContainerNumFreeSlots(bag)
	return not IsSecret(family) and family ~= nil and bit.band(family, SOUL_FAMILY) > 0
end

-- Under one stack of arrows or bullets the quiver count turns red.
local LOW_AMMO = 200

-- How many items a bag holds, summed over its slots: projectiles in a quiver,
-- shards in a soul bag.
local function CountAmmo(bag)
	local total = 0
	for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
		local info = C_Container.GetContainerItemInfo(bag, slot)
		local stack = info and info.stackCount
		if not IsSecret(stack) and stack then
			total = total + stack
		end
	end
	return total
end

-- The icon sits one pixel down and right while the button is held. The keyring
-- art keeps its own shape and is centered.
local function PlaceIcon(button, pressed)
	local icon = button.Icon
	local push = pressed and 1 or 0
	icon:ClearAllPoints()
	if button.bagID == Module.KeyringBag then
		local height = SLOT - 4
		icon:SetSize(math.floor(height * KEYRING_ASPECT + 0.5), height)
		icon:SetPoint("CENTER", button, "CENTER", push, -push)
	else
		icon:SetPoint("TOPLEFT", button, "TOPLEFT", 2 + push, -2 - push)
		icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2 + push, 2 - push)
	end
end

-- The game's own bag buttons drop through the same two calls: a bag goes into the
-- bag slot, any other item into the bag that sits there.
local function DropOnBag(self)
	local bag = self.bagID
	if InCombatLockdown() or not bag or not CursorHasItem() then
		return
	end
	if bag == 0 then
		PutItemInBackpack()
		return
	end
	local inv = C_Container.ContainerIDToInventoryID(bag)
	if inv then
		PutItemInBag(inv)
	end
end

local function PickupBag(self)
	local bag = self.bagID
	if InCombatLockdown() or CursorHasItem() or not bag or bag == 0 then
		return
	end
	local inv = C_Container.ContainerIDToInventoryID(bag)
	if inv and GetInventoryItemTexture("player", inv) then
		PickupInventoryItem(inv)
	end
end

-- A key goes into the keyring through the game's own helper. A plain click
-- opens or closes the keyring window.
local function KeyringClick()
	if CursorHasItem() then
		if not InCombatLockdown() and _G.PutKeyInKeyRing then
			_G.PutKeyInKeyRing()
		end
		return
	end
	Module:ToggleKeyring()
end

local function KeyringDrop()
	if not InCombatLockdown() and CursorHasItem() and _G.PutKeyInKeyRing then
		_G.PutKeyInKeyRing()
	end
end

local function AddUsage(bag)
	local total = C_Container.GetContainerNumSlots(bag) or 0
	local free = C_Container.GetContainerNumFreeSlots(bag) or 0
	if total > 0 then
		GameTooltip:AddLine((total - free) .. " / " .. total, K.Colors.silver[1], K.Colors.silver[2], K.Colors.silver[3])
	end
end

-- Bag options

-- The game's own per-bag flags. "Assign to" picks which kinds of new loot a bag
-- takes first, "Ignore" keeps a bag out of cleanup or out of selling all junk.
-- The game stores them, so they work with its sort and sell too.
local GEAR_FLAGS = { "ClassEquipment", "ClassConsumables", "ClassProfessionGoods", "ClassJunk", "ClassQuestItems", "ClassReagents" }

local function Flags()
	return _G.Enum and _G.Enum.BagSlotFlags
end

-- Whether a bag takes the "Assign to" flags: not the backpack, the reagent
-- bag or a profession bag (the game's own rule), and only with a bag in it.
local function CanAssign(bag)
	if bag == 0 or bag == 5 or not EquippedBagLink(bag) then
		return false
	end
	local _, family = C_Container.GetContainerNumFreeSlots(bag)
	return not (not IsSecret(family) and family and family ~= 0)
end

local function GetFlag(bag, flag)
	return C_Container.GetBagSlotFlag(bag, flag) and true or false
end

local function ToggleFlag(bag, flag)
	C_Container.SetBagSlotFlag(bag, flag, not GetFlag(bag, flag))
end

local function BagOptionsMenu(self)
	local bag, flags = self.bagID, Flags()
	if not (bag and flags and C_Container.GetBagSlotFlag and _G.MenuUtil and _G.MenuUtil.CreateContextMenu) then
		return
	end
	if K.MenuBlocked() or (bag ~= 0 and not EquippedBagLink(bag)) then
		return
	end
	_G.MenuUtil.CreateContextMenu(self, function(_, root)
		if CanAssign(bag) then
			root:CreateTitle(_G.BAG_FILTER_ASSIGN_TO or L["Assign To"])
			local labels = _G.BAG_FILTER_LABELS or {}
			for _, key in ipairs(GEAR_FLAGS) do
				local flag = flags[key]
				if flag then
					root:CreateCheckbox(labels[flag] or key, function()
						return GetFlag(bag, flag)
					end, function()
						ToggleFlag(bag, flag)
					end)
				end
			end
		end
		root:CreateTitle(_G.BAG_FILTER_IGNORE or L["Ignore"])
		if bag == 0 then
			root:CreateCheckbox(_G.BAG_FILTER_CLEANUP or L["Cleanup"], function()
				return C_Container.GetBackpackAutosortDisabled()
			end, function()
				C_Container.SetBackpackAutosortDisabled(not C_Container.GetBackpackAutosortDisabled())
			end)
		elseif flags.DisableAutoSort then
			root:CreateCheckbox(_G.BAG_FILTER_CLEANUP or L["Cleanup"], function()
				return GetFlag(bag, flags.DisableAutoSort)
			end, function()
				ToggleFlag(bag, flags.DisableAutoSort)
			end)
		end
		-- Bank bags are never sold from, so only carried bags get this one.
		if bag >= 0 and bag <= 5 then
			local label = _G.SELL_ALL_JUNK_ITEMS_EXCLUDE_FLAG or L["Sell Junk"]
			if bag == 0 then
				root:CreateCheckbox(label, function()
					return C_Container.GetBackpackSellJunkDisabled()
				end, function()
					C_Container.SetBackpackSellJunkDisabled(not C_Container.GetBackpackSellJunkDisabled())
					-- The backpack's switch has no documented event of its own.
					Module:UpdateMerchantButtons()
					if K.UpdateSellAllButton then
						K.UpdateSellAllButton()
					end
				end)
			elseif flags.ExcludeJunkSell then
				root:CreateCheckbox(label, function()
					return GetFlag(bag, flags.ExcludeJunkSell)
				end, function()
					ToggleFlag(bag, flags.ExcludeJunkSell)
				end)
			end
		end
	end)
end

-- A right click with nothing on the cursor opens the bag options. With an item
-- on the cursor, any click drops it on the bag.
local function BagClick(self, mouse)
	if mouse == "RightButton" and not CursorHasItem() then
		GameTooltip:Hide()
		BagOptionsMenu(self)
		return
	end
	DropOnBag(self)
end

local function OnEnter(self)
	K.SetBorderColor(self.KKUI_Border, 1, 1, 1, 1)
	local bag = self.bagID
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")

	if bag == Module.KeyringBag then
		GameTooltip:SetText(L["Keyring"], 1, 1, 1)
		AddUsage(bag)
		GameTooltip:Show()
		return
	end

	if bag == 0 then
		GameTooltip:SetText(L["Backpack"], 1, 1, 1)
	else
		local link = EquippedBagLink(bag)
		local name = link and C_Item.GetItemInfo and C_Item.GetItemInfo(link)
		-- An empty reagent slot only takes a reagent bag, so it says so in the game's
		-- own words.
		local empty = (bag == 5 and _G.EQUIP_CONTAINER_REAGENT) or L["Empty Bag Slot"]
		GameTooltip:SetText(name or empty, 1, 1, 1)
		if IsQuiverLink(link) then
			GameTooltip:AddLine(L["Ammunition"], K.Colors.silver[1], K.Colors.silver[2], K.Colors.silver[3])
		end
	end
	AddUsage(bag)
	if Flags() and C_Container.GetBagSlotFlag and (bag == 0 or EquippedBagLink(bag)) then
		local muted = K.Colors.muted
		GameTooltip:AddLine(L["Right-click for bag options."], muted[1], muted[2], muted[3])
	end
	GameTooltip:Show()
end

local function OnLeave(self)
	if self.__q then
		K.SetBorderColor(self.KKUI_Border, self.__q.r, self.__q.g, self.__q.b, 1)
	else
		K.ResetBorderColor(self.KKUI_Border)
	end
	GameTooltip:Hide()
end

-- The keyring drops out where the game has none, so it leaves no gap.
local function LayoutStrip(strip)
	local gap = C.Bags.Spacing
	local x = PAD
	local keyring = Module.HasKeyring()
	for _, button in ipairs(strip.buttons) do
		if button.bagID == Module.KeyringBag then
			button:SetShown(keyring)
		end
		if button:IsShown() then
			button:ClearAllPoints()
			button:SetPoint("LEFT", strip, "LEFT", x, 0)
			x = x + button:GetWidth() + gap
		end
	end
	strip:SetWidth(math.max(SLOT + PAD * 2, x - gap + PAD))
end

function Module:CreateBagStrip(f)
	if f.BagStrip then
		return f.BagStrip
	end
	local strip = CreateFrame("Frame", nil, f)
	strip:SetHeight(Module.BagStripHeight)
	K.CreateGradientBackground(strip, 0.95)
	K.CreateBorder(strip)
	strip:Hide()

	strip.buttons = {}
	for _, bag in ipairs(StripBags()) do
		local button = CreateFrame("Button", nil, strip)
		button:SetSize(bag == Module.KeyringBag and KEYRING_WIDTH or SLOT, SLOT)
		button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		button.bagID = bag
		K.CreateGradientBackground(button, 0.9)
		K.CreateBorder(button)
		K.StyleButtonStates(button, 2)

		local icon = button:CreateTexture(nil, "ARTWORK")
		button.Icon = icon
		-- An atlas carries its own coordinates, so only the plain icons get cropped.
		if bag ~= Module.KeyringBag then
			icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		end
		PlaceIcon(button)

		local count = button:CreateFontString(nil, "OVERLAY")
		K.SetFont(count, 11, K.FontOutlineStyle())
		count:SetPoint("BOTTOMRIGHT", -2, 2)
		button.Count = count

		button:HookScript("OnEnter", OnEnter)
		button:HookScript("OnLeave", OnLeave)
		button:HookScript("OnMouseDown", function(self)
			PlaceIcon(self, true)
		end)
		button:HookScript("OnMouseUp", function(self)
			PlaceIcon(self)
		end)
		if bag == Module.KeyringBag then
			button:SetScript("OnReceiveDrag", KeyringDrop)
			button:HookScript("OnClick", KeyringClick)
		else
			button:SetScript("OnReceiveDrag", DropOnBag)
			button:HookScript("OnClick", BagClick)
			-- A carried bag can be dragged off the strip, as from the game's own bag
			-- slot.
			if bag ~= 0 then
				button:RegisterForDrag("LeftButton")
				button:SetScript("OnDragStart", PickupBag)
			end
		end

		strip.buttons[#strip.buttons + 1] = button
	end

	LayoutStrip(strip)
	strip:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, -Module.WindowGap())

	f.BagStrip = strip
	return strip
end

local function SetQualityBorder(button, quality)
	if K.SetQualityBorder(button.KKUI_Border, quality) then
		local r, g, b = K.ItemQualityColor(quality)
		button.__q = { r = r, g = g, b = b }
	else
		button.__q = nil
	end
end

local function UpdateKeyringButton(button)
	-- As on the game's bag bar, the key art once the player has held a key.
	button.Icon:SetAtlas(GetCVarBool("showKeyring") and KEYRING_ATLAS or KEYRING_EMPTY_ATLAS)
	button.Icon:SetAlpha(1)
	button.__q = nil
	K.ResetBorderColor(button.KKUI_Border)
	-- The tooltip carries the keyring's usage.
	button.Count:SetText("")
end

local function UpdateBagButton(button, bag)
	local total = C_Container.GetContainerNumSlots(bag) or 0
	local free = C_Container.GetContainerNumFreeSlots(bag) or 0

	if bag == 0 then
		button.Icon:SetTexture(DEFAULT_ICON)
		button.Icon:SetAlpha(1)
		button.__q = nil
		K.ResetBorderColor(button.KKUI_Border)
		button.Count:SetText(total > 0 and free or "")
		return
	end

	local inv = C_Container.ContainerIDToInventoryID(bag)
	local tex = inv and GetInventoryItemTexture("player", inv)
	if tex then
		button.Icon:SetTexture(tex)
		button.Icon:SetAlpha(1)
		SetQualityBorder(button, GetInventoryItemQuality("player", inv))
		-- Ammo for a quiver, shards for a soul bag, the room left for a plain bag.
		if IsQuiverLink(EquippedBagLink(bag)) then
			local ammo = CountAmmo(bag)
			button.Count:SetText(K.ShortValue(ammo))
			if ammo < LOW_AMMO then
				button.Count:SetTextColor(1, 0.25, 0.25)
			else
				button.Count:SetTextColor(1, 1, 1)
			end
		elseif IsSoulBag(bag) then
			button.Count:SetText(K.ShortValue(CountAmmo(bag)))
			button.Count:SetTextColor(0.75, 0.55, 1)
		else
			button.Count:SetText(total > 0 and free or "")
			button.Count:SetTextColor(1, 1, 1)
		end
	else
		button.Icon:SetTexture(EmptyArt(BAG_SLOT_NAME[bag]) or DEFAULT_ICON)
		button.Icon:SetAlpha(0.75)
		button.__q = nil
		K.ResetBorderColor(button.KKUI_Border)
		button.Count:SetText("")
	end
end

function Module:UpdateBagStrip(f)
	local strip = f.BagStrip
	if not strip or not strip:IsShown() then
		return
	end
	LayoutStrip(strip)

	for _, button in ipairs(strip.buttons) do
		local bag = button.bagID
		if bag == Module.KeyringBag then
			UpdateKeyringButton(button)
		else
			UpdateBagButton(button, bag)
		end
		-- A quiver's count runs to four digits.
		K.FitCountText(button.Count, button:GetWidth() - 4)
	end
end

-- Folds the carried-bag strip on the bags or the tab bar on the bank, whichever
-- this window has.
function Module:ToggleBagStrip(f, show)
	local strip = f and (f.BagStrip or f.BankBar)
	if not strip then
		return
	end
	strip:SetShown(show)
	if show then
		if f.BagStrip then
			self:UpdateBagStrip(f)
		end
		if f.BankBar and self.UpdateBankBar then
			self:UpdateBankBar(f)
		end
	end
	self:LayoutContainer(f)
end
