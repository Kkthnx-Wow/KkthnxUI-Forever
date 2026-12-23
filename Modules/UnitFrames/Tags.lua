--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Tags.lua
	Purpose:
		Custom oUF text tags. Health and power can be secret numbers, so those values
		are not tags (see Elements/Texts.lua).

		A tag may return a secret string, which oUF handles, but must never measure or
		slice one. Every string operation below checks for a secret first.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local oUF = K.oUF
local IsSecret = K.IsSecret

local UnitName = UnitName
local UnitEffectiveLevel = UnitEffectiveLevel
local UnitClass = UnitClass
local UnitClassification = UnitClassification
local UnitInPartyIsAI = UnitInPartyIsAI
local UnitIsAFK = UnitIsAFK
local UnitIsBattlePetCompanion = UnitIsBattlePetCompanion
local UnitIsConnected = UnitIsConnected
local UnitIsCorpse = UnitIsCorpse
local UnitIsDND = UnitIsDND
local UnitIsPlayer = UnitIsPlayer
local UnitExists = UnitExists
local UnitDetailedThreatSituation = UnitDetailedThreatSituation
local GetThreatStatusColor = GetThreatStatusColor
local IsInGroup = IsInGroup
local IsInRaid = IsInRaid
local UnitInRaid = UnitInRaid
local GetRaidRosterInfo = GetRaidRosterInfo
local floor = math.floor
local format = string.format

-- Forever gives a player's surname as UnitName's second value, not a realm.
-- Blizzard's own GetUnitName joins the two with this separator.
local nameConsts = Constants and Constants.CharacterNameSeparatorConsts
local SURNAME_SEPARATOR = nameConsts and nameConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "

-- Names

-- oUF's [raidcolor] only knows about players, so every NPC comes out white.
-- This covers reactions as well, and grays out anyone who has dropped
-- connection.
oUF.Tags.Methods["kkui:namecolor"] = function(unit)
	if not C.Unitframe.NameColor then
		return ""
	end

	-- The Class fill already carries the color, so the name stays white. The Dark
	-- and Gradient fills do not.
	if C.Unitframe.HealthColor == "Class" then
		return ""
	end

	if not UnitIsConnected(unit) then
		return K.ColorHex("disabled")
	end

	-- Either flag can be a secret boolean on restricted units, and testing one
	-- throws. Such a name stays uncolored, as UnitBorderColor in Bars.lua does.
	local isPlayer = UnitIsPlayer(unit)
	local isAI = UnitInPartyIsAI(unit)
	if IsSecret(isPlayer) or IsSecret(isAI) then
		return ""
	end

	local color
	if isPlayer or isAI then
		-- A secret class token cannot be used as a table key, so the client looks the
		-- color up.
		local _, class = UnitClass(unit)
		if IsSecret(class) then
			color = C_ClassColor.GetClassColor(class)
		elseif class then
			color = oUF.colors.class[class]
		end
	else
		local reaction = K.UnitReactionIndex(unit)
		if reaction then
			color = oUF.colors.reaction[reaction]
		end
	end

	return color and color:GenerateHexColorMarkup() or ""
end
oUF.Tags.Events["kkui:namecolor"] = "UNIT_NAME_UPDATE UNIT_FACTION UNIT_CONNECTION"

-- Every name is also bounded by its width, so this is the extra cap for short
-- names on wide frames. Byte level string.sub would cut a multibyte character
-- in half. Without the UTF8 helpers the full name is returned.
local function TrimName(name, limit, ellipsis)
	local utf8len, utf8sub = string.utf8len, string.utf8sub
	if limit > 0 and utf8len and utf8sub and utf8len(name) > limit then
		return utf8sub(name, 1, limit) .. (ellipsis and "..." or "")
	end
	return name
end

