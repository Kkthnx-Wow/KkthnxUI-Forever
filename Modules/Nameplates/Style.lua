--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/Style.lua
	Purpose:
		The nameplate look: a bordered health bar, a name/level line above it, a
		slim castbar below, personal debuffs, and a border that lights up on the
		current target. Health is coloured by reaction/class with a threat
		override. Kept secret-safe for Midnight by guarding boolean reads.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Nameplates")

local oUF = K.oUF
local CreateFrame = CreateFrame
local UnitIsUnit = UnitIsUnit
local UnitName = UnitName
local IsInGroup = IsInGroup
local GetPartyAssignment = GetPartyAssignment
local UnitHealth = UnitHealth
local UnitHealthMax = UnitHealthMax
local UnitLevel = UnitLevel
local UnitReaction = UnitReaction
local UnitPowerType = UnitPowerType
local UnitCanAttack = UnitCanAttack
local UnitHealthPercent = UnitHealthPercent
local UnitThreatSituation = UnitThreatSituation
local GetThreatStatusColor = GetThreatStatusColor
local UnitIsPlayer = UnitIsPlayer
local UnitIsTapDenied = UnitIsTapDenied
local UnitPlayerControlled = UnitPlayerControlled
local UnitClass = UnitClass
local UnitClassification = UnitClassification
local C_TooltipInfo = C_TooltipInfo
local UnitGUID = UnitGUID
local UnitClassBase = UnitClassBase
local UnitGroupRolesAssigned = UnitGroupRolesAssigned
local C_Texture = C_Texture
local strlower = string.lower
local strsplit = strsplit
local next = next
local tonumber = tonumber
local wipe = wipe
local floor = math.floor
local strmatch = string.match
local gsub = string.gsub
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local setmetatable = setmetatable
local gmatch = string.gmatch
local type = type
local C_QuestLog = C_QuestLog
local AuraUtil = _G.AuraUtil
local AbbreviateNumbers = K.AbbreviateNumbers
local IsInInstance = IsInInstance
local IsSecret = K.IsSecret
local UnitNameFromGUID = UnitNameFromGUID
local UnitClassFromGUID = UnitClassFromGUID

-- Health readout for plates. Enemy health is a secret number in Midnight, which
-- cannot be divided or compared, so those plates fall back to an abbreviated
-- current-health count (AbbreviateNumbers accepts secrets). Readable values show
-- a percent, blanked at full health to keep the bar clean.
oUF.Tags.Methods["kkui:nphealth"] = function(unit)
	local cur = UnitHealth(unit)
	local max = UnitHealthMax(unit)
	if IsSecret(cur) or IsSecret(max) then
		return AbbreviateNumbers(cur)
	end
	if max == 0 or cur == max then
		return ""
	end
	-- A unit still alive never reads 0%.
	local percent = floor(cur * 100 / max)
	if percent == 0 and cur > 0 then
		percent = 1
	end
	return percent .. "%"
end
oUF.Tags.Events["kkui:nphealth"] = "UNIT_HEALTH UNIT_MAXHEALTH"

-- Name colour for plates. Class colour for players, reaction colour otherwise.
-- Always coloured (unlike the unit-frame tag, which defers to a class-coloured
-- health bar) because a name-only plate has no bar to carry the colour.
oUF.Tags.Methods["kkui:npnamecolor"] = function(unit)
	-- Every discriminator here can be a secret value for an enemy player, and a
	-- secret can neither drive an `if` nor index a table while tainted.
	local isPlayer = UnitIsPlayer(unit)
	if IsSecret(isPlayer) then
		return ""
	end
	if isPlayer then
		local _, class = UnitClass(unit)
		-- A secret class token cannot key our colour table, but the client's own
		-- class colour lookup accepts it, so enemy players still get their colour.
		if IsSecret(class) then
			local color = C_ClassColor.GetClassColor(class)
			if color then
				return color:GenerateHexColorMarkup()
			end
		elseif class then
			local color = oUF.colors.class[class]
			if color then
				return color:GenerateHexColorMarkup()
			end
		end
	else
		local reaction = K.UnitReactionIndex(unit)
		local color = reaction and oUF.colors.reaction[reaction]
		if color then
			return color:GenerateHexColorMarkup()
		end
	end
	return ""
end
oUF.Tags.Events["kkui:npnamecolor"] = "UNIT_NAME_UPDATE UNIT_FACTION"

-- Whether a unit gets the name-only look, friendly, or a neutral NPC you cannot
-- attack, such as a vendor on a yellow plate.
local function IsNameOnlyUnit(unit)
	if not C.Nameplate.FriendlyNameOnly or not unit then
		return false
	end
	local reaction = UnitReaction(unit, "player")
	if not IsSecret(reaction) and reaction and reaction >= 5 then
		return true
	end
	if not UnitIsPlayer(unit) then
		local attackable = UnitCanAttack("player", unit)
		return not IsSecret(attackable) and attackable == false
	end
	return false
end

-- Unit level for the plate name, difficulty-coloured. Blank when secret, and on
-- name-only plates when their level is switched off.
oUF.Tags.Methods["kkui:nplevel"] = function(unit)
	if C.Nameplate.FriendlyLevel == false and IsNameOnlyUnit(unit) then
		return ""
	end
	local level = UnitLevel(unit)
	if IsSecret(level) or not level then
		return ""
	end
	if level <= 0 then
		return K.ColorText("negative", "??") .. " "
	end
	-- Coloured by difficulty when attackable, the same as the unit frames.
	local color = K.UnitDifficultyColor(unit)
	if color then
		return K.RGBToHex(color.r, color.g, color.b) .. level .. "|r "
	end
	return level .. " "
end
oUF.Tags.Events["kkui:nplevel"] = "UNIT_LEVEL PLAYER_LEVEL_UP UNIT_FACTION"

-- An NPC's title, such as Butcher or Flight Master, is the second line of its
-- tooltip when that line is not the level line. Kept per NPC ID, since every
-- copy of an NPC shares one title. Bounded, so a long session cannot grow it
-- without end. A tooltip that has not loaded yet is not cached, so the next
-- update tries again.
local LEVEL_TEXT = _G.LEVEL
local npcTitles = {}
local npcTitleCount = 0
local MAX_NPC_TITLES = 400

local function NPCID(unit)
	local guid = UnitGUID(unit)
	if IsSecret(guid) or not guid then
		return nil
	end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind == "Creature" or kind == "Vehicle" then
		return tonumber(id)
	end
end

local function NPCTitle(unit)
	local id = NPCID(unit)
	if not id then
		return nil
	end
	local cached = npcTitles[id]
	if cached ~= nil then
		return cached or nil
	end
	if not (C_TooltipInfo and C_TooltipInfo.GetUnit) then
		return nil
	end
	local data = C_TooltipInfo.GetUnit(unit)
	local line = data and data.lines and data.lines[2]
	local text = line and line.leftText
	if IsSecret(text) or not text then
		return nil
	end
	local title = false
	if text ~= "" and not (LEVEL_TEXT and text:find(LEVEL_TEXT, 1, true)) then
		title = text
	end
	if npcTitleCount >= MAX_NPC_TITLES then
		wipe(npcTitles)
		npcTitleCount = 0
	end
	npcTitles[id] = title
	npcTitleCount = npcTitleCount + 1
	return title or nil
end

-- Guild name in angle brackets for players, the title in angle brackets for an
-- NPC that has one, blank for everyone else.
oUF.Tags.Methods["kkui:npguild"] = function(unit)
	if UnitIsPlayer(unit) then
		local guild = GetGuildInfo(unit)
		if not IsSecret(guild) and guild then
			return "<" .. guild .. ">"
		end
		return ""
	end
	local title = NPCTitle(unit)
	return title and ("<" .. title .. ">") or ""
end
oUF.Tags.Events["kkui:npguild"] = "UNIT_NAME_UPDATE"

local GAP = 6
local CAST_COLOR = K.CastColors.cast -- normal cast (gold / yellow)
-- Bright accent that marks the current target's border (never black).
local TARGET_ACCENT = { 1, 0.9, 0.2 }

-- The shadow carries three cues, in priority order. The accent when this plate
-- is your target, a threat colour when you hold or are pulling aggro, and plain
-- black otherwise. The target is found by plate and the threat read is guarded,
-- so a secret answer never errors.
-- Runs on every health event of every plate, and the colour rarely changes, so
-- the border is only repainted when it does.
local function PaintShadow(shadow, r, g, b)
	if shadow.__r == r and shadow.__g == g and shadow.__b == b then
		return
	end
	shadow.__r, shadow.__g, shadow.__b = r, g, b
	shadow:SetBackdropBorderColor(r, g, b, 1)
end

-- Whether this plate shows the unit behind token ("target", "focus" ...).
-- Compared by plate, not UnitIsUnit: on plate tokens that answer turns secret
-- where unit comparison is restricted (dungeons, PvP).
local function PlateIs(self, token)
	local get = C_NamePlate and C_NamePlate.GetNamePlateForUnit
	local plate = get and get(token)
	return plate ~= nil and self:GetParent() == plate
end
Module.PlateIs = PlateIs

-- The plate last painted in the focus colour, so a focus change repaints only
-- the plate that loses it and the one that gains it, not every plate on screen.
-- The health colour sets it too, which keeps it right when the focus walks out
-- of view and comes back on a different plate.
local focusPlate

local function UpdateTargetHighlight(self)
	local unit = self.unit

	-- Name-only plates carry no shadow to tint, so the name-select glow is the
	-- target cue there.
	local db = C.Nameplate
	local wanted = unit and (db.TargetHighlight or db.TargetArrows ~= "Off")
	-- Kept for the arrows, which are placed after the icons beside the bar.
	self.__isTarget = wanted and (self.__previewTarget or PlateIs(self, "target")) or false
	local showTarget = db.TargetHighlight and self.__isTarget or false
	-- A badge carries its own target ring.
	if self.__badge then
		if self.NameSelect then
			self.NameSelect:Hide()
		end
		Module.PaintBadgeTarget(self, showTarget)
		return
	end
	if self.__nameOnly then
		if self.NameSelect then
			self.NameSelect:SetShown(showTarget)
		end
		return
	end

	-- A plate with a bar carries its target cue on the shadow, never on the name
	-- glow, so make sure the glow is down. This runs on target change too, which
	-- does not go through UpdateNameOnly.
	if self.NameSelect then
		self.NameSelect:Hide()
	end

	local shadow = self.KKUI_Shadow
	if not shadow then
		return
	end

	if showTarget then
		PaintShadow(shadow, TARGET_ACCENT[1], TARGET_ACCENT[2], TARGET_ACCENT[3])
		return
	end

	if C.Nameplate.ThreatColor and unit then
		-- Role-aware like the threat fill: a tank holding aggro (3) is the good
		-- case and gets no warning ring, a tank losing it (2) does.
		local status = UnitThreatSituation("player", unit)
		if not IsSecret(status) and status and status >= 2 and not (status == 3 and K.PlayerIsTank()) then
			local r, g, b = GetThreatStatusColor(status)
			PaintShadow(shadow, r, g, b)
			return
		end
	end

	PaintShadow(shadow, 0, 0, 0)
