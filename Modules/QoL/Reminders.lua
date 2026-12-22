--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/Reminders.lua
	Purpose:
		A small row of icons for what your character is missing, shown out of
		combat. Each icon is a click to fix it:
			class self-buffs      cast the buff (armors, Intellect, Fortitude, ...)
			weapon enchants       apply a poison, oil or stone you carry, or cast
			                      the shaman imbue
			pet care              call, revive or feed the hunter pet, or summon
			                      the warlock demon
			talents and training  open the talents or the spellbook
			group buffs           in a group, the group buffs you can give, with
			                      how many members in range lack them; casts the
			                      group version when you can, else the single one
			                      on the first member who lacks it
			consumables           not Well Fed, and optionally no flask or elixir,
			                      in dungeons and raids (icon only, no click)
			gathering tracking    cast Find Herbs or Find Minerals when nothing is
			                      tracked, out in the world only
			low ammo              a hunter with less than a stack left (icon only)

		The icons are secure buttons, so the row is only rebuilt out of combat.
		By default it is hidden for the whole fight; the combat setting keeps the
		last row up instead, frozen until the fight ends. Separate settings choose
		whether it shows in the open world, in dungeons and in raids. It also
		steps aside while you are dead, mounted or on a flight path. Buffs are
		matched by name, so any rank counts, and a buff someone else cast on you
		counts too. A buff the client withholds under its aura restrictions never
		counts as missing. Only spells you know and items you carry are ever
		suggested.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local _G = _G
local ipairs = ipairs
local pcall = pcall
local wipe = wipe
local format = string.format
local strsub = string.sub

local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local GetNumGroupMembers = GetNumGroupMembers
local GetNumSubgroupMembers = GetNumSubgroupMembers
local InCombatLockdown = InCombatLockdown
local IsInGroup = IsInGroup
local IsInInstance = IsInInstance
local IsInRaid = IsInRaid
local IsMounted = IsMounted
local IsResting = IsResting
local UIParent = UIParent
local UnitExists = UnitExists
local UnitInRange = UnitInRange
local IsSpellInRange = C_Spell.IsSpellInRange
local UnitIsConnected = UnitIsConnected
local UnitIsUnit = UnitIsUnit
local UnitIsVisible = UnitIsVisible
local UnitIsDead = UnitIsDead
local UnitIsDeadOrGhost = UnitIsDeadOrGhost
local UnitLevel = UnitLevel
local UnitOnTaxi = UnitOnTaxi
local GetInventoryItemID = GetInventoryItemID
local GetInventoryItemCount = GetInventoryItemCount
local GetInventoryItemTexture = GetInventoryItemTexture
local UnitUsesAmmo = UnitUsesAmmo
local C_Minimap = C_Minimap
local C_ClassTalents = C_ClassTalents
local GetPetHappiness = C_PetInfo and C_PetInfo.GetPetHappiness
local C_PaperDollInfo = C_PaperDollInfo
local C_Spell = C_Spell
local C_SpellBook = C_SpellBook
local C_UnitAuras = C_UnitAuras
local GetItemCount = C_Item.GetItemCount
local GetItemIcon = C_Item.GetItemIconByID
local GetItemInfo = C_Item.GetItemInfo
local GetItemInfoInstant = C_Item.GetItemInfoInstant

local MAIN_HAND, OFF_HAND = 16, 17
local SPACING = 6
local REFRESH_DELAY = 0.2
local GROUP_DELAY = 1

-- ---------------------------------------------------------------------------
-- Data
-- ---------------------------------------------------------------------------
-- Every list holds the lowest rank, which stays known once a higher one is
-- trained. Casting goes by name, so the highest rank is what gets cast.

-- Each group is satisfied by any one of its buffs. The first known spell in
-- `cast` is what the icon casts. `group` names the GROUP_BUFFS family that takes
-- this buff over while you are in a group, so it does not show twice.
local BUFFS = {
	MAGE = {
		{ have = { 168, 7302, 6117 }, cast = { 6117, 7302, 168 } }, -- Frost, Ice or Mage Armor
		{ have = { 1459, 23028 }, cast = { 1459 }, group = "intellect" }, -- Arcane Intellect or Brilliance
	},
	PRIEST = {
		{ have = { 1243, 21562 }, cast = { 1243 }, group = "stamina" }, -- Power Word: Fortitude or Prayer
		{ have = { 588 }, cast = { 588 } }, -- Inner Fire
	},
	DRUID = {
		{ have = { 1126, 21849 }, cast = { 1126 }, group = "wild" }, -- Mark or Gift of the Wild
	},
	WARLOCK = {
		{ have = { 687, 706 }, cast = { 706, 687 } }, -- Demon Skin or Demon Armor
	},
	PALADIN = {
		-- An aura, and any blessing at all.
		{ have = { 465, 7294, 19746, 19876, 19888, 19891 }, cast = { 465 } },
		{ have = { 19740, 19742, 20217, 25782, 25894, 25898 }, cast = { 20217, 19742, 19740 }, group = "blessing" },
	},
	HUNTER = {
		{ have = { 13165, 13161, 5118, 13159, 20043, 13163 }, cast = { 13165, 13163 } }, -- an aspect
	},
	SHAMAN = {
		-- Lightning Shield, or Forever's Water Shield talent (only one shield at
		-- a time), so a Water Shield never asks for Lightning Shield.
		{ have = { 324, 408510 }, cast = { 324 } },
	},
}

