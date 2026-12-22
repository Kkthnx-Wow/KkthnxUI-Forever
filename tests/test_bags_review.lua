-- Fixes from the bags and automation review: the junk seller stops while a
-- spell waits for an item target, the Sell button's value matches what a click
-- sells, cached search facts read the same as fresh ones, Delete Cheapest Junk
-- checks the stack it priced, and selling search matches keeps set pieces and
-- favourites.

local env = sandbox.env

local bags = { [0] = {}, [1] = {} }
local items = {}
local sets = {}

local function put(bag, slot, id, count, extra)
	local item = items[id]
	local info = { itemID = id, itemName = item.name, hyperlink = "item:" .. id, quality = item.quality, stackCount = count or 1, isBound = false, isLocked = false, hasNoValue = item.price == 0 }
	for k, v in pairs(extra or {}) do
		info[k] = v
	end
	bags[bag][slot] = info
	return info
end

items[2589] = { name = "Linen Cloth", quality = 1, type = "Trade Goods", sub = "Cloth", class = 7, loc = "", req = 0, bind = 0, stack = 20, price = 13 }
items[7777] = { name = "Broken Tooth", quality = 0, type = "Miscellaneous", sub = "Junk", class = 15, loc = "", req = 0, bind = 0, stack = 5, price = 7 }
items[7778] = { name = "Torn Hide", quality = 0, type = "Trade Goods", sub = "Leather", class = 7, loc = "", req = 0, bind = 0, stack = 5, price = 3 }
items[9999] = { name = "Lionheart Helm", quality = 4, type = "Armor", sub = "Plate", class = 4, loc = "INVTYPE_HEAD", req = 50, bind = 2, stack = 1, price = 50000, ilvl = 62 }
-- Not cached yet: GetItemInfo answers nothing for it.
items[8001] = { name = "Odd Bone", quality = 0, type = "Miscellaneous", sub = "Junk", class = 15, loc = "", req = 0, bind = 0, stack = 5, price = 2, uncached = true }

env.ITEM_QUALITY0_DESC = "Poor"
env.ITEM_QUALITY1_DESC = "Common"
env.ITEM_QUALITY4_DESC = "Epic"
env.INVTYPE_HEAD = "Head"
env.BUYBACK_ITEMS_PER_PAGE = 12
env.Enum = {
	ItemQuality = { Poor = 0, Common = 1, Rare = 3 },
	BagIndex = { ReagentBag = 5, Keyring = -1 },
	BankType = { Character = 0 },
	BagSlotFlags = { ExcludeJunkSell = 4 },
}

local function idOf(itemInfo)
	if type(itemInfo) == "number" then
		return itemInfo
	end
	return tonumber(tostring(itemInfo):match("item:(%d+)"))
end

