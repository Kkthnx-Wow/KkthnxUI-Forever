-- The remembered items (Bags/Storage.lua): what is saved for a character, that a
-- read that cannot be trusted never replaces a good one, the counts of other
-- characters for the tooltip, the storage window, and moving a whole section.

local env = sandbox.env

local HELM = "|cffa335ee|Hitem:9999:0:::::-37:5:60::|h[Lionheart Helm]|h|r"
local items = {
	[2589] = { name = "Linen Cloth", quality = 1, class = 7, price = 13 },
	[6948] = { name = "Hearthstone", quality = 1, class = 15, price = 0 },
	[7777] = { name = "Broken Tooth", quality = 0, class = 15, price = 7 },
	[9999] = { name = "Lionheart Helm", quality = 4, class = 4, price = 50000, loc = "INVTYPE_HEAD" },
}
local bags = {}
local sizes = { [0] = 16, [6] = 24 }
local function put(bag, slot, id, count, link)
	bags[bag] = bags[bag] or {}
	bags[bag][slot] = { itemID = id, itemName = items[id].name, hyperlink = link or ("item:" .. id .. ":::::::::"), quality = items[id].quality, stackCount = count or 1, isBound = false, isLocked = false, hasNoValue = items[id].price == 0 }
end
local function idOf(info)
	return tonumber(info) or tonumber(tostring(info):match("item:(%d+)"))
end

