-- World map options that switch without a reload: travel pins, zone levels and
-- map reveal start, stop and start again without stacking hooks or frames.

local K, C = sandbox:loadCore()
sandbox:setupConfig()
local env = sandbox.env

-- A map with just what the three parts read. mapID is what GetMapID returns.
local mapID = 1429
local map = sandbox.newFrame(sandbox, "Frame", "WorldMapFrame")
local canvas = sandbox.newFrame(sandbox, "Frame", nil, map)
map.GetCanvas = function()
	return canvas
end
map.GetMapID = function()
	return mapID
end
map.GetCanvasScale = function()
	return 1
end
map.OnMapChanged = function() end
map.OnCanvasScaleChanged = function() end
map.EnumeratePinsByTemplate = function()
	return function() end
end
local label = sandbox.newFrame(sandbox, "Frame")
label.Name = sandbox.newFrame(sandbox, "FontString")
label.Description = sandbox.newFrame(sandbox, "FontString")
-- The sandbox's hooksecurefunc only wraps a method the table holds itself.
label.Name.SetText = function(self, text)
	self.__text = text
end
map.BorderFrame = false
map.dataProviders = { [{ Label = label }] = true }

env.Enum = { UIMapType = { Continent = 2, Zone = 3 } }
local MAPS = {
	[1415] = { name = "Eastern Kingdoms", mapType = 2 },
	[1429] = { name = "Elwynn Forest", mapType = 3 },
}
env.C_Map = {
	GetMapInfo = function(id)
		return MAPS[id]
	end,
	GetMapLevels = function()
		return 0, 0
	end,
	GetBestMapForUnit = function()
		return 1429
	end,
	GetPlayerMapPosition = function()
		return {
			GetXY = function()
				return 0.5, 0.5
			end,
		}
	end,
}
env.UnitLevel = function()
	return 5
end
env.LEVEL = "Level"
env.QuestDifficultyColors = { difficult = { r = 1, g = 1, b = 0 } }
env.KkthnxUIDB = env.KkthnxUIDB or {}

-- Blacksmithing and first aid, with holes where there is nothing else.
env.GetProfessions = function()
	return 4, nil, 9
end
env.GetProfessionInfo = function(index)
	if index == 4 then
		return "Blacksmithing", 136241, 10, 75, 1, 0, 164
	end
	return "First Aid", 135966, 10, 75, 1, 0, 129
end
-- The client's art for trainers, and nothing for first aid.
env.C_Texture = {
	GetAtlasInfo = function(atlas)
		if atlas == "UI-QuestPoi-QuestNumber" or atlas == "worldquest-icon-blacksmithing" or atlas:find("^groupfinder%-icon%-class%-") then
			return { width = 29, height = 29 }
		end
	end,
}
env.APPRENTICE, env.JOURNEYMAN, env.EXPERT, env.ARTISAN = "Apprentice", "Journeyman", "Expert", "Artisan"

sandbox:load("Modules/WorldMap/Core.lua")
sandbox:load("Modules/WorldMap/TravelData.lua")
sandbox:load("Modules/WorldMap/ServiceData.lua")
env.GetLibQuestieDB = false
sandbox:load("Modules/WorldMap/QuestieData.lua")
sandbox:load("Modules/WorldMap/ServiceGaps.lua")
sandbox:load("Modules/WorldMap/TravelPins.lua")
sandbox:load("Modules/WorldMap/ZoneLevels.lua")
sandbox:load("Modules/WorldMap/Reveal.lua")

local M = sandbox:module("WorldMap")
-- What OnEnable sets once the map tweaks are on.
M.mapTweaks = true

