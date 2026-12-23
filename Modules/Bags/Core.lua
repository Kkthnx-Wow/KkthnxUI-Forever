--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Core.lua
	Purpose:
		An all-in-one, auto categorized bag and bank replacement built on the
		C_Container API. This file owns the module, the shared container window, the
		categorized layout, the refresh pipeline, and the hooks that make the window
		follow Blizzard's bags. Item buttons live in Slots.lua, the section rules in
		Categories.lua, and the bank window in Bank.lua.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

-- Every call into the bank window (Bank.lua) is guarded, so the bags still work
-- if that file is not loaded.
if not (C_Container and C_Container.GetContainerNumSlots) then
	return
end

local Module = K:NewModule("Bags")

local _G = _G
local ceil = math.ceil
local floor = math.floor
local max = math.max
local min = math.min
local ipairs = ipairs
local select = select
local tinsert = table.insert
local tsort = table.sort
local pairs = pairs
local wipe = wipe
local Enum = Enum
local IsSecret = K.IsSecret

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local GetMoney = GetMoney
local CoinString = K.CoinString
local C_Container = C_Container
local C_Item = C_Item
local SetItemButtonCount = SetItemButtonCount
local C_Timer = C_Timer
local C_CurrencyInfo = C_CurrencyInfo

-- Backpack, the four bags, and the reagent bag.
Module.BagIDs = { 0, 1, 2, 3, 4, 5 }

-- The top band holds the search box and the toolbar, the bottom band the money
-- and free-slot readouts, and the item grid sits between them.
local MARGIN = 12
local TOP_BAND = 40
-- Money and free slots share one line. Tracked currencies take a second one
-- above it when there are any.
local INFO_BAND = 25
local CURRENCY_BAND = 47
local HEADER_H = 16
local GROUP_GAP = 6
-- Below the last row, the same as between the search box and the first one.
local GRID_FOOT = 10
-- Between two columns of sections, and the screen height a window leaves free for
-- its spot above the bottom bars and the strip below it.
local COLUMN_GAP = 16
local SCREEN_ROOM = 148
-- The narrowest item grid: the search box, 6, and the window's toolbar buttons.
local MIN_ROW = { KKUI_BagFrame = 370, KKUI_KeyringFrame = 190 }
local MIN_ROW_DEFAULT = 252
-- The bands of AzeriteUI and Steel reach 3 out of each button, so at the default
-- spacing of 6 two borders touch. Every other style leaves a gap there.
local BORDER_ROOM = { AzeriteUI = 2, KkthnxUI_Steel = 2 }
-- The strip or bank bar below a window, and a button standing above it.
local STRIP_HEIGHT = 40
local ABOVE_WINDOW = 26
-- What a sell or send button needs beside the search box. Decided by the window
-- and not by the label, so the button stays in place as junk is sold.
local BUTTON_ROOM = 100

local function BorderRoom()
	return BORDER_ROOM[K.GetBorderStyle()] or 0
end

Module.BorderRoom = BorderRoom

-- Between two windows, or a window and its strip.
function Module.WindowGap()
	return 6 + BorderRoom()
end

-- The reagent pouch, so its free slots can sit under its own shelf.
local REAGENT_BAG = Enum.BagIndex and Enum.BagIndex.ReagentBag or 5

-- The keyring is bag -1 and only exists where the game says it shows one (WoW
-- Forever does, Retail does not).
local KEYRING_BAG = Enum.BagIndex and Enum.BagIndex.Keyring or -1
Module.KeyringBag = KEYRING_BAG

function Module.HasKeyring()
	return C_ActionBar and C_ActionBar.ShouldShowKeyring and C_ActionBar.ShouldShowKeyring() and true or false
end

-- Whether a spell is waiting for an item target (Disenchant, a sharpening
-- stone, a poison, an enchant). UseContainerItem or a pickup would then hand
-- the item to the spell instead of selling or moving it.
function Module.SpellWantsItem()
	local wants = (SpellIsTargeting and SpellIsTargeting()) or (SpellCanTargetItem and SpellCanTargetItem()) or (SpellCanTargetItemID and SpellCanTargetItemID())
	return wants and true or false
end

-- Higher quality first, then identical item ids together. LayoutContainer
-- captures the keys secret-safe, so no secret value is compared here.
local function SortEntry(a, b)
	if a[3] ~= b[3] then
		return a[3] > b[3]
	end
	return a[4] < b[4]
end

-- Cached so a relayout does not query the client again.
local mergeableCache = {}
local function Mergeable(itemID)
	if itemID == 0 then
		return false
	end
	local cached = mergeableCache[itemID]
	if cached == nil then
		local maxStack = select(8, C_Item.GetItemInfo(itemID))
		-- nil while the item is still loading. The next relayout asks again.
		cached = (maxStack and maxStack > 1) or false
		if maxStack then
			mergeableCache[itemID] = cached
		else
			Module.pendingItems[itemID] = true
		end
	end
	return cached
end

-- Fold entries for the same stackable item into one, summing their counts. The
-- kept entry gains a mergeCount, which its button shows.
local function MergeList(list)
	local out, seen = {}, {}
	for _, entry in ipairs(list) do
		local id = entry[4]
		local mergeKey = (id ~= 0 and Mergeable(id)) and id or nil
		if mergeKey and seen[mergeKey] then
			local rep = seen[mergeKey]
			rep.mergeCount = (rep.mergeCount or rep[5] or 1) + (entry[5] or 1)
			-- Kept so a stack count change can redraw the total without a relayout.
			rep.members = rep.members or { rep }
			rep.members[#rep.members + 1] = entry
			entry.rep = rep
		else
			out[#out + 1] = entry
			if mergeKey then
				seen[mergeKey] = entry
			end
		end
	end
	return out
end

-- Section headers

local function AcquireHeader(container)
	container.headers = container.headers or {}
	container.headerUsed = (container.headerUsed or 0) + 1
	local header = container.headers[container.headerUsed]
	if not header then
		header = CreateFrame("Button", nil, container)
		header:SetHeight(HEADER_H)
		header.Toggle = header:CreateFontString(nil, "OVERLAY")
		K.SetFont(header.Toggle, 13, K.FontOutlineStyle())
		header.Toggle:SetPoint("LEFT", header, "LEFT", 0, 0)
		header.Toggle:SetTextColor(K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3])
		header.Text = header:CreateFontString(nil, "OVERLAY")
		K.SetFont(header.Text, 13, K.FontOutlineStyle())
		header.Text:SetPoint("LEFT", header.Toggle, "RIGHT", 4, 0)
		-- A long name ends at its own column.
		header.Text:SetPoint("RIGHT", header, "RIGHT", 0, 0)
		header.Text:SetJustifyH("LEFT")
		header.Text:SetWordWrap(false)
		header.Text:SetTextColor(K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3])
		header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		header:SetScript("OnClick", function(self, button)
			if button == "RightButton" then
				if Module.ShowGroupMenu then
					Module:ShowGroupMenu(self)
				end
			elseif not container.searching then
				Module:ToggleCategory(self.catKey)
			end
		end)
		container.headers[container.headerUsed] = header
	end
	-- A stale group name from the last layout would lead the right-click menu to
	-- the wrong section.
	header.catKey = nil
	header.groupName = nil
	header:Show()
	return header
end

local function ReleaseHeaders(container)
	if container.headers then
		for i = 1, #container.headers do
			container.headers[i]:Hide()
		end
	end
	container.headerUsed = 0
end

-- The choice is kept across sessions.
function Module:ToggleCategory(key)
	if not key then
		return
	end
	local collapsed = C.Bags.Collapsed
	K:SetConfig({ "Bags", "Collapsed", key }, not collapsed[key] or nil)
	self:UpdateAll()
end

-- Categorized layout

-- Vendor value of a list of bag entries (bag, slot, quality, itemID, stack),
-- counting only what the Sell button would sell. An item not cached yet is
-- asked for again once its data arrives.
local function JunkShelfValue(list)
	local total = 0
	local isForSale = K.IsJunkForSale
	for _, entry in ipairs(list) do
		local itemID = entry[4]
		local info = itemID and itemID > 0 and isForSale and C_Container.GetContainerItemInfo(entry[1], entry[2])
		if info and isForSale(entry[1], entry[2], info, true) then
			local price = select(11, C_Item.GetItemInfo(itemID))
			if price == nil then
				Module.pendingItems[itemID] = true
			elseif price > 0 then
				total = total + price * (entry[5] or 1)
			end
		end
	end
	return total
end

-- The stock count hides itself at one, which is when the number matters most,
-- so the text is set directly.
local function SetFreeCount(button, count, total)
	-- Read by the tooltip hook in Slots.lua.
	button.__kkuiFree = count
	button.__kkuiTotal = total
	SetItemButtonCount(button, count)
	if button.Count then
		button.Count:SetText(count)
		button.Count:Show()
	end
end

