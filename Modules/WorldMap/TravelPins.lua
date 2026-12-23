--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/WorldMap/TravelPins.lua
	Purpose:
		Travel pins on the world map: flight masters, instance entrances, boats
		and zeppelins, spirit healers, innkeepers, campfires, trainers, rares
		you have met and quests you can pick up. Forever draws no flight points
		(C_TaxiMap.ShouldMapShowTaxiNodes is off), and its entrance layer needs
		Encounter Journal data it does not have.

		TravelData.lua comes from the client's own tables and ServiceData.lua
		from players, since the client holds no NPCs. ServiceGaps.lua,
		QuestPins.lua and SleepingBagTrail.lua add the rest. Spirit healers you
		resurrect at are learned for the account. Docks and Forever's new
		dungeons have no position in the client, so /kk mappin records one where
		you stand and /kk mappins lists them to copy into the data.

		Nothing of Blizzard's map is written. The pins are our own frames over
		the canvas, moved by hooks on OnMapChanged and OnCanvasScaleChanged, so
		they keep their size on screen at every zoom.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("WorldMap")

local _G = _G
local C_DeathInfo = C_DeathInfo
local C_Map = C_Map
local C_Texture = C_Texture
local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local GetProfessionInfo = _G.GetProfessionInfo
local GetProfessions = _G.GetProfessions
local GetQuestDifficultyColor = GetQuestDifficultyColor
local GetRealZoneText = _G.GetRealZoneText
local concat = table.concat
local format = string.format
local ipairs = ipairs
local math_max = math.max
local math_min = math.min
local tonumber = tonumber
local tostring = tostring
local type = type

-- Every pin kind and its switch. The atlases are the ones the retail map uses, %s
-- being Alliance, Horde or Neutral. A pin takes its atlas's own size, as
-- BaseMapPoiPinMixin does. size is for the fallback file and for kinds marked fixed.
local KINDS = {
	flight = { setting = "TravelFlight", atlases = { "TaxiNode_%s", "FlightPath" }, size = 18, file = "Interface\\Minimap\\Tracking\\FlightMaster" },
	dungeon = { setting = "TravelDungeon", atlases = { "Dungeon" }, size = 20, file = "Interface\\Minimap\\Tracking\\Profession" },
	raid = { setting = "TravelRaid", atlases = { "Raid" }, size = 22, file = "Interface\\Minimap\\Tracking\\Profession" },
	transport = { setting = "TravelTransport", atlases = { "TaxiNode_Continent_%s_Timed", "TaxiNode_Continent_Neutral" }, size = 20, file = "Interface\\Minimap\\Tracking\\FlightMaster" },
	-- Rares you have met, from the rare alert's history (QoL/RareAlert.lua).
	rare = { setting = "TravelRares", atlases = { "VignetteKill" }, size = 18, fixed = true, file = "Interface\\Minimap\\Tracking\\Profession" },
	-- These two atlases are 44 and 32 pixels, drawn at the size of the map's
	-- own pins.
	spirit = { setting = "TravelSpirit", atlases = { "RaidFrame-Icon-Rez" }, size = 22, fixed = true, file = "Interface\\RaidFrame\\Raid-Icon-Rez" },
	inn = { setting = "TravelInn", atlases = { "Crosshair_innkeeper_32" }, size = 18, fixed = true, file = "Interface\\Minimap\\Tracking\\Innkeeper" },
	-- The fixed campfire in each starting zone, where the camping quests begin.
	-- The game tells addons nothing of the fires players place.
	camp = { setting = "TravelCamp", atlases = {}, size = 20, fixed = true, file = K.MediaFolder .. "Textures\\Campfire.tga" },
	-- Class trainers take the class icon (29 pixels), profession trainers the
	-- profession's glyph on a badge, so this file is only the fallback.
	trainer = { setting = "TravelTrainer", atlases = {}, size = 20, fixed = true, file = "Interface\\Minimap\\Tracking\\Class" },
	-- The Cozy Sleeping Bag's next hiding place (SleepingBagTrail.lua).
	trail = { setting = "TravelTrail", atlases = {}, size = 20, fixed = true, file = K.MediaFolder .. "Textures\\SleepingBag.tga" },
	-- Quests you can pick up (QuestPins.lua), with the game's own mark.
	quest = { setting = "TravelQuests", atlases = { "QuestNormal" }, size = 20, fixed = true, file = "Interface\\GossipFrame\\AvailableQuestIcon" },
}
local FACTION_ATLAS = { A = "Alliance", H = "Horde", N = "Neutral" }
local KIND_ORDER = { "quest", "flight", "dungeon", "raid", "transport", "spirit", "inn", "trainer", "camp", "trail", "rare" }

local CAPTURE_KINDS = { boat = "transport", zeppelin = "transport", tram = "transport", portal = "transport", dungeon = "dungeon", raid = "raid" }

