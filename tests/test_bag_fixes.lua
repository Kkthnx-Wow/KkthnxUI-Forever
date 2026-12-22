-- The bag windows on the whole addon, logged in: starred items are never sold or
-- deleted, the buttons exist before a fight starts, the bank and keyring take
-- part in the light refreshes, a search opens folded sections, and the events
-- that change one thing do not lay the whole window out again.
local G = getfenv(0)
local WoWAPI = G.require("wowapi")
local env = sandbox.env

local errors = {}
WoWAPI.install(sandbox, { class = "WARRIOR" })
env.geterrorhandler = function()
	return function(message)
		errors[#errors + 1] = tostring(message)
	end
end

-- ---------------------------------------------------------------------------
-- Fake bags
-- ---------------------------------------------------------------------------

local KEYRING, BANK = -1, 6
local GREY, HAT, CLOTH, KEY, POTION = 1, 2, 3, 4, 5
local items = {
	[GREY] = { name = "Grey Hat", quality = 0, class = 4, loc = "INVTYPE_HEAD", price = 5, bind = 0, stack = 1 },
	[HAT] = { name = "Lucky Fishing Hat", quality = 3, class = 4, loc = "INVTYPE_HEAD", price = 900, bind = 1, stack = 1 },
	[CLOTH] = { name = "Linen Cloth", quality = 1, class = 7, loc = "", price = 13, bind = 0, stack = 20 },
	[KEY] = { name = "Workshop Key", quality = 1, class = 13, loc = "", price = 0, bind = 1, stack = 1 },
	[POTION] = { name = "Minor Potion", quality = 1, class = 0, loc = "", price = 3, bind = 0, stack = 5 },
}
local size = { [0] = 16, [1] = 0, [KEYRING] = 4, [BANK] = 24 }
local bags = { [0] = {}, [1] = {}, [KEYRING] = {}, [BANK] = {} }
local used, dropped, infoCalls = {}, {}, 0
local currency, money, inSet, backpackOff = 5, 100, false, false

local function idOf(item)
	return type(item) == "number" and item or tonumber(tostring(item):match("item:(%d+)"))
end

local function put(bag, slot, id, count)
	local item = items[id]
	bags[bag][slot] = { itemID = id, itemName = item.name, hyperlink = "item:" .. id, iconFileID = id, quality = item.quality, stackCount = count or 1, isBound = item.bind == 1, isLocked = false, hasNoValue = item.price == 0 }
end

local function extend(name, values)
	env[name] = G.setmetatable(values, { __index = env[name] })
end

extend("C_Container", {
	GetContainerNumSlots = function(bag)
		return size[bag] or 0
	end,
	GetContainerItemInfo = function(bag, slot)
		infoCalls = infoCalls + 1
		return bags[bag] and bags[bag][slot]
	end,
	HasContainerItem = function(bag, slot)
		return bags[bag] ~= nil and bags[bag][slot] ~= nil
	end,
	GetContainerNumFreeSlots = function(bag)
		local free = size[bag] or 0
		for _ in pairs(bags[bag] or {}) do
			free = free - 1
		end
		return free, 0
	end,
	GetContainerItemQuestInfo = function()
		return { isQuestItem = false, isActive = false }
	end,
	GetContainerItemEquipmentSetInfo = function()
		return inSet
	end,
	GetContainerItemCooldown = function()
		return 0, 0, 1
	end,
	GetBackpackSellJunkDisabled = function()
		return backpackOff
	end,
	GetBagSlotFlag = function()
		return false
	end,
	UseContainerItem = function(bag, slot)
		used[#used + 1] = bag .. ":" .. slot
	end,
	ContainerIDToInventoryID = function(bag)
		return 30 + bag
	end,
})
extend("C_Item", {
	GetItemInfoInstant = function(item)
		local it = items[idOf(item)]
		if it then
			return idOf(item), "", "", it.loc, 0, it.class, 0
		end
	end,
	GetItemInfo = function(item)
		local it = items[idOf(item)]
		if it then
			return it.name, "item:" .. idOf(item), it.quality, 10, 1, "", "", it.stack, it.loc, 0, it.price, it.class, 0, it.bind
		end
	end,
	GetItemQualityColor = function()
		return 1, 1, 1
	end,
	DoesItemExist = function()
		return true
	end,
	IsItemDataCachedByID = function()
		return true
	end,
	GetCurrentItemLevel = function(location)
		return location.worn and 60 or 10
	end,
})
env.ItemLocation = {
	CreateFromBagAndSlot = function()
		return {}
	end,
	CreateFromEquipmentSlot = function()
		return { worn = true }
	end,
	CreateEmpty = function()
		return { SetBagAndSlot = function() end }
	end,
}
env.C_TransmogCollection = {}
extend("C_ActionBar", {
	ShouldShowKeyring = function()
		return true
	end,
})
extend("C_Bank", {
	FetchPurchasedBankTabIDs = function()
		return { BANK }
	end,
	DoesBankTypeSupportAutoDeposit = function()
		return false
	end,
})
extend("C_CurrencyInfo", {
	GetBackpackCurrencyInfo = function(index)
		if index == 1 then
			return { currencyTypesID = 1, iconFileID = 1, quantity = currency }
		end
	end,
})
env.GetMoney = function()
	return money
end
env.CursorHasItem = function()
	return true
end
env.PutItemInBag = function(slot)
	dropped[#dropped + 1] = "bag " .. slot
	return true
end
env.PutItemInBackpack = function()
	dropped[#dropped + 1] = "backpack"
	return true
end
env.PickupInventoryItem = function(slot)
	dropped[#dropped + 1] = "pickup " .. slot
end

-- Blizzard's merchant page, which shows its own button on every update.
local sellAll = env.CreateFrame("Button", "MerchantSellAllJunkButton", env.UIParent)
env.MerchantFrame = env.MerchantFrame or env.CreateFrame("Frame", "MerchantFrame", env.UIParent)
env.MerchantFrame.selectedTab = 1
env.MerchantFrame.page = 1
env.MerchantFrame_UpdateMerchantInfo = function()
	sellAll:SetShown(true)
end
local sellAllEnabled = true
extend("C_MerchantFrame", {
	IsSellAllJunkEnabled = function()
		return sellAllEnabled
	end,
})
env.GetMerchantNumItems = function()
	return 0
end
env.GetNumAutoQuestPopUps = function()
	return 0
end
-- The item button template reads its bag from the frame it sits in.
local createFrame = env.CreateFrame
env.CreateFrame = function(frameType, ...)
	local frame = createFrame(frameType, ...)
	if frameType == "ItemButton" then
		frame.GetBagID = function(self)
			return self:GetParent():GetID()
		end
	end
	return frame
end

for _, path in ipairs(sandbox.loadList) do
	local chunk = assert(G.loadfile(path))
	setfenv(chunk, env)
	chunk("KkthnxUI", sandbox.ns)
end

local function Drain()
	local left = 3000
	while sandbox.timers and #sandbox.timers > 0 and left > 0 do
		table.remove(sandbox.timers, 1)()
		left = left - 1
	end
end

local function FireOnly(event, ...)
	local frames = {}
	for i, frame in ipairs(sandbox.frames) do
		frames[i] = frame
	end
	for _, frame in ipairs(frames) do
		if frame.__events[event] and frame.__scripts.OnEvent then
			frame.__scripts.OnEvent(frame, event, ...)
		end
	end
end

local function Fire(event, ...)
	FireOnly(event, ...)
	Drain()
end

local function BagsChanged(...)
	for _, bag in ipairs({ ... }) do
		FireOnly("BAG_UPDATE", bag)
	end
	Fire("BAG_UPDATE_DELAYED")
end

-- Logged in through a reload in the middle of a fight.
sandbox.inCombat = true
Fire("ADDON_LOADED", "KkthnxUI", false)
WoWAPI.setLoggedIn(sandbox)
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD", false, true)

local K, C = sandbox.ns[1], sandbox.ns[2]
local Bags = K:GetModule("Bags")
local window = Bags.BagFrame

local layouts = {}
local layout = Bags.LayoutContainer
function Bags:LayoutContainer(f)
	if f and f:IsShown() then
		layouts[f] = (layouts[f] or 0) + 1
	end
	return layout(self, f)
end
local function Layouts(fn)
	layouts = {}
	fn()
	local total = 0
	for _, count in pairs(layouts) do
		total = total + count
	end
	return total
end

-- The button showing a slot in a window, or nil.
local function ButtonFor(f, bag, slot)
	for i = 1, f.poolUsed or 0 do
		local button = f.pool[i]
		if button:GetParent():GetID() == bag and button:GetID() == slot then
			return button
		end
	end
end

-- ---------------------------------------------------------------------------
-- Buttons before the fight
-- ---------------------------------------------------------------------------

sandbox.inCombat = false
Fire("PLAYER_REGEN_ENABLED")
check(window.pool and #window.pool >= 16, "a reload in a fight builds the buttons once it ends")

for slot = 1, 10 do
	put(0, slot, CLOTH, slot)
end
size[1] = 14
for slot = 1, 14 do
	put(1, slot, POTION, 2)
end
BagsChanged(1)
check(#window.pool >= 30, "a bigger bag gets its buttons while the bags are closed")
K:SetConfig({ "Bags", "MergeStacks" }, false)
sandbox.inCombat = true
Bags:OpenBags()
Drain()
check(window.poolUsed == 25, "so bags opened in a fight show every item and the free slot")
Bags:CloseBags()
size[0] = 20
BagsChanged(0)
check(#window.pool == 30, "nothing is built in a fight")
sandbox.inCombat = false
Fire("PLAYER_REGEN_ENABLED")
check(#window.pool == 34, "a bag that grew in it gets its buttons when it ends")
Bags:OpenBags()
Drain()

-- ---------------------------------------------------------------------------
-- Bank and keyring
-- ---------------------------------------------------------------------------

check(Bags.ReagentFrame == nil, "no reagent window in this setup")
put(BANK, 1, CLOTH, 5)
put(KEYRING, 1, KEY)
Fire("BANKFRAME_OPENED")
Bags:OpenKeyring()
Drain()
local bank, keyring = Bags.BankFrame, Bags.KeyringFrame
check(bank:IsShown() and keyring:IsShown(), "bank and keyring are open")
check(ButtonFor(bank, BANK, 1) ~= nil and ButtonFor(keyring, KEYRING, 1) ~= nil, "and show what they hold")

-- Not slot 2, the free slot button already stands for that one.
put(BANK, 5, POTION, 3)
BagsChanged(BANK)
check(ButtonFor(bank, BANK, 5) ~= nil, "an item put in the bank shows up at once")
put(KEYRING, 4, KEY)
BagsChanged(KEYRING)
check(ButtonFor(keyring, KEYRING, 4) ~= nil, "so does a new key")
bags[BANK][1].stackCount = 9
check(Layouts(function()
	BagsChanged(BANK)
end) == 0, "a stack count in the bank still needs no new layout")
check(bank.slotRecords[BANK][1].count == 9, "and is taken over")

local before = bank.Money.Copper.Number:GetText()
money = 987654
Fire("PLAYER_MONEY")
check(bank.Money.Copper.Number:GetText() ~= before, "the bank's money follows")

-- ---------------------------------------------------------------------------
-- Readouts that follow their own event
-- ---------------------------------------------------------------------------

local function Currency()
	return window.currencyPool[1].Text:GetText()
end
check(tostring(Currency()) == "5", "the currency count is shown")
currency = 9
check(Layouts(function()
	Fire("CURRENCY_DISPLAY_UPDATE", 1, 9, 4)
end) == 0, "a currency gain needs no new layout")
check(tostring(Currency()) == "9", "and its count follows")

K:SetConfig({ "Bags", "ShowEquipmentSet" }, true)
Bags:UpdateAll()
check(not ButtonFor(window, 0, 1).KKUI_Set:IsShown(), "no set, no marker")
inSet = true
Fire("EQUIPMENT_SETS_CHANGED")
check(ButtonFor(window, 0, 1).KKUI_Set:IsShown(), "saving a set shows its marker at once")
inSet = false
Fire("EQUIPMENT_SETS_CHANGED")

local merchantRefresh = 0
local updateMerchant = Bags.UpdateMerchantButtons
function Bags:UpdateMerchantButtons()
	merchantRefresh = merchantRefresh + 1
	return updateMerchant(self)
end
Fire("BAG_SLOT_FLAGS_UPDATED", 1)
check(merchantRefresh == 1, "excluding a bag from selling refreshes the sell button")

-- ---------------------------------------------------------------------------
-- Bags per Row
-- ---------------------------------------------------------------------------

K:SetConfig({ "Bags", "BagsPerRow" }, 12)
Bags:UpdateAll()
local narrow = window:GetWidth()
K:SetConfig({ "Bags", "BagsPerRow" }, 20)
Bags:UpdateAll()
check(window:GetWidth() > narrow, "more slots per row widen the bag window without a reload")
check(keyring.perRow == 8, "the keyring keeps its eight")
K:SetConfig({ "Bags", "BagsPerRow" }, 12)

-- ---------------------------------------------------------------------------
-- Dropping on the bag strip
-- ---------------------------------------------------------------------------

local strips = {}
for _, frame in ipairs(sandbox.frames) do
	if frame.__parent == window.BagStrip and frame.bagID then
		strips[frame.bagID] = frame
	end
end
check(strips[0] and strips[1], "the strip has its bags")
dropped = {}
strips[1].__scripts.OnReceiveDrag(strips[1])
check(table.concat(dropped, ",") == "bag 31", "an item dropped on a bag goes into that bag")
dropped = {}
strips[0].__scripts.OnReceiveDrag(strips[0])
check(table.concat(dropped, ",") == "backpack", "and one dropped on the backpack into the backpack")
sandbox.inCombat = true
dropped = {}
strips[1].__scripts.OnReceiveDrag(strips[1])
check(#dropped == 0, "nothing moves in a fight")
sandbox.inCombat = false

-- ---------------------------------------------------------------------------
-- Searching a folded section
-- ---------------------------------------------------------------------------

Bags:UpdateAll()
local section = window.slotRecords[0][1].key
K:SetConfig({ "Bags", "Collapsed", section }, true)
Bags:UpdateAll()
check(ButtonFor(window, 0, 1) == nil, "a folded section shows no items")
local function Type(text)
	window.Search:SetText(text)
	window.Search.__scripts.OnTextChanged(window.Search)
	Drain()
end
Type("linen")
local cloth = ButtonFor(window, 0, 1)
check(cloth ~= nil and cloth:GetAlpha() == 1, "a search opens it and finds its items")
check(#Bags:GetSendMatches("vendor") == 10, "the same ones the button counts")
check(Layouts(function()
	Type("linen c")
end) == 0, "typing on does not lay out again")
local header
for i = 1, window.headerUsed do
	if window.headers[i].catKey == section then
		header = window.headers[i]
	end
end
header.__scripts.OnClick(header, "LeftButton")
check(C.Bags.Collapsed[section] == true, "its header keeps the fold while a search holds it open")
Type("")
check(ButtonFor(window, 0, 1) == nil, "an empty search folds it again")
K:SetConfig({ "Bags", "Collapsed", section }, nil)
Bags:UpdateAll()

-- ---------------------------------------------------------------------------
-- Light work for light events
-- ---------------------------------------------------------------------------

infoCalls = 0
Fire("BAG_UPDATE_COOLDOWN")
check(infoCalls == 0, "a cooldown reads no item tables")

Bags.pendingItems = {}
check(Layouts(function()
	for id = 101, 120 do
		Bags.pendingItems[id] = true
		FireOnly("GET_ITEM_INFO_RECEIVED", id, true)
	end
	check(not K.IsCoalescePending("Bags.Refresh"), "items that arrive are gathered first, not drawn on the next frame")
	Drain()
end) == 3, "twenty items arriving are one layout per open window")

Fire("QUEST_LOG_UPDATE")
check(Layouts(function()
	Fire("UNIT_QUEST_LOG_CHANGED", "player")
end) == 0, "an objective tick needs no new layout")
local applied = 0
local apply = Bags.ApplySearch
function Bags:ApplySearch(...)
	applied = applied + 1
	return apply(self, ...)
end
K:SetConfig({ "Bags", "FadeQuestDone" }, true)
Fire("UNIT_QUEST_LOG_CHANGED", "player")
check(applied == 3, "with fading on it only fades the open windows again")
applied = 0
for _ = 1, 5 do
	FireOnly("UNIT_QUEST_LOG_CHANGED", "player")
end
Drain()
check(applied == 3, "once for several ticks in a frame")
applied = 0
K:SetConfig({ "Bags", "FadeQuestDone" }, false)
Fire("UNIT_QUEST_LOG_CHANGED", "player")
check(applied == 0, "with fading off and no search it does nothing")
Type("linen")
applied = 0
Fire("UNIT_QUEST_LOG_CHANGED", "player")
check(applied >= 1, "a search is asked again")
Type("")

-- ---------------------------------------------------------------------------
-- Starred items
-- ---------------------------------------------------------------------------

Fire("BANKFRAME_CLOSED")
Bags:CloseAll()
bags[0], bags[1] = {}, {}
put(0, 1, GREY)
put(0, 2, HAT)
put(0, 3, GREY)
K:SetConfig({ "Automation", "SellJunk" }, true)
K:SetConfig({ "Automation", "SellOldGear" }, true)
local bulk = 0
env.C_MerchantFrame.SellAllJunkItems = function()
	bulk = bulk + 1
end
local function Visit()
	used, bulk = {}, 0
	Fire("MERCHANT_SHOW")
	K.SellJunkItems(true)
	Drain()
	Fire("MERCHANT_CLOSED")
	return table.concat(used, ",")
end
check(Visit():find("0:2", 1, true) ~= nil, "outgrown gear sells while it has no star")
check(Bags:FindCheapestJunk() ~= nil, "and a grey can be deleted")
-- A grey in an equipment set.
do
	local info, button = env.C_Container.GetContainerItemEquipmentSetInfo, env.MerchantSellAllJunkButton
	env.C_Container.GetContainerItemEquipmentSetInfo = function()
		return true, "Tank"
	end
	check(Visit() == "" and bulk == 0, "a grey in an equipment set is not sold, not even by the game's sell all")
	check(Bags:FindCheapestJunk() == nil, "nor offered for deletion")
	C.Bags.JunkList = { [GREY] = true }
	check(Bags:FindCheapestJunk() ~= nil and K.IsJunkForSale(0, 1, bags[0][1], true), "unless you flagged it as junk yourself")
	C.Bags.JunkList = {}
	env.C_Container.GetContainerItemEquipmentSetInfo = info

	-- One whose look the character has not collected.
	local uncollected = K.IsUncollectedAppearance
	Fire("MERCHANT_SHOW")
	env.MerchantFrame_UpdateMerchantInfo()
	K.UpdateSellAllButton()
	check(button:IsShown(), "the game's sell all shows while it takes only junk")
	K.IsUncollectedAppearance = function()
		return true
	end
	K.UpdateSellAllButton()
	check(not button:IsShown(), "and hides while it would take a look you do not have")
	Fire("MERCHANT_CLOSED")
	K.IsUncollectedAppearance = uncollected
end
C.Bags.Favorites[GREY] = true
C.Bags.Favorites[HAT] = true
C.Bags.JunkList = { [HAT] = true }
check(Visit() == "" and bulk == 0, "no starred item is sold, not even by the game's sell all")
check(Bags:FindCheapestJunk() == nil, "nor offered for deletion")
check(not K.IsJunkForSale(0, 1, bags[0][1], true) and not K.IsJunkForSale(0, 2, bags[0][2], true), "nor counted on the sell button")
-- Without the Favourites section they go to their normal shelf, not to Junk.
local sectionOn = Bags.IsSectionOn
function Bags:IsSectionOn(key)
	return key ~= "Favourites" and sectionOn(self, key)
end
check(Bags:GetCategory(0, 1, bags[0][1]) ~= "Junk" and Bags:GetCategory(0, 2, bags[0][2]) ~= "Junk", "nor put on the Junk shelf")
Bags.IsSectionOn = sectionOn
local function Finds(text, slot)
	local Search = Bags.Search
	return Search.Match(Search.Parse(text), Search.Facts(0, slot, bags[0][slot])) and true or false
end
check(not Finds("junk", 1) and not Finds("junk", 2), "nor found as junk")
C.Bags.Favorites[GREY] = nil
check(Finds("junk", 1), "a grey without a star is")
-- Starred while the seller is already at work.
for slot = 4, 7 do
	put(0, slot, GREY)
end
used = {}
FireOnly("MERCHANT_SHOW")
K.SellJunkItems(true, nil, true)
local guard = 0
while #used == 0 and guard < 50 do
	table.remove(sandbox.timers, 1)()
	guard = guard + 1
end
local sold = #used
C.Bags.Favorites[GREY] = true
Drain()
check(sold > 0 and #used == sold, "a star given during a sale saves the rest")
Fire("MERCHANT_CLOSED")
Bags:OpenBags()
Drain()
check(not ButtonFor(window, 0, 1).JunkIcon or not ButtonFor(window, 0, 1).JunkIcon:IsShown(), "a starred grey carries no junk coin")

-- ---------------------------------------------------------------------------
-- Blizzard's own Sell All Junk button
-- ---------------------------------------------------------------------------

local star = ButtonFor(window, 0, 1)
check(C.Bags.Favorites[GREY] == true, "the greys are starred")
sellAll:Show()
Fire("MERCHANT_SHOW")
check(not sellAll:IsShown(), "the game's button is hidden with a starred grey in the bags")
env.MerchantFrame_UpdateMerchantInfo()
check(not sellAll:IsShown(), "and stays hidden when the merchant page updates")
Bags:ToggleFavorite(star)
check(sellAll:IsShown(), "taking the star off brings it back at once")
Bags:ToggleFavorite(star)
check(not sellAll:IsShown(), "and a new star hides it")
backpackOff = true
Fire("BAG_SLOT_FLAGS_UPDATED", 0)
check(sellAll:IsShown(), "a bag it does not sell from does not count")
backpackOff = false
Fire("BAG_SLOT_FLAGS_UPDATED", 0)
local kept = bags[0]
bags[0] = {}
put(0, 1, HAT)
BagsChanged(0)
check(sellAll:IsShown(), "nor does a starred item that is not grey")
sellAllEnabled = false
env.MerchantFrame_UpdateMerchantInfo()
check(not sellAll:IsShown(), "a button the game leaves out stays out")
sellAllEnabled = true
bags[0] = kept
env.MerchantFrame.selectedTab = 2
sellAll:Hide()
BagsChanged(0)
check(not sellAll:IsShown(), "and the buyback tab is left alone")
env.MerchantFrame.selectedTab = 1
Fire("MERCHANT_CLOSED")

-- ---------------------------------------------------------------------------
-- Looks
-- ---------------------------------------------------------------------------

-- Where a frame sits on the window: its offset from the top left corner.
local function Spot(frame)
	local _, _, _, x, y = frame:GetPoint(1)
	return x, y
end

-- Every section on a screen of that height, in a window of its own.
local function Sections(height, width)
	env.UIParent:SetSize(width or 1920, height)
	Bags:UpdateAll()
	local columns, deepest = {}, 0
	for i = 1, window.headerUsed do
		columns[Spot(window.headers[i])] = true
	end
	for i = 1, window.poolUsed do
		local x, y = Spot(window.pool[i]:GetParent())
		columns[x] = columns[x]
		deepest = math.min(deepest, y - C.Bags.ButtonSize)
	end
	local count = 0
	for _ in pairs(columns) do
		count = count + 1
	end
	return count, deepest
end

bags[0], bags[1] = {}, {}
C.Bags.Favorites[GREY], C.Bags.Favorites[HAT] = nil, nil
C.Bags.JunkList = {}
currency = 5
for slot, id in ipairs({ GREY, HAT, CLOTH, KEY, POTION }) do
	put(0, slot, id)
end
local oldCategory, spread = Bags.GetCategory, { "Junk", "Equipment", "TradeGoods", "Miscellaneous", "Consumable" }
function Bags:GetCategory(_, slot)
	return spread[slot] or "Quest"
end
local tallColumns = Sections(2000)
local tall, narrowWindow = window:GetHeight(), window:GetWidth()
check(tallColumns == 1, "a tall screen keeps the sections in one column")
local shortColumns = Sections(500)
check(shortColumns > 1 and window:GetHeight() <= 500 - 146, "on a low screen they run on in a second one and the window fits")
check(window:GetHeight() < tall and window:GetWidth() > narrowWindow, "lower and wider than before")
local x, seen = nil, {}
for i = 1, window.poolUsed do
	local sx, sy = Spot(window.pool[i]:GetParent())
	local spot = sx .. ":" .. sy
	check(not seen[spot], "no two buttons share a spot")
	seen[spot] = true
	check(sx >= 12 and sx + C.Bags.ButtonSize <= window:GetWidth() - 12, "every button is inside the window")
	check(-sy + C.Bags.ButtonSize + 10 <= window:GetHeight() - 24, "and above the money line")
end
check((Sections(500, 600)) == 1, "a screen too narrow for two columns keeps one")
Bags.GetCategory = oldCategory
local _, lowest = Sections(1080)
check(window.gridHeight == 10 - lowest, "ten below the last row, whatever the spacing")
K:SetConfig({ "Bags", "Spacing" }, 10)
_, lowest = Sections(1080)
check(window.gridHeight == 10 - lowest, "with more spacing too")
K:SetConfig({ "Bags", "Spacing" }, 6)
Bags:UpdateAll()

local withCurrency = window:GetHeight()
K:SetConfig({ "Bags", "ShowCurrencies" }, false)
Bags:UpdateAll()
check(withCurrency - window:GetHeight() == 20, "without currencies the window ends below the money line")
K:SetConfig({ "Bags", "ShowCurrencies" }, true)
Bags:UpdateAll()

local style, pitch = K.GetBorderStyle, nil
local function Pitch()
	Bags:UpdateAll()
	put(0, 6, CLOTH)
	put(0, 7, CLOTH)
	Bags:UpdateAll()
	return math.abs(Spot(ButtonFor(window, 0, 6):GetParent()) - Spot(ButtonFor(window, 0, 7):GetParent()))
end
pitch = Pitch()
K.GetBorderStyle = function()
	return "AzeriteUI"
end
check(pitch == 40 and Pitch() == 42, "AzeriteUI's wider band gets two more between the buttons")
K.GetBorderStyle = style
Bags:UpdateAll()

local marked = ButtonFor(window, 0, 1)
check(marked.KKUI_Pawn:GetWidth() == 16 and marked.KKUI_QuestBang:GetWidth() == 22, "the markers have their size at 34")
K:SetConfig({ "Bags", "ButtonSize" }, 48)
Bags:UpdateAll()
marked = ButtonFor(window, 0, 1)
check(math.abs(marked.KKUI_Pawn:GetWidth() - 16 * 48 / 34) < 0.01, "and grow with the buttons")
K:SetConfig({ "Bags", "ButtonSize" }, 34)
Bags:UpdateAll()
check(math.abs(ButtonFor(window, 0, 1).KKUI_Pawn:GetWidth() - 16) < 0.01, "and back")

-- The item level under a muted border colour.
do
	local gold, quality = C.General.ForeverGold, env.C_Item.GetItemQualityColor
	C.General.ForeverGold = true
	env.C_Item.GetItemQualityColor = function()
		return 0, 0.44, 0.87
	end
	put(0, 6, GREY)
	put(0, 7, HAT)
	Bags:UpdateAll()
	local r, g, b = ButtonFor(window, 0, 6).KKUI_ItemLevel:GetTextColor()
	check(r == 1 and g == 1 and b == 1, "a poor item's level is white and not the border's gold")
	r, g, b = ButtonFor(window, 0, 7).KKUI_ItemLevel:GetTextColor()
	check(r == 0 and g == 0.44 and b == 0.87, "a rare one's has the quality colour")
	C.General.ForeverGold, env.C_Item.GetItemQualityColor = gold, quality
	Bags:UpdateAll()
end

-- The money line is laid out from the window's margin, where the rule ends.
do
	local had, row, breakUp = money, window.Money, env.BreakUpLargeNumbers
	env.BreakUpLargeNumbers = function(value)
		return tostring(value)
	end
	local function Shown(copper)
		money = copper
		Bags:UpdateInfoText(window)
		local text = {}
		for _, kind in ipairs({ "Gold", "Silver", "Copper" }) do
			if row[kind]:IsShown() then
				text[#text + 1] = row[kind].Number:GetText() .. kind
			end
		end
		return table.concat(text, " ")
	end
	local _, _, _, x = row:GetPoint(1)
	local _, _, _, rule = window.Divider:GetPoint(window.Divider:GetNumPoints())
	check(x == rule and x == -12, "it ends where the rule ends")
	check(Shown(31384) == "3Gold 13Silver 84Copper", "all three coins")
	local point, on = row.Copper:GetPoint(1)
	check(point == "RIGHT" and on == row, "the last coin stands on the edge")
	check(select(2, row.Silver:GetPoint(1)) == row.Copper.Number, "the next one left of its number")
	check(Shown(30000) == "3Gold", "coins that are zero are left out")
	point, on = row.Gold:GetPoint(1)
	check(point == "RIGHT" and on == row and row.Gold:GetNumPoints() == 1, "and the last one shown moves to the edge")
	check(Shown(0) == "0Copper", "no money is a copper")
	money, env.BreakUpLargeNumbers = had, breakUp
	Bags:UpdateInfoText(window)
end

-- A sell button with no room beside the search box.
local sell = window.SellButton
window.Search.GetRight = function()
	return 152
end
window.ToolbarEdge.GetLeft = function()
	return 170
end
sell.Text.GetStringWidth = function()
	return 90
end
Bags:FitSearchButton(window, sell, "Sell Junk 5", "5")
local point, anchor, relative = sell:GetPoint(1)
check(sell.above and point == "BOTTOMLEFT" and anchor == window and relative == "TOPLEFT", "stands on top of the window")
window.ToolbarEdge.GetLeft = function()
	return 400
end
Bags:FitSearchButton(window, sell, "Sell Junk 5", "5")
point, anchor = sell:GetPoint(1)
check(not sell.above and point == "LEFT" and anchor == window.Search, "and beside the search box when it fits")

-- A room that fits neither label takes the button out, however short the label.
window.ToolbarEdge.GetLeft = function()
	return 230
end
Bags:FitSearchButton(window, sell, "5", "5")
check(sell.above, "a narrow window always keeps the button above")

-- The room kept for it at the top of the screen goes when the button does.
local topInset
window.SetClampRectInsets = function(_, _, _, top)
	topInset = top
end
sell:Show()
Bags:FitClamp(window)
check(topInset > 0, "a button above keeps room at the screen edge")
Bags:UpdateSellButton(window)
check(not sell:IsShown() and topInset == 0, "and gives it back when it hides")
window.SetClampRectInsets = nil

-- The detached reagent window, above the bags or beside them.
local reagent = env.CreateFrame("Frame", "TestReagent", env.UIParent)
reagent:SetSize(300, 250)
reagent.windowKey = "TestReagent"
Bags.ReagentFrame = reagent
local bagTop = 400
window.GetTop = function()
	return bagTop
end
env.UIParent:SetSize(1920, 768)
Bags:PlaceReagentWindow()
point, anchor, relative = reagent:GetPoint(1)
check(point == "BOTTOMRIGHT" and anchor == window and relative == "TOPRIGHT", "the reagent window stands on the bags")
bagTop = 700
Bags:PlaceReagentWindow()
point, anchor, relative = reagent:GetPoint(1)
check(point == "BOTTOMRIGHT" and anchor == window and relative == "BOTTOMLEFT", "and beside them when the bags are tall")

-- Standing there, it gets the button on its own top edge.
window.GetLeft, window.GetRight = function()
	return 1000
end, function()
	return 1300
end
reagent.GetBottom, reagent.GetTop = function()
	return 706
end, function()
	return 956
end
reagent.GetLeft, reagent.GetRight = window.GetLeft, window.GetRight
Bags:FitSearchButton(window, sell, "5", "5")
point, anchor = sell:GetPoint(1)
check(anchor == reagent, "the sell button does not cover the reagent window")
Bags.ReagentFrame = nil

env.GetLocale = function()
	return "deDE"
end
env.INVTYPE_HEAD = "Kopf"
check(Bags:GearSlotName("Head") == "Kopf", "gear shelves use the game's own words in other languages")
env.GetLocale = function()
	return "enUS"
end
check(Bags:GearSlotName("Ring") == "Ring", "and stay as they were in English")

check(#errors == 0, "no errors: " .. tostring(errors[1]))
