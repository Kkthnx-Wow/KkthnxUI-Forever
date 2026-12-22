-- Reminders, weapons: on Forever a poison, a shaman imbue or a warlock stone (an
-- imbue) sits on a weapon beside an oil or a stone (a temporary enchant), so a
-- reminder for one must not be hidden by the other.

local env = sandbox.env

local MAIN, OFF = 16, 17
local IMBUE, TEMPORARY = 3, 2

-- Item IDs used below.
local SWORD, MACE = 1001, 1002
local INSTANT_POISON, DEADLY_POISON = 6947, 2892
local WIZARD_OIL, SHARP_STONE, WEIGHT_STONE = 20750, 12404, 12643
local MAJOR_SPELLSTONE, MAJOR_FIRESTONE = 13603, 13701
local ROCKBITER = 8017

local world

local function reset()
	world = {
		equipped = {}, -- [slot] = itemID
		enchants = {}, -- [slot] = { enchantType, ... }
		bags = {}, -- [itemID] = count
		known = {},
		levels = {}, -- [itemID] = level it asks for, nothing while it has not loaded
	}
end
reset()

env.Enum = { ItemEnchantType = { None = 0, Permanent = 1, Temporary = TEMPORARY, Imbue = IMBUE } }
env.GetInventoryItemID = function(_, slot)
	return world.equipped[slot]
end
env.C_Item = {
	GetItemCount = function(id)
		return world.bags[id] or 0
	end,
	GetItemInfo = function(id)
		if world.levels[id] then
			return "Item", "item:" .. id, 1, 1, world.levels[id]
		end
	end,
	GetItemInfoInstant = function(id)
		-- Weapons are class 2; a sword is subclass 7, a mace 4 (blunt).
		local sub = (id == SWORD and 7) or (id == MACE and 4) or nil
		if sub then
			return id, nil, nil, nil, nil, 2, sub
		end
	end,
	GetWeaponEnchantInfo = function(weaponSlot)
		local list = {}
		for _, kind in ipairs(world.enchants[weaponSlot == 0 and MAIN or OFF] or {}) do
			list[#list + 1] = { hasEnchant = true, enchantType = kind }
		end
		return list
	end,
}
env.C_SpellBook = {
	IsSpellKnown = function(id)
		return world.known[id] and true or false
	end,
	GetNumSpellBookSkillLines = function()
		return 0
	end,
}
env.C_Spell = {
	GetSpellName = function()
		return nil
	end,
	GetSpellTexture = function(id)
		return id
	end,
	GetSpellInfo = function()
		return nil
	end,
}

local K = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/Reminders.lua")
local R = sandbox:module("QoL").ReminderLogic
check(type(R.CollectWeapons) == "function", "the weapon check is reachable")

local function items()
	local out = {}
	for _, e in ipairs(R.CollectWeapons()) do
		out[#out + 1] = e.kind == "item" and (e.item .. "@" .. e.slot) or ("spell" .. e.spell)
	end
	table.sort(out) -- as strings
	return table.concat(out, " ")
end

-- Rogue: a stone on the blade does not hide a missing poison, and a poison
-- under it is enough.
K.Class = "ROGUE"
reset()
world.equipped[MAIN], world.equipped[OFF] = SWORD, SWORD
world.bags[INSTANT_POISON], world.bags[DEADLY_POISON] = 5, 5
world.enchants[MAIN] = { TEMPORARY }
world.enchants[OFF] = { TEMPORARY }
check(items() == DEADLY_POISON .. "@17 " .. INSTANT_POISON .. "@16", "rogue: a stone does not hide missing poisons")
world.enchants[MAIN] = { IMBUE, TEMPORARY }
world.enchants[OFF] = { IMBUE }
check(items() == "", "rogue: poisoned on both hands asks for nothing")
world.enchants[MAIN], world.enchants[OFF] = {}, {}
world.bags[WIZARD_OIL] = 3
check(not items():find(tostring(WIZARD_OIL)), "rogue: never asked for an oil, as before")

-- A higher rank bought ahead of time is passed over for one the level allows.
local DEADLY_LOW = 2893
reset()
world.equipped[MAIN], world.equipped[OFF] = SWORD, SWORD
world.enchants[MAIN] = { IMBUE }
for id = 1, 30000 do
	world.levels[id] = 61
end
world.levels[DEADLY_POISON] = 60
world.bags[DEADLY_LOW], world.bags[DEADLY_POISON] = 5, 5
check(items() == DEADLY_POISON .. "@17", "rogue: a poison above your level is not offered")
world.bags[DEADLY_POISON] = 0
check(items() == "", "rogue: with only a poison above your level nothing is asked for")

-- Shaman: an oil does not hide a missing imbue.
K.Class = "SHAMAN"
reset()
world.equipped[MAIN] = MACE
world.known[ROCKBITER] = true
world.enchants[MAIN] = { TEMPORARY }
check(items() == "spell" .. ROCKBITER, "shaman: an oil does not hide a missing imbue")
world.enchants[MAIN] = { IMBUE }
check(items() == "", "shaman: imbued asks for nothing")

-- Warlock: the stone is an imbue, used on the main hand, and an oil is asked for
-- on its own.
K.Class = "WARLOCK"
reset()
world.equipped[MAIN] = SWORD
world.bags[MAJOR_FIRESTONE], world.bags[MAJOR_SPELLSTONE], world.bags[WIZARD_OIL] = 1, 1, 2
check(items() == MAJOR_SPELLSTONE .. "@16 " .. WIZARD_OIL .. "@16", "warlock: bare weapon asks for a spellstone and an oil")
world.enchants[MAIN] = { TEMPORARY }
check(items() == MAJOR_SPELLSTONE .. "@16", "warlock: an oil does not hide a missing stone")
world.enchants[MAIN] = { IMBUE }
check(items() == WIZARD_OIL .. "@16", "warlock: a stone does not hide a missing oil")
world.bags[MAJOR_SPELLSTONE] = 0
world.enchants[MAIN] = {}
check(items():find(MAJOR_FIRESTONE .. "@16"), "warlock: a firestone when that is what the bags hold")

-- Everyone else: oil or the stone for the edge, and only the temporary slot counts.
K.Class = "WARRIOR"
reset()
world.equipped[MAIN] = MACE
world.bags[SHARP_STONE], world.bags[WEIGHT_STONE] = 1, 1
check(items() == WEIGHT_STONE .. "@16", "warrior: a mace gets a weightstone")
world.enchants[MAIN] = { TEMPORARY }
check(items() == "", "warrior: a stone on asks for nothing")

-- An enchant the client gives no type counts as either kind, so nothing is
-- asked for on a guess.
K.Class = "ROGUE"
reset()
world.equipped[MAIN] = SWORD
world.bags[INSTANT_POISON] = 5
env.C_Item.GetWeaponEnchantInfo = function(weaponSlot)
	return weaponSlot == 0 and { { hasEnchant = true } } or {}
end
check(items() == "", "an enchant with no type counts as a poison")
