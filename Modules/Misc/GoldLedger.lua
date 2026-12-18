--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/GoldLedger.lua
	Purpose:
		What the character button shows: item level, durability, bag space and
		experience, what you earned and spent this session and where, the last
		week day by day, and the gold of every character on the account.

		Where money went is worked out from the window that is open when it
		changes hands (vendor, mail, trainer and so on). Gold put into or taken
		out of a bank is moved, not earned or spent, so it is not counted.

		Saved in KkthnxUIDB.goldTracker beside the characters Bags/Gold.lua keeps:
			days     { ["2026-12-18"] = { earned, spent } }, all characters
			session  { key, start, earned, spent, sources = { [name] = { earned, spent } } }
		The session outlives a reload and starts again at a login.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("GoldLedger")

local _G = _G
local date = date
local floor = math.floor
local format = string.format
local ipairs = ipairs
local max, min = math.max, math.min
local pairs = pairs
local sort = table.sort
local time = time

local C_Container = C_Container
local GetAverageItemLevel = _G.GetAverageItemLevel
local GetInventoryItemDurability = GetInventoryItemDurability
local GetMoney = GetMoney
local GetRepairAllCost = GetRepairAllCost
local GetTime = GetTime
local GetXPExhaustion = GetXPExhaustion
local UnitLevel = UnitLevel
local UnitXP = UnitXP
local UnitXPMax = UnitXPMax

local Panel = K.InfoPanel
local CoinString = K.CoinString

local KEEP_DAYS = 30
local WEEK = 7
local DAY = 86400
local DATE = "%Y-%m-%d"
-- Money can arrive a moment after its window has closed (a trade, a flight).
local GRACE = 2
-- A rate from the first minutes says nothing.
local RATE_AFTER = 300
local MAX_SOURCES = 6
local SOURCE_INDENT = 12
local MAX_CHARACTERS = 8

-- ---------------------------------------------------------------------------
-- Recording
-- ---------------------------------------------------------------------------

local SOURCES = {
	loot = L["Loot"],
	quest = L["Quests"],
	vendor = L["Vendors"],
	repair = L["Repairs"],
	mail = L["Mail"],
	auction = L["Auction House"],
	trainer = L["Training"],
	taxi = L["Flights"],
	trade = L["Trade"],
	other = L["Other"],
}

local windows = {}
do
	local Type = _G.Enum and _G.Enum.PlayerInteractionType or {}
	for key, source in pairs({
		Merchant = "vendor",
		MailInfo = "mail",
		Auctioneer = "auction",
		Trainer = "trainer",
		TaxiNode = "taxi",
		TradePartner = "trade",
		Banker = "bank",
		GuildBanker = "bank",
		CharacterBanker = "bank",
		AccountBanker = "bank",
	}) do
		if Type[key] then
			windows[Type[key]] = source
		end
	end
end

local lastMoney, started
local openSource, closedAt
local questMoney, questAt = 0, 0
local repairCost, repairAt = 0, 0

local function Store()
	local tracker = K.DB and K.DB.goldTracker
	if not tracker then
		if not K.DB then
			return nil
		end
		tracker = { chars = {} }
		K.DB.goldTracker = tracker
	end
	tracker.days = tracker.days or {}
	return tracker
end

local function NewSession()
	return { key = K.GetCharKey(), start = time(), earned = 0, spent = 0, sources = {} }
end

local function Session(tracker)
	if not tracker.session or tracker.session.key ~= K.GetCharKey() then
		tracker.session = NewSession()
	end
	return tracker.session
end

local function Add(record, amount)
	if amount > 0 then
		record.earned = (record.earned or 0) + amount
	else
		record.spent = (record.spent or 0) - amount
	end
end

local function Record(source, amount)
	local tracker = amount ~= 0 and Store()
	if not tracker then
		return
	end
	local today = date(DATE)
	tracker.days[today] = tracker.days[today] or {}
	Add(tracker.days[today], amount)

	local session = Session(tracker)
	Add(session, amount)
	session.sources[source] = session.sources[source] or {}
	Add(session.sources[source], amount)