end
Module.UpdateTargetHighlight = UpdateTargetHighlight

-- Elite / rare / boss classification icon.
local function UpdateClassification(self)
	local icon = self.Classification
	if not icon then
		return
	end
	local class = self.unit and UnitClassification(self.unit)
	local kind = false
	if not IsSecret(class) then
		if class == "worldboss" or class == "elite" then
			kind = "gold"
		elseif class == "rareelite" or class == "rare" then
			kind = "silver"
		end
	end
	-- This runs on every health event of every plate, and most events leave the
	-- kind as it was, so the icon is only touched when it changes.
	if icon.__kind == kind then
		return
	end
	icon.__kind = kind
	if kind then
		icon:SetAtlas(kind == "gold" and "nameplates-icon-elite-gold" or "nameplates-icon-elite-silver")
		icon:Show()
	else
		icon:Hide()
	end
end

-- Format an incomplete objective's text per the config, the completed count
-- ("3/7", "40%") or what remains ("4", "60%").
local function FormatProgress(text)
	local remaining = C.Nameplate.QuestProgressFormat == "Remaining"
	local current, goal = strmatch(text, "(%d+)/(%d+)")
	if current and goal then
		current, goal = tonumber(current), tonumber(goal)
		if current < goal then
			return remaining and tostring(goal - current) or (current .. "/" .. goal)
		end
		return nil
	end
	local percent = tonumber(strmatch(text, "(%d+)%%"))
	if percent and percent < 100 then
		return remaining and (100 - percent) .. "%" or percent .. "%"
	end
	return nil
end

-- Quest objective marker. Outside instances we read
-- the structured unit tooltip and return the first INCOMPLETE objective. Inside
-- instances the tooltip is unreliable, so we fall back to the cheap relation
-- check and show the icon with no text. Returns (progress, fromParty, text),
-- progress is a string ("" means icon only) or nil for no quest, fromParty flags
-- an objective that belongs to a group member, and text is the objective line
-- itself when it could be read. Secret fields are checked first.
local function ReadQuestTooltip(unit)
	if not C.Nameplate.ShowQuestIcon then
		return nil
	end

	if IsInInstance() then
		if C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest and C_QuestLog.UnitIsRelatedToActiveQuest(unit) then
			return "", false
		end
		return nil
	end

	if not (C_TooltipInfo and C_TooltipInfo.GetUnit and Enum and Enum.TooltipDataLineType) then
		return nil
	end

	local data = C_TooltipInfo.GetUnit(unit)
	if not data or not data.lines then
		return nil
	end

	local LT = Enum.TooltipDataLineType
	local ownerIsPlayer = true
	for _, line in ipairs(data.lines) do
		local t = line.type
		if t == LT.QuestPlayer then
			-- A "<name>'s quest" divider, everything after belongs to that player.
			if not IsSecret(line.leftText) then
				-- A Forever name can carry a surname, which UnitName gives as its
				-- second value, so match the first name alone or with it.
				local text = line.leftText
				local first, surname = UnitName("player")
				ownerIsPlayer = text == first or (surname ~= nil and surname ~= "" and text == first .. " " .. surname)
			end
		elseif t == LT.QuestObjective and (ownerIsPlayer or C.Nameplate.QuestShowParty) then
			-- The line says itself whether it is done. Trust that when it is there,
			-- so an objective with no count ("Find the camp") still marks the unit.
			-- Without it, only a count or percent short of its goal counts.
			local done = line.completed
			local text = line.leftText
			if IsSecret(text) then
				text = nil
			end
			if not IsSecret(done) and done ~= nil then
				if not done then
					return text and FormatProgress(text) or "", not ownerIsPlayer, text
				end
			elseif text then
				local progress = FormatProgress(text)
				if progress then
					return progress, not ownerIsPlayer, text
				end
			end
		end
	end
	return nil
end

-- With the quest helper loaded, its icon for the unit (loot, slay, talk) takes
-- the place of our plain marker, and it marks units the tooltip does not. It only
-- knows your own quests, so a unit it marks is never shown as a party quest.
local Questie = K.Questie

-- The marker art, the plain quest mark and the cursor icons alike, sits low in
-- its square, so centred on the bar it hung below it (about 1.5 screen pixels
-- in game at the default scale). The marker is lifted, and its count is moved
-- back down by part of that so the text stays level with the bar.
local QUEST_RAISE = 2
local QUEST_COUNT_Y = -1

-- Objective type icons. The quest log gives each objective a type, and the
-- tooltip gives the unit's objective as text, so the two are matched on the
-- text with its count taken out: the log writes "0/3 Scarlet Zealot slain", the
-- tooltip can put the count after a colon. Types with no icon of their own
-- (log, event and the rest) keep the plain marker. The art is the game's own
-- interaction cursors, so a kill reads the same as the sword over an enemy.
local TYPE_ATLAS = {
	monster = "Crosshair_Attack_48",
	item = "Crosshair_lootall_48",
	object = "Crosshair_interact_48",
	-- Not a log type. A "Speak with" objective is logged as monster, so a monster
	-- objective on a unit you cannot attack is shown as talk instead of the sword.
	talk = "Crosshair_Speak_48",
}
-- Every atlas above, so the marker can tell ours from the helper's textures.
local TYPE_ART = {}
for _, atlas in next, TYPE_ATLAS do
	TYPE_ART[atlas] = true
end
-- These cursors fill their square with no padding and sit centred in it, unlike
-- the quest mark. At the marker's size they towered over the bar, and the lift
-- meant for the quest mark pushed them above its middle. They get the bar's
-- height plus a little, centred.
local TYPE_ART_PAD = 2
local TYPE_ART_GAP = 3

-- Next to a name the cursor art is sized from the name font, not the hidden
-- bar. A font string's middle sits below its letters' middle, because it holds
-- room for descenders, so the art is lifted to the letters.
local TYPE_ART_NAME_RAISE = 1

-- The marker follows the bar's end, or the name on a name-only plate, lifted
-- by whatever its current art needs. The count after it is placed per art, see
-- below.
local function AnchorQuest(self)
	local quest = self.QuestIcon
	if not quest then
		return
	end
	local db = C.Nameplate
	local named = self.__nameAnchored
	local raise, gap = QUEST_RAISE, 0
	if quest.__typeArt then
		local size = (named and db.NameSize or db.Height) + TYPE_ART_PAD
		quest:SetSize(size, size)
		raise = named and TYPE_ART_NAME_RAISE or 0
		-- No padding in the cursor art, so its handle touched the bar's border. A
		-- name has no border, and the gap there split the icon from the name.
		gap = named and 0 or TYPE_ART_GAP
	end
	quest:ClearAllPoints()
	if named then
		quest:SetPoint("LEFT", self.Name, "RIGHT", 2 + gap, raise)
	else
		quest:SetPoint("LEFT", self.Health, "RIGHT", 1 + gap, raise)
	end
	local count = self.QuestCount
	if count then
		count:ClearAllPoints()
		-- The quest mark sits low in its square, so its count is placed from the
		-- bar. The cursor art is centred in its square, so the count is centred on
		-- the art itself, nudged down because a font string's middle sits below
		-- its digits. Held at bar height, it rode above the cursor's middle.
		local y = quest.__typeArt and QUEST_COUNT_Y or (QUEST_RAISE + QUEST_COUNT_Y - raise)
		count:SetPoint("LEFT", quest, "RIGHT", quest.__texture and 1 or -4, y)
	end
end

local function ObjectiveKey(text)
	text = strlower(text)
	text = gsub(text, "^%s*%-%s+", "")
	text = gsub(text, "%d+%s*/%s*%d+", "")
	text = gsub(text, "%d+%%", "")
	text = gsub(text, ":", "")
	text = gsub(text, "%s+", " ")
	return strmatch(text, "^%s*(.-)%s*$")
end

-- Objective key to type, rebuilt from the quest log after quest events mark it
-- stale. Its size follows the quest log, so it needs no cap.
local objectiveTypes = {}
local objectiveTypesStale = true

local function RebuildObjectiveTypes()
	objectiveTypesStale = false
	wipe(objectiveTypes)
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetQuestObjectives) then
		return
	end
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info and not info.isHeader and info.questID then
			local objectives = C_QuestLog.GetQuestObjectives(info.questID)
			if objectives then
				for _, objective in ipairs(objectives) do
					local text, kind = objective.text, objective.type
					if type(text) == "string" and type(kind) == "string" and not IsSecret(text) and not IsSecret(kind) then
						objectiveTypes[ObjectiveKey(text)] = kind
					end
				end
			end
		end
	end
end

local atlasKnown = {}
local function TypeIcon(text, unit)
	if not text or not C.Nameplate.QuestTypeIcons then
		return nil
	end
	if objectiveTypesStale then
		RebuildObjectiveTypes()
	end
	local kind = objectiveTypes[ObjectiveKey(text)]
	if kind == "monster" then
		-- Can be secret, like every other UnitCanAttack read here.
		local canAttack = UnitCanAttack("player", unit)
		if not IsSecret(canAttack) and not canAttack then
			kind = "talk"
		end
	end
	local atlas = TYPE_ATLAS[kind]
	if not atlas then
		return nil
	end
	if atlasKnown[atlas] == nil then
		atlasKnown[atlas] = C_Texture.GetAtlasInfo(atlas) ~= nil
	end
	return atlasKnown[atlas] and atlas or nil
end

local function QuestProgress(unit)
	local progress, fromParty, text = ReadQuestTooltip(unit)
	local icon = Questie.OwnsNameplateIcons() and Questie.UnitIcon(unit) or nil
	if icon then
		if not progress or fromParty then
			progress = ""
		end
		fromParty = false
	elseif progress then
		icon = TypeIcon(text, unit)
	end
	return progress, fromParty, icon
end

