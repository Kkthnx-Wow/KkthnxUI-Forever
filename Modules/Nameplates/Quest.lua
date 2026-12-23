--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/Quest.lua
	Purpose:
		The quest marker on a nameplate: reads the unit's objectives from its
		tooltip, picks an icon for the kind of objective, and refreshes the plates
		when quest progress moves. The answers are kept per unit, because the marker
		is checked on every health event.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Nameplates")

local oUF = K.oUF
local CreateFrame = CreateFrame
local UnitName = UnitName
local UnitCanAttack = UnitCanAttack
local C_TooltipInfo = C_TooltipInfo
local UnitGUID = UnitGUID
local UnitIsPlayer = UnitIsPlayer
local C_Texture = C_Texture
local strlower = string.lower
local next = next
local tonumber = tonumber
local wipe = wipe
local strmatch = string.match
local gsub = string.gsub
local ipairs = ipairs
local type = type
local C_QuestLog = C_QuestLog
local IsInInstance = IsInInstance
local IsSecret = K.IsSecret

-- Defined in Core.lua.
local PlateIs = Module.PlateIs

-- The completed count of an incomplete objective ("3/7", "40%"), or what remains
-- ("4", "60%"), as the option asks.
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

-- Returns progress, fromParty and text for the unit's first incomplete
-- objective. progress is "" for an icon alone and nil for no quest, fromParty
-- marks a group member's objective, and text is the objective line when it could
-- be read. The tooltip is unreliable in instances, so there only the quest
-- relation is asked and the icon has no text.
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

	-- Objectives are on creatures. Building a tooltip is the slow part, and a city
	-- full of players would pay for one each, again after every quest update.
	if UnitIsPlayer(unit) then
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
			-- A "<name>'s quest" divider. Everything after it belongs to that player.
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

-- The quest mark and the helper's icons sit low in their square, about 1.5
-- screen pixels below the bar's middle at the default scale. The marker is
-- lifted, and its count is moved back down by part of that to stay level with
-- the bar.
local QUEST_RAISE = 2
local QUEST_COUNT_Y = -1

-- Objective type icons, the game's own interaction cursors. The quest log gives
-- each objective a type and the tooltip gives the unit's objective as text, so
-- the two are matched on the text without its count. The log writes "0/3 Scarlet
-- Zealot slain", the tooltip can put the count after a colon. Types with no icon
-- here (log, event and the rest) keep the plain marker.
local TYPE_ATLAS = {
	monster = "Crosshair_Attack_48",
	item = "Crosshair_lootall_48",
	object = "Crosshair_interact_48",
	-- Not a log type. A "Speak with" objective is logged as monster, so one on a
	-- unit you cannot attack is shown as talk.
	talk = "Crosshair_Speak_48",
}
-- Every atlas above, so the marker can tell ours from the helper's textures.
local TYPE_ART = {}
for _, atlas in next, TYPE_ATLAS do
	TYPE_ART[atlas] = true
end
-- These cursors fill their square and sit centered in it, unlike the quest mark.
-- They get the bar's height plus this pad, and no lift.
local TYPE_ART_PAD = 2
local TYPE_ART_GAP = 3

-- Next to a name the cursor art is sized from the name font, not the hidden
-- bar. A font string's middle sits below its letters' middle, because it holds
-- room for descenders, so the art is lifted to the letters.
local TYPE_ART_NAME_RAISE = 1

-- The marker follows the bar's end, or the name on a name-only plate, lifted by
-- whatever its current art needs.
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
		-- The cursor art has no padding and would touch the bar's border. A name has
		-- no border and needs no gap.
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
		-- bar. The cursor art is centered, so the count is centered on it, nudged
		-- down because a font string's middle sits below its digits.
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

-- UpdateQuest runs on every health event of every plate, and QuestProgress
-- builds the unit's tooltip. The answer is kept per GUID until a quest event
-- bumps the epoch, which also covers a unit that was off screen. Units whose
-- GUID is secret are never cached.
local questCache = {}
local questCacheSize = 0
local questEpoch = 0
local MAX_QUEST_CACHE = 300

local function BumpQuestEpoch()
	questEpoch = questEpoch + 1
	-- Objectives were added, finished or dropped, so their types are re-read.
	objectiveTypesStale = true
end

-- Quest events come in bursts. One shared watcher waits for the burst to settle,
-- then drops the cached answers and refreshes the plates once. Dropping them on
-- each event would have every health update in between read a tooltip.
local questWatcher
local RefreshQuestPlates
local QUEST_REFRESH_DELAY = 0.3

local function QuestBurstSettled()
	BumpQuestEpoch()
	RefreshQuestPlates()
end

local function QueueQuestRefresh()
	K.Coalesce("Nameplates.QuestRefresh", QUEST_REFRESH_DELAY, QuestBurstSettled)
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
	questWatcher:SetScript("OnEvent", function(_, event, unit)
		if event == "PLAYER_ENTERING_WORLD" then
			BumpQuestEpoch()
		elseif event == "QUEST_LOG_UPDATE" or unit == "player" or C.Nameplate.QuestShowParty then
			-- Without party marks another player's progress changes no plate.
			QueueQuestRefresh()
		end
	end)
end

-- The helper's objective data can settle after the game's quest events, so its own
-- update callback refreshes the plates too.
Questie.OnUpdate(function()
	if questWatcher then
		QueueQuestRefresh()
	end
end)

function Module.ForgetQuestUnit(unit)
	local guid = UnitGUID(unit)
	local entry = not IsSecret(guid) and guid and questCache[guid]
	if entry then
		entry.epoch = nil
	end
end

local function CachedQuestProgress(unit)
	local guid = UnitGUID(unit)
	if IsSecret(guid) or not guid then
		return QuestProgress(unit)
	end

	local entry = questCache[guid]
	if entry and entry.epoch == questEpoch then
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

local function UpdateQuest(self)
	local icon = self.QuestIcon
	if not icon then
		return
	end
	local unit = self.unit
	local progress, fromParty, texture
	if unit then
		progress, fromParty, texture = CachedQuestProgress(unit)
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

	-- Gray a party member's quest, full color for your own. The count follows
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

local function RefreshQuestPlatesNow()
	for _, frame in next, oUF.objects do
		if frame.isNamePlate and frame.QuestIcon and frame.unit and frame:IsVisible() then
			UpdateQuest(frame)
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

-- For Style.lua, which keeps them as locals.
Module.AnchorQuest = AnchorQuest
Module.EnsureQuestWatcher = EnsureQuestWatcher
Module.UpdateQuest = UpdateQuest
