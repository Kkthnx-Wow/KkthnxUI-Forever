--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Slots.lua
	Purpose:
		The item buttons. They use Blizzard's container item button template, so
		click, drag, use, split, and the tooltip keep working, and are reskinned with
		a square icon. Each button carries its own bag id, so a category can mix items
		from every bag in one grid. Buttons live in a pool and are reused across
		relayouts.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

-- Match Core.lua and load only where C_Container is present.
if not (C_Container and C_Container.GetContainerNumSlots) then
	return
end

local Module = K:GetModule("Bags")

local _G = _G
local select = select
local ipairs = ipairs
local pairs = pairs
local IsAltKeyDown = IsAltKeyDown
local InCombatLockdown = InCombatLockdown
local CreateFrame = CreateFrame
local IsSecret = K.IsSecret
local ItemLocation = ItemLocation
local slotLocation
local C_Container = C_Container
local C_Item = C_Item
local GetInventoryItemTexture = GetInventoryItemTexture

-- Interface\Icons\ui-hud-actionbar-bag, the game's empty backpack slot icon.
local BACKPACK_ICON = 7349174
local SetItemButtonTexture = SetItemButtonTexture
local SetItemButtonCount = SetItemButtonCount
local SetItemButtonDesaturated = SetItemButtonDesaturated
local SetItemButtonTextureVertexColor = SetItemButtonTextureVertexColor
local CooldownFrame_Set = CooldownFrame_Set
local GetInventoryItemLink = GetInventoryItemLink

local Enum = Enum
local C_NewItems = C_NewItems
local POOR = Enum.ItemQuality and Enum.ItemQuality.Poor or 0
-- The game's quality glow atlases for new items, the set its own bags use.
local NEW_ITEM_ATLAS_BY_QUALITY = NEW_ITEM_ATLAS_BY_QUALITY
local REAGENT_BAG = Enum.BagIndex and Enum.BagIndex.ReagentBag or 5

-- The classic quest yellow.
local QUEST_COLOR = { 1, 0.82, 0 }

-- A custom tint is left alone by the GUI's border color refresh.
local function SetBorder(button, r, g, b, custom)
	local border = button.KKUI_Border
	if not border then
		return
	end
	border.__customColor = custom or nil
	border:SetVertexColor(r, g, b, 1)
end

-- The markers are drawn for a button of 34 and follow its size.
local MARKER_BASE = 34

local function KeepSize(button, region)
	if region and region.GetSize then
		local width, height = region:GetSize()
		if width and height and width > 0 and height > 0 then
			button.__markers[region] = { width, height }
		end
	end
end

local function SizeMarkers(button, size)
	if button.__markerSize == size then
		return
	end
	button.__markerSize = size
	local scale = size / MARKER_BASE
	for region, base in pairs(button.__markers) do
		region:SetSize(base[1] * scale, base[2] * scale)
	end
end

