-- The light bag refresh (Bags/Core.lua): a bag change that only moves stack
-- counts redraws those buttons, anything that could move an item in the grid
-- asks for the full relayout.

local env = sandbox.env

local bags = { [0] = {}, [1] = {} }
local function put(bag, slot, id, count)
	bags[bag][slot] = { itemID = id, hyperlink = "item:" .. id, quality = 1, stackCount = count }
end

env.C_Container = {
	GetContainerNumSlots = function(bag)
		return bags[bag] and 4 or 0
	end,
	GetContainerItemInfo = function(bag, slot)
		return bags[bag] and bags[bag][slot]
	end,
	GetContainerNumFreeSlots = function()
		return 0, 0
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/Bags/Core.lua")
local Bags = sandbox:module("Bags")

local category = {}
function Bags:GetCategory(bag, slot)
	return category[bag .. ":" .. slot] or "Trade"
end

-- What a layout would have recorded for the current bags.
local function window()
	local records = {}
	for _, bag in ipairs({ 0, 1 }) do
		records[bag] = { size = 4 }
		for slot = 1, 4 do
			local info = bags[bag][slot]
			if info then
				records[bag][slot] = { link = info.hyperlink, count = info.stackCount, key = Bags:GetCategory(bag, slot), entry = { bag, slot, 1, info.itemID, info.stackCount } }
			end
		end
	end
	return { bags = { 0, 1 }, slotRecords = records, slotCategories = true }
end

local function settle()
	-- A queued refresh skips the work, only clears the changed bags.
	K.Coalesce("Bags.Refresh", 0, function() end)
	Bags.MarkDirty = function() end
	Bags:BagsSettled()
	K.CancelCoalesce("Bags.Refresh")
end

put(0, 1, 2589, 5)
put(0, 2, 118, 3)
put(1, 1, 2592, 10)

local f = window()
put(0, 1, 2589, 9)
put(1, 1, 2592, 4) -- bag 1 did not report a change, so it is not read
Bags:BagChanged(nil, 0)
local out = {}
check(Bags.CountChanges(f, out) == true, "a stack count change needs no relayout")
check(#out == 1 and out[1].entry[5] == 9 and out[1].count == 9, "only the changed slot is redrawn, with its new count")
settle()

f = window()
bags[0][2] = nil
Bags:BagChanged(nil, 0)
check(Bags.CountChanges(f, {}) == false, "a slot emptied asks for the relayout")
settle()

f = window()
put(0, 3, 765, 1)
Bags:BagChanged(nil, 0)
check(Bags.CountChanges(f, {}) == false, "a slot filled asks for the relayout")
settle()

f = window()
put(0, 1, 2592, 9)
Bags:BagChanged(nil, 0)
check(Bags.CountChanges(f, {}) == false, "a different item in a slot asks for the relayout")
settle()

f = window()
put(0, 1, 2592, 12)
category["0:1"] = "New"
Bags:BagChanged(nil, 0)
check(Bags.CountChanges(f, {}) == false, "an item that changes section asks for the relayout")
category["0:1"] = nil
settle()

category["0:2"] = "Junk"
f = window()
put(0, 2, 118, 1)
Bags:BagChanged(nil, 0)
check(Bags.CountChanges(f, {}) == false, "junk asks for the relayout, its shelf shows a value")
category["0:2"] = nil
settle()

f = window()
f.slotRecords[0].size = 2
Bags:BagChanged(nil, 0)
check(Bags.CountChanges(f, {}) == false, "a bag that changed size asks for the relayout")
settle()

check(Bags.CountChanges({ bags = { 0 } }, {}) == false, "a window never laid out asks for the relayout")