-- The name passed in is already known not to be secret. NPCs and players
-- without a surname have no second value, and a secret surname cannot be
-- joined, so it is left off.
local function FullName(name, surname)
	if C.Unitframe.FirstNameOnly or IsSecret(surname) or not surname or surname == "" then
		return name
	end
	return name .. SURNAME_SEPARATOR .. surname
end

-- Shared with config mode, so a made up name is cut the way a real one would
-- be. Callers pass a plain string.
function K.FormatPartyName(name)
	local limit = C.Unitframe.Party.NameLength or 0
	if limit <= 0 then
		limit = C.Unitframe.NameLength or 0
	end
	return TrimName(name, limit, true)
end

-- The rule of every other frame, boss included.
function K.FormatName(name)
	return TrimName(name, C.Unitframe.NameLength or 0, true)
end

function K.FormatRaidName(name)
	return TrimName(name, C.Unitframe.Raid.NameLength or 7, false)
end

oUF.Tags.Methods["kkui:name"] = function(unit)
	local name, surname = UnitName(unit)
	if not name then
		return ""
	end
	-- A restricted name is a secret string and passes through uncut.
	if IsSecret(name) then
		return name
	end

	return TrimName(FullName(name, surname), C.Unitframe.NameLength or 0, true)
end
oUF.Tags.Events["kkui:name"] = "UNIT_NAME_UPDATE"

-- The small frames have no room for a surname, whatever First Name Only says.
oUF.Tags.Methods["kkui:firstname"] = function(unit)
	local name = UnitName(unit)
	if not name then
		return ""
	end
	if IsSecret(name) then
		return name
	end
	return TrimName(name, C.Unitframe.NameLength or 0, true)
end
oUF.Tags.Events["kkui:firstname"] = "UNIT_NAME_UPDATE"

-- Zero follows the shared Name Length.
oUF.Tags.Methods["kkui:nameparty"] = function(unit)
	local name, surname = UnitName(unit)
	if not name then
		return ""
	end
	if IsSecret(name) then
		return name
	end
	return K.FormatPartyName(FullName(name, surname))
end
oUF.Tags.Events["kkui:nameparty"] = "UNIT_NAME_UPDATE"

-- For the narrow raid frames: the first few characters, no ellipsis.
oUF.Tags.Methods["kkui:nameshort"] = function(unit)
	local name = UnitName(unit)
	if not name then
		return ""
	end
	if IsSecret(name) then
		return name
	end
	-- Always the first name alone. The cut is only a few letters, so a surname
	-- would only ever show as a stray letter after a short first name.
	return K.FormatRaidName(name)
end
oUF.Tags.Events["kkui:nameshort"] = "UNIT_NAME_UPDATE"

-- Status

-- Both flags carry SecretInChatMessagingLockdown, so the booleans themselves
-- can be secret, and branching on one would error.
oUF.Tags.Methods["kkui:afkdnd"] = function(unit)
	local afk, dnd = UnitIsAFK(unit), UnitIsDND(unit)
	if IsSecret(afk) or IsSecret(dnd) then
		return ""
	end

	if afk then
		return " " .. K.ColorText("muted", CHAT_FLAG_AFK or "<AFK>")
	elseif dnd then
		return " " .. K.ColorText("muted", CHAT_FLAG_DND or "<DND>")
	end
	return ""
end
oUF.Tags.Events["kkui:afkdnd"] = "PLAYER_FLAGS_CHANGED"

-- Level plus the classification shorthand, so "60+" reads as an elite.
oUF.Tags.Methods["kkui:level"] = function(unit)
	-- Either can come back secret on a restricted unit, and a secret cannot be
	-- compared.
	local level = UnitEffectiveLevel(unit)
	if IsSecret(level) or not level or level <= 0 then
		return "??"
	end

	local class = UnitClassification(unit)
	if IsSecret(class) then
		return level
	elseif class == "worldboss" then
		return level .. "B"
	elseif class == "rareelite" then
		return level .. "R+"
	elseif class == "elite" then
		return level .. "+"
	elseif class == "rare" then
		return level .. "R"
	end
	return level
