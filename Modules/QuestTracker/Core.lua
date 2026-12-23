--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QuestTracker/Core.lua
	Purpose:
		Our own tracker for the quests you track, in place of the quest part of
		Blizzard's. It stands aside while Questie's tracker is in use, or Blizzard's
		with the Gamepad UI, which steers that tracker's buttons.

		Taint rules:
		- Blizzard's tracker is never hidden, moved, hooked or written to, because it
		  also tracks new quests and shows scenarios, event widgets and recipes. Only
		  its quest sections, header, background and the quest timer box are made
		  invisible, with SetAlpha and EnableMouse. The "click to complete" box stays
		  in sight with SetIgnoreParentAlpha.
		- Everything secure is in Items.lua and Click.lua, hangs from the mover, and
		  is touched only out of combat.
		- Our frames are children of UIParent, never of one of Blizzard's.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("QuestTracker")

-- Builds secure buttons, so a reload in the middle of a fight waits for its end.
Module.enableAfterCombat = true

local _G = _G
local ipairs, pairs = ipairs, pairs
local max = math.max
local select = select
local setmetatable = setmetatable
local InCombatLockdown = InCombatLockdown
local IsInInstance = IsInInstance
local C_Timer = C_Timer

-- Blizzard sends several events for one change, so they become one pass.
local EVENT_DELAY = 0.1
-- Blizzard builds its blocks in the frames after an event.
local HIDE_DELAY = 0.3
-- How near our top, or the part above it, a part of Blizzard's has to start to
-- push the list down.
local KEPT_REACH = 60
-- Seconds between distance reads while the list shows them or is sorted by them.
local DISTANCE_INTERVAL = 2
-- A scenario slides in and folds without an event.
local ROOM_INTERVAL = 0.5

-- The parts of Blizzard's tracker that show what ours does.
Module.HIDDEN_SECTIONS = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker" }
-- The parts that stay in sight, in the order they stand under each other. The
-- timer box keeps its place while we hide it.
local KEPT_PARTS = { "QuestTimerFrame", "ScenarioObjectiveTracker", "UIWidgetObjectiveTracker" }
-- The parts Blizzard draws below its quests. They start where its unseen quests
-- end, which can be higher than the end of ours.
local LATER_PARTS = {
	"AdventureObjectiveTracker",
	"AchievementObjectiveTracker",
	"MonthlyActivitiesObjectiveTracker",
	"InitiativeTasksObjectiveTracker",
	"ProfessionsRecipeTracker",
	"BonusObjectiveTracker",
	"WorldQuestObjectiveTracker",
}

local timerTicker, distanceTicker, roomTicker

-- Blizzard's quest sections

-- Frames whose mouse is off because of us, with the pass that last met them.
-- Blizzard pools its item and icon buttons across sections, so one can turn up in a
-- bonus objective later, where it needs its mouse back.
local muted = setmetatable({}, { __mode = "k" })
local pass = 0
-- The "click to complete" boxes met so far, which Blizzard reuses
local boxes = setmetatable({}, { __mode = "k" })

local Quiet, CheckRoom

local function QuietChildren(mute, ...)
	for index = 1, select("#", ...) do
		Quiet((select(index, ...)), mute)
	end
end

-- Invisible buttons still take clicks, and Blizzard makes new ones as quests come
-- and go. The "click to complete" box has no place in our list, so it stays in
-- sight above it and keeps its mouse.
function Quiet(frame, mute)
	if frame:IsForbidden() then
		return
	end
	if frame.popUpType then
		frame:SetIgnoreParentAlpha(true)
		boxes[frame] = true
		return
	end
	if mute then
		if frame:IsMouseEnabled() then
			frame:EnableMouse(false)
			muted[frame] = pass
		elseif muted[frame] then
			muted[frame] = pass
		end
	end
	QuietChildren(mute, frame:GetChildren())
end

local function SetVisible(frame, visible)
	local alpha = visible and 1 or 0
	if frame:GetAlpha() ~= alpha then
		frame:SetAlpha(alpha)
	end
end

local function HideBlizzard()
	local tracker = _G.ObjectiveTrackerFrame
	if not tracker then
		return
	end
	-- Mouse changes are refused in combat if the client protects the tracker.
	local mute = not InCombatLockdown()
	if not mute then
		K.DeferCombat("QuestTracker.HideBlizzard", HideBlizzard)
	end
	pass = pass + 1
	for _, name in ipairs(Module.HIDDEN_SECTIONS) do
		local section = _G[name]
		if section then
			SetVisible(section, false)
			Quiet(section, mute)
		end
	end
	if tracker.Header then
		SetVisible(tracker.Header, false)
		Quiet(tracker.Header, mute)
	end
	-- The background reaches down behind the quests. Edit Mode gives it its opacity
	-- back when that setting changes.
	if tracker.NineSlice then
		SetVisible(tracker.NineSlice, false)
	end
	-- Our rows carry the time left. A timed quest without a row has only the
	-- game's box to show it.
	local timers = _G.QuestTimerFrame
	if timers then
		local needed = Module:HasLooseTimer()
		SetVisible(timers, needed)
		if not needed then
			Quiet(timers, mute)
		end
	end
	if mute then
		for frame, met in pairs(muted) do
			if met ~= pass then
				muted[frame] = nil
				frame:EnableMouse(true)
			end
		end
	end
	-- A box may have come up in the quest section.
	CheckRoom()