-- Rogue poisons, best first. The main hand wants a fast hitting poison, the off
-- hand a slow stacking one, and either falls back to whatever is in the bags.
local INSTANT = { 8928, 8927, 8926, 6950, 6949, 6947 }
-- Occult Poison (234444, 226374) is new in Forever and counts as Deadly Poison.
local DEADLY = { 234444, 20844, 226374, 8985, 8984, 2893, 2892 }
local OTHER_POISONS = { 10922, 10921, 10920, 10918, 3776, 3775, 9186, 6951, 5237 }

-- Shaman imbues, cast on the main hand.
local IMBUES = { 8232, 8024, 8033, 8017 } -- Windfury, Flametongue, Frostbrand, Rockbiter

-- Warlock stones, best first, spellstones before firestones. On Forever both
-- are weapon imbues used on the main hand (Blizzard's Rogue and Warlock deep
-- dive), no longer an off hand item.
local WARLOCK_STONES = { 13603, 13602, 5522, 13701, 13700, 13699, 1254 }

-- Oils go on any weapon. Stones depend on the edge.
local OILS = { 20749, 20748, 20750, 20747, 20746, 20745, 20744 }
local SHARPENING = { 18262, 12404, 7964, 2871, 2863, 2862 }
local WEIGHT = { 12643, 7965, 3241, 3240, 3239 }
-- Weapon subclasses that take a weightstone, maces, staves and fist weapons.
local BLUNT = { [4] = true, [5] = true, [10] = true, [13] = true }

local CALL_PET, REVIVE_PET, FEED_PET = 883, 982, 6991
local DEMONS = { 697, 688, 712, 713, 691 } -- Voidwalker, Imp, Succubus, Incubus, Felhunter
local DEMON_SET = {}
for _, id in ipairs(DEMONS) do
	DEMON_SET[id] = true
end

local TALENT_ICON = 132222 -- Ability_Marksmanship
local TRAINING_ICON = 133743 -- INV_Misc_Book_09

-- Group buffs you can give, per class, checked against Forever 1.60.1.71346
-- spell data (Divine Spirit is trained there, not a talent). Like BUFFS, each
-- list holds the lowest rank: auras are matched by name and the cast goes by
-- name too, so a higher rank's ID is only a fallback (RANKS). Forever
-- removed the Blessings of Light, Salvation and Sanctuary.
-- `single` and `group` are the one-target and the whole-group spell. `where`
-- limits a family to some content, Shadow Protection only matters in raids.
local RAID_ONLY = { raid = true }
local GROUP_BUFFS = {
	MAGE = {
		{ key = "intellect", single = { 1459 }, group = { 23028 } },
	},
	PRIEST = {
		{ key = "stamina", single = { 1243 }, group = { 21562 } },
		{ key = "spirit", single = { 14752 }, group = { 27681 } },
		{ key = "shadow", single = { 976 }, group = { 27683 }, where = RAID_ONLY },
	},
	DRUID = {
		{ key = "wild", single = { 1126 }, group = { 21849 } },
	},
	-- Each paladin covers its own blessing, so a member only lacks it when no
	-- blessing of yours is on them; another paladin's is theirs to keep up.
	-- `single` and `group` pair up by position: Kings, Might, Wisdom
	-- and their Greater Blessings.
	PALADIN = {
		{
			key = "blessing",
			mine = true,
			single = { 20217, 19740, 19742 },
			group = { 25898, 25782, 25894 },
		},
	},
}

-- Every rank of the group buffs, keyed by the lowest. The rank counts match the
-- Forever 1.60.1.71346 spell data above, and every ID carries its family's name
-- in the client's SpellName table. Only Known() reads them, as a second way to
-- find a trained rank.
local RANKS = {
	[1459] = { 1459, 1460, 1461, 10156, 10157 }, -- Arcane Intellect
	[1243] = { 1243, 1244, 1245, 2791, 10937, 10938 }, -- Power Word: Fortitude
	[21562] = { 21562, 21564 }, -- Prayer of Fortitude
	[14752] = { 14752, 14818, 14819, 27841 }, -- Divine Spirit
	[976] = { 976, 10957, 10958 }, -- Shadow Protection
	[1126] = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }, -- Mark of the Wild
	[21849] = { 21849, 21850 }, -- Gift of the Wild
	[19740] = { 19740, 19834, 19835, 19836, 19837, 19838, 25291 }, -- Blessing of Might
	[19742] = { 19742, 19850, 19852, 19853, 19854, 25290 }, -- Blessing of Wisdom
	[25782] = { 25782, 25916 }, -- Greater Blessing of Might
	[25894] = { 25894, 25918 }, -- Greater Blessing of Wisdom
}

-- Consumables. `where` is the content they are checked in; food and flasks are
-- for group content, in the open world a missing Well Fed is the normal state.
-- The three Well Fed auras are from the Forever 1.60.1.71346 spell data; every
-- food buff of that name counts, as the match is by name.
local INSTANCES = { dungeon = true, raid = true }
local CONSUMABLES = {
	{
		setting = "ReminderFood",
		default = true,
		where = INSTANCES,
		auras = { 24799, 19711, 25941 },
		reason = L["You are not Well Fed"],
	},
	-- Flasks, then the battle and guardian elixirs. Buff IDs are the spells each
	-- item casts (Forever 1.60.1.71346 ItemXItemEffect). The Endless elixirs,
	-- low level world drops, are left out.
	{
		setting = "ReminderFlask",
		default = false,
		where = INSTANCES,
		auras = {
			17626, 17627, 17628, 17629,
			1293740, 1293741, 1293742, 1293743,
			17538, 11405, 17537, 11334, 17539, 11474, 21920, 17535, 11396, 11348, 3593, 24363, 24361,
			1310077, 1245249,
			1250918, 1250920, 1250925, 1250928, 1250931, 1250932, 1250940, 1250941, 1250972,
			1250974, 1250976, 1250978, 1250979, 1250981, 1250984, 1250985, 1250986, 1250988, 1250989,
		},
		reason = L["No flask or elixir"],
	},
}