-- Stand-in for the free slot button, which is an item button on the first empty
-- slot. With full bags there is none, so this keeps the spot and the "0".
local function FullSlotButton(f)
	local button = f.FullSlot
	if button then
		return button
	end
	button = CreateFrame("Frame", nil, f)
	K.CreateBackground(button, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.CreateBorder(button)
	local art = button:CreateTexture(nil, "ARTWORK")
	art:SetPoint("TOPLEFT", 1, -1)
	art:SetPoint("BOTTOMRIGHT", -1, 1)
	-- The keyring window shows the key chain slot, the same as its empty slots.
	local keyringOnly = f.bags and #f.bags == 1 and f.bags[1] == KEYRING_BAG
	art:SetAtlas(keyringOnly and "bags-item-slot-keychain" or "bags-item-slot64")
	if keyringOnly then
		-- The same 8% crop as the keyring's empty slots (Slots.lua), past its bevel.
		local left, top, _, bottom, right = art:GetTexCoord()
		local dx, dy = (right - left) * 0.08, (bottom - top) * 0.08
		art:SetTexCoord(left + dx, right - dx, top + dy, bottom - dy)
	end
	local text = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(text, 14, K.FontOutlineStyle())
	text:SetPoint("CENTER", 0, 0)
	text:SetText("0")
	local red = K.Colors.negative
	text:SetTextColor(red[1], red[2], red[3])
	button:EnableMouse(true)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(L["No free slots"], 1, 1, 1)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	f.FullSlot = button
	return button
end

-- Rebuild one container's grid from the current contents of its bags.
function Module:LayoutContainer(f)
	if not f or not f:IsShown() then
		return
	end
	if f.FullSlot then
		f.FullSlot:Hide()
	end
	local cfg = C.Bags
	local size = cfg.ButtonSize
	local space = cfg.Spacing + BorderRoom()
	local perRow = f.perRow or cfg.BagsPerRow
	local step = size + space
	local rowWidth = perRow * step - space
	-- A running search holds folded sections open, so every item it finds shows.
	f.searching = self:IsSearching(f)

	self:ReleaseSlots(f)
	ReleaseHeaders(f)
	-- What the last search read may be out of date by now (Search.CachedFacts).
	if f.factsCache then
		wipe(f.factsCache)
	end

	-- The strip is its own panel below the frame and needs no room in here.
	if f.BagStrip and f.BagStrip:IsShown() then
		self:UpdateBagStrip(f)
	end

	-- Empties in a special bag (a quiver, ammo pouch, soul bag, the reagent pouch)
	-- only take items of that kind, so each kind gets its own trailing button.
	-- Reagent empties go under the reagent shelf when it is shown as its own
	-- ungrouped section. A single-pouch window has no categories.
	local useCategories = cfg.Categories and not f.noCategories
	local splitReagent = useCategories and cfg.ReagentBagSection and self:IsSectionOn("ReagentBag") and not (cfg.CategoryGroup and cfg.CategoryGroup.ReagentBag)
	local buckets, empties, reagentEmpties = {}, {}, {}
	local special, specialOrder = {}, {}
	local totalSlots = 0
	-- What each slot held at this layout, so a change of stack counts alone can
	-- redraw only those buttons (see CountChanges).
	local records = {}
	-- What this layout has read of each slot, by bag * 1000 + slot, so drawing and
	-- searching do not ask the game again.
	local infos, quests = {}, {}
	f.slotRecords = records
	f.slotCategories = useCategories
	for _, bag in ipairs(f.bags) do
		local numSlots = C_Container.GetContainerNumSlots(bag) or 0
		local bagRecords = { size = numSlots }
		records[bag] = bagRecords
		-- A one-bag window (the detached reagent pouch, the keyring) treats its own
		-- bag as general.
		local mixed = #f.bags > 1
		local _, family = C_Container.GetContainerNumFreeSlots(bag)
		local isReagent = mixed and bag == REAGENT_BAG and not f.isBank
		local pool = empties
		if isReagent then
			pool = splitReagent and reagentEmpties or nil
		elseif mixed and family and family ~= 0 then
			pool = nil
		end
		if not pool then
			local kind = isReagent and "reagent" or family
			pool = special[kind]
			if not pool then
				pool = { bag = bag }
				special[kind] = pool
				specialOrder[#specialOrder + 1] = kind
			end
		end
		if pool == empties then
			totalSlots = totalSlots + numSlots
		elseif pool ~= reagentEmpties then
			pool.total = (pool.total or 0) + numSlots
		end
		for slot = 1, numSlots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info then
				infos[bag * 1000 + slot] = info
				local key = useCategories and self:GetCategory(bag, slot, info) or "All"
				buckets[key] = buckets[key] or {}
				-- Secret fields drop to a low value, so they never enter a comparison.
				local quality = info.quality
				local itemID = info.itemID
				local stack = info.stackCount
				local entry = {
					bag,
					slot,
					(not IsSecret(quality) and quality) and quality or -1,
					(not IsSecret(itemID) and itemID) and itemID or 0,
					(not IsSecret(stack) and stack) and stack or 1,
				}
				tinsert(buckets[key], entry)
				bagRecords[slot] = { link = info.hyperlink, count = stack, key = key, entry = entry }
			else
				tinsert(pool, { bag, slot })
			end
		end
	end

	local topBand = TOP_BAND + (f.extraTop or 0)
	local top = -topBand
	local y = top
	-- Sections run on in another column when the next one would take the window
	-- past the screen. left is the running column's edge, lowest the bottom edge
	-- of the lowest thing placed.
	local left, columns, lowest = MARGIN, 1, top
	local screenWidth, screenHeight = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
	local deepest = screenHeight > 0 and -(screenHeight - SCREEN_ROOM - CURRENCY_BAND - GRID_FOOT)
	-- The inventory window stands clear of the bars on the screen's right side.
	local taken = f == self.BagFrame and self.SideBarsWidth and self.SideBarsWidth() or 0
	local maxColumns = max(1, floor((screenWidth - taken - MARGIN * 2 + COLUMN_GAP) / (rowWidth + COLUMN_GAP)))
	local function makeRoom(height)
		if deepest and y < top and y - height < deepest and columns < maxColumns then
			columns = columns + 1
			left = left + rowWidth + COLUMN_GAP
			y = top
		end
		lowest = min(lowest, y - height)
	end

	-- Used by Show Every Empty Slot. Items and empties together never outnumber
	-- the window's slots, so the pool holds enough buttons.
	local showAllEmpty = cfg.ShowAllEmpty
	local function placeEmpty(entry, index, from)
		local button = self:AcquireSlot(f)
		if not button then
			return false
		end
		local holder = button:GetParent()
		holder:ClearAllPoints()
		holder:SetPoint("TOPLEFT", f, "TOPLEFT", left + (index % perRow) * step, from - floor(index / perRow) * step)
		self:UpdateSlot(button, entry[1], entry[2])
		return true
	end

	-- free (optional) lists this group's empty slots, which collapse to one
	-- trailing button showing how many are free. groupName (optional) goes on the
	-- header, so its menu offers group actions.
	local function placeGroup(list, label, key, free, groupName)
		list = list or {}
		-- What the junk shelf would sell for. Worked out before merging, while every
		-- entry is still one real stack.
		local value = key == "Junk" and JunkShelfValue(list) or 0
		if cfg.MergeStacks then
			list = MergeList(list)
		end
		local freeCount = free and #free or 0
		if #list == 0 and freeCount == 0 then
			return
		end
		local collapsed = key and cfg.Collapsed[key] and not f.searching
		local total = #list + ((showAllEmpty and freeCount) or (freeCount > 0 and 1 or 0))
		local rows = ceil(total / perRow)
		makeRoom((label and HEADER_H or 0) + (collapsed and 0 or (label and 4 or 0) + rows * step - space))
		if label then
			local header = AcquireHeader(f)
			header.catKey = key
			header.groupName = groupName
			header:ClearAllPoints()
			header:SetPoint("TOPLEFT", f, "TOPLEFT", left, y)
			header:SetWidth(rowWidth)
			header.Toggle:SetText(collapsed and "+" or "-")
			header.Text:SetText(label .. "  (" .. #list .. ")" .. (value > 0 and ("  -  " .. CoinString(value)) or ""))
			header:SetEnabled(key ~= nil)
			y = y - HEADER_H
		end
		if collapsed then
			y = y - GROUP_GAP
			return
		end
		if label then
			y = y - 4
		end
		for i, entry in ipairs(list) do
			local col = (i - 1) % perRow
			local row = floor((i - 1) / perRow)
			-- Nil in combat when the pool is exhausted. The refresh after combat fills
			-- it.
			local button = self:AcquireSlot(f)
			entry.button = button
			if button then
				local holder = button:GetParent()
				holder:ClearAllPoints()
				holder:SetPoint("TOPLEFT", f, "TOPLEFT", left + col * step, y - row * step)
				local at = entry[1] * 1000 + entry[2]
				quests[at] = self:UpdateSlot(button, entry[1], entry[2], infos[at])
				-- Merged stacks show the combined total.
				if entry.mergeCount then
					SetItemButtonCount(button, entry.mergeCount)
					-- A merged total is the likeliest to pass four digits.
					if entry.mergeCount >= 1000 and button.Count then
						button.Count:SetText(K.ShortValue(entry.mergeCount))
					end
					K.FitCountText(button.Count, button:GetWidth() - 4)
				end
			end
		end
		if freeCount > 0 and showAllEmpty then
			for i, entry in ipairs(free) do
				placeEmpty(entry, #list + i - 1, y)
			end
		elseif freeCount > 0 then
			local col = #list % perRow
			local row = floor(#list / perRow)
			local button = self:AcquireSlot(f)
			if button then
				local holder = button:GetParent()
				holder:ClearAllPoints()
				holder:SetPoint("TOPLEFT", f, "TOPLEFT", left + col * step, y - row * step)
				self:UpdateSlot(button, free[1][1], free[1][2])
				SetFreeCount(button, freeCount, free.total)
				-- Set only for a special bag pool, for the tooltip in Slots.lua.
				button.__kkuiFreeBag = free.bag
			end
		end
		y = y - rows * step - GROUP_GAP
	end

	-- Item counts per section for the bag sections panel, one table reused per
	-- window.
	local counts = f.sectionCounts or {}
	f.sectionCounts = counts
	wipe(counts)
	for key, bucket in pairs(buckets) do
		tsort(bucket, SortEntry)
		counts[key] = #bucket
	end

	-- The first quiver (family 1) or ammo pouch (family 2) with room. Its free
	-- button goes under the Ammunition shelf when that is shown on its own, and
	-- stays in the trailing row otherwise.
	local ammoPool
	for _, kind in ipairs(specialOrder) do
		if (kind == 1 or kind == 2) and #special[kind] > 0 then
			ammoPool = special[kind]
			break
		end
	end

	if useCategories then
		-- Gear split by slot gets one shelf per slot where Equipment stands. Gear
		-- with no slot shelf, such as a new equip type, keeps the plain Equipment
		-- shelf after them.
		local bySlot = cfg.GroupGearBySlot
		local slotOrder = self.GearSlotOrder or {}
		local function sectionKeys(key)
			if key == "Equipment" and bySlot then
				local keys = {}
				for i, slotName in ipairs(slotOrder) do
					keys[i] = "Equipment:" .. slotName
				end
				keys[#keys + 1] = "Equipment"
				return keys
			end
			return { key }
		end

		for _, node in ipairs(self:BuildTree()) do
			if node.kind == "group" then
				local combined = {}
				for _, child in ipairs(node.children) do
					for _, key in ipairs(sectionKeys(child.key)) do
						for _, entry in ipairs(buckets[key] or {}) do
							combined[#combined + 1] = entry
						end
					end
				end
				tsort(combined, SortEntry)
				placeGroup(combined, node.name, node.key, nil, node.name)
			else
				for _, key in ipairs(sectionKeys(node.key)) do
					local gearSlot = key:match("^Equipment:(.+)")
					local label = gearSlot and self:GearSlotName(gearSlot) or node.name
					local free
					if key == "ReagentBag" then
						free = reagentEmpties
					elseif key == "Ammo" and ammoPool then
						-- The quiver or pouch room sits with the ammo that fills it.
						free = ammoPool
						ammoPool.placed = true
					end
					placeGroup(buckets[key], label, key, free)
				end
			end
		end
	else
		placeGroup(buckets["All"], nil, nil)
	end

	-- The empty slots collapse to a single button that shows how many are free and
	-- still takes a dropped item, since it is bound to the first empty slot. The
	-- general one leads the row, then one per special bag kind that has room.
	local trailing = showAllEmpty and max(#empties, 1) or 1
	for _, kind in ipairs(specialOrder) do
		local pool = special[kind]
		if #pool > 0 and not pool.placed then
			trailing = trailing + (showAllEmpty and #pool or 1)
		end
	end
	makeRoom(ceil(trailing / perRow) * step - space)
	local col = 0
	if #empties > 0 and showAllEmpty then
		for _, entry in ipairs(empties) do
			if placeEmpty(entry, col, y) then
				col = col + 1
			end
		end
	elseif #empties > 0 then
		local first = empties[1]
		local button = self:AcquireSlot(f)
		if button then
			local holder = button:GetParent()
			holder:ClearAllPoints()
			holder:SetPoint("TOPLEFT", f, "TOPLEFT", left, y)
			self:UpdateSlot(button, first[1], first[2])
			SetFreeCount(button, #empties, totalSlots)
			col = 1
		end
	elseif f.bags and #f.bags > 0 then
		local full = FullSlotButton(f)
		full:SetSize(size, size)
		full:ClearAllPoints()
		full:SetPoint("TOPLEFT", f, "TOPLEFT", left, y)
		full:Show()
		col = 1
	end
	for _, kind in ipairs(specialOrder) do
		local pool = special[kind]
		if #pool > 0 and not pool.placed and showAllEmpty then
			for _, entry in ipairs(pool) do
				if placeEmpty(entry, col, y) then
					col = col + 1
				end
			end
		elseif #pool > 0 and not pool.placed then
			local button = self:AcquireSlot(f)
			if button then
				local holder = button:GetParent()
				holder:ClearAllPoints()
				holder:SetPoint("TOPLEFT", f, "TOPLEFT", left + (col % perRow) * step, y - floor(col / perRow) * step)
				self:UpdateSlot(button, pool[1][1], pool[1][2])
				SetFreeCount(button, #pool, pool.total)
				button.__kkuiFreeBag = pool.bag
				col = col + 1
			end
		end
	end

	-- UpdateInfoText adds the band the readouts need below the grid.
	local gridWidth = columns * (rowWidth + COLUMN_GAP) - COLUMN_GAP
	f:SetWidth(max(gridWidth, MIN_ROW[f:GetName()] or MIN_ROW_DEFAULT) + MARGIN * 2)
	f.gridHeight = GRID_FOOT - lowest
	self:UpdateInfoText(f)
	self:FitClamp(f)
	if f == self.BagFrame or f == self.ReagentFrame then
		self:PlaceReagentWindow()
	end
	-- Pooled buttons keep the alpha the last search gave them, so the search runs
	-- again for the items now on them.
	if f.Search then
		self:ApplySearch(f, f.Search:GetText(), infos, quests)
	end
end

-- Keeps what hangs off a window on the screen with it: the strip or bank bar
-- below, and a sell or send button above it.
function Module:FitClamp(f)
	if InCombatLockdown() then
		K.DeferCombat("BagsClamp" .. (f:GetName() or ""), function()
			Module:FitClamp(f)
		end)
		return
	end
	local strip = f.BagStrip or f.BankBar
	local above = (f.SellButton and f.SellButton:IsShown() and f.SellButton.above) or (f.SendButton and f.SendButton:IsShown() and f.SendButton.above)
	f:SetClampRectInsets(0, 0, above and ABOVE_WINDOW or 0, strip and strip:IsShown() and -(STRIP_HEIGHT + Module.WindowGap()) or 0)
end

-- The reagent window opens on top of the inventory window, or beside it when the
-- two would not fit under each other. A spot the player dragged it to is kept.
function Module:PlaceReagentWindow()
	local reagent, bagFrame = self.ReagentFrame, self.BagFrame
	if not reagent or not reagent:IsShown() or InCombatLockdown() then
		return
	end
	local top = bagFrame:GetTop()
	if not top then
		return
	end
	local gap = Module.WindowGap()
	local beside = top + gap + reagent:GetHeight() > UIParent:GetHeight()
	if reagent.beside ~= beside then
		reagent.beside = beside
		if beside then
			reagent.windowDefault = { "BOTTOMRIGHT", bagFrame, "BOTTOMLEFT", -gap, 0 }
		else
			reagent.windowDefault = { "BOTTOMRIGHT", bagFrame, "TOPRIGHT", 0, gap }
		end
		K.PlaceWindow(reagent)
	end
end

-- The window a button above f would cover: the reagent window when it stands there.
local function AboveAnchor(f)
	local reagent = Module.ReagentFrame
	if f ~= Module.BagFrame or not reagent or not reagent:IsShown() then
		return f
	end
	local top, left, right = f:GetTop(), f:GetLeft(), f:GetRight()
	local bottom, reagentTop, reagentLeft, reagentRight = reagent:GetBottom(), reagent:GetTop(), reagent:GetLeft(), reagent:GetRight()
	if not (top and left and right and bottom and reagentTop and reagentLeft and reagentRight) then
		return f
	end
	local covers = bottom < top + ABOVE_WINDOW and reagentTop > top and reagentLeft < right and reagentRight > left
	return covers and reagent or f
end

-- Runs a method on the used buttons of one open window. Called per window with
-- a method and no closure, since these events fire often in play.
local function EachSlot(f, method, bag, slot)
	if not (f and f.pool and f:IsShown()) then
		return
	end
	for i = 1, (f.poolUsed or 0) do
		local button = f.pool[i]
		if not bag or (button:GetID() == slot and button:GetParent():GetID() == bag) then
			method(Module, button)
		end
	end
end

local function EachShownSlot(method, bag, slot)
	EachSlot(Module.BagFrame, method, bag, slot)
	EachSlot(Module.ReagentFrame, method, bag, slot)
	EachSlot(Module.KeyringFrame, method, bag, slot)
	EachSlot(Module.BankFrame, method, bag, slot)
end

-- BAG_UPDATE_COOLDOWN fires on every cooldown start, the global one included,
-- so it only redraws the cooldown swipes.
function Module:UpdateCooldowns()
	if self.UpdateSlotCooldown then
		EachShownSlot(self.UpdateSlotCooldown)
	end
end

-- ITEM_LOCK_CHANGED fires on every pickup and drop, and only grays out that one
-- slot. An equipped item's lock comes without a slot and has no bag button to
-- touch.
function Module:UpdateLocked(_, bag, slot)
	if bag and slot and self.UpdateSlotLock then
		EachShownSlot(self.UpdateSlotLock, bag, slot)
	end
end

-- Info readouts

-- The money line of a window: a number and a coin for each kind, laid out from
-- the right edge. Coins written into the text are not all counted in its width.
local COIN_SIZE, COIN_GAP, KIND_GAP = 10, 3, 7
local COIN_KINDS = { "Copper", "Silver", "Gold" }

local function CreateMoneyRow(f)
	local row = CreateFrame("Frame", nil, f)
	row:SetSize(COIN_SIZE, 12)
	for _, kind in ipairs(COIN_KINDS) do
		local coin = row:CreateTexture(nil, "OVERLAY")
		coin:SetSize(COIN_SIZE, COIN_SIZE)
		if C.Chat.CoinIcons then
			coin:SetTexture(K.CoinTextures[kind])
			-- Without the clear edge of the picture, so the coin itself ends the line.
			coin:SetTexCoord(0.0625, 0.875, 0.0625, 0.875)
		else
			coin:SetAtlas("coin-" .. kind:lower())
		end
		local number = row:CreateFontString(nil, "OVERLAY")
		K.SetFont(number, 12, K.FontOutlineStyle())
		number:SetPoint("RIGHT", coin, "LEFT", -COIN_GAP, 0)
		row[kind], coin.Number = coin, number
	end
	return row
end

-- The same coins K.CoinString names: none that is zero, and a copper for no money.
local function SetMoneyRow(row, copper)
	local gold = floor(copper / 10000)
	local amounts = { Copper = copper % 100, Silver = floor(copper / 100) % 100, Gold = gold }
	local width, last = 0, nil
	for _, kind in ipairs(COIN_KINDS) do
		local coin, amount = row[kind], amounts[kind]
		local shown = amount > 0 or (kind == "Copper" and copper == 0)
		coin:SetShown(shown)
		coin.Number:SetShown(shown)
		if shown then
			coin.Number:SetText(kind == "Gold" and BreakUpLargeNumbers(amount) or amount)
			coin:ClearAllPoints()
			if last then
				coin:SetPoint("RIGHT", last.Number, "LEFT", -KIND_GAP, 0)
				width = width + KIND_GAP
			else
				coin:SetPoint("RIGHT", row, "RIGHT", 0, 0)
			end
			width = width + COIN_SIZE + COIN_GAP + coin.Number:GetStringWidth()
			last = coin
		end
	end
	row:SetWidth(width)
end

function Module:UpdateInfoText(f)
	if f.Money then
		SetMoneyRow(f.Money, GetMoney())
	end
	-- General slots only, as in the free slot button and the game's own backpack
	-- count. Special bags and the reagent pouch take only their own kind.
	if f.FreeSlots then
		local free, total = 0, 0
		local mixed = #f.bags > 1
		for _, bag in ipairs(f.bags) do
			local slots, family = C_Container.GetContainerNumFreeSlots(bag)
			local general = not mixed or ((family or 0) == 0 and not (bag == REAGENT_BAG and not f.isBank))
			if general then
				free = free + (slots or 0)
				total = total + (C_Container.GetContainerNumSlots(bag) or 0)
			end
		end
		f.FreeSlots:SetText(free .. " / " .. total)
	end
	self:UpdateCurrencies(f)
end

-- Lay the tracked backpack currencies left to right on their own line, above
-- the money and free-slot readouts.
function Module:UpdateCurrencies(f)
	f.currencyPool = f.currencyPool or {}
	local shown = 0

	if C.Bags.ShowCurrencies and C_CurrencyInfo and C_CurrencyInfo.GetBackpackCurrencyInfo then
		for i = 1, 6 do
			local info = C_CurrencyInfo.GetBackpackCurrencyInfo(i)
			if not info then
				break
			end
			shown = shown + 1
			local element = f.currencyPool[shown]
			if not element then
				element = CreateFrame("Frame", nil, f)
				element:SetSize(16, 16)
				element:EnableMouse(true)
				element.Icon = element:CreateTexture(nil, "ARTWORK")
				element.Icon:SetPoint("LEFT")
				element.Icon:SetSize(14, 14)
				element.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
				element.Text = element:CreateFontString(nil, "OVERLAY")
				K.SetFont(element.Text, 12, K.FontOutlineStyle())
				element.Text:SetPoint("LEFT", element.Icon, "RIGHT", 2, 0)
				element:SetScript("OnEnter", function(self)
					if not self.currencyID then
						return
					end
					GameTooltip:SetOwner(self, "ANCHOR_TOP")
					GameTooltip:SetCurrencyByID(self.currencyID)
					GameTooltip:Show()
				end)
				element:SetScript("OnLeave", GameTooltip_Hide)
				f.currencyPool[shown] = element
			end
			element.currencyID = info.currencyTypesID
			element.Icon:SetTexture(info.iconFileID)
			element.Text:SetText(K.ShortValue(info.quantity or 0))
			element:SetWidth(16 + 4 + element.Text:GetStringWidth())
			element:Show()
		end
	end

	for i = shown + 1, #f.currencyPool do
		f.currencyPool[i]:Hide()
	end

	local x = MARGIN
	for i = 1, shown do
		local element = f.currencyPool[i]
		element:ClearAllPoints()
		element:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x, 24)
		x = x + element:GetWidth() + 12
	end

	-- Without a currency the window ends right below the money line.
	local band = shown > 0 and CURRENCY_BAND or INFO_BAND
	if f.Divider then
		f.Divider:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", MARGIN, band - 4)
		f.Divider:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -MARGIN, band - 4)
	end
	if f.gridHeight then
		f:SetHeight(f.gridHeight + band)
	end
end

-- The lower-case text a search matches against: name, item type and subtype,
-- quality word (epic, rare), and a bind tag (boe, bou).
local function SearchText(info)
	local parts = info.itemName and K.Lower(info.itemName) or ""
	local link = info.hyperlink
	if link then
		local _, _, quality, _, _, itemType, itemSubType, _, _, _, _, _, _, bindType = C_Item.GetItemInfo(link)
		if not itemType then
			local itemID = C_Item.GetItemInfoInstant(link)
			if itemID then
				Module.pendingItems[itemID] = true
			end
		end
		if itemType then
			parts = parts .. " " .. K.Lower(itemType)
		end
		if itemSubType then
			parts = parts .. " " .. K.Lower(itemSubType)
		end
		if quality then
			local q = _G["ITEM_QUALITY" .. quality .. "_DESC"]
			if q then
				parts = parts .. " " .. K.Lower(q)
			end
		end
		if bindType == 2 then
			parts = parts .. " boe"
		elseif bindType == 3 then
			parts = parts .. " bou"
		end
	end
	return parts
end
-- The plain text part of the search language (Search.lua) matches against this.
Module.SearchText = SearchText

-- Quest items no quest still needs sit half faded while nothing is searched.
local DONE_ALPHA = 0.5

function Module:IsSearching(f)
	local text = f.Search and f.Search:GetText() or ""
	if self.Search then
		return self.Search.Parse(text) ~= nil
	end
	return text ~= ""
end

-- Dim buttons that do not match the search. Without Search.lua the box falls
-- back to a plain substring of SearchText. infos and quests (optional) are what
-- a layout has read of the slots.
function Module:ApplySearch(f, text, infos, quests)
	local Search = self.Search
	local query, plain
	if Search then
		query = Search.Parse(text)
	else
		plain = K.Lower(text or "")
		if plain == "" then
			plain = nil
		end
	end
	local fadeDone = not query and not plain and self.ShouldFadeQuestDone and self:ShouldFadeQuestDone()
	-- Kept for the send button, which asks the same question of the same slots
	-- right after (see GetSendMatches).
	local matches = f == self.BagFrame and query and { text = text } or nil
	self.searchMatches = matches
	if query and not f.factsCache then
		f.factsCache = {}
	end
	for i = 1, (f.poolUsed or 0) do
		local button = f.pool[i]
		local alpha = 1
		if query or plain or fadeDone then
			local bag, slot = button:GetBagID(), button:GetID()
			local at = bag * 1000 + slot
			local info = infos and infos[at] or C_Container.GetContainerItemInfo(bag, slot)
			if query then
				local hit = info and Search.Match(query, Search.CachedFacts(f.factsCache, bag, slot, info)) and true or false
				if matches and info then
					matches[at] = hit
				end
				alpha = hit and 1 or 0.25
			elseif plain then
				alpha = (info and SearchText(info):find(plain, 1, true)) and 1 or 0.25
			elseif info and self:IsQuestItemDone(bag, slot, info, quests and quests[at]) then
				alpha = DONE_ALPHA
			end
		end
		button:SetAlpha(alpha)
	end
	-- The send button counts what the inventory search picks out.
	if f == self.BagFrame and self.UpdateSendButton then
		self:UpdateSendButton()
	end
end

-- By name, since a list of the frames themselves would end at the first one
-- this setup does without.
local WINDOWS = { "BagFrame", "ReagentFrame", "KeyringFrame", "BankFrame" }

local function ShownWindows()
	local list = {}
	for _, name in ipairs(WINDOWS) do
		local f = Module[name]
		if f and f:IsShown() then
			list[#list + 1] = f
		end
	end
	return list
end

-- For a change no relayout follows. Draws the search and the quest fade again
-- where one shows.
function Module:DropSearchFacts()
	local fades = self.ShouldFadeQuestDone and self:ShouldFadeQuestDone()
	for _, name in ipairs(WINDOWS) do
		local f = self[name]
		if f then
			if f.factsCache then
				wipe(f.factsCache)
			end
			local text = f.Search and f.Search:GetText() or ""
			if f:IsShown() and (fades or text ~= "") then
				self:ApplySearch(f, text)
			end
		end
	end
end

-- Container window

-- Build one bordered window. The grid is filled by LayoutContainer. Only a
-- window with a width of its own passes perRow, the others follow the setting.
function Module:CreateContainer(name, title, bags, perRow)
	local f = CreateFrame("Frame", name, UIParent)
	f:SetFrameStrata("HIGH")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f.bags = bags
	f.perRow = perRow
	f.slotPrefix = name .. "Item"
	f:SetSize(360, 200)

	K.CreateGradientBackground(f, 0.95)
	K.CreateBorder(f)

	-- The search box sits at y -10 and is 20 tall, so a 22 tall button at y -9
	-- shares its center.
	local close = CreateFrame("Button", name .. "Close", f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -MARGIN, -9)
	-- Right click puts a dragged window back at its default spot. A window can
	-- swap what a left click does through close.onClose.
	close.onClose = function()
		Module:CloseAll()
	end
	close:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	close:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			K.ResetWindowPosition(f)
			-- The same click the game's own option buttons make, so the reset is heard.
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		else
			self.onClose()
		end
	end)
	close:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Close"], 1, 1, 1)
		GameTooltip:AddLine(L["Right-click to put this window back in its default place."], nil, nil, nil, true)
		GameTooltip:Show()
	end)
	close:HookScript("OnLeave", GameTooltip_Hide)
	K.SkinCloseButton(close)
	-- Reachable by the Gamepad UI cursor, with B on the close button.
	K.RegisterGamepadFrame(f, close)

	-- Sized to match the close button.
	local function IconButton(suffix, atlas, texture, tip, onClick, iconName)
		local button = CreateFrame("Button", name .. suffix, f)
		button:SetSize(22, 22)
		K.SkinButton(button)
		-- The icon covers the button's fill, so the square states carry the hover and
		-- press, as on an action button.
		K.StyleButtonStates(button, 1)
		local icon = button:CreateTexture(nil, "ARTWORK")
		-- 1px is left for the border.
		icon:SetPoint("TOPLEFT", 1, -1)
		icon:SetPoint("BOTTOMRIGHT", -1, 1)
		-- A named game icon first, then a game atlas, then a plain texture. An atlas
		-- carries its own coords, so only the texture is trimmed.
		if iconName and K.SetGUIIcon then
			K.SetGUIIcon(icon, iconName)
		elseif atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
			icon:SetAtlas(atlas)
		else
			icon:SetTexture(texture)
			icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		end
		button.icon = icon
		button:SetScript("OnClick", onClick)
		button:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(tip, 1, 1, 1)
			GameTooltip:Show()
		end)
		button:HookScript("OnLeave", GameTooltip_Hide or function()
			GameTooltip:Hide()
		end)
		return button
	end

	local sort = IconButton("Sort", nil, 655994, L["Sort"], function()
		Module:SortContainer(f)
	end, "INV_Pet_Broom")
	sort:SetPoint("RIGHT", close, "LEFT", -6, 0)
	f.Sort = sort

	-- Folds the bag slot strip (bags) or the tab bar (bank) in and out. Both
	-- windows share the one setting, so both follow the click.
	local bagToggle = IconButton("BagToggle", nil, 133633, L["Toggle Bag Bar"], function()
		local strip = f.BagStrip or f.BankBar
		if strip then
			K:SetConfig({ "Bags", "ShowBagBar" }, not strip:IsShown())
			for _, window in ipairs({ Module.BagFrame, Module.BankFrame }) do
				Module:ToggleBagStrip(window, C.Bags.ShowBagBar)
			end
		end
	end, "INV_Misc_Bag_08")
	-- Sits beside the sort it complements (Stack.lua).
	local toolbarAnchor = sort
	if Module.MergeContainer then
		local stack = IconButton("Stack", nil, 132889, L["Combine Partial Stacks"], function()
			Module:MergeContainer(f)
		end, "INV_Fabric_Linen_01")
		stack:SetPoint("RIGHT", sort, "LEFT", -6, 0)
		f.StackButton = stack
		toolbarAnchor = stack
	end
	bagToggle:SetPoint("RIGHT", toolbarAnchor, "LEFT", -6, 0)
	f.BagToggle = bagToggle

	if name == "KKUI_BagFrame" then
		-- The keyring window stays closed until asked for, see ToggleKeyring.
		local anchor = bagToggle
		if Module.HasKeyring() then
			local keyring = IconButton("KeyringToggle", nil, nil, L["Keyring"], function()
				Module:ToggleKeyring()
			end, "INV_Misc_Key_03")
			keyring:SetPoint("RIGHT", bagToggle, "LEFT", -6, 0)
			anchor = keyring
		end

		-- The bank from anywhere, and the other characters' items (Viewer.lua).
		if Module.ToggleViewer then
			local storage = IconButton("Storage", nil, nil, L["Bank and Characters"], function()
				Module:ToggleViewer()
			end, "INV_Box_01")
			storage:SetPoint("RIGHT", anchor, "LEFT", -6, 0)
			anchor = storage
		end

		local manager = IconButton("Manager", nil, "Interface\\ICONS\\INV_Misc_Book_09", L["Bag Sections"], function()
			if Module.ToggleManager then
				Module:ToggleManager()
			end
		end, "INV_Misc_Book_09")
		manager:SetPoint("RIGHT", anchor, "LEFT", -6, 0)
		f.ToolbarEdge = manager

		if C.Bags.DeleteButton then
			local delete = IconButton("Delete", nil, "Interface\\ICONS\\INV_Misc_Head_Goblin_01", L["Delete Cheapest Junk"], function()
				if Module.DeleteCheapestJunk then
					Module:DeleteCheapestJunk()
				end
			end, "INV_Misc_Bomb_05")
			delete:SetPoint("RIGHT", manager, "LEFT", -6, 0)
			f.DeleteButton = delete
			f.ToolbarEdge = delete
		end
	end

	-- Pinned to the top-left in place of a title.
	local search = CreateFrame("EditBox", name .. "Search", f)
	search:SetSize(140, 20)
	search:SetPoint("TOPLEFT", f, "TOPLEFT", MARGIN, -10)
	search:SetAutoFocus(false)
	K.SetFont(search, 12, "")
	search:SetTextInsets(4, 4, 0, 0)
	search:SetScript("OnEscapePressed", search.ClearFocus)
	search:SetScript("OnEnterPressed", search.ClearFocus)
	-- Typing fast gives one search pass per frame, not one per letter.
	local searchKey = "Bags.Search." .. name
	local function RunSearch()
		-- Starting or ending a search opens or folds sections. The letters between
		-- only dim buttons.
		if f:IsShown() and Module:IsSearching(f) ~= f.searching and next(C.Bags.Collapsed) then
			Module:LayoutContainer(f)
			return
		end
		f.searching = Module:IsSearching(f)
		Module:ApplySearch(f, search:GetText())
	end
	search:SetScript("OnTextChanged", function(self)
		K.Coalesce(searchKey, 0, RunSearch)
		if self.Placeholder then
			self.Placeholder:SetShown(self:GetText() == "")
		end
	end)
	K.SkinEditBox(search)
	local placeholder = search:CreateFontString(nil, "ARTWORK")
	K.SetFont(placeholder, 12, "")
	placeholder:SetPoint("LEFT", search, "LEFT", 4, 0)
	placeholder:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	placeholder:SetText(L["Search"])
	search.Placeholder = placeholder
	f.Search = search

	-- Shown only while a merchant is open. Its label carries the junk value.
	local sell = CreateFrame("Button", name .. "Sell", f)
	sell:SetSize(110, 20)
	sell:SetPoint("LEFT", search, "RIGHT", 6, 0)
	sell.Text = sell:CreateFontString(nil, "OVERLAY")
	K.SetFont(sell.Text, 12, K.FontOutlineStyle())
	sell.Text:SetPoint("CENTER")
	sell:SetFontString(sell.Text)
	sell:SetScript("OnClick", function()
		Module:SellJunk()
		Module:UpdateSellButton(f)
	end)
	-- Names the button when only the value fits on it.
	sell:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(L["Sell Junk"], 1, 1, 1)
		GameTooltip:Show()
	end)
	sell:SetScript("OnLeave", GameTooltip_Hide)
	K.SkinButton(sell)
	sell:Hide()
	f.SellButton = sell

	local freeSlots = f:CreateFontString(nil, "OVERLAY")
	K.SetFont(freeSlots, 12, K.FontOutlineStyle())
	freeSlots:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", MARGIN, 6)
	freeSlots:SetTextColor(K.Colors.silver[1], K.Colors.silver[2], K.Colors.silver[3])
	f.FreeSlots = freeSlots

	local money = CreateMoneyRow(f)
	money:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -MARGIN, 6)
	f.Money = money

	local divider = f:CreateTexture(nil, "ARTWORK")
	K.StyleLine(divider, K.Colors.borderSubtle[1], K.Colors.borderSubtle[2], K.Colors.borderSubtle[3])
	-- Placed by UpdateCurrencies, above the lines that are shown.
	f.Divider = divider

	f:Hide()
	return f
end

function Module:SortContainer(f)
	if InCombatLockdown() then
		return
	end
	local reverse = C.Bags.ReverseSort
	if C_Container.SetSortBagsRightToLeft then
		C_Container.SetSortBagsRightToLeft(reverse)
	end
	if C_Container.SetInsertItemsLeftToRight then
		C_Container.SetInsertItemsLeftToRight(not reverse)
	end
	-- The game's own bank panel on this client sorts through SortBank with the
	-- character bank type. SortBankBags is the fallback.
	local bankType = Enum.BankType and Enum.BankType.Character
	if f.isBank and C_Container.SortBank and bankType then
		C_Container.SortBank(bankType)
	elseif f.isBank and C_Container.SortBankBags then
		C_Container.SortBankBags()
	elseif C_Container.SortBags then
		C_Container.SortBags()
	end
end

-- Refresh pipeline

-- Combat blocks building item buttons, so a refresh that could not finish runs
-- once combat ends, after topping the button pools back up.
function Module:RefreshAfterCombat()
	K.DeferCombat("BagsRefresh", function()
		Module:PrewarmAll()
		Module:UpdateAll()
	end)
end

-- Relays out the open windows once on the next frame for a burst of events.
-- This runs in combat too, since the pooled buttons are only moved and
-- refilled. AcquireSlot defers what would need a new button to the end of
-- combat.
local function RefreshAll()
	Module:UpdateAll()
end

function Module:MarkDirty()
	K.Coalesce("Bags.Refresh", 0, RefreshAll)
end

-- Light refresh

-- Most bag changes in play only move stack counts, and an item's place never
-- depends on its count, so only the touched buttons are redrawn. Anything else
-- falls back to the full relayout. BAG_UPDATE names the bags that changed, and
-- BAG_UPDATE_DELAYED then checks only those.
local changedBags = {}

function Module:BagChanged(_, bag)
	self.searchMatches = nil
	if bag then
		changedBags[bag] = true
	end
end

-- Check one window against what its last layout recorded. Returns false when it
-- needs a full relayout, otherwise true with the changed records in out.
local function CountChanges(f, out)
	local records = f.slotRecords
	if not records then
		return false
	end
	for _, bag in ipairs(f.bags) do
		if changedBags[bag] then
			local bagRecords = records[bag]
			local size = C_Container.GetContainerNumSlots(bag) or 0
			if not bagRecords or bagRecords.size ~= size then
				return false
			end
			for slot = 1, size do
				local info = C_Container.GetContainerItemInfo(bag, slot)
				local rec = bagRecords[slot]
				if (info == nil) ~= (rec == nil) then
					return false
				end
				if info then
					local count = info.stackCount
					-- The secret test first: comparing a secret value is an error.
					if IsSecret(info.hyperlink) or IsSecret(rec.link) or IsSecret(count) or IsSecret(rec.count) or info.hyperlink ~= rec.link then
						return false
					end
					if count ~= rec.count then
						local key = f.slotCategories and Module:GetCategory(bag, slot, info) or "All"
						if key ~= rec.key or key == "Junk" then
							return false
						end
						rec.count = count
						rec.entry[5] = count or 1
						out[#out + 1] = rec
					end
				end
			end
		end
	end
	return true
end
Module.CountChanges = CountChanges -- for the headless tests

-- A merged stack shows the sum of every slot folded into it.
local function RedrawCounts(f, list)
	for _, rec in ipairs(list) do
		local shown = rec.entry.rep or rec.entry
		local button = shown.button
		if button and button:IsShown() and button:GetParent():GetID() == shown[1] and button:GetID() == shown[2] then
			Module:UpdateSlot(button, shown[1], shown[2])
			if shown.members then
				local total = 0
				for _, member in ipairs(shown.members) do
					total = total + (member[5] or 1)
				end
				shown.mergeCount = total
				SetItemButtonCount(button, total)
				-- Shortened as the full layout does, or it would flip to 1234.
				if total >= 1000 and button.Count then
					button.Count:SetText(K.ShortValue(total))
				end
				K.FitCountText(button.Count, button:GetWidth() - 4)
			end
		end
	end
	if f.BagStrip and f.BagStrip:IsShown() then
		Module:UpdateBagStrip(f)
	end
	local text = f.Search and f.Search:GetText()
	if text and text ~= "" then
		Module:ApplySearch(f, text)
	end
end

local function PrewarmLater()
	Module:PrewarmAll()
end

function Module:BagsSettled()
	-- Done first and with the bags closed too: a bigger bag needs its buttons now,
	-- since none can be built once a fight starts.
	if InCombatLockdown() then
		K.DeferCombat("BagsPrewarm", PrewarmLater)
	else
		self:PrewarmAll()
	end
	-- A full relayout already queued covers this change too.
	if K.IsCoalescePending("Bags.Refresh") or not next(changedBags) then
		wipe(changedBags)
		self:MarkDirty()
		return
	end
	local windows, changes = ShownWindows(), {}
	for i, f in ipairs(windows) do
		changes[i] = {}
		if not CountChanges(f, changes[i]) then
			wipe(changedBags)
			self:MarkDirty()
			return
		end
	end
	wipe(changedBags)
	for i, f in ipairs(windows) do
		if #changes[i] > 0 then
			RedrawCounts(f, changes[i])
		end
	end
	-- What UpdateAll refreshes besides the layout.
	self:UpdateMerchantButtons()
	if self.Manager and self.Manager:IsShown() then
		self:RefreshManager()
	end
end

-- An item the client has not loaded draws without its stack size, type or bind
-- tag, so one more pass draws it once its data arrives. Only items a pass was
-- waiting on count, and answers trickle in over several frames, so they are
-- gathered for this many seconds.
local ITEM_INFO_DELAY = 0.15
Module.pendingItems = {}

local function RedrawArrived()
	Module:MarkDirty()
end

function Module:ItemInfoArrived(_, itemID, success)
	if itemID and self.pendingItems[itemID] then
		if success == false then
			-- A redraw would only ask again, fail again and never end.
			self.pendingItems[itemID] = nil
			return
		end
		wipe(self.pendingItems)
		K.Coalesce("Bags.ItemInfo", ITEM_INFO_DELAY, RedrawArrived)
	end
end

-- A button created in combat would be tainted and lose item use.
function Module:PrewarmAll()
	if not self.PrewarmSlots then
		return
	end
	if self.BagFrame then
		self:PrewarmSlots(self.BagFrame)
	end
	if self.ReagentFrame then
		self:PrewarmSlots(self.ReagentFrame)
	end
	if self.KeyringFrame then
		self:PrewarmSlots(self.KeyringFrame)
	end
	if self.BankFrame then
		self:PrewarmSlots(self.BankFrame)
	end
end

-- The send and sell buttons share a spot. The send button settles the sell
-- button as well, so the junk value is read once per refresh.
function Module:UpdateMerchantButtons()
	local f = self.BagFrame
	if self.UpdateSendButton and f and f.SendButton then
		self:UpdateSendButton()
	else
		self:UpdateSellButton(f)
	end
end

function Module:UpdateAll()
	self:PrewarmAll()
	if self.BagFrame and self.BagFrame:IsShown() then
		self:LayoutContainer(self.BagFrame)
	end
	if self.ReagentFrame and self.ReagentFrame:IsShown() then
		self:LayoutContainer(self.ReagentFrame)
	end
	if self.KeyringFrame and self.KeyringFrame:IsShown() then
		self:LayoutContainer(self.KeyringFrame)
	end
	if self.BankFrame and self.BankFrame:IsShown() then
		-- Purchased tabs can arrive after the bank opened.
		self.BankFrame.bags = self:GetBankBags()
		self:LayoutContainer(self.BankFrame)
	end
	-- Laying out the inventory already settled them, through its search pass.
	if not (self.UpdateSendButton and self.BagFrame and self.BagFrame:IsShown()) then
		self:UpdateMerchantButtons()
	end
	-- The sections panel shows live counts and the current tree.
	if self.Manager and self.Manager:IsShown() then
		self:RefreshManager()
	end
	-- The storage window shows this character's own bags too.
	if self.RefreshViewer then
		self:RefreshViewer()
	end
end

-- Merchant

-- Grays and the items the player flagged as junk, through the one shared seller
-- (Automation/SellJunk.lua).
function Module:SellJunk()
	if K.SellJunkItems then
		K.SellJunkItems(true)
	end
end

-- The seller's own test (Automation/SellJunk.lua) decides, so excluded bags and
-- outgrown gear count the same way here as in the sale.
function Module:GetJunkValue()
	local isForSale = K.IsJunkForSale
	if not isForSale then
		return 0
	end
	local total = 0
	for _, bag in ipairs(self.BagIDs) do
		local numSlots = C_Container.GetContainerNumSlots(bag) or 0
		for slot = 1, numSlots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and isForSale(bag, slot, info, true) then
				local price = select(11, C_Item.GetItemInfo(info.hyperlink))
				if price == nil then
					self.pendingItems[info.itemID] = true
				elseif price > 0 then
					total = total + price * (info.stackCount or 1)
				end
			end
		end
	end
	return total
end

-- Set from the merchant events, since MerchantFrame:IsShown() can still be
-- false while MERCHANT_SHOW is being handled.
local merchantOpen = false

-- Puts a label on a button right of the search box, or the short one when the
-- long one would reach the toolbar buttons. When that does not fit either, the
-- button stands on top of the window with its long label.
function Module:FitSearchButton(f, button, label, short)
	button.Text:SetText(label)
	local width = button.Text:GetStringWidth() + 16
	local left = f.Search and f.Search:GetRight()
	local right = f.ToolbarEdge and f.ToolbarEdge:GetLeft()
	local room = left and right and right - left - 12
	if short and room and width > room then
		button.Text:SetText(short)
		width = button.Text:GetStringWidth() + 16
	end
	button.above = room and (room < BUTTON_ROOM or width > room) or false
	button:ClearAllPoints()
	if button.above then
		button.Text:SetText(label)
		width = button.Text:GetStringWidth() + 16
		button:SetPoint("BOTTOMLEFT", AboveAnchor(f), "TOPLEFT", 0, 6)
	else
		button:SetPoint("LEFT", f.Search, "RIGHT", 6, 0)
	end
	button:SetWidth(width)
end

function Module:UpdateSellButton(f)
	if not f or not f.SellButton then
		return
	end
	-- Hidden bags need no value. OpenBags refreshes the button when they show.
	if not f:IsShown() then
		f.SellButton:Hide()
		return
	end
	local value = merchantOpen and self:GetJunkValue() or 0
	-- The send button takes this spot while a search picks out items to sell.
	if value <= 0 or (f.SendButton and f.SendButton:IsShown()) then
		f.SellButton:Hide()
		-- Without a button above it, the window may go up to the screen edge again.
		self:FitClamp(f)
		return
	end
	self:FitSearchButton(f, f.SellButton, L["Sell Junk"] .. "  " .. CoinString(value), CoinString(value))
	f.SellButton:Show()
	self:FitClamp(f)
end

-- Opening and closing

function Module:OpenBags()
	if not self.BagFrame then
		return
	end
	self.BagFrame:Show()
	self:LayoutContainer(self.BagFrame)
	if self.ReagentFrame then
		self.ReagentFrame:Show()
		self:LayoutContainer(self.ReagentFrame)
	end
	-- Left alone while the bags are closed.
	self:UpdateMerchantButtons()
end

function Module:CloseBags()
	if self.BagFrame then
		self.BagFrame:Hide()
	end
	if self.ReagentFrame then
		self.ReagentFrame:Hide()
	end
	-- The keyring window is a companion of the inventory window.
	self:CloseKeyring()
end

function Module:OpenKeyring()
	local keyring = self.KeyringFrame
	if keyring then
		keyring:Show()
		-- Pinned by its top right corner, so laying it out keeps the right edge
		-- against the inventory window.
		self:LayoutContainer(keyring)
	end
end

function Module:CloseKeyring()
	if self.KeyringFrame then
		self.KeyringFrame:Hide()
	end
end

-- The keyring window keeps its own open state. With combined bags the game
-- counts the keyring as one of the bags in that frame, so it reads as open
-- whenever the bags are.
function Module:ToggleKeyring()
	if self.KeyringFrame and self.KeyringFrame:IsShown() then
		self:CloseKeyring()
	else
		self:OpenKeyring()
	end
end

function Module:CloseAll()
	self:CloseBags()
	self:CloseKeyring()
	if self.CloseBank then
		self:CloseBank()
	end
end

-- Secure code all over the interface calls the stock bag functions (mail,
-- auction house, merchant, the gamepad radial). Replacing one of them would
-- taint the rest of that chain, so every entry point keeps running as Blizzard
-- wrote it, and a post hook notes whether it opened, closed or toggled the
-- bags. Follow in HookBlizzard then moves the window.
--
-- Blizzard's own bag frames still open, so its open state stays true, but they
-- are parked under a small clipped frame. A hidden parent would make IsShown
-- false for them and break that state.
local BLIZZARD_ENTRY_POINTS = {
	-- In individual bags mode OpenAllBags opens the backpack through
	-- ToggleBackpack, which must not be taken for a press of the bag key.
	{ "OpenAllBags", "open", all = true },
	{ "CloseAllBags", "close" },
	{ "OpenBackpack", "open" },
	{ "CloseBackpack", "close" },
	{ "OpenBag", "open", byID = true },
	{ "CloseBag", "close", byID = true },
	{ "ToggleAllBags", "toggle" },
	{ "ToggleBackpack", "toggle" },
	{ "ToggleBackpack_Combined", "toggle" },
	{ "ToggleBag", "toggle", byID = true },
}

-- Where the stock bag and bank frames are parked: a shown frame one pixel big
-- that clips its children and draws nothing.
function Module:GetBlizzardSink()
	local sink = _G.KKUI_BagSink
	if not sink then
		sink = CreateFrame("Frame", "KKUI_BagSink", UIParent)
		sink:SetSize(1, 1)
		sink:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -200, 200)
		sink:SetClipsChildren(true)
		sink:SetAlpha(0)
		-- The parked bags count as shown, so the Gamepad UI cursor has to be kept off
		-- their slots.
		K.IgnoreGamepadNav(sink)
	end
	return sink
end

function Module:HookBlizzard()
	local sink = self:GetBlizzardSink()

	-- A frame that holds secure item buttons cannot be reparented in combat. The
	-- next bag call after combat catches anything missed.
	local function Banish()
		if InCombatLockdown() then
			return
		end
		for i = 1, _G.NUM_CONTAINER_FRAMES or 13 do
			local frame = _G["ContainerFrame" .. i]
			if frame and frame:GetParent() ~= sink then
				frame:SetParent(sink)
			end
		end
		local combined = _G.ContainerFrameCombinedBags
		if combined and combined:GetParent() ~= sink then
			combined:SetParent(sink)
		end
	end

	-- Whether Blizzard shows a bag between first and last, read straight off its
	-- frames. IsBagOpen and IsAnyBagOpen can rebuild Blizzard's cached list of bag
	-- frames, which is then tainted. Blizzard reads that list while closing all
	-- windows on a zone change, and the taint spreads from there.
	local function BlizzardShowsBag(first, last)
		local combined = _G.ContainerFrameCombinedBags
		if combined and combined:IsShown() and first <= 0 then
			return true
		end
		for i = 1, _G.NUM_CONTAINER_FRAMES or 13 do
			local frame = _G["ContainerFrame" .. i]
			if frame and frame:IsShown() then
				local id = frame:GetID()
				if id >= first and id <= last then
					return true
				end
			end
		end
		return false
	end

	-- No Blizzard bag function is ever called from here, since it would run
	-- tainted, so the two open states can drift apart. The close button and the
	-- bank move only this window.
	--
	-- What one key press meant is only known once all its calls have run:
	-- ToggleAllBags also runs the hooked CloseBag and OpenBag, and ToggleBackpack
	-- the hooked ToggleBackpack_Combined. So the hooks only note the kind of call,
	-- and the window follows once, on the next frame.
	local toggled, opened, openedAll, closed, closedAll, pending
	-- This window is open while Blizzard's bags are not, after a press flipped it
	-- open over drifted state. A merchant, the bank or a bag swap must not close
	-- it then, only a close of everything (Escape, a zone change, a full screen
	-- panel).
	local independent = false
	-- Blizzard's state when this window last followed it. It only changes through
	-- the hooked calls, so this is also its state when a burst begins.
	local blizzardWas = BlizzardShowsBag(0, REAGENT_BAG)

	local function Follow()
		pending = false
		Banish()
		local wasToggled, wasOpened, wasOpenedAll, wasClosed, wasClosedAll = toggled, opened, openedAll, closed, closedAll
		toggled, opened, openedAll, closed, closedAll = false, false, false, false, false
		local press = wasToggled and not wasOpenedAll

		-- The keyring is not followed here, see ToggleKeyring.
		local blizzard = BlizzardShowsBag(0, REAGENT_BAG)
		local frame = self.BagFrame
		if frame then
			local shown = frame:IsShown() and true or false
			local wanted
			if press and shown ~= blizzardWas then
				-- The two had drifted apart, so a press flips this window. Following
				-- Blizzard would only close the hidden stock bags.
				wanted = not shown
				independent = wanted and not blizzard
			elseif press or (wasOpened and wasClosed and not wasOpenedAll) then
				wanted = blizzard
				independent = false
			elseif wasOpened then
				-- A merchant or the mail finds the stock bags already open after the close
				-- button here and leaves them, so an open call shows this window whenever
				-- Blizzard's are shown.
				wanted = blizzard or shown
				independent = wanted and (independent or not blizzard)
			else
				-- A close call that Blizzard turned down leaves this window alone too. So
				-- does any close but a close of everything while it is open on its own.
				wanted = shown and (blizzard or (independent and not wasClosedAll))
			end
			if not wanted then
				independent = false
			end
			if wanted ~= shown then
				if wanted then
					self:OpenBags()
				else
					self:CloseBags()
				end
			end
		end
		blizzardWas = blizzard
	end

	local function Note(kind, all)
		if all and kind == "open" then
			openedAll = true
		elseif all then
			closedAll = true
		end
		if kind == "toggle" then
			toggled = true
		elseif kind == "open" then
			opened = true
		else
			closed = true
		end
		if not pending then
			pending = true
			C_Timer.After(0, Follow)
		end
	end

	Banish()

	for _, entry in ipairs(BLIZZARD_ENTRY_POINTS) do
		local name, kind = entry[1], entry[2]
		if type(_G[name]) == "function" then
			hooksecurefunc(name, function(id)
				-- The single bag calls also carry the keyring, which must not count as a
				-- press of the bag key.
				if entry.byID and id == KEYRING_BAG then
					return
				end
				-- CloseAllBags without an argument closes everything. A window passes
				-- itself and only closes bags it opened.
				Note(kind, entry.all or (name == "CloseAllBags" and id == nil))
			end)
		end
	end

	-- Taking a bag out or swapping one can close a stock bag frame by a path no
	-- hook sees, and a stale blizzardWas would read the next key press as drift.
	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("BAG_CLOSED")
	watcher:RegisterEvent("BAG_CONTAINER_UPDATE")
	local function Reread()
		if not pending then
			blizzardWas = BlizzardShowsBag(0, REAGENT_BAG)
		end
	end
	watcher:SetScript("OnEvent", function()
		K.Coalesce("Bags.Reread", 0, Reread)
	end)

	-- With Blizzard's bags already closed, Escape still counts as handled instead
	-- of opening the game menu. The game hides these frames inside a protected
	-- step, which keeps taint from spreading.
	if self.BagFrame then
		tinsert(UISpecialFrames, "KKUI_BagFrame")
		-- The reagent and keyring windows close with this one, however it was closed.
		self.BagFrame:HookScript("OnHide", function(frame)
			-- Hiding the whole interface comes through here too, and brings them back.
			if frame:IsShown() then
				return
			end
			if self.ReagentFrame then
				self.ReagentFrame:Hide()
			end
			self:CloseKeyring()
		end)
	end

	-- The game's own calls for the keyring (its keybind and its slot) open and
	-- close this window directly, whatever the game then thinks is open.
	if self.KeyringFrame then
		local keyringCalls = {
			ToggleBag = function()
				self:ToggleKeyring()
			end,
			OpenBag = function()
				self:OpenKeyring()
			end,
			CloseBag = function()
				self:CloseKeyring()
			end,
		}
		for name, action in pairs(keyringCalls) do
			if type(_G[name]) == "function" then
				hooksecurefunc(name, function(id)
					if id == KEYRING_BAG then
						action()
					end
				end)
			end
		end
	end
end

-- Where the bags open until the player moves them: left of the side action bars
-- that are on, or near the screen edge with neither. The width comes from the
-- config the bars are laid out from.
local EDGE_GAP = 4 -- matches the side bars' own inset from the screen edge
local BAR_GAP = 6
local BAG_CLEARANCE = 6

-- Over the bag bar and micro menu in the corner, with the bag strip between.
local WINDOW_BOTTOM = 120

local function SideBarsWidth()
	local bars = C.ActionBar
	local width, count = EDGE_GAP, 0
	if bars and bars.Enable then
		for _, key in ipairs({ "Bar4", "Bar5" }) do
			local cfg = bars[key]
			if cfg and cfg.Enable then
				local columns = math.min(cfg.PerRow, cfg.Buttons)
				width = width + columns * cfg.Size + (columns - 1) * cfg.Space + (count > 0 and BAR_GAP or 0)
				count = count + 1
			end
		end
	end
	return width + BAG_CLEARANCE
end
Module.SideBarsWidth = SideBarsWidth

function Module:OnEnable()
	if not C.Bags.Enable then
		return
	end

	-- When detached, the reagent pouch leaves the main window for a small one of
	-- its own, without categories since it is a single pouch. Only Retail has a
	-- reagent bag.
	local detach = C.Bags.DetachReagentBag
	local mainBags = detach and { 0, 1, 2, 3, 4 } or self.BagIDs

	self.BagFrame = self:CreateContainer("KKUI_BagFrame", L["Inventory"], mainBags)
	-- No mover. Dragged by itself, and right-clicking its close button puts it back.
	K.MakeWindowDraggable(self.BagFrame, "BagsWindow", { "BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -SideBarsWidth(), WINDOW_BOTTOM }, "Bags")

	if detach then
		-- PlaceReagentWindow moves it beside the inventory window when that is tall.
		local reagent = self:CreateContainer("KKUI_ReagentFrame", L["Reagent Bag"], { REAGENT_BAG })
		reagent.noCategories = true
		-- It has no bag strip to fold out.
		reagent.BagToggle:Hide()
		self.ReagentFrame = reagent
		K.MakeWindowDraggable(reagent, "ReagentWindow", { "BOTTOMRIGHT", self.BagFrame, "TOPRIGHT", 0, Module.WindowGap() }, "ReagentBags")
	end

	-- Flat, since it only ever holds keys. Blizzard's keyring button and the strip
	-- both toggle it.
	if self.HasKeyring() then
		local keyring = self:CreateContainer("KKUI_KeyringFrame", L["Keyring"], { KEYRING_BAG }, 8)
		keyring.noCategories = true
		-- Sorting and the bag strip mean nothing for a keyring.
		keyring.Sort:Hide()
		keyring.BagToggle:Hide()
		if keyring.StackButton then
			keyring.StackButton:Hide()
		end
		-- Closes only this window, not the inventory beside it.
		local close = _G["KKUI_KeyringFrameClose"]
		if close then
			close.onClose = function()
				Module:CloseKeyring()
			end
		end
		self.KeyringFrame = keyring
		-- Opens left of the inventory window with the two tops level.
		K.MakeWindowDraggable(keyring, "KeyringWindow", { "TOPRIGHT", self.BagFrame, "TOPLEFT", -Module.WindowGap(), 0 }, "Keyring")
	end

	if self.CreateBagStrip then
		self:CreateBagStrip(self.BagFrame)
		self.BagFrame.BagStrip:SetShown(C.Bags.ShowBagBar)
	end

	-- The account total shows as a tooltip on the money text.
	if self.CaptureGold then
		self:CaptureGold()
		self:AttachGoldTooltip(self.BagFrame)
	end

	if self.SetupBank then
		self:SetupBank()
	end
	-- After the bank, so its list is current.
	if self.SetupStorage then
		self:SetupStorage()
	end

	-- Transfer.lua, Stack.lua and QuestDone.lua.
	if self.SetupTransfer then
		self:SetupTransfer()
	end
	if self.SetupStack then
		self:SetupStack()
	end
	if self.SetupQuestDone then
		self:SetupQuestDone()
	end

	self:HookBlizzard()

	-- Quest log changes are handled by QuestDone.lua, which relays out only while
	-- the bags are open.
	self:RegisterEvent("BAG_UPDATE", "BagChanged")
	self:RegisterEvent("BAG_UPDATE_DELAYED", "BagsSettled")
	self:RegisterEvent("GET_ITEM_INFO_RECEIVED", "ItemInfoArrived")
	self:RegisterEvent("BAG_UPDATE_COOLDOWN", "UpdateCooldowns")
	self:RegisterEvent("ITEM_LOCK_CHANGED", "UpdateLocked")
	-- A saved set changes what "set" finds and which items carry its marker,
	-- without moving anything in the bags.
	self:RegisterEvent("EQUIPMENT_SETS_CHANGED", function()
		self:DropSearchFacts()
		if C.Bags.ShowEquipmentSet then
			self:MarkDirty()
		end
	end)
	-- A turn-in can pay several currencies at once.
	local function RedrawCurrencies()
		for _, f in ipairs(ShownWindows()) do
			self:UpdateCurrencies(f)
		end
	end
	self:RegisterEvent("CURRENCY_DISPLAY_UPDATE", function()
		K.Coalesce("Bags.Currencies", 0, RedrawCurrencies)
	end)
	-- A bag taken out of, or put back into, Sell Junk.
	self:RegisterEvent("BAG_SLOT_FLAGS_UPDATED", function()
		self:UpdateMerchantButtons()
	end)
	self:RegisterEvent("PLAYER_MONEY", function()
		if self.CaptureGold then
			self:CaptureGold()
		end
		-- Money changes nothing in the grid, so only the readouts are redrawn.
		for _, f in ipairs(ShownWindows()) do
			self:UpdateInfoText(f)
		end
	end)
	-- Selling lives in Automation (SellJunk.lua) so it works with the bags
	-- disabled. These only keep the Sell Junk button current.
	self:RegisterEvent("MERCHANT_SHOW", function()
		merchantOpen = true
		self:UpdateSellButton(self.BagFrame)
	end)
	self:RegisterEvent("MERCHANT_CLOSED", function()
		merchantOpen = false
		self:UpdateSellButton(self.BagFrame)
	end)
	-- Build the pools up front, or as soon as the fight ends after a reload in
	-- one.
	if InCombatLockdown() then
		self:RefreshAfterCombat()
	else
		self:PrewarmAll()
	end
end