-- The template's own regions (Count, Cooldown, JunkIcon, quest, glow) are kept
-- and only moved inside the border.
local function Skin(button)
	if button.__kkuiSkinned then
		return
	end
	button.__kkuiSkinned = true

	local nt = button.GetNormalTexture and button:GetNormalTexture()
	if nt then
		nt:SetAlpha(0)
	end
	if button.SetNormalTexture then
		button:SetNormalTexture(0)
	end
	if button.IconBorder then
		button.IconBorder:SetAlpha(0)
	end
	if button.SlotArt then
		button.SlotArt:SetAlpha(0)
	end
	if button.SlotBackground then
		button.SlotBackground:SetAlpha(0)
	end
	if button.BattlepayItemTexture then
		button.BattlepayItemTexture:SetAlpha(0)
	end

	local icon = button.icon or _G[button:GetName() .. "IconTexture"]
	if icon then
		button.KKUI_Icon = icon
		-- The template rounds the icon with common-iconmask, which reads as a second
		-- frame with dark corners inside a square border.
		if button.Mask then
			for _, region in ipairs({ icon, button.searchOverlay, button.ItemContextOverlay }) do
				if region.RemoveMaskTexture then
					region:RemoveMaskTexture(button.Mask)
				end
			end
		end
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	end

	K.CreateBackground(button, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.CreateBorder(button)
	-- The border set's hover, pressed and checked looks, on the icon.
	K.StyleButtonStates(button, 1)

	if button.Count then
		button.Count:ClearAllPoints()
		button.Count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
	end

	-- The junk coin sits top-left in the template, under the item level. Top-right
	-- only holds the favorite star, which junk does not carry.
	if button.JunkIcon then
		button.JunkIcon:ClearAllPoints()
		button.JunkIcon:SetPoint("TOPRIGHT", button, "TOPRIGHT", -1, -1)
	end

	if button.Cooldown then
		button.Cooldown:ClearAllPoints()
		button.Cooldown:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		button.Cooldown:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
		K.StyleCooldownSwipe(button.Cooldown)
	end

	local ilvl = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(ilvl, 12, K.FontOutlineStyle())
	ilvl:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
	button.KKUI_ItemLevel = ilvl

	-- Bind status, bottom-left, clear of the stack count on the right.
	local bind = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(bind, 11, K.FontOutlineStyle())
	bind:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 2, 2)
	bind:SetTextColor(K.Colors.gold[1], K.Colors.gold[2], K.Colors.gold[3])
	button.KKUI_Bind = bind

	-- Blizzard's quest bang texture carries padding sized for the default bag
	-- button and does not line up here, so the QuestNormal atlas is placed
	-- instead.
	local questBang = button:CreateTexture(nil, "OVERLAY", nil, 2)
	questBang:SetAtlas("QuestNormal")
	questBang:SetSize(22, 22)
	questBang:SetPoint("LEFT", button, "LEFT", -4, 0)
	questBang:Hide()
	button.KKUI_QuestBang = questBang

	-- Pawn upgrade arrow, drawn with Blizzard's own atlas. Gear has no stack
	-- count, so on the right edge it covers neither the item level nor the bind
	-- text.
	local pawn = button:CreateTexture(nil, "OVERLAY", nil, 2)
	pawn:SetAtlas("bags-greenarrow")
	pawn:SetSize(16, 16)
	pawn:SetPoint("RIGHT", button, "RIGHT", 2, 0)
	pawn:Hide()
	button.KKUI_Pawn = pawn

	local star = button:CreateTexture(nil, "OVERLAY", nil, 2)
	star:SetAtlas("auctionhouse-icon-favorite")
	star:SetSize(12, 12)
	star:SetPoint("TOPRIGHT", button, "TOPRIGHT", 1, 1)
	star:Hide()
	button.KKUI_Fav = star

	-- Marks items of a saved equipment set, so a set piece is not sold or deleted
	-- by mistake.
	local setMark = button:CreateTexture(nil, "OVERLAY", nil, 2)
	setMark:SetSize(6, 6)
	setMark:SetPoint("BOTTOM", button, "BOTTOM", 0, 2)
	setMark:SetColorTexture(K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3], 1)
	setMark:Hide()
	button.KKUI_Set = setMark

	button.__markers = {}
	for _, region in ipairs({ questBang, pawn, star, setMark }) do
		KeepSize(button, region)
	end
	KeepSize(button, button.JunkIcon)
	KeepSize(button, button.NewItemTexture)
	KeepSize(button, button.flash)

	-- Alt-click pins or unpins the item. It has no default bag action, and a hook
	-- leaves the template's secure click handler in place.
	if not button.__kkuiFavHook then
		button.__kkuiFavHook = true
		button:HookScript("OnClick", function(self)
			if IsAltKeyDown() then
				Module:ToggleFavorite(self)
			end
		end)
		-- Hooked, never a script write on the secure button, so the item use path
		-- stays clean.
		button:HookScript("OnMouseUp", function(self, mouseButton)
			if mouseButton == "MiddleButton" and Module.ShowAssignMenu then
				Module:ShowAssignMenu(self)
			end
		end)
		-- The template has nothing to show for the free slot button. The holder owns
		-- the tooltip, since GameTooltip refreshes itself through its owner's
		-- UpdateTooltip, and the button's own one finds an empty slot and hides it.
		button:HookScript("OnEnter", function(self)
			local free = self.__kkuiFree
			if not free then
				return
			end
			GameTooltip:SetOwner(self:GetParent(), "ANCHOR_RIGHT")
			GameTooltip:SetText(L["Free Slots"], 1, 1, 1)
			-- A special bag's free slots name the bag, since only its own kind fits.
			local bag = self.__kkuiFreeBag
			if bag then
				local name = bag == REAGENT_BAG and L["Reagent Bag"]
				if not name then
					local inv = C_Container.ContainerIDToInventoryID(bag)
					local link = inv and GetInventoryItemLink("player", inv)
					name = link and C_Item.GetItemInfo(link)
				end
				if name then
					GameTooltip:AddLine(name, K.Colors.gold[1], K.Colors.gold[2], K.Colors.gold[3])
				end
			end
			if self.__kkuiTotal then
				GameTooltip:AddLine(string.format(L["%d of %d slots free"], free, self.__kkuiTotal), K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
			end
			GameTooltip:AddLine(L["Drop an item here to put it in the first free slot."], K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3], true)
			GameTooltip:Show()
		end)
		-- The template's leave handler only knows about tooltips the button owns.
		button:HookScript("OnLeave", function(self)
			if GameTooltip:IsOwned(self:GetParent()) then
				GameTooltip:Hide()
			end
		end)
	end