-- Both ranks of each gathering spell, from Blizzard's own Minimap.lua, to the
-- rank the cast is named after.
local GATHER_SPELLS = {
	[2383] = 2383, [8387] = 2383, -- Find Herbs
	[2580] = 2580, [8388] = 2580, -- Find Minerals
}

-- Under one stack, the same line the bag strip's red quiver count uses.
local AMMO_SLOT = _G.INVSLOT_AMMO or 0
local LOW_AMMO = 200
local AMMO_ICON = 132382 -- INV_Ammo_Arrow_02

-- ---------------------------------------------------------------------------
-- Checks
-- ---------------------------------------------------------------------------

-- A spell's name does not change during a session, and a group refresh asks for
-- the same few dozen names over and over, so each is looked up once.
local spellNames = {}

local function SpellName(spellID)
	local name = spellNames[spellID]
	if not name then
		name = C_Spell.GetSpellName(spellID)
		spellNames[spellID] = name
	end
	return name
end

local function LookupKnown(spellID)
	if C_SpellBook.IsSpellKnown(spellID) then
		return true
	end
	for _, rank in ipairs(RANKS[spellID] or {}) do
		if C_SpellBook.IsSpellKnown(rank) then
			return true
		end
	end
	-- Forever made some talents trainable (Divine Spirit), and a reworked spell
	-- can teach its ranks under new IDs. The name still finds the rank you know.
	local name = SpellName(spellID)
	local info = name and C_Spell.GetSpellInfo(name)
	local known = info and info.spellID
	return known ~= nil and known ~= spellID and C_SpellBook.IsSpellKnown(known) and true or false
end

-- What you know only changes with the spellbook, so answers are kept until one
-- of the spellbook events marks them stale (MarkSpellsDirty). The cache is only
-- trusted once SetupReminders has registered those events; before that every
-- call asks the game.
local knownCache = {}
local knownWatched = false

local function Known(spellID)
	if not knownWatched then
		return LookupKnown(spellID)
	end
	local known = knownCache[spellID]
	if known == nil then
		known = LookupKnown(spellID)
		knownCache[spellID] = known
	end
	return known
end

local function FirstKnown(list)
	for _, id in ipairs(list) do
		if Known(id) then
			return id
		end
	end
end

-- The first one in the bags that your level allows. An item that has not loaded
-- yet has no level to compare and counts as allowed.
local function FirstCarried(list)
	local level = UnitLevel("player")
	for _, id in ipairs(list) do
		if (GetItemCount(id) or 0) > 0 and (select(5, GetItemInfo(id)) or 0) <= level then
			return id
		end
	end
end

-- Whether the unit has one of the buffs: true, false, or nil when the answer is
-- withheld. Under the client's aura restrictions the lookup returns nothing
-- for a secret aura, so a nil read of a spell it may hide proves nothing.
-- A caller reading many units asks once whether auras are restricted and passes
-- `restricted`; false then skips the withheld check on every miss.
local function ReadBuffs(unit, list, filter, restricted)
	local unreadable = false
	for _, id in ipairs(list) do
		local name = SpellName(id)
		if name then
			local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, filter or "HELPFUL")
			if not ok or K.IsSecret(aura) then
				unreadable = true
			elseif aura then
				return true
			elseif restricted ~= false and K.AuraMayBeWithheld(id) then
				unreadable = true
			end
		end
	end
	if unreadable then
		return nil
	end
	return false
end

-- A buff we cannot see is not reported missing.
local function HasBuff(list)
	return ReadBuffs("player", list) ~= false
end

local function WeaponClass(slot)
	local itemID = GetInventoryItemID("player", slot)
	if not itemID then
		return nil
	end
	local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(itemID)
	if classID == 2 then
		return subclassID
	end
end

-- On Forever a poison, a shaman imbue or a warlock stone (an imbue) sits on a
-- weapon beside an oil or a stone (a temporary enchant), so each kind is asked
-- for on its own: an oil must not hide a missing poison. C_Item.GetWeaponEnchantInfo
-- lists every enchant with its type. An enchant with no type, or a client
-- without that call (GetTemporaryEnchantmentInfo reports only one), counts as
-- either kind, so a reminder never shows on a guess.
local IMBUE = Enum.ItemEnchantType and Enum.ItemEnchantType.Imbue or 3
local TEMPORARY = Enum.ItemEnchantType and Enum.ItemEnchantType.Temporary or 2
local WEAPON_SLOT = { [MAIN_HAND] = 0, [OFF_HAND] = 1 }

local function Enchanted(slot, kind)
	local getInfo = C_Item and C_Item.GetWeaponEnchantInfo
	if not getInfo then
		return C_PaperDollInfo.GetTemporaryEnchantmentInfo(slot) ~= nil
	end
	for _, enchant in ipairs(getInfo(WEAPON_SLOT[slot]) or {}) do
		if enchant.hasEnchant and (enchant.enchantType == kind or enchant.enchantType == nil) then
			return true
		end
	end
	return false
end

-- Unlearned spells the player is already high enough for. They sit in the
-- spellbook as future spells until a trainer teaches them.
-- Kept until the spellbook or level changes, a refresh runs on every aura and
-- bag change and the book only changes at a trainer or on a level up.
local trainable = {}
local trainableDirty = true

-- The spellbook changed: the trainable list and the known spells are stale.
local function MarkSpellsDirty()
	trainableDirty = true
	wipe(knownCache)
end

