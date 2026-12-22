--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Transfer.lua
	Purpose:
		Send what you searched for. While the bag search picks out items and a
		trade, the mail's send page, a merchant or the bank is open, one button
		beside the search box moves every match there, the same way a right-click
		on each would. Selling asks for a second click first.

		A section's right-click menu does the same for everything under its header,
		and takes a bank section back out to the bags (Groups.lua).

		It also keeps track of which of those windows is open, for this button and
		for the stack merger (Stack.lua), which stays away from trade, mail and the
		auction house.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]
local AddOnName = ...

local Module = K:GetModule("Bags", true)
if not Module then
	return
end

local _G = _G
local ipairs = ipairs
local select = select
local type = type
local tonumber = tonumber
local format = string.format
local find = string.find
local max = math.max
local IsSecret = K.IsSecret or function()
	return false
end

local Transfer = {}
Module.Transfer = Transfer

-- A short beat between items, the same pace the junk seller keeps.
Transfer.STEP = 0.2
-- Whether a bag item is starred or in an equipment set, which the merchant never gets.
local function IsKept(bag, slot, info)
	local inSet = C_Container.GetContainerItemEquipmentSetInfo and C_Container.GetContainerItemEquipmentSetInfo(bag, slot) and true or false
	local itemID = info.itemID
	return inSet, not IsSecret(itemID) and itemID and C.Bags.Favorites and C.Bags.Favorites[itemID] and true or false
end

-- How long a sell click stays armed for its confirm click.
Transfer.ARM_TIME = 5

-- Which windows are open, from their own show and close events. A frame's
-- IsShown can still be false while its show event is being handled.
local Windows = { trade = false, mail = false, merchant = false, bank = false, auction = false }
Module.Windows = Windows

-- ---------------------------------------------------------------------------
-- Pure rules
-- ---------------------------------------------------------------------------

-- Whether one item may go to that window. item: { isBound, isLocked, hasNoValue,
-- price, isQuest, refundable, inSet, favourite }. Bound items cannot be traded
-- or mailed. Quest items, refundable purchases, equipment set pieces and
-- favourites are never sold from here, and only items with a sell price go to
-- a merchant.
function Transfer.Eligible(where, item)
	if not item or item.isLocked then
		return false
	end
	if where == "trade" or where == "mail" then
		return not item.isBound and not item.isQuest
	elseif where == "vendor" then
		return not item.hasNoValue and not item.isQuest and not item.refundable and not item.inSet and not item.favourite and (item.price or 0) > 0
	elseif where == "bank" or where == "bags" then
		return true
	end
	return false
end

