--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/SecondaryStats.lua
	Purpose:
		A small movable readout of the combat stats that matter for your class,
		so they can be watched without opening the character sheet.

		Forever runs Classic Era content, where mastery and versatility do not
		exist and haste barely appears on gear. The readout shows attack power,
		spell power, healing, crit, hit, dodge and mana regen instead, picked by
		class: a warrior sees no spell power and a mage sees no attack power. Hit
		adds the rating bonus the way the game's own sheet does, and a hunter sees
		ranged hit.

		The game can hide stats from addons while unit stats are restricted. A
		hidden value keeps its last reading and catches up once readable again.
		Updates are driven by the stat events and by changes to your own buffs,
		gathered into one refresh a fraction of a second later.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local IsSecret = K.IsSecret
local format = string.format
local max = math.max
local concat = table.concat
local ipairs = ipairs
local UnitClass = UnitClass
local UnitAttackPower = UnitAttackPower
local UnitRangedAttackPower = UnitRangedAttackPower
local GetCritChance, GetSpellCritChance, GetRangedCritChance = GetCritChance, GetSpellCritChance, GetRangedCritChance
local GetSpellBonusDamage, GetSpellBonusHealing = GetSpellBonusDamage, GetSpellBonusHealing
local GetHitModifier, GetRangedHitModifier, GetSpellHitModifier = GetHitModifier, GetRangedHitModifier, GetSpellHitModifier
local GetCombatRatingBonus = GetCombatRatingBonus
local GetManaRegen = GetManaRegen
-- Combat rating ids from the game's own character sheet code.
local CR_HIT_MELEE = _G.CR_HIT_MELEE or 6
local CR_HIT_RANGED = _G.CR_HIT_RANGED or 7
local CR_HIT_SPELL = _G.CR_HIT_SPELL or 8
local GetDodgeChance = GetDodgeChance

-- Spell schools from holy (2) to arcane (7). Physical (1) has no spell bonus.
local FIRST_SCHOOL, LAST_SCHOOL = 2, 7
local DELAY = 0.2

local frame, watcher
local shown
local values = {}

-- Read one stat. Returns nil while it is hidden or the call is missing, so the
-- old value stays on screen.
local function Read(fn, ...)
	if not fn then
		return nil
	end
	local value = fn(...)
	if IsSecret(value) or value == nil then
		return nil
	end
	return value
end

-- Attack power as the sheet shows it, base plus buffs minus debuffs.
local function TotalPower(fn)
	if not fn then
		return nil
	end
	local base, pos, neg = fn("player")
	if IsSecret(base) or base == nil or IsSecret(pos) or IsSecret(neg) then
		return nil
	end
	return base + (pos or 0) + (neg or 0)
end

-- The best value across the spell schools, which is what a caster cares about.
local function BestSchool(fn)
	if not fn then
		return nil
	end
	local best
	for school = FIRST_SCHOOL, LAST_SCHOOL do
		local value = fn(school)
		if not IsSecret(value) and value ~= nil then
			best = best and max(best, value) or value
		end
	end
	return best
end

-- Hit as the game's own sheet adds it up, the talent and gear modifier plus
-- any bonus from hit rating. The rating ids are the sheet's own CR_ globals.
local function Hit(modifier, rating)
	local value = Read(modifier)
	if value == nil then
		return nil
	end
	local bonus = rating and Read(GetCombatRatingBonus, rating)
	return value + (bonus or 0)
end

-- Mana per 5 seconds, outside and inside the five second rule. Both come back
-- in one call, so they share a line.
local function ManaRegen()
	if not GetManaRegen then
		return nil
	end
	local base, casting = GetManaRegen()
	if IsSecret(base) or IsSecret(casting) or base == nil or casting == nil then
		return nil
	end
	return format("%d / %d", base * 5 + 0.5, casting * 5 + 0.5)
end

-- Each stat. How to read it, its label, its colour and how to print it.
local STATS = {
	ap = { read = function() return TotalPower(UnitAttackPower) end, label = L["Attack Power"], color = K.Colors.warning, fmt = "%d" },
	rap = { read = function() return TotalPower(UnitRangedAttackPower) end, label = L["Ranged Power"], color = K.Colors.warning, fmt = "%d" },
	sp = { read = function() return BestSchool(GetSpellBonusDamage) end, label = L["Spell Power"], color = K.Colors.accent, fmt = "%d" },
	heal = { read = function() return Read(GetSpellBonusHealing) end, label = L["Healing"], color = K.Colors.positive, fmt = "%d" },
	crit = { read = function() return Read(GetCritChance) end, label = L["Crit"], color = K.Colors.highlight, fmt = "%.2f%%" },
	rcrit = { read = function() return Read(GetRangedCritChance) end, label = L["Crit"], color = K.Colors.highlight, fmt = "%.2f%%" },
	spellcrit = { read = function() return BestSchool(GetSpellCritChance) end, label = L["Spell Crit"], color = K.Colors.highlight, fmt = "%.2f%%" },
	hit = { read = function() return Hit(GetHitModifier, CR_HIT_MELEE) end, label = L["Hit"], color = K.Colors.info, fmt = "%.2f%%" },
	rhit = { read = function() return Hit(GetRangedHitModifier, CR_HIT_RANGED) end, label = L["Hit"], color = K.Colors.info, fmt = "%.2f%%" },
	spellhit = { read = function() return Hit(GetSpellHitModifier, CR_HIT_SPELL) end, label = L["Spell Hit"], color = K.Colors.info, fmt = "%.2f%%" },
	dodge = { read = function() return Read(GetDodgeChance) end, label = L["Dodge"], color = K.Colors.secondary, fmt = "%.2f%%" },
	mp5 = { read = ManaRegen, label = L["Mana Regen"], color = K.Colors.positive, fmt = "%s" },
}

