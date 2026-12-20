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

-- A hit that was taken in full still arrives as damage, of zero, with one of
-- these flags. The game's own text shows the word for them too.
local SOAKED = { ABSORB = true, BLOCK = true, RESIST = true }

-- The icon may be a secret value, so only its time says whether there is one.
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

-- The word for a hit that was absorbed, blocked or resisted, or nil.
local function SoakedWord(flagText)
	if not IsSecret(flagText) and SOAKED[flagText] then
		return AVOIDS[flagText]
	end
end

-- The amount in front of that word, empty when it is zero. A secret cannot be
-- compared with zero, so the game's own string functions do it.
local function SoakedAmount(amount, prefix)
	local util = C_StringUtil
	if util and util.TruncateWhenZero and util.WrapString then
		return util.WrapString(util.TruncateWhenZero(amount), prefix, " ")
	end
	return ""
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
	if C.CombatText.Icons and lastIconTime and GetTime() - lastIconTime <= ICON_WINDOW then
		return lastIcon
	end
end

local function Incoming(action, flagText, amount, school)
	local o = C.CombatText
	local crit = IsCrit(flagText)
	local word = action == "WOUND" and SoakedWord(flagText)
	if word and o.IncomingAvoids then
		local value = o.IncomingDamage and SoakedAmount(amount, "-") or ""
		Module:Spawn("Incoming", { fmt = "%s" .. word, value = value, color = K.Colors.muted })
	elseif word then
		-- The words are off. What came through still shows, and nothing for a zero.
		if o.IncomingDamage then
			Module:Spawn("Incoming", { fmt = "%s", value = SoakedAmount(amount, "-"), color = K.Colors.negative })
		end
	elseif action == "WOUND" then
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
		local word = SoakedWord(flagText)
		if word then
			Module:Spawn("Outgoing", { fmt = "%s" .. word, value = SoakedAmount(amount, ""), color = K.Colors.muted, icon = CurrentIcon() })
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

-- Hits on a self target already show as incoming. A secret answer counts as
-- someone else.
local function TargetIsSelf()
	local isSelf = UnitIsUnit("target", "player")
	return not IsSecret(isSelf) and isSelf
end

local function OnUnitCombat(_, _, unit, action, flagText, amount, school)
	if IsSecret(action) then
		return
	end
	if unit == "player" then
		Incoming(action, flagText, amount, school)
	elseif unit == "target" then
		if Module.OutgoingAllowed() and not TargetIsSelf() then
			Outgoing(action, flagText, amount, school)
		end
	end
end

local function OnCastSucceeded(_, _, unit, _, spellID)
	if IsSecret(unit) or unit ~= "player" or not (IsSecret(spellID) or spellID) then
		return
	end
	-- A secret spell ID still gives its icon, which is then secret as well.
	local texture = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)
	if IsSecret(texture) or texture then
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