env.Enum = {
	ItemQuality = { Poor = 0, Common = 1 },
	BagIndex = { ReagentBag = 5, Keyring = -1 },
	BankType = { Character = 0 },
	PlayerInteractionType = { Banker = 8, Merchant = 5, Auctioneer = 21, MailInfo = 17 },
	TooltipDataType = { Item = 0 },
	-- Only the classes this test's items have.
	ItemClass = { Consumable = 0, Container = 1, Weapon = 2, Gem = 3, Armor = 4, Reagent = 5, Projectile = 6, Tradegoods = 7, ItemEnhancement = 8, Recipe = 9, Quiver = 11, Questitem = 12, Key = 13, Miscellaneous = 15, Glyph = 16, Battlepet = 17, Profession = 19, Housing = 20 },
	ItemMiscellaneousSubclass = { CompanionPet = 2, Mount = 5, MountEquipment = 6 },
}
local used, seen, newItems = {}, {}, {}
env.C_Container = {
	GetContainerNumSlots = function(bag)
		return sizes[bag] or 0
	end,
	GetContainerItemInfo = function(bag, slot)
		return bags[bag] and bags[bag][slot]
	end,
	GetContainerNumFreeSlots = function(bag)
		local free = sizes[bag] or 0
		for _ in pairs(bags[bag] or {}) do
			free = free - 1
		end
		return free, 0
	end,
	GetContainerItemQuestInfo = function()
		return { isQuestItem = false }
	end,
	GetContainerItemEquipmentSetInfo = function()
		return false
	end,
	UseContainerItem = function(bag, slot)
		used[#used + 1] = bag .. ":" .. slot
	end,
}
env.C_Item = {
	GetItemInfoInstant = function(info)
		local id = idOf(info)
		local it = items[id]
		return id, "Type", "Sub", it.loc or "", 134400, it.class, 0
	end,
	GetItemInfo = function(info)
		local id = idOf(info)
		local it = items[id]
		return it.name, "item:" .. id, it.quality, 1, 0, "Type", "Sub", 20, it.loc or "", 0, it.price, it.class, 0, 0
	end,
	GetDetailedItemLevelInfo = function()
		return 62
	end,
	GetItemQualityColor = function()
		return 1, 1, 1
	end,
	GetItemCount = function(_, bank)
		return bank and 25 or 5
	end,
}
env.C_NewItems = {
	IsNewItem = function(bag, slot)
		return newItems[bag .. ":" .. slot] == true
	end,
	RemoveNewItem = function(bag, slot)
		newItems[bag .. ":" .. slot] = nil
		seen[#seen + 1] = bag .. ":" .. slot
	end,
}
local bankReadable = false
env.C_Bank = {
	CanViewBank = function()
		return bankReadable
	end,
	FetchPurchasedBankTabIDs = function()
		return { 6 }
	end,
}
local interacting
env.C_PlayerInteractionManager = {
	IsInteractingWithNpcOfType = function(kind)
		return kind == interacting
	end,
}
local fight = false
env.InCombatLockdown = function()
	return fight
end
env.GetMoney = function()
	return 0
end
env.GetRealmName = function()
	return "Azeroth"
end
env.UnitLevel = function()
	return 60
end
env.UnitClass = function()
	return "Warrior", "WARRIOR"
end
env.UnitName = function()
	return "Tester", "Smith"
end
env.UnitGUID = function()
	return "Player-1-AAA"
end
local worn = { [1] = HELM }
env.GetInventoryItemLink = function(_, slot)
	return worn[slot]
end
env.GetInventoryItemID = function(_, slot)
	return worn[slot] and 9999
end
env.ATTACHMENTS_MAX_RECEIVE = 16
local cod = 0
env.GetInboxNumItems = function()
	return 1
end
env.GetInboxHeaderInfo = function()
	return nil, nil, "Sender", "Subject", 0, cod
end
local unloaded = false
env.HasInboxItem = function(_, slot)
	return unloaded and slot == 3 or slot == 2
end
env.GetInboxItem = function(_, slot)
	if slot == 2 then
		return "Linen Cloth", 2589, 134400, 12
	end
end
env.SpellIsTargeting = function()
	return false
end
env.SpellCanTargetItem, env.SpellCanTargetItemID = env.SpellIsTargeting, env.SpellIsTargeting
env.UISpecialFrames = {}
env.UIParent = sandbox.newFrame(sandbox, "Frame", "UIParent")
env.UIParent:SetSize(1365, 768)
env.ITEM_QUALITY0_DESC, env.ITEM_QUALITY1_DESC, env.ITEM_QUALITY4_DESC = "Poor", "Common", "Epic"
env.INVTYPE_HEAD = "Head"
env.SecondsToTime = function(seconds)
	return math.floor(seconds / 3600) .. " h"
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
env.KkthnxUIDB = env.KkthnxUIDB or {}
sandbox:load("Modules/Bags/Core.lua")
sandbox:load("Modules/Bags/Categories.lua")
sandbox:load("Modules/Bags/Groups.lua")
sandbox:load("Modules/Bags/Search.lua")
sandbox:load("Modules/Bags/Storage.lua")
sandbox:load("Modules/Bags/Viewer.lua")
sandbox:load("Modules/Bags/Transfer.lua")
local Bags = sandbox:module("Bags")
local Storage = Bags.Storage
Bags.GetBankBags = function()
	return { 6 }
end
Bags.UpdateSendButton = function() end
Bags:SetupStorage()

local function own()
	local store = env.KkthnxUIDB.itemStorage
	return store and store.chars["Player-1-AAA"] or {}
end

-- ---------------------------------------------------------------------------
-- Saving
-- ---------------------------------------------------------------------------

put(0, 1, 2589, 20)
put(0, 2, 2589, 5)
put(0, 3, 9999, 1, HELM)
fight = true
sandbox:fire("BAG_UPDATE_DELAYED")
sandbox:runTimers()
check(own().bags == nil, "nothing is read in a fight")
fight = false
sandbox:fire("PLAYER_REGEN_ENABLED")
sandbox:runTimers()
check(own().bags == "2589=25 9999:0:::::-37:5:60", "stacks add up and gear keeps its suffix, got " .. tostring(own().bags))
check(own().bagSize == 16 and own().bagFree == 13, "the room in the bags is kept")
check(own().worn == "9999:0:::::-37:5:60", "worn gear is kept")
check(own().name == "Tester Smith" and own().class == "WARRIOR" and own().level == 60, "and who it belongs to")

-- Bags that report no size are not loaded, not empty.
local before = own().bags
sizes[0] = 0
sandbox:fire("BAG_UPDATE_DELAYED")
sandbox:runTimers()
check(own().bags == before, "bags that cannot be read keep what was saved")
sizes[0] = 16

put(6, 1, 2589, 7)
sandbox:fire("BANKFRAME_OPENED")
sandbox:runTimers()
check(own().bank == nil, "a bank the client will not show is not saved")
bankReadable = true
sandbox:fire("BAG_UPDATE_DELAYED")
sandbox:runTimers()
check(own().bank == "2589=7" and own().bankSize == 24 and own().bankFree == 23, "the open bank is saved")
put(6, 2, 7777, 3)
sandbox:fire("BAG_UPDATE_DELAYED")
sandbox:fire("BANKFRAME_CLOSED")
check(own().bank == "2589=7 7777=3", "a last deposit is read as the bank closes")
bankReadable = false
sandbox:runTimers()
check(own().bank == "2589=7 7777=3", "and stays once it is closed")

sandbox:fire("MAIL_SHOW")
cod = 100
sandbox:fire("MAIL_INBOX_UPDATE")
sandbox:runTimers()
check(own().mail == "", "mail you would have to pay for is not yours yet")
cod = 0
sandbox:fire("MAIL_INBOX_UPDATE")
sandbox:runTimers()
check(own().mail == "2589=12", "attachments in the inbox are saved")
unloaded = true
own().mail = "2589=50"
sandbox:fire("MAIL_INBOX_UPDATE")
sandbox:runTimers()
check(own().mail == "2589=50", "an attachment still loading does not shorten the list")
unloaded = false
fight = true
sandbox:fire("MAIL_INBOX_UPDATE")
sandbox:runTimers()
check(own().mail == "2589=50", "the mailbox is not read in a fight")
fight = false
sandbox:fire("PLAYER_REGEN_ENABLED")
sandbox:runTimers()
check(own().mail == "2589=12", "but after it")
env.GetInboxNumItems = function()
	return 0
end
sandbox:fire("MAIL_INBOX_UPDATE")
sandbox:fire("MAIL_CLOSED")
sandbox:runTimers()
check(own().mail == "2589=12", "an inbox gone with its window does not empty the list")

-- ---------------------------------------------------------------------------
-- Other characters
-- ---------------------------------------------------------------------------

local chars = env.KkthnxUIDB.itemStorage.chars
chars["Player-1-BBB"] = { name = "Banker", class = "MAGE", level = 5, realm = "Azeroth", bags = "2589=3 6948", keys = "", bank = "2589=40", worn = "", mail = "2589" }
chars["Player-1-CCC"] = { name = "Alt", class = "ROGUE", level = 9, realm = "Azeroth", bags = "2589" }
chars["Player-2-DDD"] = { name = "Elsewhere", class = "ROGUE", level = 9, realm = "Outland", bags = "2589=99" }

local list, sum = Bags:OtherCounts(2589)
check(#list == 2 and sum == 45, "only this realm counts, and not the character you play")
check(list[1].name == "Banker" and list[1].bank == 40 and list[1].bags == 3 and list[1].mail == 1, "most first, split by place")
check(#(Bags:OtherCounts(6948)) == 0, "the hearthstone is left out")
check(#(Bags:OtherCounts(7777)) == 0, "nobody else holds it")

-- The tooltip.
local post
env.TooltipDataProcessor = {
	AddTooltipPostCall = function(_, fn)
		post = fn
	end,
}
local tooltip = K:NewModule("Tooltip")
tooltip.ReadableData = function(data)
	return data
end
sandbox:load("Modules/Tooltip/ItemCount.lua")
tooltip:SetupItemCount()
local lines
local tt = {
	IsForbidden = function()
		return false
	end,
	AddDoubleLine = function(_, left, right)
		lines[#lines + 1] = tostring(left) .. " / " .. tostring(right)
	end,
	AddLine = function(_, text)
		lines[#lines + 1] = text
	end,
}
C.Bags.Enable = true
lines = {}
post(tt, { id = 2589 })
check(#lines == 4, "your own line, two characters and the total, got " .. #lines)
check(lines[2]:find("Banker", 1, true) and lines[2]:find("44", 1, true), "the banker holds 44, got " .. tostring(lines[2]))
check(lines[3]:find("Bags|r", 1, true) and not lines[3]:find("Bags 1", 1, true), "one place names itself without a second number, got " .. tostring(lines[3]))
check(lines[4]:find("70", 1, true), "25 of yours and 45 of theirs, got " .. tostring(lines[4]))
C.Tooltip.ShowAltItemCount = false
lines = {}
post(tt, { id = 2589 })
check(#lines == 1, "the option leaves just your own line")

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

-- The skins are not what is tested here, and the fake frames lack their parts.
for _, name in ipairs({ "SkinButton", "SkinEditBox", "SkinCloseButton", "StyleButtonStates", "CreateGradientBackground", "CreateBackground", "CreateBorder", "RegisterGamepadFrame", "SetQualityBorder", "FitCountText", "SetFont" }) do
	K[name] = function() end
end
K.MakeWindowDraggable = K.SetFont
K.GUI = { SetupStateButton = function() end, HookStateButton = function() end, PaintStateButton = function() end }
Bags:ToggleViewer()
local window = Bags.Viewer
local function shown()
	local count = 0
	for _, square in ipairs(window.squares) do
		if square:IsShown() then
			count = count + 1
		end
	end
	return count
end
window:GetScript("OnShow")(window)
check(window.key == "Player-1-AAA" and window.place == "bank" and shown() == 2, "it opens on your own bank, got " .. shown())
window.key = "Player-1-BBB"
window.place = "bags"
Bags:RefreshViewer()
check(shown() == 2, "another character's bags")
window.Search:SetText("linen")
Bags:RefreshViewer()
check(window.squares[1].link == "item:2589" and window.squares[1]:GetAlpha() == 1, "a match comes first")
check(window.squares[2]:GetAlpha() < 1, "and the rest is dimmed")
check(window.Tabs[2].Text:GetText():find("(1)", 1, true), "a tab counts what the search finds in it")
window.Search:SetText("")

for _, tab in ipairs(window.Tabs) do
	check((tab.KKUI_Active or false) == (tab.place == window.place), "only the open tab is marked: " .. tab.place)
end

-- More than fits scrolls by whole rows and stops at the end.
local many = {}
for i = 1, 400 do
	many[i] = "9999:" .. i
end
chars["Player-1-BBB"].mail = table.concat(many, " ")
window.place = "mail"
Bags:RefreshViewer()
local top = window.squares[1].link
check(shown() < 400 and window.Thumb:IsShown(), "a full mailbox shows a scroll track")
window:GetScript("OnMouseWheel")(window, -1)
check(window.squares[1].link ~= top and window.offset == 1, "the wheel moves a row")
window:GetScript("OnMouseWheel")(window, -500)
local last = window.offset
window:GetScript("OnMouseWheel")(window, -1)
check(window.offset == last, "and stops at the last one")

Bags:ForgetStored("Player-1-AAA")
check(own().bags ~= nil, "the character you play is not forgotten")
Bags:ForgetStored("Player-1-BBB")
Bags:RefreshViewer()
check(window.key == "Player-1-AAA", "a forgotten character makes room for your own")
check(select(2, Bags:OtherCounts(2589)) == 1, "and no longer counts")

-- ---------------------------------------------------------------------------
-- A whole section
-- ---------------------------------------------------------------------------

Bags.BagFrame = { bags = { 0 } }
Bags.BankFrame = { bags = { 6 } }
interacting = env.Enum.PlayerInteractionType.Banker
Bags.Windows.bank = true
local category = Bags:GetCategory(0, 1, bags[0][1])
local planned, where = Bags:PlanSection(Bags.BagFrame, { [category] = true })
check(where == "bank" and #planned == 2, "both cloth stacks go to the bank, got " .. #planned)
Bags:SendSection(planned, where)
sandbox:runTimers()
check(table.concat(used, " ") == "0:1 0:2", "and only those, got " .. table.concat(used, " "))

used = {}
planned, where = Bags:PlanSection(Bags.BankFrame, { [category] = true })
check(where == "bags" and #planned == 1, "a bank section goes back to the bags")
Bags:SendSection(planned, where)
sandbox:runTimers()
check(table.concat(used, " ") == "6:1", "from its bank slot, got " .. table.concat(used, " "))

-- A bank that closes halfway must not turn the rest into item use.
used = {}
planned, where = Bags:PlanSection(Bags.BagFrame, { [category] = true })
Bags:SendSection(planned, where)
interacting, Bags.Windows.bank = nil, false
sandbox:runTimers()
check(#used == 1, "the rest stays put once the bank is closed, got " .. #used)
check(#(Bags:PlanSection(Bags.BagFrame, { [category] = true })) == 0, "nothing to do with no window open")

interacting, Bags.Windows.merchant = env.Enum.PlayerInteractionType.Merchant, true
C.Bags.Favorites[9999] = true
check(#(Bags:PlanSection(Bags.BagFrame, { Equipment = true, Favourites = true })) == 0, "a favourite is never sold with its section")
C.Bags.Favorites[9999] = nil
local value
planned, where, value = Bags:PlanSection(Bags.BagFrame, { Equipment = true })
check(where == "vendor" and #planned == 1 and value == 50000, "gear sells, with its value")
used = {}
C.Bags.Favorites[9999] = true
Bags:SendSection(planned, where)
sandbox:runTimers()
check(#used == 0, "a piece starred after the plan stays")
C.Bags.Favorites[9999] = nil
env.ItemLocation = {
	CreateEmpty = function()
		return { SetBagAndSlot = function() end }
	end,
}
env.C_Item.CanBeRefunded = function()
	return true
end
Bags:SendSection(planned, where)
sandbox:runTimers()
check(#used == 0, "and so does one that can be refunded")
env.C_Item.CanBeRefunded = nil
check(#(Bags:PlanSection(Bags.BankFrame, { [category] = true })) == 0, "the bank window sells nothing")

newItems["0:3"] = true
Bags.UpdateAll = function() end
Bags:MarkNewSeen()
check(#seen == 1 and seen[1] == "0:3", "only new items lose their mark")