end

-- Reads lastMoney for what changed and books it.
local function MoneyChanged()
	local now = GetTime()
	local money = GetMoney()
	local change = lastMoney and money - lastMoney or 0
	lastMoney = money
	if change == 0 or not C.MicroInfo.Character then
		return
	end

	local source = openSource
	if closedAt and now - closedAt > GRACE then
		openSource, closedAt, source = nil, nil, nil
	end
	if source == "bank" then
		return
	end

	if change > 0 and questMoney > 0 then
		if now - questAt < GRACE then
			local part = min(change, questMoney)
			Record("quest", part)
			change = change - part
		end
		questMoney = 0
	elseif change < 0 and repairCost > 0 then
		if now - repairAt < GRACE then
			local part = min(-change, repairCost)
			Record("repair", -part)
			change = change + part
		end
		repairCost = 0
	end
	Record(source or (change > 0 and "loot" or "other"), change)
end

-- Quest money can be announced before or after it arrives. Money that came first
-- was booked as loot, so it is moved over.
local lastLoot, lastLootAt = 0, 0
local function QuestTurnedIn(_, _, _, _, reward)
	if not K.IsReadable(reward) or reward <= 0 then
		return
	end
	if lastLoot == reward and GetTime() - lastLootAt < GRACE then
		local tracker = Store()
		local sources = tracker and Session(tracker).sources
		local loot = sources and sources.loot
		if loot and (loot.earned or 0) >= reward then
			loot.earned = loot.earned - reward
			sources.quest = sources.quest or {}
			Add(sources.quest, reward)
		end
		lastLoot = 0
		return
	end
	questMoney, questAt = reward, GetTime()
end

local function OnMoney()
	local before = lastMoney
	local hadQuest = questMoney > 0
	MoneyChanged()
	local gain = before and lastMoney - before or 0
	if gain > 0 and not openSource and not hadQuest then
		lastLoot, lastLootAt = gain, GetTime()
	end
	Module:CaptureGold()
	Module:RefreshPanel()
end

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------

local Character = { width = 300, maxRows = 60 }

local function LowestDurability()
	local lowest
	for slot = _G.INVSLOT_FIRST_EQUIPPED or 1, _G.INVSLOT_LAST_EQUIPPED or 19 do
		local current, maximum = GetInventoryItemDurability(slot)
		if K.IsReadable(current) and K.IsReadable(maximum) and maximum > 0 then
			lowest = min(lowest or 1, current / maximum)
		end
	end
	return lowest
end

-- Bags that hold anything. A quiver or soul bag is no room for loot.
local function BagSpace()
	local free, total = 0, 0
	for bag = _G.BACKPACK_CONTAINER or 0, _G.NUM_BAG_SLOTS or 4 do
		local slots = C_Container.GetContainerNumSlots(bag) or 0
		local open, family = C_Container.GetContainerNumFreeSlots(bag)
		if slots > 0 and family == 0 then
			free, total = free + (open or 0), total + slots
		end
	end
	return free, total
end

local function Net(record)
	return record and (record.earned or 0) - (record.spent or 0) or 0
end

-- A moment in the day `back` days ago. Counted from noon, so the hour a clock
-- change adds or takes cannot skip a day.
local function DayAt(back)
	return time() + (12 - tonumber(date("%H"))) * 3600 - back * DAY
end

-- Both sides of a total, short enough for the line at the foot of the panel.
local function EarnedSpent(record)
	return K.ColorText("positive", "+" .. CoinString(record and record.earned or 0)) .. "  " .. K.ColorText("negative", "-" .. CoinString(record and record.spent or 0))
end

local function SumDays(days, count)
	local total = 0
	for i = 0, count - 1 do
		total = total + Net(days[date(DATE, DayAt(i))])
	end
	return total
end

