--[[-----------------------------------------------------------------------------
	LibUnfitKit-1.0

	Says whether the player can use a piece of gear.

	Two sources, cheapest first:
	  Class rules  Which armor and weapon types each class can ever use, and who
	               can dual wield. Answers "never" for free, for any class, with
	               no item data needed beyond the instant info.
	  The tooltip  Gear the rules allow can still be out of reach right now (too
	               low a level, mail before 40, a weapon skill not trained yet).
	               The game marks that with a red line in the item's tooltip, so
	               that line is the truth for everything the rules let through.
	               The durability line is skipped, a broken item shows it red.

	The rules are written for this client's nine classes and are checked rather
	than trusted. The first time a rule says "never" for an item whose tooltip
	can be read, the tooltip is read anyway. Red confirms the rule for the rest
	of the session, no red retires it and the tooltip answers instead. So a rule
	that does not match the server costs one tooltip read, not a wrong tint.

	Verdicts are cached per item and the cache is bounded. A level up clears it.
	A skill change only clears the unusable verdicts, since a new skill can lift
	a red line but never adds one. Both wait a moment so the tooltip has caught
	up, then tell anyone listening.

	API
	  Kit.IsUnusable(item, bag, slot) -> true, false, or nil when the item's data
	      has not loaded yet (ask again later). item is an itemID or link. With
	      bag and slot the tooltip comes from that bag slot, which also covers
	      random suffixes and enchants. Non gear is never unusable.
	  Kit.ClassCanUse(classFile, classID, subClassID, equipLoc) -> boolean
	      The class rules alone, for any class, ignoring level.
	  Kit.RegisterChange(owner, fn)  fn() runs after cached verdicts were
	      cleared, so a bag can redraw. One fn per owner.
	  Kit.UnregisterChange(owner)
	  Kit.Wipe()  forget every cached verdict.
-----------------------------------------------------------------------------]]

local MAJOR, MINOR = "LibUnfitKit-1.0", 2

local Kit = LibStub:NewLibrary(MAJOR, MINOR)
if not Kit then
	return
end

local ipairs = ipairs
local next = next
local pairs = pairs
local select = select
local type = type
local wipe = wipe

local C_Item = C_Item
local C_Timer = C_Timer
local C_TooltipInfo = C_TooltipInfo
local CreateFrame = CreateFrame
local Enum = Enum
local UnitClassBase = UnitClassBase
local IsSecret = issecretvalue or function()
	return false
end

local ARMOR = Enum.ItemClass.Armor
local WEAPON = Enum.ItemClass.Weapon
local A = Enum.ItemArmorSubclass
local W = Enum.ItemWeaponSubclass

local CACHE_LIMIT = 400

-- ---------------------------------------------------------------------------
-- Class rules
-- ---------------------------------------------------------------------------

local function Set(...)
	local set = {}
	for i = 1, select("#", ...) do
		set[select(i, ...)] = true
	end
	return set
end