end

-- Refresh

local function TickTimers()
	Module:TickTimers()
end

-- In our scale, or nil when the place is not known.
local function Area(part, scale)
	local x, y, width, height = part:GetRect()
	if K.IsSecret(x) or K.IsSecret(y) or K.IsSecret(width) or K.IsSecret(height) or not x then
		return nil
	end
	local ratio = part:GetEffectiveScale() / scale
	return x * ratio, y * ratio, width * ratio, height * ratio
end

-- How far down our list has to begin, 0 with nothing in the way. Blizzard's tracker
-- starts where ours does, and what stays of it is drawn there first: a scenario, an
-- event's widgets, the timer box, a "click to complete" box. Only reads.
function Module:RoomForBlizzard(frame, looseTimer)
	local left, right, top = frame:GetLeft(), frame:GetRight(), frame:GetTop()
	if not (left and right and top) then
		return 0
	end
	local scale = frame:GetEffectiveScale()
	local room, reach = 0, 0
	-- How far down a part ends, or nil for one that starts well below the last.
	local function Below(part)
		local x, y, width, height = Area(part, scale)
		if x and height > 1 and x < right and x + width > left and y < top and y + height > top - reach - KEPT_REACH then
			return top - y
		end
	end
	for _, name in ipairs(KEPT_PARTS) do
		local part = _G[name]
		local below = part and part:IsVisible() and Below(part)
		if below then
			reach = max(reach, below)
			if looseTimer or name ~= "QuestTimerFrame" then
				room = reach
			end
		end
	end
	-- The boxes are the first thing in the quest section, under its unseen title,
	-- so it is the section that has to be near.
	local near
	for box in pairs(boxes) do
		if box:IsVisible() then
			if near == nil then
				local section = _G.QuestObjectiveTracker
				near = section and Below(section) and true or false
			end
			local x, y, width = Area(box, scale)
			if near and x and x < right and x + width > left then
				room = max(room, top - y)
			end
		end
	end
	return room
end

-- How far down the first of the parts below Blizzard's quests starts, or nil with
-- none under our top. Our list ends above it. Only reads.
function Module:RoomEnd(frame)
	local left, right, top = frame:GetLeft(), frame:GetRight(), frame:GetTop()
	if not (left and right and top) then
		return nil
	end
	local scale = frame:GetEffectiveScale()
	local first
	for _, name in ipairs(LATER_PARTS) do
		local part = _G[name]
		if part and part:IsVisible() then
			local x, y, width, height = Area(part, scale)
			local down = x and height > 1 and x < right and x + width > left and top - y - height
			if down and down > 0 and (not first or down < first) then
				first = down
			end
		end
	end
	return first
end

function CheckRoom()
	if not Module:IsHeld() and Module:RoomChanged() then
		Module:Refresh()
	end
end

local function PartInSight()
	for _, name in ipairs(KEPT_PARTS) do
		local part = name ~= "QuestTimerFrame" and _G[name]
		if part and part:IsVisible() then
			return true
		end
	end
	for _, name in ipairs(LATER_PARTS) do
		local part = _G[name]
		if part and part:IsVisible() then
			return true
		end
	end
	for box in pairs(boxes) do
		if box:IsVisible() then
			return true
		end
	end
	return false
end

local function UpdateTickers(quests)
	local watch = #quests > 0 and PartInSight()
	if watch and not roomTicker then
		roomTicker = C_Timer.NewTicker(ROOM_INTERVAL, CheckRoom)
	elseif not watch and roomTicker then
		roomTicker:Cancel()
		roomTicker = nil
	end

	local timed = false
	for index = 1, #quests do
		timed = timed or quests[index].ends ~= nil
	end
	if timed and not timerTicker then
		timerTicker = C_Timer.NewTicker(1, TickTimers)
	elseif not timed and timerTicker then
		timerTicker:Cancel()
		timerTicker = nil
	end

	local byDistance = C.QuestTracker.SortBy == "DISTANCE" and #quests > 1 or C.QuestTracker.ShowDistance and #quests > 0
	if byDistance and not distanceTicker then
		distanceTicker = C_Timer.NewTicker(DISTANCE_INTERVAL, Module.RefreshOrder)
	elseif not byDistance and distanceTicker then
		distanceTicker:Cancel()
		distanceTicker = nil
	end
end

-- Returns SHOW, FOLD or HIDE.
local function ModeHere()
	local _, kind = IsInInstance()
	if kind == "party" or kind == "raid" then
		return C.QuestTracker.InDungeons
	elseif kind == "pvp" or kind == "arena" then
		return C.QuestTracker.InBattlegrounds
	end
	return "SHOW"