end

-- Blizzard has no upgrade API, so the arrow needs Pawn. Pawn can answer nil
-- while it is still loading the item's data, so it is asked again, up to this
-- many times per item.
local PAWN_TRIES = 10

function Module:UpdatePawn(button, link)
	local arrow = button.KKUI_Pawn
	if not arrow then
		return
	end
	link = link or button.__pawnLink
	if link ~= button.__pawnLink then
		button.__pawnLink = link
		button.__pawnTries = 0
	end

	if not C.Bags.PawnArrows or not link or not _G.PawnShouldItemLinkHaveUpgradeArrowUnbudgeted then
		arrow:Hide()
		return
	end

	-- Pawn raises its own error when asked before it has initialized. PawnIsReady
	-- is its public check for that.
	local isUpgrade
	local ready = _G.PawnIsReady
	if ready and ready() then
		isUpgrade = _G.PawnShouldItemLinkHaveUpgradeArrowUnbudgeted(link, true)
	end
	if isUpgrade == nil then
		arrow:Hide()
		-- One timer per button, however many relayouts ask.
		local tries = button.__pawnTries or 0
		if not button.__pawnPending and tries < PAWN_TRIES then
			button.__pawnTries = tries + 1
			button.__pawnPending = true
			C_Timer.After(0.5, function()
				button.__pawnPending = nil
				Module:UpdatePawn(button)
			end)
		end
	else
		arrow:SetShown(isUpgrade)
	end
end

-- The relayout moves the item to or from the Favorites section.
function Module:ToggleFavorite(button)
	local info = C_Container.GetContainerItemInfo(button:GetBagID(), button:GetID())
	local itemID = info and info.itemID
	if IsSecret(itemID) or not itemID then
		return
	end
	K:SetConfig({ "Bags", "Favorites", itemID }, not C.Bags.Favorites[itemID] or nil)
	self:UpdateAll()
	if K.UpdateSellAllButton then
		K.UpdateSellAllButton()
	end
end

-- Buttons keep a stable name so their template sub-frames resolve. Each lives
-- in a plain holder frame that carries the bag id through SetID, which the
-- secure template reads as GetParent():GetID(). A bag field written onto the
-- button would taint the secure click, and the client then forbids the
-- protected UseContainerItem.
local function BuildSlot(container, index)
	local holder = CreateFrame("Frame", nil, container)
	local button = CreateFrame("ItemButton", container.slotPrefix .. index, holder, "ContainerFrameItemButtonTemplate")
	button:SetAllPoints(holder)
	Skin(button)
	container.pool[index] = button
	return button
end

-- Each container keeps its own pool, so the bag and bank grids do not share
-- buttons while both are open.
function Module:AcquireSlot(container)
	container.pool = container.pool or {}
	container.poolUsed = (container.poolUsed or 0) + 1
	local index = container.poolUsed
	local button = container.pool[index]
	if not button then
		-- A secure item button created in combat is tainted for good, and the client
		-- then forbids the protected UseContainerItem on it. The refresh after combat
		-- fills what was skipped.
		if InCombatLockdown() then
			container.poolUsed = container.poolUsed - 1
			Module:RefreshAfterCombat()
			return nil
		end
		button = BuildSlot(container, index)
	end
	local holder = button:GetParent()
	holder:Show()
	button:Show()
	return button
