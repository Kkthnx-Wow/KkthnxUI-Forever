-- Loot roll results read from the loot chat lines and the Loot History, and the
-- per-roll bookkeeping. The Forever UI export holds no GlobalStrings file, so
-- the English LOOT_ROLL_* strings are set here in their Loot History link form.

-- Values the fake client treats as secret. Set before the core loads, since
-- K.IsSecret is taken from issecretvalue then.
local secrets = { SECRET = true, SECRETNAME = true, [999] = true }
sandbox.env.issecretvalue = function(v)
	return v ~= nil and secrets[v] == true
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Loot.RollResults = true

local env = sandbox.env
local S = {
	LOOT_ROLL_NEED = "|HlootHistory:%d|h[Loot]|h: %s has selected Need for: %s",
	LOOT_ROLL_NEED_SELF = "|HlootHistory:%d|h[Loot]|h: You have selected Need for: %s",
	LOOT_ROLL_GREED = "|HlootHistory:%d|h[Loot]|h: %s has selected Greed for: %s",
	LOOT_ROLL_GREED_SELF = "|HlootHistory:%d|h[Loot]|h: You have selected Greed for: %s",
	LOOT_ROLL_DISENCHANT = "%s has selected Disenchant for: %s",
	LOOT_ROLL_TRANSMOG = "|HlootHistory:%d|h[Loot]|h: %s has selected Transmog for: %s",
	LOOT_ROLL_PASSED = "|HlootHistory:%d|h[Loot]|h: %s passed on: %s",
	LOOT_ROLL_PASSED_SELF = "|HlootHistory:%d|h[Loot]|h: You passed on: %s",
	LOOT_ROLL_PASSED_AUTO = "%s automatically passed on: %s because he cannot loot that item.",
	LOOT_ROLL_ROLLED_NEED = "Need Roll - %d for %s by %s",
	LOOT_ROLL_ROLLED_GREED = "Greed Roll - %d for %s by %s",
	LOOT_ROLL_ROLLED_DE = "Disenchant Roll - %d for %s by %s",
	LOOT_ROLL_WON = "|HlootHistory:%d|h[Loot]|h: %s won: %s",
	LOOT_ROLL_YOU_WON = "|HlootHistory:%d|h[Loot]|h: You won: %s",
	LOOT_ROLL_ALL_PASSED = "|HlootHistory:%d|h[Loot]|h: Everyone passed on: %s",
}
for key, value in pairs(S) do
	env[key] = value
end
env.Enum = { EncounterLootDropRollState = { NeedMainSpec = 0, NeedOffSpec = 1, Transmog = 2, Greed = 3, NoRoll = 4, Pass = 5 } }

sandbox:load("Modules/Misc/LootRoll.lua")
local M = sandbox:module("LootRoll")
check(type(M) == "table" and type(M.ParseLootLine) == "function", "LootRoll module exposes the parser")
M.BuildMatchers()

local THUNDERFURY = "|cffff8000|Hitem:19019::::::::60:::::::::|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"
local THUNDERFURY_OTHER = "|cffff8000|Hitem:19019::::::::60:::1::::::|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"
local ROBE = "|cffa335ee|Hitem:16916::::::::60:::::::::|h[Netherwind Robes]|h|r"
local HL = "|HlootHistory:4711|h[Loot]|h: "

local function parse(msg)
	return M.ParseLootLine(msg, "Tester")
end

-- Format compiler

