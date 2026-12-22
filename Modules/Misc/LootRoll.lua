--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/LootRoll.lua
	Purpose:
		Compact group loot rolls. One slim row per roll: the item icon, its name in
		its quality colour, the time left as the row's fill, and Need, Greed and
		Pass buttons on the right (Transmog in place of Greed when the game offers
		it, Disenchant only when it is allowed). Rows stack from a mover.

		The game's own roll frames are left running so its bookkeeping stays
		intact (the queue past four rolls, the bind on pickup confirm, cancels).
		They are only made invisible and unclickable. Their container is a managed
		bottom frame, so it is never reparented or resized from here, which would
		run the managed layout under our taint.

		Rolling calls RollOnLoot, the same call the game's buttons make. A row
		stays up until the game cancels the roll, so declining the bind on pickup
		confirm leaves the roll open, as it does on the stock frames.

		The group's side of each roll (Roll Results): who picked Need, Greed,
		Transmog, Disenchant or Pass, as a count on each button and the names,
		class coloured with their roll numbers, in the button's tooltip, then the
		winner where the BoP tag sits. Two sources, both event driven and read
		only while a row is up:
			- the game's loot chat lines (CHAT_MSG_LOOT). Their patterns are built
			  from the client's own LOOT_ROLL_* strings, so every language reads
			  the same way, positional (%2$s) forms included.
			- the Loot History (LOOT_HISTORY_UPDATE_DROP, C_LootHistory), which
			  lists every player's pick, roll and the winner for a drop.
		The game cancels your roll once you have picked, while the others are
		still choosing. With results on, the row then stays, its buttons shut,
		until the winner is known or its time has run out.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("LootRoll")

local _G = _G
local format = string.format
local ipairs = ipairs
local max = math.max
local next = next
local select = select
local sort = table.sort
local tonumber = tonumber
local tostring = tostring
local type = type
local tconcat = table.concat
local tinsert = table.insert
local tremove = table.remove

local CreateFrame = CreateFrame
local GetNumGroupMembers = GetNumGroupMembers
local GetTime = GetTime
local IsInRaid = IsInRaid
local UnitClass = UnitClass
local UnitName = UnitName
local GetInventoryItemLink = GetInventoryItemLink
local C_Timer = C_Timer
local GameTooltip = GameTooltip
local UIParent = UIParent
local GetLootRollItemInfo = GetLootRollItemInfo
local GetLootRollItemLink = GetLootRollItemLink
local GetLootRollTimeLeft = GetLootRollTimeLeft
local GetActiveLootRollIDs = GetActiveLootRollIDs
local RollOnLoot = RollOnLoot
local HandleModifiedItemClick = HandleModifiedItemClick
local IsModifiedClick = IsModifiedClick
local CursorUpdate = CursorUpdate
local ResetCursor = ResetCursor
local GetItemQualityColor = C_Item and C_Item.GetItemQualityColor
local GetDetailedItemLevelInfo = C_Item and C_Item.GetDetailedItemLevelInfo
local GetItemInfo = C_Item.GetItemInfo
local IsEquippableItem = C_Item.IsEquippableItem
local Item = Item
local C_Loot = C_Loot
local C_LootHistory = C_LootHistory
local C_EventUtils = C_EventUtils

local IsSecret = K.IsSecret

-- Roll types as RollOnLoot takes them.
local PASS, NEED, GREED, DISENCHANT, TRANSMOG = 0, 1, 2, 3, 4

-- Art per roll type. The atlases are the ones the game's own Forever roll frame
-- uses. Disenchant has no atlas there, so it uses the older button file and is
-- only shown on rolls that allow it.
local BUTTON_ART = {
	[NEED] = { atlas = "lootroll-toast-icon-need-up", highlight = "lootroll-toast-icon-need-highlight", tip = _G.NEED },
	[GREED] = { atlas = "lootroll-toast-icon-greed-up", highlight = "lootroll-toast-icon-greed-highlight", tip = _G.GREED },
	[TRANSMOG] = { atlas = "lootroll-toast-icon-transmog-up", highlight = "lootroll-toast-icon-transmog-highlight", tip = _G.TRANSMOGRIFICATION },
	[DISENCHANT] = { file = "Interface\\Buttons\\UI-GroupLoot-DE-Up", highlight = "Interface\\Buttons\\UI-GroupLoot-DE-Highlight", tip = _G.ROLL_DISENCHANT },
	[PASS] = { atlas = "lootroll-toast-icon-pass-up", highlight = "lootroll-toast-icon-pass-highlight", tip = _G.PASS },
}

-- How often a row redraws its timer. The fill only needs to look smooth.
local TIMER_STEP = 0.05

-- With results on: seconds a row stays up once its winner shows, after your
-- own roll is over, and seconds past its timer a row waits for a result that
-- never comes (lines the client does not send, or a group that broke up).
local RESULT_HOLD = 5
local RESULT_WAIT = 10

local anchor
local rows = {} -- active rows in display order
local pool = {} -- hidden rows ready for reuse
local nextSerial = 0 -- tells a reused row from the roll a timer was set for

local function QualityColor(quality)
	if not IsSecret(quality) and quality and GetItemQualityColor then
		local r, g, b = GetItemQualityColor(quality)
		if r then
			return r, g, b
		end
	end
	return 1, 1, 1
end

-- ---------------------------------------------------------------------------
-- Roll results: what the group picked (pure, exposed on the module for tests)
-- ---------------------------------------------------------------------------

-- Choices a button counts. Greed and Transmog share one: each player gets one
-- or the other from the game, by whether they know the appearance, so a row's
-- Greed button also counts the group's Transmog picks and the other way round.
local BUTTON_CHOICES = {
	[NEED] = { need = true },
	[GREED] = { greed = true, transmog = true },
	[TRANSMOG] = { greed = true, transmog = true },
	[DISENCHANT] = { disenchant = true },
	[PASS] = { pass = true },
}

local CHOICE_LABEL = {
	need = _G.NEED,
	greed = _G.GREED,
	transmog = _G.TRANSMOGRIFICATION,
	disenchant = _G.ROLL_DISENCHANT,
	pass = _G.PASS,
}

