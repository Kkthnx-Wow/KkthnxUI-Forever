--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/Questie.lua
	Purpose:
		A thin bridge to the Questie addon. Questie draws its own objective
		icon on every nameplate and on Blizzard's target frame, where ours has
		a quest marker already or replaces the frame. So our markers get the
		icon it would have drawn (loot, slay, talk and so on), read through
		its public API.

		While our nameplate marker uses its icons, its own plate icons are
		switched off through its nameplate option, and back on when ours
		stops, so the player never ends up with neither. Nothing here runs
		unless Questie is loaded.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local _G = _G
local IsInInstance = IsInInstance
local UnitGUID = UnitGUID
local strsplit = strsplit
local tinsert = table.insert
local ipairs = ipairs
local CreateFrame = CreateFrame

local IsSecret = K.IsSecret

local Bridge = {}
K.Questie = Bridge

local ready = false
local listeners = {}

-- The public API table, once Questie says its data is valid.
local function API()
	local questie = _G.Questie
	local api = questie and questie.API
	if api and api.isReady then
		return api
	end
end

-- The icon Questie would show for this unit, or nil. Instances are skipped, as
-- in Questie itself, since unit identity can be hidden from addons there.
function Bridge.UnitIcon(unit)
	if not ready or not unit then
		return nil
	end
	local api = API()
	if not (api and api.GetQuestObjectiveIconForUnit) then
		return nil
	end
	if IsInInstance() then
		return nil
	end
	local guid = UnitGUID(unit)
	if IsSecret(guid) or not guid then
		return nil
	end
	-- Only creatures carry objectives. This keeps the lookup off friendly
	-- players.
	local kind = strsplit("-", guid)
	if kind ~= "Creature" and kind ~= "Vehicle" then
		return nil
	end
	return api.GetQuestObjectiveIconForUnit(guid)
end

-- Called with no arguments after Questie's quest data moves. Its updates come
-- in bursts (one per objective), so listeners run once after the burst.
function Bridge.OnUpdate(callback)
	tinsert(listeners, callback)
end

local function Notify()
	for _, callback in ipairs(listeners) do
		K.SafeCall(callback)
	end
end

local function QueueNotify()
	K.Coalesce("Questie.Notify", 0.2, Notify)
end

-- True only when our plates and our marker are both on. Otherwise Questie's own
-- plate icons are the only ones there are.
function Bridge.OwnsNameplateIcons()
	local db = C.Nameplate
	return db and db.Enable and db.ShowQuestIcon and db.QuestieIcons and true or false
end

-- KkthnxUIDB remembers that we switched Questie's plate icons off, so a player
-- who turned them off by hand keeps them off.
local function SyncNameplateOption()
	local questie = _G.Questie
	local profile = questie and questie.db and questie.db.profile
	if not profile then
		return
	end

	if Bridge.OwnsNameplateIcons() then
		if profile.nameplateEnabled then
			profile.nameplateEnabled = false
			KkthnxUIDB.questieNameplatesOff = true
			-- Plates already on screen keep the icons drawn before this point.
			local loader = _G.QuestieLoader
			local plates = loader and loader.ImportModule and loader:ImportModule("QuestieNameplate")
			if plates and plates.HideCurrentFrames then
				plates:HideCurrentFrames()
			end
			K.Print(L["Questie nameplate icons are now shown on KkthnxUI nameplates. Turn off Questie Icons in the KkthnxUI nameplate options to get them back."])
		end
	elseif KkthnxUIDB.questieNameplatesOff then
		KkthnxUIDB.questieNameplatesOff = nil
		profile.nameplateEnabled = true
	end
end

local function OnReady()
	ready = true
	SyncNameplateOption()

	local api = API()
	if api and api.RegisterForQuestUpdates then
		api.RegisterForQuestUpdates(QueueNotify)
	end
	K.CancelCoalesce("Questie.Notify")
	Notify()
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_LOGIN")
	local questie = _G.Questie
	local api = questie and questie.API
	if api and api.RegisterOnReady then
		api.RegisterOnReady(OnReady)
	end
end)
