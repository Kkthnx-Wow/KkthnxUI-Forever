-- Short equip stat text on item tooltips (Modules/Tooltip/ItemStats.lua).
-- The lines below are real Forever tooltip text: captured in game (1.60.1) or
-- read from thott.bot item entries, unless marked "Classic wording".
local env = sandbox.env

local SECRET = "Equip: Improves your chance to hit by 9%."
env.issecretvalue = function(v)
	return v == SECRET
end

-- Capture the item post call the module registers.
local postCalls = {}
env.Enum = { TooltipDataType = { Item = 0, Spell = 1 } }
env.TooltipDataProcessor = {
	AddTooltipPostCall = function(kind, fn)
		postCalls[#postCalls + 1] = { kind = kind, fn = fn }
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Tooltip.ShortStats = true

sandbox:load("Modules/Tooltip/Core.lua")
sandbox:load("Modules/Tooltip/ItemStats.lua")
local Module = sandbox:module("Tooltip")
local Short = Module.ShortEquipText
check(type(Short) == "function", "ShortEquipText is on the module")

local function eq(input, want)
	local got = Short(input)
	check(got == want, string.format("%q -> %q (got %q)", input, tostring(want), tostring(got)))
end

-- Critical strike: rating lines (in game) and spell-text lines (thott.bot)
eq("Equip: Improves your chance to get a critical strike by 1%.", "Equip: +1% Crit")
eq("Equip: Improves your chance to get a critical strike by 1.0%.", "Equip: +1% Crit")
eq("Equip: Improves your chance to get a critical strike by 0.5%.", "Equip: +0.5% Crit")
eq("Equip: Improves your chance to get a critical strike by 0.4%.", "Equip: +0.4% Crit")
eq("Equip: Improves your chance to get a Critical Strike with Melee and Ranged attacks by 1%.", "Equip: +1% Crit") -- Blackhand's Breadth
eq("Equip: Improves your chance to get a Critical Strike with Spells by 1%.", "Equip: +1% Spell Crit") -- Eye of the Beast
eq("Equip: Improves your chance to get a critical strike with spells by 1%.", "Equip: +1% Spell Crit") -- set bonus wording
eq("Equip: Improves your chance to get a critical strike with all spells and attacks by 2%.", "Equip: +2% Crit and Spell Crit")

-- Hit
eq("Equip: Improves your chance to hit by 1%.", "Equip: +1% Hit")
eq("Equip: Improves your chance to hit by 0.8%.", "Equip: +0.8% Hit")
eq("Equip: Improves your chance to hit by 1.5%.", "Equip: +1.5% Hit")
eq("Equip: Improves your chance to hit by 1.8%.", "Equip: +1.8% Hit")
eq("Equip: Improves your chance to hit with spells by 1%.", "Equip: +1% Spell Hit") -- Classic wording

-- Avoidance and blocking
eq("Equip: Increases your chance to Dodge an attack by 1.0%.", "Equip: +1% Dodge")
eq("Equip: Increases your chance to dodge an attack by 2%.", "Equip: +2% Dodge")
eq("Equip: Increases your chance to parry an attack by 1%.", "Equip: +1% Parry") -- Classic wording
eq("Equip: Increases your chance to Block attacks with a shield by 2.0%.", "Equip: +2% Block")
eq("Equip: Increases the Block Value of your shield by 12.", "Equip: +12 Block Value")
eq("Equip: Increases the Block Value of your shield by 15.", "Equip: +15 Block Value")
eq("Equip: Increased Defense +3.", "Equip: +3 Defense")
eq("Equip: Increased Defense +9.", "Equip: +9 Defense")
eq("Equip: Reduces chance to be Dodged or Parried by 2.0%.", "Equip: -2% Dodged/Parried")

-- Attack power
eq("Equip: +14 Attack Power.", "Equip: +14 Attack Power")
eq("Equip: +48 Attack Power.", "Equip: +48 Attack Power")
eq("Equip: Increases attack power by 20.", "Equip: +20 Attack Power") -- Classic wording
eq("Equip: +24 ranged Attack Power.", "Equip: +24 Ranged Attack Power") -- Classic wording
eq("Equip: +45 Attack Power when fighting Undead.", "Equip: +45 Attack Power vs Undead") -- Classic wording
eq("Equip: +30 Attack Power against Undead.", "Equip: +30 Attack Power vs Undead") -- set bonus wording
eq("Equip: Increases attack power by 140 in Cat, Bear, Dire Bear, and Moonkin forms only.", "Equip: +140 Feral Attack Power")

-- Spell damage and healing
eq("Equip: Increases damage and healing done by magical spells and effects by up to 15.", "Equip: +15 Spell Power")
eq("Equip: Increases damage and healing done by magical spells and effects by up to 68.", "Equip: +68 Spell Power")
eq("Equip: Increases healing done by up to 40 and damage done by up to 13 for all magical spells and effects.", "Equip: +40 Healing, +13 Spell Damage")
eq("Equip: Increases healing done by up to 16 and damage done by up to 6 for all magical spells and effects.", "Equip: +16 Healing, +6 Spell Damage")
eq("Equip: Increases healing done by spells and effects by up to 22.", "Equip: +22 Healing") -- Classic wording
eq("Equip: Increases damage done by magical spells and effects by up to 21.", "Equip: +21 Spell Damage")
eq("Equip: Increases damage done by Holy spells and effects by up to 18.", "Equip: +18 Holy Damage")
eq("Equip: Increases damage done by Arcane spells and effects by up to 7.", "Equip: +7 Arcane Damage")
eq("Equip: Increases damage done by Nature spells and effects by up to 7.", "Equip: +7 Nature Damage")
eq("Equip: Increases damage done by Shadow spells and effects by up to 24.", "Equip: +24 Shadow Damage") -- Classic wording
eq("Equip: Increases damage done to Beasts by magical spells and effects by up to 26.", "Equip: +26 Spell Damage vs Beasts")

-- Regeneration
eq("Equip: Restores 3 mana per 5 sec.", "Equip: +3 Mana per 5 sec")
eq("Equip: Restores 6 Mana per 5 sec.", "Equip: +6 Mana per 5 sec")
eq("Equip: Restores 8 health per 5 sec.", "Equip: +8 Health per 5 sec")
eq("Equip: Restores 14 Health per 5 sec.", "Equip: +14 Health per 5 sec")

-- Spell penetration, both forms seen on Forever
eq("Equip: Your spells pierce 6 Magical Resistance.", "Equip: +6 Spell Penetration")
eq("Equip: Your spells pierce 3 Magical Resistances.", "Equip: +3 Spell Penetration")

-- Skills
eq("Equip: Increased Fist Weapons +1.", "Equip: +1 Fist Weapons Skill") -- Bloody Claws of Attack
eq("Equip: Increases Feral Combat +1.", "Equip: +1 Feral Combat Skill")
eq("Equip: Increased Two-handed Swords +3.", "Equip: +3 Two-handed Swords Skill")

-- Color codes around the line survive.
eq("|cff1eff00Equip: Improves your chance to hit by 1%.|r", "|cff1eff00Equip: +1% Hit|r")

-- Lines that must stay untouched
eq("Equip: Increases the Block Value of your shield by 30% while Holy Shield is active.", nil)
eq("Equip: Increases damage and healing done by magical spells and effects by up to 15. This effect is doubled in Marsh and Swamp areas.", nil)
eq("Equip: Increases spell damage and healing by up to 18. Grants an additional 18 spell damage against Demons.", nil)
eq("Equip: Restores 5 Mana per 5 sec. Restores an additional 10 Mana per 5 sec in Forest and Grassland areas.", nil)
eq("Equip: Your spells pierce 3 Magical Resistances. Gain an additional 7 Spell Piercing in Forest and Grassland areas.", nil)
eq("Equip: Restores 30 Health per 5 sec in Swamp areas.", nil)
eq("Equip: Increases movement speed by 8% and restores 60 health every 5 sec.", nil)
eq("Equip: Increases mount speed by 7% in Desert areas.", nil)
eq("Equip: When struck in combat, has a chance to energize you for 66 to 110 mana. This effect cannot occur more than once every 15 sec.", nil)
eq("Equip: Increases your effective stealth level by 2.", nil)
eq("Use: Increases your chance to Dodge by 20% for 20 sec or until you Dodge 3 attacks. (6 min cooldown)", nil)
eq("+10 Hit Rating", nil)
eq("Improves your chance to hit by 1%.", nil) -- no Equip: prefix
eq("", nil)
eq(nil, nil)
eq(SECRET, nil)

-- The tooltip hook: rewrites only matching lines, only on watched tooltips.
local function newLine(text)
	return {
		text = text,
		GetText = function(self)
			return self.text
		end,
		SetText = function(self, t)
			self.text = t
		end,
	}
end
local function newTip(name, lines)
	local tip = {
		GetName = function()
			return name
		end,
		NumLines = function()
			return #lines
		end,
		IsForbidden = function()
			return false
		end,
	}
	for i, text in ipairs(lines) do
		env[name .. "TextLeft" .. i] = newLine(text)
	end
	env[name] = tip
	return tip
end

local tip = newTip("GameTooltip", {
	"Blackhand's Breadth",
	"+10 Stamina",
	"Equip: Improves your chance to get a Critical Strike with Melee and Ranged attacks by 1%.",
	"Equip: Increases mount speed by 7% in Desert areas.",
})
local shop = newTip("ShoppingTooltip1", { "Ring", "Equip: Restores 6 Mana per 5 sec." })
local other = newTip("SomeAddonTooltip", { "Ring", "Equip: Restores 6 Mana per 5 sec." })

Module:SetupItemStats()
check(#postCalls == 1 and postCalls[1].kind == env.Enum.TooltipDataType.Item, "one item post call registered")
local hook = postCalls[1] and postCalls[1].fn

hook(tip, {})
check(env.GameTooltipTextLeft3.text == "Equip: +1% Crit", "GameTooltip equip line shortened")
check(env.GameTooltipTextLeft4.text == "Equip: Increases mount speed by 7% in Desert areas.", "unknown equip line untouched")
check(env.GameTooltipTextLeft2.text == "+10 Stamina", "base stat untouched")
check(env.GameTooltipTextLeft1.text == "Blackhand's Breadth", "title untouched")

hook(shop, {})
check(env.ShoppingTooltip1TextLeft2.text == "Equip: +6 Mana per 5 sec", "compare tooltip shortened")
hook(other, {})
check(env.SomeAddonTooltipTextLeft2.text == "Equip: Restores 6 Mana per 5 sec.", "unwatched tooltip untouched")

-- Live toggle off: a fresh line stays long.
C.Tooltip.ShortStats = false
env.ShoppingTooltip1TextLeft2.text = "Equip: Restores 6 Mana per 5 sec."
hook(shop, {})
check(env.ShoppingTooltip1TextLeft2.text == "Equip: Restores 6 Mana per 5 sec.", "setting off leaves lines alone")
C.Tooltip.ShortStats = true

-- Other locales register nothing.
postCalls = {}
local saved = K.GameLocale
K.GameLocale = "deDE"
Module:SetupItemStats()
check(#postCalls == 0, "non-English client registers no hook")
K.GameLocale = saved