local function KindLabel(kind)
	if kind == "quest" then
		return L["Available Quests"]
	elseif kind == "flight" then
		return L["Flight Masters"]
	elseif kind == "dungeon" then
		return L["Dungeon Entrances"]
	elseif kind == "raid" then
		return L["Raid Entrances"]
	elseif kind == "rare" then
		return L["Rares Seen"]
	elseif kind == "spirit" then
		return L["Spirit Healers"]
	elseif kind == "inn" then
		return L["Innkeepers"]
	elseif kind == "camp" then
		return L["Campfires"]
	elseif kind == "trainer" then
		return L["Trainers"]
	elseif kind == "trail" then
		return L["Cozy Sleeping Bag"]
	end
	return L["Boats and Zeppelins"]
end

local function HasAtlas(atlas)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

-- The profession glyphs are 10 to 20 pixels and made for this round badge. As
-- on Blizzard's quest pins, both keep their own size around a 20 pixel button.
local BADGE = "UI-QuestPoi-QuestNumber"

-- The first atlas this client has, else the file. icon is a trainer's own picture,
-- an atlas name or a texture file ID. glyph says that the atlas goes on a badge.
local function ApplyIcon(pin, kind, faction, icon, glyph)
	local info = KINDS[kind]
	pin.Icon:ClearAllPoints()
	if glyph then
		if not pin.badge then
			pin.badge = pin:CreateTexture(nil, "BACKGROUND")
			pin.badge:SetPoint("CENTER")
			pin.badge:SetAtlas(BADGE, true)
		end
		pin.badge:Show()
		pin.Icon:SetPoint("CENTER")
		pin.Icon:SetAtlas(icon, true, nil, true)
		pin:SetSize(info.size, info.size)
		return
	end
	if pin.badge then
		pin.badge:Hide()
	end
	pin.Icon:SetAllPoints()
	if icon then
		if type(icon) == "string" then
			pin.Icon:SetAtlas(icon, false, nil, true)
		else
			pin.Icon:SetTexture(icon)
			pin.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		end
		pin:SetSize(info.size, info.size)
		return
	end
	local side = FACTION_ATLAS[faction] or "Neutral"
	for _, name in ipairs(info.atlases) do
		local atlas = format(name, side)
		local atlasInfo = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
		if atlasInfo then
			pin.Icon:SetAtlas(atlas, false, nil, true)
			if info.fixed or not (atlasInfo.width and atlasInfo.width > 0) then
				pin:SetSize(info.size, info.size)
			else
				pin:SetSize(atlasInfo.width, atlasInfo.height)
			end
			return
		end
	end
	pin.Icon:SetTexture(info.file)
	pin.Icon:SetTexCoord(0, 1, 0, 1)
	pin:SetSize(info.size, info.size)
end

local function Enabled(kind)
	local setting = KINDS[kind] and KINDS[kind].setting
	return setting and C.WorldMap[setting] ~= false
end

local function PlayerFaction()
	local faction = K.Faction
	return faction == "Alliance" and "A" or faction == "Horde" and "H" or "N"
end

-- Instance levels

-- The client's recommended level by instance map ID, from its LFGDungeons and
-- ContentTuning tables (build 1.60.1.71309). Only the fallback without a
-- Dungeon Journal entry, which has a range. Both Ahn'Qiraj raids, Hyjal Summit
-- and The Barrow Deeps have no row there and take the level cap.
local INSTANCE_LEVEL = {
	[389] = 13,
	[3065] = 13,
	[2999] = 15,
	[36] = 16,
	[43] = 17,
	[33] = 18,
	[48] = 22,
	[34] = 23,
	[47] = 24,
	[90] = 25,
	[2998] = 26,
	[2959] = 28,
	[189] = 30,
	[129] = 34,
	[70] = 35,
	[2970] = 35,
	[3039] = 40,
	[209] = 42,
	[349] = 42,
	[109] = 45,
	[230] = 48,
	[2994] = 48,
	[229] = 53,
	[429] = 54,
	[329] = 55,
	[2974] = 55,
	[289] = 57,
	[3001] = 60,
	[309] = 60,
	[249] = 60,
	[409] = 60,
	[469] = 60,
	[509] = 60,
	[531] = 60,
	[2981] = 60,
	[3052] = 60,
}

-- Instances the journal splits into wings, by instance map ID. Its own instance
-- table names none of these four, so its entry names are listed here.
local JOURNAL_WINGS = {
	[189] = { "Scarlet Monastery: Graveyard", "Scarlet Monastery: Library", "Scarlet Monastery: Armory", "Scarlet Monastery: Cathedral" },
	[229] = { "Lower Blackrock Spire", "Upper Blackrock Spire" },
	[329] = { "Stratholme: Living", "Stratholme: Undead" },
	[429] = { "Dire Maul: East", "Dire Maul: West", "Dire Maul: North" },
}