-- QuestProgress builds the unit's tooltip, and UpdateQuest runs from the health
-- element, which means on every health event of every plate. The answer only moves
-- when quest progress does, so it is kept per GUID and re-read when the epoch
-- changes. The epoch is bumped by the quest events, which also covers a unit that
-- was off screen while its objective was completed elsewhere. Units whose GUID is
-- secret are never cached.
local questCache = {}
local questCacheSize = 0
local questEpoch = 0
local MAX_QUEST_CACHE = 300

local function BumpQuestEpoch()
	questEpoch = questEpoch + 1
	-- Objectives were added, finished or dropped, so their types are re-read.
	objectiveTypesStale = true
end

-- Quest events come in bursts, and rebuilding each plate's unit tooltip on every
-- one of them is wasted work. One shared watcher bumps the epoch and, a moment
-- after the burst settles, refreshes the plates once.
local questWatcher
local RefreshQuestPlates
local QUEST_REFRESH_DELAY = 0.3

local function QueueQuestRefresh()
	K.Coalesce("Nameplates.QuestRefresh", QUEST_REFRESH_DELAY, RefreshQuestPlates)
end

local function EnsureQuestWatcher()
	if questWatcher then
		return
	end
	questWatcher = CreateFrame("Frame")
	questWatcher:RegisterEvent("QUEST_LOG_UPDATE")
	-- A party member's objective moving does not raise QUEST_LOG_UPDATE for you.
	questWatcher:RegisterEvent("UNIT_QUEST_LOG_CHANGED")
	-- The instance check inside QuestProgress changes with the zone.
	questWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
	questWatcher:SetScript("OnEvent", function(_, event)
		BumpQuestEpoch()
		if event ~= "PLAYER_ENTERING_WORLD" then
			QueueQuestRefresh()
		end
	end)
end

-- The helper's objective data can settle after the game's quest events, so its own
-- update callback refreshes the plates too.
Questie.OnUpdate(function()
	if not questWatcher then
		return
	end
	BumpQuestEpoch()
	QueueQuestRefresh()
end)

local function CachedQuestProgress(unit, force)
	local guid = UnitGUID(unit)
	if IsSecret(guid) or not guid then
		return QuestProgress(unit)
	end

	local entry = questCache[guid]
	if entry and entry.epoch == questEpoch and not force then
		return entry.progress or nil, entry.fromParty, entry.icon
	end

	local progress, fromParty, icon = QuestProgress(unit)
	if not entry then
		if questCacheSize >= MAX_QUEST_CACHE then
			wipe(questCache)
			questCacheSize = 0
		end
		entry = {}
		questCache[guid] = entry
		questCacheSize = questCacheSize + 1
	end
	entry.epoch = questEpoch
	entry.progress = progress or false
	entry.fromParty = fromParty
	entry.icon = icon
	return progress, fromParty, icon
end

-- Swap between the helper's icon and our own marker, touching the texture only
-- when it changes. The atlas has side padding the helper's art does not, so the
-- count moves in or out with it.
local function SetQuestArt(self, icon, texture)
	if icon.__texture == texture then
		return
	end
	icon.__texture = texture
	local db = C.Nameplate
	local typeArt = texture and TYPE_ART[texture]
	if typeArt then
		-- One of our objective type icons, which are atlases.
		icon:SetAtlas(texture)
	elseif texture then
		icon:SetTexture(texture)
		icon:SetTexCoord(0, 1, 0, 1)
	else
		icon:SetAtlas("QuestNormal")
	end
	icon.__typeArt = typeArt
	if not typeArt then
		icon:SetSize(db.NameSize + 8, db.NameSize + 8)
	end
	-- The cursor art's size, lift and gap depend on the anchor, set there.
	AnchorQuest(self)
end

local function UpdateQuest(self, force)
	local icon = self.QuestIcon
	if not icon then
		return
	end
	local unit = self.unit
	local progress, fromParty, texture
	if unit then
		progress, fromParty, texture = CachedQuestProgress(unit, force)
	end
	if not progress then
		if icon.__shown ~= false then
			icon.__shown = false
			if self.QuestCount then
				self.QuestCount:SetText("")
			end
			icon:Hide()
		end
		return
	end

	-- Progress text. Always, or only while this plate is your target.
	local text = progress
	if text ~= "" and self.QuestCount and C.Nameplate.QuestProgressOnTarget then
		if not PlateIs(self, "target") then
			text = ""
		end
	end

	-- Called on every health event, and the marker is the same nearly every time,
	-- so nothing is written unless something in it changed.
	if icon.__shown and icon.__party == fromParty and icon.__text == text and icon.__texture == texture then
		return
	end
	icon.__shown, icon.__party, icon.__text = true, fromParty, text

	-- Grey a party member's quest, full colour for your own. The count follows
	-- the icon so the pair always reads as one marker.
	local textColor = fromParty and K.Colors.muted or K.Colors.highlight
	if fromParty then
		icon:SetDesaturated(true)
		icon:SetVertexColor(0.7, 0.7, 0.7)
	else
		icon:SetDesaturated(false)
		icon:SetVertexColor(1, 1, 1)
	end
	if self.QuestCount then
		self.QuestCount:SetTextColor(textColor[1], textColor[2], textColor[3])
	end
	SetQuestArt(self, icon, texture)
	icon:Show()
	if self.QuestCount then
		self.QuestCount:SetText(text)
	end
end

-- The name over the bar, laid out like a unit frame name, centred on a dark
-- strip that spans the bar and sits just above it. The text may run a little
-- wider than the bar, but not without limit, or a long name spreads over the
-- plate beside it. Used at build and whenever a plate leaves name-only mode,
-- so a recycled plate always gets both edges back.
local function AnchorBarName(self)
	local strip = self.NameStrip and self.NameStrip.Holder
	self.Name:ClearAllPoints()
	self.Name:SetPoint("LEFT", strip or self.Health, "LEFT", -24, 0)
	self.Name:SetPoint("RIGHT", strip or self.Health, "RIGHT", 24, 0)
end

-- Friendly units in name-only mode drop the bars and show just the name over a
-- soft shadow. Always sets an explicit state for every piece so a recycled plate
-- (friendly -> hostile) never keeps a leftover shadow or hidden bar.
local function UpdateNameOnly(self)
	local friendly
	if self.__previewNameOnly ~= nil then
		-- The preview plates stand in for a unit type the player is not.
		friendly = self.__previewNameOnly
	else
		friendly = IsNameOnlyUnit(self.unit)
	end
	-- A totem or minion badge (Extras.lua) takes the place of both the bar and
	-- the name, and counts as name-only for everything that hides with the bar.
	local badge = Module.UpdateBadge and Module.UpdateBadge(self) or false
	self.__badge = badge
	self.__nameOnly = friendly or badge
	local bars = not friendly and not badge

	-- Everything below is a pure function of friendly and badge, so a plate
	-- already in this state has nothing to do. This runs on every health event of
	-- every plate. The bar is checked too, because oUF re-shows it when a plate
	-- that served a widget-only or game object unit is released, without our
	-- state knowing.
	if self.__nameApplied == friendly and self.__badgeApplied == badge and self.Health:IsShown() == bars then
		return
	end
	self.__nameApplied = friendly
	self.__badgeApplied = badge

	self.Health:SetShown(bars)
	if self.KKUI_Shadow then
		self.KKUI_Shadow:SetShown(bars)
	end
	-- Only force the castbar off for plates without a bar. For everyone else we
	-- must not force it on, the oUF castbar element hides itself when idle and shows
	-- on cast start, so forcing SetShown(true) here left an empty bar sitting on
	-- every enemy plate that was not casting.
	if self.Castbar and not bars then
		self.Castbar:Hide()
	end
	if self.HealthText then
		self.HealthText:SetShown(bars)
	end
	-- The name strip belongs to the bar, so it goes with it.
	if self.NameStrip then
		self.NameStrip:SetShown(bars)
	end
	self.Name:SetShown(not badge)
	if self.NameShadow then
		self.NameShadow:SetShown(friendly and not badge)
	end
	-- Guild line only makes sense in name-only mode, on a bar it would overlap.
	if self.GuildName then
		self.GuildName:SetShown(friendly and not badge)
	end

	-- The two name-only glows have to be cleared explicitly. Both live on every
	-- plate but are only ever shown by the name-only paths, so a pooled plate that
	-- was a hovered or targeted friendly kept its glow once the frame came back
	-- round for a hostile unit with a health bar. Drop the hover watcher with them,
	-- since it only ever runs for a name-only plate.
	if bars or badge then
		if self.NameHover then
			self.NameHover:Hide()
		end
		if self.NameSelect then
			self.NameSelect:Hide()
		end
		self:SetScript("OnUpdate", nil)
	end

	-- Re-anchor the name to the plate centre when the bar is gone. This runs on every
	-- health event, and the anchor is a pure function of the state, so it is only
	-- rewritten when the state actually changed.
	if self.__nameAnchored ~= friendly then
		self.__nameAnchored = friendly
		if friendly then
			self.Name:ClearAllPoints()
			self.Name:SetPoint("CENTER", self, "CENTER", 0, 0)
		else
			AnchorBarName(self)
		end
		-- The hidden bar keeps its full width, so a marker left on its end floated
		-- far from a short name. Without the bar it follows the name text instead.
		AnchorQuest(self)
	end
end

-- Execute range. A tint over the filled part of an enemy's health bar once its
-- health drops under the chosen percent. Enemy health is a hidden number in
-- instances, so nothing is compared. The health fraction goes through a curve
-- that gives an alpha, and the alpha is handed straight to the texture.
local executeCurve
local EXECUTE_ALPHA = 0.55
Module.EXECUTE_ALPHA = EXECUTE_ALPHA
local function GetExecuteCurve()
	if executeCurve == nil then
		executeCurve = false
		local range = C.Nameplate.ExecuteRange or 0
		if range > 0 and C_CurveUtil and C_CurveUtil.CreateCurve and Enum.LuaCurveType then
			local ratio = range / 100
			local curve = C_CurveUtil.CreateCurve()
			curve:SetType(Enum.LuaCurveType.Linear)
			curve:AddPoint(0, EXECUTE_ALPHA)
			curve:AddPoint(ratio, EXECUTE_ALPHA)
			-- A short ramp past the threshold rather than a hard edge.
			curve:AddPoint(math.min(ratio + 0.004, 1), 0)
			curve:AddPoint(1, 0)
			executeCurve = curve
		end
	end
	return executeCurve or nil
end