local function AddCharacter(panel)
	local _, equipped = 0, nil
	if GetAverageItemLevel then
		_, equipped = GetAverageItemLevel()
	end
	if K.IsReadable(equipped) and equipped > 0 then
		panel:Pair(L["Item level"], K.ColorText("highlight", format("%.1f", equipped)))
	end
	local lowest = LowestDurability()
	if lowest then
		panel:Pair(L["Durability"], K.ColorText(lowest <= 0.2 and "negative" or lowest <= 0.5 and "warning" or "text", format("%d%%", floor(lowest * 100 + 1e-9))), nil, L["The most worn item you have on."])
	end
	local free, total = BagSpace()
	if total > 0 then
		panel:Pair(L["Bags"], K.ColorText(free == 0 and "negative" or "text", format(L["%d of %d free"], free, total)))
	end

	local xp, needed = UnitXP("player"), UnitXPMax("player")
	if not K.IsPlayerAtMaxLevel() and K.IsReadable(xp) and K.IsReadable(needed) and needed > 0 then
		local rested = GetXPExhaustion()
		rested = K.IsReadable(rested) and rested or 0
		local text = format("%.1f%%", xp / needed * 100)
		if rested > 0 then
			text = text .. "  " .. K.ColorText("info", format(L["%d%% rested"], floor(rested / needed * 100 + 0.5)))
		end
		panel:Pair(L["Experience"], text)
		panel:Bar(xp, needed, rested, K.Colors.accent)
	end
end

local function ResetSession()
	local tracker = Store()
	if tracker then
		tracker.session = NewSession()
	end
	Module:RefreshPanel()
end

