--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Automation/SellJunk.lua
	Purpose:
		Sell junk at a merchant: grey (Poor) items, the items the player flagged
		as junk, and, when asked, soulbound gear the character has outgrown. This
		lives in Automation so it works even when the KkthnxUI bags are disabled
		and another bag addon is in use (GitHub #136). The toggles are re-checked
		on every merchant visit.

		Greys go through Blizzard's own bulk sell when the player presses the Sell
		button or key and nothing needs protecting. The automatic sell on opening a
		merchant sells them one at a time instead: the bulk sell does nothing on
		Forever unless a click or key press started it. Everything else is always
		sold one item at a time on a short timer. Safe selling
		stops at the size of the buyback list, so every sale can be bought back.
		One line in chat sums up each run.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Automation")

local _G = _G
local C_Container = C_Container
local C_Item = C_Item
local C_MerchantFrame = C_MerchantFrame
local C_Timer = C_Timer
local Enum = Enum
local ItemLocation = ItemLocation
local GetMoney = GetMoney
local InCombatLockdown = InCombatLockdown
local CoinString = K.CoinString
local format = string.format
local CreateFrame = CreateFrame
local hooksecurefunc = hooksecurefunc
local ipairs = ipairs
local select = select
local tconcat = table.concat
local tremove = table.remove
local type = type
local wipe = wipe

local POOR = Enum.ItemQuality and Enum.ItemQuality.Poor or 0
local COMMON = Enum.ItemQuality and Enum.ItemQuality.Common or 1
local RARE = Enum.ItemQuality and Enum.ItemQuality.Rare or 3
-- The top item quality, for the line in chat.
local HIGHEST = 8
local WEAPON = Enum.ItemClass and Enum.ItemClass.Weapon
local ARMOR = Enum.ItemClass and Enum.ItemClass.Armor
local FISHING_POLE = Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Fishingpole
local IsSecret = K.IsSecret
-- Backpack, four bags and the reagent bag.
local LAST_BAG = 5
-- Seconds between individual sales. Each one is a packet to the server, so a full
-- set of bags is not sold in a single frame.
local SELL_GAP = 0.2
-- The merchant only keeps this many sales to buy back.
local BUYBACK_SIZE = _G.BUYBACK_ITEMS_PER_PAGE or 12

-- Equipment slots per equip location, shared with the quest reward picker.
local SLOTS_FOR = K.GearSlotsFor

local sellQueue, selling = {}, false
-- A finished run waits a moment before its line in chat, so the gold has landed.
local reporting = false
-- How often a slot that is locked at its turn goes to the back of the queue.
local LOCK_RETRIES = 5
-- The slot sold last. It still looks full until the server answers.
local lastSold
-- Set from the merchant events. MerchantFrame:IsShown() can still be false
-- while MERCHANT_SHOW is being handled, which stopped the automatic sell.
local merchantOpen = false
local soldThisVisit = 0
-- What the current run has sold, for the line in chat at the end. value adds up
-- the vendor price of each sale, since the change in gold also takes in a repair
-- the merchant made at the same visit.
local report = { items = 0, held = 0, money = 0, value = 0, byQuality = {} }

local function ResetReport()
	report.items, report.held, report.money, report.value = 0, 0, GetMoney(), 0
	wipe(report.byQuality)
end

local function SellPrice(itemID)
	local price = select(11, C_Item.GetItemInfo(itemID))
	return (type(price) == "number" and not IsSecret(price)) and price or 0
end

local function Count(quality, stack, itemID)
	report.items = report.items + stack
	report.value = report.value + SellPrice(itemID) * stack
	if quality then
		report.byQuality[quality] = (report.byQuality[quality] or 0) + stack
	end
end

local function PrintReport()
	-- The gold change stands in only when no price was known.
	local gained = report.value
	if gained <= 0 then
		gained = GetMoney() - report.money
	end
	if gained > 0 and report.items > 0 then
		local parts = {}
		for quality = POOR, HIGHEST do
			local n = report.byQuality[quality]
			if n then
				local r, g, b = C_Item.GetItemQualityColor(quality)
				local name = _G["ITEM_QUALITY" .. quality .. "_DESC"] or ""
				parts[#parts + 1] = format("|cff%02x%02x%02x%d %s|r", (r or 1) * 255, (g or 1) * 255, (b or 1) * 255, n, name)
			end
		end
		K.Print(L["Sold %d items for %s (%s)."], report.items, CoinString(gained), tconcat(parts, ", "))
	end
	if report.held > 0 then
		K.Print(L["Safe selling kept %d more junk items, open the merchant again to sell them."], report.held)
	end
	ResetReport()
end

local function Finish(done)
	selling = false
	local first = not reporting
	reporting = true
	C_Timer.After(0.5, function()
		if first then
			reporting = false
			PrintReport()
		end
		if done then
			done()
		end
	end)
end

-- A spell waiting for an item target would take the next item instead of the
-- merchant. The test lives with the bags (Bags/Core.lua), which load first.
local function SpellWantsItem()
	local bags = K:GetModule("Bags", true)
	return bags and bags.SpellWantsItem and bags.SpellWantsItem() or false
end

-- Defined further down, with the rules for what counts as junk.
local Classify, SellExcluded

local function SellNext(done)
	local entry = tremove(sellQueue, 1)
	-- Stop if the merchant closes, combat starts or a spell waits for an item
	-- target, the rest stay in the bags.
	if not entry or not merchantOpen or InCombatLockdown() or SpellWantsItem() then
		wipe(sellQueue)
		Finish(done)
		return
	end
	if C.Automation.SellSafe and soldThisVisit >= BUYBACK_SIZE then
		report.held = report.held + 1 + #sellQueue
		wipe(sellQueue)
		Finish(done)
		return
	end
	-- Read the slot again and judge it afresh. The bag may have changed since the
	-- queue was built, and the player may have saved the item with a star, an
	-- equipment set, by taking its junk mark off or by excluding the bag.
	local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
	local kind = not SellExcluded(entry.bag) and Classify(entry.bag, entry.slot, info, entry.flagged)
	local same = kind and kind ~= "kept" and info.itemID == entry.itemID
	if same and info.isLocked then
		-- Being moved right now, so it gets another turn at the end.
		entry.tries = (entry.tries or 0) + 1
		if entry.tries <= LOCK_RETRIES then
			sellQueue[#sellQueue + 1] = entry
		end
	elseif same then
		C_Container.UseContainerItem(entry.bag, entry.slot)
		lastSold = entry.bag * 1000 + entry.slot
		soldThisVisit = soldThisVisit + 1
		Count(entry.quality, info.stackCount or 1, entry.itemID)
	end
	if #sellQueue > 0 then
		C_Timer.After(SELL_GAP, function()
			SellNext(done)
		end)
	else
		Finish(done)
	end
end

-- Soulbound weapons and armor the character has outgrown. Only Common to Rare,
-- never anything in an equipment set or with a look not yet collected, and only
-- when every slot it would go in holds an item and each of those is well above
-- it. An empty slot means the piece may still be wanted, so it is kept.
local function IsOutgrownGear(bag, slot, info)
	if not C.Automation.SellOldGear or IsSecret(info.isBound) or not info.isBound then
		return false
	end
	local quality = info.quality
	if IsSecret(quality) or not quality or quality < COMMON or quality > RARE then
		return false
	end
	local _, _, _, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(info.itemID)
	if classID ~= WEAPON and classID ~= ARMOR then
		return false
	end
	if classID == WEAPON and subclassID == FISHING_POLE then
		return false
	end
	local slots = SLOTS_FOR[equipLoc]
	if not slots then
		return false
	end
	if C_Container.GetContainerItemEquipmentSetInfo and C_Container.GetContainerItemEquipmentSetInfo(bag, slot) then
		return false
	end
	if K.IsUncollectedAppearance(info.hyperlink) then
		return false
	end
	local level = C_Item.GetCurrentItemLevel(ItemLocation:CreateFromBagAndSlot(bag, slot))
	if IsSecret(level) or not level then
		return false
	end
	local ratio = (C.Automation.SellOldGearPercent or 50) / 100
	for _, invSlot in ipairs(slots) do
		local worn = ItemLocation:CreateFromEquipmentSlot(invSlot)
		if not C_Item.DoesItemExist(worn) then
			return false
		end
		local wornLevel = C_Item.GetCurrentItemLevel(worn)
		if IsSecret(wornLevel) or not wornLevel or level >= wornLevel * ratio then
			return false
		end
	end
	return true
end

-- A bag the player set to "Exclude from Sell All Junk" in the game's own bag
-- menu (the backpack has its own switch) is never sold from.
function SellExcluded(bag)
	local api = C_Container
	if bag == 0 then
		return api.GetBackpackSellJunkDisabled and api.GetBackpackSellJunkDisabled() and true or false
	end
	local flags = Enum.BagSlotFlags
	return api.GetBagSlotFlag and flags and flags.ExcludeJunkSell
		and api.GetBagSlotFlag(bag, flags.ExcludeJunkSell) and true or false
end

local function InEquipmentSet(bag, slot)
	return C_Container.GetContainerItemEquipmentSetInfo and C_Container.GetContainerItemEquipmentSetInfo(bag, slot) and true or false
end

-- What the seller would do with one bag slot: "grey" for a grey it sells,
-- "kept" for a grey it keeps for its star, equipment set or uncollected look, "other" for a
-- flagged item (with includeFlagged) or outgrown gear, nil for anything it
-- leaves. A star wins over a junk flag. The caller has already checked that the
-- bag is not excluded.
function Classify(bag, slot, info, includeFlagged)
	local itemID = info and info.itemID
	if not (info and info.hyperlink and not info.hasNoValue and not IsSecret(itemID) and itemID) then
		return nil
	end
	local flagged = C.Bags and C.Bags.JunkList and C.Bags.JunkList[itemID]
	local starred = C.Bags and C.Bags.Favorites and C.Bags.Favorites[itemID]
	local quality = not IsSecret(info.quality) and info.quality or nil
	if quality == POOR then
		if starred or not flagged and (InEquipmentSet(bag, slot) or K.IsUncollectedAppearance(info.hyperlink)) then
			return "kept", quality
		end
		return "grey", quality
	elseif not starred and ((flagged and includeFlagged) or IsOutgrownGear(bag, slot, info)) then
		return "other", quality
	end
	return nil
end

-- Whether a click on Sell would sell this slot, so the bags' Sell button can
-- show the value of exactly what the click sells.
function K.IsJunkForSale(bag, slot, info, includeFlagged)
	if SellExcluded(bag) then
		return false
	end
	local kind = Classify(bag, slot, info, includeFlagged)
	return kind == "grey" or kind == "other"
end

-- The one junk seller, used by the auto sell, the bags' Sell button and the key
-- binding. Grey items go through Blizzard's bulk sell, which takes every one of
-- them, including a starred one, one in an equipment set or a piece whose look
-- the character has not collected, so it is only used when there is no such piece and safe selling is
-- off. Otherwise the greys are sold one by one and those are skipped. A grey the
-- player flagged as junk is sold even so, that is their call. With
-- includeFlagged, flagged items of any quality are sold too. Everything sold one
-- by one shares a single queue and timer, so two callers can never double the
-- sell rate. done runs once the selling has settled. oneByOne skips the bulk
-- sell, for a call no click or key press started.
function K.SellJunkItems(includeFlagged, done, oneByOne)
	local safe = C.Automation.SellSafe
	local greys, others, keptSome = {}, {}, false
	for bag = 0, LAST_BAG do
		local slots = SellExcluded(bag) and 0 or C_Container.GetContainerNumSlots(bag) or 0
		for slot = 1, slots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local kind, quality = Classify(bag, slot, info, includeFlagged)
			if kind == "kept" then
				keptSome = true
			elseif kind then
				local entry = { bag = bag, slot = slot, itemID = info.itemID, quality = quality, flagged = includeFlagged, auto = oneByOne }
				if kind == "grey" then
					entry.stack = info.stackCount or 1
					greys[#greys + 1] = entry
				else
					others[#others + 1] = entry
				end
			end
		end
	end

	if not selling and not reporting then
		ResetReport()
	end

	-- Greys first, they are the clearest junk when safe selling has to stop.
	local queue = {}
	if keptSome or safe or oneByOne then
		for _, entry in ipairs(greys) do
			queue[#queue + 1] = entry
		end
	-- While a run is going its own bulk sale already took the greys, so a second
	-- call would sell nothing and only count them twice.
	elseif #greys > 0 and not selling and not reporting and merchantOpen and not InCombatLockdown() and not SpellWantsItem() and C_MerchantFrame and C_MerchantFrame.SellAllJunkItems then
		C_MerchantFrame.SellAllJunkItems()
		for _, entry in ipairs(greys) do
			Count(POOR, entry.stack, entry.itemID)
		end
	end
	for _, entry in ipairs(others) do
		queue[#queue + 1] = entry
	end

	-- Already selling, so join the running queue rather than drop these. A slot
	-- already waiting is left out, or safe selling would count it twice.
	if selling then
		local waiting = { [lastSold or 0] = true }
		for _, entry in ipairs(sellQueue) do
			waiting[entry.bag * 1000 + entry.slot] = true
		end
		for _, entry in ipairs(queue) do
			if not waiting[entry.bag * 1000 + entry.slot] then
				sellQueue[#sellQueue + 1] = entry
			end
		end
		return
	end
	if #queue == 0 or not merchantOpen or InCombatLockdown() or SpellWantsItem() then
		Finish(done)
		return
	end
	sellQueue = queue
	selling = true
	lastSold = nil
	SellNext(done)
end

-- Whether a run is going, so stacks are not merged under it.
function K.IsSellingJunk()
	return selling
end

-- Greys only, plus flagged items and outgrown gear when those are switched on.
-- Runs on its own when a merchant opens, so it never uses the bulk sell.
function K.SellGreyItems(done)
	K.SellJunkItems(C.Automation.SellFlagged, done, true)
end

-- The key binding. Sells everything the Sell button would, at an open merchant.
function K.SellJunkKey()
	if _G.MerchantFrame and _G.MerchantFrame:IsShown() then
		K.SellJunkItems(true)
	end
end

_G.BINDING_NAME_KKUI_SELLJUNK = L["Sell Junk"]

-- The safe selling count starts over at each merchant visit. Its own listener,
-- since the bags' Sell button uses the cap even with Automation switched off.
-- It also keeps merchantOpen, so the queue stops the moment the merchant closes.
-- Both MERCHANT_SHOW listeners start the visit, in whatever order they run, and
-- only the first one resets the count. A reset from the second one landed after
-- the first sale and let safe selling go one item past the buyback page.
local function StartVisit()
	if not merchantOpen then
		merchantOpen = true
		soldThisVisit = 0
	end
end

-- Blizzard's own Sell All Junk button takes every grey, so it stays hidden while
-- it would sell one that is starred or in an equipment set.
local function HasProtectedGrey()
	local favourites = C.Bags and C.Bags.Favorites or {}
	for bag = 0, LAST_BAG do
		local slots = SellExcluded(bag) and 0 or C_Container.GetContainerNumSlots(bag) or 0
		for slot = 1, slots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and not IsSecret(info.itemID) and not IsSecret(info.quality) then
				if info.quality == POOR and not info.hasNoValue and info.itemID and (favourites[info.itemID] or InEquipmentSet(bag, slot)) then
					return true
				end
			end
		end
	end
	return false
end

function K.UpdateSellAllButton()
	local button, merchant = _G.MerchantSellAllJunkButton, _G.MerchantFrame
	-- The buyback tab hides the button by itself.
	if button and merchant and merchantOpen and merchant.selectedTab ~= 2 then
		button:SetShown(C_MerchantFrame.IsSellAllJunkEnabled() and not HasProtectedGrey())
	end
end

-- Blizzard shows the button again on each update of the merchant page.
if _G.MerchantFrame_UpdateMerchantInfo then
	hooksecurefunc("MerchantFrame_UpdateMerchantInfo", K.UpdateSellAllButton)
end

local visitWatcher = CreateFrame("Frame")
visitWatcher:RegisterEvent("MERCHANT_SHOW")
visitWatcher:RegisterEvent("MERCHANT_CLOSED")
visitWatcher:SetScript("OnEvent", function(_, event)
	if event == "MERCHANT_SHOW" then
		StartVisit()
		visitWatcher:RegisterEvent("BAG_UPDATE_DELAYED")
		visitWatcher:RegisterEvent("BAG_SLOT_FLAGS_UPDATED")
	elseif event == "MERCHANT_CLOSED" then
		merchantOpen = false
		visitWatcher:UnregisterEvent("BAG_UPDATE_DELAYED")
		visitWatcher:UnregisterEvent("BAG_SLOT_FLAGS_UPDATED")
		return
	end
	K.UpdateSellAllButton()
end)

function Module:MERCHANT_SHOW_SELLJUNK()
	if not C.Automation.SellJunk then
		return
	end
	StartVisit()
	if self:MerchantSkipped() then
		return
	end
	K.SellGreyItems()
end

function Module:SetupSellJunk()
	self:RegisterEvent("MERCHANT_SHOW", "MERCHANT_SHOW_SELLJUNK")
end

-- Drops what the automatic sale still has queued. Items the player's own Sell
-- press added stay in.
function Module:StopSellJunk()
	for index = #sellQueue, 1, -1 do
		if sellQueue[index].auto then
			tremove(sellQueue, index)
		end
	end
end
