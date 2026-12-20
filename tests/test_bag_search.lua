-- The bag search language (Search.lua), the quest-done rules (QuestDone.lua),
-- partial stack planning (Stack.lua) and the send rules (Transfer.lua).

local env = sandbox.env

-- A tiny fake bag: bag -> slot -> container info, plus item data by id.
local bags = { [0] = {}, [1] = {} }
local items = {}
local questInfo = {}
local newItems = {}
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
items[2592] = { name = "Wool Cloth", quality = 1, type = "Trade Goods", sub = "Cloth", class = 7, loc = "", req = 0, bind = 0, stack = 20, price = 33 }
items[6256] = { name = "Fishing Pole", quality = 1, type = "Weapon", sub = "Fishing Poles", class = 2, loc = "INVTYPE_2HWEAPON", req = 0, bind = 0, stack = 1, price = 4, ilvl = 1 }
items[9999] = { name = "Lionheart Helm", quality = 4, type = "Armor", sub = "Plate", class = 4, loc = "INVTYPE_HEAD", req = 50, bind = 2, stack = 1, price = 50000, ilvl = 62 }
items[1111] = { name = "Blue Ring of Doom", quality = 3, type = "Armor", sub = "Miscellaneous", class = 4, loc = "INVTYPE_FINGER", req = 35, bind = 1, stack = 1, price = 900, ilvl = 40 }
items[4444] = { name = "Gnoll Paw", quality = 1, type = "Quest", sub = "Quest", class = 12, loc = "", req = 0, bind = 4, stack = 10, price = 0 }
items[5555] = { name = "Kobold Candle", quality = 1, type = "Quest", sub = "Quest", class = 12, loc = "", req = 0, bind = 4, stack = 10, price = 0 }
items[6666] = { name = "A Mysterious Letter", quality = 1, type = "Quest", sub = "Quest", class = 12, loc = "", req = 0, bind = 4, stack = 1, price = 0 }
items[7777] = { name = "Broken Tooth", quality = 0, type = "Miscellaneous", sub = "Junk", class = 15, loc = "", req = 0, bind = 0, stack = 5, price = 7 }

env.ITEM_QUALITY0_DESC = "Poor"
env.ITEM_QUALITY1_DESC = "Common"
env.ITEM_QUALITY2_DESC = "Uncommon"
env.ITEM_QUALITY3_DESC = "Rare"
env.ITEM_QUALITY4_DESC = "Epic"
env.INVTYPE_HEAD = "Head"
env.INVTYPE_FINGER = "Finger"
env.INVTYPE_2HWEAPON = "Two-Hand"
env.Enum = { ItemQuality = { Poor = 0 }, BagIndex = { ReagentBag = 5, Keyring = -1 }, BankType = { Character = 0 } }

local function idOf(itemInfo)
	if type(itemInfo) == "number" then
		return itemInfo
	end
	return tonumber(tostring(itemInfo):match("item:(%d+)"))
end

env.C_Container = {
	GetContainerNumSlots = function(bag)
		return bags[bag] and 8 or 0
	end,
	GetContainerItemInfo = function(bag, slot)
		return bags[bag] and bags[bag][slot]
	end,
	GetContainerNumFreeSlots = function(bag)
		local free = 0
		for slot = 1, 8 do
			if not (bags[bag] and bags[bag][slot]) then
				free = free + 1
			end
		end
		return free, 0
	end,
	GetContainerItemQuestInfo = function(bag, slot)
		return questInfo[bag .. ":" .. slot] or { isQuestItem = false, isActive = false }
	end,
	GetContainerItemEquipmentSetInfo = function(bag, slot)
		local list = sets[bag .. ":" .. slot]
		return list ~= nil, list or ""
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
		local id = idOf(itemInfo)
		local it = items[id]
		if not it then
			return nil
		end
		return it.name, "item:" .. id, it.quality, it.ilvl or 1, it.req, it.type, it.sub, it.stack, it.loc, 0, it.price, it.class, 0, it.bind
	end,
	GetDetailedItemLevelInfo = function(itemInfo)
		local it = items[idOf(itemInfo)]
		return it and it.ilvl
	end,
	GetItemMaxStackSizeByID = function(itemInfo)
		local it = items[idOf(itemInfo)]
		return it and it.stack
	end,
}
env.C_NewItems = {
	IsNewItem = function(bag, slot)
		return newItems[bag .. ":" .. slot] == true
	end,
}

