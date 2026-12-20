--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/UnitInfo.lua
	Purpose:
		Enrich the unit tooltip: class / reaction coloured name with faction crest,
		raid and role icons, a condensed identity block, guild rank, target line,
		mount, and "targeted by". Also colours the border by unit or
		item quality. All data hooks go through the modern TooltipDataProcessor and
		stay secret-value safe for Midnight.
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

-- Faction crest markup, shown inline on the name line in place of the "Horde" /
-- "Alliance" text line (which we drop).
local FACTION_ICON = {
	Horde = "|A:UI-HUD-UnitFrame-SmallCircle-Horde:14:12|a ",
	Alliance = "|A:UI-HUD-UnitFrame-SmallCircle-Alliance:14:12|a ",
}

local ColorText = K.ColorText

-- Coloured classification suffix for the level line, from the palette.
local ELITE_TEXT = ColorText("highlight", _G.ELITE or "Elite")
local RARE_TEXT = ColorText("info", _G.ITEM_QUALITY3_DESC or "Rare")
local CLASSIFICATION = {
	elite = " " .. ELITE_TEXT,
	rare = " " .. RARE_TEXT,
	rareelite = " " .. RARE_TEXT .. " " .. ELITE_TEXT,
	worldboss = " " .. ColorText("negative", _G.BOSS or "Boss"),
}

-- "Label: value" with the label muted and the value in its own colour. Every
-- labelled line on the unit tooltip is built through this so they read alike.
local function Labelled(label, value)
	return ColorText("muted", label .. ":") .. " " .. value
end