-- Read when needed, so the journal's load order never matters. A missing or
-- older journal means no journal features.
local function Journal()
	local ns = _G.ForeverDungeonJournal_NS
	if type(ns) == "table" and type(ns.DB) == "table" and type(ns.OpenBossPage) == "function" and type(ns.ToggleJournal) == "function" then
		return ns
	end
end

-- Returns an entry, a list of wings, or nothing.
local function JournalEntry(ns, id)
	if not (ns and id) then
		return
	end
	local wings = JOURNAL_WINGS[id]
	if wings then
		return nil, wings
	end
	local byID = ns.INSTANCE_ID_TO_DUNGEON
	local key = type(byID) == "table" and byID[id]
	if key and ns.DB[key] then
		return key
	end
end

-- Entries hold "13-20" or a single number.
local function EntryLevels(ns, key)
	local entry = ns.DB[key]
	local level = type(entry) == "table" and entry.level
	if type(level) == "number" then
		return level, level
	elseif type(level) == "string" then
		local low, high = level:match("^%s*(%d+)%s*%-%s*(%d+)%s*$")
		if low then
			return tonumber(low), tonumber(high)
		end
		local single = tonumber(level)
		return single, single
	end
end

-- The journal's range when it has one, a split instance spanning all its wings,
-- else the client's own level.
local function LevelText(id)
	if not id or id <= 0 then
		return
	end
	local ns = Journal()
	local key, wings = JournalEntry(ns, id)
	local low, high
	if key then
		low, high = EntryLevels(ns, key)
	elseif wings then
		for _, wing in ipairs(wings) do
			if ns.DB[wing] then
				local a, b = EntryLevels(ns, wing)
				if a and b then
					low = low and math_min(low, a) or a
					high = high and math_max(high, b) or b
				end
			end
		end
	end
	if not low then
		low = INSTANCE_LEVEL[id]
		high = low
	end
	if not low then
		return
	end
	return low == high and tostring(low) or (low .. "-" .. high)
end

local function OpenInJournal(ns, key)
	local frame = _G.ForeverDungeonJournalFrame
	if not (frame and frame:IsShown()) then
		ns.ToggleJournal()
	end
	ns.OpenBossPage(key)
end

local function JournalName(ns, key)
	if type(ns.LocalizeDungeonName) == "function" then
		local name = ns.LocalizeDungeonName(key)
		if type(name) == "string" and name ~= "" then
			return name
		end
	end
	return key
end

-- Pins

local holder
local pins = {}
local used = 0

-- A long tooltip would run off the screen.
local MOST_QUESTS = 15

-- The quests of a pin, under each giver's name.
local function AddQuests(group)
	local muted = K.Colors.muted
	local left = MOST_QUESTS
	for _, giver in ipairs(group.givers) do
		if left > 0 then
			GameTooltip:AddLine(giver.name, 1, 1, 1)
		end
		for _, quest in ipairs(giver.quests) do
			if left > 0 then
				local title = Module.QuestTitle(quest.id)
				local color = title and GetQuestDifficultyColor(quest.level)
				local text = K.QuestStar(quest.id) .. (title and format("[%d] %s", quest.level, title) or _G.RETRIEVING_DATA)
				GameTooltip:AddLine(text, color and color.r or muted[1], color and color.g or muted[2], color and color.b or muted[3])
				if quest.unsure then
					GameTooltip:AddLine(L["May need an earlier quest first."], muted[1], muted[2], muted[3])
				end
			end
			left = left - 1
		end
	end
	if left < 0 then
		GameTooltip:AddLine(format(L["%d more"], -left), muted[1], muted[2], muted[3])
	end
end

local function OnEnter(self)
	local info = self.info
	if not info then
		return
	end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if info.quests then
		AddQuests(info.quests)
		local muted = K.Colors.muted
		GameTooltip:AddLine(L["Click to set a waypoint here."], muted[1], muted[2], muted[3])
		GameTooltip:Show()
		return
	end
	GameTooltip:AddLine(info.name, 1, 1, 1)
	if info.trainers then
		-- Several standing together, one line each.
		for _, trainer in ipairs(info.trainers) do
			local label = trainer.ranks and format("%s (%s)", trainer.label, trainer.ranks) or trainer.label
			GameTooltip:AddDoubleLine(trainer.name, label, 1, 1, 1, 1, 0.82, 0)
		end
	else
		GameTooltip:AddLine(info.label, 1, 0.82, 0)
	end
	local levels = LevelText(info.instanceID)
	if levels then
		GameTooltip:AddLine(format(L["Level %s"], levels), 1, 1, 1)
	end
	if info.detail then
		local soft = K.Colors.secondary
		GameTooltip:AddLine(info.detail, soft[1], soft[2], soft[3])
	end
	if info.faction == "A" then
		GameTooltip:AddLine(_G.FACTION_ALLIANCE, 0.4, 0.6, 1)
	elseif info.faction == "H" then
		GameTooltip:AddLine(_G.FACTION_HORDE, 1, 0.3, 0.3)
	end
	local muted = K.Colors.muted
	GameTooltip:AddLine(L["Click to set a waypoint here."], muted[1], muted[2], muted[3])
	local key, wings = JournalEntry(Journal(), info.instanceID)
	if key or wings then
		GameTooltip:AddLine(L["Right-click to open it in the Dungeon Journal."], muted[1], muted[2], muted[3])
	end
	GameTooltip:Show()
