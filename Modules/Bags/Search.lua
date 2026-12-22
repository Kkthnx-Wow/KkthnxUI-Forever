--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Search.lua
	Purpose:
		The bag search language. Plain text still finds what it always did (a
		substring of the name, type, subtype, quality word and bind tag), and on
		top of that:
			a & b         both terms
			a | b, a ; b  either term (& binds tighter, so "a & b | c" is (a & b) | c)
			!a            everything a does not match
			keywords      quest, done, junk, new, bop, boe, bou, bound, set, gear,
			              favourite, quality names, slot names (head, ring, 2h...)
			comparisons   ilvl>=50, lvl<40, q>=rare, count>10
		Parse and Match are pure, so the tests drive them without a client. Facts
		reads one bag slot from the game into the table Match reads.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Bags", true)
if not Module then
	return
end

local _G = _G
local ipairs = ipairs
local pairs = pairs
local select = select
local tonumber = tonumber
local type = type
local gsub = string.gsub
local lower = string.lower
local find = string.find
local match = string.match
local IsSecret = K.IsSecret or function()
	return false
end

local Search = {}
Module.Search = Search

-- ---------------------------------------------------------------------------
-- Vocabulary
-- ---------------------------------------------------------------------------

-- Quality words, English first. The client's own names join them at lookup
-- (ITEM_QUALITYn_DESC), so a German client also takes "episch".
local QUALITY_WORDS = {
	poor = 0,
	grey = 0,
	gray = 0,
	common = 1,
	white = 1,
	uncommon = 2,
	green = 2,
	rare = 3,
	blue = 3,
	epic = 4,
	purple = 4,
	legendary = 5,
	orange = 5,
	artifact = 6,
	heirloom = 7,
}

-- Comparison fields and the spellings each one answers to.
local FIELDS = {
	ilvl = "ilvl",
	il = "ilvl",
	itemlevel = "ilvl",
	lvl = "lvl",
	level = "lvl",
	req = "lvl",
	reqlvl = "lvl",
	q = "quality",
	quality = "quality",
	count = "count",
	stack = "count",
}

local OPS = {
	[">"] = ">",
	["<"] = "<",
	[">="] = ">=",
	["<="] = "<=",
	["="] = "=",
	["=="] = "=",
	["!="] = "~=",
	["~="] = "~=",
}

-- Equip slots to the English words a player types for them. The client's own
-- slot name (_G[equipLoc]) is added too, in the player's language.
local SLOT_WORDS = {
	INVTYPE_HEAD = { "head", "helm" },
	INVTYPE_NECK = { "neck", "amulet" },
	INVTYPE_SHOULDER = { "shoulder", "shoulders" },
	INVTYPE_CLOAK = { "back", "cloak" },
	INVTYPE_CHEST = { "chest" },
	INVTYPE_ROBE = { "chest", "robe" },
	INVTYPE_BODY = { "shirt" },
	INVTYPE_TABARD = { "tabard" },
	INVTYPE_WRIST = { "wrist", "bracers" },
	INVTYPE_HAND = { "hands", "gloves" },
	INVTYPE_WAIST = { "waist", "belt" },
	INVTYPE_LEGS = { "legs" },
	INVTYPE_FEET = { "feet", "boots" },
	INVTYPE_FINGER = { "finger", "ring" },
	INVTYPE_TRINKET = { "trinket" },
	INVTYPE_WEAPON = { "weapon", "1h", "onehand" },
	INVTYPE_2HWEAPON = { "weapon", "2h", "twohand" },
	INVTYPE_WEAPONMAINHAND = { "weapon", "1h", "mainhand" },
	INVTYPE_WEAPONOFFHAND = { "weapon", "1h", "offhand" },
	INVTYPE_HOLDABLE = { "offhand", "holdable" },
	INVTYPE_SHIELD = { "offhand", "shield" },
	INVTYPE_RANGED = { "ranged" },
	INVTYPE_RANGEDRIGHT = { "ranged" },
	INVTYPE_THROWN = { "ranged", "thrown" },
	INVTYPE_RELIC = { "ranged", "relic" },
	INVTYPE_BAG = { "bag" },
	INVTYPE_QUIVER = { "bag", "quiver" },
	INVTYPE_AMMO = { "ammo" },
}