local function framesUnder(parent, kind)
	local list = {}
	for _, f in ipairs(sandbox.frames) do
		if f.__parent == parent and (not kind or f.__type == kind) then
			list[#list + 1] = f
		end
	end
	return list
end

-- Travel pins

local menus = {}
env.Menu = {
	ModifyMenu = function(tag, fn)
		menus[tag] = fn
	end,
}
M:ApplyTravelPins()
local holders = framesUnder(canvas)
check(#holders == 1, "one pin holder on the canvas")
local holder = holders[1]
local function shownPins()
	local n = 0
	for _, anchor in ipairs(framesUnder(holder)) do
		if anchor:IsShown() then
			n = n + 1
		end
	end
	return n
end
check(M:IsFeatureRunning("TravelPins"), "travel pins start")
check(M:IsHooked(map, "OnMapChanged") and M:IsHooked(map, "OnCanvasScaleChanged"), "map hooks are on")
check(holder and holder:IsShown() and shownPins() > 0, "Elwynn pins are drawn")
local mapChanged = map.OnMapChanged

-- The two quest filters in the map's filter menu gray out with the quest pins.
do
	local entries = {}
	local root = { CreateDivider = function() end, CreateTitle = function() end }
	function root:CreateCheckbox(text)
		local entry = {}
		function entry:SetEnabled(fn)
			self.enabled = fn
		end
		entries[text] = entry
		return entry
	end
	menus.MENU_WORLD_MAP_TRACKING(nil, root)
	local fresh, low = entries["New Quests Only"], entries["Low-Level Quests"]
	check(fresh and low and fresh.enabled() and low.enabled(), "the quest filters are in the menu")
	local was = C.WorldMap.TravelQuests
	C.WorldMap.TravelQuests = false
	check(not fresh.enabled() and not low.enabled(), "and gray out with the quest pins off")
	C.WorldMap.TravelQuests = was
end

-- The campfire shows for its own faction, and its switch hides it.
local function Campfire()
	for _, anchor in ipairs(framesUnder(holder)) do
		for _, pin in ipairs(framesUnder(anchor)) do
			if pin.kind == "camp" and pin:IsShown() then
				return pin
			end
		end
	end
end
local faction = K.Faction
K.Faction = "Horde"
M.RefreshTravelPins()
check(not Campfire(), "the Horde does not see Elwynn's campfire")
K.Faction = "Alliance"
M.RefreshTravelPins()
local fire = Campfire()
check(fire and fire.info.name == "Sam Sarsaparilla", "the Alliance sees Elwynn's campfire")
check(fire and math.abs(fire.info.x - 0.449) < 0.005 and math.abs(fire.info.y - 0.632) < 0.005, "on the spot of the fire")
check(fire and type(fire.info.detail) == "string", "with what to do there")
C.WorldMap.TravelCamp = false
M.RefreshTravelPins()
check(not Campfire(), "its switch hides it")
C.WorldMap.TravelCamp = true
K.Faction = faction
M.RefreshTravelPins()

-- Trainers: your class, your professions, your faction.
local function Trainers()
	local byName, count = {}, 0
	for _, anchor in ipairs(framesUnder(holder)) do
		for _, pin in ipairs(framesUnder(anchor)) do
			if pin.kind == "trainer" and pin:IsShown() then
				count = count + 1
				for _, one in ipairs(pin.info.trainers or { pin.info }) do
					byName[one.name] = { label = one.label, ranks = one.ranks or pin.info.detail, pin = pin, shared = pin.info.trainers ~= nil }
				end
			end
		end
	end
	return byName, count
end
local services = M.ServiceData[1429]
local saved = {}
for i = #services, 1, -1 do
	if services[i][3] == "trainer" then
		table.insert(saved, 1, table.remove(services, i))
	end
end
check(#saved > 0, "Elwynn has trainers in the data")
local class = K.Class
local function Add(...)
	services[#services + 1] = { ... }
end
Add(0.10, 0.10, "trainer", 1, "A", "Mine", class)
Add(0.20, 0.10, "trainer", 2, "A", "Pets", class, "pet")
Add(0.30, 0.10, "trainer", 3, "A", "Other Class", class == "MAGE" and "DRUID" or "MAGE")
Add(0.40, 0.10, "trainer", 4, "H", "Other Side", class)
Add(0.50, 0.10, "trainer", 5, "N", "Smith", 164, 1, 3)
Add(0.60, 0.10, "trainer", 6, "A", "Aid", 129, 4, 4)
Add(0.70, 0.10, "trainer", 7, "A", "Cook", 185, 1, 1)
Add(0.80, 0.10, "trainer", 8, "A", "Specialist", 164)
Add(0.90, 0.10, "trainer", 9, "A", "Smith Beside", 164, 1, 1)
Add(0.92, 0.14, "trainer", 10, "A", "Class Beside", class)

K.Faction = "Alliance"
M.RefreshTravelPins()
local seen, count = Trainers()
check(seen.Mine, "your class trainer shows")
check(seen.Pets and seen.Pets.label == "Pet Trainer", "a pet trainer says so")
check(not seen["Other Class"], "another class's trainer stays away")
check(not seen["Other Side"], "the other faction's trainer stays away")
check(seen.Smith and seen.Smith.label == "Blacksmithing Trainer" and seen.Smith.ranks == "Apprentice - Expert", "a profession you know, with its ranks")
check(seen.Aid and seen.Aid.ranks == "Artisan", "a profession after a hole, with a single rank")
check(not seen.Cook, "a profession you do not know stays away")
check(seen.Specialist and seen.Specialist.ranks == "Special recipes", "a specialist has no rank")
check(seen["Smith Beside"] and seen["Smith Beside"].shared and seen["Smith Beside"].pin == seen["Class Beside"].pin, "trainers together share a pin")
check(count == 6, "six pins in all")
local function Hover(name)
	local pin = seen[name] and seen[name].pin
	return pin and pcall(pin:GetScript("OnEnter"), pin)
end
check(Hover("Smith") and Hover("Smith Beside"), "both tooltips open")
local badged = seen.Smith.pin
check(badged.badge and badged.badge:IsShown(), "a profession pin has the badge")
check(badged.icon == "worldquest-icon-blacksmithing", "with the profession's glyph")
check(seen.Aid.pin.icon == 135966 and not seen.Aid.pin.badge, "without a glyph it takes the profession's own icon")
check(seen.Mine.pin.icon == "groupfinder-icon-class-" .. class:lower(), "a class pin has the class icon")
check(not (seen.Mine.pin.badge and seen.Mine.pin.badge:IsShown()), "a class pin has none")
C.WorldMap.TravelTrainer = false
M.RefreshTravelPins()
check(select(2, Trainers()) == 0, "their switch hides them")
-- The frame that was a badge pin becomes a campfire or the like.
local firstSpot = services[1]
for i = 1, 12 do
	table.insert(services, 1, { i / 20, 0.9, "camp", 1, "A", "Fire" })
end
M.RefreshTravelPins()
check(badged:IsShown() and badged.kind ~= "trainer", "its frame is used for another kind")
check(not badged.badge:IsShown() and badged.info.trainers == nil, "and keeps neither badge nor trainers")
while services[1] ~= firstSpot do
	table.remove(services, 1)
end
C.WorldMap.TravelTrainer = true

-- Quest pins: raised over their spot, gold for a new quest, and their frame
-- goes back to normal for another kind.
local asked = {}
local group = { x = 0.5, y = 0.5, count = 17, new = true, givers = { { name = "Marshal", quests = {} } } }
for i = 1, 17 do
	group.givers[1].quests[i] = { id = 80000 + i, level = 5, unsure = i == 1 }
end
local groups = { group }
M.QuestPins = function()
	return groups
end
M.QuestTitle = function(id)
	asked[id] = true
	return id ~= 80002 and "Title " .. id or nil
end
env.GetQuestDifficultyColor = function()
	return { r = 1, g = 1, b = 0 }
end
local function QuestPin()
	for _, anchor in ipairs(framesUnder(holder)) do
		for _, pin in ipairs(framesUnder(anchor)) do
			if pin.kind == "quest" and pin:IsShown() and anchor:IsShown() then
				return pin
			end
		end
	end
end
M.RefreshTravelPins()
local questPin = QuestPin()
check(questPin and questPin.info.quests == group, "a quest pin is drawn")
check(questPin.glow:IsShown() and questPin.raised, "raised, with the gold glow")
check(questPin.count:GetText() == 17 or questPin.count:GetText() == "17", "and the number of quests")
check(pcall(questPin:GetScript("OnEnter"), questPin), "its tooltip opens")
check(asked[80015] and not asked[80016], "with fifteen quests at most")
group.new = nil
M.RefreshTravelPins()
check(QuestPin() and not QuestPin().glow:IsShown(), "no glow without a new quest")
group.new = true
C.WorldMap.TravelQuests = false
for i = 1, 12 do
	table.insert(services, 1, { i / 20, 0.9, "camp", 1, "A", "Fire" })
end
K.Faction = "Alliance"
M.RefreshTravelPins()
check(not QuestPin(), "its switch hides it")
check(questPin.kind == "camp" and not questPin.raised and not questPin.glow:IsShown() and questPin.info.quests == nil, "its frame serves another kind cleanly")
for _ = 1, 12 do
	table.remove(services, 1)
end
C.WorldMap.TravelQuests = true
groups = {}
M.RefreshTravelPins()
for i = #services, 1, -1 do
	if services[i][3] == "trainer" then
		table.remove(services, i)
	end
end
for _, entry in ipairs(saved) do
	services[#services + 1] = entry
end
K.Faction = faction
M.RefreshTravelPins()

C.WorldMap.TravelPins = false
M:ApplyTravelPins()
check(not M:IsFeatureRunning("TravelPins"), "travel pins stop")
check(not M:IsHooked(map, "OnMapChanged") and not M:IsHooked(map, "OnCanvasScaleChanged"), "map hooks are off")
check(not holder:IsShown() and shownPins() == 0, "stop hides the holder and every pin")
map:OnMapChanged()
check(shownPins() == 0, "a map change while off draws nothing")
sandbox:fire("CONFIRM_XP_LOSS")
check(env.KkthnxUIDB.spiritHealers == nil, "no spirit healer is learned while off")

local anchorsBefore = #framesUnder(holder)
C.WorldMap.TravelPins = true
M:ApplyTravelPins()
check(#framesUnder(canvas) == 1, "a restart reuses the holder")
check(holder:IsShown() and shownPins() > 0, "a restart draws the pins again")
check(#framesUnder(holder) == anchorsBefore, "a restart reuses the pin frames")
check(map.OnMapChanged == mapChanged, "a restart does not stack a second hook")
sandbox:fire("CONFIRM_XP_LOSS")
check(env.KkthnxUIDB.spiritHealers ~= nil, "the spirit healer event is back on")

-- Zone levels

mapID = 1415
M:ApplyZoneLevels()
local lines = framesUnder(label, "FontString")
check(#lines == 1, "one level line under the area label")
local line = lines[1]
label.Name:SetText("Elwynn Forest")
check(line and line:IsShown() and line:GetText() == "Level 1-10", "hovering Elwynn on a continent shows its range")
local setText = label.Name.SetText

C.WorldMap.ZoneLevels = false
M:ApplyZoneLevels()
check(not line:IsShown(), "stop hides the line")
check(not M:IsHooked(label.Name, "SetText"), "the name hook is off")
label.Name:SetText("Elwynn Forest")
check(not line:IsShown(), "a new name while off shows nothing")

C.WorldMap.ZoneLevels = true
M:ApplyZoneLevels()
check(#framesUnder(label, "FontString") == 1, "a restart reuses the line")
check(label.Name.SetText == setText, "a restart does not stack a second hook")
check(line:IsShown(), "a restart labels the zone already hovered")

-- Map reveal

sandbox:load("Modules/WorldMap/RawMapData.lua")
M:SetupReveal()
local revealCheck = env.KKUI_MapRevealCheck
check(revealCheck ~= nil, "the map's reveal checkbox is built")
local checked
revealCheck.SetChecked = function(_, v)
	checked = v
end
C.WorldMap.Reveal = true
M:ApplyReveal()
check(checked == true, "turning reveal on from the options ticks the map's box")
C.WorldMap.Reveal = false
M:ApplyReveal()
check(checked == false, "turning it off clears the box")

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