end

local function OnLeave()
	GameTooltip:Hide()
end

local function OnClick(self, button)
	local info = self.info
	if not info then
		return
	end
	if button == "RightButton" then
		local ns = Journal()
		local key, wings = JournalEntry(ns, info.instanceID)
		if key then
			OpenInJournal(ns, key)
		elseif wings and _G.MenuUtil and _G.MenuUtil.CreateContextMenu and not K.MenuBlocked() then
			-- A split instance asks which wing to open.
			_G.MenuUtil.CreateContextMenu(self, function(_, root)
				root:CreateTitle(info.name)
				for _, wing in ipairs(wings) do
					if ns.DB[wing] then
						root:CreateButton(JournalName(ns, wing), function()
							OpenInJournal(ns, wing)
						end)
					end
				end
			end)
		end
		return
	end
	if Module.SetWaypointAt then
		Module.SetWaypointAt(info.mapID, info.x, info.y)
	end
end

local function AcquirePin()
	used = used + 1
	local pin = pins[used]
	if not pin then
		-- A one pixel anchor sits at the map spot unscaled, and the button rides it
		-- at the inverse of the canvas scale, so offsets never mix with the scale.
		local anchor = CreateFrame("Frame", nil, holder)
		anchor:SetSize(1, 1)
		pin = CreateFrame("Button", nil, anchor)
		pin:SetPoint("CENTER")
		pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		pin:SetScript("OnEnter", OnEnter)
		pin:SetScript("OnLeave", OnLeave)
		pin:SetScript("OnClick", OnClick)
		pin.Icon = pin:CreateTexture(nil, "ARTWORK")
		pin.Icon:SetAllPoints()
		pin.anchor = anchor
		pin.info = {}
		pins[used] = pin
	end
	return pin
end

local function Rescale()
	if not holder or not holder:IsShown() then
		return
	end
	local scale = _G.WorldMapFrame:GetCanvasScale()
	local inverse = (scale and scale > 0) and 1 / scale or 1
	for i = 1, used do
		pins[i]:SetScale(inverse)
	end
end

local function Place(mapID, x, y, kind, name, faction, detail, instanceID, icon, glyph)
	local pin = AcquirePin()
	local width, height = holder:GetSize()
	pin.anchor:ClearAllPoints()
	pin.anchor:SetPoint("CENTER", holder, "TOPLEFT", x * width, -y * height)
	pin.anchor:Show()
	if pin.kind ~= kind or pin.faction ~= faction or pin.icon ~= icon then
		pin.kind, pin.faction, pin.icon = kind, faction, icon
		ApplyIcon(pin, kind, faction, icon, glyph)
	end
	local info = pin.info
	info.mapID, info.x, info.y = mapID, x, y
	info.name, info.label, info.faction, info.detail = name, KindLabel(kind), faction, detail
	info.instanceID = instanceID
	info.trainers, info.quests = nil, nil
	-- A frame that was a quest pin goes back to its spot.
	if pin.raised and kind ~= "quest" then
		pin.raised = nil
		pin:ClearAllPoints()
		pin:SetPoint("CENTER")
		pin:SetFrameLevel(pin.anchor:GetFrameLevel() + 1)
		pin.glow:Hide()
		pin.count:Hide()
	end
	pin:Show()
	return info
end

-- Instance names are read in game so they follow the client's language.
local function PinName(entry)
	local kind, id = entry[3], entry[4]
	-- ID 0 is a place with no instance behind it, and GetRealZoneText(0) would
	-- name the continent.
	if (kind == "dungeon" or kind == "raid") and id and id > 0 and GetRealZoneText then
		local name = GetRealZoneText(id)
		if name and name ~= "" then
			return name
		end
	end
	return entry[6]
end

local IsContinent = Module.IsContinent

-- Spirit healers

-- Closer than this on the map is the same graveyard.
local SAME_SPOT = 0.02

local function LearnedSpirits(mapID)
	local all = _G.KkthnxUIDB and _G.KkthnxUIDB.spiritHealers
	return all and all[mapID] or {}
end

-- Shown from the data or, unless dataOnly, from what you have learned.
local function KnownSpirit(services, mapID, x, y, dataOnly)
	local function near(px, py)
		return math.abs(px - x) < SAME_SPOT and math.abs(py - y) < SAME_SPOT
	end
	for _, entry in ipairs(services) do
		if entry[3] == "spirit" and near(entry[1], entry[2]) then
			return true
		end
	end
	if not dataOnly then
		for _, spot in ipairs(LearnedSpirits(mapID)) do
			if near(spot[1], spot[2]) then
				return true
			end
		end
	end
	return false