local function TrainableSpells(names)
	if not trainableDirty then
		return names
	end
	trainableDirty = false
	wipe(names)
	local bank = Enum.SpellBookSpellBank.Player
	local level = UnitLevel("player")
	for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
		local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
		if info and not info.offSpecID and not info.shouldHide then
			for index = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
				local itemType = C_SpellBook.GetSpellBookItemType(index, bank)
				if itemType == Enum.SpellBookItemType.FutureSpell then
					local learned = C_SpellBook.GetSpellBookItemLevelLearned(index, bank)
					if learned and learned > 0 and learned <= level then
						names[#names + 1] = C_SpellBook.GetSpellBookItemName(index, bank)
					end
				end
			end
		end
	end
	return names
end

-- ---------------------------------------------------------------------------
-- Content and group
-- ---------------------------------------------------------------------------

local CONTENT_SETTING = { world = "ReminderWorld", dungeon = "ReminderDungeon", raid = "ReminderRaid" }

-- Battlegrounds and arenas count as the open world.
local function ContentKind()
	local inInstance, kind = IsInInstance()
	if inInstance and kind == "party" then
		return "dungeon"
	elseif inInstance and kind == "raid" then
		return "raid"
	end
	return "world"
end

local function ShownIn(kind)
	return C.QoL[CONTENT_SETTING[kind]] ~= false
end

-- Unit tokens built once, so a refresh does not join strings per member.
local RAID_UNITS, PARTY_UNITS = {}, {}
for i = 1, 40 do
	RAID_UNITS[i] = "raid" .. i
end
for i = 1, 4 do
	PARTY_UNITS[i] = "party" .. i
end

-- The group's unit tokens, the player included. Empty while solo. In a raid the
-- player is one of the raidN tokens.
local function GroupUnits(units)
	wipe(units)
	if IsInRaid() then
		for i = 1, GetNumGroupMembers() do
			units[#units + 1] = RAID_UNITS[i] or ("raid" .. i)
		end
	elseif IsInGroup() then
		units[1] = "player"
		for i = 1, GetNumSubgroupMembers() do
			units[#units + 1] = PARTY_UNITS[i] or ("party" .. i)
		end
	end
	return units
end

local function Plain(value)
	return not K.IsSecret(value)
end

-- The player's own token, or the raidN that is the player. UnitIsUnit can come
-- back secret while unit comparisons are restricted; then it is not the player.
local function IsPlayer(unit)
	if unit == "player" then
		return true
	end
	local same = UnitIsUnit(unit, "player")
	return Plain(same) and same and true or false
end

-- Whether the member is in reach of the buff, asked in order of precision:
--   the buff's own single-target spell (IsSpellInRange, plain on Forever)
--   the group range check, which the client documents as secret, so it is
--   only used on the rare call where it comes back plain
-- When neither can tell, a member in sight counts as in reach: a click that
-- ends in "out of range" is better than a count that silently drops everyone.
-- Follow distance would add nothing, it can only ever answer "near".
local function InReach(unit, probe)
	if probe then
		local inRange = IsSpellInRange(probe, unit)
		if inRange ~= nil and Plain(inRange) then
			return inRange and true or false
		end
	end
	local inRange, checked = UnitInRange(unit)
	if Plain(inRange) and Plain(checked) and checked then
		return inRange and true or false
	end
	return true
end

-- Whether a member could take a buff now: there, online, alive, in sight and
-- in reach of `probe`, the name of the spell that would be cast on them.
local function Reachable(unit, probe)
	if not UnitExists(unit) then
		return false
	end
	local online, dead = UnitIsConnected(unit), UnitIsDeadOrGhost(unit)
	if not Plain(online) or not Plain(dead) or online == false or dead then
		return false
	end
	if IsPlayer(unit) then
		return true
	end
	-- A secret answer cannot say the member is out of sight.
	local visible = UnitIsVisible(unit)
	if Plain(visible) and not visible then
		return false
	end
	return InReach(unit, probe)
end

-- Every spell of a family, single and group, for the aura match.
local function FamilySpells(family)
	local all = family.all
	if not all then
		all = {}
		for _, id in ipairs(family.single) do
			all[#all + 1] = id
		end
		for _, id in ipairs(family.group) do
			all[#all + 1] = id
		end
		family.all = all
	end
	return all
end

-- How many reachable members lack the family's buff: missing, total, the first
-- one lacking it, and how many could not be read (never counted as missing).
local function CountMissing(family, units)
	local spells = FamilySpells(family)
	local filter = family.mine and "HELPFUL|PLAYER" or "HELPFUL"
	-- Ranged by name, so the highest rank you know is the one asked.
	local probeID = FirstKnown(family.single)
	local probe = probeID and SpellName(probeID)
	-- Asked once for the whole roster rather than on every missed aura.
	local restricted = K.AurasRestricted()
	local missing, total, unreadable, first = 0, 0, 0, nil
	for _, unit in ipairs(units) do
		if Reachable(unit, probe) then
			total = total + 1
			local has = ReadBuffs(unit, spells, filter, restricted)
			if has == nil then
				unreadable = unreadable + 1
			elseif not has then
				missing = missing + 1
				first = first or unit
			end
		end
	end
	return missing, total, first, unreadable
end

-- The group spell needs a reagent unless a Legacy perk waives it, and the
-- client folds that into whether the spell is usable. Short mana still counts
-- as usable, it comes back by itself.
local function Usable(spellID)
	local name = SpellName(spellID)
	if not name then
		return false
	end
	local usable, noPower = C_Spell.IsSpellUsable(name)
	return (usable or noPower) and true or false
end

-- The blessing a paladin cast last, by position in the family lists, so the
-- icon keeps offering the one this paladin covers in the group.
local lastBlessing

local function FamilyIndex(family, spellID)
	local name = SpellName(spellID)
	if not name then
		return nil
	end
	for i, id in ipairs(family.single) do
		if SpellName(id) == name or SpellName(family.group[i]) == name then
			return i
		end
	end
end

local function TryCast(family, i)
	local group, single = family.group[i], family.single[i]
	if group and Known(group) and Usable(group) then
		return group
	end
	if single and Known(single) then
		return single
	end
end

local function PickCast(family)
	if family.mine and lastBlessing then
		local cast = TryCast(family, lastBlessing)
		if cast then
			return cast
		end
	end
	for i = 1, #family.single do
		local cast = TryCast(family, i)
		if cast then
			return cast
		end
	end
end

-- ---------------------------------------------------------------------------
-- Building the list
-- ---------------------------------------------------------------------------

local wanted = {}
local lastDemon

-- Entry tables are reused from one refresh to the next instead of made anew.
-- ResetEntries hands them all back; it runs at the start of every Collect.
local entryPool = {}
local entriesUsed = 0

local function ResetEntries()
	entriesUsed = 0
end

local function NewEntry(kind)
	entriesUsed = entriesUsed + 1
	local entry = entryPool[entriesUsed]
	if entry then
		wipe(entry)
	else
		entry = {}
		entryPool[entriesUsed] = entry
	end
	entry.kind = kind
	return entry
end

-- A buff goes on the player. Without that a friendly target would get it.
local function AddSpell(spellID, reason, unit)
	local entry = NewEntry("spell")
	entry.spell, entry.reason, entry.unit = spellID, reason, unit
	wanted[#wanted + 1] = entry
end

local function AddItem(itemID, slot, reason)
	local entry = NewEntry("item")
	entry.item, entry.slot, entry.reason = itemID, slot, reason
	wanted[#wanted + 1] = entry
end

-- `covered` holds the GROUP_BUFFS families already counted for the whole group,
-- the player included.
local function CollectBuffs(covered)
	for _, group in ipairs(BUFFS[K.Class] or {}) do
		local cast = not (group.group and covered[group.group]) and FirstKnown(group.cast)
		if cast and not HasBuff(group.have) then
			AddSpell(cast, L["Missing buff"], "player")
		end
	end
end

-- A fishing pole takes no poison, oil, stone or imbue.
local FISHING_POLE = Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Fishingpole or 20

local function CollectWeapons()
	local mainClass = WeaponClass(MAIN_HAND)
	if not mainClass or mainClass == FISHING_POLE then
		return
	end
	local mainNoImbue = not Enchanted(MAIN_HAND, IMBUE)

	if K.Class == "ROGUE" then
		if mainNoImbue then
			local poison = FirstCarried(INSTANT) or FirstCarried(DEADLY) or FirstCarried(OTHER_POISONS)
			if poison then
				AddItem(poison, MAIN_HAND, L["Main hand has no poison"])
			end
		end
		if WeaponClass(OFF_HAND) and not Enchanted(OFF_HAND, IMBUE) then
			local poison = FirstCarried(DEADLY) or FirstCarried(INSTANT) or FirstCarried(OTHER_POISONS)
			if poison then
				AddItem(poison, OFF_HAND, L["Off hand has no poison"])
			end
		end
		return
	elseif K.Class == "SHAMAN" then
		local imbue = mainNoImbue and FirstKnown(IMBUES)
		if imbue then
			AddSpell(imbue, L["Main hand has no imbue"])
		end
		return
	end
	if K.Class == "WARLOCK" and mainNoImbue then
		local stone = FirstCarried(WARLOCK_STONES)
		if stone then
			AddItem(stone, MAIN_HAND, L["Main hand has no imbue"])
		end
	end
	if not Enchanted(MAIN_HAND, TEMPORARY) then
		local item = FirstCarried(OILS) or FirstCarried(BLUNT[mainClass] and WEIGHT or SHARPENING)
		if item then
			AddItem(item, MAIN_HAND, L["Main hand has no oil or stone"])
		end
	end
end

-- The demon you had last, or the first one you know, that can be summoned now.
-- All but the Imp cost a Soul Shard, so with none left the Imp is offered.
local function PickDemon()
	if lastDemon and Known(lastDemon) and Usable(lastDemon) then
		return lastDemon
	end
	for _, id in ipairs(DEMONS) do
		if Known(id) and Usable(id) then
			return id
		end
	end
	return FirstKnown(DEMONS)
end

local function CollectPet()
	if K.Class == "HUNTER" then
		if UnitExists("pet") then
			if UnitIsDead("pet") then
				if Known(REVIVE_PET) then
					AddSpell(REVIVE_PET, L["Your pet is dead"])
				end
			elseif GetPetHappiness and GetPetHappiness() == 1 and Known(FEED_PET) then
				AddSpell(FEED_PET, L["Your pet is unhappy"])
			end
		elseif Known(CALL_PET) then
			AddSpell(CALL_PET, L["No pet"])
		end
	elseif K.Class == "WARLOCK" and not UnitExists("pet") then
		local demon = PickDemon()
		if demon then
			AddSpell(demon, L["No demon"])
		end
	end
end

local function CollectTalents()
	if C_ClassTalents and C_ClassTalents.HasUnspentTalentPoints then
		local has, classPoints, specPoints = C_ClassTalents.HasUnspentTalentPoints()
		if has then
			local entry = NewEntry("click")
			entry.button, entry.icon = "TalentMicroButton", TALENT_ICON
			entry.reason = format(L["%d unspent talent points"], (classPoints or 0) + (specPoints or 0))
			wanted[#wanted + 1] = entry
		end
	end
	local names = TrainableSpells(trainable)
	if #names > 0 then
		local entry = NewEntry("click")
		entry.button, entry.icon = "SpellbookMicroButton", TRAINING_ICON
		entry.reason, entry.lines = L["New spells to train"], names
		wanted[#wanted + 1] = entry
	end
end

-- Group buffs go after the player's own, collected first so the self check can
-- skip what the group count already covers. Nothing is counted while the
-- client restricts auras: a battleground hides every member's buffs.
local roster = {}
local groupWanted = {}
local covered = {}
-- Whether the members' aura events are on, see UpdateGroupEvents.
local groupListening = false

local function CollectGroupBuffs(kind)
	wipe(groupWanted)
	wipe(covered)
	local families = GROUP_BUFFS[K.Class]
	if not families or not IsInGroup() or K.AurasRestricted() then
		return
	end
	local units = GroupUnits(roster)
	for _, family in ipairs(families) do
		local cast = (not family.where or family.where[kind]) and PickCast(family)
		if cast then
			covered[family.key] = true
			local missing, total, first = CountMissing(family, units)
			if missing > 0 then
				local entry = NewEntry("spell")
				entry.spell, entry.unit, entry.count = cast, first, missing
				entry.reason = format(L["%d of %d group members in range lack it"], missing, total)
				groupWanted[#groupWanted + 1] = entry
			end
		end
	end
end

local function ConsumableOn(item)
	local value = C.QoL[item.setting]
	if value == nil then
		return item.default
	end
	return value
end

-- Shown only, these have no click: what to eat or drink is the player's pick.
local function CollectConsumables(kind)
	for _, item in ipairs(CONSUMABLES) do
		if ConsumableOn(item) and item.where[kind] and ReadBuffs("player", item.auras) == false then
			local entry = NewEntry("info")
			entry.icon, entry.reason = C_Spell.GetSpellTexture(item.auras[1]), item.reason
			wanted[#wanted + 1] = entry
		end
	end
end

-- Only one thing can be tracked at a time, so any tracking spell that is on is
-- the player's choice and nothing is said. With both gathering skills the icon
-- offers the one cast last. The tracking list only holds spells you know.
local lastGather

local function CollectTracking()
	if IsInInstance() or IsResting() then
		return
	end
	local cast
	for index = 1, C_Minimap.GetNumTrackingTypes() do
		local info = C_Minimap.GetTrackingInfo(index)
		local spellID = info and info.spellID
		if K.IsSecret(spellID) then
			return
		end
		if spellID then
			if K.IsSecret(info.active) or info.active then
				return
			end
			local gather = GATHER_SPELLS[spellID]
			if gather and (not cast or gather == lastGather) then
				cast = gather
			end
		end
	end
	if cast then
		AddSpell(cast, L["Nothing is tracked on the minimap"])
	end
end

local function CollectAmmo()
	if K.Class ~= "HUNTER" or not UnitUsesAmmo("player") then
		return
	end
	local count = GetInventoryItemCount("player", AMMO_SLOT)
	if K.IsSecret(count) or (count or 0) >= LOW_AMMO then
		return
	end
	local entry = NewEntry("info")
	entry.icon = GetInventoryItemTexture("player", AMMO_SLOT) or AMMO_ICON
	entry.count, entry.reason = count, L["Low on ammo"]
	wanted[#wanted + 1] = entry
end

local function Blocked()
	return UnitIsDeadOrGhost("player") or IsMounted() or UnitOnTaxi("player")
end

-- Everything the row should show right now, in display order.
local function Collect()
	wipe(wanted)
	ResetEntries()
	local kind = ContentKind()
	if Blocked() or not ShownIn(kind) then
		return wanted
	end
	local cfg = C.QoL
	local groupOn = cfg.ReminderGroupBuffs ~= false
	if groupOn then
		CollectGroupBuffs(kind)
	else
		wipe(groupWanted)
		wipe(covered)
	end
	if cfg.ReminderBuffs ~= false then
		CollectBuffs(covered)
	end
	for _, entry in ipairs(groupWanted) do
		wanted[#wanted + 1] = entry
	end
	if cfg.ReminderWeapons ~= false then
		CollectWeapons()
	end
	if cfg.ReminderPet ~= false then
		CollectPet()
	end
	CollectConsumables(kind)
	if cfg.ReminderAmmo ~= false then
		CollectAmmo()
	end
	if cfg.ReminderTracking ~= false then
		CollectTracking()
	end
	if cfg.ReminderTalents ~= false then
		CollectTalents()
	end
	return wanted
end

-- For the headless tests: the logic without frames.
Module.ReminderLogic = {
	GROUP_BUFFS = GROUP_BUFFS,
	Reachable = Reachable,
	IsGroupListening = function()
		return groupListening
	end,
	GroupUnits = GroupUnits,
	CountMissing = CountMissing,
	PickCast = PickCast,
	ContentKind = ContentKind,
	ShownIn = ShownIn,
	Collect = Collect,
	-- The weapon reminders alone, on an empty list.
	CollectWeapons = function()
		wipe(wanted)
		ResetEntries()
		CollectWeapons()
		return wanted
	end,
	SetLastBlessing = function(spellID)
		lastBlessing = FamilyIndex(GROUP_BUFFS.PALADIN[1], spellID) or lastBlessing
	end,
}

-- ---------------------------------------------------------------------------
-- Buttons
-- ---------------------------------------------------------------------------

local holder
local running = false
local buttons = {}

local function OnEnter(self)
	local entry = self.entry
	if not entry then
		return
	end
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	if entry.kind == "spell" then
		GameTooltip:SetSpellByID(entry.spell)
	elseif entry.kind == "item" then
		GameTooltip:SetItemByID(entry.item)
	else
		GameTooltip:AddLine(entry.reason, 1, 1, 1)
		for _, line in ipairs(entry.lines or {}) do
			GameTooltip:AddLine(line, K.Colors.secondary[1], K.Colors.secondary[2], K.Colors.secondary[3])
		end
	end
	if entry.kind == "spell" or entry.kind == "item" then
		local warn = K.Colors.warning
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(entry.reason, warn[1], warn[2], warn[3])
	end
	if entry.kind ~= "info" then
		GameTooltip:AddLine(L["Click to fix"], K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	end
	GameTooltip:Show()
end

local function OnLeave()
	GameTooltip:Hide()
end

local function CreateButton(index)
	local size = C.QoL.ReminderSize or 36
	local button = CreateFrame("Button", "KKUI_Reminder" .. index, holder, "SecureActionButtonTemplate")
	button:SetSize(size, size)
	button:RegisterForClicks("AnyUp", "AnyDown")

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.Icon = icon

	-- How many group members lack a group buff.
	local count = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(count, 12, K.FontOutlineStyle())
	count:SetPoint("BOTTOMRIGHT", -2, 3)
	button.Count = count

	K.CreateBorder(button)
	button:SetScript("OnEnter", OnEnter)
	button:SetScript("OnLeave", OnLeave)
	K.StyleButtonStates(button, 1)
	buttons[index] = button
	return button
end

-- Secure attributes for one entry. Runs out of combat only. A group refresh
-- mostly changes only the count, so a button already set up for the same
-- action on the same target keeps its attributes and icon.
local function Assign(button, entry)
	button.entry = entry
	button.Count:SetText(entry.count and entry.count > 0 and entry.count or "")

	local action = entry.spell or entry.item or entry.button or entry.icon
	if button.assignedKind == entry.kind and button.assignedAction == action and button.assignedUnit == entry.unit and button.assignedSlot == entry.slot then
		return
	end
	button.assignedKind, button.assignedAction = entry.kind, action
	button.assignedUnit, button.assignedSlot = entry.unit, entry.slot

	button:SetAttribute("type", nil)
	button:SetAttribute("unit", nil)
	button:SetAttribute("spell", nil)
	button:SetAttribute("macrotext", nil)
	button:SetAttribute("clickbutton", nil)

	if entry.kind == "spell" then
		button:SetAttribute("type", "spell")
		button:SetAttribute("unit", entry.unit)
		button:SetAttribute("spell", SpellName(entry.spell))
		button.Icon:SetTexture(C_Spell.GetSpellTexture(entry.spell))
	elseif entry.kind == "item" then
		-- Use the item, then point it at the weapon slot.
		button:SetAttribute("type", "macro")
		button:SetAttribute("macrotext", format("/use item:%d\n/use %d", entry.item, entry.slot))
		button.Icon:SetTexture(GetItemIcon(entry.item))
	elseif entry.kind == "click" then
		button:SetAttribute("type", "click")
		button:SetAttribute("clickbutton", _G[entry.button])
		button.Icon:SetTexture(entry.icon)
	else
		button.Icon:SetTexture(entry.icon)
	end
end

local function Layout(count)
	local size = C.QoL.ReminderSize or 36
	local width = count > 0 and (count * size + (count - 1) * SPACING) or size
	holder:SetSize(width, size)
	for i = 1, count do
		local button = buttons[i]
		button:SetSize(size, size)
		button:ClearAllPoints()
		button:SetPoint("LEFT", holder, "LEFT", (i - 1) * (size + SPACING), 0)
	end
end

-- ---------------------------------------------------------------------------
-- Refresh
-- ---------------------------------------------------------------------------

local function Refresh()
	if not running or InCombatLockdown() then
		return
	end
	Collect()

	for i, entry in ipairs(wanted) do
		local button = buttons[i] or CreateButton(i)
		Assign(button, entry)
		button:Show()
	end
	for i = #wanted + 1, #buttons do
		buttons[i].entry = nil
		buttons[i]:Hide()
	end
	Layout(#wanted)
	holder:SetShown(#wanted > 0)
end

-- Aura and bag events come in bursts, so one refresh covers a whole burst.
-- Refresh does nothing in combat and PLAYER_REGEN_ENABLED queues one after, so
-- pet health and aura ticks in a fight start no timers. Group changes wait a
-- little longer: a raid's auras and ranges change all the time out of combat.
local function QueueRefresh(delay)
	if not running or InCombatLockdown() then
		return
	end
	K.Coalesce("Reminders.Refresh", type(delay) == "number" and delay or REFRESH_DELAY, Refresh)
end

local function QueueGroupRefresh()
	QueueRefresh(GROUP_DELAY)
end

-- Only party and raid tokens; nameplates and targets send UNIT_AURA too. A
-- secret token cannot be read, and only comes in a fight, where nothing runs.
local function OnGroupUnitEvent(_, _, unit)
	if type(unit) ~= "string" or K.IsSecret(unit) then
		return
	end
	local prefix = strsub(unit, 1, 4)
	if prefix == "raid" or prefix == "part" then
		QueueGroupRefresh()
	end
end

local function OnUnitEvent(_, _, unit)
	if K.IsSecret(unit) then
		return
	end
	if unit == "player" or unit == "pet" then
		QueueRefresh()
	end
end

local function OnSpellcast(_, _, unit, _, spellID)
	if K.IsSecret(unit) or unit ~= "player" or K.IsSecret(spellID) then
		return
	end
	if GATHER_SPELLS[spellID] then
		lastGather = GATHER_SPELLS[spellID]
	elseif DEMON_SET[spellID] then
		lastDemon = spellID
	elseif K.Class == "PALADIN" then
		lastBlessing = FamilyIndex(GROUP_BUFFS.PALADIN[1], spellID) or lastBlessing
	end
end

-- Hidden before lockdown starts, which is the last moment a frame holding
-- secure buttons can still be hidden. With the combat setting on the row stays
-- as it was, its clicks still work but it cannot change until the fight ends.
-- Members' aura, connection and range events, listened to only while grouped,
-- out of combat and with group buffs on. UNIT_AURA fires for every nameplate
-- and target too, and in a fight nothing here would use it anyway.
local GROUP_EVENTS = { "UNIT_AURA", "UNIT_CONNECTION", "UNIT_IN_RANGE_UPDATE" }

local function UpdateGroupEvents(inCombat)
	local want = running
		and GROUP_BUFFS[K.Class] ~= nil
		and C.QoL.ReminderGroupBuffs ~= false
		and not inCombat
		and not InCombatLockdown()
		and IsInGroup()
		and true
		or false
	if want == groupListening then
		return
	end
	groupListening = want
	local valid = C_EventUtils and C_EventUtils.IsEventValid
	for _, event in ipairs(GROUP_EVENTS) do
		if want then
			if not valid or valid(event) then
				Module:RegisterEvent(event, OnGroupUnitEvent)
			end
		else
			Module:UnregisterEvent(event, OnGroupUnitEvent)
		end
	end
end

local function OnCombatStart()
	UpdateGroupEvents(true)
	if holder and not C.QoL.ReminderCombat then
		holder:Hide()
	end
end

local function OnCombatEnd()
	UpdateGroupEvents()
	QueueRefresh()
end

local function OnRosterUpdate()
	UpdateGroupEvents()
	QueueGroupRefresh()
end

-- For the per-type toggles, which apply without a reload.
function Module:RefreshReminders()
	UpdateGroupEvents()
	QueueRefresh()
end

-- The icons are secure buttons, so the row cannot be hidden in a fight.
local function HideRow()
	if running then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("Reminders.Hide", HideRow)
		return
	end
	holder:Hide()
end

function Module:StopReminders()
	running = false
	-- Nothing marks the known-spell cache stale from here on.
	knownWatched = false
	MarkSpellsDirty()
	UpdateGroupEvents()
	K.CancelCoalesce("Reminders.Refresh")
	HideRow()
	K.SetMoverEnabled("Reminders", false)
end

function Module:SetupReminders()
	running = true
	if not holder then
		local size = C.QoL.ReminderSize or 36
		holder = CreateFrame("Frame", "KKUI_Reminders", UIParent)
		holder:SetSize(size, size)
		holder:Hide()
		K.CreateMover(holder, "Reminders", L["Reminders"], { "BOTTOM", UIParent, "BOTTOM", 0, 320 }, size * 4 + SPACING * 3, size)
	end
	K.SetMoverEnabled("Reminders", true)

	-- Registered before the refresh handlers so the cache is marked stale first.
	for _, event in ipairs({ "PLAYER_LEVEL_UP", "SPELLS_CHANGED", "TRAIT_CONFIG_UPDATED", "LEARNED_SPELL_IN_SKILL_LINE" }) do
		self:RegisterEvent(event, MarkSpellsDirty)
	end
	-- From here on a spellbook change empties the known-spell cache, so it can
	-- be trusted.
	knownWatched = true
	self:RegisterEvent("LEARNED_SPELL_IN_SKILL_LINE", QueueRefresh)

	local refresh = function()
		QueueRefresh()
	end
	for _, event in ipairs({
		"PLAYER_ENTERING_WORLD",
		"WEAPON_ENCHANT_CHANGED",
		"BAG_UPDATE_DELAYED",
		"PLAYER_LEVEL_UP",
		"SPELLS_CHANGED",
		"PLAYER_MOUNT_DISPLAY_CHANGED",
		"PLAYER_CONTROL_GAINED",
		"PLAYER_CONTROL_LOST",
		"PLAYER_ALIVE",
		"PLAYER_UNGHOST",
		"PLAYER_DEAD",
		"TRAIT_CONFIG_UPDATED",
		"MINIMAP_UPDATE_TRACKING",
		"PLAYER_UPDATE_RESTING",
	}) do
		self:RegisterEvent(event, refresh)
	end
	-- Player and pet changes, filtered by the game so other units never reach us.
	-- The pet's own health tells us when it dies.
	local valid = C_EventUtils and C_EventUtils.IsEventValid
	for _, event in ipairs({ "UNIT_AURA", "UNIT_INVENTORY_CHANGED", "UNIT_PET", "UNIT_HAPPINESS" }) do
		if not valid or valid(event) then
			self:RegisterUnitEvent(event, OnUnitEvent, "player", "pet")
		end
	end
	self:RegisterUnitEvent("UNIT_HEALTH", QueueRefresh, "pet")
	-- Zone changes for the content settings, the roster and members' auras,
	-- range and connection for the group count.
	self:RegisterEvent("ZONE_CHANGED_NEW_AREA", refresh)
	self:RegisterEvent("GROUP_ROSTER_UPDATE", OnRosterUpdate)
	self:RegisterEvent("PLAYER_REGEN_ENABLED", OnCombatEnd)
	UpdateGroupEvents()
	self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", OnSpellcast, "player")
	self:RegisterEvent("PLAYER_REGEN_DISABLED", OnCombatStart)
	-- The login events are already over when this starts after a fight.
	QueueRefresh()
end
