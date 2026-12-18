-- The AFK screen's facts: the data's shape, the no-repeat deck, class
-- weighting, the facts about the player, and the rested gain on the card.
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Misc.AFKFacts = true
C.Misc.AFKRested = true
C.Misc.AFKMail = true

local env = sandbox.env
env.LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", MAGE = "Mage", SHAMAN = "Shaman", HUNTER = "Hunter", PALADIN = "Paladin" }
env.GetMaxPlayerLevel = function()
	return 60
end

sandbox:load("Modules/Misc/AFKFacts.lua")
local Facts = K.AFKFacts
check(type(Facts) == "table", "the facts table is on K")

-- ---------------------------------------------------------------------------
-- Data shape
-- ---------------------------------------------------------------------------

local CLASSES = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true }

check(#Facts.LIST >= 150, "at least 150 written facts (" .. #Facts.LIST .. ")")
local seen, bad, long, dashes, dupes = {}, 0, 0, 0, 0
local perCategory = {}
for i, entry in ipairs(Facts.LIST) do
	local okText = type(entry.text) == "string" and entry.text:match("%S") ~= nil
	local okCategory = Facts.CATEGORIES[entry.category] ~= nil and entry.category ~= "you"
	if not (okText and okCategory) then
		bad = bad + 1
		print("    bad entry " .. i)
	elseif #entry.text > Facts.MAX_LENGTH then
		long = long + 1
		print("    too long: " .. entry.text)
	end
	if okText then
		if seen[entry.text] then
			dupes = dupes + 1
			print("    duplicate: " .. entry.text)
		end
		seen[entry.text] = true
		-- Plain punctuation only: the game font has no em dash.
		if entry.text:find("\226\128\148", 1, true) or entry.text:find("\226\128\153", 1, true) then
			dashes = dashes + 1
		end
	end
	if entry.category == "class" then
		local classes = type(entry.class) == "table" and entry.class or { entry.class }
		for _, file in ipairs(classes) do
			if not CLASSES[file] then
				bad = bad + 1
				print("    class tip with unknown class: " .. tostring(file))
			end
		end
	elseif entry.class then
		bad = bad + 1
	end
	perCategory[entry.category] = (perCategory[entry.category] or 0) + 1
end
check(bad == 0, "every fact has text and a known category, class tips a known class")
check(long == 0, "no fact is longer than " .. Facts.MAX_LENGTH .. " characters")
check(dupes == 0, "no two facts share a text")
check(dashes == 0, "no curly apostrophes or em dashes")
for _, category in ipairs({ "lore", "places", "class", "professions", "tips", "forever" }) do
	check((perCategory[category] or 0) > 0, "category " .. category .. " has facts")
end
for _, entry in ipairs(Facts.PLAYER) do
	check(entry.category == "you" and type(entry.read) == "function", "player fact " .. entry.key .. " has a reader")
end

-- ---------------------------------------------------------------------------
-- The deck: every fact once before any repeats
-- ---------------------------------------------------------------------------

-- The player facts read the game; give them nothing to say for now, so the
-- deck test counts written facts only.
local savedPlayer = Facts.PLAYER
Facts.PLAYER = {}

local seed = 12345
Facts.random = function(n)
	seed = (seed * 1103515245 + 12345) % 2147483648
	local r = seed / 2147483648
	if n then
		return math.floor(r * n) + 1
	end
	return r
end

Facts.Reset()
local shown, repeated = {}, false
for _ = 1, #Facts.LIST do
	local entry, text = Facts.Next("WARRIOR", nil)
	if shown[entry] then
		repeated = true
	end
	shown[entry] = true
	check(text == entry.text, "a written fact's text is its own")
end
local count = 0
for _ in pairs(shown) do
	count = count + 1
end
check(not repeated and count == #Facts.LIST, "a full pass shows every fact once")
local last = Facts.last
local nextEntry = Facts.Next("WARRIOR", nil)
check(nextEntry ~= last, "the new deck does not open with the fact that closed the old one")

-- Forced: a deck whose first fact is the last one shown gets it moved.
Facts.random = function()
	return 0.5
end
local forced = Facts.BuildDeck("MAGE", Facts.LIST[1])
check(forced[1] ~= Facts.LIST[1], "BuildDeck never starts with the last fact")
check(#forced == #Facts.LIST, "the deck holds every fact")

-- ---------------------------------------------------------------------------
-- Class weighting
-- ---------------------------------------------------------------------------

local warriorTip = { category = "class", class = { "WARRIOR", "PALADIN" }, text = "w" }
local mageTip = { category = "class", class = "MAGE", text = "m" }
check(Facts.Weight(warriorTip, "WARRIOR") == Facts.CLASS_WEIGHT, "own-class tip is weighted up")
check(Facts.Weight(warriorTip, "PALADIN") == Facts.CLASS_WEIGHT, "a tip for two classes counts for both")
check(Facts.Weight(mageTip, "WARRIOR") == 1, "another class's tip keeps weight 1")
check(Facts.Weight({ category = "tips", text = "t" }, "WARRIOR") == 1, "a plain fact keeps weight 1")
check(Facts.Weight({ category = "you", read = function() end }, "WARRIOR") == Facts.PLAYER_WEIGHT, "player facts are weighted up")
check(Facts.Label(warriorTip, "WARRIOR") == "Warrior Tip", "own-class tip is headed with the class name")
check(Facts.Label(mageTip, "WARRIOR") == Facts.CATEGORIES.class, "another class's tip keeps the category heading")

-- Statistically: own-class tips land in the first part of the deck far more
-- often than other classes' tips of the same count.
local savedList = Facts.LIST
local list = {}
for i = 1, 40 do
	list[#list + 1] = { category = "tips", text = "plain " .. i }
end
for i = 1, 5 do
	list[#list + 1] = { category = "class", class = "WARRIOR", text = "warrior " .. i }
	list[#list + 1] = { category = "class", class = "MAGE", text = "mage " .. i }
end
Facts.LIST = list
seed = 777
Facts.random = function(n)
	seed = (seed * 1103515245 + 12345) % 2147483648
	local r = seed / 2147483648
	if n then
		return math.floor(r * n) + 1
	end
	return r
end
local early = { WARRIOR = 0, MAGE = 0 }
for _ = 1, 300 do
	local deck = Facts.BuildDeck("WARRIOR")
	for i = 1, 10 do
		local file = deck[i].class
		if file then
			early[file] = early[file] + 1
		end
	end
end
check(early.WARRIOR > early.MAGE * 2, "own-class tips come early much more often (" .. early.WARRIOR .. " vs " .. early.MAGE .. ")")
Facts.LIST = savedList

-- A player fact with nothing to say is passed over, and one with text shows.
Facts.PLAYER = {
	{ category = "you", key = "empty", read = function()
		return nil
	end },
	{ category = "you", key = "full", read = function(ctx)
		return "online " .. ctx.online
	end },
}
Facts.LIST = {}
Facts.Reset()
local entry, text = Facts.Next("WARRIOR", { online = 5 })
check(entry and entry.key == "full" and text == "online 5", "an empty player fact is skipped, the next one read with the context")
Facts.Reset()
Facts.PLAYER = { { category = "you", key = "empty", read = function() end } }
check(Facts.Next("WARRIOR", {}) == nil, "nothing to show gives nil, without looping")
Facts.LIST = savedList
Facts.PLAYER = savedPlayer
Facts.Reset()

-- ---------------------------------------------------------------------------
-- Facts about the player
-- ---------------------------------------------------------------------------

check(Facts.FormatZone("Westfall", 10, 20, 15) == "Westfall is meant for levels 10 to 20.", "zone range")
check(Facts.FormatZone("Westfall", 10, 20, 30) == "Westfall is meant for levels 10 to 20. You have outgrown it.", "zone below the player")
check(Facts.FormatZone("Silithus", 55, 60, 40) == "Silithus is meant for levels 55 to 60. Tread carefully here.", "zone above the player")
check(Facts.FormatZone("Moonglade", 60, 60, 60) == "Moonglade is a level 60 zone.", "single level zone")
check(Facts.FormatZone("Stormwind City", 0, 0, 60) == nil, "a city with no range says nothing")
check(Facts.FormatZone(nil, 10, 20, 15) == nil, "no zone name says nothing")
check(Facts.FormatZone("", 10, 20, 15) == nil, "an empty zone name says nothing")

check(Facts.FormatSession(30, 0) == nil, "under a minute online says nothing")
check(Facts.FormatSession(3900, 0) == "You have been logged in for 1h 5m this session.", "session without time away")
check(Facts.FormatSession(3900, 600) == "You have been logged in for 1h 5m this session, 10m of it away.", "session with time away")

check(Facts.FormatLevelProgress(60, 0, 1, 60) == nil, "at the cap there is no level progress")
check(Facts.FormatLevelProgress(30, 5000, 20000, 60) == "You are 25% of the way through level 30, 15k experience to go. 30 levels left until 60.", "level progress with levels to go")
check(Facts.FormatLevelProgress(59, 100, 200, 60) == "You are 50% of the way through level 59, 100 experience to go.", "one level left says no count")
check(Facts.FormatLevelProgress(30, 5, 0, 60) == nil, "a zero maximum says nothing")

check(Facts.FormatRested(0, 1000) == nil, "no rested bonus says nothing")
check(Facts.FormatRested(500, 1000) == "Your rested bonus covers 50% of this level.", "rested share")
check(Facts.FormatRested(1, 10000) == nil, "a rested bonus under 1% says nothing")

check(Facts.FormatProfession("Mining", 120, 150) == "Your Mining skill is 120 of 150, 30 points from the top of this rank.", "profession below the top")
check(Facts.FormatProfession("Mining", 150, 150) == "Your Mining skill has reached 150, the top of its current rank.", "profession at the top")
check(Facts.FormatProfession(nil, 1, 75) == nil, "no profession name says nothing")

check(Facts.FormatMoney(0, "0c") == nil, "no money says nothing")
check(Facts.FormatMoney(12345, "1g 23s 45c") == "You are carrying 1g 23s 45c.", "money")

-- Readers against fake game numbers.
local byKey = {}
for _, e in ipairs(Facts.PLAYER) do
	byKey[e.key] = e
end
env.UnitLevel = function()
	return 20
end
env.UnitXP = function()
	return 1000
end
env.UnitXPMax = function()
	return 4000
end
env.IsXPUserDisabled = function()
	return false
end
env.GetXPExhaustion = function()
	return 2000
end
env.GetMoney = function()
	return 50000
end
env.C_Map = {
	GetBestMapForUnit = function()
		return 1436
	end,
	GetMapInfo = function()
		return { name = "Westfall" }
	end,
	GetMapLevels = function()
		return 10, 20
	end,
}
env.GetProfessions = function()
	return nil, 2, nil, 4
end
env.GetProfessionInfo = function(index)
	if index == 2 then
		return "Herbalism", nil, 70, 75
	end
	return "Fishing", nil, 75, 75
end
check(byKey.zone.read() == "Westfall is meant for levels 10 to 20.", "zone reader")
check(byKey.level.read() == "You are 25% of the way through level 20, 3k experience to go. 40 levels left until 60.", "level reader")
check(byKey.rested.read() == "Your rested bonus covers 50% of this level.", "rested reader")
-- 5 gold, through our coin formatter (Core/Media.lua).
check(byKey.money.read() == "You are carrying " .. K.CoinString(50000) .. ".", "money reader")
check(byKey.session.read({ online = 120, away = 0 }) == "You have been logged in for 2m this session.", "session reader")
Facts.random = function()
	return 1
end
check(byKey.profession.read() == "Your Herbalism skill is 70 of 75, 5 points from the top of this rank.", "profession reader skips empty slots")
Facts.random = function()
	return 2
end
check(byKey.profession.read() == "Your Fishing skill has reached 75, the top of its current rank.", "profession reader, second profession")
env.GetProfessions = function() end
check(byKey.profession.read() == nil, "no professions says nothing")
env.C_Map.GetMapLevels = function() end
check(byKey.zone.read() == nil, "a map with no levels says nothing")
env.UnitLevel = function()
	return 60
end
check(byKey.rested.read() == nil and byKey.level.read() == nil, "at the cap the leveling facts say nothing")

-- ---------------------------------------------------------------------------
-- Rested gained while away, on the session card
-- ---------------------------------------------------------------------------

local bindings = { RIGHT = "TURNRIGHT", PADDRIGHT = "", ESCAPE = "TOGGLEGAMEMENU" }
env.GetBindingAction = function(key)
	return bindings[key] or ""
end
sandbox:load("Modules/Misc/AFKScreen.lua")
local AFK = sandbox:module("AFKScreen")
local textNone, tokenNone = AFK.RestedGainText(0, 4000)
check(textNone == "None yet" and tokenNone == "muted", "no gain reads none yet")
check(AFK.RestedGainText(-50, 4000) == "None yet", "a smaller bonus than before reads none yet")
local textSmall, tokenSmall = AFK.RestedGainText(20, 4000)
check(textSmall == "+20 xp" and tokenSmall == "positive", "a gain under 1% shows the experience")
check(AFK.RestedGainText(1000, 4000) == "+25% of a level", "a gain shows its share of the level")

-- The fact keys only turn the fact while nothing is bound to them; a bound
-- key (Right turns the character by default) still closes the screen.
check(AFK.AdvancesFact("RIGHT") == false, "Right bound to turning closes the screen as before")
check(AFK.AdvancesFact("PADDRIGHT") == true, "an unbound D-pad right turns the fact")
bindings.RIGHT = nil
check(AFK.AdvancesFact("RIGHT") == true, "an unbound Right turns the fact")
bindings.PADDRIGHT = "TURNRIGHT"
check(AFK.AdvancesFact("PADDRIGHT") == false, "a bound D-pad right closes the screen")
check(AFK.AdvancesFact("SPACE") == false and AFK.AdvancesFact("A") == false, "other keys never turn the fact")