end

-- On retail these are the graveyards you may pick while dead. Whether Forever
-- fills the list is not known, so an empty one is the normal case.
local function GameGraveyards(mapID)
	local get = C_DeathInfo and C_DeathInfo.GetGraveyardsForMap
	local list = get and get(mapID)
	local spots = {}
	for _, info in ipairs(list or {}) do
		local position = info.position
		if position and position.GetXY then
			local x, y = position:GetXY()
			if x and y and x > 0 and y > 0 then
				spots[#spots + 1] = { x, y, info.name }
			end
		end
	end
	return spots
end

-- Runs on CONFIRM_XP_LOSS. You have asked a spirit healer to resurrect you, so
-- you stand beside one. Kept for the account, one entry per graveyard.
local function LearnSpirit()
	local mapID, x, y = K.PlayerMapXY()
	if not mapID or KnownSpirit(Module.Services(mapID), mapID, x, y) then
		return
	end
	local db = _G.KkthnxUIDB
	if not db then
		return
	end
	db.spiritHealers = db.spiritHealers or {}
	local list = db.spiritHealers[mapID] or {}
	db.spiritHealers[mapID] = list
	list[#list + 1] = { math.floor(x * 10000 + 0.5) / 10000, math.floor(y * 10000 + 0.5) / 10000 }
end
Module.LearnSpiritHealer = LearnSpirit

-- Trainers

-- Trainers closer than this on the map share a pin. A city hall holds three for
-- one class, and a pin is 20 of the windowed map's 697 by 465 units, so theirs
-- would cover each other.
local TOGETHER_X, TOGETHER_Y = 0.03, 0.043

local CLASS_ICON = "groupfinder-icon-class-" .. (K.Class or ""):lower()
-- By skill line ID. Blizzard's own table of these is keyed the same way.
local PROFESSION_GLYPH = {
	[129] = "worldquest-icon-firstaid",
	[164] = "worldquest-icon-blacksmithing",
	[165] = "worldquest-icon-leatherworking",
	[171] = "worldquest-icon-alchemy",
	[182] = "worldquest-icon-herbalism",
	[185] = "worldquest-icon-cooking",
	[186] = "worldquest-icon-mining",
	[197] = "worldquest-icon-tailoring",
	[202] = "worldquest-icon-engineering",
	[333] = "worldquest-icon-enchanting",
	[356] = "worldquest-icon-fishing",
	[393] = "worldquest-icon-skinning",
}
local ROLE_LABEL = {
	pet = L["Pet Trainer"],
	demon = L["Demon Trainer"],
	portal = L["Portal Trainer"],
}

-- By skill line ID, with the name in your language and the icon. GetProfessions
-- leaves a hole for each one you lack.
local function KnownProfessions()
	local known = {}
	if not (GetProfessions and GetProfessionInfo) then
		return known
	end
	local slots = { GetProfessions() }
	for slot = 1, 7 do
		if slots[slot] then
			local name, icon, _, _, _, _, skillLine = GetProfessionInfo(slots[slot])
			if name and skillLine then
				known[skillLine] = { name = name, icon = icon }
			end
		end
	end
	return known
end

local function RankName(rank)
	if rank == 1 then
		return _G.APPRENTICE
	elseif rank == 2 then
		return _G.JOURNEYMAN
	elseif rank == 3 then
		return _G.EXPERT
	end
	return _G.ARTISAN
end

-- "Expert" or "Apprentice - Artisan". Rank 0 is unknown, so nothing is said.
local function RankText(low, high)
	if not low then
		return L["Special recipes"]
	elseif low == 0 then
		return
	elseif low == high then
		return RankName(low)
	end
	return RankName(low) .. " - " .. RankName(high)
end

-- Returns the label, the ranks, the pin's icon and whether that is a glyph for
-- the badge. Nothing for another class or a profession you do not know.
local function TrainerInfo(entry, known)
	local teaches = entry[7]
	if type(teaches) == "string" then
		if teaches ~= K.Class then
			return
		end
		local icon = HasAtlas(CLASS_ICON) and CLASS_ICON or nil
		return ROLE_LABEL[entry[8]] or format(L["%s Trainer"], (_G.UnitClass("player"))), nil, icon
	end
	local profession = known[teaches]
	if profession then
		local glyph = PROFESSION_GLYPH[teaches]
		glyph = glyph and HasAtlas(glyph) and HasAtlas(BADGE) and glyph or nil
		return format(L["%s Trainer"], profession.name), RankText(entry[8], entry[9]), glyph or profession.icon, glyph ~= nil
	end
end

local function PlaceTrainers(mapID, services, faction)
	local known = KnownProfessions()
	local groups = {}
	for _, entry in ipairs(services) do
		if entry[3] == "trainer" and (entry[5] == "N" or entry[5] == faction) then
			local label, ranks, icon, glyph = TrainerInfo(entry, known)
			if label then
				local group
				for _, other in ipairs(groups) do
					if math.abs(other.x - entry[1]) < TOGETHER_X and math.abs(other.y - entry[2]) < TOGETHER_Y then
						group = other
						break
					end
				end
				if not group then
					group = { x = entry[1], y = entry[2] }
					groups[#groups + 1] = group
				end
				-- Your class goes first on a shared pin.
				if not group.icon or type(entry[7]) == "string" then
					group.icon, group.glyph = icon, glyph
				end
				group[#group + 1] = { name = entry[6], label = label, ranks = ranks, faction = entry[5] }
			end
		end
	end
	for _, group in ipairs(groups) do
		local first = group[1]
		if #group == 1 then
			local info = Place(mapID, group.x, group.y, "trainer", first.name, first.faction, first.ranks, nil, group.icon, group.glyph)
			info.label = first.label
		else
			local side = first.faction
			for _, trainer in ipairs(group) do
				if trainer.faction ~= side then
					side = nil
				end
			end
			Place(mapID, group.x, group.y, "trainer", L["Trainers"], side, nil, nil, group.icon, group.glyph).trainers = group
		end
	end
end

-- A little above the giver's spot, so the pin of a trainer or innkeeper who has
-- quests stays in view.
local function PlaceQuests(mapID, faction)
	for _, group in ipairs(Module.QuestPins(mapID, faction)) do
		local info = Place(mapID, group.x, group.y, "quest", group.givers[1].name)
		info.quests = group
		local pin = pins[used]
		if not pin.glow then
			pin.glow = pin:CreateTexture(nil, "BACKGROUND")
			pin.glow:SetAtlas("UI-QuestPoi-OuterGlow")
			pin.glow:SetSize(36, 36)
			pin.glow:SetPoint("CENTER")
			pin.glow:SetVertexColor(1, 0.8, 0.27)
			pin.count = pin:CreateFontString(nil, "OVERLAY")
			K.SetFont(pin.count, 11, "OUTLINE")
			pin.count:SetPoint("BOTTOMRIGHT", 6, -2)
		end
		if not pin.raised then
			pin.raised = true
			pin:ClearAllPoints()
			pin:SetPoint("BOTTOM", pin.anchor, "CENTER", 0, 2)
			pin:SetFrameLevel(pin.anchor:GetFrameLevel() + 2)
		end
		pin.glow:SetShown(group.new == true)
		pin.count:SetText(group.count > 1 and group.count or "")
		pin.count:Show()
	end
end

local function Refresh()
	if not holder then
		return
	end
	for i = 1, used do
		pins[i]:Hide()
		pins[i].anchor:Hide()
	end
	used = 0
	local map = _G.WorldMapFrame
	local mapID = map and map:GetMapID()
	if not mapID or not C.WorldMap.TravelPins then
		return
	end

	-- Map Reveal draws its tiles on the exploration pin, so sit right above it.
	-- That pin lives near the bottom of the game's pin levels, so the quest and
	-- other game pins stay on top of ours.
	if map.EnumeratePinsByTemplate then
		local top = holder:GetParent():GetFrameLevel()
		for pin in map:EnumeratePinsByTemplate("MapExplorationPinTemplate") do
			top = math.max(top, pin:GetFrameLevel())
		end
		holder:SetFrameLevel(top + 1)
	end

	local faction = PlayerFaction()
	-- Like retail, a continent shows none of these.
	local zone = not IsContinent(mapID)
	local data = zone and Module.TravelData and Module.TravelData[mapID]
	for _, entry in ipairs(data or {}) do
		local kind = entry[3]
		-- Like retail, those of the other faction are hidden.
		local sided = kind == "flight" or kind == "transport"
		if Enabled(kind) and (not sided or entry[5] == "N" or entry[5] == faction) then
			local instanceID = (kind == "dungeon" or kind == "raid") and entry[4] or nil
			Place(mapID, entry[1], entry[2], kind, PinName(entry), sided and entry[5] or nil, nil, instanceID)
		end
	end

	-- Spirit healers for everyone, innkeepers and campfires of your faction and
	-- neutral ones.
	local services = zone and Module.Services(mapID)
	for _, entry in ipairs(services or {}) do
		local kind, side = entry[3], entry[5]
		local sided = kind ~= "spirit"
		if kind ~= "trainer" and Enabled(kind) and (not sided or side == "N" or side == faction) then
			local detail = kind == "camp" and L["Sit by the fire for a minute for Boosted Rest.\nThe camping quests start here at level 4."] or nil
			Place(mapID, entry[1], entry[2], kind, entry[6], sided and side or nil, detail)
		end
	end
	if services and Enabled("trainer") then
		PlaceTrainers(mapID, services, faction)
	end
	if zone and faction ~= "N" and Enabled("quest") and Module.QuestPins then
		PlaceQuests(mapID, faction)
	end
	if zone and Enabled("spirit") then
		local spiritName = L["Spirit Healer"]
		for _, spot in ipairs(LearnedSpirits(mapID)) do
			if not KnownSpirit(services, mapID, spot[1], spot[2], true) then
				Place(mapID, spot[1], spot[2], "spirit", spiritName, nil)
			end
		end
		for _, spot in ipairs(GameGraveyards(mapID)) do
			if not KnownSpirit(services, mapID, spot[1], spot[2]) then
				Place(mapID, spot[1], spot[2], "spirit", spot[3] or spiritName, nil)
			end
		end
	end

	-- The Cozy Sleeping Bag's next hiding place, until you have the bag.
	if zone and Enabled("trail") and Module.SleepingBagPins then
		for _, spot in ipairs(Module.SleepingBagPins(mapID, faction) or {}) do
			local detail = spot[4]
			if spot[5] == "in" then
				detail = L["Hand in your quest here."] .. "\n" .. detail
			elseif spot[5] == "take" then
				detail = L["Take the quest here."] .. "\n" .. detail
			end
			Place(mapID, spot[1], spot[2], "trail", spot[3], nil, detail)
		end
	end

	-- Rares you have met, where you last saw each one.
	if Enabled("rare") then
		local qol = K:GetModule("QoL", true)
		local seen = qol and qol.RareHistoryFor and qol:RareHistoryFor(mapID)
		if seen then
			local now = time()
			for _, entry in ipairs(seen) do
				local detail = format(L["Last seen %s, %d times"], qol.RareAgo(now - entry.last), entry.n or 1)
				Place(mapID, entry.x, entry.y, "rare", entry.name, nil, detail)
			end
		end
	end

	-- Captured pins show only on the zone they were taken in.
	local captures = _G.KkthnxUIDB and _G.KkthnxUIDB.mapPins
	if captures and #captures > 0 then
		for _, capture in ipairs(captures) do
			local kind = CAPTURE_KINDS[capture.kind]
			if kind and Enabled(kind) and capture.mapID == mapID then
				Place(mapID, capture.x, capture.y, kind, capture.name, nil)
			end
		end
	end
	Rescale()
end
Module.RefreshTravelPins = Refresh

-- Capture

-- /kk mappin <boat|zeppelin|tram|portal|dungeon|raid> <name>
function Module:CaptureMapPin(text)
	local kind, name = (text or ""):match("^(%S+)%s*(.-)%s*$")
	kind = kind and kind:lower()
	if kind == "undo" then
		local list = _G.KkthnxUIDB.mapPins
		local last = list and list[#list]
		if last then
			list[#list] = nil
			K.Print(format(L["Removed the map pin %s."], last.name))
			Refresh()
		end
		return
	end
	-- Once captures are built into the addon's own data they would show twice.
	if kind == "clear" then
		local list = _G.KkthnxUIDB.mapPins
		local count = list and #list or 0
		_G.KkthnxUIDB.mapPins = nil
		K.Print(format(L["Removed %d saved map pins."], count))
		Refresh()
		return
	end
	if not (kind and CAPTURE_KINDS[kind]) or name == "" then
		K.Print(L["Usage: /kk mappin boat|zeppelin|tram|portal|dungeon|raid <name>, or /kk mappin undo, or /kk mappin clear"])
		return
	end
	local mapID, x, y, pos = K.PlayerMapXY()
	local continent, world
	if pos then
		continent, world = C_Map.GetWorldPosFromMapPos(mapID, pos)
	end
	if not (pos and continent and world) then
		K.Print(L["Your position can't be read here."])
		return
	end
	local wx, wy = world:GetXY()
	_G.KkthnxUIDB.mapPins = _G.KkthnxUIDB.mapPins or {}
	local list = _G.KkthnxUIDB.mapPins
	list[#list + 1] = { kind = kind, name = name, mapID = mapID, x = x, y = y, continent = continent, wx = wx, wy = wy }
	K.Print(format(L["Map pin %s saved at %s. /kk mappins lists them to copy."], name, K.FormatCoords(x * 100, y * 100)))
	Refresh()
end

-- For /kk mappins, one line per pin, ready to copy.
function Module:ExportMapPins()
	local list = _G.KkthnxUIDB and _G.KkthnxUIDB.mapPins
	if not list or #list == 0 then
		K.Print(L["No map pins saved yet. Stand at a dock or entrance and type /kk mappin boat Menethil Harbor."])
		return
	end
	local lines = {}
	for i, pin in ipairs(list) do
		lines[i] = format("%s;%s;%d;%.4f;%.4f;%d;%.2f;%.2f", pin.kind, pin.name, pin.mapID, pin.x, pin.y, pin.continent, pin.wx, pin.wy)
	end
	K.ShowCopyText(format(L["Map Pins (%d)"], #lines), concat(lines, "\n"))
end

-- Setup

local function AddFilterMenu()
	if not (_G.Menu and _G.Menu.ModifyMenu) then
		return
	end
	_G.Menu.ModifyMenu("MENU_WORLD_MAP_TRACKING", function(_, root)
		-- In combat Blizzard's own filter menu still opens, without ours. A
		-- menu edit cannot be taken back, so with the pins off it adds nothing.
		if not C.WorldMap.TravelPins or K.MenuBlocked(true) then
			return
		end
		root:CreateDivider()
		root:CreateTitle(L["Travel Pins"])
		for _, kind in ipairs(KIND_ORDER) do
			local setting = KINDS[kind].setting
			root:CreateCheckbox(KindLabel(kind), function()
				return C.WorldMap[setting] ~= false
			end, function()
				K:SetConfig({ "WorldMap", setting }, C.WorldMap[setting] == false)
				Refresh()
			end)
			if kind == "quest" then
				for _, filter in ipairs({ { L["New Quests Only"], "TravelQuestsNew" }, { L["Low-Level Quests"], "TravelQuestsLow" } }) do
					local entry = root:CreateCheckbox(filter[1], function()
						return C.WorldMap[filter[2]]
					end, function()
						K:SetConfig({ "WorldMap", filter[2] }, not C.WorldMap[filter[2]])
						Refresh()
					end)
					entry:SetEnabled(function()
						return C.WorldMap.TravelQuests ~= false
					end)
				end
			end
		end
	end)
end

-- A frame later, so a quest that was handed in already reads as completed and
-- the Cozy Sleeping Bag pin moves on.
local function QuestChanged()
	C_Timer.After(0, function()
		local map = _G.WorldMapFrame
		if map and map:IsShown() then
			Refresh()
		end
	end)
end

-- The game had to ask the server for these.
local function TitlesArrived()
	for i = 1, used do
		if pins[i].info.quests and GameTooltip:IsOwned(pins[i]) then
			OnEnter(pins[i])
			return
		end
	end
end

local function QuestLoaded()
	if holder and holder:IsVisible() then
		K.Coalesce("TravelPinsTitles", 0.1, TitlesArrived)
	end
end

-- A new level, a profession learned or dropped, or the game's own quest offers
-- arriving while the map is open. These come in bursts.
local function PlayerChanged()
	K.Coalesce("TravelPinsSkills", 0.5, QuestChanged)
end

local menuAdded

-- StopTravelPins hides what is drawn. The holder and pin frames are kept.
function Module:SetupTravelPins()
	local map = _G.WorldMapFrame
	if not (map and map.GetCanvas and map.GetMapID) then
		return
	end
	if not holder then
		local canvas = map:GetCanvas()
		holder = CreateFrame("Frame", nil, canvas)
		holder:SetAllPoints(canvas)
		-- Pin frame levels are absolute and start well above the canvas, so the
		-- real level is set on every refresh.
	end
	holder:Show()

	self:SecureHook(map, "OnMapChanged", Refresh)
	self:SecureHook(map, "OnCanvasScaleChanged", Rescale)
	self:HookScript(map, "OnShow", Refresh)
	self:RegisterEvent("CONFIRM_XP_LOSS", LearnSpirit)
	self:RegisterEvent("GOSSIP_SHOW", Module.LearnService)
	self:RegisterEvent("TRAINER_SHOW", Module.LearnTrainer)
	self:RegisterEvent("QUEST_ACCEPTED", QuestChanged)
	self:RegisterEvent("QUEST_TURNED_IN", QuestChanged)
	self:RegisterEvent("QUEST_REMOVED", QuestChanged)
	self:RegisterEvent("SKILL_LINES_CHANGED", PlayerChanged)
	self:RegisterEvent("PLAYER_LEVEL_UP", PlayerChanged)
	self:RegisterEvent("QUESTLINE_UPDATE", PlayerChanged)
	self:RegisterEvent("QUEST_DATA_LOAD_RESULT", QuestLoaded)
	if not menuAdded then
		menuAdded = true
		AddFilterMenu()
	end
	Refresh()
end

function Module:StopTravelPins()
	if not holder then
		return
	end
	-- Refresh hides every pin and keeps none while the option is off.
	Refresh()
	holder:Hide()
end

-- Runs at load and from the options window. Does nothing while the map tweaks
-- are off.
function Module:ApplyTravelPins()
	if not self.mapTweaks then
		return
	end
	if C.WorldMap.TravelPins then
		self:StartFeature("TravelPins", self.SetupTravelPins)
		-- No map canvas yet, so leave it stopped and a later apply tries again.
		if not holder then
			self:StopFeature("TravelPins")
		end
	elseif self:StopFeature("TravelPins") then
		self:StopTravelPins()
	end
end