local completedQuests = { [101] = true }
local questLog = {
	{ questID = 1, isHeader = false, objectives = { { text = "Gnoll Paw: 3/8" } }, owned = {} },
	{ questID = 2, isHeader = false, objectives = { { text = "Speak to Marshal Dughan" } }, owned = { 6666 } },
}
local selectedQuest, abandonQuest = 2, 0
env.C_QuestLog = {
	GetNumQuestLogEntries = function()
		return #questLog, #questLog
	end,
	GetInfo = function(i)
		return questLog[i]
	end,
	GetQuestObjectives = function(id)
		for _, q in ipairs(questLog) do
			if q.questID == id then
				return q.objectives
			end
		end
		return {}
	end,
	IsQuestFlaggedCompleted = function(id)
		return completedQuests[id] == true
	end,
	GetSelectedQuest = function()
		return selectedQuest
	end,
	SetSelectedQuest = function(id)
		selectedQuest = id
	end,
	SetAbandonQuest = function()
		abandonQuest = selectedQuest
	end,
	GetAbandonQuest = function()
		return abandonQuest
	end,
	GetAbandonQuestItems = function()
		for _, q in ipairs(questLog) do
			if q.questID == abandonQuest then
				return q.owned
			end
		end
		return {}
	end,
}
env.StaticPopup_Visible = function()
	return nil
end
env.InCombatLockdown = function()
	return false
end
env.GetCursorInfo = function()
	return nil
end
local now = 100
env.GetTime = function()
	return now
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Bags = C.Bags or {}
C.Bags.JunkList = C.Bags.JunkList or {}
C.Bags.Favorites = C.Bags.Favorites or {}
C.Bags.FadeQuestDone = true
C.Bags.StackOnOpen = false

sandbox:load("Modules/Bags/Core.lua")
local Bags = sandbox:module("Bags")
check(Bags ~= nil, "the bags module exists")
sandbox:load("Modules/Bags/Search.lua")
sandbox:load("Modules/Bags/QuestDone.lua")
sandbox:load("Modules/Bags/Stack.lua")
sandbox:load("Modules/Bags/Transfer.lua")
local Search, QuestDone, Stack, Transfer = Bags.Search, Bags.QuestDone, Bags.Stack, Bags.Transfer
check(Search and QuestDone and Stack and Transfer, "the four parts attach to the module")

-- ---------------------------------------------------------------------------
-- Parse
-- ---------------------------------------------------------------------------

check(Search.Parse("") == nil, "empty search is no filter")
check(Search.Parse("   ") == nil, "blank search is no filter")
check(Search.Parse(nil) == nil, "nil search is no filter")
check(Search.Parse(" & | ; ") == nil, "operators alone are no filter")
check(Search.Parse("!") == nil, "a lone ! while typing is no filter")
check(Search.Parse("ilvl>") == nil, "a comparison still being typed is no filter")