local function UpdateExecute(self, unit)
	local tint = self.ExecuteTint
	if not tint then
		return
	end
	local curve = GetExecuteCurve()
	local canAttack = curve and UnitCanAttack("player", unit)
	local attackable = not IsSecret(canAttack) and canAttack == true
	if attackable then
		tint:SetAlpha(UnitHealthPercent(unit, true, curve))
	else
		tint:SetAlpha(0)
	end
	if self.ExecuteMark then
		self.ExecuteMark:SetShown(attackable)
	end
end

-- Class icon beside a friendly player's name on a name-only plate. A group
-- member with the tank or healer role gets the role icon in its place, since
-- that is what you look for in a crowd. Forever cannot read another player's
-- spec, so class and group role are all there is. Only redrawn when the unit
-- or its role changes, this runs on every health event.
-- Role art matches the group tools tally and the group unit frames.
local ROLE_ATLAS = {
	TANK = "icons_16x16_tank",
	HEALER = "icons_16x16_heal",
}

local function UpdateClassIcon(self)
	local icon = self.ClassIcon
	if not icon then
		return
	end
	local unit = self.unit
	local isPlayer = self.__nameOnly and unit and UnitIsPlayer(unit)
	if IsSecret(isPlayer) or not isPlayer then
		if icon.__key then
			icon.__key = nil
			icon:Hide()
		end
		return
	end
	local guid = UnitGUID(unit)
	local role = UnitGroupRolesAssigned(unit)
	-- A reused plate must not keep the last unit's icon when this one is hidden.
	if IsSecret(guid) or IsSecret(role) or not guid then
		if icon.__key then
			icon.__key = nil
			icon:Hide()
		end
		return
	end
	-- Compared as two fields rather than one joined string, since joining them
	-- built a new string on every health event of every friendly player plate.
	-- __key holds the GUID, so clearing it alone still forces a redraw.
	if icon.__key == guid and icon.__role == role then
		return
	end
	icon.__key, icon.__role = guid, role

	local atlas = ROLE_ATLAS[role]
	if not atlas then
		local class = UnitClassBase(unit)
		atlas = not IsSecret(class) and class and ("classicon-" .. strlower(class))
	end
	if atlas and C_Texture.GetAtlasInfo(atlas) then
		icon:SetAtlas(atlas)
		icon:Show()
	else
		icon:Hide()
	end
end

-- A role change keeps the same unit, so the cached look has to be dropped.
local function OnRosterChanged(self)
	if self.ClassIcon then
		self.ClassIcon.__key = nil
		UpdateClassIcon(self)
	end
end

-- Builds the aura rows the first time a plate needs them, defined with the
-- builders below.
local EnsureAuraRows

-- The enemy buff row filters on dispel type alone, so on a friendly unit it
-- would list that unit's own Magic buffs. Hide it on anything the player cannot
-- attack. The debuff row and the crowd control icon are hidden on name-only
-- plates, which show a name and nothing under it.
local function UpdateEnemyBuffs(self)
	if self.__aurasPending then
		EnsureAuraRows(self)
	end
	local debuffs = self.KKUI_Debuffs
	if debuffs then
		local showDebuffs = not self.__nameOnly
		if debuffs.__kkuiShown ~= showDebuffs then
			debuffs.__kkuiShown = showDebuffs
			debuffs:SetShown(showDebuffs)
		end
	end
	local cc = self.KKUI_CrowdControl
	if cc then
		local showCC = not self.__nameOnly
		if cc.__kkuiShown ~= showCC then
			cc.__kkuiShown = showCC
			cc:SetShown(showCC)
		end
	end
	local container = self.KKUI_Buffs
	if not container then
		return
	end
	local show
	if self.__previewNameOnly ~= nil then
		show = not self.__previewNameOnly
	else
		local attackable = self.unit and UnitCanAttack("player", self.unit)
		show = not IsSecret(attackable) and attackable == true and not self.__badge
	end
	if container.__kkuiShown ~= show then
		container.__kkuiShown = show
		container:SetShown(show)
	end
end

local function PostUpdateHealth(health, unit)
	local self = health.__owner
	if not self then
		return
	end
	-- The profiler (Profile.lua) times each step while it runs. Off, this
	-- path is the plain calls below.
	local run = Module.ProfileRun
	if run then
		run("health: execute", UpdateExecute, self, unit)
		run("health: name only", UpdateNameOnly, self)
		run("health: enemy buffs", UpdateEnemyBuffs, self)
		run("health: class icon", UpdateClassIcon, self)
		run("health: target highlight", UpdateTargetHighlight, self)
		run("health: classification", UpdateClassification, self)
		run("health: quest", UpdateQuest, self)
		run("health: target arrows", Module.UpdateTargetArrows, self)
		return
	end
	UpdateExecute(self, unit)
	-- Name-only first. The target highlight reads self.__nameOnly.
	UpdateNameOnly(self)
	UpdateEnemyBuffs(self)
	UpdateClassIcon(self)
	UpdateTargetHighlight(self)
	UpdateClassification(self)
	UpdateQuest(self)
	Module.UpdateTargetArrows(self)
end

local function RepaintPlate(plate)
	local frame = plate and plate.unitFrame
	if frame and frame.unit and frame.Health then
		frame.Health:ForceUpdate()
	end
end

-- Registered once on the module (Core.lua) while Focus Color is on. The old
-- focus loses its colour and the new one gains it. A plate handed to another
-- unit since then is only repainted in its own right colour.
function Module:OnFocusChanged()
	local get = C_NamePlate and C_NamePlate.GetNamePlateForUnit
	local plate = get and get("focus") or nil
	local old = focusPlate
	focusPlate = plate
	if old and old ~= plate then
		RepaintPlate(old)
	end
	RepaintPlate(plate)
end

-- Unitless oUF event, fired on every plate. The target highlight has to react
-- to target changes on its own, otherwise the old plate keeps the accent and the
-- new one never gets it until its health happens to tick (the "stuck" border).
local function OnTargetChanged(self)
	UpdateTargetHighlight(self)
	-- Progress text can be target-only, so refresh it when the target changes.
	UpdateQuest(self)
	Module.UpdateTargetArrows(self)
end

-- Name-only hover glow. Lit while the cursor is over this plate's unit.
--
-- UPDATE_MOUSEOVER_UNIT fires when the cursor gains a unit but not reliably
-- when it moves off to empty space, so the event alone would leave the glow
-- stuck on. While the glow is lit we poll on a throttle and drop it the moment
-- the cursor is no longer over this unit. The watcher unhooks itself so an idle
-- plate costs nothing.
local HOVER_THROTTLE = 0.1

local function IsHovered(self)
	local unit = self.unit
	return self.__nameOnly and not self.__badge and unit and PlateIs(self, "mouseover") or false
end

local function HoverWatch(self, elapsed)
	self.__hoverElapsed = (self.__hoverElapsed or 0) + elapsed
	if self.__hoverElapsed < HOVER_THROTTLE then
		return
	end
	self.__hoverElapsed = 0
	if not IsHovered(self) then
		self.NameHover:Hide()
		self:SetScript("OnUpdate", nil)
	end
end

-- The game keeps the same plate when a unit turns hostile or friendly (a duel,
-- a mob that aggros), and health only repaints its colour then. Name-only mode,
-- the buff row and the class icon live in the health PostUpdate, so it is run.
local function OnFactionChanged(self, _, unit)
	if unit == self.unit and self.Health then
		-- A minion badge depends on whether the unit can be attacked.
		if Module.ResetBadge then
			Module.ResetBadge(self)
		end
		self.Health:ForceUpdate()
		-- A unit that turned hostile may need the range poll again.
		if Module.WakeRangeFade then
			Module.WakeRangeFade()
		end
	end
end

local function OnMouseover(self)
	-- Only a name-only plate has a hover glow. Every other plate had it cleared when
	-- it left that mode, and this event fires on every plate each time the pointer
	-- crosses a unit.
	if not self.NameHover or not self.__nameOnly or self.__badge then
		return
	end
	if IsHovered(self) then
		self.NameHover:Show()
		self.__hoverElapsed = 0
		self:SetScript("OnUpdate", HoverWatch)
	else
		self.NameHover:Hide()
		self:SetScript("OnUpdate", nil)
	end
end

local function RefreshQuestPlatesNow()
	for _, frame in next, oUF.objects do
		if frame.isNamePlate and frame.QuestIcon and frame.unit and frame:IsShown() then
			UpdateQuest(frame, true)
			Module.UpdateTargetArrows(frame)
		end
	end
end

function RefreshQuestPlates()
	local run = Module.ProfileRun
	if run then
		run("quest refresh (all plates)", RefreshQuestPlatesNow)
	else
		RefreshQuestPlatesNow()
	end
end

-- The quest options change what a plate shows, not the quest log, so the cached
-- answers are dropped and the shown plates read again.
function Module:RefreshQuestOptions()
	BumpQuestEpoch()
	K.CancelCoalesce("Nameplates.QuestRefresh")
	RefreshQuestPlates()
end

-- ---------------------------------------------------------------------------
-- Custom unit colours (kill-first / focus lists)
-- ---------------------------------------------------------------------------

-- npcID -> { r, g, b }, rebuilt from config so a change applies without a reload.
K.NameplateCustomColors = {}

function K.BuildNameplateColors()
	wipe(K.NameplateCustomColors)
	local list = C.Nameplate and C.Nameplate.CustomColors
	if list then
		for npcID, color in pairs(list) do
			K.NameplateCustomColors[npcID] = color
		end
	end
end

-- Health colour override, run after oUF's own colouring:
--   1. an npcID on the custom list always wins,
--   2. players keep the class / reaction colour oUF gave them,
--   3. enemies get a threat colour when that option is on, otherwise their
--      reaction colour, and a solid hostile colour when the reaction is secret,
--      so a mob we are fighting never falls back to the plain green health fill.
-- A hostile unit is treated as a caster when it runs on mana, the one signal the
-- API gives for a nameplate unit. Read live each colour update so a recycled plate
-- never keeps a stale role, and guarded for a secret power type.
local function PlateIsCaster(unit)
	local power = UnitPowerType and UnitPowerType(unit)
	return not IsSecret(power) and power ~= nil and power == 0
end

local customColors = K.NameplateCustomColors

-- A tank sees red on every mob it does not hold, which in a two tank group
-- includes the ones the other tank is meant to have. Those get their own calm
-- colour so a loose mob still stands out. The other tank is a group member with
-- the tank role or the raid main tank assignment, and any secret answer counts
-- as no.
local OFFTANK_COLOR = { 0.3, 0.55, 0.9 }