end
oUF.Tags.Events["kkui:level"] = "UNIT_LEVEL PLAYER_LEVEL_UP UNIT_CLASSIFICATION_CHANGED"

-- For units you can attack. The same helper as on the nameplates and tooltip,
-- with the server's difficulty rating where oUF's [difficulty] only compares
-- levels.
oUF.Tags.Methods["kkui:difficulty"] = function(unit)
	local color = K.UnitDifficultyColor(unit)
	return color and K.RGBToHex(color.r, color.g, color.b) or ""
end
oUF.Tags.Events["kkui:difficulty"] = "UNIT_LEVEL PLAYER_LEVEL_UP UNIT_FACTION"

-- The level on every frame but your own, shown when the number says something:
--   your own level       nothing, unless the unit is elite, rare or a boss
--   any other level      the number, colored by difficulty if you can attack
--   too high or unknown  ??
--   corpse, small pet    nothing, their level means nothing
local MARKED = { worldboss = true, rareelite = true, elite = true, rare = true }

local function HasNoLevel(unit)
	local corpse, companion = UnitIsCorpse(unit), UnitIsBattlePetCompanion(unit)
	return (not IsSecret(corpse) and corpse) or (not IsSecret(companion) and companion)
end

oUF.Tags.Methods["kkui:smartlevel"] = function(unit)
	if HasNoLevel(unit) then
		return ""
	end
	if K.IsSameLevel(unit) then
		local class = UnitClassification(unit)
		if IsSecret(class) or not MARKED[class] then
			return ""
		end
	end
	return oUF.Tags.Methods["kkui:difficulty"](unit) .. oUF.Tags.Methods["kkui:level"](unit) .. "|r"
end
oUF.Tags.Events["kkui:smartlevel"] = "UNIT_LEVEL PLAYER_LEVEL_UP UNIT_CLASSIFICATION_CHANGED UNIT_FACTION"

oUF.Tags.Methods["kkui:playerlevel"] = function()
	if C.Unitframe.Player.HideMaxLevel and K.IsAtLevelCap() then
		return ""
	end
	return K.PlayerLevel()
end
oUF.Tags.Events["kkui:playerlevel"] = "UNIT_LEVEL PLAYER_LEVEL_UP"

-- Threat

-- Your share of the target's threat, 100 meaning you have or are about to pull
-- it. Alone with no pet it is always 100, so it needs a group or a pet. Secret
-- threat values (a boss target, for one) show nothing.
oUF.Tags.Methods["kkui:threat"] = function(unit)
	if not IsInGroup() and not UnitExists("pet") then
		return ""
	end
	local _, status, percent = UnitDetailedThreatSituation("player", unit)
	if IsSecret(percent) or percent == nil or IsSecret(status) or percent <= 0 then
		return ""
	end
	local hex = ""
	if status then
		hex = K.RGBToHex(GetThreatStatusColor(status))
	end
	return hex .. floor(percent + 0.5) .. "%|r"
end
-- The situation event and UNIT_PET name the player, so the tag is given
-- "player" as an extra unit where it is built.
oUF.Tags.Events["kkui:threat"] = "UNIT_THREAT_LIST_UPDATE UNIT_THREAT_SITUATION_UPDATE UNIT_PET GROUP_ROSTER_UPDATE"

-- Your group's number in a raid, empty anywhere else.
oUF.Tags.Methods["kkui:raidgroup"] = function()
	local index = IsInRaid() and UnitInRaid("player")
	if IsSecret(index) or not index then
		return ""
	end
	local _, _, subgroup = GetRaidRosterInfo(index)
	if IsSecret(subgroup) or not subgroup then
		return ""
	end
	return format(GROUP_NUMBER, subgroup)
end
oUF.Tags.Events["kkui:raidgroup"] = "GROUP_ROSTER_UPDATE"
