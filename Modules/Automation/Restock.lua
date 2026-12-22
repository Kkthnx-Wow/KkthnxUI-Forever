--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Automation/Restock.lua
	Purpose:
		A Restock button at the top of the merchant window. It tops your bags up to the
		amounts you set (ammunition, reagents, food, drink, anything a merchant
		sells for gold) and buys nothing until it is pressed. Its tooltip lists what
		a press would buy here and what it costs.

		The amounts are kept per character, as "itemID:count" pairs, so one
		profile shared by a hunter and a priest never buys arrows for the priest.
		They are edited on the Automation page (the list editor's item entries).

		Buying rules:
		  * only items this merchant sells for gold, not for other items or
		    currencies, and only ones the merchant lets you buy
		  * what is still needed is the amount less what the bags hold, rounded up
		    to the merchant's lot size (arrows come 200 at a time)
		  * limited stock and your gold cap it, in list order
		  * purchases go out a few a second, each checked against the merchant's
		    list again, and stop on a full bags or not enough gold error
		  * what a press bought counts as owned until the merchant closes, so a
		    second press before it lands cannot buy it twice
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Automation")

local ceil = math.ceil
local floor = math.floor
local max = math.max
local min = math.min
local format = string.format
local gmatch = string.gmatch
local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber
local type = type
local tremove = table.remove
local wipe = wipe
local BuyMerchantItem = BuyMerchantItem
local CreateFrame = CreateFrame
local hooksecurefunc = hooksecurefunc
local GameTooltip = GameTooltip
local GetMerchantItemID = GetMerchantItemID
local GetMerchantItemMaxStack = GetMerchantItemMaxStack
local GetMerchantNumItems = GetMerchantNumItems
local GetMoney = GetMoney
local C_Item = C_Item
local C_MerchantFrame = C_MerchantFrame
local C_Timer = C_Timer
local CoinString = K.CoinString

-- Purchases are spaced out, since the server refuses a burst.
local BUY_INTERVAL = 0.25
-- The most items one entry can ask for, so a typo cannot empty your gold.
local MAX_COUNT = 1000

-- ---------------------------------------------------------------------------
-- The per character list
-- ---------------------------------------------------------------------------

local function Store()
	KkthnxUIDB.restock = KkthnxUIDB.restock or {}
	return KkthnxUIDB.restock
end

function K.GetRestockText()
	return Store()[K.GetCharKey()] or ""
end

function K.SetRestockText(text)
	Store()[K.GetCharKey()] = (type(text) == "string" and text ~= "") and text or nil
	if Module.UpdateRestockButton then
		Module:UpdateRestockButton()
	end
end

-- { { id, count }, ... } in written order, one entry per item, the last count
-- written for an item wins.
local function ParseList(text)
	local list, at = {}, {}
	for id, count in gmatch(text or "", "(%d+)%s*:%s*(%d+)") do
		id, count = tonumber(id), min(tonumber(count), MAX_COUNT)
		if id and id > 0 and count and count > 0 then
			if at[id] then
				list[at[id]][2] = count
			else
				list[#list + 1] = { id, count }
				at[id] = #list
			end
		end
	end
	return list
end

-- ---------------------------------------------------------------------------
-- Planning
-- ---------------------------------------------------------------------------

local merchantOpen = false
-- itemID -> how many the bags should hold once this visit's purchases land.
local expected = {}
-- Set when an error stopped the queue. The counts above then promise buys
-- that will never land, so they are dropped once the bags settle.
local settle = false
-- Purchases waiting to go out: { index, id, quantity }.
local queue = {}
local buyTicker

local Readable = K.IsReadable

-- What a press would buy right now, as a list of
-- { index, id, quantity, cost, name }, and the total cost.
local function Plan()
	local entries = ParseList(K.GetRestockText())
	local buys, total = {}, 0
	if #entries == 0 or not merchantOpen then
		return buys, total
	end

	local wanted = {}
	for _, entry in ipairs(entries) do
		wanted[entry[1]] = true
	end
	local where = {}
	for index = 1, GetMerchantNumItems() do
		local id = GetMerchantItemID(index)
		if id and wanted[id] and not where[id] then
			where[id] = index
		end
	end

	local money = GetMoney()
	for _, entry in ipairs(entries) do
		local id, count = entry[1], entry[2]
		local index = where[id]
		local info = index and C_MerchantFrame.GetItemInfo(index)
		if info and info.isPurchasable and not info.hasExtendedCost and Readable(info.price) then
			local have = max(C_Item.GetItemCount(id), expected[id] or 0)
			local need = count - have
			if need > 0 then
				local lot = max(info.stackCount or 1, 1)
				local lots = ceil(need / lot)
				local stock = info.numAvailable
				if stock and stock >= 0 then
					-- 0 is sold out, -1 is no limit.
					lots = min(lots, stock)
				end
				if info.price > 0 then
					lots = min(lots, floor(money / info.price))
				end
				if lots > 0 then
					local cost = lots * info.price
					money = money - cost
					total = total + cost
					buys[#buys + 1] = { index = index, id = id, quantity = lots * lot, lot = lot, cost = cost, name = info.name, short = lots * lot < need }
				end
			end
		end
	end
	return buys, total
end

-- ---------------------------------------------------------------------------
-- Buying
-- ---------------------------------------------------------------------------

-- When the last purchase went out. The ticker is already gone by the time the
-- server refuses that last one (full bags, no gold), so the refusal is matched
-- to it by time instead.
local lastBuyAt = 0
local BUY_ERROR_WINDOW = 2

-- What did land is in the bags now, so the counts can be read again. Not while the
-- last purchase may still be on its way.
local function Settle()
	if not settle or buyTicker then
		return
	end
	local wait = BUY_ERROR_WINDOW - (GetTime() - lastBuyAt)
	if wait > 0 then
		C_Timer.After(wait, Settle)
		return
	end
	settle = false
	wipe(expected)
	Module:UpdateRestockButton()
end

local function StopBuying()
	if buyTicker then
		buyTicker:Cancel()
		buyTicker = nil
	end
	wipe(queue)
end

local function BuyNext()
	local job = queue[1]
	if not job or not merchantOpen then
		StopBuying()
		Module:UpdateRestockButton()
		return
	end
	tremove(queue, 1)
	-- The merchant's list can change while the queue runs (limited stock sold
	-- out), so the slot must still hold the same item.
	if GetMerchantItemID(job.index) == job.id then
		BuyMerchantItem(job.index, job.quantity)
		lastBuyAt = GetTime()
	elseif expected[job.id] then
		-- Never bought, so it must not count as on its way.
		expected[job.id] = expected[job.id] - job.quantity
	end
	if #queue == 0 then
		StopBuying()
		Module:UpdateRestockButton()
	end
end

function Module:Restock()
	if buyTicker or not merchantOpen then
		return
	end
	local buys, total = Plan()
	if #buys == 0 then
		return
	end
	local count = 0
	for _, buy in ipairs(buys) do
		count = count + buy.quantity
		-- One call buys at most the merchant's stack limit, in whole lots.
		local maxStack = GetMerchantItemMaxStack(buy.index) or buy.lot
		local chunk = max(buy.lot, floor(max(maxStack, 1) / buy.lot) * buy.lot)
		local left = buy.quantity
		while left > 0 do
			local quantity = min(chunk, left)
			queue[#queue + 1] = { index = buy.index, id = buy.id, quantity = quantity }
			left = left - quantity
		end
		-- On top of what an earlier press still has on the way, as Plan counts it.
		expected[buy.id] = max(C_Item.GetItemCount(buy.id), expected[buy.id] or 0) + buy.quantity
	end
	K.Print(L["Restocking %d items for %s."], count, CoinString(total))
	BuyNext()
	if #queue > 0 then
		buyTicker = C_Timer.NewTicker(BUY_INTERVAL, BuyNext)
	end
	self:UpdateRestockButton()
end

-- ---------------------------------------------------------------------------
-- The button
-- ---------------------------------------------------------------------------

local button

local function ShowTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(L["Restock"])
	local entries = ParseList(K.GetRestockText())
	if #entries == 0 then
		GameTooltip:AddLine(L["Set what to keep in stock on the Automation page of the options."], 1, 1, 1, true)
	elseif buyTicker then
		GameTooltip:AddLine(L["Buying..."], 1, 1, 1)
	else
		local buys, total = Plan()
		if #buys == 0 then
			GameTooltip:AddLine(L["Nothing on your list is needed from this merchant."], 1, 1, 1, true)
		else
			for _, buy in ipairs(buys) do
				local name = buy.name or C_Item.GetItemNameByID(buy.id) or ("item:" .. buy.id)
				local left = format("%s x%d", name, buy.quantity)
				if buy.short then
					left = left .. " " .. K.ColorText("warning", L["(not enough)"])
				end
				GameTooltip:AddDoubleLine(left, CoinString(buy.cost), 1, 1, 1, 1, 1, 1)
			end
			GameTooltip:AddDoubleLine(L["Total"], CoinString(total))
		end
	end
	GameTooltip:Show()
end

-- One state per row, with room around the button for its shadow and glow. Built
-- by Tools/button-art.py.
local BUTTON_ART = K.MediaFolder .. "Textures\\ButtonBlue.tga"
-- As wide as the item name box it sits above, so both edges line up.
local BUTTON_WIDTH, BUTTON_HEIGHT = 108, 28
-- Clear space kept on each side of a label too long for that width.
local TEXT_MARGIN = 12
local ROW_DISABLED, ROW_PUSHED, ROW_NORMAL, ROW_GLOW = 0, 1, 2, 3

local function SetArt(self, state, layer, row)
	local texture = self:CreateTexture(nil, layer)
	self["Set" .. state .. "Texture"](self, texture)
	-- Placed after it is handed over, so the button cannot stretch it to its own size.
	texture:ClearAllPoints()
	texture:SetTexture(BUTTON_ART)
	texture:SetTexCoord(0, 1, row / 4, (row + 1) / 4)
	texture:SetSize(self:GetWidth() * 1040 / 900, BUTTON_HEIGHT * 260 / 216)
	texture:SetPoint("CENTER")
	return texture
end

local function ApplyArt(self, label)
	self:SetNormalFontObject("GameFontNormal")
	self:SetHighlightFontObject("GameFontHighlight")
	self:SetDisabledFontObject("GameFontDisable")
	self:SetPushedTextOffset(2, -2)
	self:SetText(label)
	self:SetSize(max(BUTTON_WIDTH, ceil(self:GetTextWidth()) + TEXT_MARGIN * 2), BUTTON_HEIGHT)

	SetArt(self, "Normal", "ARTWORK", ROW_NORMAL)
	SetArt(self, "Pushed", "ARTWORK", ROW_PUSHED)
	SetArt(self, "Disabled", "ARTWORK", ROW_DISABLED)
	local glow = SetArt(self, "Highlight", "HIGHLIGHT", ROW_GLOW)
	glow:SetBlendMode("ADD")
	-- The tooltip keeps the mouse live on a disabled button, which must not glow.
	self:SetScript("OnDisable", function()
		glow:SetAlpha(0)
	end)
	self:SetScript("OnEnable", function()
		glow:SetAlpha(1)
	end)
end

-- In the strip under the title, on the right. Where the merchant shows its filter
-- dropdown there, the button sits to the left of it.
local function PlaceButton()
	local merchant = _G.MerchantFrame
	local filter = merchant.FilterDropdown
	button:ClearAllPoints()
	if filter and filter:IsShown() then
		button:SetPoint("RIGHT", filter, "LEFT", -6, 0)
	else
		button:SetPoint("TOPRIGHT", merchant, "TOPRIGHT", -10, -28)
	end
end

local function BuildButton()
	if button or not _G.MerchantFrame then
		return button
	end
	button = CreateFrame("Button", "KKUI_RestockButton", _G.MerchantFrame)
	ApplyArt(button, L["Restock"])
	button:SetMotionScriptsWhileDisabled(true)
	button:SetScript("OnClick", function()
		Module:Restock()
		if GameTooltip:IsOwned(button) then
			ShowTooltip(button)
		end
	end)
	button:SetScript("OnEnter", ShowTooltip)
	button:SetScript("OnLeave", GameTooltip_Hide)
	button:Hide()
	-- Switching tabs fires no event, so these show and hide it.
	local function Update()
		Module:UpdateRestockButton()
	end
	hooksecurefunc("MerchantFrame_UpdateMerchantInfo", Update)
	hooksecurefunc("MerchantFrame_UpdateBuybackInfo", Update)
	return button
end

function Module:UpdateRestockButton()
	if not button then
		return
	end
	local hasList = #ParseList(K.GetRestockText()) > 0
	local buyback = _G.MerchantFrame.selectedTab == 2
	if not (merchantOpen and hasList and C.Automation.Restock) or buyback then
		button:Hide()
		return
	end
	PlaceButton()
	button:SetEnabled(not buyTicker and #Plan() > 0)
	button:Show()
	if GameTooltip:IsOwned(button) then
		ShowTooltip(button)
	end
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

-- The errors that mean the rest of the queue would fail the same way.
local STOP_ERRORS = {
	ERR_INV_FULL = true,
	ERR_NOT_ENOUGH_MONEY = true,
}

local function OnEvent(_, event, ...)
	-- Bags and gold change all the time away from a merchant, and none of it
	-- matters then.
	if not merchantOpen and event ~= "MERCHANT_SHOW" then
		return
	end
	if event == "MERCHANT_SHOW" then
		merchantOpen = true
		settle = false
		wipe(expected)
		BuildButton()
	elseif event == "MERCHANT_CLOSED" then
		merchantOpen = false
		settle = false
		StopBuying()
		wipe(expected)
	elseif event == "UI_ERROR_MESSAGE" then
		local _, message = ...
		if (buyTicker or GetTime() - lastBuyAt < BUY_ERROR_WINDOW) and Readable(message) then
			-- A unique item you already own. Only that purchase failed, so the rest
			-- of the queue goes on.
			if _G.ERR_ITEM_MAX_COUNT and message == _G.ERR_ITEM_MAX_COUNT then
				settle = true
			end
			for key in pairs(STOP_ERRORS) do
				if _G[key] and message == _G[key] then
					StopBuying()
					settle = true
					break
				end
			end
		end
	elseif event == "BAG_UPDATE_DELAYED" and settle and not buyTicker then
		Settle()
	end
	Module:UpdateRestockButton()
end

function Module:SetupRestock()
	for _, event in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "MERCHANT_UPDATE", "BAG_UPDATE_DELAYED", "PLAYER_MONEY", "UI_ERROR_MESSAGE" }) do
		self:RegisterEvent(event, OnEvent)
	end
	-- Switched on while a merchant is already open.
	if _G.MerchantFrame and _G.MerchantFrame:IsShown() then
		OnEvent(self, "MERCHANT_SHOW")
	end
end

function Module:StopRestock()
	OnEvent(self, "MERCHANT_CLOSED")
end