-- Several spellings of one keyword. The facts carry the canonical word only.
local KEYWORD_ALIASES = {
	favorite = "favourite",
	fav = "favourite",
	soulbound = "bound",
	equipment = "gear",
	equip = "gear",
	questitem = "quest",
	trash = "junk",
}

-- ---------------------------------------------------------------------------
-- Parse
-- ---------------------------------------------------------------------------

local function Trim(s)
	return (gsub(s, "^%s*(.-)%s*$", "%1"))
end

local function Split(text, pattern)
	local out = {}
	local start = 1
	while true do
		local i, j = find(text, pattern, start)
		if not i then
			out[#out + 1] = text:sub(start)
			return out
		end
		out[#out + 1] = text:sub(start, i - 1)
		start = j + 1
	end
end

-- A quality value from a number or a word, or nil.
function Search.QualityValue(word)
	local n = tonumber(word)
	if n then
		return n
	end
	local q = QUALITY_WORDS[word]
	if q then
		return q
	end
	for i = 0, 8 do
		local name = _G["ITEM_QUALITY" .. i .. "_DESC"]
		if type(name) == "string" and lower(name) == word then
			return i
		end
	end
	return nil
end

-- One term, lower case and trimmed, into a test. Returns nil for a term still
-- being typed ("ilvl>", a lone "!") so it drops out instead of hiding everything.
local function ParseTerm(text)
	local negate = false
	while text:sub(1, 1) == "!" do
		negate = not negate
		text = Trim(text:sub(2))
	end
	if text == "" then
		return nil
	end

	local name, op, value = match(text, "^(%a+)%s*([<>=!~]=?)%s*(.-)$")
	local field = name and FIELDS[name]
	if field and OPS[op] then
		if value == "" then
			return nil
		end
		local n
		if field == "quality" then
			n = Search.QualityValue(value)
		else
			n = tonumber(value)
		end
		if not n then
			return nil
		end
		return { kind = "cmp", field = field, op = OPS[op], value = n, negate = negate }
	end

	-- A comparison that could not be read ("ilv<40") is looked up as a word, and is
	-- reported too: with a "!" in front it would match every item.
	return { kind = "text", word = text, keyword = KEYWORD_ALIASES[text] or text, negate = negate }, match(text, "[<>=~]") ~= nil
end

-- The whole search box into a query, or nil when there is nothing to filter by.
-- query = { { term, term }, { term } }: any group whose terms all match.
-- The second value is true when a term makes no sense yet ("ilvl<4o"). The rest then matches more than was asked for, which is fine for
-- dimming items and not for moving them.
function Search.Parse(text)
	if type(text) ~= "string" then
		return nil
	end
	text = lower(text)
	local query, incomplete = {}, false
	for _, alt in ipairs(Split(text, "[|;]")) do
		local group = {}
		for _, piece in ipairs(Split(alt, "&")) do
			piece = Trim(piece)
			local term, unread = ParseTerm(piece)
			if term then
				group[#group + 1] = term
				incomplete = incomplete or unread or false
			elseif piece ~= "" then
				incomplete = true
			end
		end
		if #group > 0 then
			query[#query + 1] = group
		end
	end
	if #query == 0 then
		return nil
	end
	return query, incomplete
end

-- ---------------------------------------------------------------------------
-- Match
-- ---------------------------------------------------------------------------

local function Compare(v, op, n)
	if op == ">" then
		return v > n
	elseif op == "<" then
		return v < n
	elseif op == ">=" then
		return v >= n
	elseif op == "<=" then
		return v <= n
	elseif op == "=" then
		return v == n
	end
	return v ~= n
end

-- facts: { text = haystack, flags = { word = true }, sets = "lower set names",
-- ilvl, lvl, quality, count }. A missing number never matches a comparison.
local function TermMatches(term, facts)
	local hit
	if term.kind == "cmp" then
		local v = facts[term.field]
		hit = type(v) == "number" and Compare(v, term.op, term.value) or false
	else
		local word = term.word
		hit = (facts.text and find(facts.text, word, 1, true) ~= nil) or (facts.flags and facts.flags[term.keyword] == true) or (facts.sets and find(facts.sets, word, 1, true) ~= nil) or false
	end
	if term.negate then
		return not hit
	end
	return hit
end

function Search.Match(query, facts)
	if not query then
		return true
	end
	if not facts then
		return false
	end
	for _, group in ipairs(query) do
		local all = true
		for _, term in ipairs(group) do
			if not TermMatches(term, facts) then
				all = false
				break
			end
		end
		if all then
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Facts (reads the game)
-- ---------------------------------------------------------------------------

local POOR = Enum and Enum.ItemQuality and Enum.ItemQuality.Poor or 0
local WEAPON, ARMOR = 2, 4

local function AddFlag(flags, word)
	if type(word) == "string" and word ~= "" then
		flags[lower(word)] = true
	end
end

-- Grey vendor trash with a look already collected, the half of the junk test
-- that only changes with the item. A flagged item is junk too (VolatileFlags).
local function IsGreyJunk(info)
	if info.hasNoValue then
		return false
	end
	local quality = info.quality
	if IsSecret(quality) or quality ~= POOR then
		return false
	end
	return not (K.IsUncollectedAppearance and K.IsUncollectedAppearance(info.hyperlink))
end

-- What only changes with the item in the slot, the stack or a relayout.
local function StaticFacts(bag, slot, info, itemID)
	local flags = {}
	local facts = { flags = flags }
	facts.text = Module.SearchText and Module.SearchText(info) or (type(info.itemName) == "string" and lower(info.itemName) or "")

	local quality = info.quality
	if not IsSecret(quality) and quality ~= nil then
		facts.quality = quality
		for word, q in pairs(QUALITY_WORDS) do
			if q == quality then
				flags[word] = true
			end
		end
		AddFlag(flags, _G["ITEM_QUALITY" .. quality .. "_DESC"])
	end
	local count = info.stackCount
	if not IsSecret(count) and count ~= nil then
		facts.count = count
	end

	local isBound = not IsSecret(info.isBound) and info.isBound
	if isBound then
		flags.bound = true
	end

	local link = info.hyperlink
	local classID, equipLoc, bindType, minLevel
	if itemID and C_Item and C_Item.GetItemInfoInstant then
		local _, itemType, itemSubType, loc, _, class = C_Item.GetItemInfoInstant(itemID)
		classID, equipLoc = class, loc
		AddFlag(flags, itemType)
		AddFlag(flags, itemSubType)
	end
	if link and C_Item and C_Item.GetItemInfo then
		local reqLevel, _, _, _, _, _, _, _, _, bind = select(5, C_Item.GetItemInfo(link))
		minLevel, bindType = reqLevel, bind
	end
	if type(minLevel) == "number" then
		facts.lvl = minLevel
	end

	if bindType == 1 then
		flags.bop = true
	elseif bindType == 2 and not isBound then
		flags.boe = true
	elseif bindType == 3 and not isBound then
		flags.bou = true
	elseif bindType == 4 then
		flags.quest = true
	end

	if equipLoc and equipLoc ~= "" then
		for _, word in ipairs(SLOT_WORDS[equipLoc] or {}) do
			flags[word] = true
		end
		AddFlag(flags, _G[equipLoc])
	end

	-- Item level only means something on gear, the same rule the level text uses.
	if classID == WEAPON or classID == ARMOR then
		flags.gear = true
		if link and C_Item.GetDetailedItemLevelInfo then
			local level = C_Item.GetDetailedItemLevelInfo(link)
			if type(level) == "number" and not IsSecret(level) then
				facts.ilvl = level
			end
		end
	end

	-- A saved item (LinkFacts) has no slot to ask about.
	local quest = bag and C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
	if type(quest) == "table" and (quest.isQuestItem or quest.questID) then
		flags.quest = true
		if quest.questID and not quest.isActive then
			flags.starter = true
		end
	end
	if classID == 12 then
		flags.quest = true
	end
	if bag and Module.IsQuestItemDone and Module:IsQuestItemDone(bag, slot, info, quest) then
		flags.done = true
	end

	if bag and C_Container.GetContainerItemEquipmentSetInfo then
		local inSet, setList = C_Container.GetContainerItemEquipmentSetInfo(bag, slot)
		if inSet then
			flags.set = true
			if type(setList) == "string" and setList ~= "" then
				facts.sets = lower(setList)
			end
		end
	end

	return facts
end

-- The flags the player can change without a relayout: flagging an item as junk
-- or a favourite, and the new glow going away. A type or quality word that
-- already set one of them (the Junk subtype) keeps it set.
local VOLATILE = { "junk", "new", "favourite" }

local function VolatileFlags(facts, kept, bag, slot, info, itemID)
	local flags = facts.flags
	local favourite = itemID and C.Bags.Favorites and C.Bags.Favorites[itemID]
	-- A starred item is never sold, so it is not junk.
	local junk = not favourite and (kept.greyJunk or (not info.hasNoValue and itemID and C.Bags.JunkList and C.Bags.JunkList[itemID]))
	flags.junk = (kept.junk or junk) and true or nil
	local new = C_NewItems and C_NewItems.IsNewItem and C_NewItems.IsNewItem(bag, slot)
	flags.new = (kept.new or new) and true or nil
	flags.favourite = (kept.favourite or favourite) and true or nil
end

local function ReadFacts(bag, slot, info, itemID)
	local facts = StaticFacts(bag, slot, info, itemID)
	local kept = { greyJunk = IsGreyJunk(info) }
	for _, word in ipairs(VOLATILE) do
		kept[word] = facts.flags[word]
	end
	return facts, kept
end

local function SlotItemID(info)
	local itemID = info.itemID
	if IsSecret(itemID) then
		return nil
	end
	return itemID
end

-- Everything a search can ask about one slot.
function Search.Facts(bag, slot, info)
	local itemID = SlotItemID(info)
	local facts, kept = ReadFacts(bag, slot, info, itemID)
	VolatileFlags(facts, kept, bag, slot, info, itemID)
	return facts
end

-- What a search can ask about an item that is only remembered (Viewer.lua): all
-- but its quest, equipment set and new state, which belong to a bag slot.
function Search.LinkFacts(info)
	local facts = StaticFacts(nil, nil, info, info.itemID)
	facts.flags.junk = facts.flags.junk or IsGreyJunk(info) or nil
	return facts
end

-- The same facts, kept in cache (one table per window) so the next keystroke
-- reuses what this one read. A slot is read again once its item, stack or bind
-- state changes. The window wipes its cache on every relayout, which follows
-- quest log, equipment set and bag changes. Values the client hides as secret
-- are never kept, they cannot be compared.
function Search.CachedFacts(cache, bag, slot, info)
	local link, count, bound = info.hyperlink, info.stackCount, info.isBound
	if not cache or IsSecret(link) or IsSecret(count) or IsSecret(bound) then
		return Search.Facts(bag, slot, info)
	end
	local itemID = SlotItemID(info)
	local key = bag * 1000 + slot
	local entry = cache[key]
	if not (entry and entry.link == link and entry.count == count and entry.bound == bound) then
		local facts, kept = ReadFacts(bag, slot, info, itemID)
		entry = { link = link, count = count, bound = bound, facts = facts, kept = kept }
		cache[key] = entry
	end
	VolatileFlags(entry.facts, entry.kept, bag, slot, info, itemID)
	return entry.facts
end

-- Whether a bag slot matches a parsed query. Empty slots never match.
function Search.SlotMatches(query, bag, slot, info)
	if not query then
		return true
	end
	info = info or C_Container.GetContainerItemInfo(bag, slot)
	if not info then
		return false
	end
	return Search.Match(query, Search.Facts(bag, slot, info))
end