local function AddSession(panel, tracker)
	local session = Session(tracker)
	panel:Section(L["This session"])
	panel:Money(Net(session), true)
	panel:Pair(L["Earned"])
	panel:Money(session.earned)
	panel:Pair(L["Spent"])
	panel:Money(session.spent)
	local elapsed = time() - session.start
	if elapsed >= RATE_AFTER and Net(session) ~= 0 then
		panel:Pair(L["Per hour"])
		panel:Money(Net(session) / elapsed * 3600, true)
	end

	local sources = {}
	for key, record in pairs(session.sources) do
		local net = Net(record)
		if net ~= 0 and SOURCES[key] then
			sources[#sources + 1] = { name = SOURCES[key], net = net, size = max(net, -net), record = record }
		end
	end
	sort(sources, function(a, b)
		if a.size ~= b.size then
			return a.size > b.size
		end
		return a.name < b.name
	end)
	for i = 1, min(#sources, MAX_SOURCES) do
		local source = sources[i]
		local earned, spent = source.record.earned or 0, source.record.spent or 0
		-- Both sides, where one window took and gave.
		local both = earned > 0 and spent > 0 and EarnedSpent(source.record) or nil
		panel:Pair(source.name, nil, nil, both)
		panel:Tag("indent", SOURCE_INDENT)
		panel:Money(source.net, true)
	end
	if session.earned > 0 or session.spent > 0 then
		panel:Pair(K.ColorText("info", L["Start over"]), "", ResetSession, L["Click to count this session from zero."])
	end
end

local function AddWeek(panel, tracker)
	local days = tracker.days
	local chart, any = {}, false
	for i = WEEK - 1, 0, -1 do
		local at = DayAt(i)
		local key = date(DATE, at)
		local record = days[key]
		local net = Net(record)
		any = any or (record ~= nil)
		chart[#chart + 1] = {
			value = net,
			label = date("%d", at),
			today = i == 0,
			detail = key .. "  " .. EarnedSpent(record),
		}
	end
	if not any then
		return
	end
	panel:Section(L["All characters"])
	panel:Pair(L["Today"])
	panel:Money(Net(days[date(DATE)]), true)
	panel:Pair(L["Last 7 days"])
	panel:Money(SumDays(days, WEEK), true)
	panel:Pair(L["Last 30 days"])
	panel:Money(SumDays(days, KEEP_DAYS), true)
	panel:Chart(chart)
end

local function ForgetCharacter(button, line)
	if button ~= "RightButton" then
		return
	end
	local key, name = line.key, line.name
	Panel.Close()
	K.Confirm(format(L["Remove %s from the gold list?"], name), function()
		local tracker = Store()
		if tracker then
			tracker.chars[key] = nil
		end
	end)
end

local function AddCharacters(panel)
	local list, total = Module:GoldList()
	if #list == 0 then
		return
	end
	panel:Section(L["Gold"])
	panel:Money(total)
	local rest = 0
	for i, entry in ipairs(list) do
		if i <= MAX_CHARACTERS then
			panel:Pair(K.ClassColorText(entry.class, entry.name), nil, not entry.online and ForgetCharacter or nil, not entry.online and L["Right-click to remove this character"] or nil)
			panel:Money(entry.gold)
			panel:Tag("icon", { class = entry.class })
			panel:Tag("key", entry.key)
			panel:Tag("name", entry.name)
		else
			rest = rest + entry.gold
		end
	end
	if #list > MAX_CHARACTERS then
		panel:Pair(format(L["%d more"], #list - MAX_CHARACTERS))
		panel:Tag("indent", 20)
		panel:Money(rest)
	end
end

function Character:Build(panel)
	local tracker = Store()
	panel:SetTitle(K.ClassColorText(K.Class, K.PlayerFullName()), format(L["Level %d"], UnitLevel("player")))
	AddCharacter(panel)
	if tracker then
		AddSession(panel, tracker)
		AddWeek(panel, tracker)
		AddCharacters(panel)
	end
end

-- The option handler. A character you turn it on for is listed right away.
function Module:Refresh()
	if C.MicroInfo.Character then
		self:CaptureGold()
	end
end

function Module:RefreshPanel()
	Panel.Refresh(Character)
end

-- The character list lives with the bags, which write it whenever they are on.
function Module:CaptureGold()
	local bags = K:GetModule("Bags", true)
	if bags and bags.CaptureGold then
		bags:CaptureGold()
	end
end

function Module:GoldList()
	local bags = K:GetModule("Bags", true)
	if bags and bags.GoldList then
		return bags:GoldList()
	end
	return {}, 0
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

local function Prune(tracker)
	local oldest = date(DATE, DayAt(KEEP_DAYS))
	for key in pairs(tracker.days) do
		if key < oldest then
			tracker.days[key] = nil
		end
	end
end

function Module:OnEnable()
	self:RegisterEvent("PLAYER_ENTERING_WORLD", function(_, _, isLogin)
		local tracker = Store()
		if not started and tracker then
			started = true
			if isLogin then
				tracker.session = NewSession()
			end
			Prune(tracker)
			lastMoney = GetMoney()
		end
		self:CaptureGold()
	end)
	self:RegisterEvent("PLAYER_MONEY", OnMoney)
	self:RegisterEvent("QUEST_TURNED_IN", QuestTurnedIn)
	self:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, _, kind)
		if windows[kind] then
			openSource, closedAt = windows[kind], nil
		end
	end)
	self:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(_, _, kind)
		if windows[kind] and windows[kind] == openSource then
			closedAt = GetTime()
		end
	end)
	self:RegisterEvent("TRADE_SHOW", function()
		openSource, closedAt = "trade", nil
	end)
	self:RegisterEvent("TRADE_CLOSED", function()
		if openSource == "trade" then
			closedAt = GetTime()
		end
	end)
	-- The flight map has events of its own.
	self:RegisterEvent("TAXIMAP_OPENED", function()
		openSource, closedAt = "taxi", nil
	end)
	self:RegisterEvent("TAXIMAP_CLOSED", function()
		if openSource == "taxi" then
			closedAt = GetTime()
		end
	end)
	-- The bill is read before the server has answered. A guild bank pays its own.
	hooksecurefunc("RepairAllItems", function(guildPays)
		if not guildPays then
			local cost = GetRepairAllCost()
			repairCost, repairAt = K.IsReadable(cost) and cost or 0, GetTime()
		end
	end)

	local button = _G.CharacterMicroButton
	if button then
		Panel.Attach(button, Character, function(self)
			return C.MicroInfo.Character and self:IsEnabled()
		end)
	end
end
