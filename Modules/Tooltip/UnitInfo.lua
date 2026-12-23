--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/UnitInfo.lua
	Purpose:
		Fills the unit tooltip: name in class or reaction color with faction, raid
		and role icons, one level line, guild rank, target, mount and "targeted
		by". Also colors the border of item tooltips by quality. Every value that
		can be secret is tested before use.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Tooltip")

local _G = _G
local select = select
local tconcat = table.concat

local UnitName = UnitName
local UnitPVPName = _G.UnitPVPName
local UnitClass = UnitClass
local UnitClassification = UnitClassification
local UnitIsPlayer = UnitIsPlayer
local UnitReaction = UnitReaction
local UnitCreatureType = UnitCreatureType
local UnitExists = UnitExists
local UnitLevel = UnitLevel
local UnitIsAFK = UnitIsAFK
local UnitIsDND = UnitIsDND
local UnitGroupRolesAssigned = UnitGroupRolesAssigned
local UnitIsUnit = UnitIsUnit
local UnitIsWildBattlePet = _G.UnitIsWildBattlePet
local UnitIsBattlePetCompanion = _G.UnitIsBattlePetCompanion
local UnitFactionGroup = _G.UnitFactionGroup
local GetRaidTargetIndex = _G.GetRaidTargetIndex
local IsInRaid = IsInRaid
local GetNumGroupMembers = GetNumGroupMembers
local GetGuildInfo = GetGuildInfo
local C_Item = C_Item
local C_MountJournal = C_MountJournal
local IsSecret = K.IsSecret
local canaccesstable = _G.canaccesstable
local wipe = wipe

local targetedBy = {}

local ICON_LIST = _G.ICON_LIST

local FACTION_HORDE = _G.FACTION_HORDE
local FACTION_ALLIANCE = _G.FACTION_ALLIANCE
local LEVEL = _G.LEVEL

-- Shown on the name line in place of the "Horde" or "Alliance" text line.
local FACTION_ICON = {
	Horde = "|A:UI-HUD-UnitFrame-SmallCircle-Horde:14:12|a ",
	Alliance = "|A:UI-HUD-UnitFrame-SmallCircle-Alliance:14:12|a ",
}

local ColorText = K.ColorText

local ELITE_TEXT = ColorText("highlight", _G.ELITE or "Elite")
local RARE_TEXT = ColorText("info", _G.ITEM_QUALITY3_DESC or "Rare")
local CLASSIFICATION = {
	elite = " " .. ELITE_TEXT,
	rare = " " .. RARE_TEXT,
	rareelite = " " .. RARE_TEXT .. " " .. ELITE_TEXT,
	worldboss = " " .. ColorText("negative", _G.BOSS or "Boss"),
}

-- "Label: value" with a muted label, for every labeled line on the unit tooltip.
local function Labeled(label, value)
	return ColorText("muted", label .. ":") .. " " .. value
end

