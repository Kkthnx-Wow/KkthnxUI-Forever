--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/TrackerWatch.lua
	Purpose:
		Finds out when the objective tracker first carries our taint, and what
		ran before that. The error "GetAuraDataByIndex(): Auras cannot be
		accessed when secret while tainted" comes out of
		ObjectiveTrackerContainer:Update, which Blizzard runs from a dirty
		callback, so the taint was there before the update.

		Two things are recorded, with reads only:
		  1. Which calls reach the container height and the managed frame containers,
		     with the Lua frames that made them. RemoveManagedFrame and UpdateFrame
		     both end in ObjectiveTrackerFrame:UpdateHeight, so a managed frame shown,
		     hidden or reparented from our code runs those under our taint.
		  2. When each key on the container, its modules and the managers first turns
		     up as written by KkthnxUI, checked at login, loading screens, zone
		     changes and scenario events.

		Turn it on with /kkdebug tracker, reload, reproduce the error, and
		read it with /kkdebug dump tracker.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local Debug = K.Debug

local pairs, pcall, type, tostring = pairs, pcall, type, tostring
local issecurevariable = _G.issecurevariable
local GetTime = GetTime
local format = string.format

local ADDON = "KkthnxUI"

local stream = Debug.Register("tracker", "When the objective tracker first carries our taint")

-- By global name. The managers and the shared widget table are here because the
-- scenario module reads from all of them.
local TARGETS = {
	"ObjectiveTrackerFrame",
	"ObjectiveTrackerManager",
	"ScenarioObjectiveTracker",
	"UIWidgetObjectiveTracker",
	"QuestObjectiveTracker",
	"CampaignQuestObjectiveTracker",
	"BonusObjectiveTracker",
	"WorldQuestObjectiveTracker",
	"RightManagedFrameContainer",
	"BottomManagedFrameContainer",
	"PlayerBottomManagedFrameContainer",
	"UIWidgetManager",
}

-- Managed frame container methods that end in the tracker's UpdateHeight.
local CONTAINER_METHODS = { "AddManagedFrame", "RemoveManagedFrame", "UpdateFrame" }
local CONTAINERS = { "RightManagedFrameContainer", "BottomManagedFrameContainer", "PlayerBottomManagedFrameContainer" }

-- Keys already reported, so a key is only logged the first time.
local seen = {}
local lastCheck = 0
local hooked = {}

local function Check(label)
	if not stream.enabled then
		return
	end

	-- Scenario events can arrive in bursts.
	local now = GetTime()
	if now - lastCheck < 0.5 and label:find("^EVENT") then
		return
	end
	lastCheck = now

	local found = 0
	for _, name in ipairs(TARGETS) do
		local target = _G[name]
		if type(target) == "table" then
			local record = seen[name]
			if not record then
				record = {}
				seen[name] = record
			end
			for key in pairs(target) do
				if type(key) == "string" and not record[key] then
					local ok, secure, by = pcall(issecurevariable, target, key)
					if ok and secure == false and by == ADDON then
						record[key] = true
						found = found + 1
						stream:Push(format("[%s] %s.%s written by %s", label, name, key, ADDON))
					end
				end
			end
		end
	end
	if found == 0 and label:find("^milestone") then
		stream:Push(format("[%s] no key on the watched tables is written by %s", label, ADDON))
	end
end

local function InstallHooks()
	for _, name in ipairs(CONTAINERS) do
		local container = _G[name]
		if container and not hooked[name] then
			hooked[name] = true
			for _, method in ipairs(CONTAINER_METHODS) do
				stream:WatchMethod(container, method, name .. ":" .. method)
			end
		end
	end

	local tracker = _G.ObjectiveTrackerFrame
	if tracker and not hooked.tracker then
		hooked.tracker = true
		stream:WatchMethod(tracker, "UpdateHeight", "ObjectiveTrackerFrame:UpdateHeight")
		stream:WatchMethod(tracker, "MarkDirty", "ObjectiveTrackerFrame:MarkDirty")
		stream:WatchMethod(tracker, "Update", "ObjectiveTrackerFrame:Update")
	end
end

local watcher = CreateFrame("Frame")
for _, event in ipairs({
	"ADDON_LOADED",
	"PLAYER_LOGIN",
	"PLAYER_ENTERING_WORLD",
	"LOADING_SCREEN_DISABLED",
	"ZONE_CHANGED_NEW_AREA",
	"SCENARIO_UPDATE",
	"SCENARIO_CRITERIA_UPDATE",
	"PLAYER_REGEN_DISABLED",
	"PLAYER_REGEN_ENABLED",
}) do
	watcher:RegisterEvent(event)
end

watcher:SetScript("OnEvent", function(_, event, addon)
	-- Nothing is hooked on the tracker until the stream is on, so a normal
	-- session never runs our code inside Blizzard's tracker updates. Switching
	-- it on takes a reload.
	if not stream.enabled then
		return
	end
	InstallHooks()
	if event == "ADDON_LOADED" then
		-- Only the loads that can matter are worth a line.
		if addon == "Blizzard_ObjectiveTracker" or addon == ADDON then
			Check("milestone ADDON_LOADED " .. tostring(addon))
		end
		return
	end
	Check((event:find("^PLAYER_") or event:find("^LOADING") or event:find("^ZONE")) and ("milestone " .. event) or ("EVENT " .. event))
end)

-- A manual pass, for after the problem has happened.
Debug.Command("trackerscan", "Check the objective tracker tables for keys written by this addon", function()
	local was = stream.enabled
	stream.enabled = true
	InstallHooks()
	Check("milestone manual")
	stream.enabled = was
	K.Print(L["Tracker scan done, /kkdebug dump tracker to read it."])
end)