-- The client's loot roll chat strings. What a line means is read from the
-- string's name: ROLLED_ lines carry a roll number, WON lines a winner,
-- ALL_PASSED ends the roll, the rest are picks; _SELF and YOU_ lines are about
-- you. A string this client does not have is skipped.
local CHAT_STRINGS = {
	"LOOT_ROLL_NEED",
	"LOOT_ROLL_NEED_SELF",
	"LOOT_ROLL_GREED",
	"LOOT_ROLL_GREED_SELF",
	"LOOT_ROLL_DISENCHANT",
	"LOOT_ROLL_DISENCHANT_SELF",
	"LOOT_ROLL_TRANSMOG",
	"LOOT_ROLL_TRANSMOG_SELF",
	"LOOT_ROLL_PASSED",
	"LOOT_ROLL_PASSED_SELF",
	"LOOT_ROLL_PASSED_AUTO",
	"LOOT_ROLL_PASSED_AUTO_FEMALE",
	"LOOT_ROLL_PASSED_SELF_AUTO",
	"LOOT_ROLL_ROLLED_NEED",
	"LOOT_ROLL_ROLLED_NEED_ROLE_BONUS",
	"LOOT_ROLL_ROLLED_GREED",
	"LOOT_ROLL_ROLLED_DE",
	"LOOT_ROLL_ROLLED_TRANSMOG",
	"LOOT_ROLL_WON",
	"LOOT_ROLL_YOU_WON",
	"LOOT_ROLL_WON_NO_SPAM_NEED",
	"LOOT_ROLL_WON_NO_SPAM_GREED",
	"LOOT_ROLL_WON_NO_SPAM_DE",
	"LOOT_ROLL_WON_NO_SPAM_TRANSMOG",
	"LOOT_ROLL_YOU_WON_NO_SPAM_NEED",
	"LOOT_ROLL_YOU_WON_NO_SPAM_GREED",
	"LOOT_ROLL_YOU_WON_NO_SPAM_DE",
	"LOOT_ROLL_YOU_WON_NO_SPAM_TRANSMOG",
	"LOOT_ROLL_ALL_PASSED",
}

local function Classify(key)
	local kind = "pick"
	if key:find("ALL_PASSED", 1, true) then
		kind = "allpassed"
	elseif key:find("_WON", 1, true) then
		kind = "won"
	elseif key:find("_ROLLED_", 1, true) then
		kind = "roll"
	end
	local choice
	if kind ~= "allpassed" then
		if key:find("NEED", 1, true) then
			choice = "need"
		elseif key:find("GREED", 1, true) then
			choice = "greed"
		elseif key:find("TRANSMOG", 1, true) then
			choice = "transmog"
		elseif key:find("DISENCHANT", 1, true) or key:find("_DE$") then
			choice = "disenchant"
		elseif key:find("PASSED", 1, true) then
			choice = "pass"
		end
	end
	local mine = key:find("_SELF", 1, true) or key:find("YOU_", 1, true)
	return kind, choice, mine and true or false
end