-- Which stats each class sees, in display order. Hybrids get both sides, since a
-- druid or paladin may be either depending on gear and talents.
local PHYSICAL = { "ap", "crit", "hit", "dodge" }
local CASTER = { "sp", "spellcrit", "spellhit", "mp5" }
local HEALER_CASTER = { "sp", "heal", "spellcrit", "spellhit", "mp5" }
local HYBRID = { "ap", "crit", "hit", "sp", "heal", "spellcrit", "spellhit" }
local BY_CLASS = {
	WARRIOR = PHYSICAL,
	ROGUE = PHYSICAL,
	HUNTER = { "rap", "rcrit", "rhit", "dodge" },
	MAGE = CASTER,
	WARLOCK = CASTER,
	PRIEST = HEALER_CASTER,
	PALADIN = HYBRID,
	SHAMAN = HYBRID,
	DRUID = HYBRID,
}

local function Collect()
	for _, key in ipairs(shown) do
		local value = STATS[key].read()
		if value ~= nil then
			values[key] = value
		end
	end
end

-- Aura changes refresh this several times a second in combat, so the line table
-- is reused and the text is only set when it reads differently.
local lines = {}
local lastText

local function Render()
	for index, key in ipairs(shown) do
		local stat = STATS[key]
		if not stat.prefix then
			stat.prefix = K.RGBToHex(stat.color) .. stat.label .. "|r  "
		end
		lines[index] = stat.prefix .. format(stat.fmt, values[key] or 0)
	end
	for index = #shown + 1, #lines do
		lines[index] = nil
	end
	local text = concat(lines, "\n")
	if text == lastText then
		return
	end
	lastText = text
	frame.Text:SetText(text)
	frame:SetSize(frame.Text:GetStringWidth() + 4, frame.Text:GetStringHeight() + 4)
end

local function Refresh()
	Collect()
	Render()
end

local function Queue()
	K.Coalesce("SecondaryStats.Refresh", DELAY, Refresh)
end

function Module:RestyleStats()
	if frame then
		K.SetFont(frame.Text, C.QoL.StatsSize or 13, K.FontOutlineStyle())
		-- Same text in a new font still needs a new frame size.
		lastText = nil
		Render()
	end
end

-- Some of these events only exist on certain clients. Registering an unknown one
-- is an error, so each is checked first where the client can say.
local function SafeRegister(event, unit)
	local util = C_EventUtils
	if util and util.IsEventValid and not util.IsEventValid(event) then
		return
	end
	if unit then
		watcher:RegisterUnitEvent(event, unit)
	else
		watcher:RegisterEvent(event)
	end
end

function Module:SetupSecondaryStats()
	local _, class = UnitClass("player")
	shown = BY_CLASS[class] or HYBRID

	if not frame then
		frame = CreateFrame("Frame", nil, UIParent)
		frame:SetSize(120, 60)
		frame:EnableMouse(false)
		frame.Text = frame:CreateFontString(nil, "OVERLAY")
		frame.Text:SetPoint("TOPLEFT", 2, -2)
		frame.Text:SetJustifyH("LEFT")
		frame.Text:SetSpacing(2)
		K.CreateMover(frame, "SecondaryStats", L["On-Screen Stats"], { "TOPLEFT", UIParent, "TOPLEFT", 12, -240 })
		-- A frame of its own, since the module keeps one unit list per event.
		watcher = CreateFrame("Frame")
		watcher:SetScript("OnEvent", Queue)
	end
	frame:Show()
	K.SetMoverEnabled("SecondaryStats", true)
	self:RestyleStats()

	for _, event in ipairs({ "COMBAT_RATING_UPDATE", "PLAYER_DAMAGE_DONE_MODS", "SPELL_POWER_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "CHARACTER_POINTS_CHANGED" }) do
		SafeRegister(event)
	end
	-- Only your own stats are of interest, so the unit events listen to the
	-- player alone rather than to every unit in the game.
	for _, event in ipairs({ "UNIT_AURA", "UNIT_STATS", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER" }) do
		SafeRegister(event, "player")
	end

	Refresh()
end

function Module:StopSecondaryStats()
	watcher:UnregisterAllEvents()
	K.CancelCoalesce("SecondaryStats.Refresh")
	frame:Hide()
	K.SetMoverEnabled("SecondaryStats", false)
end
