--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Stack.lua
	Purpose:
		Top up partial stacks of the same item so two half stacks stop taking two
		slots (Merge Duplicate Stacks only hides that on screen). A few moves per
		round, a short beat apart, re-reading the bags between rounds. It never
		runs in combat, with something on the cursor, during a trade, the mail or
		the auction house (a split stack there is meant to stay split), while a
		sort is settling or while search matches are being sent. If a slot no
		longer holds what the round planned on, the run stops.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Bags", true)
if not Module then
	return
end

local ipairs = ipairs
local select = select
local type = type
local min = math.min
local IsSecret = K.IsSecret or function()
	return false
end

local Stack = {}
Module.Stack = Stack

Stack.ROUND_MOVES = 4
Stack.DELAY = 0.35 -- seconds between rounds, time for the server to answer
Stack.MAX_ROUNDS = 25 -- a backstop, a full bag settles well before this
Stack.SORT_SETTLE = 3 -- seconds a sort keeps the merger away

-- ---------------------------------------------------------------------------
-- Pure planning
-- ---------------------------------------------------------------------------

-- slots: list of { bag, slot, key, count, max, locked } in bag order, key being
-- what decides that two stacks can merge (the item link). Returns one round of
-- moves { from = entry, to = entry, amount }: the last partial stack of an item
-- onto its first, the second last onto the second, and so on. Each slot takes
-- part in one move at most, the client locks both ends until the server answers.
function Stack.PlanRound(slots, limit)
	limit = limit or Stack.ROUND_MOVES
	local byKey, order = {}, {}
	for _, entry in ipairs(slots) do
		local key = entry.key
		if key and not entry.locked and type(entry.max) == "number" and entry.max > 1 and (entry.count or 0) > 0 and entry.count < entry.max then
			local list = byKey[key]
			if not list then
				list = {}
				byKey[key] = list
				order[#order + 1] = key
			end
			list[#list + 1] = entry
		end
	end
	local moves = {}
	for _, key in ipairs(order) do
		local list = byKey[key]
		local i, j = 1, #list
		while i < j do
			if #moves >= limit then
				return moves
			end
			local to, from = list[i], list[j]
			local amount = min(from.count, to.max - to.count)
			moves[#moves + 1] = { from = from, to = to, amount = amount }
			i, j = i + 1, j - 1
		end
	end
	return moves
end

-- Whether any merge is left at all.
function Stack.HasWork(slots)
	return #Stack.PlanRound(slots, 1) > 0
end

-- ---------------------------------------------------------------------------
-- Reading the bags
-- ---------------------------------------------------------------------------

local function MaxStack(itemID)
	if C_Item.GetItemMaxStackSizeByID then
		local size = C_Item.GetItemMaxStackSizeByID(itemID)
		if type(size) == "number" then
			return size
		end
	end
	return select(8, C_Item.GetItemInfo(itemID))
end

-- The stackable slots of a container's bags, in bag order.
function Module:ReadStackSlots(bags)
	local out = {}
	for _, bag in ipairs(bags) do
		if bag ~= self.KeyringBag then
			for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
				local info = C_Container.GetContainerItemInfo(bag, slot)
				local itemID = info and info.itemID
				local link = info and info.hyperlink
				local count = info and info.stackCount
				if not (IsSecret(itemID) or IsSecret(link) or IsSecret(count)) and itemID and link and count then
					local size = MaxStack(itemID)
					if size and size > 1 and count < size then
						out[#out + 1] = { bag = bag, slot = slot, key = link, count = count, max = size, locked = info.isLocked }
					end
				end
			end
		end
	end
	return out
end

-- ---------------------------------------------------------------------------
-- Running
-- ---------------------------------------------------------------------------

-- Why a merge cannot run now, or nil.
function Module:StackBlocked()
	if InCombatLockdown() then
		return "combat"
	end
	if GetCursorInfo() then
		return "cursor"
	end
	-- A spell waiting for an item target would take the first pickup as its target.
	if self.SpellWantsItem() then
		return "targeting"
	end
	local windows = self.Windows
	if windows and (windows.trade or windows.mail or windows.auction) then
		return "window"
	end
	if (self.sortingUntil or 0) > GetTime() then
		return "sort"
	end
	if self.IsSending and self:IsSending() then
		return "sending"
	end
	if K.IsSellingJunk and K.IsSellingJunk() then
		return "selling"
	end
	return nil
end

local running -- { bags, rounds }

local function StillThere(entry)
	local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
	return info ~= nil and not info.isLocked and info.hyperlink == entry.key and info.stackCount == entry.count
end

local function Round()
	if not running then
		return
	end
	-- A bank merge ends with the bank. Its containers cannot be touched once closed.
	local bankGone = running.isBank and not (Module.Windows and Module.Windows.bank)
	if bankGone or Module:StackBlocked() or running.rounds >= Stack.MAX_ROUNDS then
		running = nil
		return
	end
	running.rounds = running.rounds + 1
	local moves = Stack.PlanRound(Module:ReadStackSlots(running.bags))
	if #moves == 0 then
		running = nil
		return
	end
	for _, move in ipairs(moves) do
		-- The bag moved under us (loot, the player, a sort): stop, nothing half done.
		if not (StillThere(move.from) and StillThere(move.to)) or GetCursorInfo() then
			running = nil
			return
		end
		C_Container.PickupContainerItem(move.from.bag, move.from.slot)
		C_Container.PickupContainerItem(move.to.bag, move.to.slot)
		-- Anything the target could not take goes back where it came from.
		if GetCursorInfo() then
			ClearCursor()
		end
	end
	C_Timer.After(Stack.DELAY, Round)
end

function Module:IsStacking()
	return running ~= nil
end

-- Start merging the given bags (the inventory by default). A run already going
-- carries on.
function Module:MergeStacks(bags, isBank)
	if running or self:StackBlocked() then
		return
	end
	bags = bags or self.BagIDs
	running = { bags = bags, rounds = 0, isBank = isBank and true or false }
	Round()
end

-- The toolbar button and the open-the-bags option both land here.
function Module:MergeContainer(f)
	if not f then
		return
	end
	if f.isBank and not (self.Windows and self.Windows.bank) then
		return
	end
	self:MergeStacks(f.bags, f.isBank)
end

function Module:SetupStack()
	-- The client's own sort shuffles slots for a moment after the call returns.
	if self.SortContainer then
		hooksecurefunc(self, "SortContainer", function()
			Module.sortingUntil = GetTime() + Stack.SORT_SETTLE
		end)
	end
	-- Opening the bags merges right away when the option is on, a beat later so
	-- the window has settled.
	if self.OpenBags then
		hooksecurefunc(self, "OpenBags", function()
			if C.Bags.StackOnOpen then
				C_Timer.After(0.2, function()
					if Module.BagFrame and Module.BagFrame:IsShown() then
						Module:MergeContainer(Module.BagFrame)
					end
				end)
			end
		end)
	end
end