-- For spotting the class line the client prints on its own, which goes into the
-- level line instead.
local CLASS_NAMES = {}
for _, list in ipairs({ _G.LOCALIZED_CLASS_NAMES_MALE or {}, _G.LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
	for _, name in pairs(list) do
		CLASS_NAMES[name] = true
	end
end

-- From the group finder's role header atlases, sized for the name line.
local ROLE_ICON = {
	TANK = "|A:GO-icon-role-Header-Tank:16:16|a",
	HEALER = "|A:GO-icon-role-Header-Healer:16:16|a",
	DAMAGER = "|A:GO-icon-role-Header-DPS:16:16|a",
}
local RANGED_DPS_ICON = "|A:GO-icon-role-Header-DPS-Ranged:16:16|a"

-- Classes that always deal damage at range. Druids and shamans can do either and
-- the tooltip cannot tell which, so they keep the plain icon.
local RANGED_CLASS = {
	HUNTER = true,
	MAGE = true,
	PRIEST = true,
	WARLOCK = true,
}

local function RGBText(r, g, b, text)
	return K.RGBToHex(r, g, b) .. text .. "|r"
end

-- Starts at the second line, past the name.
local function FindLine(tt, predicate, skip)
	for i = 2, tt:NumLines() do
		local fs = _G["GameTooltipTextLeft" .. i]
		local text = fs and fs ~= skip and fs:GetText()
		if not IsSecret(text) and text and predicate(text) then
			return fs, i
		end
	end
end

-- A wild battle pet or a companion. The client gives these their own "Pet Level 1
-- Critter" line, and UnitLevel is not the pet's level, so the level rewrite skips
-- them. A secret answer counts as no.
local function IsPetUnit(unit)
	local wild = UnitIsWildBattlePet and UnitIsWildBattlePet(unit)
	if not IsSecret(wild) and wild then
		return true
	end
	local companion = UnitIsBattlePetCompanion and UnitIsBattlePetCompanion(unit)
	return not IsSecret(companion) and companion and true or false
end

local function UnitColor(unit)
	if UnitIsPlayer(unit) then
		local _, class = UnitClass(unit)
		-- The class token can be secret, and a secret is never a table key.
		if not IsSecret(class) and class then
			return K.ClassColorRGB(class)
		end
	else
		local reaction = K.UnitReactionIndex(unit)
		if reaction then
			-- Our reaction palette first, so the tooltip matches the frames.
			local color = K.oUF and K.oUF.colors and K.oUF.colors.reaction and K.oUF.colors.reaction[reaction]
			if color then
				return color:GetRGB()
			end
			local fallback = _G.FACTION_BAR_COLORS and _G.FACTION_BAR_COLORS[reaction]
			if fallback then
				return fallback.r, fallback.g, fallback.b
			end
		end
	end
	return 1, 1, 1
end

function Module:OnUnitTooltip(tt)
	-- Forget the last unit first, so a tooltip that returns early never shows its
	-- health.
	Module.tooltipUnit = nil
	if tt == _G.GameTooltip then
		Module.ClearHealthBarColor()
	end
	local _, unit = tt:GetUnit()
	-- The unit token can be secret (world objects, arena opponents), and unit
	-- APIs reject secret arguments while our code runs tainted.
	if IsSecret(unit) or not unit then
		return
	end
	if not UnitExists(unit) then
		return
	end

	local db = C.Tooltip
	local line = _G.GameTooltipTextLeft1
	local isPlayer = UnitIsPlayer(unit)

	if db.ClassColorName and line then
		local r, g, b = UnitColor(unit)
		line:SetTextColor(r, g, b)
	end

	-- The border is not tinted for a unit, only for an item's quality.
	if isPlayer and line then
		local name = line:GetText()
		if not IsSecret(name) and name then
			-- The PvP name carries the player's title.
			if db.ShowTitle then
				local pvpName = UnitPVPName(unit)
				if not IsSecret(pvpName) and pvpName and pvpName ~= "" then
					name = pvpName
				end
			end
			-- No realm is appended: on Forever UnitName's second value is the
			-- surname, which the name line already carries.
			local prefix = ""
			if db.ShowFactionIcon then
				local faction = UnitFactionGroup(unit)
				if not IsSecret(faction) and faction and FACTION_ICON[faction] then
					prefix = FACTION_ICON[faction]
				end
			end
			if db.ShowRaidIcon and ICON_LIST then
				local mark = GetRaidTargetIndex(unit)
				if not IsSecret(mark) and mark and ICON_LIST[mark] then
					prefix = prefix .. ICON_LIST[mark] .. "14|t "
				end
			end
			if db.ShowRole then
				-- Secret for a restricted member, and a secret is never a table
				-- key.
				local role = UnitGroupRolesAssigned(unit)
				if not IsSecret(role) and role and ROLE_ICON[role] then
					local icon = ROLE_ICON[role]
					if role == "DAMAGER" then
						local _, class = UnitClass(unit)
						if not IsSecret(class) and class and RANGED_CLASS[class] then
							icon = RANGED_DPS_ICON
						end
					end
					prefix = prefix .. icon .. " "
				end
			end
			local afk, dnd = UnitIsAFK(unit), UnitIsDND(unit)
			local flag = ""
			if not IsSecret(afk) and afk then
				flag = " " .. ColorText("warning", CHAT_FLAG_AFK)
			elseif not IsSecret(dnd) and dnd then
				flag = " " .. ColorText("warning", CHAT_FLAG_DND)
			end
			line:SetText(prefix .. name .. flag)
		end
	end

	-- Blizzard prints the guild name on its own line, sometimes in <>. That line
	-- is rewritten as "<Guild> (Rank)", so the guild is not shown twice.
	local guildLine
	if db.ShowGuild and isPlayer then
		local guild, rank = GetGuildInfo(unit)
		if not IsSecret(guild) and guild then
			guildLine = FindLine(tt, function(t)
				return t:find(guild, 1, true) ~= nil
			end)
			if guildLine then
				local text = ColorText("positive", "<" .. guild .. ">")
				if not IsSecret(rank) and rank and rank ~= "" then
					text = text .. " " .. ColorText("muted", "(" .. rank .. ")")
				end
				guildLine:SetText(text)
			end
		end
	end

	-- Remembered for the health text, since the bar's own value is secret.
	Module.tooltipUnit = unit
	local bar = _G.GameTooltipStatusBar
	if bar then
		local r, g, b = UnitColor(unit)
		Module.ColorHealthBar(bar, r, g, b)
		if Module.PositionHealthBar then
			Module.PositionHealthBar(bar)
		end
		if Module.UpdateHealthText then
			Module.UpdateHealthText(bar)
		end
	end

	-- The level line becomes one identity line. Battle pets and companions keep
	-- the client's own.
	local level = UnitLevel(unit)
	if not IsSecret(level) and level and LEVEL and not IsPetUnit(unit) then
		-- The guild line comes first, and a guild name can hold the word Level.
		local levelLine = FindLine(tt, function(t)
			return t:find(LEVEL, 1, true) ~= nil
		end, guildLine)
		if levelLine then
			-- The word "Level" goes. The number reads as a level on its own.
			local color = K.UnitDifficultyColor(unit)
			local levelText = level > 0 and tostring(level) or "??"
			if color then
				levelText = RGBText(color.r, color.g, color.b, levelText)
			end
			local text = levelLine:GetText()
			if isPlayer then
				-- "80 Orc Hunter". The client prints the class on a line of its
				-- own, which the line pre-call in SetupUnitInfo drops.
				local race = UnitRace(unit)
				local className, class = UnitClass(unit)
				-- The class token can be secret, and a secret is never a table
				-- key.
				local parts = { levelText }
				if not IsSecret(race) and race then
					parts[#parts + 1] = race
				end
				if not IsSecret(className) and className then
					parts[#parts + 1] = (not IsSecret(class) and class) and K.ClassColorText(class, className) or className
				end
				levelLine:SetText(tconcat(parts, " "))
				levelLine:SetTextColor(K.Colors.text[1], K.Colors.text[2], K.Colors.text[3])
			elseif not IsSecret(text) and text then
				-- "5 Hostile Beast Elite": the creature line without its "Level
				-- 5" opening. Forever sends a bare "Level 1" for many NPCs, so
				-- the creature type and the reaction are filled in from the unit
				-- when the line lacks them.
				local rest = text:gsub("^" .. LEVEL .. "%s+%S+%s*", "")
				local creature = UnitCreatureType(unit)
				if not IsSecret(creature) and creature and not rest:find(creature, 1, true) then
					rest = creature .. (rest ~= "" and (" " .. rest) or "")
				end
				local reaction = UnitReaction(unit, "player")
				local standing = not IsSecret(reaction) and reaction and _G["FACTION_STANDING_LABEL" .. reaction]
				if standing then
					local r, g, b = UnitColor(unit)
					rest = RGBText(r, g, b, standing) .. (rest ~= "" and (" " .. rest) or "")
				end
				local classify = UnitClassification(unit)
				local suffix = not IsSecret(classify) and classify and CLASSIFICATION[classify] or ""
				levelLine:SetText(levelText .. (rest ~= "" and (" " .. rest) or "") .. suffix)
				levelLine:SetTextColor(K.Colors.text[1], K.Colors.text[2], K.Colors.text[3])
			end
		end
	end

	if db.ShowTarget and UnitExists(unit .. "target") then
		local targetName = UnitName(unit .. "target")
		-- A secret name can be neither compared nor formatted while tainted.
		if not IsSecret(targetName) and targetName then
			local value
			-- By unit, not by name: a player or pet can share your name.
			local isYou = UnitIsUnit(unit .. "target", "player")
			if not IsSecret(isYou) and isYou then
				value = ColorText("negative", ">" .. string.upper(YOU) .. "<")
			else
				local r, g, b = UnitColor(unit .. "target")
				value = RGBText(r, g, b, targetName)
			end
			tt:AddLine(Labeled(TARGET, value))
		end
	end

	-- Hovering yourself comes as "mouseover", so you are found by unit. A secret
	-- answer counts as you.
	local hoveringSelf = UnitIsUnit(unit, "player")
	hoveringSelf = IsSecret(hoveringSelf) or hoveringSelf
	if db.ShowMount and isPlayer and not hoveringSelf and C_MountJournal and C_MountJournal.GetMountFromSpell then
		local refused = 0
		for i = 1, 40 do
			local data, failed = K.GetAuraData(unit, i, "HELPFUL")
			-- A read that threw skips that buff and a clean nil ends the list.
			-- Where the game hides every buff all forty would throw, so a few
			-- refusals end it too.
			if failed then
				refused = refused + 1
			end
			if refused > 3 or (not data and not failed) then
				break
			end
			local spellID = data and data.spellId
			if not IsSecret(spellID) and spellID and Module.MountFromSpell(spellID) then
				tt:AddLine(Labeled(_G.MOUNT or "Mount", ColorText("text", data.name)))
				break
			end
		end
	end

	if db.ShowTargetedBy and GetNumGroupMembers and GetNumGroupMembers() > 0 then
		local prefix = IsInRaid() and "raid" or "party"
		-- One reused list, since a hovered unit frame rebuilds this tooltip
		-- several times a second.
		local names = targetedBy
		wipe(names)
		for i = 1, GetNumGroupMembers() do
			local member = prefix .. i
			-- A secret answer skips the member.
			local isSelf = UnitIsUnit(member, "player")
			if not IsSecret(isSelf) and not isSelf then
				local isTarget = UnitIsUnit(member .. "target", unit)
				if not IsSecret(isTarget) and isTarget then
					local mname = UnitName(member)
					if not IsSecret(mname) and mname then
						local r, g, b = UnitColor(member)
						names[#names + 1] = RGBText(r, g, b, mname)
					end
				end
			end
		end
		if #names > 0 then
			tt:AddLine(Labeled(_G.TARGETED_BY or "Targeted by", tconcat(names, ", ")), nil, nil, nil, true)
		end
	end

	-- The inspect is the expensive part of this tooltip, so it can be put behind
	-- Shift. The lookup runs as the tooltip is built. The modifier watcher below
	-- rebuilds it when Shift is pressed later.
	local wantItemLevel = db.ShowItemLevel and (not db.ItemLevelOnShift or IsShiftKeyDown())
	if wantItemLevel and isPlayer and self.AddInspectInfo then
		self:AddInspectInfo(tt, unit)
	end
end

function Module:HidePvPLine(tt)
	if not C.Tooltip.HidePvP then
		return
	end
	for i = 2, tt:NumLines() do
		local fsLine = _G["GameTooltipTextLeft" .. i]
		local text = fsLine and fsLine:GetText()
		if not IsSecret(text) and text and text == PVP_ENABLED then
			fsLine:SetText(nil)
		end
	end
end

function Module:SetupUnitInfo()
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall) then
		return
	end

	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt)
		if tt == _G.GameTooltip then
			Module:OnUnitTooltip(tt)
			Module:HidePvPLine(tt)
		end
	end)

	-- A door or chest can show the bar too and must not keep the last unit's
	-- color and health.
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, function(tt)
		if tt == _G.GameTooltip then
			Module.tooltipUnit = nil
			Module.ClearHealthBarColor()
		end
	end)

	-- Rebuilds the tooltip when Shift changes over a unit, so the item level
	-- appears without moving the mouse away. A tooltip has no refresh call, so
	-- the unit is set again. "mouseover" stays readable where the token from
	-- GameTooltip:GetUnit can be secret.
	local modifierWatcher = CreateFrame("Frame")
	-- The tooltip info and owner after we set a world unit again.
	local rebuiltInfo, rebuiltOwner
	modifierWatcher:RegisterEvent("MODIFIER_STATE_CHANGED")
	modifierWatcher:RegisterEvent("WORLD_CURSOR_TOOLTIP_UPDATE")
	modifierWatcher:SetScript("OnEvent", function(_, event, key)
		if event == "WORLD_CURSOR_TOOLTIP_UPDATE" then
			-- The game only takes down a world tooltip it set itself, so ours
			-- would stay up after the mouse has left the unit.
			local tt = _G.GameTooltip
			if rebuiltInfo and not C_TooltipInfo.GetWorldCursor() then
				-- Text set by a button keeps the old info but has its own owner.
				if tt:GetPrimaryTooltipInfo() == rebuiltInfo and tt:GetOwner() == rebuiltOwner then
					tt:Hide()
				end
				rebuiltInfo, rebuiltOwner = nil, nil
			end
			return
		end
		-- Only the gated item level line depends on Shift, and a rebuild drops
		-- lines a frame added after SetUnit.
		if not (C.Tooltip.ShowItemLevel and C.Tooltip.ItemLevelOnShift) then
			return
		end
		if key ~= "LSHIFT" and key ~= "RSHIFT" then
			return
		end
		local tt = _G.GameTooltip
		-- Only a unit tooltip is rebuilt. An item or spell tooltip can be on
		-- screen while a mouseover unit exists.
		local _, shownUnit = tt:GetUnit()
		if tt:IsShown() and not IsSecret(shownUnit) and shownUnit and UnitExists("mouseover") then
			local before = tt:GetPrimaryTooltipInfo()
			local fromWorld = before and (before == rebuiltInfo or before.getterName == "GetWorldCursor")
			tt:SetUnit("mouseover")
			rebuiltInfo = fromWorld and tt:GetPrimaryTooltipInfo() or nil
			rebuiltOwner = rebuiltInfo and tt:GetOwner()
		end
	end)

	-- Returning true from a line pre-call skips the line, so no blank gap is
	-- left.
	if TooltipDataProcessor.AddLinePreCall and Enum.TooltipDataLineType then
		TooltipDataProcessor.AddLinePreCall(Enum.TooltipDataLineType.None, function(tt, lineData)
			if tt ~= _G.GameTooltip then
				return
			end
			-- The line table can be out of reach in combat, and indexing it then
			-- errors.
			if type(lineData) ~= "table" or IsSecret(lineData) or (canaccesstable and canaccesstable(lineData) == false) then
				return
			end
			local text = lineData.leftText
			if IsSecret(text) or not text then
				return
			end
			if C.Tooltip.HidePvP and text == PVP_ENABLED then
				return true
			end
			-- The crest is only drawn for players, so an NPC keeps its faction
			-- line.
			local _, unit = tt:GetUnit()
			if IsSecret(unit) then
				unit = nil
			end
			if C.Tooltip.ShowFactionIcon and (text == FACTION_HORDE or text == FACTION_ALLIANCE) then
				if unit and UnitIsPlayer(unit) then
					return true
				end
			end
			-- The class is already on the level line. It stays while the unit or
			-- its class is secret, since the level line cannot name it then. An
			-- NPC with such a title ("Mage") keeps it too.
			if CLASS_NAMES[text] and unit and UnitIsPlayer(unit) and not IsSecret((UnitClass(unit))) then
				return true
			end
			-- The creature type is already on the level line. Pets keep the
			-- client's lines.
			if unit and not IsPetUnit(unit) then
				local creature = UnitCreatureType(unit)
				if not IsSecret(creature) and creature and text == creature then
					return true
				end
			end
		end)
	end

	-- Every skinned item tooltip, the compare tooltips included.
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt)
		local border = K.GetBorder(tt)
		if not border then
			return
		end
		if not C.Tooltip.BorderColor then
			K.ResetBorderColor(border)
			return
		end
		local _, link
		if tt.GetItem then
			_, link = tt:GetItem()
		end
		local quality = link and C_Item and C_Item.GetItemInfo and select(3, C_Item.GetItemInfo(link))
		K.SetQualityBorder(border, quality)
	end)

	-- The border color is reset in Anchor.lua through hooksecurefunc. An
	-- OnTooltipCleared script hook runs inside the execution that built the
	-- tooltip, so on a map POI it would taint the widget set that follows and
	-- error (GitHub #138).
end