local function MobOnOtherTank(unit)
	if not IsInGroup() then
		return false
	end
	local target = unit .. "target"
	local isMe = UnitIsUnit(target, "player")
	if IsSecret(isMe) or isMe then
		return false
	end
	local role = UnitGroupRolesAssigned(target)
	if not IsSecret(role) and role == "TANK" then
		return true
	end
	local mainTank = GetPartyAssignment("MAINTANK", target)
	return not IsSecret(mainTank) and mainTank == true
end

local function CustomHealthColor(health, unit)
	-- This runs on every health tick of every plate. The custom list is usually
	-- empty, and then the GUID is never split.
	local npcID = next(customColors) ~= nil and NPCID(unit)
	local custom = npcID and customColors[npcID]
	if custom then
		health:SetStatusBarColor(custom[1], custom[2], custom[3])
		return
	end

	-- Your focus, so a crowd control or interrupt target is easy to find again.
	-- Below the custom list, which the player set per mob, and above the rest.
	if C.Nameplate.FocusHighlight then
		if PlateIs(health.__owner, "focus") then
			focusPlate = health.__owner:GetParent()
			local c = C.Nameplate.FocusColor
			health:SetStatusBarColor(c[1], c[2], c[3])
			return
		end
	end

	-- A mob someone else tagged keeps the grey oUF gave it, the same as the target
	-- frame, rather than being painted over by the role, threat or reaction colour
	-- below. Same test oUF uses, guarded in case either read comes back secret.
	local controlled = UnitPlayerControlled(unit)
	if not IsSecret(controlled) and not controlled then
		local tapDenied = UnitIsTapDenied(unit)
		if not IsSecret(tapDenied) and tapDenied then
			local tapped = oUF.colors and oUF.colors.tapped
			if tapped then
				health:SetStatusBarColor(tapped:GetRGB())
				return
			end
		end
	end

	local isPlayer = UnitIsPlayer(unit)
	if IsSecret(isPlayer) or isPlayer then
		return
	end

	-- Role colours. Hostile plates read as caster or melee so casters stand out.
	-- Sits above reaction colour so the split is visible, below the custom and threat
	-- colours which the player set on purpose. When threat colouring is on we let a
	-- live threat situation win, but the threat read can be a secret for an enemy in
	-- Midnight, so guard it the same way the threat fill below does.
	-- Read once and shared with the threat fill below.
	local threat = C.Nameplate.ThreatHealthColor and UnitThreatSituation("player", unit)
	if threat and IsSecret(threat) then
		threat = nil
	end
	-- Only a threat state that has a colour wins. Status 0 on a non-tank has none,
	-- so the role colour still shows there.
	local isTank = threat and K.PlayerIsTank()
	local threatColor = threat and K.ThreatFillColor(threat, isTank)
	if isTank and threat == 0 and MobOnOtherTank(unit) then
		threatColor = OFFTANK_COLOR
	end
	if C.Nameplate.RoleColors and not threatColor then
		local reaction = UnitReaction(unit, "player")
		if not IsSecret(reaction) and reaction and reaction <= 4 then
			local c = PlateIsCaster(unit) and C.Nameplate.CasterColor or C.Nameplate.MeleeColor
			if c then
				health:SetStatusBarColor(c[1], c[2], c[3])
				return
			end
		end
	end

	if threatColor then
		health:SetStatusBarColor(threatColor[1], threatColor[2], threatColor[3])
		return
	end

	local reaction = K.UnitReactionIndex(unit)
	if reaction then
		local c = oUF.colors.reaction[reaction]
		if c then
			health:SetStatusBarColor(c:GetRGB())
			return
		end
	end

	-- Reaction unknown (secret). Fall back to the hostile colour, not stock green.
	local hostile = oUF.colors and oUF.colors.reaction and oUF.colors.reaction[2]
	if hostile then
		health:SetStatusBarColor(hostile:GetRGB())
	end
end

-- The threat fill and the threat shadow only read threat when health or the
-- target changed, so a tank losing a mob at full health saw nothing. The mob's
-- threat list event repaints both without a full health update. The fill only
-- reads threat with the threat fill option on, so without it only the shadow
-- needs the repaint.
local function OnThreatChanged(self, _, unit)
	if unit ~= self.unit or not self.Health then
		return
	end
	if C.Nameplate.ThreatHealthColor then
		CustomHealthColor(self.Health, unit)
	end
	UpdateTargetHighlight(self)
end

-- ---------------------------------------------------------------------------
-- Element builders
-- ---------------------------------------------------------------------------

local function BuildHealth(self)
	local db = C.Nameplate
	local health = CreateFrame("StatusBar", nil, self)
	health:SetStatusBarTexture(K.GetTexture(C.Unitframe and C.Unitframe.Texture or "KkthnxUI"))
	-- oUF points `self` at the whole nameplate base, so size the health bar
	-- explicitly and centre it rather than filling the oversized parent.
	health:SetSize(db.Width, db.Height)
	health:SetPoint("CENTER", self, "CENTER", 0, 0)
	health.colorReaction = true
	health.colorClass = db.ClassColor
	-- oUF's threat colouring greys the bar at threat status 0 (group DPS with no
	-- aggro), which read as "everything turns grey". We colour threat on the
	-- shadow instead, so the fill keeps its reaction / class colour.
	health.colorThreat = false
	health.colorTapping = true
	health.colorDisconnected = true
	health.PostUpdate = PostUpdateHealth
	health.PostUpdateColor = CustomHealthColor

	local bg = health:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.12, 0.12, 0.12, 0.9)
	health.bg = bg
	self.Health = health

	if (db.ExecuteRange or 0) > 0 then
		local color = db.ExecuteColor or { 0.6, 0.3, 1 }
		local tint = health:CreateTexture(nil, "OVERLAY", nil, 1)
		tint:SetAllPoints(health:GetStatusBarTexture())
		tint:SetColorTexture(color[1], color[2], color[3], 1)
		tint:SetAlpha(0)
		self.ExecuteTint = tint
		-- A thin tick where the threshold sits, so you can see the tint coming.
		local mark = health:CreateTexture(nil, "OVERLAY", nil, 2)
		mark:SetColorTexture(1, 1, 1, 0.6)
		mark:SetWidth(2 * K.Mult)
		mark:SetPoint("TOP", health, "TOPLEFT", floor(db.Width * db.ExecuteRange / 100), 0)
		mark:SetPoint("BOTTOM", health, "BOTTOMLEFT", floor(db.Width * db.ExecuteRange / 100), 0)
		mark:Hide()
		self.ExecuteMark = mark
	end
	-- Soft shadow instead of the hard border. Its colour doubles as the
	-- target highlight and threat cue (see UpdateTargetHighlight).
	K.CreateShadow(health)
	self.KKUI_Shadow = health.KKUI_Shadow

	-- Health value, centred on the bar like the unit frames.
	if db.ShowHealthText then
		local hp = health:CreateFontString(nil, "OVERLAY")
		K.SetFont(hp, db.NameSize - 1, K.FontOutlineStyle())
		hp:SetPoint("CENTER", health, "CENTER", 0, 0)
		hp:SetJustifyH("CENTER")
		self:Tag(hp, "[kkui:nphealth]")
		self.HealthText = hp
	end
end

local function BuildName(self)
	-- The strip, the same colour and alpha the unit frame name strips use.
	local size = C.Nameplate.NameSize
	local strip = K.CreateTextShade(self, "BACKGROUND", -2)
	strip.Holder:SetPoint("LEFT", self.Health, "LEFT", 0, 0)
	strip.Holder:SetPoint("RIGHT", self.Health, "RIGHT", 0, 0)
	strip.Holder:SetPoint("BOTTOM", self.Health, "TOP", 0, 1)
	strip.Holder:SetHeight(size + 6)
	strip:SetColor(K.StripColor[1], K.StripColor[2], K.StripColor[3], K.GradientAlpha.strip)
	strip:Show()
	self.NameStrip = strip

	local name = self:CreateFontString(nil, "OVERLAY")
	K.SetFont(name, size, K.FontOutlineStyle())
	self.Name = name
	AnchorBarName(self)
	name:SetWordWrap(false)
	name:SetJustifyH("CENTER")
	-- Colour through the tag system so it updates on name/faction events, not
	-- only when the health bar happens to recolour (which needed a target/click).
	self:Tag(name, "[kkui:nplevel][kkui:npnamecolor][kkui:name]")

	-- Name-only highlights. A hover shade and a target shade framing the name text
	-- (they only show in name-only mode, driven from the update handlers). These
	-- were Blizzard search atlases, whose violet was baked into the art and matched
	-- nothing else we draw. They are our own gradients now, so the colour and the
	-- alpha come from the shared palette like everything else.
	local hover = K.CreateTextShade(self, "ARTWORK", 1)
	hover:SetRegion(name, 10, 4)
	hover:SetColor(K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3], K.GradientAlpha.lineSoft)
	self.NameHover = hover

	local selectShade = K.CreateTextShade(self, "ARTWORK", 2)
	selectShade:SetRegion(name, 10, 4)
	selectShade:SetColor(TARGET_ACCENT[1], TARGET_ACCENT[2], TARGET_ACCENT[3], K.GradientAlpha.lineSoft)
	self.NameSelect = selectShade

	-- Guild line under the name (players only, empty tag hides itself).
	if C.Nameplate.ShowGuildName then
		local guild = self:CreateFontString(nil, "OVERLAY")
		K.SetFont(guild, C.Nameplate.NameSize - 2, K.FontOutlineStyle())
		guild:SetPoint("TOP", name, "BOTTOM", 0, -2)
		guild:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
		self:Tag(guild, "[kkui:npguild]")
		self.GuildName = guild
	end
end

-- Cast colour while interruptible, the grey no-interrupt colour while not
-- (matching the unit frame castbars). notInterruptible can be a secret boolean,
-- so colour through SetVertexColorFromBoolean rather than an if.
local CAST_CLR = CreateColor(CAST_COLOR[1], CAST_COLOR[2], CAST_COLOR[3])
local CHANNEL_CLR = CreateColor(K.CastColors.channel[1], K.CastColors.channel[2], K.CastColors.channel[3])
local NOINTERRUPT_CLR = CreateColor(K.CastColors.noInterrupt[1], K.CastColors.noInterrupt[2], K.CastColors.noInterrupt[3])

-- notInterruptible arrives as a PostCastStart argument in the current oUF. It can
-- be a Midnight secret boolean (enemy casts), a plain boolean, or nil. Only the
-- secret path may use SetVertexColorFromBoolean, and a plain value would error
-- there, so branch on it.
-- Cast in progress, gold while interruptible and grey while not. Shared by the
-- start callback and the mid-cast interruptibility change so a spell that flips (a
-- kick immunity dropping, say) recolours instead of staying its start colour. A
-- failed or interrupted cast goes red.
local FAIL_COLOR = K.CastColors.fail