end

-- Builds every item button a container could need while out of combat, since
-- none can be created in a fight.
function Module:PrewarmSlots(container)
	if InCombatLockdown() or not container or not container.bags then
		return
	end
	local total = 0
	for _, bag in ipairs(container.bags) do
		total = total + (C_Container.GetContainerNumSlots(bag) or 0)
	end
	container.pool = container.pool or {}
	for index = #container.pool + 1, total do
		BuildSlot(container, index):GetParent():Hide()
	end
end

function Module:ReleaseSlots(container)
	if container.pool then
		for i = 1, #container.pool do
			container.pool[i]:GetParent():Hide()
		end
	end
	container.poolUsed = 0
end

-- Neither a gray with a look the character has not collected nor a starred item
-- is sold, so they are not junk.
local function IsJunk(info)
	local itemID = not IsSecret(info.itemID) and info.itemID or nil
	if itemID and C.Bags.Favorites and C.Bags.Favorites[itemID] then
		return false
	end
	local flagged = itemID and C.Bags.JunkList and C.Bags.JunkList[itemID]
	local quality = info.quality
	local grey = not IsSecret(quality) and quality == POOR and not K.IsUncollectedAppearance(info.hyperlink)
	return (grey or flagged) and not info.hasNoValue and true or false
end

local function Desaturated(info, isJunk)
	return info.isLocked or (C.Bags.DesaturateJunk and isJunk) or false
end

local function SetCooldown(button, bag, slot)
	if button.Cooldown then
		local start, duration, enable = C_Container.GetContainerItemCooldown(bag, slot)
		if not (IsSecret(start) or IsSecret(duration)) then
			CooldownFrame_Set(button.Cooldown, start, duration, enable)
		end
	end
end

-- For the events that change one look only (see Core.lua). Empty slots carry no
-- cooldown or lock.
function Module:UpdateSlotCooldown(button)
	local bag, slot = button:GetParent():GetID(), button:GetID()
	if C_Container.HasContainerItem(bag, slot) then
		SetCooldown(button, bag, slot)
	end
end

function Module:UpdateSlotLock(button)
	local info = C_Container.GetContainerItemInfo(button:GetParent():GetID(), button:GetID())
	if info then
		SetItemButtonDesaturated(button, Desaturated(info, IsJunk(info)))
	end
end