-- Subclass -> classes that can ever use it. A subclass missing here (cloth,
-- rings, cloaks, fishing poles, generic weapons) is open to everyone.
local RULES = {
	[ARMOR] = {
		[A.Leather] = Set("WARRIOR", "PALADIN", "HUNTER", "ROGUE", "SHAMAN", "DRUID"),
		[A.Mail] = Set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"),
		[A.Plate] = Set("WARRIOR", "PALADIN"),
		[A.Shield] = Set("WARRIOR", "PALADIN", "SHAMAN"),
		[A.Libram] = Set("PALADIN"),
		[A.Idol] = Set("DRUID"),
		[A.Totem] = Set("SHAMAN"),
		[A.Sigil] = Set(),
	},
	[WEAPON] = {
		[W.Axe1H] = Set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"),
		[W.Axe2H] = Set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"),
		[W.Mace1H] = Set("WARRIOR", "PALADIN", "ROGUE", "PRIEST", "SHAMAN", "DRUID"),
		[W.Mace2H] = Set("WARRIOR", "PALADIN", "SHAMAN", "DRUID"),
		[W.Sword1H] = Set("WARRIOR", "PALADIN", "HUNTER", "ROGUE", "MAGE", "WARLOCK"),
		[W.Sword2H] = Set("WARRIOR", "PALADIN", "HUNTER"),
		[W.Polearm] = Set("WARRIOR", "PALADIN", "HUNTER"),
		[W.Staff] = Set("WARRIOR", "HUNTER", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"),
		[W.Dagger] = Set("WARRIOR", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"),
		[W.Unarmed] = Set("WARRIOR", "HUNTER", "ROGUE", "SHAMAN", "DRUID"),
		[W.Bows] = Set("WARRIOR", "HUNTER", "ROGUE"),
		[W.Guns] = Set("WARRIOR", "HUNTER", "ROGUE"),
		[W.Crossbow] = Set("WARRIOR", "HUNTER", "ROGUE"),
		[W.Thrown] = Set("WARRIOR", "HUNTER", "ROGUE"),
		[W.Wand] = Set("PRIEST", "MAGE", "WARLOCK"),
		[W.Warglaive] = Set(),
	},
}
local DUAL_WIELD = Set("WARRIOR", "HUNTER", "ROGUE")

-- Which rule decides, as a key for the per-session check, or nil when the
-- class may use it. Dual wield is its own rule.
local function BrokenRule(classFile, classID, subClassID, equipLoc)
	local byClass = RULES[classID]
	local allowed = byClass and byClass[subClassID]
	if allowed and not allowed[classFile] then
		return classID * 100 + subClassID
	end
	if classID == WEAPON and equipLoc == "INVTYPE_WEAPONOFFHAND" and not DUAL_WIELD[classFile] then
		return "dual"
	end
	return nil
end

function Kit.ClassCanUse(classFile, classID, subClassID, equipLoc)
	return BrokenRule(classFile, classID, subClassID, equipLoc) == nil
end

-- rule key -> true once a tooltip confirmed it, false once one disproved it.
local verified = {}

-- ---------------------------------------------------------------------------
-- Tooltip
-- ---------------------------------------------------------------------------

-- "Durability %d / %d" as a pattern that matches the filled-in line.
local DURABILITY_PATTERN
do
	local template = _G.DURABILITY_TEMPLATE
	if type(template) == "string" then
		local escaped = template:gsub("%%d", "\001"):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("\001", "%%d+")
		DURABILITY_PATTERN = "^" .. escaped .. "$"
	end
end

local function IsRed(color)
	if not color then
		return false
	end
	local r, g, b = color.r, color.g, color.b
	if not r or IsSecret(r) or IsSecret(g) or IsSecret(b) then
		return false
	end
	return r > 0.9 and g < 0.3 and b < 0.3
end

-- true when the tooltip has a red line, false when it has none, nil when there
-- is no tooltip to read yet.
local function ReadTooltip(item, bag, slot)
	local data
	if bag and slot then
		data = C_TooltipInfo.GetBagItem(bag, slot)
	elseif type(item) == "number" then
		data = C_TooltipInfo.GetItemByID(item)
	else
		data = C_TooltipInfo.GetHyperlink(item)
	end
	if not data or not data.lines then
		return nil
	end
	for _, line in ipairs(data.lines) do
		local text = line.leftText
		local durability = DURABILITY_PATTERN and text and not IsSecret(text) and text:match(DURABILITY_PATTERN)
		if not durability and (IsRed(line.leftColor) or IsRed(line.rightColor)) then
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Cache and refresh
-- ---------------------------------------------------------------------------

local cache, count = {}, 0
local listeners = {}
local watcher

function Kit.Wipe()
	wipe(cache)
	count = 0
end

function Kit.RegisterChange(owner, fn)
	listeners[owner] = fn
end

function Kit.UnregisterChange(owner)
	listeners[owner] = nil
end

local pending, clearAll = false, false

local function Flush()
	pending = false
	local changed = false
	if clearAll then
		changed = count > 0
		Kit.Wipe()
	else
		for key, unusable in next, cache do
			if unusable then
				cache[key] = nil
				count = count - 1
				changed = true
			end
		end
	end
	clearAll = false
	if changed then
		for _, fn in pairs(listeners) do
			fn()
		end
	end
end

-- The new level or skill reaches item tooltips a moment after the event, so
-- the clear waits for it. Events in that moment share one pass.
local function RefreshLater(all)
	clearAll = clearAll or all
	if not pending then
		pending = true
		C_Timer.After(1, Flush)
	end
end

local function Watch()
	watcher = CreateFrame("Frame")
	watcher:RegisterEvent("PLAYER_LEVEL_UP")
	-- A weapon skill learned at a trainer, or a rank reached, can lift a red
	-- line. Skill ranks change constantly while gathering, which is why this
	-- clears only the unusable verdicts.
	watcher:RegisterEvent("SKILL_LINES_CHANGED")
	watcher:SetScript("OnEvent", function(_, event)
		RefreshLater(event == "PLAYER_LEVEL_UP")
	end)
end

-- ---------------------------------------------------------------------------
-- Answer
-- ---------------------------------------------------------------------------

local function Store(key, value)
	if count >= CACHE_LIMIT then
		Kit.Wipe()
	end
	if cache[key] == nil then
		count = count + 1
	end
	cache[key] = value
end

function Kit.IsUnusable(item, bag, slot)
	if not item or IsSecret(item) then
		return false
	end
	-- A link keys the cache by itself, so two copies with different suffixes
	-- or enchants keep their own verdicts. An itemID keys by the ID.
	local cached = cache[item]
	if cached ~= nil then
		return cached
	end

	local _, _, _, equipLoc, _, classID, subClassID = C_Item.GetItemInfoInstant(item)
	if not classID then
		return nil
	end
	if classID ~= ARMOR and classID ~= WEAPON then
		return false
	end
	if not watcher then
		Watch()
	end

	local rule = BrokenRule(UnitClassBase("player"), classID, subClassID, equipLoc)
	if rule and verified[rule] then
		Store(item, true)
		return true
	end

	-- A tooltip can be there before the item has loaded, and what it says then is
	-- not about the item. So it is only read, and remembered, once the data is in.
	local red
	if not C_Item.IsItemDataCachedByID or C_Item.IsItemDataCachedByID(item) then
		red = ReadTooltip(item, bag, slot)
	end
	if red == nil then
		-- No tooltip yet. An unchecked rule is the best answer there is for
		-- now, and is not cached so the tooltip gets its turn next time.
		if rule and verified[rule] == nil then
			return true
		end
		return nil
	end
	if rule and verified[rule] == nil then
		verified[rule] = red
	end
	Store(item, red)
	return red
end