-- A format string ("%s has selected Need for: %s") as an anchored Lua pattern.
-- slots[n] says what the n-th capture is: its argument number, so a language
-- that reorders them (%2$s) still reads right, and whether it is a number. A
-- hyperlink inside the format (the Loot History link at the start of most of
-- these) matches any link and captures nothing. Also returns how much literal
-- text the format has, to try the most specific forms first.
function Module.CompileFormat(fmt)
	if type(fmt) ~= "string" or IsSecret(fmt) or fmt == "" then
		return nil
	end
	local out, slots = { "^" }, {}
	local pos, len, nextArg, literal = 1, #fmt, 1, 0
	while pos <= len do
		local c = fmt:sub(pos, pos)
		if fmt:sub(pos, pos + 1) == "|H" then
			local textStart = fmt:find("|h", pos + 2, true)
			local stop = textStart and fmt:find("|h", textStart + 2, true)
			if not stop then
				return nil
			end
			-- Its unnumbered holes still use up argument numbers.
			for spec in fmt:sub(pos, stop + 1):gmatch("%%(%d*%$?)[sd]") do
				if not spec:find("$", 1, true) then
					nextArg = nextArg + 1
				end
			end
			out[#out + 1] = "|H.-|h.-|h"
			pos = stop + 2
		elseif c == "%" then
			local digits, dollar, conv = fmt:match("^%%(%d*)(%$?)([sd%%])", pos)
			if not conv then
				return nil
			end
			if conv == "%" then
				out[#out + 1] = "%%"
				literal = literal + 1
			else
				local arg
				if dollar == "$" and digits ~= "" then
					arg = tonumber(digits)
				else
					arg = nextArg
					nextArg = nextArg + 1
				end
				out[#out + 1] = conv == "d" and "(%d+)" or "(.-)"
				slots[#slots + 1] = { arg = arg, number = conv == "d" }
			end
			pos = pos + 2 + #digits + #dollar
		else
			out[#out + 1] = c:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
			literal = literal + 1
			pos = pos + 1
		end
	end
	out[#out + 1] = "$"
	return tconcat(out), slots, literal
end

local matchers

-- Build (or rebuild) the line readers from the client's strings.
function Module.BuildMatchers()
	local list = {}
	for _, key in ipairs(CHAT_STRINGS) do
		local pattern, slots, literal = Module.CompileFormat(_G[key])
		if pattern then
			local kind, choice, mine = Classify(key)
			list[#list + 1] = { key = key, pattern = pattern, slots = slots, literal = literal, kind = kind, choice = choice, mine = mine }
		end
	end
	-- Longest literal text first, so "You won: x" is not read as "%s won: x"
	-- by a player called You, nor an automatic pass as a plain one.
	sort(list, function(a, b)
		if a.literal ~= b.literal then
			return a.literal > b.literal
		end
		return a.key < b.key
	end)
	matchers = list
	return list
end

-- One loot chat line, read: { kind, choice, name, link, roll }, or nil when it
-- is not a roll line (or is secret). me is your own name, for the _SELF lines.
-- The item is the capture holding a link, the roll the number with the lowest
-- argument number, the player the other text.
function Module.ParseLootLine(msg, me)
	if IsSecret(msg) or type(msg) ~= "string" or not msg:find("|H", 1, true) then
		return nil
	end
	for _, form in ipairs(matchers or Module.BuildMatchers()) do
		-- find first, so the captures table is only built for the one form that
		-- matches and not for each of the thirty or so tried on every loot line.
		local caps = msg:find(form.pattern) and { msg:match(form.pattern) }
		if caps and caps[1] then
			local link, name, roll, nameArg, rollArg
			for index, slot in ipairs(form.slots) do
				local value = caps[index]
				if slot.number then
					if not rollArg or slot.arg < rollArg then
						roll, rollArg = tonumber(value), slot.arg
					end
				elseif value:find("|H", 1, true) then
					link = link or value
				elseif not nameArg or slot.arg < nameArg then
					name, nameArg = value, slot.arg
				end
			end
			if form.mine then
				name = me
			end
			local named = form.kind == "allpassed" or (type(name) == "string" and name ~= "" and not name:find("|", 1, true))
			if link and named then
				return { kind = form.kind, choice = form.choice, name = name, link = link, roll = roll }
			end
		end
	end
end

-- Chat names carry a realm for players from another one, the history may not.
local function ShortName(name)
	return name:match("^([^%-]+)") or name
end
Module.ShortName = ShortName

function Module.NewTally()
	return { players = {}, order = {} }
end

local function Entry(tally, name)
	local key = ShortName(name)
	local entry = tally.players[key]
	if not entry then
		entry = { name = name, key = key }
		tally.players[key] = entry
		tally.order[#tally.order + 1] = key
	end
	return entry
end

-- Add a parsed chat line to a roll's tally.
function Module.ApplyLine(tally, line)
	if line.kind == "allpassed" then
		tally.allPassed = true
		return
	end
	local entry = Entry(tally, line.name)
	if line.kind == "pick" then
		entry.choice = line.choice
	elseif line.kind == "roll" then
		entry.roll = line.roll or entry.roll
		entry.choice = entry.choice or line.choice
	elseif line.kind == "won" then
		tally.winner = entry.key
		entry.roll = entry.roll or line.roll
		entry.choice = entry.choice or line.choice
	end
end

local historyChoices

-- Enum.EncounterLootDropRollState to our choices. NoRoll is someone still
-- choosing. The numbers are the documented ones, used if the enum is missing.
local function HistoryChoices()
	if not historyChoices then
		local enum = _G.Enum and _G.Enum.EncounterLootDropRollState
		local function value(name, default)
			local v = type(enum) == "table" and rawget(enum, name)
			return type(v) == "number" and v or default
		end
		historyChoices = {
			[value("NeedMainSpec", 0)] = "need",
			[value("NeedOffSpec", 1)] = "need",
			[value("Transmog", 2)] = "transmog",
			[value("Greed", 3)] = "greed",
			[value("Pass", 5)] = "pass",
		}
	end
	return historyChoices
end

local function Plain(value)
	if IsSecret(value) then
		return nil
	end
	return value
end

-- Add a Loot History record (C_LootHistory.GetSortedInfoForDrop) to a roll's
-- tally. Secret fields are skipped. The history has no Disenchant state, so a
-- Disenchant pick read from chat is not turned back into Greed.
function Module.ApplyHistory(tally, info, me)
	if type(info) ~= "table" or type(info.rollInfos) ~= "table" then
		return false
	end
	local choices = HistoryChoices()
	for _, rollInfo in ipairs(info.rollInfos) do
		if type(rollInfo) == "table" then
			local name = Plain(rollInfo.isSelf) == true and me or Plain(rollInfo.playerName)
			if type(name) == "string" and name ~= "" then
				local entry = Entry(tally, name)
				local choice = choices[Plain(rollInfo.state) or -1]
				if choice and not (choice == "greed" and entry.choice == "disenchant") then
					entry.choice = choice
				end
				local roll = Plain(rollInfo.roll)
				if type(roll) == "number" then
					entry.roll = roll
				end
				local class = Plain(rollInfo.playerClass)
				if type(class) == "string" and class ~= "" then
					entry.class = class
				end
				if Plain(rollInfo.isWinner) == true then
					tally.winner = entry.key
				end
			end
		end
	end
	local winner = type(info.winner) == "table" and info.winner
	if winner then
		local name = Plain(winner.isSelf) == true and me or Plain(winner.playerName)
		if type(name) == "string" and name ~= "" then
			tally.winner = Entry(tally, name).key
		end
	end
	if Plain(info.allPassed) == true then
		tally.allPassed = true
	end
	return true
end

function Module.TallyCounts(tally)
	local counts = {}
	for _, key in ipairs(tally.order) do
		local choice = tally.players[key].choice
		if choice then
			counts[choice] = (counts[choice] or 0) + 1
		end
	end
	return counts
end

-- The players whose pick is in the set, highest roll first, then by name.
function Module.TallyNames(tally, set)
	local list = {}
	for _, key in ipairs(tally.order) do
		local entry = tally.players[key]
		if entry.choice and set[entry.choice] then
			list[#list + 1] = entry
		end
	end
	sort(list, function(a, b)
		local ra, rb = a.roll or -1, b.roll or -1
		if ra ~= rb then
			return ra > rb
		end
		return a.name < b.name
	end)
	return list
end

-- The winner's entry, "allpassed", or nil while the roll is open.
function Module.TallyResult(tally)
	if tally.winner then
		return tally.players[tally.winner]
	end
	if tally.allPassed then
		return "allpassed"
	end
end

local function ItemID(link)
	return type(link) == "string" and tonumber(link:match("item:(%-?%d+)")) or nil
end

-- The same item: the same link, or the same item id when the two links differ
-- in their extra fields (level, spec), which the chat and the roll API can.
function Module.SameItem(a, b)
	if IsSecret(a) or IsSecret(b) or not (a and b) then
		return false
	end
	if a == b then
		return true
	end
	local id = ItemID(a)
	return id ~= nil and id == ItemID(b)
end

-- Would this line tell the row something it does not know yet?
local function IsNews(tally, line)
	if line.kind == "won" or line.kind == "allpassed" then
		return not (tally.winner or tally.allPassed)
	end
	local entry = tally.players[ShortName(line.name)]
	if line.kind == "roll" then
		return not (entry and entry.roll)
	end
	return not (entry and entry.choice)
end

-- The row a chat line is about. Nothing in a line ties it to a roll id, so
-- with two copies of one item up, the oldest copy the line is news to takes it.
function Module.FindRowForLine(list, line)
	local first
	for _, row in ipairs(list) do
		if row.tally and not row.fake and Module.SameItem(row.link, line.link) then
			first = first or row
			if IsNews(row.tally, line) then
				return row
			end
		end
	end
	return first
end

-- The row a Loot History drop is about. A drop is tied to the oldest row of
-- its item not tied to another drop yet, and stays tied to it.
-- Drops whose row has gone stay out, or a late update of one would name its winner
-- on a second copy still being rolled for.
local doneDrops = {}

function Module.FindRowForDrop(list, dropKey, link)
	if doneDrops[dropKey] then
		return nil
	end
	for _, row in ipairs(list) do
		if row.dropKey == dropKey then
			return row
		end
	end
	for _, row in ipairs(list) do
		if row.tally and not row.fake and not row.dropKey and Module.SameItem(row.link, link) then
			row.dropKey = dropKey
			return row
		end
	end
end

-- The class of a group member, for names that come from chat without one.
local function GroupClass(name)
	local short = ShortName(name)
	local function Check(unit)
		local unitName, surname = UnitName(unit)
		-- Chat on Forever gives "First Surname".
		if not IsSecret(unitName) and unitName and (unitName == short or (not IsSecret(surname) and surname and unitName .. " " .. surname == short)) then
			local _, class = UnitClass(unit)
			if not IsSecret(class) and class then
				return class
			end
		end
	end
	local found = Check("player")
	if found then
		return found
	end
	local count = GetNumGroupMembers and GetNumGroupMembers() or 0
	if IsSecret(count) then
		return nil
	end
	local prefix = IsInRaid() and "raid" or "party"
	for index = 1, count do
		found = Check(prefix .. index)
		if found then
			return found
		end
	end
end

local function NameText(entry)
	if entry.class == nil then
		entry.class = GroupClass(entry.name) or false
	end
	return K.ClassColorText(entry.class or nil, entry.name)
end

local WINNER_MARK = "|A:lootroll-icon-checkmark:12:12|a"

-- ---------------------------------------------------------------------------
-- Layout
-- ---------------------------------------------------------------------------

-- Rows grow away from the screen edge the mover is nearest, so the column never
-- runs off screen.
local function Layout()
	local spacing = 6
	local y = anchor:GetCenter() and select(2, anchor:GetCenter()) or 0
	local growDown = y > UIParent:GetHeight() / 2
	for index, row in ipairs(rows) do
		row:ClearAllPoints()
		local offset = (index - 1) * (row:GetHeight() + spacing)
		if growDown then
			row:SetPoint("TOP", anchor, "TOP", 0, -offset)
		else
			row:SetPoint("BOTTOM", anchor, "BOTTOM", 0, offset)
		end
	end
	K.LootRollActive = #rows > 0
end

-- ---------------------------------------------------------------------------
-- Row scripts
-- ---------------------------------------------------------------------------

local function IconEnter(icon)
	local row = icon:GetParent()
	GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
	-- The roll id of a shut row is no longer the game's.
	if row.link and (row.fake or row.closed) then
		GameTooltip:SetHyperlink(row.link)
	else
		GameTooltip:SetLootRollItem(row.rollID)
	end
	CursorUpdate(icon)
end

local function IconLeave()
	GameTooltip:Hide()
	ResetCursor()
end

local function IconClick(icon)
	local row = icon:GetParent()
	if IsModifiedClick() and row.link then
		HandleModifiedItemClick(row.link)
	end
end

-- The group members who picked this button's choice, with their rolls. Greed
-- and Transmog share a button, so a mixed list names the other choice.
local function AddPickers(row, rollType)
	local set = BUTTON_CHOICES[rollType]
	local list = Module.TallyNames(row.tally, set)
	if #list == 0 then
		return
	end
	local labelOther = set.greed and set.transmog
	local shown = rollType == TRANSMOG and "transmog" or (rollType == GREED and "greed")
	GameTooltip:AddLine(" ")
	for _, entry in ipairs(list) do
		local left = NameText(entry)
		if labelOther and entry.choice ~= shown and CHOICE_LABEL[entry.choice] then
			left = left .. " |cff999999(" .. CHOICE_LABEL[entry.choice] .. ")|r"
		end
		local right = entry.roll and tostring(entry.roll) or ""
		if row.tally.winner == entry.key then
			right = WINNER_MARK .. " " .. right
		end
		GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
	end
end

local function ButtonEnter(button)
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	GameTooltip:SetText(button.tip)
	if button.reason then
		GameTooltip:AddLine(button.reason, K.Colors.negative[1], K.Colors.negative[2], K.Colors.negative[3], true)
	end
	local row = button:GetParent():GetParent()
	if row.tally then
		AddPickers(row, button.rollType)
	end
	GameTooltip:Show()
end

local function ButtonLeave()
	GameTooltip:Hide()
end

local function ButtonClick(button)
	-- Buttons are parented to the timer bar, so the row is one level further up.
	local row = button:GetParent():GetParent()
	-- A shut row waits for its result; its roll id is no longer the game's.
	if row.closed then
		return
	end
	if row.fake then
		K.Print(format(L["Test roll: %s clicked."], tostring(button.tip)))
		return
	end
	if row.rollID then
		RollOnLoot(row.rollID, button.rollType)
	end
end

local function RowUpdate(row, elapsed)
	row.elapsed = row.elapsed + elapsed
	if row.elapsed < TIMER_STEP then
		return
	end
	row.elapsed = 0
	local left
	if row.fake then
		-- Roll times are in milliseconds, as the game reports them.
		row.fakeLeft = row.fakeLeft - TIMER_STEP * 1000
		left = row.fakeLeft > 0 and row.fakeLeft or 0
	elseif row.closed then
		-- The game has let go of this roll id, so run the clock it last gave.
		left = max(((row.endsAt or 0) - GetTime()) * 1000, 0)
	else
		left = GetLootRollTimeLeft(row.rollID)
		if IsSecret(left) or not left then
			return
		end
		row.endsAt = GetTime() + left / 1000
	end
	row.timer:SetValue(left)
	-- An empty bar has no edge to mark.
	row.spark:SetShown(left > 0)
end

-- ---------------------------------------------------------------------------
-- Row factory
-- ---------------------------------------------------------------------------

local function CreateRollButton(row, rollType)
	local art = BUTTON_ART[rollType]
	local button = CreateFrame("Button", nil, row)
	button:SetMotionScriptsWhileDisabled(true)
	if art.atlas then
		button:SetNormalAtlas(art.atlas)
		button:SetHighlightAtlas(art.highlight, "ADD")
	else
		button:SetNormalTexture(art.file)
		button:SetHighlightTexture(art.highlight, "ADD")
	end
	button.rollType = rollType
	button.tip = art.tip
	-- How many in the group picked this, once anyone has.
	local count = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(count, 10, K.FontOutlineStyle())
	count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 2, -1)
	button.count = count
	button:SetScript("OnEnter", ButtonEnter)
	button:SetScript("OnLeave", ButtonLeave)
	button:SetScript("OnClick", ButtonClick)
	return button
end

local function SizeRow(row)
	local width, height = C.Loot.RollWidth, C.Loot.RollHeight
	row:SetSize(width, height)
	row.icon:SetSize(height, height)
	K.SetSpark(row.spark, height, true)
	for _, button in next, row.buttons do
		button:SetSize(height - 4, height - 4)
	end
end

local function CreateRow()
	local row = CreateFrame("Frame", nil, UIParent)
	row:SetFrameStrata("MEDIUM")
	row:Hide()

	local icon = CreateFrame("Button", nil, row)
	icon:SetPoint("LEFT", row, "LEFT")
	icon.texture = icon:CreateTexture(nil, "ARTWORK")
	icon.texture:SetAllPoints()
	icon.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	K.CreateBorder(icon)
	icon:SetScript("OnEnter", IconEnter)
	icon:SetScript("OnLeave", IconLeave)
	icon:SetScript("OnClick", IconClick)
	row.icon = icon

	local count = icon:CreateFontString(nil, "OVERLAY")
	K.SetFont(count, 11, K.FontOutlineStyle())
	count:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
	row.count = count

	-- Item level in the top left corner, where the character slots show it.
	local level = icon:CreateFontString(nil, "OVERLAY")
	K.SetFont(level, 10, K.FontOutlineStyle())
	level:SetPoint("TOPLEFT", icon, "TOPLEFT", 1, -1)
	row.level = level

	-- The time left fills the bar, drained from the right as the roll runs out.
	local timer = CreateFrame("StatusBar", nil, row)
	timer:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, 0)
	timer:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT")
	timer:SetStatusBarTexture(K.GetTexture(C.Unitframe and C.Unitframe.Texture or "KkthnxUI"))
	K.CreateGradientBackground(timer, 0.95)
	K.CreateBorder(timer)
	row.timer = timer

	-- The UI's own spark rides the edge of the fill, as on the cast bars. It sits
	-- on top of the fill but under the item name, so it never cuts through text.
	local spark = timer:CreateTexture(nil, "ARTWORK", nil, 7)
	spark:SetPoint("CENTER", timer:GetStatusBarTexture(), "RIGHT", 0, 0)
	row.spark = spark

	-- Buttons sit on the bar's right end, right to left, so the name keeps the rest.
	row.buttons = {}
	local previous
	for _, rollType in ipairs({ PASS, DISENCHANT, GREED, TRANSMOG, NEED }) do
		local button = CreateRollButton(row, rollType)
		button:SetParent(timer)
		button:SetFrameLevel(timer:GetFrameLevel() + 2)
		row.buttons[rollType] = button
		if rollType ~= TRANSMOG then
			if previous then
				button:SetPoint("RIGHT", previous, "LEFT", -2, 0)
			else
				button:SetPoint("RIGHT", timer, "RIGHT", -3, 0)
			end
			previous = button
		end
	end
	-- Transmog takes Greed's place, the game never offers both.
	row.buttons[TRANSMOG]:SetPoint("CENTER", row.buttons[GREED], "CENTER")

	local bind = timer:CreateFontString(nil, "OVERLAY")
	K.SetFont(bind, 11, K.FontOutlineStyle())
	bind:SetPoint("RIGHT", row.buttons[NEED], "LEFT", -4, 0)
	row.bind = bind

	local name = timer:CreateFontString(nil, "OVERLAY")
	K.SetFont(name, 12, K.FontOutlineStyle())
	name:SetPoint("LEFT", timer, "LEFT", 4, 0)
	name:SetPoint("RIGHT", bind, "LEFT", -4, 0)
	name:SetJustifyH("LEFT")
	name:SetWordWrap(false)
	row.name = name

	SizeRow(row)
	row:SetScript("OnUpdate", RowUpdate)
	return row
end

-- Rows on screen and rows waiting to be reused both take the new size.
local function ApplyNow()
	for _, row in ipairs(rows) do
		SizeRow(row)
	end
	for _, row in ipairs(pool) do
		SizeRow(row)
	end
	local width, height = C.Loot.RollWidth, C.Loot.RollHeight
	anchor:SetSize(width, height)
	if anchor.KKUI_Mover then
		anchor.KKUI_Mover:SetSize(width, height)
	end
	Layout()
end

-- Called by the options after a change. A slider calls this on every step, so
-- a burst is applied once a frame.
function Module:ApplySettings()
	if anchor then
		K.Coalesce("LootRoll.Settings", 0, ApplyNow)
	end
end

-- ---------------------------------------------------------------------------
-- Roll lifecycle
-- ---------------------------------------------------------------------------

local function SetButton(button, allowed, reason)
	button:Show()
	button:SetEnabled(allowed and true or false)
	button:SetAlpha(allowed and 1 or 0.35)
	local normal = button:GetNormalTexture()
	if normal then
		normal:SetDesaturated(not allowed)
	end
	button.reason = (not allowed and reason) and _G["LOOT_ROLL_INELIGIBLE_REASON" .. reason] or nil
end

local function FindRow(rollID)
	for index, row in ipairs(rows) do
		if row.rollID == rollID then
			return row, index
		end
	end
end

local function ReleaseRow(index)
	local row = tremove(rows, index)
	row:Hide()
	row.rollID = nil
	row.link = nil
	row.fake = nil
	row.serial = nil
	row.tally = nil
	if #rows == 0 then
		wipe(doneDrops)
	elseif row.dropKey then
		doneDrops[row.dropKey] = true
	end
	row.dropKey = nil
	row.closed = nil
	row.holding = nil
	if GameTooltip:IsOwned(row.icon) then
		GameTooltip:Hide()
	end
	tinsert(pool, row)
end

local function ResultsOn()
	return C.Loot.RollResults ~= false
end

-- With the surname, since the roll lines in chat carry it. The first name alone
-- would file your own roll under a second player.
local function Me()
	local name = UnitName("player")
	return (not IsSecret(name) and name) and K.PlayerFullName() or nil
end

local function IndexOf(row)
	for index, active in ipairs(rows) do
		if active == row then
			return index
		end
	end
end

-- Take a row down after a delay, unless it was reused for another roll by then.
local function ReleaseLater(row, delay)
	local serial = row.serial
	C_Timer.After(delay, function()
		if row.serial ~= serial then
			return
		end
		local index = IndexOf(row)
		if index then
			ReleaseRow(index)
			Layout()
		end
	end)
end

-- Counts on the buttons, the winner where the BoP tag sits, and on a row whose
-- roll is over for you, your own pick lit and the rest dimmed.
local function RefreshResults(row)
	local tally = row.tally
	if not tally then
		return
	end
	local counts = Module.TallyCounts(tally)
	local mine = Me() and tally.players[ShortName(Me())]
	local picked = mine and mine.choice
	for rollType, button in next, row.buttons do
		local count = 0
		for choice in next, BUTTON_CHOICES[rollType] do
			count = count + (counts[choice] or 0)
		end
		button.count:SetText(count > 0 and count or "")
		if row.closed and button:IsShown() then
			local lit = picked and BUTTON_CHOICES[rollType][picked]
			button:SetAlpha(lit and 1 or 0.35)
			local normal = button:GetNormalTexture()
			if normal then
				normal:SetDesaturated(not lit)
			end
		end
	end

	local result = Module.TallyResult(tally)
	if result == "allpassed" then
		row.bind:SetText(L["All passed"])
		row.bind:SetTextColor(0.6, 0.6, 0.6)
	elseif result then
		row.bind:SetText(WINNER_MARK .. NameText(result) .. (result.roll and (" " .. result.roll) or ""))
		row.bind:SetTextColor(1, 1, 1)
	end
	if result and row.closed and not row.holding and not row.fake then
		row.holding = true
		ReleaseLater(row, RESULT_HOLD)
	end
end

-- The game is done with this roll for you (you picked, or it ran out), but the
-- group may still be choosing. Shut the buttons and wait for the result.
local function ShutRow(row)
	row.closed = true
	for _, button in next, row.buttons do
		button:SetEnabled(false)
	end
	RefreshResults(row)
	if not row.holding then
		ReleaseLater(row, max((row.endsAt or 0) - GetTime(), 0) + RESULT_WAIT)
	end
end

-- Item level for gear only. Cloth and potions have a level too, but it means
-- nothing on a roll. An item the client has not loaded yet fills in once it
-- arrives, if the row still shows that roll.
-- retried is set on the call made after the load, so a level that stays nil or
-- secret once loaded ends there instead of asking for a load that has already
-- happened, over and over.
local function SetItemLevel(row, link, r, g, b, retried)
	row.level:SetText("")
	if not (link and GetDetailedItemLevelInfo) or (IsEquippableItem and not IsEquippableItem(link)) then
		return
	end
	local level = GetDetailedItemLevelInfo(link)
	if not IsSecret(level) and level then
		if level > 1 then
			row.level:SetText(level)
			row.level:SetTextColor(r, g, b)
		end
		return
	end
	if Item and not retried then
		local rollID = row.rollID
		Item:CreateFromItemLink(link):ContinueOnItemLoad(function()
			if row.rollID == rollID then
				SetItemLevel(row, link, r, g, b, true)
			end
		end)
	end
end

-- fake is a test roll from /kkroll, its item info, with no roll behind it.
local function AddRoll(rollID, rollTime, fake)
	if not rollID or FindRow(rollID) then
		return
	end

	local texture, name, count, quality, bindOnPickUp, canNeed, canGreed, canDisenchant, reasonNeed, reasonGreed, reasonDisenchant, _, canTransmog
	local link
	if fake then
		texture, name, count, quality, bindOnPickUp, canNeed, canGreed, canDisenchant, canTransmog = fake.texture, fake.name, fake.count or 1, fake.quality, fake.bop, fake.need, not fake.transmog, fake.de, fake.transmog
		link = fake.link
	else
		texture, name, count, quality, bindOnPickUp, canNeed, canGreed, canDisenchant, reasonNeed, reasonGreed, reasonDisenchant, _, canTransmog = GetLootRollItemInfo(rollID)
		link = GetLootRollItemLink(rollID)
	end
	if not name then
		return
	end

	local row = tremove(pool) or CreateRow()
	nextSerial = nextSerial + 1
	row.serial = nextSerial
	row.rollID = rollID
	row.link = link
	row.fake = fake and true or nil
	row.fakeLeft = fake and fake.left or rollTime
	row.elapsed = TIMER_STEP
	row.spark:Show()
	row.tally = ResultsOn() and Module.NewTally() or nil

	local r, g, b = QualityColor(quality)
	row.icon.texture:SetTexture(texture)
	K.SetQualityBorder(K.GetBorder(row.icon), quality)
	row.count:SetText((count and count > 1) and count or "")
	SetItemLevel(row, link, r, g, b)
	row.name:SetText(name)
	row.name:SetTextColor(r, g, b)
	row.bind:SetText(bindOnPickUp and L["BoP"] or "")
	row.bind:SetTextColor(K.Colors.highlight[1], K.Colors.highlight[2], K.Colors.highlight[3])

	local duration = rollTime
	if not duration and C_Loot and C_Loot.GetLootRollDuration then
		duration = C_Loot.GetLootRollDuration(rollID)
	end
	duration = duration or GetLootRollTimeLeft(rollID) or 1
	local left = fake and row.fakeLeft or GetLootRollTimeLeft(rollID) or duration
	row.endsAt = (not IsSecret(left)) and GetTime() + left / 1000 or nil
	row.timer:SetMinMaxValues(0, duration)
	row.timer:SetValue(left)
	row.timer:SetStatusBarColor(r * 0.6, g * 0.6, b * 0.6)

	local buttons = row.buttons
	SetButton(buttons[NEED], canNeed, reasonNeed)
	SetButton(buttons[PASS], true)
	if canTransmog then
		SetButton(buttons[TRANSMOG], true)
		buttons[GREED]:Hide()
	else
		buttons[TRANSMOG]:Hide()
		SetButton(buttons[GREED], canGreed, reasonGreed)
	end
	if canDisenchant then
		SetButton(buttons[DISENCHANT], true, reasonDisenchant)
		buttons[GREED]:SetPoint("RIGHT", buttons[DISENCHANT], "LEFT", -2, 0)
	else
		buttons[DISENCHANT]:Hide()
		buttons[GREED]:SetPoint("RIGHT", buttons[PASS], "LEFT", -2, 0)
	end
	for _, button in next, buttons do
		button.count:SetText("")
	end

	tinsert(rows, row)
	row:Show()
	Layout()
	return row
end

function Module:START_LOOT_ROLL(_, rollID, rollTime)
	AddRoll(rollID, rollTime)
end

function Module:CANCEL_LOOT_ROLL(_, rollID)
	local row, index = FindRow(rollID)
	if not row or row.closed then
		return
	end
	if row.tally and not row.fake then
		ShutRow(row)
		return
	end
	ReleaseRow(index)
	Layout()
end

function Module:CHAT_MSG_LOOT(_, msg)
	if #rows == 0 then
		return
	end
	local line = Module.ParseLootLine(msg, Me())
	if not line then
		return
	end
	local row = Module.FindRowForLine(rows, line)
	if row then
		Module.ApplyLine(row.tally, line)
		RefreshResults(row)
	end
end

function Module:LOOT_HISTORY_UPDATE_DROP(_, encounterID, lootListKey)
	if #rows == 0 or IsSecret(encounterID) or IsSecret(lootListKey) then
		return
	end
	local get = C_LootHistory and C_LootHistory.GetSortedInfoForDrop
	if not get then
		return
	end
	local ok, info = pcall(get, encounterID, lootListKey)
	if not ok or type(info) ~= "table" then
		return
	end
	local link = info.itemHyperlink
	if IsSecret(link) then
		return
	end
	local row = Module.FindRowForDrop(rows, tostring(encounterID) .. ":" .. tostring(lootListKey), link)
	if row and Module.ApplyHistory(row.tally, info, Me()) then
		RefreshResults(row)
	end
end

function Module:CANCEL_ALL_LOOT_ROLLS()
	for index = #rows, 1, -1 do
		ReleaseRow(index)
	end
	Layout()
end

-- A reload or loading screen mid roll, pick up whatever is still open.
function Module:PLAYER_ENTERING_WORLD()
	if not GetActiveLootRollIDs then
		return
	end
	for _, rollID in ipairs(GetActiveLootRollIDs()) do
		AddRoll(rollID)
	end
end

-- ---------------------------------------------------------------------------
-- The game's roll frames
-- ---------------------------------------------------------------------------

-- Invisible and unclickable, but still shown as far as the game is concerned,
-- so its own events keep clearing them. Hiding them outright would unregister
-- those events and leave its four slots full for the session.
local function MuteFrame(frame)
	frame:SetAlpha(0)
	frame:EnableMouse(false)
	for _, child in next, { frame:GetChildren() } do
		child:EnableMouse(false)
		for _, grandchild in next, { child:GetChildren() } do
			grandchild:EnableMouse(false)
		end
	end
end

local function MuteBlizzardRolls()
	for index = 1, 4 do
		local frame = _G["GroupLootFrame" .. index]
		if frame then
			MuteFrame(frame)
			-- Its need animation fades children back in, so mute again each show.
			frame:HookScript("OnShow", MuteFrame)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Test rolls (/kkroll)
-- ---------------------------------------------------------------------------

-- Fake rolls to check the rows without a group. Their ids are negative so they
-- can never meet a real one, and their buttons print instead of rolling. The
-- items are real ones from the game, picked to cover every quality, the longest
-- names, a stack, and each set of buttons. left is how full the timer starts.
local TEST_ITEMS = {
	{ id = 19019, need = true, left = 0.95 }, -- legendary, very long name
	{ id = 17076, need = true, de = true, left = 0.8 }, -- epic with Disenchant
	{ id = 18803, need = true, de = true, left = 0.6 },
	{ id = 13340, need = true, transmog = true, left = 0.45 }, -- rare, Transmog in place of Greed
	{ id = 2589, count = 20, need = false, left = 0.25 }, -- stack, Need not allowed
}
local TEST_TIME = 60000
local nextTestID = -1

-- Made up group members for the test rows' counts and tooltips.
local TEST_PLAYERS = {
	{ "Aldric", "WARRIOR" },
	{ "Brenna", "PRIEST" },
	{ "Corvin", "MAGE" },
	{ "Dagny", "HUNTER" },
	{ "Elowen", "DRUID" },
	{ "Fenrick", "ROGUE" },
}
local TEST_CHOICES = { "need", "greed", "pass", "need", "transmog", "disenchant", "pass" }

-- Picks and rolls on a test row, and a winner on every other one, so the
-- counts, tooltips and winner text can be checked without a group.
local function FillTestTally(row, seed)
	if not (row and row.tally) then
		return
	end
	local best
	for index, player in ipairs(TEST_PLAYERS) do
		local choice = TEST_CHOICES[(index + seed) % #TEST_CHOICES + 1]
		Module.ApplyLine(row.tally, { kind = "pick", name = player[1], choice = choice })
		local entry = row.tally.players[player[1]]
		entry.class = player[2]
		if choice ~= "pass" then
			entry.roll = (index * 37 + seed * 11) % 100 + 1
			if choice == "need" and (not best or entry.roll > best.roll) then
				best = entry
			end
		end
	end
	if best and seed % 2 == 0 then
		Module.ApplyLine(row.tally, { kind = "won", name = best.name })
	end
	RefreshResults(row)
end

-- Test roll messages share the chat prefix every other message uses.
local function Say(text, ...)
	K.Print(format(text, ...))
end

local function AddTestRoll(spec, link)
	local name, itemLink, quality, _, _, _, _, _, _, texture, _, _, _, bindType = GetItemInfo(link or spec.id)
	if not name then
		Say(L["Item %s is not in this client."], tostring(link or spec.id))
		return
	end
	local row = AddRoll(nextTestID, TEST_TIME, {
		name = name,
		link = itemLink,
		quality = quality,
		texture = texture,
		count = spec.count,
		bop = bindType == 1,
		need = spec.need,
		de = spec.de,
		transmog = spec.transmog,
		left = TEST_TIME * (spec.left or 1),
	})
	FillTestTally(row, -nextTestID)
	nextTestID = nextTestID - 1
end

-- Wait for each item to load, so the first run after login shows them too.
local function LoadTestRoll(spec, link)
	if not Item then
		AddTestRoll(spec, link)
		return
	end
	local item = link and Item:CreateFromItemLink(link) or Item:CreateFromItemID(spec.id)
	-- A missing item never calls back, so rule it out first.
	local exists = C_Item and C_Item.DoesItemExistByID
	if item:IsItemEmpty() or (spec.id and exists and not exists(spec.id)) then
		Say(L["Item %s is not in this client."], tostring(link or spec.id))
		return
	end
	item:ContinueOnItemLoad(function()
		AddTestRoll(spec, link)
	end)
end

local function AddTestRolls()
	for _, spec in ipairs(TEST_ITEMS) do
		LoadTestRoll(spec)
	end
	-- The weapon you have on, so one row shows an item from this character.
	local weapon = GetInventoryItemLink("player", 16)
	if weapon then
		LoadTestRoll({ need = true, left = 0.1 }, weapon)
	end
	Say(L["Adding test rolls. Their buttons print instead of rolling."])
end

local function ClearTestRolls()
	for index = #rows, 1, -1 do
		if rows[index].fake then
			ReleaseRow(index)
		end
	end
	Layout()
end

local function RollSlash(msg)
	local command = (msg or ""):lower():match("^%s*(%S*)")
	if command == "test" then
		AddTestRolls()
	elseif command == "clear" then
		ClearTestRolls()
	else
		Say(L["/kkroll test adds test rolls, /kkroll clear removes them."])
	end
end

-- ---------------------------------------------------------------------------
-- Enable
-- ---------------------------------------------------------------------------

local function RegisterResults(self)
	self:RegisterEvent("CHAT_MSG_LOOT")
	-- The Loot History event is in the Forever API docs; checked anyway, since
	-- registering an event the client does not know is an error.
	local valid = C_EventUtils and C_EventUtils.IsEventValid
	if C_LootHistory and (not valid or valid("LOOT_HISTORY_UPDATE_DROP")) then
		self:RegisterEvent("LOOT_HISTORY_UPDATE_DROP")
	end
end

-- Also called when the option changes. A roll already on screen keeps the way it
-- started, the next one follows the option.
function Module:ApplyRollResults()
	if not anchor then
		return
	end
	if ResultsOn() then
		self:StartFeature("RollResults", RegisterResults)
	else
		self:StopFeature("RollResults")
	end
end

function Module:OnEnable()
	local db = C.Loot
	if not (db and db.RollFrames) then
		return
	end
	-- With the Gamepad UI on the game rolls through its own gamepad roll frame
	-- (A Need, X Greed, B Pass) and skips the mouse roll frames we replace, so
	-- our rows would only sit beside it out of the controller's reach.
	if K.IsGamepadUI() and _G.GamepadGroupLootRollFrame then
		return
	end

	anchor = CreateFrame("Frame", "KKUI_LootRollAnchor", UIParent)
	anchor:SetSize(db.RollWidth, db.RollHeight)
	K.CreateMover(anchor, "LootRolls", L["Loot Rolls"], { "TOP", UIParent, "TOP", 0, -260 }, db.RollWidth, db.RollHeight)
	if anchor.KKUI_Mover then
		anchor:ClearAllPoints()
		anchor:SetPoint("TOPLEFT", anchor.KKUI_Mover, "TOPLEFT")
	end

	MuteBlizzardRolls()

	self:RegisterEvent("START_LOOT_ROLL")
	self:RegisterEvent("CANCEL_LOOT_ROLL")
	self:RegisterEvent("CANCEL_ALL_LOOT_ROLLS")
	self:RegisterEvent("PLAYER_ENTERING_WORLD")
	self:ApplyRollResults()

	_G.SLASH_KKUI_LOOTROLL1 = "/kkroll"
	_G.SlashCmdList.KKUI_LOOTROLL = RollSlash
end