-- info (optional) is the slot's GetContainerItemInfo when the caller has read
-- it already. Returns the slot's quest info, for a caller that needs that next.
function Module:UpdateSlot(button, bag, slot, info)
	-- The bag id goes on the holder, never on the button (see BuildSlot).
	local holder = button:GetParent()
	holder:SetID(bag)
	button:SetID(slot)
	-- Set again by the layout only for the free slot button.
	button.__kkuiFree = nil
	button.__kkuiTotal = nil
	button.__kkuiFreeBag = nil

	info = info or C_Container.GetContainerItemInfo(bag, slot)
	local size = C.Bags.ButtonSize
	holder:SetSize(size, size)
	SizeMarkers(button, size)

	if not info then
		-- An empty slot stays a drop target.
		SetItemButtonTexture(button, nil)
		-- The game's own empty slot art. The next item texture replaces it.
		local empty = button.KKUI_Icon
		-- Empty slots show a grayed bag icon, as the game's combined bags do. A
		-- special bag (quiver, ammo pouch, soul bag) shows its own icon, a general
		-- slot the backpack one, and the keyring (bag -1 on Forever) its key chain
		-- art.
		local keyring = bag == Module.KeyringBag
		local bagIcon
		if empty and bag >= -1 and not keyring then
			local _, family = C_Container.GetContainerNumFreeSlots(bag)
			if family and family ~= 0 and bag > 0 then
				bagIcon = GetInventoryItemTexture("player", C_Container.ContainerIDToInventoryID(bag))
			end
			bagIcon = bagIcon or BACKPACK_ICON
		end
		if empty and empty.SetAtlas then
			-- Under a bag icon the game uses its darker blank slot art. SetAtlas sets
			-- the coordinates of that one cell, so resetting them to 0 and 1 would show
			-- the whole sheet.
			empty:SetAtlas((keyring and "bags-item-slot-keychain") or (bagIcon and "bags-item-slot-blank") or "bags-item-slot64")
			if keyring then
				-- The key chain art carries its own bevel, so it is cropped inside its own
				-- cell by the same 8% the item icons lose.
				local left, top, _, bottom, right = empty:GetTexCoord()
				local dx, dy = (right - left) * 0.08, (bottom - top) * 0.08
				empty:SetTexCoord(left + dx, right - dx, top + dy, bottom - dy)
			end
			empty:Show()
		end
		SetItemButtonCount(button, 0)
		SetItemButtonDesaturated(button, false)
		SetItemButtonTextureVertexColor(button, 1, 1, 1)
		-- The game's own tint has half alpha, so the dark slot art shows through.
		local overlay = button.KKUI_EmptyBag
		if bagIcon then
			if not overlay then
				overlay = button:CreateTexture(nil, "ARTWORK", nil, 1)
				overlay:SetAllPoints(empty)
				overlay:SetTexCoord(0.08, 0.92, 0.08, 0.92)
				overlay:SetDesaturated(true)
				button.KKUI_EmptyBag = overlay
			end
			overlay:SetTexture(bagIcon)
			-- Client color data, read here and not cached at load.
			local tint = _G.EMPTY_BAG_SLOT_EFFECT_COLOR
			if tint then
				overlay:SetVertexColor(tint:GetRGBA())
			else
				overlay:SetVertexColor(0.65, 0.58, 0.5, 0.5)
			end
			overlay:Show()
		elseif overlay then
			overlay:Hide()
		end
		if button.KKUI_ItemLevel then
			button.KKUI_ItemLevel:SetText("")
		end
		if button.KKUI_Bind then
			button.KKUI_Bind:SetText("")
		end
		if button.KKUI_Pawn then
			button.__pawnLink = nil
			button.KKUI_Pawn:Hide()
		end
		if button.JunkIcon then
			button.JunkIcon:Hide()
		end
		if button.IconQuestTexture then
			button.IconQuestTexture:Hide()
		end
		if button.KKUI_QuestBang then
			button.KKUI_QuestBang:Hide()
		end
		if button.NewItemTexture then
			button.NewItemTexture:Hide()
		end
		if button.KKUI_Fav then
			button.KKUI_Fav:Hide()
		end
		if button.KKUI_Set then
			button.KKUI_Set:Hide()
		end
		K.ResetBorderColor(button.KKUI_Border)
		if button.Cooldown then
			CooldownFrame_Set(button.Cooldown, 0, 0, 0)
		end
		return
	end

	if button.KKUI_EmptyBag then
		button.KKUI_EmptyBag:Hide()
	end
	SetItemButtonTexture(button, info.iconFileID)
	-- SetItemButtonTexture puts the crop back to the full texture, and the icon's
	-- own rounded frame would show inside the border.
	if button.KKUI_Icon then
		button.KKUI_Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	SetItemButtonCount(button, info.stackCount)
	-- Two pixels inside the border on each side, for a four digit stack.
	K.FitCountText(button.Count, button:GetWidth() - 4)

	local quality = info.quality
	local isJunk = IsJunk(info)
	SetItemButtonDesaturated(button, Desaturated(info, isJunk))
	if C.Bags.TintUnusable and self:IsUnusableGear(bag, slot, info.itemID) then
		SetItemButtonTextureVertexColor(button, 1, 0.1, 0.1)
	else
		SetItemButtonTextureVertexColor(button, 1, 1, 1)
	end

	K.SetQualityBorder(button.KKUI_Border, quality)

	if button.KKUI_Fav then
		button.KKUI_Fav:SetShown(not IsSecret(info.itemID) and info.itemID and C.Bags.Favorites[info.itemID] and true or false)
	end

	if button.JunkIcon then
		button.JunkIcon:SetShown(C.Bags.JunkIcon and isJunk or false)
	end

	-- Quest items get a yellow border, and the bang when they start a quest (a
	-- quest id that is not yet active).
	local quest = C_Container.GetContainerItemQuestInfo(bag, slot)
	local isStarter = quest and quest.questID and not quest.isActive
	if button.IconQuestTexture then
		button.IconQuestTexture:Hide() -- misaligned here, KKUI_QuestBang replaces it
	end
	if button.KKUI_QuestBang then
		button.KKUI_QuestBang:SetShown(C.Bags.QuestColor and isStarter and true or false)
	end
	if C.Bags.QuestColor and quest and (quest.isQuestItem or quest.questID) then
		SetBorder(button, QUEST_COLOR[1], QUEST_COLOR[2], QUEST_COLOR[3], true)
	end

	-- New-item glow, but never on junk.
	if button.NewItemTexture then
		local isNew = C.Bags.ShowNewItems and C_NewItems and C_NewItems.IsNewItem and C_NewItems.IsNewItem(bag, slot)
		local known = not IsSecret(quality) and quality or nil
		local show = isNew and known ~= POOR and true or false
		if show then
			-- Tinted by quality, white when the quality is unknown or hidden.
			local atlas = known and NEW_ITEM_ATLAS_BY_QUALITY and NEW_ITEM_ATLAS_BY_QUALITY[known]
			button.NewItemTexture:SetAtlas(atlas or "bags-glow-white")
		end
		button.NewItemTexture:SetShown(show)
		-- The template's glow starts at alpha 0 and only its animations make it
		-- visible.
		local glow, flash = button.newitemglowAnim, button.flashAnim
		if glow and flash then
			if show then
				if not glow:IsPlaying() then
					flash:Play()
					glow:Play()
				end
			elseif glow:IsPlaying() or flash:IsPlaying() then
				glow:Stop()
				flash:Stop()
			end
		end
	end

	SetCooldown(button, bag, slot)

	if button.KKUI_ItemLevel then
		local text = ""
		if C.Bags.ShowItemLevel and not IsSecret(info.itemID) and info.itemID then
			-- Only weapons and armor carry a meaningful item level. Shirts and tabards
			-- are Armor but have none worth showing.
			local _, _, _, equipLoc, _, classID = C_Item.GetItemInfoInstant(info.itemID)
			local weaponClass = Enum.ItemClass and Enum.ItemClass.Weapon or 2
			local armorClass = Enum.ItemClass and Enum.ItemClass.Armor or 4
			local isGear = (classID == weaponClass or classID == armorClass) and equipLoc ~= "INVTYPE_BODY" and equipLoc ~= "INVTYPE_TABARD"
			if isGear then
				-- One location reused for every slot, so a relayout does not build a table
				-- per gear item.
				if not slotLocation then
					slotLocation = ItemLocation:CreateEmpty()
				end
				local loc = slotLocation
				loc:SetBagAndSlot(bag, slot)
				if C_Item.DoesItemExist(loc) then
					local level = C_Item.GetCurrentItemLevel(loc)
					if level and level > 1 then
						-- White below uncommon, as on the character window. The border color can
						-- be too dark to read on an icon.
						local r, g, b, isQuality = K.ItemQualityColor(quality)
						if not isQuality then
							r, g, b = 1, 1, 1
						end
						text = level
						button.KKUI_ItemLevel:SetTextColor(r, g, b)
					end
				end
			end
		end
		button.KKUI_ItemLevel:SetText(text)
	end

	self:UpdatePawn(button, info.hyperlink)

	-- Bind on equip or bind on use, on an item that has not bound yet.
	if button.KKUI_Bind then
		local text = ""
		if C.Bags.ShowItemBind and info.hyperlink and not info.isBound and not IsSecret(info.itemID) then
			local bindType = select(14, C_Item.GetItemInfo(info.hyperlink))
			if bindType == nil then
				-- Not cached yet. ItemInfoArrived redraws once it is.
				Module.pendingItems[info.itemID] = true
			elseif bindType == 2 then
				text = "BoE"
			elseif bindType == 3 then
				text = "BoU"
			end
		end
		button.KKUI_Bind:SetText(text)
	end

	if button.KKUI_Set then
		local inSet = false
		if C.Bags.ShowEquipmentSet then
			inSet = C_Container.GetContainerItemEquipmentSetInfo(bag, slot)
		end
		button.KKUI_Set:SetShown(inSet and true or false)
	end
	return quest
end