-- Cut a list to the room left (nil = no limit). Returns a new list.
function Transfer.Fit(list, room)
	local out = {}
	local limit = room and max(room, 0) or #list
	for i = 1, #list do
		if #out >= limit then
			break
		end
		out[#out + 1] = list[i]
	end
	return out
end

-- ---------------------------------------------------------------------------
-- Where a right-click sends a bag item now
-- ---------------------------------------------------------------------------

local function TradeRoom()
	local maxItems = tonumber(_G.MAX_TRADABLE_ITEMS) or 6
	local used = 0
	for i = 1, maxItems do
		if GetTradePlayerItemLink and GetTradePlayerItemLink(i) then
			used = used + 1
		end
	end
	return maxItems - used
end

local function MailRoom()
	local maxItems = tonumber(_G.ATTACHMENTS_MAX_SEND) or 12
	local used = 0
	for i = 1, maxItems do
		if HasSendMailItem and HasSendMailItem(i) then
			used = used + 1
		end
	end
	return maxItems - used
end

-- General free slots across a list of containers. Partial stacks that could be
-- topped up are not counted, so this can only undercount.
local function FreeRoom(bags)
	local free = 0
	for _, bag in ipairs(bags) do
		local slots, family = C_Container.GetContainerNumFreeSlots(bag)
		if (family or 0) == 0 then
			free = free + (slots or 0)
		end
	end
	return free
end

local function BankRoom()
	return FreeRoom(Module.GetBankBags and Module:GetBankBags() or {})
end

local function FrameShown(name)
	local frame = _G[name]
	return type(frame) == "table" and type(frame.IsShown) == "function" and frame:IsShown() and true or false
end

-- What the client itself says about an NPC window: true or false, or nil when
-- this client has no interaction manager to ask.
local function Interacting(kind)
	local manager = C_PlayerInteractionManager
	local types = Enum and Enum.PlayerInteractionType
	local value = types and types[kind]
	if not (manager and manager.IsInteractingWithNpcOfType and type(value) == "number") then
		return nil
	end
	return manager.IsInteractingWithNpcOfType(value) and true or false
end

-- The client's answer first, the frame as a fallback.
local function ClientSays(kind, frameName)
	local answer = Interacting(kind)
	if answer == nil then
		return FrameShown(frameName)
	end
	return answer
end

-- A spell waiting for an item target would take the item instead (Core.lua).
local Targeting = Module.SpellWantsItem
Transfer.Targeting = Targeting

-- Whether the client agrees that window is really open. The event-tracked
-- Windows table alone can drift (a missed close), and a right-click with
-- nothing open would use or equip the item.
function Transfer.ClientAgrees(where)
	if where == "trade" then
		return FrameShown("TradeFrame")
	elseif where == "mail" then
		return ClientSays("MailInfo", "MailFrame") and FrameShown("SendMailFrame")
	elseif where == "vendor" then
		return ClientSays("Merchant", "MerchantFrame")
	elseif where == "bank" then
		return ClientSays("Banker", "BankFrame")
	end
	return false
end

-- Where items would go and how many more fit there (nil = no limit), or nil.
-- The auction house wins over everything: a right-click there posts the item.
function Module:SendTarget()
	local where, room = self:TrackedTarget()
	if not where or Targeting() or Interacting("Auctioneer") or not Transfer.ClientAgrees(where) then
		return nil
	end
	return where, room
end

-- Room in the bags for what is taken out of the bank, or nil while no bank is open.
function Module:WithdrawRoom()
	if self:SendTarget() ~= "bank" then
		return nil
	end
	return FreeRoom(self.BagIDs)
end

-- The same answer from the tracked windows only.
function Module:TrackedTarget()
	if Windows.auction then
		return nil
	end
	if Windows.trade then
		return "trade", TradeRoom()
	end
	if Windows.mail then
		return "mail", MailRoom()
	end
	if Windows.merchant then
		-- The game does not sell from a right-click while the buyback tab is up.
		local merchant = _G.MerchantFrame
		if merchant and merchant.selectedTab == 2 then
			return nil
		end
		return "vendor", tonumber(_G.BUYBACK_ITEMS_PER_PAGE) or 12
	end
	if Windows.bank then
		return "bank", BankRoom()
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- The matches
-- ---------------------------------------------------------------------------

local refundLocation

local function Refundable(bag, slot)
	if not (C_Item and C_Item.CanBeRefunded and ItemLocation) then
		return false
	end
	refundLocation = refundLocation or ItemLocation:CreateEmpty()
	refundLocation:SetBagAndSlot(bag, slot)
	return C_Item.CanBeRefunded(refundLocation) and true or false
end

local QUEST_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Questitem or 12

-- What Transfer.Eligible needs to know about the item in a slot.
local function Describe(where, bag, slot, info)
	local quest = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
	local isQuest = type(quest) == "table" and (quest.isQuestItem or quest.questID) and true or false
	local price, inSet, favourite = 0, false, false
	if where == "vendor" then
		price = (select(11, C_Item.GetItemInfo(info.hyperlink)) or 0) * (info.stackCount or 1)
		inSet, favourite = IsKept(bag, slot, info)
		-- The game's quest flag misses some items of the quest class.
		isQuest = isQuest or select(6, C_Item.GetItemInfoInstant(info.hyperlink)) == QUEST_CLASS
	end
	return {
		isBound = not IsSecret(info.isBound) and info.isBound,
		isLocked = info.isLocked,
		hasNoValue = info.hasNoValue,
		price = price,
		isQuest = isQuest,
		refundable = where == "vendor" and Refundable(bag, slot),
		inSet = inSet,
		favourite = favourite,
	}
end

-- The items of these bags that may go where and that picks answers true for, in
-- bag order, as { bag, slot, link, value }.
local function Collect(where, bags, picks)
	local out = {}
	for _, bag in ipairs(bags) do
		if bag ~= Module.KeyringBag then
			for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
				local info = C_Container.GetContainerItemInfo(bag, slot)
				local link = info and info.hyperlink
				if not IsSecret(link) and link and picks(bag, slot, info) then
					local item = Describe(where, bag, slot, info)
					if Transfer.Eligible(where, item) then
						out[#out + 1] = { bag = bag, slot = slot, link = link, value = item.price }
					end
				end
			end
		end
	end
	return out
end

-- The bag items the search picks out that may go where.
function Module:GetSendMatches(where)
	local f = self.BagFrame
	local Search = self.Search
	if not (f and f.Search and Search) then
		return {}
	end
	local query, incomplete = Search.Parse(f.Search:GetText())
	if not query or incomplete then
		return {}
	end
	-- The search pass just answered most slots, merged stacks aside.
	local known = self.searchMatches
	if known and known.text ~= f.Search:GetText() then
		known = nil
	end
	return Collect(where, f.bags or self.BagIDs, function(bag, slot, info)
		local hit = known and known[bag * 1000 + slot]
		if hit == nil then
			hit = Search.Match(query, Search.CachedFacts(f.factsCache, bag, slot, info))
		end
		return hit
	end)
end

-- What one click would move now: the list cut to what fits, and where.
function Module:PlanSend()
	local where, room = self:SendTarget()
	if not where then
		return {}, nil
	end
	return Transfer.Fit(self:GetSendMatches(where), room), where
end

-- ---------------------------------------------------------------------------
-- Running
-- ---------------------------------------------------------------------------

local run -- { where, list, index }
local armedUntil = 0
-- The search the sell was armed for. Any change to it disarms.
local armedText
-- Set once the client refused a timed move. From then on each click moves one
-- item, inside the click, which the client always takes.
Transfer.perClick = false

local function UseItem(where, bag, slot)
	if where == "bank" then
		local bank = _G.BankFrame
		local bankType = bank and bank.GetActiveBankType and bank:GetActiveBankType() or (Enum.BankType and Enum.BankType.Character)
		C_Container.UseContainerItem(bag, slot, nil, bankType, false)
	else
		C_Container.UseContainerItem(bag, slot)
	end
end

local function Finish()
	run = nil
	Module:UpdateSendButton()
end

-- One item. Every guard is checked again right before the call, since a
-- right-click with nothing open would use or equip the item instead.
local function Step()
	if not run then
		return
	end
	if InCombatLockdown() then
		return Finish()
	end
	local where, room = Module:SendTarget()
	if run.where == "bags" and where == "bank" then
		where, room = "bags", Module:WithdrawRoom()
	end
	if where ~= run.where or (room and room <= 0) then
		return Finish()
	end
	run.index = run.index + 1
	local item = run.list[run.index]
	if not item then
		return Finish()
	end
	local info = C_Container.GetContainerItemInfo(item.bag, item.slot)
	if info and not info.isLocked and info.hyperlink == item.link then
		-- Asked again: the player may have starred it since the click, or put another
		-- copy in this slot that can still be refunded.
		if Transfer.Eligible(where, Describe(where, item.bag, item.slot, info)) then
			UseItem(where, item.bag, item.slot)
		end
	end
	if Transfer.perClick or not run then
		return Finish()
	end
	C_Timer.After(Transfer.STEP, Step)
end

function Module:IsSending()
	return run ~= nil
end

function Module:SendMatches()
	if run or InCombatLockdown() or (self.IsStacking and self:IsStacking()) then
		return
	end
	local list, where = self:PlanSend()
	if #list == 0 then
		return
	end
	if where == "vendor" and GetTime() > armedUntil then
		armedUntil = GetTime() + Transfer.ARM_TIME
		armedText = self.BagFrame.Search:GetText()
		self:UpdateSendButton()
		C_Timer.After(Transfer.ARM_TIME + 0.1, function()
			Module:UpdateSendButton()
		end)
		return
	end
	armedUntil = 0
	run = { where = where, list = list, index = 0 }
	-- The first item goes inside the click itself.
	Step()
end

-- ---------------------------------------------------------------------------
-- A whole section
-- ---------------------------------------------------------------------------

-- What moving the sections in keys (section key -> true) of window f would do
-- now: the items cut to what fits, where they go, and their sell value.
function Module:PlanSection(f, keys)
	if run or InCombatLockdown() or (self.IsStacking and self:IsStacking()) then
		return {}
	end
	local where, room = self:SendTarget()
	if f == self.BankFrame then
		-- Only the way back to the bags makes sense for what is in the bank.
		where, room = where == "bank" and "bags" or nil, self:WithdrawRoom()
	elseif f ~= self.BagFrame then
		where = nil
	end
	if not where then
		return {}
	end
	local list = Transfer.Fit(Collect(where, f.bags or self.BagIDs, function(bag, slot, info)
		return keys[self:GetCategory(bag, slot, info)]
	end), room)
	local value = 0
	for _, item in ipairs(list) do
		value = value + (item.value or 0)
	end
	return list, where, value
end

-- Move a planned section. Each item is checked again right before it goes.
function Module:SendSection(list, where)
	if run or InCombatLockdown() or #list == 0 then
		return
	end
	armedUntil = 0
	run = { where = where, list = list, index = 0 }
	Step()
end

-- ---------------------------------------------------------------------------
-- The button
-- ---------------------------------------------------------------------------

local LABELS = {
	trade = L["Move %d to Trade"],
	mail = L["Move %d to Mail"],
	bank = L["Move %d to Bank"],
	vendor = L["Sell %d"],
}

local function CreateSendButton(f)
	local button = CreateFrame("Button", f:GetName() .. "Send", f)
	button:SetSize(110, 20)
	button:SetPoint("LEFT", f.Search, "RIGHT", 6, 0)
	button.Text = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(button.Text, 12, K.FontOutlineStyle())
	button.Text:SetPoint("CENTER")
	button:SetFontString(button.Text)
	button:SetScript("OnClick", function()
		Module:SendMatches()
	end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(L["Send Search Matches"], 1, 1, 1)
		GameTooltip:AddLine(L["Moves every bag item your search picks out into the open trade, mail, merchant or bank window, the same as right-clicking each one."], nil, nil, nil, true)
		if self.where == "vendor" then
			GameTooltip:AddLine(L["Selling takes a second click, and sells up to 12 items at a time. Only the last 12 items sold to a merchant can be bought back, so earlier sales can drop off the list."], 1, 0.82, 0, true)
		end
		if Transfer.perClick then
			GameTooltip:AddLine(L["The game only takes one item per click here."], 1, 0.82, 0, true)
		end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	K.SkinButton(button)
	button:Hide()
	f.SendButton = button
	return button
end

function Module:UpdateSendButton()
	local f = self.BagFrame
	local button = f and f.SendButton
	if not button then
		return
	end
	local list, where = {}, nil
	if f:IsShown() and not InCombatLockdown() then
		list, where = self:PlanSend()
	end
	button.where = where
	if armedUntil > 0 and f.Search:GetText() ~= armedText then
		armedUntil = 0
	end
	local label, short
	if run then
		label = L["Moving..."]
	elseif #list == 0 then
		button:Hide()
		self:UpdateSellButton(f)
		return
	elseif where == "vendor" and GetTime() <= armedUntil then
		local value = 0
		for _, item in ipairs(list) do
			value = value + (item.value or 0)
		end
		label = format(L["Click again to sell %d (%s)"], #list, K.CoinString(value))
		-- The tooltip explains the second click.
		short = format(LABELS.vendor, #list) .. "?"
	else
		label = format(LABELS[where], #list)
	end
	self:FitSearchButton(f, button, label, short)
	button:Show()
	-- The junk seller sits in the same spot. A search means the player wants this.
	if f.SellButton then
		f.SellButton:Hide()
	end
	self:FitClamp(f)
end

-- Coalesce a burst of window and bag events into one update next frame.
local function SendUpdate()
	Module:UpdateSendButton()
end

function Module:QueueSendUpdate()
	K.Coalesce("Bags.SendUpdate", 0, SendUpdate)
end

function Module:SetupTransfer()
	if self.BagFrame and self.BagFrame.Search then
		CreateSendButton(self.BagFrame)
	end

	local function Track(key, open, event, extra)
		self:RegisterEvent(event, function()
			Windows[key] = open
			if extra then
				extra()
			end
			if not open then
				armedUntil = 0
			end
			self:QueueSendUpdate()
		end)
	end
	Track("trade", true, "TRADE_SHOW")
	Track("trade", false, "TRADE_CLOSED")
	Track("mail", true, "MAIL_SHOW")
	Track("mail", false, "MAIL_CLOSED")
	Track("merchant", true, "MERCHANT_SHOW")
	Track("merchant", false, "MERCHANT_CLOSED")
	Track("bank", true, "BANKFRAME_OPENED")
	Track("bank", false, "BANKFRAME_CLOSED")
	Track("auction", true, "AUCTION_HOUSE_SHOW")
	Track("auction", false, "AUCTION_HOUSE_CLOSED")
	-- The mail's send tab and attachments, and the trade's own slots, change the
	-- room left without a show or close.
	self:RegisterEvent("MAIL_SEND_INFO_UPDATE", "QueueSendUpdate")
	self:RegisterEvent("TRADE_PLAYER_ITEM_CHANGED", "QueueSendUpdate")
	self:RegisterEvent("PLAYER_REGEN_DISABLED", "QueueSendUpdate")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "QueueSendUpdate")
	-- A spell starting or stopping its item targeting hides or shows the button.
	self:RegisterEvent("CURRENT_SPELL_CAST_CHANGED", "QueueSendUpdate")

	-- A timed move the client refused. Stop the run and fall back to one item per
	-- click, which runs inside a hardware event.
	local function Refused(_, _, addon, fn)
		if addon == AddOnName and type(fn) == "string" and find(fn, "UseContainerItem", 1, true) then
			Transfer.perClick = true
			run = nil
			self:QueueSendUpdate()
		end
	end
	self:RegisterEvent("ADDON_ACTION_BLOCKED", Refused)
	self:RegisterEvent("ADDON_ACTION_FORBIDDEN", Refused)
end