local itemInfoCalls = 0
local used, picked = {}, 0
local backpackExcluded = false
env.C_Container = {
	GetContainerNumSlots = function(bag)
		return bags[bag] and 8 or 0
	end,
	GetContainerItemInfo = function(bag, slot)
		return bags[bag] and bags[bag][slot]
	end,
	GetContainerNumFreeSlots = function()
		return 0, 0
	end,
	GetContainerItemQuestInfo = function()
		return { isQuestItem = false, isActive = false }
	end,
	GetContainerItemEquipmentSetInfo = function(bag, slot)
		local list = sets[bag .. ":" .. slot]
		return list ~= nil, list or ""
	end,
	UseContainerItem = function(bag, slot)
		used[#used + 1] = bag .. ":" .. slot
	end,
	PickupContainerItem = function()
		picked = picked + 1
	end,
	GetBackpackSellJunkDisabled = function()
		return backpackExcluded
	end,
	GetBagSlotFlag = function()
		return false
	end,
}
env.C_Item = {
	GetItemInfoInstant = function(itemInfo)
		local id = idOf(itemInfo)
		local it = items[id]
		if not it then
			return nil
		end
		return id, it.type, it.sub, it.loc, 0, it.class, 0
	end,
	GetItemInfo = function(itemInfo)
		itemInfoCalls = itemInfoCalls + 1
		local id = idOf(itemInfo)
		local it = items[id]
		if not it or it.uncached then
			return nil
		end
		return it.name, "item:" .. id, it.quality, it.ilvl or 1, it.req, it.type, it.sub, it.stack, it.loc, 0, it.price, it.class, 0, it.bind
	end,
	GetDetailedItemLevelInfo = function(itemInfo)
		local it = items[idOf(itemInfo)]
		return it and it.ilvl
	end,
	GetItemQualityColor = function()
		return 1, 1, 1
	end,
}
local newItems = {}
env.C_NewItems = {
	IsNewItem = function(bag, slot)
		return newItems[bag .. ":" .. slot] == true
	end,
}
local sellAllCalls = 0
env.C_MerchantFrame = {
	IsSellAllJunkEnabled = function()
		return true
	end,
	SellAllJunkItems = function()
		sellAllCalls = sellAllCalls + 1
	end,
}
env.GetMoney = function()
	return 0
end
env.InCombatLockdown = function()
	return false
end
local cursor
env.GetCursorInfo = function()
	return cursor
end
env.ClearCursor = function() end
local targeting = false
env.SpellIsTargeting = function()
	return targeting
end
env.SpellCanTargetItem = function()
	return false
end
env.SpellCanTargetItemID = function()
	return false
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Bags = C.Bags or {}
C.Bags.JunkList = C.Bags.JunkList or {}
C.Bags.Favorites = C.Bags.Favorites or {}
C.Automation = C.Automation or {}
C.Automation.SellOldGear = false

sandbox:load("Modules/Bags/Core.lua")
local Bags = sandbox:module("Bags")
sandbox:load("Modules/Bags/Search.lua")
sandbox:load("Modules/Bags/QuestDone.lua")
sandbox:load("Modules/Bags/Stack.lua")
sandbox:load("Modules/Bags/Transfer.lua")
sandbox:load("Modules/Bags/DeleteCheapest.lua")
sandbox:load("Modules/Automation/Core.lua")
sandbox:load("Modules/Automation/SellJunk.lua")
local Search, Transfer = Bags.Search, Bags.Transfer

-- ---------------------------------------------------------------------------
-- One shared "a spell wants an item" test
-- ---------------------------------------------------------------------------

check(Bags.SpellWantsItem() == false, "no spell is waiting")
targeting = true
check(Bags.SpellWantsItem() == true, "SpellIsTargeting counts")
check(Transfer.Targeting == Bags.SpellWantsItem, "the send button uses the shared test")
check(Bags:StackBlocked() == "targeting", "the stack merger uses the shared test")
targeting = false
env.SpellCanTargetItemID = function()
	return true
end
check(Bags.SpellWantsItem() == true, "SpellCanTargetItemID counts")
env.SpellCanTargetItemID = function()
	return false
end

-- ---------------------------------------------------------------------------
-- The junk seller stops while a spell waits for an item target
-- ---------------------------------------------------------------------------

put(0, 1, 7777, 4)
put(0, 2, 7778, 2)
put(0, 3, 2589, 5)
C.Bags.JunkList[2589] = true
sandbox:fire("MERCHANT_SHOW")

-- One by one: the first sale goes inside the call, the rest on a timer.
C.Automation.SellSafe = true
K.SellJunkItems(true)
check(#used == 1, "the first item sells straight away")
targeting = true
sandbox:runTimers()
check(#used == 1, "a spell that starts targeting mid-run stops the queue")
targeting = false

used = {}
targeting = true
K.SellJunkItems(true)
sandbox:runTimers()
check(#used == 0, "nothing sells while a spell is already waiting for an item")
targeting = false
K.SellJunkItems(true)
sandbox:runTimers()
check(#used == 3, "with the spell gone everything sells again")

-- The bulk sell of greys is held back too.
C.Automation.SellSafe = false
used = {}
targeting = true
K.SellJunkItems(true)
sandbox:runTimers()
check(sellAllCalls == 0 and #used == 0, "the bulk grey sell waits while a spell is targeting")
targeting = false
K.SellJunkItems(true)
sandbox:runTimers()
check(sellAllCalls == 1, "the bulk grey sell runs once nothing is targeting")

-- ---------------------------------------------------------------------------
-- Locked slots and second clicks
-- ---------------------------------------------------------------------------

C.Automation.SellSafe = true
bags[0] = {}
put(0, 1, 7777, 4)
put(0, 2, 7778, 2)
bags[0][1].isLocked = true
used = {}
K.SellJunkItems(true)
check(#used == 0 and K.IsSellingJunk(), "a locked item does not end the run")
check(Bags:StackBlocked() == "selling", "stacks are not merged during a sale")
bags[0][1].isLocked = false
-- A second click while it runs adds nothing that is already waiting.
K.SellJunkItems(true)
sandbox:runTimers()
check(#used == 2, "both sell once each, the locked one after it is free, got " .. #used)
check(not K.IsSellingJunk(), "and the run ends")

-- What the player saves while the run goes on is kept: a star, an equipment set,
-- a junk mark taken off.
for what, save in pairs({
	star = function()
		C.Bags.Favorites[7778] = true
	end,
	set = function()
		sets["0:2"] = "Raid"
	end,
	bag = function()
		backpackExcluded = true
	end,
}) do
	bags[0] = {}
	put(0, 1, 7777, 4)
	put(0, 2, 7778, 2)
	used = {}
	K.SellJunkItems(true)
	save()
	sandbox:runTimers()
	backpackExcluded = false
	check(#used == 1 and used[1] == "0:1", "saved mid-run is not sold: " .. what)
	C.Bags.Favorites[7778], sets["0:2"] = nil, nil
end
bags[0] = {}
put(0, 1, 7777, 4)
put(0, 2, 2589, 5)
used = {}
K.SellJunkItems(true)
C.Bags.JunkList[2589] = nil
sandbox:runTimers()
check(#used == 1, "nor is one whose junk mark was taken off")
C.Bags.JunkList[2589] = true

-- One that never unlocks is given up on.
bags[0] = {}
put(0, 1, 7777, 4)
bags[0][1].isLocked = true
used = {}
K.SellJunkItems(true)
sandbox:runTimers()
check(#used == 0 and not K.IsSellingJunk(), "an item locked for good is left alone")
C.Automation.SellSafe = false

-- ---------------------------------------------------------------------------
-- The Sell button counts what a click sells
-- ---------------------------------------------------------------------------

bags[0] = {}
put(0, 1, 7777, 4) -- 28 copper, in the backpack
put(1, 1, 7778, 2) -- 6 copper
put(1, 2, 2589, 3) -- 39 copper, flagged
check(K.IsJunkForSale(0, 1, bags[0][1], true) == true, "a grey in the backpack is for sale")
check(Bags:GetJunkValue() == 28 + 6 + 39, "the value adds greys and flagged items")
backpackExcluded = true
check(K.IsJunkForSale(0, 1, bags[0][1], true) == false, "an excluded bag is never sold from")
check(Bags:GetJunkValue() == 6 + 39, "junk in an excluded bag is not counted")
backpackExcluded = false

-- An uncached price is asked for again once its data arrives.
wipe(Bags.pendingItems)
put(1, 3, 8001, 1)
Bags:GetJunkValue()
check(Bags.pendingItems[8001] == true, "an uncached junk price waits for its item data")
bags[1][3] = nil

-- Hidden bags skip the scan, and the send button settles the sell button.
local scans = 0
local realValue = Bags.GetJunkValue
Bags.GetJunkValue = function(self)
	scans = scans + 1
	return realValue(self)
end
local sellShown = true
local hiddenFrame = {
	IsShown = function()
		return false
	end,
	SellButton = {
		Hide = function()
			sellShown = false
		end,
		Show = function()
			sellShown = true
		end,
	},
}
Bags:UpdateSellButton(hiddenFrame)
check(scans == 0 and sellShown == false, "closed bags do not scan for junk")
local sendUpdates, sellUpdates = 0, 0
local realSend, realSell = Bags.UpdateSendButton, Bags.UpdateSellButton
Bags.UpdateSendButton = function()
	sendUpdates = sendUpdates + 1
end
Bags.UpdateSellButton = function()
	sellUpdates = sellUpdates + 1
end
Bags.BagFrame = { SendButton = {} }
Bags:UpdateMerchantButtons()
check(sendUpdates == 1 and sellUpdates == 0, "one refresh updates the sell button once, through the send button")
Bags.BagFrame = nil
Bags:UpdateMerchantButtons()
check(sellUpdates == 1, "without the send button the sell button updates itself")
Bags.UpdateSendButton, Bags.UpdateSellButton, Bags.GetJunkValue = realSend, realSell, realValue

-- ---------------------------------------------------------------------------
-- Cached search facts read the same as fresh ones
-- ---------------------------------------------------------------------------

local function same(a, b, path)
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b, path
	end
	for k, v in pairs(a) do
		local ok, where = same(v, b[k], path .. "." .. tostring(k))
		if not ok then
			return false, where
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false, path .. "." .. tostring(k)
		end
	end
	return true
end

bags[0], bags[1] = {}, {}
put(0, 1, 7777, 4)
put(0, 2, 9999, 1)
put(0, 3, 2589, 5)
sets["0:2"] = "Tank"
newItems["0:3"] = true
local cache = {}
for slot = 1, 3 do
	local info = bags[0][slot]
	local ok, where = same(Search.Facts(0, slot, info), Search.CachedFacts(cache, 0, slot, info), "facts")
	check(ok, "cached facts match fresh facts for slot " .. slot .. " (" .. tostring(where) .. ")")
end
itemInfoCalls = 0
for slot = 1, 3 do
	Search.CachedFacts(cache, 0, slot, bags[0][slot])
end
check(itemInfoCalls == 0, "a second pass reads no item info")

-- What the player can change without a relayout reads fresh.
C.Bags.Favorites[9999] = true
check(Search.CachedFacts(cache, 0, 2, bags[0][2]).flags.favourite == true, "a new favourite shows at once")
C.Bags.Favorites[9999] = nil
check(Search.CachedFacts(cache, 0, 2, bags[0][2]).flags.favourite == nil, "an unpinned favourite clears at once")
C.Bags.JunkList[2589] = true
check(Search.CachedFacts(cache, 0, 3, bags[0][3]).flags.junk == true, "an item flagged as junk reads as junk at once")
C.Bags.JunkList[2589] = nil
check(Search.CachedFacts(cache, 0, 3, bags[0][3]).flags.junk == nil, "unflagged, it does not")
newItems["0:3"] = nil
check(Search.CachedFacts(cache, 0, 3, bags[0][3]).flags.new == nil, "the new glow going away reads at once")
check(Search.CachedFacts(cache, 0, 1, bags[0][1]).flags.junk == true, "a grey stays junk")

-- A changed stack or item is read again.
itemInfoCalls = 0
put(0, 3, 2589, 9)
check(Search.CachedFacts(cache, 0, 3, bags[0][3]).count == 9 and itemInfoCalls > 0, "a stack change reads the slot again")
put(0, 3, 7778, 1)
check(Search.CachedFacts(cache, 0, 3, bags[0][3]).flags.leather == true, "a new item in the slot is read again")

-- Through the window: one cache per window, answers unchanged.
local function fakeButton(bag, slot)
	return {
		alpha = 1,
		GetBagID = function()
			return bag
		end,
		GetID = function()
			return slot
		end,
		SetAlpha = function(self, a)
			self.alpha = a
		end,
	}
end
local frame = { pool = { fakeButton(0, 1), fakeButton(0, 2), fakeButton(0, 3) }, poolUsed = 3 }
Bags:ApplySearch(frame, "epic")
check(frame.pool[1].alpha == 0.25 and frame.pool[2].alpha == 1 and frame.pool[3].alpha == 0.25, "the search picks out the same buttons")
itemInfoCalls = 0
Bags:ApplySearch(frame, "epic | tooth")
check(frame.pool[1].alpha == 1 and frame.pool[2].alpha == 1 and frame.pool[3].alpha == 0.25, "the next keystroke answers the same")
check(itemInfoCalls == 0, "the next keystroke reads no item info")
Bags:DropSearchFacts()
check(frame.factsCache ~= nil, "a window keeps its cache table")

-- ---------------------------------------------------------------------------
-- Delete Cheapest Junk deletes only the stack it priced
-- ---------------------------------------------------------------------------

local confirmFn
K.Confirm = function(_, fn)
	confirmFn = fn
end
local printed = {}
K.Print = function(msg)
	printed[#printed + 1] = msg
end
bags[0], bags[1] = {}, {}
put(0, 1, 7777, 1)
Bags:DeleteCheapestJunk()
put(0, 1, 7777, 5)
confirmFn()
check(picked == 0, "a stack that grew under the prompt is not deleted")
put(0, 1, 7777, 1)
Bags:DeleteCheapestJunk()
targeting = true
confirmFn()
check(picked == 0, "nothing is picked up while a spell waits for an item")
targeting = false
put(0, 1, 7777, 1, { isLocked = true })
Bags:DeleteCheapestJunk()
confirmFn()
check(picked == 0, "a locked slot is not picked up")
put(0, 1, 7777, 1)
Bags:DeleteCheapestJunk()
confirmFn()
check(picked == 1, "the confirmed stack is picked up")

-- ---------------------------------------------------------------------------
-- Selling search matches keeps set pieces and favourites
-- ---------------------------------------------------------------------------

local sellable = { price = 10 }
check(Transfer.Eligible("vendor", sellable) == true, "a priced item may be sold")
check(Transfer.Eligible("vendor", { price = 10, inSet = true }) == false, "an equipment set piece is never sold from the search")
check(Transfer.Eligible("vendor", { price = 10, favourite = true }) == false, "a favourite is never sold from the search")
check(Transfer.Eligible("bank", { price = 10, inSet = true, favourite = true }) == true, "set pieces and favourites still go to the bank")