local function CastRecolor(cast, notInterruptible)
	local tex = cast:GetStatusBarTexture()
	local base = cast.__channel and CHANNEL_CLR or CAST_CLR
	if IsSecret(notInterruptible) then
		if tex and tex.SetVertexColorFromBoolean then
			tex:SetVertexColorFromBoolean(notInterruptible, NOINTERRUPT_CLR, base)
		end
	elseif notInterruptible then
		cast:SetStatusBarColor(NOINTERRUPT_CLR:GetRGB())
	else
		cast:SetStatusBarColor(base:GetRGB())
	end
end

-- oUF asks this before every cast event and shows the bar after PostCastStart,
-- so a hide there was undone at once. A friendly name-only plate has no bar to
-- hang a cast on, so its cast events stop here and the bar stays hidden.
-- Read fresh rather than from __nameOnly. On a new spawn oUF can run the
-- castbar before the health update that sets it, so a recycled plate still
-- held the last unit's state and hid an enemy's cast or showed a friend's.
local function CastShouldShow(cast, unit)
	local owner = cast.__owner
	if not owner or owner.__unit ~= unit then
		return false
	end
	-- A totem or minion badge (Extras.lua) has no bar to hang a cast on.
	if owner.__badgeKind then
		cast:Hide()
		return false
	end
	local nameOnly = owner.__previewNameOnly
	if nameOnly == nil then
		nameOnly = IsNameOnlyUnit(unit)
	end
	if nameOnly then
		cast:Hide()
		return false
	end
	return true
end

-- Who the cast is aimed at, in a line under the bar. Read at cast start and again
-- when the caster changes target mid-cast. The name can come back secret, which
-- SetText still draws, but then it cannot be compared or coloured, so it shows plain.
local YOU_TEXT = _G.YOU or "You"
local YOU_COLOR = { 1, 0.35, 0.3 }

local function UpdateCastTarget(cast, unit)
	local text = cast.TargetText
	if not text then
		return
	end
	local target = unit .. "target"
	local name = UnitName(target)
	if IsSecret(name) then
		text:SetText(name)
		text:SetTextColor(1, 1, 1)
		return
	end
	if not name or name == "" then
		text:SetText("")
		return
	end
	local isMe = UnitIsUnit(target, "player")
	if not IsSecret(isMe) and isMe then
		text:SetText(YOU_TEXT)
		text:SetTextColor(YOU_COLOR[1], YOU_COLOR[2], YOU_COLOR[3])
		return
	end
	text:SetText(name)
	-- NPC targets, and any answer that comes back secret, stay white.
	local color
	local isPlayer = UnitIsPlayer(target)
	if not IsSecret(isPlayer) and isPlayer then
		local _, class = UnitClass(target)
		color = not IsSecret(class) and class and oUF.colors.class[class]
	end
	if color then
		text:SetTextColor(color:GetRGB())
	else
		text:SetTextColor(1, 1, 1)
	end
end

local function OnUnitTarget(self, _, unit)
	if unit ~= self.unit then
		return
	end
	local cast = self.Castbar
	if cast and cast.TargetText and cast:IsShown() and not cast.__failed then
		UpdateCastTarget(cast, unit)
	end
	-- The off-tank colour follows who the mob is hitting.
	if self.__repaintOnTarget and self.Health then
		CustomHealthColor(self.Health, unit)
	end
end

local function OnCastStart(cast, unit, _, notInterruptible)
	-- An interrupt turns the duration binding off so the old cast stops counting
	-- down, so bring it back for the new one.
	cast.__failed = nil
	UpdateCastTarget(cast, unit)
	-- Green while channelling, as Blizzard paints it.
	cast.__channel = K.IsChanneling(unit)
	if cast.Time and cast.Time.binding then
		cast.Time.binding:SetEnabled(true)
	end
	CastRecolor(cast, notInterruptible)
end

local function OnCastInterruptible(cast, _, _, notInterruptible)
	-- A bar held on screen after an interrupt keeps its red.
	if cast.__failed then
		return
	end
	CastRecolor(cast, notInterruptible)
end

-- A failed or interrupted cast goes red and fills, and its timer stops. The timer
-- text belongs to a client side duration binding that keeps counting the original
-- cast down over anything we write, so it has to be switched off, the same as on
-- the unit frame castbars.
local function OnCastFail(cast)
	cast:SetStatusBarColor(FAIL_COLOR[1], FAIL_COLOR[2], FAIL_COLOR[3])
	cast.__failed = true
	if cast.TargetText then
		cast.TargetText:SetText("")
	end
	if cast.Time then
		if cast.Time.binding then
			cast.Time.binding:SetEnabled(false)
		end
		cast.Time:SetText("")
	end
	cast:SetMinMaxValues(0, 1)
	cast:SetValue(1)
end

-- How long a kicked or failed cast stays up while Show Interrupter is on. Without
-- a hold oUF hides the bar on the next frame, too soon to read a name.
local INTERRUPT_HOLD = 1.5
local INTERRUPTED_TEXT = _G.INTERRUPTED or "Interrupted"
local INTERRUPTED_BY_TEXT = _G.SPELL_INTERRUPTED_BY or "Interrupted: %s"
local UNKNOWN_NAME = _G.UNKNOWNOBJECT

-- "Interrupted: Name" in the interrupter's class colour, the way the game's own
-- castbar words it. oUF has already written plain "Interrupted", which stays when
-- the GUID or name comes back secret, empty or unknown.
local function InterrupterText(guid)
	if IsSecret(guid) or not guid or guid == "" then
		return nil
	end
	local name = UnitNameFromGUID(guid)
	if IsSecret(name) or not name or name == "" or name == UNKNOWN_NAME then
		return nil
	end
	-- A pet or NPC interrupter has no class and keeps the plain text colour.
	local _, class = UnitClassFromGUID(guid)
	if not IsSecret(class) and class and K.ClassColors[class] then
		name = K.ClassColorText(class, name)
	end
	return INTERRUPTED_BY_TEXT:format(name)
end

local function OnCastInterrupted(cast, _, _, interruptedBy)
	OnCastFail(cast)
	if cast.Text then
		cast.Text:SetText(InterrupterText(interruptedBy) or INTERRUPTED_TEXT)
	end
end

