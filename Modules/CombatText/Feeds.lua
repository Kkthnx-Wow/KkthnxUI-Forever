--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/CombatText/Feeds.lua
	Purpose:
		Reads UNIT_COMBAT for the player and the target and sends each hit to the right scroll area.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("CombatText")

local GetTime = GetTime
local IsInGroup = IsInGroup
local UnitIsUnit = UnitIsUnit
local UnitIsFriend = UnitIsFriend
local UnitCanAttack = UnitCanAttack
local IsSecret = K.IsSecret

-- How long after a cast succeeds its icon is still put on the next hit.
local ICON_WINDOW = 1.0

-- UNIT_COMBAT action names that mean the hit did nothing, with their words.
local AVOIDS = {
	MISS = L["Miss"],
	DODGE = L["Dodge"],
	PARRY = L["Parry"],
	BLOCK = L["Block"],
	RESIST = L["Resist"],
	ABSORB = L["Absorb"],
	IMMUNE = L["Immune"],
	EVADE = L["Evade"],
	DEFLECT = L["Deflect"],
	REFLECT = L["Reflect"],
}

local lastIcon, lastIconTime

-- Outgoing text may show only alone, or in a group when the player allows it.
function Module.OutgoingAllowed()
	local o = C.CombatText
	return o.Outgoing and (o.OutgoingInGroup or not IsInGroup())
end

-- The amount may be a secret value: it only goes through the game's number
-- formatter (AbbreviateNumbers with Short Numbers on, else BreakUpLargeNumbers)
-- into the message, never compared, joined or turned into text here.
local function FormatAmount(amount)
	if C.CombatText.ShortNumbers and K.AbbreviateNumbers then
		return K.AbbreviateNumbers(amount)
	end
	if BreakUpLargeNumbers then
		return BreakUpLargeNumbers(amount)
	end
	return amount
end

local function IsCrit(flagText)
	return not IsSecret(flagText) and flagText == "CRITICAL"
end

-- Damage and miss words on the target are only shown on something the player
-- can attack. A secret or missing answer counts as no.
local function CanAttackTarget()
	local canAttack = UnitCanAttack("player", "target")
	return not IsSecret(canAttack) and canAttack and true or false
end

local function CurrentIcon()
	if C.CombatText.Icons and lastIcon and lastIconTime and GetTime() - lastIconTime <= ICON_WINDOW then
		return lastIcon
	end
end

local function Incoming(action, flagText, amount, school)
	local o = C.CombatText
	local crit = IsCrit(flagText)
	if action == "WOUND" then
		if o.IncomingDamage then
			local color = crit and o.CritHighlight and K.Colors.highlight or K.Colors.negative
			Module:Spawn("Incoming", { fmt = "-%s", value = FormatAmount(amount), color = color, crit = crit })
		end
	elseif action == "HEAL" then
		if o.IncomingHeals then
			local color = crit and o.CritHighlight and K.Colors.highlight or K.Colors.positive
			Module:Spawn("Incoming", { fmt = "+%s", value = FormatAmount(amount), color = color, crit = crit })
		end
	elseif AVOIDS[action] and o.IncomingAvoids then
		Module:Spawn("Incoming", { text = AVOIDS[action], color = K.Colors.muted })
	end
end

local function Outgoing(action, flagText, amount, school)
	local o = C.CombatText
	local crit = IsCrit(flagText)
	local color
	if action == "WOUND" then
		if not CanAttackTarget() then
			return
		end
		color = o.SchoolColors and K.SchoolColor(school) or K.Colors.text
	elseif action == "HEAL" and UnitIsFriend("player", "target") then
		color = K.Colors.positive
	elseif AVOIDS[action] then
		if not CanAttackTarget() then
			return
		end
		Module:Spawn("Outgoing", { text = AVOIDS[action], color = K.Colors.muted })
		return
	else
		return
	end
	if crit and o.CritHighlight then
		color = K.Colors.highlight
	end
	Module:Spawn("Outgoing", { fmt = "%s", value = FormatAmount(amount), color = color, crit = crit, icon = CurrentIcon() })
end

local function OnUnitCombat(_, _, unit, action, flagText, amount, school)
	if IsSecret(action) then
		return
	end
	if unit == "player" then
		Incoming(action, flagText, amount, school)
	elseif unit == "target" then
		if Module.OutgoingAllowed() and not UnitIsUnit("target", "player") then
			Outgoing(action, flagText, amount, school)
		end
	end
end

local function OnCastSucceeded(_, _, unit, _, spellID)
	if IsSecret(unit) or unit ~= "player" or IsSecret(spellID) or not spellID then
		return
	end
	local texture = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)
	if texture then
		lastIcon, lastIconTime = texture, GetTime()
	end
end

-- A swing is not a spell, so the last spell's icon is dropped rather than put on it.
local function OnSwing()
	lastIcon, lastIconTime = nil, nil
end

function Module:SetupFeeds()
	lastIcon, lastIconTime = nil, nil
	self:RegisterUnitEvent("UNIT_COMBAT", OnUnitCombat, "player", "target")
	self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", OnCastSucceeded, "player")
	self:RegisterEvent("PLAYER_SWING", OnSwing)
end