local pattern, slots, literal = M.CompileFormat("Need Roll - %d for %s by %s")
check(pattern == "^Need Roll %- (%d+) for (.-) by (.-)$", "a plain format becomes an anchored pattern with magic characters escaped")
check(#slots == 3 and slots[1].number and slots[1].arg == 1 and slots[3].arg == 3, "slots record argument numbers and number holes")
check(literal == #"Need Roll -  for  by ", "literal length counts the fixed text")

pattern, slots = M.CompileFormat("%2$s: %1$d (%3$s)")
check(slots[1].arg == 2 and slots[2].arg == 1 and slots[2].number and slots[3].arg == 3, "positional holes keep their argument numbers")

pattern, slots = M.CompileFormat(S.LOOT_ROLL_NEED)
check(#slots == 2 and slots[1].arg == 2 and slots[2].arg == 3, "the Loot History link captures nothing but still uses up an argument number")
check(M.CompileFormat("100%% sure %s") == "^100%% sure (.-)$", "a literal percent stays literal")
check(M.CompileFormat(nil) == nil and M.CompileFormat("") == nil, "no format, no pattern")
check(M.CompileFormat("|Hbroken %s") == nil, "an unclosed hyperlink in a format is refused")

-- Chat lines

local line = parse(HL .. "Aldric has selected Need for: " .. THUNDERFURY)
check(line and line.kind == "pick" and line.choice == "need" and line.name == "Aldric" and line.link == THUNDERFURY, "someone's Need pick")

line = parse(HL .. "You have selected Greed for: " .. ROBE)
check(line and line.kind == "pick" and line.choice == "greed" and line.name == "Tester", "your own Greed pick is named after you")

line = parse("Brenna-OtherRealm has selected Disenchant for: " .. ROBE)
check(line and line.choice == "disenchant" and line.name == "Brenna-OtherRealm", "a Disenchant pick from another realm keeps the realm in the name")

line = parse(HL .. "Corvin has selected Transmog for: " .. ROBE)
check(line and line.choice == "transmog", "a Transmog pick")

line = parse(HL .. "Dagny passed on: " .. ROBE)
check(line and line.kind == "pick" and line.choice == "pass" and line.name == "Dagny", "a pass")

line = parse("Elowen automatically passed on: " .. ROBE .. " because he cannot loot that item.")
check(line and line.choice == "pass" and line.name == "Elowen", "an automatic pass is not read as a plain pass by 'Elowen automatically'")

line = parse(HL .. "You passed on: " .. ROBE)
check(line and line.choice == "pass" and line.name == "Tester", "your own pass")

line = parse("Need Roll - 87 for " .. THUNDERFURY .. " by Aldric")
check(line and line.kind == "roll" and line.roll == 87 and line.choice == "need" and line.name == "Aldric" and line.link == THUNDERFURY, "a Need roll number")

line = parse("Disenchant Roll - 3 for " .. ROBE .. " by Brenna")
check(line and line.kind == "roll" and line.roll == 3 and line.choice == "disenchant", "a Disenchant roll number")

line = parse(HL .. "Aldric won: " .. THUNDERFURY)
check(line and line.kind == "won" and line.name == "Aldric" and line.choice == nil, "a winner")

line = parse(HL .. "You won: " .. THUNDERFURY)
check(line and line.kind == "won" and line.name == "Tester", "'You won' is your win, not a player called You")

line = parse(HL .. "Everyone passed on: " .. ROBE)
check(line and line.kind == "allpassed" and line.link == ROBE, "everyone passed")

check(parse("You receive loot: " .. ROBE) == nil, "an ordinary loot line is not a roll line")
check(parse("Aldric has selected Need for: no link here") == nil, "a line without an item link is ignored")
check(parse(nil) == nil and parse(42) == nil, "no message, nothing read")

-- A secret line (chat lockdown) is never matched.
check(parse("SECRET") == nil, "a secret message is skipped")

-- A language that reorders the holes.
env.LOOT_ROLL_ROLLED_GREED = "%3$s würfelt %1$d (Gier) für %2$s"
M.BuildMatchers()
line = parse("Fenrick würfelt 42 (Gier) für " .. ROBE)
check(line and line.kind == "roll" and line.roll == 42 and line.name == "Fenrick" and line.link == ROBE and line.choice == "greed", "a reordered format reads each value by its meaning")
env.LOOT_ROLL_ROLLED_GREED = S.LOOT_ROLL_ROLLED_GREED

-- A string the client lacks is not read.
env.LOOT_ROLL_DISENCHANT = nil
M.BuildMatchers()
check(parse("Brenna has selected Disenchant for: " .. ROBE) == nil, "a missing global string drops only its own lines")
env.LOOT_ROLL_DISENCHANT = S.LOOT_ROLL_DISENCHANT
M.BuildMatchers()

-- Tally

local tally = M.NewTally()
for _, msg in ipairs({
	HL .. "Aldric has selected Need for: " .. THUNDERFURY,
	HL .. "Brenna-OtherRealm has selected Greed for: " .. THUNDERFURY,
	HL .. "Corvin has selected Transmog for: " .. THUNDERFURY,
	HL .. "Dagny passed on: " .. THUNDERFURY,
	HL .. "You have selected Need for: " .. THUNDERFURY,
	"Need Roll - 87 for " .. THUNDERFURY .. " by Aldric",
	"Need Roll - 12 for " .. THUNDERFURY .. " by Tester",
	"Greed Roll - 55 for " .. THUNDERFURY .. " by Brenna-OtherRealm",
}) do
	M.ApplyLine(tally, parse(msg))
end

local counts = M.TallyCounts(tally)
check(counts.need == 2 and counts.greed == 1 and counts.transmog == 1 and counts.pass == 1 and counts.disenchant == nil, "counts per choice")
check(M.TallyResult(tally) == nil, "no result while the roll is open")

local needers = M.TallyNames(tally, { need = true })
check(#needers == 2 and needers[1].name == "Aldric" and needers[1].roll == 87 and needers[2].name == "Tester" and needers[2].roll == 12, "Need list sorted by roll, highest first")

local greedy = M.TallyNames(tally, { greed = true, transmog = true })
check(#greedy == 2 and greedy[1].name == "Brenna-OtherRealm" and greedy[1].roll == 55 and greedy[2].name == "Corvin", "Greed and Transmog share a list, unrolled last")

M.ApplyLine(tally, parse(HL .. "Aldric won: " .. THUNDERFURY))
local winner = M.TallyResult(tally)
check(type(winner) == "table" and winner.name == "Aldric" and winner.roll == 87, "the winner with their roll")

-- A roll line for a player whose pick line was missed still counts the pick.
local late = M.NewTally()
M.ApplyLine(late, parse("Greed Roll - 9 for " .. ROBE .. " by Fenrick"))
check(late.players.Fenrick.choice == "greed" and late.players.Fenrick.roll == 9, "a roll line alone gives the pick and the roll")

local passed = M.NewTally()
M.ApplyLine(passed, parse(HL .. "Everyone passed on: " .. ROBE))
check(M.TallyResult(passed) == "allpassed", "everyone passed is a result")

-- Loot History

local hist = M.NewTally()
M.ApplyLine(hist, parse("Brenna has selected Disenchant for: " .. ROBE))
local applied = M.ApplyHistory(hist, {
	itemHyperlink = ROBE,
	rollInfos = {
		{ playerName = "Aldric", playerClass = "WARRIOR", state = 0, roll = 77, isWinner = true },
		{ playerName = "Brenna", playerClass = "PRIEST", state = 3, roll = 40 },
		{ playerName = "Corvin", playerClass = "MAGE", state = 1, roll = 20 },
		{ playerName = "Dagny", playerClass = "HUNTER", state = 4 },
		{ playerName = "SomeoneElse", playerClass = "ROGUE", state = 5 },
		{ playerName = "Ignored", isSelf = true, playerClass = "WARRIOR", state = 2 },
	},
	allPassed = false,
}, "Tester")
check(applied, "a history record is applied")
check(hist.players.Aldric.choice == "need" and hist.players.Aldric.roll == 77 and hist.players.Aldric.class == "WARRIOR", "history gives pick, roll and class")
check(hist.players.Corvin.choice == "need", "an off spec Need counts as Need")
check(hist.players.Brenna.choice == "disenchant" and hist.players.Brenna.roll == 40, "a Disenchant pick from chat is not turned into Greed by the history")
check(hist.players.Dagny and hist.players.Dagny.choice == nil, "someone still choosing has no pick")
check(hist.players.Tester and hist.players.Tester.choice == "transmog" and hist.players.Ignored == nil, "your own record is filed under your name")
check(hist.winner == "Aldric", "the history's winner")
check(M.TallyCounts(hist).need == 2, "history counts")

-- Secret fields are skipped, not compared.
local guarded = M.NewTally()
M.ApplyHistory(guarded, { rollInfos = { { playerName = "SECRETNAME", state = 0 }, { playerName = "Elowen", state = 999, roll = 999 } } }, "Tester")
check(guarded.players.SECRETNAME == nil and guarded.players.Elowen and guarded.players.Elowen.choice == nil and guarded.players.Elowen.roll == nil, "secret names, states and rolls are left out")
check(M.ApplyHistory(M.NewTally(), nil, "Tester") == false and M.ApplyHistory(M.NewTally(), {}, "Tester") == false, "no record, nothing applied")

local allPassedHist = M.NewTally()
M.ApplyHistory(allPassedHist, { rollInfos = {}, allPassed = true }, "Tester")
check(M.TallyResult(allPassedHist) == "allpassed", "the history's all passed")

-- Matching rows

check(M.SameItem(THUNDERFURY, THUNDERFURY_OTHER), "links that differ in extra fields are the same item")
check(not M.SameItem(THUNDERFURY, ROBE) and not M.SameItem(nil, ROBE), "different items are not")

-- Two copies of the same robe up at once, and one sword.
local rowA = { link = ROBE, tally = M.NewTally() }
local rowB = { link = ROBE, tally = M.NewTally() }
local rowSword = { link = THUNDERFURY, tally = M.NewTally() }
local fakeRow = { link = ROBE, tally = M.NewTally(), fake = true }
local list = { fakeRow, rowA, rowB, rowSword }

local pick = parse(HL .. "Aldric has selected Need for: " .. ROBE)
check(M.FindRowForLine(list, pick) == rowA, "the oldest copy takes a first pick, test rows never")
M.ApplyLine(rowA.tally, pick)
check(M.FindRowForLine(list, pick) == rowB, "the same player's second pick goes to the other copy")
M.ApplyLine(rowB.tally, pick)
check(M.FindRowForLine(list, pick) == rowA, "with nothing new anywhere, the oldest copy")

local roll = parse("Need Roll - 50 for " .. ROBE .. " by Aldric")
check(M.FindRowForLine(list, roll) == rowA, "a roll goes to the oldest copy without that player's roll")
M.ApplyLine(rowA.tally, roll)
check(M.FindRowForLine(list, roll) == rowB, "the next roll by the same player to the next copy")

local won = parse(HL .. "Aldric won: " .. ROBE)
M.ApplyLine(M.FindRowForLine(list, won).tally, won)
check(rowA.tally.winner == "Aldric" and rowB.tally.winner == nil, "the first win settles the oldest copy")
check(M.FindRowForLine(list, won) == rowB, "the second win goes to the open copy")
check(M.FindRowForLine(list, parse(HL .. "Aldric has selected Need for: " .. THUNDERFURY)) == rowSword, "another item finds its own row")
check(M.FindRowForLine({ fakeRow }, pick) == nil, "no real row, no match")

check(M.FindRowForDrop(list, "1:1", ROBE) == rowA and rowA.dropKey == "1:1", "a drop binds to the oldest unbound copy")
check(M.FindRowForDrop(list, "1:2", ROBE) == rowB and rowB.dropKey == "1:2", "the next drop of that item to the next copy")
check(M.FindRowForDrop(list, "1:1", ROBE) == rowA, "a bound drop keeps its row")
check(M.FindRowForDrop(list, "1:3", ROBE) == nil, "a third drop of a two-copy item has no row")

check(M.ShortName("Brenna-OtherRealm") == "Brenna" and M.ShortName("Aldric") == "Aldric", "short names drop the realm")