-- Class names as the player reads them, for spotting the class line the client
-- prints on its own (it is folded into the level line instead).
local CLASS_NAMES = {}
for _, list in ipairs({ _G.LOCALIZED_CLASS_NAMES_MALE or {}, _G.LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
	for _, name in pairs(list) do
		CLASS_NAMES[name] = true
	end
end

-- Role icon markup from the group finder's role header atlases, sized for the
-- name line.
local ROLE_ICON = {
	TANK = "|A:GO-icon-role-Header-Tank:16:16|a",
	HEALER = "|A:GO-icon-role-Header-Healer:16:16|a",
	DAMAGER = "|A:GO-icon-role-Header-DPS:16:16|a",
}
local RANGED_DPS_ICON = "|A:GO-icon-role-Header-DPS-Ranged:16:16|a"

-- Classes whose damage dealing is always ranged. Druids and shamans can fight in
-- melee or at range and the tooltip cannot tell which, so they keep the plain
-- damage icon.
local RANGED_CLASS = {
	HUNTER = true,
	MAGE = true,
	PRIEST = true,
	WARLOCK = true,
}

local function RGBText(r, g, b, text)
	return K.RGBToHex(r, g, b) .. text .. "|r"
end

-- Find the first tooltip line (past the name) whose text matches a predicate.
local function FindLine(tt, predicate, skip)
	for i = 2, tt:NumLines() do
		local fs = _G["GameTooltipTextLeft" .. i]
		local text = fs and fs ~= skip and fs:GetText()
		if not IsSecret(text) and text and predicate(text) then
			return fs, i
		end
	end
end

-- A wild battle pet or someone's companion. The client gives these their own
-- "Pet Level 1 Critter" line, and UnitLevel is not the pet's level, so the
-- creature rewrite below would stack a wrong level and the type on top of it.
-- A secret answer counts as no.
local function IsPetUnit(unit)
	local wild = UnitIsWildBattlePet and UnitIsWildBattlePet(unit)
	if not IsSecret(wild) and wild then
		return true
	end
	local companion = UnitIsBattlePetCompanion and UnitIsBattlePetCompanion(unit)
	return not IsSecret(companion) and companion and true or false
end

-- Colour for a unit. Class colour for players, reaction colour otherwise.
local function UnitColor(unit)
	if UnitIsPlayer(unit) then
		local _, class = UnitClass(unit)
		-- The class token can be a secret on some units, and a secret can never be
		-- used as a table key, so skip the palette lookup when it is.
		if not IsSecret(class) and class then
			-- The theme's class palette, so the tooltip matches the frames.
			return K.ClassColorRGB(class)
		end
	else
		local reaction = K.UnitReactionIndex(unit)
		if reaction then
			-- Read our custom reaction palette so the tooltip matches the frames,
			-- falling back to Blizzard's if ours has no entry for this reaction.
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
	-- Forget the last unit first, so a tooltip that bails below never shows the
	-- health of the unit hovered before it.
	Module.tooltipUnit = nil
	if tt == _G.GameTooltip then
		Module.ClearHealthBarColor()
	end
	local _, unit = tt:GetUnit()
	-- The unit token itself can be a secret value in Midnight (world objects,
	-- arena opponents). Unit APIs reject secret arguments while our code runs
	-- tainted, so bail before touching it.
	if IsSecret(unit) or not unit then
		return
	end
	if not UnitExists(unit) then
		return
	end

	local db = C.Tooltip
	local line = _G.GameTooltipTextLeft1
	local isPlayer = UnitIsPlayer(unit)

	-- Class / reaction coloured name, with an AFK / DND flag for players.
	if db.ClassColorName and line then
		local r, g, b = UnitColor(unit)
		line:SetTextColor(r, g, b)
	end

	-- The border stays the configured border colour on a unit. Only an item's
	-- quality tints it (see the item post-call below).
	if isPlayer and line then
		local name = line:GetText()
		if not IsSecret(name) and name then
			-- Swap in the PvP name (which carries the player's title) if wanted.
			if db.ShowTitle then
				local pvpName = UnitPVPName(unit)
				if not IsSecret(pvpName) and pvpName and pvpName ~= "" then
					name = pvpName
				end
			end
			-- No realm is appended. On Forever UnitName's second value is the
			-- surname, which the name line already carries, so appending it gave
			-- "Kkthnx Pewpew-Pewpew".
			-- Faction crest ahead of the name, standing in for the text line.
			local prefix = ""
			if db.ShowFactionIcon then
				local faction = UnitFactionGroup(unit)
				if not IsSecret(faction) and faction and FACTION_ICON[faction] then
					prefix = FACTION_ICON[faction]
				end
			end
			-- Raid target marker (skull, star, ...) ahead of the name.
			if db.ShowRaidIcon and ICON_LIST then
				local mark = GetRaidTargetIndex(unit)
				if not IsSecret(mark) and mark and ICON_LIST[mark] then
					prefix = prefix .. ICON_LIST[mark] .. "14|t "
				end
			end
			-- Role icon prefix for group members.
			if db.ShowRole then
				-- Secret for a restricted member, and a secret can key nothing, so
				-- the icon is simply skipped when it cannot be read.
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
			-- AFK / DND flag suffix.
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

	-- Guild and rank. Blizzard already prints the guild name on its own line, so
	-- we find that line (it holds the guild name, sometimes wrapped in <>) and
	-- rewrite it as "<Guild> (Rank)", the guild in the positive colour and the
	-- rank muted, rather than adding a duplicate.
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

	-- Colour the health bar to match and keep it anchored outside the tooltip.
	-- The unit is remembered for the health text, which the bar cannot give
	-- (its value is a secret).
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

	-- Level line. Recolour by difficulty, tidy the identity block. For creatures
	-- we add an Elite/Rare/Boss suffix, for players we drop the "(Player)" tag and
	-- class-colour the spec line just below so the identity reads as one block.
	-- Battle pets and companions keep the client's own pet level line.
	local level = UnitLevel(unit)
	if not IsSecret(level) and level and LEVEL and not IsPetUnit(unit) then
		-- The guild line comes first and a guild name can hold the word Level, so
		-- the rewritten guild line is skipped here.
		local levelLine = FindLine(tt, function(t)
			return t:find(LEVEL, 1, true) ~= nil
		end, guildLine)
		if levelLine then
			-- One identity line. The level in its difficulty colour, then the rest.
			-- The word "Level" goes, the number reads as a level on its own.
			local color = K.UnitDifficultyColor(unit)
			local levelText = level > 0 and tostring(level) or "??"
			if color then
				levelText = RGBText(color.r, color.g, color.b, levelText)
			end
			local text = levelLine:GetText()
			if isPlayer then
				-- "80 Orc Hunter", race in body text, class in its class colour. The
				-- client prints the class on a line of its own, which the line
				-- pre-call in SetupUnitInfo drops.
				local race = UnitRace(unit)
				local className, class = UnitClass(unit)
				-- The class token can be a secret, and a secret can never key a table.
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
				-- "5 Hostile Beast Elite": the creature line minus its "Level 5"
				-- opening. Forever sends a bare "Level 1" for many NPCs, which left
				-- the number alone on its line, so the creature type and the
				-- reaction are filled in from the unit when the line lacks them.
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

	-- Target line.
	if db.ShowTarget and UnitExists(unit .. "target") then
		local targetName = UnitName(unit .. "target")
		-- A secret name cannot be compared or formatted into a string while tainted,
		-- so the line is left out rather than erroring the whole tooltip.
		if not IsSecret(targetName) and targetName then
			local value
			-- By unit, not by name, so a player or pet sharing your name is not you.
			local isYou = UnitIsUnit(unit .. "target", "player")
			if not IsSecret(isYou) and isYou then
				value = ColorText("negative", ">" .. string.upper(YOU) .. "<")
			else
				local r, g, b = UnitColor(unit .. "target")
				value = RGBText(r, g, b, targetName)
			end
			tt:AddLine(Labelled(TARGET, value))
		end
	end

	-- Mount the unit is riding, from their buff list. Hovering yourself comes as
	-- "mouseover", so you are found by unit, and a secret answer counts as you.
	local hoveringSelf = UnitIsUnit(unit, "player")
	hoveringSelf = IsSecret(hoveringSelf) or hoveringSelf
	if db.ShowMount and isPlayer and not hoveringSelf and C_MountJournal and C_MountJournal.GetMountFromSpell then
		local refused = 0
		for i = 1, 40 do
			local data, failed = K.GetAuraData(unit, i, "HELPFUL")
			-- A read that threw skips that buff and a clean nil ends the list.
			-- Where the game hides every buff, all forty would throw, so a few
			-- refusals end it too.
			if failed then
				refused = refused + 1
			end
			if refused > 3 or (not data and not failed) then
				break
			end
			local spellID = data and data.spellId
			if not IsSecret(spellID) and spellID and Module.MountFromSpell(spellID) then
				tt:AddLine(Labelled(_G.MOUNT or "Mount", ColorText("text", data.name)))
				break
			end
		end
	end

	-- Who in your group is currently targeting this unit.
	if db.ShowTargetedBy and GetNumGroupMembers and GetNumGroupMembers() > 0 then
		local prefix = IsInRaid() and "raid" or "party"
		-- One list reused, since a hovered unit frame rebuilds this tooltip
		-- several times a second.
		local names = targetedBy
		wipe(names)
		for i = 1, GetNumGroupMembers() do
			local member = prefix .. i
			-- UnitIsUnit can answer secret, so a secret answer skips the member.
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
			tt:AddLine(Labelled(_G.TARGETED_BY or "Targeted by", tconcat(names, ", ")), nil, nil, nil, true)
		end
	end

	-- Item level and spec for players (async inspect, see Inspect.lua).
	-- Inspecting is the expensive part of this tooltip, so it can be put behind
	-- shift. The lookup runs as the tooltip is built, which means shift has to be
	-- down before you hover rather than pressed afterwards.
	local wantItemLevel = db.ShowItemLevel and (not db.ItemLevelOnShift or IsShiftKeyDown())
	if wantItemLevel and isPlayer and self.AddInspectInfo then
		self:AddInspectInfo(tt, unit)
	end
end

-- Strip the loud PvP line Blizzard adds.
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

	-- A door or chest can show the bar too, and must not keep the last unit's
	-- color and health on it.
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, function(tt)
		if tt == _G.GameTooltip then
			Module.tooltipUnit = nil
			Module.ClearHealthBarColor()
		end
	end)

	-- Rebuild the tooltip when shift is pressed or released over a unit, so the
	-- shift-gated item level appears without having to move the cursor away and
	-- back. There is no refresh call on a tooltip, so the unit is simply set again,
	-- which re-runs the data provider and the post call above.
	--
	-- "mouseover" is used rather than the token GameTooltip:GetUnit hands back,
	-- because that one can be a secret on Midnight. If the cursor is over a unit at
	-- all then mouseover is that unit, and it stays readable.
	local modifierWatcher = CreateFrame("Frame")
	-- What the tooltip shows after we set a unit in the world again.
	local rebuiltInfo, rebuiltOwner
	modifierWatcher:RegisterEvent("MODIFIER_STATE_CHANGED")
	modifierWatcher:RegisterEvent("WORLD_CURSOR_TOOLTIP_UPDATE")
	modifierWatcher:SetScript("OnEvent", function(_, event, key)
		if event == "WORLD_CURSOR_TOOLTIP_UPDATE" then
			-- The game only takes down a world tooltip it set itself, so one we set
			-- again would stay up after the mouse has left the unit.
			local tt = _G.GameTooltip
			if rebuiltInfo and not C_TooltipInfo.GetWorldCursor() then
				-- Text set by a button keeps the old info, but has its own owner.
				if tt:GetPrimaryTooltipInfo() == rebuiltInfo and tt:GetOwner() == rebuiltOwner then
					tt:Hide()
				end
				rebuiltInfo, rebuiltOwner = nil, nil
			end
			return
		end
		-- Nothing on the unit tooltip depends on shift unless the item level line is
		-- on and gated by it, and a rebuild drops lines a frame added after SetUnit.
		if not (C.Tooltip.ShowItemLevel and C.Tooltip.ItemLevelOnShift) then
			return
		end
		if key ~= "LSHIFT" and key ~= "RSHIFT" then
			return
		end
		local tt = _G.GameTooltip
		-- Only a unit tooltip is rebuilt. Without this an item or spell tooltip on
		-- screen while a mouseover unit still exists was swapped for that unit.
		local _, shownUnit = tt:GetUnit()
		if tt:IsShown() and not IsSecret(shownUnit) and shownUnit and UnitExists("mouseover") then
			local before = tt:GetPrimaryTooltipInfo()
			local fromWorld = before and (before == rebuiltInfo or before.getterName == "GetWorldCursor")
			tt:SetUnit("mouseover")
			rebuiltInfo = fromWorld and tt:GetPrimaryTooltipInfo() or nil
			rebuiltOwner = rebuiltInfo and tt:GetOwner()
		end
	end)

	-- Drop the standalone "Horde" / "Alliance" faction line, we show a crest on
	-- the name line instead. Returning true from a line pre-call skips the line
	-- entirely, so no blank gap is left behind.
	if TooltipDataProcessor.AddLinePreCall and Enum.TooltipDataLineType then
		TooltipDataProcessor.AddLinePreCall(Enum.TooltipDataLineType.None, function(tt, lineData)
			if tt ~= _G.GameTooltip then
				return
			end
			-- The line table can be out of reach in combat, and indexing one errors.
			if type(lineData) ~= "table" or IsSecret(lineData) or (canaccesstable and canaccesstable(lineData) == false) then
				return
			end
			local text = lineData.leftText
			if IsSecret(text) or not text then
				return
			end
			-- The PvP flag line, dropped here so no blank row is left.
			if C.Tooltip.HidePvP and text == PVP_ENABLED then
				return true
			end
			-- The faction line goes only when the crest replaces it, and the crest
			-- is only drawn for players, so an NPC keeps its faction line.
			local _, unit = tt:GetUnit()
			if IsSecret(unit) then
				unit = nil
			end
			if C.Tooltip.ShowFactionIcon and (text == FACTION_HORDE or text == FACTION_ALLIANCE) then
				if unit and UnitIsPlayer(unit) then
					return true
				end
			end
			-- The class on a line of its own, already shown on the level line.
			-- Folded in whether or not the crest is on, so it always goes. An NPC
			-- with such a title ("Mage") keeps it.
			if CLASS_NAMES[text] and not (unit and not UnitIsPlayer(unit)) then
				return true
			end
			-- The creature type on a line of its own, which the level rewrite folds
			-- into the level line. Pets keep the client's lines untouched.
			if unit and not IsPetUnit(unit) then
				local creature = UnitCreatureType(unit)
				if not IsSecret(creature) and creature and text == creature then
					return true
				end
			end
		end)
	end

	-- Colour the border by item quality on any of our skinned item tooltips,
	-- including the compare (shopping) tooltips, not just the main one.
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

	-- The unit border colour is reset for the next tooltip from the anchor hook
	-- (Anchor.lua), a hooksecurefunc that stays taint free. An insecure OnTooltipCleared
	-- script hook runs inside the execution that built the tooltip, so on a map POI it
	-- would taint the widget set that follows and error (GitHub #138).
end