local function BuildCastbar(self)
	if not C.Nameplate.ShowCastbar then
		return
	end
	local height = C.Nameplate.CastbarHeight
	local cast = CreateFrame("StatusBar", nil, self)
	cast:SetStatusBarTexture(K.GetTexture(C.Unitframe and C.Unitframe.Texture or "KkthnxUI"))
	cast:SetStatusBarColor(CAST_COLOR[1], CAST_COLOR[2], CAST_COLOR[3])
	cast:SetHeight(height)
	cast:SetPoint("TOPLEFT", self.Health, "BOTTOMLEFT", 0, -GAP)
	cast:SetPoint("TOPRIGHT", self.Health, "BOTTOMRIGHT", 0, -GAP)
	K.CreateBackground(cast, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.CreateShadow(cast)
	cast.PostCastStart = OnCastStart
	cast.ShouldShow = CastShouldShow
	cast.PostCastInterruptible = OnCastInterruptible
	cast.PostCastFail = OnCastFail
	if C.Nameplate.InterruptName then
		cast.timeToHold = INTERRUPT_HOLD
		cast.PostCastInterrupted = OnCastInterrupted
	else
		cast.PostCastInterrupted = OnCastFail
	end

	-- Square icon box to the left, matched to the castbar height.
	local iconHolder = CreateFrame("Frame", nil, cast)
	iconHolder:SetSize(height, height)
	iconHolder:SetPoint("RIGHT", cast, "LEFT", -GAP, 0)
	K.CreateBackground(iconHolder, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.CreateShadow(iconHolder)
	local icon = iconHolder:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	cast.Icon = icon

	-- Padlock over the bar while the cast cannot be interrupted, oUF drives its
	-- alpha from notInterruptible.
	local shield = cast:CreateTexture(nil, "OVERLAY")
	shield:SetAtlas("UI-CharacterCreate-PadLock", false)
	shield:SetSize(height * 0.9 * (63 / 76), height * 0.9)
	shield:SetPoint("CENTER", cast, "CENTER", 0, 0)
	shield:SetAlpha(0)
	cast.Shield = shield

	-- Spell name (left) and remaining time (right).
	local name = self:CreateFontString(nil, "OVERLAY")
	K.SetFont(name, C.Nameplate.NameSize - 1, K.FontOutlineStyle())
	name:SetParent(cast)
	name:SetPoint("LEFT", cast, "LEFT", 3, 0)
	name:SetJustifyH("LEFT")
	-- One line, cut with an ellipsis. A long spell name otherwise wraps and
	-- spills out of the bar.
	name:SetWordWrap(false)
	cast.Text = name

	local time = self:CreateFontString(nil, "OVERLAY")
	K.SetFont(time, C.Nameplate.NameSize - 1, K.FontOutlineStyle())
	time:SetParent(cast)
	time:SetPoint("RIGHT", cast, "RIGHT", -3, 0)
	time:SetJustifyH("RIGHT")
	cast.Time = time
	name:SetPoint("RIGHT", time, "LEFT", -4, 0)

	if C.Nameplate.CastTarget then
		local target = self:CreateFontString(nil, "OVERLAY")
		K.SetFont(target, C.Nameplate.NameSize - 1, K.FontOutlineStyle())
		target:SetParent(cast)
		target:SetPoint("TOP", cast, "BOTTOM", 0, -3)
		target:SetWordWrap(false)
		target:SetWidth(C.Nameplate.Width)
		cast.TargetText = target
	end

	self.Castbar = cast
end

-- How many debuffs fit across the plate, and how many rows that makes. A single
-- row of the maximum ran past the right edge of the plate whenever the icons were
-- wider than the bar, so extra icons wrap upward instead.
-- With Only My Debuffs on, the debuff row gains two small groups for auras other
-- players put on the unit. Crowd control comes first so a sheep or a stun is the
-- first icon, and the shared class debuffs (Sunder Armor, curses, Faerie Fire)
-- follow your own. Each has its own cap, so the row is sized for all three.
local CC_MAX, SHARED_MAX = 2, 3

-- The debuff lists are kept per class token.
local function ClassList(lists)
	if type(lists) == "table" then
		return lists[K.Class] or ""
	end
	return lists or ""
end

-- The large crowd control icon, beside the bar or centred above the name, or
-- nil when it is off or the client has no crowd control filter.
local function CCIconMode(db)
	if not db.ShowDebuffs then
		return
	end
	local mode = db.CrowdControlIcon
	local tokens = AuraUtil and AuraUtil.AuraFilters
	if (mode == "Beside" or mode == "Above") and tokens and tokens.CrowdControl then
		return mode
	end
end

-- Above the name the icon takes the spot where the debuff row starts, so the
-- rows over it move up by its height.
local function CCIconReserve(db)
	if CCIconMode(db) == "Above" then
		return db.CrowdControlSize + db.AuraSpacing
	end
	return 0
end

-- Where a debuff or buff row starts. Centred rows anchor by their middle. The
-- container sizes itself to the icons it shows, so the row stays centred as
-- debuffs come and go, with nothing measured while aura data is secret.
local function RowPoint(self, db, y)
	if db.DebuffAlign == "Centre" then
		return { "BOTTOM", self.Health, "TOP", 0, y }, true
	end
	return { "BOTTOMLEFT", self.Health, "TOPLEFT", 0, y }, false
end

local function ExtraDebuffGroups(db)
	if not db.OnlyMyDebuffs then
		return false, false
	end
	-- The large icon already shows everyone's crowd control.
	return db.CrowdControl == true and not CCIconMode(db), true
end

local function DebuffSlotCount(db)
	local cc, shared = ExtraDebuffGroups(db)
	return db.MaxAuras + (cc and CC_MAX or 0) + (shared and SHARED_MAX or 0)
end

local function DebuffGrid(db)
	local total = DebuffSlotCount(db)
	local step = db.AuraSize + db.AuraSpacing
	local perRow = floor((db.Width + db.AuraSpacing) / step)
	perRow = math.max(1, math.min(total, perRow))
	return perRow, math.ceil(total / perRow)
end

-- A spell ID list setting as the map the aura container takes, nil when empty.
local function SpellSet(list)
	local set
	for id in gmatch(list or "", "%d+") do
		set = set or {}
		set[tonumber(id)] = true
	end
	return set
end

-- Candidate filters per group. The Hidden Debuffs list rides every group. The
-- shared group always gets an include list, an empty one when the setting is
-- empty, because a group with no include list would admit every debuff.
local function DebuffGroupFilters(key)
	local db = C.Nameplate
	local hidden = SpellSet(ClassList(db.HiddenDebuffs))
	if key == "npshared" then
		local include = SpellSet(ClassList(db.SharedDebuffs)) or {}
		if hidden then
			for id in pairs(hidden) do
				include[id] = nil
			end
		end
		return { includeSpellIDs = include }
	end
	return hidden and { excludeSpellIDs = hidden } or nil
end

-- Every debuff container ever built, so a list edit reaches the plates already
-- on screen. Weak keys, because the plates are pooled and never freed anyway.
local debuffContainers = setmetatable({}, { __mode = "k" })

-- Push the current lists to every plate. An empty table, not nil, so a cleared
-- list really clears the old filter.
function Module:RefreshHiddenDebuffs()
	local ccOn, sharedOn = ExtraDebuffGroups(C.Nameplate)
	local keys = { "npdebuffs" }
	if CCIconMode(C.Nameplate) then
		keys[#keys + 1] = "npccicon"
	end
	if ccOn then
		keys[#keys + 1] = "npcc"
	end
	if sharedOn then
		keys[#keys + 1] = "npshared"
	end
	for _, key in ipairs(keys) do
		local filters = DebuffGroupFilters(key) or {}
		-- Only the crowd control icon holds npccicon, and it holds nothing else. The
		-- client asserts on a key a container lacks, so each gets only its own.
		local iconKey = key == "npccicon"
		for container in pairs(debuffContainers) do
			if container.SetAuraGroupCandidateFilters and iconKey == (container.__kkuiCCIcon == true) then
				pcall(container.SetAuraGroupCandidateFilters, container, key, filters)
			end
		end
	end
end
Module.RefreshSharedDebuffs = Module.RefreshHiddenDebuffs

-- What each class can take off an enemy, from the Forever 1.60.1.71091 spell
-- data. Dispel Magic, Purge and the Felhunter's Devour Magic remove Magic.
-- Tranquilizing Shot removes Frenzy, a dispel type with no name in the data, so
-- the aura carries no dispelName at all. Shield Slam is a Protection talent, so
-- warriors are left out.
local REMOVABLE_BUFFS = {
	PRIEST = "Magic",
	SHAMAN = "Magic",
	WARLOCK = "Magic",
	HUNTER = "Frenzy",
}

-- The filter string and candidate filters for the enemy buff row. DISPELLABLE is
-- worked out by the client itself, so it keeps working where enemy aura data is
-- secret (instanced PvP), where a candidate compare on dispelName sees nothing.
-- It admits Magic and Frenzy alike, so a hunter's row drops Magic to keep only
-- the frenzies. A client without the token falls back to matching Magic by name,
-- and hunters get no row there because Frenzy has no name to match.
local function EnemyBuffFilters(kind)
	local tokens = AuraUtil and AuraUtil.AuraFilters
	local dispellable = tokens and tokens.Dispellable
	if dispellable then
		local filter = "HELPFUL|" .. (tokens.IncludeNameplateOnly or "INCLUDE_NAME_PLATE_ONLY") .. "|" .. dispellable
		if kind == "Frenzy" then
			return filter, { excludeDispelTypes = { Magic = true, Curse = true, Disease = true, Poison = true } }
		end
		return filter, nil
	end
	if kind == "Magic" then
		return "HELPFUL", { includeDispelTypes = { Magic = true } }
	end
end

-- Height the debuff rows take, so the rows above them clear it.
local function DebuffRowsHeight(db)
	if not db.ShowDebuffs then
		return 0
	end
	local _, rows = DebuffGrid(db)
	return rows * (db.AuraSize + db.AuraSpacing)
end

local function BuildDebuffs(self)
	if not C.Nameplate.ShowDebuffs then
		return
	end
	local db = C.Nameplate
	local perRow = DebuffGrid(db)
	local tokens = AuraUtil and AuraUtil.AuraFilters
	local filter = db.OnlyMyDebuffs and "HARMFUL|PLAYER" or "HARMFUL"
	-- Crowd control has its own large icon, so the row leaves it out.
	if CCIconMode(db) then
		filter = filter .. "|!" .. tokens.CrowdControl
	end
	-- Slots lay out in the order given. The extra groups take only what other
	-- players cast (!PLAYER, worked out by the client so it holds where aura data
	-- is secret), so nothing of yours shows twice.
	local slots = {}
	local ccOn, sharedOn = ExtraDebuffGroups(db)
	if ccOn and tokens and tokens.CrowdControl then
		slots[#slots + 1] = { key = "npcc", filter = "HARMFUL|" .. tokens.CrowdControl .. "|!PLAYER", max = CC_MAX, candidateFilters = DebuffGroupFilters("npcc") }
	end
	slots[#slots + 1] = { key = "npdebuffs", filter = filter, max = db.MaxAuras, candidateFilters = DebuffGroupFilters("npdebuffs") }
	if sharedOn then
		slots[#slots + 1] = { key = "npshared", filter = "HARMFUL|!PLAYER", max = SHARED_MAX, candidateFilters = DebuffGroupFilters("npshared") }
	end
	-- Built on the CustomAuraContainer intrinsic (12.1 blocks reading enemy auras
	-- from tainted code). Sits clear above the name and class-resource bar.
	local point, centred = RowPoint(self, db, db.NameSize + 32 + CCIconReserve(db))
	local container = K.CreateAuraContainer(self, {
		point = point,
		centred = centred,
		size = db.AuraSize,
		spacing = db.AuraSpacing,
		perRow = perRow,
		anchorPoint = "BOTTOMLEFT",
		growthH = "Right",
		growthV = "Up",
		dispelBorder = true,
		shadow = true,
		slots = slots,
	})
	self.KKUI_Debuffs = container
	if container then
		debuffContainers[container] = true
		K.TrackAuraContainer(self, container)
	end
end

-- One row of enemy buffs the player can remove, above the debuffs. The game does
-- not let an addon pick enemy buffs by spell, only by dispel type, so the row
-- asks for what this class removes. Shown on attackable units only, see
-- UpdateEnemyBuffs.
local function BuildEnemyBuffs(self)
	local kind = C.Nameplate.EnemyBuffs and REMOVABLE_BUFFS[K.Class]
	local filter, candidates
	if kind then
		filter, candidates = EnemyBuffFilters(kind)
	end
	if not filter then
		return
	end
	local db = C.Nameplate
	local perRow = DebuffGrid(db)
	local point, centred = RowPoint(self, db, db.NameSize + 32 + CCIconReserve(db) + DebuffRowsHeight(db))
	local container = K.CreateAuraContainer(self, {
		point = point,
		centred = centred,
		size = db.AuraSize,
		spacing = db.AuraSpacing,
		perRow = perRow,
		anchorPoint = "BOTTOMLEFT",
		growthH = "Right",
		growthV = "Up",
		dispelBorder = true,
		shadow = true,
		slots = { { key = "npbuffs", filter = filter, max = perRow, candidateFilters = candidates } },
	})
	-- KKUI_Buffs is the name the test mode looks for, so Test Plates show the row.
	self.KKUI_Buffs = container
	if container then
		K.TrackAuraContainer(self, container)
	end
end

-- One large crowd control icon, from any caster, so a sheep, stun or fear is
-- seen at a glance. Beside the bar it sits off the left end, clear of the slot
-- the elite or rare icon uses. Above the name it is centred where the debuff
-- row starts, and the rows above it move up (CCIconReserve).
local function BuildCrowdControl(self)
	local db = C.Nameplate
	local mode = CCIconMode(db)
	if not mode then
		return
	end
	local size = db.CrowdControlSize
	local point
	if mode == "Beside" then
		local gap = db.AuraSpacing + (db.ShowClassification and db.NameSize + 7 or 0)
		point = { "BOTTOMRIGHT", self.Health, "LEFT", -gap, -floor(size / 2) }
	else
		-- The container sizes itself to its icon, so a centre anchor centres it.
		point = { "BOTTOM", self.Health, "TOP", 0, db.NameSize + 32 }
	end
	local key = "npccicon"
	local container = K.CreateAuraContainer(self, {
		point = point,
		centred = mode == "Above",
		size = size,
		spacing = db.AuraSpacing,
		perRow = 1,
		anchorPoint = mode == "Beside" and "BOTTOMRIGHT" or "BOTTOMLEFT",
		growthH = mode == "Beside" and "Left" or "Right",
		growthV = "Up",
		dispelBorder = true,
		shadow = true,
		slots = { { key = key, filter = "HARMFUL|" .. AuraUtil.AuraFilters.CrowdControl, max = 1, candidateFilters = DebuffGroupFilters(key) } },
	})
	-- KKUI_CrowdControl is the name the plate preview looks for.
	self.KKUI_CrowdControl = container
	if container then
		container.__kkuiCCIcon = true
		debuffContainers[container] = true
		K.TrackAuraContainer(self, container)
	end
end

-- Each aura group makes Blizzard build 10 buttons up front, and a plate has up
-- to four groups, so these rows were nearly all of a new plate's cost (about
-- 60 ms of a 65 ms build, measured with /kkdebug plates). A real plate builds
-- them the first time it shows a unit that is not name-only, so a town full of
-- friendly names never pays for rows it would hide. Preview plates build them
-- at once.
function EnsureAuraRows(self)
	if self.__nameOnly then
		return
	end
	self.__aurasPending = nil
	BuildDebuffs(self)
	BuildEnemyBuffs(self)
	BuildCrowdControl(self)
	-- The tracker only repoints containers on a unit change, so point these at
	-- the unit the plate already shows.
	local tracked = self.KKUIAuras
	if tracked and tracked.ForceUpdate then
		tracked:ForceUpdate()
	end
end

-- Private auras. Boss and encounter auras Blizzard only reveals to the affected
-- player. The oUF element hands the anchor frames to the client, which draws and
-- times them, so this only sizes and positions the row. Sits above the debuffs
-- (or the health bar when debuffs are off) and grows right from a centred row.
local function BuildPrivateAuras(self)
	if not C.Nameplate.PrivateAuras then
		return
	end
	if not (C_UnitAuras and C_UnitAuras.AddPrivateAuraAnchor) then
		return
	end
	local db = C.Nameplate
	local size = db.PrivateAuraSize or db.AuraSize
	local num = 3

	local base = db.NameSize + 32 + CCIconReserve(db) + DebuffRowsHeight(db)
	-- The buff row may not be built yet (see EnsureAuraRows), so ask whether
	-- this class gets one rather than whether it exists.
	local kind = db.EnemyBuffs and REMOVABLE_BUFFS[K.Class]
	if kind and EnemyBuffFilters(kind) then
		base = base + db.AuraSize + db.AuraSpacing
	end

	local frame = CreateFrame("Frame", nil, self)
	frame:SetSize(num * size + (num - 1) * db.AuraSpacing, size)
	frame:SetPoint("BOTTOM", self.Health, "TOP", 0, base)
	frame.size = size
	frame.num = num
	frame.spacing = db.AuraSpacing
	frame.growthX = "RIGHT"
	frame.growthY = "UP"
	frame.initialAnchor = "BOTTOMLEFT"
	frame.maxCols = num
	frame.showDispelIcon = true
	self.PrivateAuras = frame
end

-- Target highlight overlay, classification, and quest markers. Their visibility
-- is driven from PostUpdateHealth, here we only create them.
local function BuildIndicators(self)
	local db = C.Nameplate

	if db.ShowClassification then
		local icon = self.Health:CreateTexture(nil, "OVERLAY")
		icon:SetSize(db.NameSize + 6, db.NameSize + 6)
		-- Off the left end of the bar, mirroring the quest marker on the right.
		-- The name is centred on a strip wider than its text, so hanging the icon
		-- off the name left it floating well away from short names.
		icon:SetPoint("RIGHT", self.Health, "LEFT", -1, 0)
		icon:Hide()
		self.Classification = icon
	end

	if db.ShowQuestIcon then
		-- The same plain quest "!" the bags put on quest items, so a quest reads
		-- the same everywhere. It sits just past the right end of the bar, centred
		-- on it, where the eye already is. The name is centred on a strip wider
		-- than its text, so hanging the marker off the name left a loose gap.
		-- Its own holder keeps it above the bar and visible on name-only plates,
		-- where the bar itself is hidden.
		local holder = CreateFrame("Frame", nil, self)
		holder:SetFrameLevel(self.Health:GetFrameLevel() + 3)
		holder:SetSize(1, 1)
		holder:SetPoint("LEFT", self.Health, "RIGHT", 0, 0)
		self.QuestHolder = holder

		local quest = holder:CreateTexture(nil, "OVERLAY")
		quest:SetSize(db.NameSize + 8, db.NameSize + 8)
		quest:SetPoint("LEFT", self.Health, "RIGHT", 1, QUEST_RAISE)
		quest:SetAtlas("QuestNormal")
		quest:Hide()
		self.QuestIcon = quest

		-- Objective count beside the marker. The atlas carries side padding, so
		-- the text tucks in toward the "!".
		local count = holder:CreateFontString(nil, "OVERLAY")
		K.SetFont(count, db.NameSize, K.FontOutlineStyle())
		count:SetPoint("LEFT", quest, "RIGHT", -4, QUEST_COUNT_Y)
		self.QuestCount = count
	end

	-- Class or role icon just left of the name, on name-only player plates.
	-- The same height as the name text, so it adds no height to the plate.
	if db.FriendlyNameOnly and db.FriendlyClassIcon then
		local icon = self:CreateTexture(nil, "OVERLAY")
		icon:SetSize(db.NameSize + 2, db.NameSize + 2)
		icon:SetPoint("RIGHT", self.Name, "LEFT", -3, 0)
		icon:Hide()
		self.ClassIcon = icon
	end

	-- Soft shade behind the name in name-only mode, so the bare name still reads
	-- over the world. Our own dark wash rather than the Rewards-Shadow atlas, which
	-- carried its own tint and a fixed size that did not track the name length.
	if db.FriendlyNameOnly then
		local shade = K.CreateTextShade(self, "BACKGROUND", -1)
		shade:SetRegion(self.Name, 12, 3)
		shade:SetColor(0, 0, 0, K.GradientAlpha.wash)
		self.NameShadow = shade
	end
end

-- ---------------------------------------------------------------------------
-- Shared style
-- ---------------------------------------------------------------------------

-- The soft target icon (Core.lua hands it to the plate on each spawn) shares the
-- spot above the name with the raid marker. With a marker up it moves beside
-- the marker, otherwise it takes the spot itself. The icon is Blizzard's and
-- moves between plates, so the spot is kept per icon with the plate it was set
-- for, and only rewritten when either changes. That state lives in this weak
-- table rather than on Blizzard's frame, along with the Blizzard plate frame the
-- icon came with, so Core.lua can hand the stock anchor back on removal.
Module.SoftIconState = setmetatable({}, { __mode = "k" })

function Module.AnchorSoftIcon(self)
	local icon = self.KKUI_SoftIcon
	if not icon or icon:IsForbidden() then
		return
	end
	local raid = self.RaidTargetIndicator
	local beside = raid and raid:IsShown() or false
	local state = Module.SoftIconState[icon]
	if not state then
		state = {}
		Module.SoftIconState[icon] = state
	end
	if state.plate == self and state.beside == beside then
		return
	end
	state.plate, state.beside = self, beside
	icon:ClearAllPoints()
	if beside then
		icon:SetPoint("RIGHT", raid, "LEFT", -2, 0)
	else
		icon:SetPoint("BOTTOM", self.Name, "TOP", 0, 2)
	end
end

local function OnRaidMarkerUpdate(element)
	Module.AnchorSoftIcon(element:GetParent())
end

-- Preview plates reuse the same builders through this style, nothing else.
function Module.Style(self, unit)
	-- Do not size `self`: oUF anchors it to the whole nameplate. The health bar
	-- carries the visible size, and everything else hangs off it.
	-- The profiler (Profile.lua) times each builder while it runs.
	local run = Module.ProfileRun
	if run then
		run("style: health", BuildHealth, self)
		run("style: name", BuildName, self)
		run("style: castbar", BuildCastbar, self)
		run("style: private auras", BuildPrivateAuras, self)
		run("style: indicators", BuildIndicators, self)
		if Module.BuildExtras then
			run("style: extras", Module.BuildExtras, self)
		end
	else
		BuildHealth(self)
		BuildName(self)
		BuildCastbar(self)
		BuildPrivateAuras(self)
		BuildIndicators(self)
		-- Power bar and minion badge, see Extras.lua.
		if Module.BuildExtras then
			Module.BuildExtras(self)
		end
	end
	-- The debuff and buff rows wait for the first unit that shows them, see
	-- EnsureAuraRows. The empty tracker list keeps the oUF element enabled so
	-- rows built later still follow the plate's unit.
	self.KKUIAuras = self.KKUIAuras or {}
	if self.isNamePlate then
		self.__aurasPending = true
	elseif run then
		run("style: debuffs", BuildDebuffs, self)
		run("style: enemy buffs", BuildEnemyBuffs, self)
		run("style: crowd control", BuildCrowdControl, self)
	else
		BuildDebuffs(self)
		BuildEnemyBuffs(self)
		BuildCrowdControl(self)
	end

	-- Raid target marker above the name. On the plate, not the health bar, so it
	-- still shows on name-only plates, which hide the health bar.
	local raid = self:CreateTexture(nil, "OVERLAY")
	raid:SetSize(20, 20)
	raid:SetPoint("BOTTOM", self.Name, "TOP", 0, 2)
	raid.PostUpdate = OnRaidMarkerUpdate
	self.RaidTargetIndicator = raid

	-- Unitless events, fired on every plate by oUF, keep the target accent and
	-- the quest marker current without waiting on a health tick.
	self:RegisterEvent("PLAYER_TARGET_CHANGED", OnTargetChanged, true)
	self:RegisterEvent("UPDATE_MOUSEOVER_UNIT", OnMouseover, true)
	self:RegisterEvent("UNIT_FACTION", OnFactionChanged)
	self.__repaintOnTarget = C.Nameplate.ThreatHealthColor or nil
	if self.__repaintOnTarget or (self.Castbar and self.Castbar.TargetText) then
		self:RegisterEvent("UNIT_TARGET", OnUnitTarget)
	end
	if C.Nameplate.ThreatColor or C.Nameplate.ThreatHealthColor then
		self:RegisterEvent("UNIT_THREAT_LIST_UPDATE", OnThreatChanged)
	end
	if self.QuestIcon then
		EnsureQuestWatcher()
	end
	if self.ClassIcon then
		self:RegisterEvent("GROUP_ROSTER_UPDATE", OnRosterChanged, true)
		self:RegisterEvent("PLAYER_ROLES_ASSIGNED", OnRosterChanged, true)
	end
end