local q = Search.Parse("Linen Cloth")
check(#q == 1 and #q[1] == 1 and q[1][1].kind == "text" and q[1][1].word == "linen cloth", "plain text is one lower case text term, spaces kept inside")

q = Search.Parse("a & b | c")
check(#q == 2 and #q[1] == 2 and #q[2] == 1, "& binds tighter than |")
q = Search.Parse("a;b")
check(#q == 2, "; works as |")
q = Search.Parse("ilvl >= 50")
check(q[1][1].kind == "cmp" and q[1][1].field == "ilvl" and q[1][1].op == ">=" and q[1][1].value == 50, "ilvl >= 50 with spaces parses")
q = Search.Parse("lvl<40")
check(q[1][1].field == "lvl" and q[1][1].op == "<" and q[1][1].value == 40, "lvl<40 parses")
q = Search.Parse("q>=rare")
check(q[1][1].field == "quality" and q[1][1].value == 3, "q>=rare reads the quality word")
q = Search.Parse("quality=epic")
check(q[1][1].op == "=" and q[1][1].value == 4, "quality=epic")
q = Search.Parse("count!=5")
check(q[1][1].op == "~=" and q[1][1].value == 5, "!= is not equal")
q = Search.Parse("!!junk")
check(q[1][1].negate == false, "!! cancels out")
q = Search.Parse("!junk")
check(q[1][1].negate == true and q[1][1].word == "junk", "! negates")
q = Search.Parse("fav")
check(q[1][1].keyword == "favourite", "fav is the favourite keyword")
q = Search.Parse("foo<bar")
check(q[1][1].kind == "text", "an unknown field stays text")
q = Search.Parse("q>shiny")
check(q == nil, "an unknown quality word drops the term")
q = Search.Parse("linen &")
check(#q == 1 and #q[1] == 1, "a dangling & is ignored while typing")

-- ---------------------------------------------------------------------------
-- Match on hand made facts
-- ---------------------------------------------------------------------------

local helm = { text = "lionheart helm armor plate epic boe", flags = { epic = true, boe = true, head = true, gear = true }, ilvl = 62, lvl = 50, quality = 4, count = 1 }
local cloth = { text = "linen cloth trade goods cloth common", flags = { common = true }, lvl = 0, quality = 1, count = 15 }
local function M(text, facts)
	return Search.Match(Search.Parse(text), facts)
end

check(M("helm", helm) and not M("helm", cloth), "substring of the name")
check(M("lionheart helm", helm), "a phrase with a space still matches as before")
check(M("plate", helm), "substring of the subtype")
check(M("head", helm) and not M("head", cloth), "slot keyword")
check(M("ilvl>=50", helm) and not M("ilvl>=50", cloth), "ilvl compare, no level never matches")
check(M("ilvl<50", helm) == false, "ilvl< on high gear")
check(M("!ilvl>=50", cloth), "negated compare matches an item without a level")
check(M("lvl<40", cloth) and not M("lvl<40", helm), "required level compare")
check(M("q>=rare", helm) and not M("q>=rare", cloth), "quality compare")
check(M("cloth & count>10", cloth) and not M("cloth & count>20", cloth), "and of text and compare")
check(M("helm | linen", helm) and M("helm | linen", cloth), "or")
check(M("helm & linen", helm) == false, "and needs both")
check(M("epic & boe | linen", helm) and M("epic & boe | linen", cloth), "precedence (a & b) | c")
check(M("!helm", cloth) and not M("!helm", helm), "negated text")
check(Search.Match(nil, helm) == true, "no query matches everything")
check(Search.Match(Search.Parse("x"), nil) == false, "no facts never match a query")
check(M("pvp", { text = "", flags = {}, sets = "pvp gear, fishing" }), "equipment set names match as text")

-- ---------------------------------------------------------------------------
-- Facts read from the fake bag
-- ---------------------------------------------------------------------------

put(0, 1, 2589, 15)
put(0, 2, 9999, 1)
put(0, 3, 1111, 1, { isBound = true })
put(0, 4, 4444, 3)
put(0, 5, 5555, 2)
put(0, 6, 6666, 1)
put(0, 7, 7777, 4)
put(1, 1, 2589, 7)
put(1, 2, 6256, 1)
questInfo["0:4"] = { isQuestItem = true, isActive = false }
questInfo["0:5"] = { isQuestItem = true, isActive = false }
questInfo["0:6"] = { isQuestItem = true, isActive = false }
newItems["1:2"] = true
sets["1:2"] = "Fishing"

local function S(text, bag, slot)
	return Search.SlotMatches(Search.Parse(text), bag, slot)
end

check(S("linen", 0, 1) and S("LINEN", 1, 1), "plain search is case blind")
check(S("trade goods", 0, 1), "item type still in the text")
check(S("epic", 0, 2) and not S("epic", 0, 1), "quality keyword")
check(S("boe", 0, 2) and not S("boe", 0, 3), "boe on unbound bind-on-equip")
check(S("bop", 0, 3) and S("bound", 0, 3) and S("soulbound", 0, 3), "bop and bound")
check(S("ring", 0, 3) and S("finger", 0, 3), "slot keywords, English and the client's own")
check(S("2h", 1, 2) and S("two-hand", 1, 2), "two-hand slot words")
check(S("ilvl>=50", 0, 2) and not S("ilvl>=50", 0, 3), "ilvl from the item")
check(not S("ilvl>0", 0, 1), "no item level on trade goods")
check(S("lvl>=50", 0, 2) and S("lvl<40", 0, 3), "required level from the item")
check(S("quest", 0, 4) and not S("quest", 0, 1), "quest keyword")
check(S("junk", 0, 7) and S("poor", 0, 7) and not S("junk", 0, 1), "junk keyword on greys")
C.Bags.JunkList[2592] = true
put(1, 3, 2592, 2)
check(S("junk", 1, 3), "junk keyword on a flagged item")
check(S("new", 1, 2) and not S("new", 0, 1), "new keyword")
check(S("set", 1, 2) and S("fishing", 1, 2), "set keyword and set name")
C.Bags.Favorites[9999] = true
check(S("favourite", 0, 2) and S("favorite", 0, 2), "favourite keyword, both spellings")
check(not S("linen", 0, 8), "an empty slot never matches a search")
check(S("gear & !q>=rare", 1, 2) and not S("gear & !q>=rare", 0, 2), "a real combined query")

-- ---------------------------------------------------------------------------
-- Quest items no longer needed
-- ---------------------------------------------------------------------------

local log = { owned = { [6666] = true }, lines = { "Gnoll Paw: 3/8" }, known = true }
local function done(id)
	return completedQuests[id] == true
end
check(QuestDone.Classify({ itemID = 4444, name = "Gnoll Paw", bindType = 4 }, log, done) == false, "an item an objective names is needed")
check(QuestDone.Classify({ itemID = 6666, name = "A Mysterious Letter", bindType = 4 }, log, done) == false, "an item a quest owns is needed")
check(QuestDone.Classify({ itemID = 5555, name = "Kobold Candle", bindType = 4 }, log, done) == true, "a quest item nothing asks for is done")
check(QuestDone.Classify({ itemID = 5555, name = "Kobold Candle", bindType = 4 }, { owned = {}, lines = {}, known = false }, done) == false, "nothing is done before the log is read")
check(QuestDone.Classify({ itemID = 7777, name = "Scourgestone", bindType = 0 }, log, done) == false, "a turn-in item without the quest binding is never done")
check(QuestDone.Classify({ itemID = 8888, name = "Note", quest = { questID = 101, isActive = false } }, log, done) == true, "a starter whose quest is turned in is done")
check(QuestDone.Classify({ itemID = 8888, name = "Note", quest = { questID = 102, isActive = false } }, log, done) == false, "a starter not yet done is needed")
check(QuestDone.Classify({ itemID = 8888, name = "Note", quest = { questID = 101, isActive = true } }, log, done) == false, "a starter in the log is needed")
check(QuestDone.Classify({ itemID = 5555, bindType = 4 }, log, done) == false, "no name yet reads as needed")
check(QuestDone.Classify(nil, log, done) == false, "no item is not done")

-- From the fake log through the module, after the log has arrived.
-- The fake bag window is no real container, so a relayout does nothing here.
Bags.UpdateAll = function() end
local bagShown = false
local bagHooks = {}
Bags.BagFrame = {
	IsShown = function()
		return bagShown
	end,
	HookScript = function(_, script, fn)
		bagHooks[script] = fn
	end,
}
local selectCalls = 0
local realSelect = env.C_QuestLog.SetSelectedQuest
env.C_QuestLog.SetSelectedQuest = function(id)
	selectCalls = selectCalls + 1
	realSelect(id)
end
selectedQuest = 2
abandonQuest = 1
check(Bags:IsQuestItemDone(0, 5, bags[0][5]) == false, "before the first quest log update nothing is done")
Bags:SetupQuestDone()
sandbox:fire("QUEST_LOG_UPDATE")
check(Bags:IsQuestItemDone(0, 5, bags[0][5]) == false, "with the bags closed the selection sweep does not run, so nothing reads as done")
check(selectCalls == 0, "no quest is selected while the bags are closed")
env.InCombatLockdown = function()
	return true
end
bagShown = true
check(Bags:IsQuestItemDone(0, 5, bags[0][5]) == false, "in combat the sweep waits and the owned list is not trusted")
check(selectCalls == 0, "no quest is selected in combat")
env.InCombatLockdown = function()
	return false
end
-- The game's abandon prompt is up: wait, and keep what it would abandon.
env.StaticPopup_Visible = function(which)
	return which == "ABANDON_QUEST"
end
check(Bags:IsQuestItemDone(0, 5, bags[0][5]) == false and selectCalls == 0 and abandonQuest == 1, "the abandon prompt holds the sweep back")
env.StaticPopup_Visible = function()
	return nil
end
check(Bags:IsQuestItemDone(0, 5, bags[0][5]) == true, "Kobold Candle no quest needs is done")
check(abandonQuest == 1, "the pending abandon target is put back")
-- An objective tick only re-reads the lines, without moving the selection again.
selectCalls = 0
questLog[1].objectives = { { text = "Gnoll Paw: 4/8" }, { text = "Kobold Candle: 0/5" } }
sandbox:fire("UNIT_QUEST_LOG_CHANGED", "player")
check(Bags:IsQuestItemDone(0, 5, bags[0][5]) == false and selectCalls == 0, "an objective tick reads the lines only")
questLog[1].objectives = { { text = "Gnoll Paw: 3/8" } }
sandbox:fire("UNIT_QUEST_LOG_CHANGED", "player")
-- A sweep that errors still restores the selection and the abandon target.
local errors = {}
env.geterrorhandler = function()
	return function(err)
		errors[#errors + 1] = err
	end
end
local realItems = env.C_QuestLog.GetAbandonQuestItems
env.C_QuestLog.GetAbandonQuestItems = function()
	error("boom")
end
sandbox:fire("QUEST_ACCEPTED")
selectedQuest, abandonQuest = 2, 1
check(Bags:IsQuestItemDone(0, 5, bags[0][5]) == false, "a failed sweep leaves the owned list untrusted")
check(selectedQuest == 2 and abandonQuest == 1, "a failed sweep still restores the selection and abandon target")
check(#errors == 1 and tostring(errors[1]):find("boom", 1, true), "the error is passed to the error handler")
env.C_QuestLog.GetAbandonQuestItems = realItems
check(Bags:IsQuestItemDone(0, 5, bags[0][5]) == true, "the next pass sweeps again")
-- The tracker's usable quest item counts as owned without the sweep.
items[5556] = { name = "Kobold Torch", quality = 1, type = "Quest", sub = "Quest", class = 12, loc = "", req = 0, bind = 4, stack = 1, price = 0 }
env.GetQuestLogSpecialItemInfo = function(index)
	return index == 1 and "|Hitem:5556::|h[Kobold Torch]|h" or nil
end
sandbox:fire("UNIT_QUEST_LOG_CHANGED", "player")
local torch = put(0, 8, 5556, 1)
check(Bags:IsQuestItemDone(0, 8, torch) == false, "a quest's tracker item is needed")
bags[0][8] = nil
check(Bags:IsQuestItemDone(0, 4, bags[0][4]) == false, "Gnoll Paw an objective names is needed")
check(Bags:IsQuestItemDone(0, 6, bags[0][6]) == false, "the letter quest 2 owns is needed")
check(selectedQuest == 2, "the quest the player had selected is put back")
check(S("done", 0, 5) and not S("done", 0, 4) and not S("done", 0, 1), "the search word done finds them")
questInfo["1:4"] = { isQuestItem = false, questID = 101, isActive = false }
items[8888] = { name = "Old Note", quality = 1, type = "Quest", sub = "Quest", class = 12, loc = "", req = 0, bind = 0, stack = 1, price = 0 }
put(1, 4, 8888, 1)
check(S("done", 1, 4), "a starter for a quest already done is done")

-- The fade: only with no search, and only on done items.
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
local frame = { pool = { fakeButton(0, 5), fakeButton(0, 1), fakeButton(0, 4) }, poolUsed = 3 }
Bags:ApplySearch(frame, "")
check(frame.pool[1].alpha == 0.5 and frame.pool[2].alpha == 1 and frame.pool[3].alpha == 1, "done quest items fade with an empty search")
Bags:ApplySearch(frame, "linen")
check(frame.pool[1].alpha == 0.25 and frame.pool[2].alpha == 1, "a search dims what it does not pick out")
Bags:ApplySearch(frame, "done")
check(frame.pool[1].alpha == 1 and frame.pool[3].alpha == 0.25, "searching done shows them at full")
C.Bags.FadeQuestDone = false
Bags:ApplySearch(frame, "")
check(frame.pool[1].alpha == 1, "the fade follows its setting")

-- ---------------------------------------------------------------------------
-- Stack planning
-- ---------------------------------------------------------------------------

local function e(bag, slot, key, count, max, locked)
	return { bag = bag, slot = slot, key = key, count = count, max = max or 20, locked = locked }
end
local moves = Stack.PlanRound({ e(0, 1, "a", 15), e(1, 1, "a", 7) })
check(#moves == 1 and moves[1].from.slot == 1 and moves[1].from.bag == 1 and moves[1].to.bag == 0 and moves[1].amount == 5, "the later stack tops up the earlier one")
moves = Stack.PlanRound({ e(0, 1, "a", 5), e(0, 2, "a", 5), e(0, 3, "a", 5), e(0, 4, "a", 5) })
check(#moves == 2 and moves[1].from.slot == 4 and moves[1].to.slot == 1 and moves[2].from.slot == 3 and moves[2].to.slot == 2, "pairs outside in, each slot once a round")
moves = Stack.PlanRound({ e(0, 1, "a", 5), e(0, 2, "b", 5) })
check(#moves == 0, "different items never merge")
moves = Stack.PlanRound({ e(0, 1, "a", 5), e(0, 2, "a", 5, 20, true) })
check(#moves == 0, "a locked slot waits")
moves = Stack.PlanRound({ e(0, 1, "a", 20), e(0, 2, "a", 5) })
check(#moves == 0, "a full stack is not a target")
moves = Stack.PlanRound({ e(0, 1, "a", 1, 1), e(0, 2, "a", 1, 1) })
check(#moves == 0, "unstackable items are left alone")
local many = {}
for i = 1, 20 do
	many[i] = e(0, i, "k" .. math.floor((i - 1) / 2), 3)
end
check(#Stack.PlanRound(many, 4) == 4, "a round is capped")
check(Stack.HasWork({ e(0, 1, "a", 5), e(0, 2, "a", 5) }) and not Stack.HasWork({ e(0, 1, "a", 5) }), "HasWork")

local read = Bags:ReadStackSlots({ 0, 1 })
local linen = 0
for _, entry in ipairs(read) do
	if entry.key == "item:2589" then
		linen = linen + 1
	end
end
check(linen == 2, "both partial Linen Cloth stacks are read")

-- The guards.
check(Bags:StackBlocked() == nil, "nothing blocks a merge in the open")
Bags.Windows.trade = true
check(Bags:StackBlocked() == "window", "a trade blocks a merge")
Bags.Windows.trade = false
Bags.sortingUntil = now + 2
check(Bags:StackBlocked() == "sort", "a settling sort blocks a merge")
Bags.sortingUntil = 0
env.InCombatLockdown = function()
	return true
end
check(Bags:StackBlocked() == "combat", "combat blocks a merge")
env.InCombatLockdown = function()
	return false
end

-- A run moves the later stack onto the first with two pickups.
local pickups = {}
env.C_Container.PickupContainerItem = function(bag, slot)
	pickups[#pickups + 1] = bag .. ":" .. slot
end
Bags:MergeStacks({ 0, 1 })
check(#pickups == 2 and pickups[1] == "1:1" and pickups[2] == "0:1", "a merge picks up the later stack and drops it on the first")
-- The bag changes before the next round: the run stops without a move.
bags[1][1] = nil
bags[0][1].stackCount = 20
pickups = {}
sandbox:runTimers()
check(#pickups == 0 and not Bags:IsStacking(), "a settled bag ends the run")

-- ---------------------------------------------------------------------------
-- Send rules
-- ---------------------------------------------------------------------------

check(Transfer.Eligible("trade", { isBound = false }) and not Transfer.Eligible("trade", { isBound = true }), "bound items never go to trade")
check(not Transfer.Eligible("mail", { isQuest = true }), "quest items never go to the mail")
check(Transfer.Eligible("vendor", { price = 10 }) and not Transfer.Eligible("vendor", { price = 0 }), "only items with a price sell")
check(not Transfer.Eligible("vendor", { price = 10, isQuest = true }), "quest items are never sold")
check(not Transfer.Eligible("vendor", { price = 10, refundable = true }), "refundable purchases are never sold")
check(not Transfer.Eligible("vendor", { price = 10, hasNoValue = true }), "no-value items are never sold")
check(Transfer.Eligible("bank", { isBound = true, isQuest = true }), "anything goes to the bank")
check(not Transfer.Eligible("bank", { isLocked = true }), "a locked item waits")
check(not Transfer.Eligible(nil, {}), "nothing open, nothing goes")
check(#Transfer.Fit({ 1, 2, 3, 4 }, 2) == 2 and #Transfer.Fit({ 1, 2 }, nil) == 2 and #Transfer.Fit({ 1 }, -1) == 0, "Fit cuts to the room left")

-- Where things go, and what a click moves.
local shownFrames = { TradeFrame = true, MerchantFrame = true, BankFrame = true, MailFrame = true, SendMailFrame = true }
for name in pairs(shownFrames) do
	env[name] = {
		IsShown = function()
			return shownFrames[name]
		end,
	}
end
env.Enum.PlayerInteractionType = { TradePartner = 1, Merchant = 5, Banker = 8, MailInfo = 17, Auctioneer = 21 }
local interacting = { [5] = true, [8] = true, [17] = true }
env.C_PlayerInteractionManager = {
	IsInteractingWithNpcOfType = function(kind)
		return interacting[kind] == true
	end,
}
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
env.GetTradePlayerItemLink = function(i)
	return i == 1 and "item:1" or nil
end
Bags.Windows.trade = true
local where, room = Bags:SendTarget()
check(where == "trade" and room == 5, "a trade with one slot used has room for five")
Bags.Windows.trade = false
Bags.Windows.auction = true
Bags.Windows.bank = true
check(Bags:SendTarget() == nil, "the auction house wins, nothing is sent")
Bags.Windows.auction = false
Bags.Windows.bank = false
Bags.Windows.merchant = true
env.MerchantFrame.selectedTab = 2
check(Bags:SendTarget() == nil, "nothing sells from the buyback tab")
env.MerchantFrame.selectedTab = 1
where, room = Bags:SendTarget()
check(where == "vendor" and room == 12, "a merchant takes up to a buyback page")

-- A search box on a fake bag window.
local searchText = "cloth"
Bags.BagFrame = {
	bags = { 0, 1 },
	Search = {
		GetText = function()
			return searchText
		end,
		GetRight = function() end,
	},
	IsShown = function()
		return true
	end,
}
-- A term that makes no sense must not widen what is sold.
for _, broken in ipairs({ "cloth & ilvl<4o", "cloth & q<uncomon", "cloth & !", "cloth & ilvl<", "zzz | cloth & ilvl<4o" }) do
	searchText = broken
	check(select(2, Bags.Search.Parse(broken)) == true, broken .. " is known to be unfinished")
	check(#Bags:GetSendMatches("vendor") == 0, broken .. " sells nothing")
end
check(select(2, Bags.Search.Parse("cloth & !ilv<40")) == true, "a misspelled field is not read as a word to leave out")
check(select(2, Bags.Search.Parse("cloth & ilvl<40")) == false, "a whole search is not")
check(select(2, Bags.Search.Parse("cloth &")) == false, "nor is one with nothing after the &")
searchText = "cloth"
local matches = Bags:GetSendMatches("vendor")
check(#matches == 2 and matches[1].link == "item:2589" and matches[2].link == "item:2592", "selling cloth finds the Linen and the Wool, in bag order")
searchText = "quest"
check(#Bags:GetSendMatches("vendor") == 0, "a quest search sells nothing")
check(#Bags:GetSendMatches("bank") >= 3, "a quest search banks the quest items")

local used = {}
env.C_Container.UseContainerItem = function(bag, slot)
	used[#used + 1] = bag .. ":" .. slot
end
searchText = "cloth"
Bags:SendMatches()
check(#used == 0, "the first sell click only arms")
Bags:SendMatches()
check(#used == 1 and used[1] == "0:1", "the confirm click sells the first item inside the click")
sandbox:runTimers()
-- Starred, or put in an equipment set, after the confirm click.
local rest = #used
check(rest == 2, "the run goes on to the second item")
for _, save in ipairs({ "star", "set" }) do
	used = {}
	Bags:SendMatches()
	Bags:SendMatches()
	check(#used == 1, "a new run sells its first item")
	if save == "star" then
		C.Bags.Favorites[2592] = true
	else
		sets["1:3"] = "Cloth"
	end
	sandbox:runTimers()
	check(#used == 1, "a " .. save .. " during the run saves the next item")
	C.Bags.Favorites[2592], sets["1:3"] = nil, nil
end
Bags.Windows.merchant = false
Bags.Windows.bank = true
used = {}
Bags.GetBankBags = function()
	return { -1 }
end
searchText = "linen | wool"
Bags:SendMatches()
check(#used == 1, "the bank takes the first item at once")
-- The window closes mid run: nothing more is used.
Bags.Windows.bank = false
sandbox:runTimers()
check(#used == 1, "a closed window stops the run before any other item is used")

-- The client must agree before each item: the tracked flag alone is not enough.
Bags.Windows.bank = true
interacting[8] = false
check(Bags:SendTarget() == nil, "the client saying no banker is open wins over the tracked flag")
used = {}
Bags:SendMatches()
check(#used == 0, "nothing is used when the client disagrees")
interacting[8] = true
used = {}
Bags:SendMatches()
check(#used == 1, "the bank run starts again once the client agrees")
interacting[8] = false
sandbox:runTimers()
check(#used == 1, "a run stops as soon as the client stops agreeing")
interacting[8] = true

-- A spell waiting for an item target: never send, never merge.
targeting = true
check(Bags:SendTarget() == nil, "no send target while a spell is targeting")
used = {}
Bags:SendMatches()
check(#used == 0, "a targeting spell never gets a bag item from the send button")
check(Bags:StackBlocked() == "targeting", "a targeting spell blocks a merge")
targeting = false
env.SpellCanTargetItemID = function()
	return true
end
check(Bags:SendTarget() == nil and Bags:StackBlocked() == "targeting", "SpellCanTargetItemID blocks too")
env.SpellCanTargetItemID = function()
	return false
end
-- The bank run in the middle: the timer step stops when targeting starts.
used = {}
Bags:SendMatches()
targeting = true
sandbox:runTimers()
check(#used == 1, "targeting mid run stops it before the next item")
targeting = false

-- Sending refuses to start while a merge runs.
Bags.Windows.bank = false
put(0, 1, 2589, 5)
put(1, 1, 2589, 5)
pickups = {}
Bags:MergeStacks({ 0, 1 })
check(Bags:IsStacking(), "a merge is running")
Bags.Windows.bank = true
used = {}
Bags:SendMatches()
check(#used == 0, "send waits while a merge runs")
-- Let the merge finish: the slots settle as the server would.
bags[1][1] = nil
bags[0][1].stackCount = 10
sandbox:runTimers()
check(not Bags:IsStacking(), "the merge ended")

-- A bank merge stops when the bank closes.
put(1, 1, 2589, 5)
Bags:MergeStacks({ 0, 1 }, true)
check(Bags:IsStacking(), "a bank merge runs while the bank is open")
Bags.Windows.bank = false
pickups = {}
bags[0][1].stackCount = 7
bags[1][1].stackCount = 3
sandbox:runTimers()
check(#pickups == 0 and not Bags:IsStacking(), "a closed bank ends its merge without another move")

-- The armed sell is dropped when the search changes.
env.C_CurrencyInfo = {
	GetCoinTextureString = function(v)
		return tostring(v) .. "c"
	end,
}
local sendButton = { shown = false }
sendButton.Text = {
	SetText = function(_, t)
		sendButton.label = t
	end,
	GetStringWidth = function()
		return 50
	end,
}
function sendButton:Show()
	self.shown = true
end
function sendButton:Hide()
	self.shown = false
end
function sendButton:SetWidth() end
function sendButton:ClearAllPoints() end
function sendButton:SetPoint() end
function Bags:FitClamp() end
Bags.BagFrame.SendButton = sendButton
Bags.Windows.merchant = true
searchText = "cloth"
used = {}
Bags:SendMatches()
check(#used == 0 and sendButton.label:find("Click again", 1, true), "the first sell click arms and says so")
searchText = "wool"
Bags:UpdateSendButton()
check(not sendButton.label:find("Click again", 1, true), "a new search disarms the sell")
Bags:SendMatches()
check(#used == 0, "after the search changed the next click only arms again")
Bags:SendMatches()
check(#used == 1 and used[1] == "1:3", "the confirm click sells what the new search picks out")
sandbox:runTimers()
targeting = true
Bags:UpdateSendButton()
check(sendButton.shown == false, "the send button hides while a spell is targeting")
targeting = false