end

function Module:Refresh()
	local quests, byID = self:CollectQuests()
	local mode = ModeHere()
	self:SetAutoFold(mode == "FOLD")
	-- A held list keeps its rows, so it goes when the fight ends.
	local held = self:IsHeld()
	self.hiddenHere = mode == "HIDE" and not held
	if self.hiddenHere then
		quests = {}
	end
	if held then
		self:RenderHeld(byID, #quests)
	else
		self:Render(self:BuildGroups(quests), #quests)
	end
	UpdateTickers(quests)
end

function Module.RefreshNow()
	Module:Refresh()
end

local function QueueHide()
	K.Coalesce("QuestTracker.HideBlizzard", HIDE_DELAY, HideBlizzard)
end

local function QueueRoom()
	K.Coalesce("QuestTracker.Room", HIDE_DELAY, CheckRoom)
end

local function QueueSettings()
	K.Coalesce("QuestTracker.Settings", HIDE_DELAY, Module.ApplyNow)
end

-- Walking changes the order and the distances, so only those are drawn.
function Module.RefreshOrder()
	if C.QuestTracker.SortBy == "DISTANCE" and not Module:IsHeld() and Module:OrderChanged() then
		Module:Refresh()
	else
		Module:TickDistances()
	end
end

local function Queue()
	K.Coalesce("QuestTracker.Refresh", EVENT_DELAY, Module.RefreshNow)
	QueueHide()
end

-- Settings

-- Called by the options. The mover carries secure buttons, so its size waits
-- for the end of a fight.
function Module:ApplySettings()
	if not self.frame then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("QuestTracker.Apply", Module.ApplyNow)
		return
	end
	self:ApplyDisplay()
	self:Refresh()
	QueueHide()
end

function Module.ApplyNow()
	Module:ApplySettings()
end

-- Whether a tracker is in use that ours stands aside for.
local function OtherTracker()
	local questie = _G.Questie
	local profile = questie and questie.db and questie.db.profile
	return (profile and profile.trackerEnabled) or K.IsGamepadUI()
end

function Module:PLAYER_REGEN_DISABLED()
	-- The last moment the click button may be hidden.
	self:DropHover()
	self:HoldScroll()
end

function Module:BAG_UPDATE_COOLDOWN()
	self:UpdateItems()
end

-- Fires for every bite of food and every arrow. What an objective counts in the
-- bags arrives with the quest log's own event.
function Module:BAG_UPDATE_DELAYED()
	self:UpdateItems()
	if self:ItemsChanged() then
		Queue()
	end
end

function Module:PLAYER_MONEY()
	if self:WantsMoney() then
		Queue()
	end
end

function Module:PLAYER_TARGET_CHANGED()
	self:UpdateRangeWatch()
end

function Module:OnEnable()
	if not C.QuestTracker.Enable or OtherTracker() then
		return
	end

	self:BuildDisplay()
	self:BuildItems()
	self:BuildClick()
	self:ApplyDisplay()

	for _, event in ipairs({
		"PLAYER_ENTERING_WORLD",
		-- What could not move or appear in a fight comes right after it.
		"PLAYER_REGEN_ENABLED",
		"QUEST_LOG_UPDATE",
		"QUEST_WATCH_LIST_CHANGED",
		"QUEST_ACCEPTED",
		"QUEST_REMOVED",
		"QUEST_TURNED_IN",
		"SUPER_TRACKING_CHANGED",
		"PLAYER_LEVEL_UP",
		"SCENARIO_UPDATE",
		"SCENARIO_CRITERIA_UPDATE",
		"ZONE_CHANGED",
		"ZONE_CHANGED_INDOORS",
		"ZONE_CHANGED_NEW_AREA",
	}) do
		self:RegisterEvent(event, Queue)
	end
	-- Blizzard's list draws itself again on these, and ours has no news in them.
	for _, event in ipairs({ "QUEST_AUTOCOMPLETE", "QUEST_POI_UPDATE", "SUPER_TRACKING_PATH_UPDATED" }) do
		self:RegisterEvent(event, QueueHide)
	end
	self:RegisterEvent("UPDATE_UI_WIDGET", QueueRoom)
	self:RegisterEvent("UPDATE_ALL_UI_WIDGETS", QueueRoom)
	-- The highest the list may be follows the screen.
	self:RegisterEvent("UI_SCALE_CHANGED", QueueSettings)
	self:RegisterEvent("DISPLAY_SIZE_CHANGED", QueueSettings)
	self:RegisterEvent("PLAYER_REGEN_DISABLED")
	self:RegisterEvent("BAG_UPDATE_COOLDOWN")
	self:RegisterEvent("BAG_UPDATE_DELAYED")
	self:RegisterEvent("PLAYER_MONEY")
	self:RegisterEvent("PLAYER_TARGET_CHANGED")

	-- In a new place the item buttons may have to change sides.
	self.mover.OnMoved = Queue

	K.OnAddOnLoaded("Blizzard_ObjectiveTracker", HideBlizzard)
	Queue()
end
