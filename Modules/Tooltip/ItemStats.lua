--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/ItemStats.lua
	Purpose:
		Shortens the green "Equip:" sentences on item tooltips: "Equip: Improves
		your chance to get a critical strike by 1%." becomes "Equip: +1% Crit". A
		line that matches no known sentence stays as the game wrote it.

		English clients only: the sentences are item and spell text, with no
		global string to build a pattern from.

		Module.ShortEquipText is a pure function, so the headless tests can feed
		it real tooltip lines.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Tooltip")

local _G = _G
local gsub = string.gsub
local strfind = string.find
local strmatch = string.match
local strsub = string.sub
local strupper = string.upper
local strlower = string.lower
local ipairs = ipairs
local type = type
local IsSecret = K.IsSecret

-- Forever writes the same bonus with different capitals depending on the item
-- ("Dodge an attack", "dodge an attack"), so every literal letter matches either
-- case. Escapes (%d, %.) and [sets] are copied as they are.
local function CaseFree(pattern)
	local out, i, n = {}, 1, #pattern
	while i <= n do
		local ch = strsub(pattern, i, i)
		if ch == "%" then
			out[#out + 1] = strsub(pattern, i, i + 1)
			i = i + 2
		elseif ch == "[" then
			local close = strfind(pattern, "]", i + 1, true)
			out[#out + 1] = strsub(pattern, i, close)
			i = close + 1
		else
			if strfind(ch, "%a") then
				ch = "[" .. strlower(ch) .. strupper(ch) .. "]"
			end
			out[#out + 1] = ch
			i = i + 1
		end
	end
	return table.concat(out)
end

-- "1.0" reads as "1". "0.5" and "1.8" stay as written.
local function Num(n)
	return (gsub(n, "%.0+$", ""))
end

local function Pct(label)
	return function(n)
		return "+" .. Num(n) .. "% " .. label
	end
end

local function Flat(label)
	return function(n)
		return "+" .. n .. " " .. label
	end
end

local N = "(%d+)"
local P = "(%d+%.?%d*)%%"

-- The wording comes from Forever tooltips captured in game and thott.bot item
-- text (see tests/test_itemstats.lua). Parry, spell hit, ranged and creature
-- attack power, healing-only and feral attack power follow the Classic sentences
-- and are not confirmed on a Forever item yet.

-- { pattern, short form }. The pattern covers the words after "Equip:" without the
-- final full stop. Order matters where one sentence is a longer form of another.
local RULES = {
	-- Critical strike
	{ "improves your chance to get a critical strike with spells by " .. P, Pct("Spell Crit") },
	{ "improves your chance to get a critical strike with all spells and attacks by " .. P, Pct("Crit and Spell Crit") },
	{ "improves your chance to get a critical strike with melee and ranged attacks by " .. P, Pct("Crit") },
	{ "improves your chance to get a critical strike by " .. P, Pct("Crit") },

	-- Hit
	{ "improves your chance to hit with spells by " .. P, Pct("Spell Hit") },
	{ "improves your chance to hit with all spells and attacks by " .. P, Pct("Hit and Spell Hit") },
	{ "improves your chance to hit with melee and ranged attacks by " .. P, Pct("Hit") },
	{ "improves your chance to hit by " .. P, Pct("Hit") },

	-- Avoidance and blocking
	{ "increases your chance to dodge an attack by " .. P, Pct("Dodge") },
	{ "increases your chance to parry an attack by " .. P, Pct("Parry") },
	{ "increases your chance to block attacks with a shield by " .. P, Pct("Block") },
	{ "increases the block value of your shield by " .. N, Flat("Block Value") },
	{ "increased defense %+" .. N, Flat("Defense") },

	-- Fewer of your attacks dodged or parried
	{
		"reduces chance to be dodged or parried by " .. P,
		function(n)
			return "-" .. Num(n) .. "% Dodged/Parried"
		end,
	},
	{
		"reduces the chance for your attacks to be dodged or parried by " .. P,
		function(n)
			return "-" .. Num(n) .. "% Dodged/Parried"
		end,
	},

	-- Attack power, feral and creature forms before the plain one
	{ "%+" .. N .. " attack power in cat, bear, and dire bear forms only", Flat("Feral Attack Power") },
	{ "increases attack power by " .. N .. " in cat, bear, dire bear, and moonkin forms only", Flat("Feral Attack Power") },
	{
		"%+" .. N .. " attack power when fighting (%a+)",
		function(n, kind)
			return "+" .. n .. " Attack Power vs " .. kind
		end,
	},
	{
		"%+" .. N .. " attack power against (%a+)",
		function(n, kind)
			return "+" .. n .. " Attack Power vs " .. kind
		end,
	},
	{
		"increases attack power by " .. N .. " when fighting (%a+)",
		function(n, kind)
			return "+" .. n .. " Attack Power vs " .. kind
		end,
	},
	{ "%+" .. N .. " ranged attack power", Flat("Ranged Attack Power") },
	{ "increases ranged attack power by " .. N, Flat("Ranged Attack Power") },
	{ "%+" .. N .. " attack power", Flat("Attack Power") },
	{ "increases attack power by " .. N, Flat("Attack Power") },

	-- Spell damage and healing
	{ "increases damage and healing done by magical spells and effects by up to " .. N, Flat("Spell Power") },
	{ "increases spell damage and healing by up to " .. N, Flat("Spell Power") },
	{
		"increases healing done by up to " .. N .. " and damage done by up to " .. N .. " for all magical spells and effects",
		function(heal, dmg)
			return "+" .. heal .. " Healing, +" .. dmg .. " Spell Damage"
		end,
	},
	{ "increases healing done by spells and effects by up to " .. N, Flat("Healing") },
	{ "increases healing done by magical spells and effects by up to " .. N, Flat("Healing") },
	{ "increases healing done by up to " .. N, Flat("Healing") },
	{ "increases damage done by magical spells and effects by up to " .. N, Flat("Spell Damage") },
	{
		"increases damage done to (%a+) by magical spells and effects by up to " .. N,
		function(kind, n)
			return "+" .. n .. " Spell Damage vs " .. kind
		end,
	},
	{
		"increases damage done by (%a+) spells and effects by up to " .. N,
		function(school, n)
			return "+" .. n .. " " .. school .. " Damage"
		end,
	},
	{
		"increases the damage done by (%a+) spells and effects by up to " .. N,
		function(school, n)
			return "+" .. n .. " " .. school .. " Damage"
		end,
	},

	-- Regeneration
	{ "restores " .. N .. " mana per 5 sec", Flat("Mana per 5 sec") },
	{ "restores " .. N .. " mana every 5 sec", Flat("Mana per 5 sec") },
	{ "restores " .. N .. " health per 5 sec", Flat("Health per 5 sec") },
	{ "restores " .. N .. " health every 5 sec", Flat("Health per 5 sec") },

	-- Spell penetration ("Resistance" singular on some items, plural on others)
	{ "your spells pierce " .. N .. " magical resistances?", Flat("Spell Penetration") },
	{ "decreases the magical resistances of your spell targets by " .. N, Flat("Spell Penetration") },

	-- Skills. Defense is matched above. Anything else named here is a weapon or
	-- combat skill ("Increased Fist Weapons +1.", "Increases Feral Combat +1.").
	{
		"increases feral combat %+" .. N,
		function(n)
			return "+" .. n .. " Feral Combat Skill"
		end,
	},
	{
		"increased ([%a][%a%- ]*) %+" .. N,
		function(skill, n)
			return "+" .. n .. " " .. skill .. " Skill"
		end,
	},
}

for _, rule in ipairs(RULES) do
	rule[1] = "^" .. CaseFree(rule[1]) .. "%.?$"
end

local function EquipPrefix()
	local p = _G.ITEM_SPELL_TRIGGER_ONEQUIP
	return type(p) == "string" and p or "Equip:"
end

-- Returns nil when the line is no "Equip:" bonus we know. A color code around the
-- line is kept.
function Module.ShortEquipText(text)
	if type(text) ~= "string" or IsSecret(text) then
		return nil
	end

	local open, body, close = strmatch(text, "^(|c%x%x%x%x%x%x%x%x)(.-)(|r)$")
	if not open then
		open, body, close = "", text, ""
	end

	local prefix = EquipPrefix()
	if strsub(body, 1, #prefix) ~= prefix then
		return nil
	end
	local words = gsub(strsub(body, #prefix + 1), "^%s+", "")
	words = gsub(words, "%s+$", "")

	for _, rule in ipairs(RULES) do
		local a, b, c = strmatch(words, rule[1])
		if a then
			return open .. prefix .. " " .. rule[2](a, b, c) .. close
		end
	end
	return nil
end

local function ShortenLines(tt)
	local name = tt:GetName()
	if not name then
		return
	end
	for i = 2, tt:NumLines() do
		local line = _G[name .. "TextLeft" .. i]
		if not line then
			break
		end
		local text = line:GetText()
		-- A cheap plain search first, since most lines never need the patterns.
		if not IsSecret(text) and text and strfind(text, "Equip:", 1, true) then
			local short = Module.ShortEquipText(text)
			if short then
				line:SetText(short)
			end
		end
	end
end

function Module:SetupItemStats()
	local locale = K.GameLocale or (GetLocale and GetLocale())
	if locale ~= "enUS" and locale ~= "enGB" then
		return
	end
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item) then
		return
	end

	local watched = {}
	for _, tipName in ipairs({ "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2", "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2" }) do
		if _G[tipName] then
			watched[_G[tipName]] = true
		end
	end

	-- Registered once. The setting is read on every tooltip, so it toggles live.
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt)
		if C.Tooltip.ShortStats and watched[tt] and not tt:IsForbidden() then
			ShortenLines(tt)
		end
	end)
end
