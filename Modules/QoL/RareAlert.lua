--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/RareAlert.lua
	Purpose:
		Spot rares (and, if asked, treasures) and remember them.

		Four sources feed one decision: the minimap vignette, a nameplate whose
		unit is classed rare or rare elite, your target and your mouseover. A rare
		with no vignette is still caught once its plate shows or you point at it.
		Every sighting goes through Decide, which answers alert, hold (alert once
		combat ends, if the rare is still alive), record (remember it, no alert)
		or skip. Nothing is announced
		inside instances, for a creature on your side, or for one already dead.
		A creature is looked at once per few seconds, alerted once per spawn, and
		the same rare is not alerted again for a few minutes after that.

		Each rare seen is kept per realm: first and last time seen, how many
		spawns, and where it was last, so the world map can pin where you have
		met it (WorldMap/TravelPins.lua). The list is capped, oldest first out.

		The alert itself is the card in RareCard.lua, with a sound and a chat
		link as before.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local _G = _G
local C_Map = C_Map
local C_VignetteInfo = C_VignetteInfo
local GetRealmName = GetRealmName
local GetTime = GetTime
local ipairs = ipairs
local InCombatLockdown = InCombatLockdown
local IsInInstance = IsInInstance
local IsSecret = K.IsSecret
local PlaySound = PlaySound
local UnitCanAttack = UnitCanAttack
local UnitClassification = UnitClassification
local UnitGUID = UnitGUID
local UnitIsDead = UnitIsDead
local UnitLevel = UnitLevel
local UnitName = UnitName
local UnitQuestTrivialLevelRange = UnitQuestTrivialLevelRange
local UnitTokenFromGUID = UnitTokenFromGUID
local find = string.find
local format = string.format
local pairs = pairs
local strsplit = strsplit
local time = time
local tonumber = tonumber
local wipe = wipe

-- A creature is looked at again only after this many seconds.
local DEBOUNCE = 5
-- The same rare is not alerted again within this many seconds of its last alert,
-- so a vignette that flickers or a quick respawn does not alert twice.
local REALERT = 300
-- Rares kept per realm, the least recently seen dropped first past this.
local HISTORY_MAX = 300

local RARE_CLASSES = { rare = true, rareelite = true }

-- Session state. lookedAt: guid -> GetTime() of the last look. alertedSpawn:
-- guid -> true once that spawn alerted. alertedAt: key -> GetTime() of the last
-- alert for that rare. held: the sighting waiting for combat to end.
local lookedAt, alertedSpawn, alertedAt = {}, {}, {}
local held

-- ---------------------------------------------------------------------------
-- Sightings
-- ---------------------------------------------------------------------------

-- "rare", npcID for a creature, "treasure", objectID for a game object, from the
-- GUID's type and its sixth field. nil for anything else, a player included.
local function ParseGUID(guid)
	if IsSecret(guid) or not guid then
		return nil
	end
	local kind, _, _, _, _, id = strsplit("-", guid)
	id = tonumber(id)
	if not id then
		return nil
	end
	if kind == "Creature" or kind == "Vehicle" then
		return "rare", id
	elseif kind == "GameObject" then
		return "treasure", id
	end
end

local function Key(kind, id)
	return kind .. ":" .. id
end

local Readable = K.IsReadable

-- Where the player is now, for a sighting with no position of its own (a unit
-- on a nameplate or under the cursor is close by).
local function PlayerSpot()
	local mapID, x, y = K.PlayerMapXY()
	if mapID then
		return mapID, x, y
	end
	-- No usable position (missing, secret or 0,0), but the map still names the zone.
	return C_Map.GetBestMapForUnit("player")
end

local function FromVignette(vignetteGUID)
	local info = C_VignetteInfo.GetVignetteInfo(vignetteGUID)
	if not (info and info.isUnique) then
		return nil
	end
	local name, atlas, guid = info.name, info.atlasName, info.objectGUID
	if not (Readable(name) and Readable(atlas) and Readable(guid)) then
		return nil
	end
	-- Vignette atlases are all named so, which tells a find from a plain map icon.
	if not find(atlas, "[Vv]ignette") then
		return nil
	end
	local kind, id = ParseGUID(guid)
	if not kind then
		return nil
	end
	local mapID = C_Map.GetBestMapForUnit("player")
	local pos = mapID and C_VignetteInfo.GetVignettePosition(vignetteGUID, mapID)
	local x, y
	if pos then
		x, y = pos:GetXY()
	end
	return {
		source = "vignette",
		kind = kind,
		id = id,
		guid = guid,
		vignetteGUID = vignetteGUID,
		name = name,
		atlas = atlas,
		dead = info.isDead and true or false,
		mapID = mapID,
		x = x,
		y = y,
	}
end

local function FromUnit(unit, source)
	local classification = UnitClassification(unit)
	if not (Readable(classification) and RARE_CLASSES[classification]) then
		return nil
	end
	local guid = UnitGUID(unit)
	local kind, id = ParseGUID(guid)
	if kind ~= "rare" then
		return nil
	end
	local name = UnitName(unit)
	if not Readable(name) then
		return nil
	end
	local level, dead, canAttack = UnitLevel(unit), UnitIsDead(unit), UnitCanAttack("player", unit)
	-- Kept as a real false for a friendly unit, so the decision can skip it.
	local attackable
	if Readable(canAttack) then
		attackable = canAttack and true or false
	end
	local mapID, x, y = PlayerSpot()
	return {
		source = source,
		unit = unit,
		kind = kind,
		id = id,
		guid = guid,
		name = name,
		classification = classification,
		level = Readable(level) and level or nil,
		dead = Readable(dead) and dead or false,
		attackable = attackable,
		mapID = mapID,
		x = x,
		y = y,
	}
end

-- ---------------------------------------------------------------------------
-- History
-- ---------------------------------------------------------------------------

-- This realm's list. The realm is read when it is needed, since it can be blank
-- while the game loads.
local function History()
	local db = _G.KkthnxUIDB
	if not db then
		return nil
	end
	db.rareHistory = db.rareHistory or {}
	local realm = GetRealmName()
	if not realm or realm == "" then
		realm = "?"
	end
	db.rareHistory[realm] = db.rareHistory[realm] or {}
	return db.rareHistory[realm]
end

local function Trim(list)
	local count, oldestKey, oldestTime = 0, nil, nil
	for key, entry in pairs(list) do
		count = count + 1
		-- Entries saved by an older build could lack last, so read it with a default.
		local last = entry.last or 0
		if not oldestTime or last < oldestTime then
			oldestKey, oldestTime = key, last
		end
	end
	if count > HISTORY_MAX and oldestKey then
		list[oldestKey] = nil
	end
end

-- Remember the sighting. A new spawn (a GUID not counted yet) adds to how many
-- times it has been met. Treasures are not kept, only creatures.
local function Record(s)
	if s.kind ~= "rare" then
		return
	end
	local list = History()
	if not list then
		return
	end
	local key = Key(s.kind, s.id)
	local now = time()
	local entry = list[key]
	if not entry then
		entry = { first = now, last = now, n = 0 }
		list[key] = entry
		Trim(list)
	end
	entry.name = s.name
	entry.last = now
	entry.level = s.level or entry.level
	entry.cls = s.classification or entry.cls
	if s.mapID and s.x then
		entry.map, entry.x, entry.y = s.mapID, s.x, s.y
	end
	if entry.guid ~= s.guid then
		entry.guid = s.guid
		entry.n = entry.n + 1
	end
end

-- The rares seen on a map, for the world map pins.
function Module:RareHistoryFor(mapID)
	local list = History()
	if not list then
		return nil
	end
	local found
	for _, entry in pairs(list) do
		if entry.map == mapID and entry.x then
			found = found or {}
			found[#found + 1] = entry
		end
	end
	return found
end

-- Rares and treasures you asked not to be told about again, account wide, keyed
-- like the history. The value is the name, for the list command.
local function Ignored()
	local db = _G.KkthnxUIDB
	if not db then
		return nil
	end
	db.rareIgnore = db.rareIgnore or {}
	return db.rareIgnore
end

function Module:IgnoreRare(s)
	local list = s and s.id and Ignored()
	if not list then
		return
	end
	list[Key(s.kind, s.id)] = s.name or "?"
	K.Print(L["No more alerts for %s. /kk rares unignore brings them all back."], s.name or "?")
end

-- Grey to you, the way the game greys a quest of that level. Only a sighting
-- that carries a level can be judged, so a vignette is never skipped for it.
local function IsGrey(level)
	if not level or level <= 0 then
		return false
	end
	local range = UnitQuestTrivialLevelRange("player")
	local mine = UnitLevel("player")
	if not (Readable(range) and Readable(mine)) then
		return false
	end
	return mine - level > range
end

-- ---------------------------------------------------------------------------
-- Decide
-- ---------------------------------------------------------------------------

-- alert, hold, record or skip, and why. Reads only the sighting and settings, so
-- every source answers the same way.
local function Decide(s)
	if IsInInstance() then
		return "skip", "instance"
	end
	if s.kind == "treasure" and not C.QoL.RareTreasures then
		return "skip", "treasures off"
	end
	if s.attackable == false then
		return "skip", "friendly"
	end
	local now = GetTime()
	local last = lookedAt[s.guid]
	-- A death is worth recording at once, not after the debounce.
	if last and now - last < DEBOUNCE and not s.dead then
		return "skip", "looked at"
	end
	lookedAt[s.guid] = now
	if s.dead then
		return "record", "dead"
	end
	local ignored = Ignored()
	if ignored and ignored[Key(s.kind, s.id)] then
		return "record", "ignored"
	end
	if C.QoL.RareSkipGrey and IsGrey(s.level) then
		return "record", "grey"
	end
	if alertedSpawn[s.guid] then
		return "record", "spawn alerted"
	end
	local key = Key(s.kind, s.id)
	if alertedAt[key] and now - alertedAt[key] < REALERT then
		return "record", "rare alerted recently"
	end
	if InCombatLockdown() then
		return "hold", "combat"
	end
	return "alert"
end

local function ChatLink(s)
	local icon = s.atlas and format("|A:%s:16:16|a ", s.atlas) or ""
	local link = s.name
	if s.mapID and s.x then
		link = format("|Hworldmap:%d:%d:%d|h[%s (%.1f, %.1f)]|h", s.mapID, s.x * 10000, s.y * 10000, s.name, s.x * 100, s.y * 100)
	end
	K.Print("%s%s", icon, link)
end

local function Alert(s)
	alertedSpawn[s.guid] = true
	alertedAt[Key(s.kind, s.id)] = GetTime()
	local entry = s.kind == "rare" and History() and History()[Key(s.kind, s.id)]
	if Module.ShowRareCard then
		Module:ShowRareCard(s, entry)
	end
	if C.QoL.RareAlertSound then
		PlaySound(_G.SOUNDKIT.RAID_WARNING, "Master")
	end
	if C.QoL.RareAlertChat then
		ChatLink(s)
	end
end

local function Sighting(s)
	if not s then
		return
	end
	-- The rare held for after the fight was just seen dead: no alert for it.
	if s.dead and held and held.guid == s.guid then
		held = nil
	end
	local action = Decide(s)
	if action == "skip" then
		return
	end
	Record(s)
	if action == "alert" then
		Alert(s)
	elseif action == "hold" then
		held = s
	end
end

-- A unit token that shows this GUID now, or nil. UnitTokenFromGUID misses an
-- NPC that only has a nameplate, so the plates are walked too (as the chat
-- bubbles do).
local MAX_PLATES = 40

local function TokenShows(unit, guid)
	local seen = unit and UnitGUID(unit)
	return Readable(seen) and seen == guid
end

local function UnitFor(guid, hint)
	if TokenShows(hint, guid) then
		return hint
	end
	local unit = UnitTokenFromGUID and UnitTokenFromGUID(guid)
	if Readable(unit) then
		return unit
	end
	for i = 1, MAX_PLATES do
		local plate = "nameplate" .. i
		if TokenShows(plate, guid) then
			return plate
		end
	end
end

-- The vignette info for a GUID, its own vignette first, else any on the map.
local function VignetteFor(guid, vignetteGUID)
	local info = vignetteGUID and C_VignetteInfo.GetVignetteInfo(vignetteGUID)
	if info then
		return info
	end
	for _, id in ipairs(C_VignetteInfo.GetVignettes and C_VignetteInfo.GetVignettes() or {}) do
		info = Readable(id) and C_VignetteInfo.GetVignetteInfo(id)
		if info and Readable(info.objectGUID) and info.objectGUID == guid then
			return info
		end
	end
end

-- Whether the held rare is still worth an alert: alive on a unit you can see,
-- else alive on a vignette. Found on neither, it is a corpse (a dead NPC loses
-- its nameplate) or it has gone out of sight, and an alert for either would
-- send you to nothing. A secret death state is taken as alive.
local function StillAlive(s)
	local unit = UnitFor(s.guid, s.unit)
	if unit then
		local dead = UnitIsDead(unit)
		return not (Readable(dead) and dead)
	end
	local info = VignetteFor(s.guid, s.vignetteGUID)
	return info ~= nil and not info.isDead
end

-- A held alert shows once the fight is over, unless the rare died in it.
local function ReleaseHeld()
	local s = held
	held = nil
	if not s or alertedSpawn[s.guid] then
		return
	end
	if StillAlive(s) then
		Alert(s)
	end
end

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------

local function Ago(seconds)
	if seconds < 3600 then
		return format(L["%dm ago"], seconds / 60)
	elseif seconds < 172800 then
		return format(L["%dh ago"], seconds / 3600)
	end
	return format(L["%dd ago"], seconds / 86400)
end
Module.RareAgo = Ago

-- A made-up rare a short way east of the player, to check the card's look. It
-- goes straight to the card, so nothing is recorded and no alert is spent.
local function TestCard()
	if not Module.ShowRareCard then
		return
	end
	local mapID, x, y = K.PlayerMapXY()
	if x then
		x = math.min(x + 0.01, 1)
	else
		mapID = C_Map.GetBestMapForUnit("player")
	end
	local s = {
		kind = "rare",
		name = L["Test Rare"],
		classification = "rareelite",
		level = UnitLevel("player"),
		mapID = mapID,
		x = x,
		y = y,
	}
	-- With a creature targeted the card wears its face, to check the portrait.
	-- No id otherwise, so a right-click on the sample ignores nothing.
	local guid = UnitGUID("target")
	local kind, id = ParseGUID(guid)
	if kind == "rare" then
		s.unit, s.guid, s.id = "target", guid, id
		s.name = UnitName("target") or s.name
	end
	Module:ShowRareCard(s, { n = 3, first = time() - 7200 })
end

-- /kk rares lists the newest sightings, /kk rares clear forgets this realm's,
-- /kk rares test shows a sample card, /kk rares ignored lists the rares you
-- right-clicked away and /kk rares unignore turns them all back on.
function Module:RareCommand(arg)
	if arg == "test" then
		TestCard()
		return
	end
	local list = History()
	if not list then
		return
	end
	if arg == "clear" then
		wipe(list)
		K.Print(L["Rare history cleared for this realm."])
		return
	end
	if arg == "ignored" or arg == "unignore" then
		local ignored = Ignored() or {}
		local names = {}
		for _, name in pairs(ignored) do
			names[#names + 1] = name
		end
		if arg == "unignore" then
			wipe(ignored)
			K.Print(L["Alerts are back on for every ignored rare (%d)."], #names)
		elseif #names == 0 then
			K.Print(L["No rares are ignored. Right-click a rare alert card to ignore one."])
		else
			table.sort(names)
			K.Print(L["Ignored rares: %s"], table.concat(names, ", "))
		end
		return
	end
	local sorted = {}
	for _, entry in pairs(list) do
		-- An older build could save an entry without these.
		if entry.name and entry.last then
			sorted[#sorted + 1] = entry
		end
	end
	if #sorted == 0 then
		K.Print(L["No rares seen yet on this realm."])
		return
	end
	table.sort(sorted, function(a, b)
		return (a.last or 0) > (b.last or 0)
	end)
	local now = time()
	K.Print(format(L["%d rares seen on this realm, newest first:"], #sorted))
	for i = 1, math.min(10, #sorted) do
		local entry = sorted[i]
		local where = entry.map and C_Map.GetMapInfo(entry.map)
		K.Print(format("  %s, %s, %s (%d)", entry.name, where and where.name or "?", Ago(now - entry.last), entry.n or 1))
	end
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

function Module:SetupRareAlert()
	if self.CreateRareCard then
		self:CreateRareCard()
	end
	K.SetMoverEnabled("RareCard", true)

	self:RegisterEvent("VIGNETTE_MINIMAP_UPDATED", function(_, _, vignetteGUID, onMinimap)
		if onMinimap and Readable(vignetteGUID) then
			Sighting(FromVignette(vignetteGUID))
		end
	end)
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED", function(_, _, unit)
		Sighting(FromUnit(unit, "nameplate"))
	end)
	self:RegisterEvent("PLAYER_TARGET_CHANGED", function()
		Sighting(FromUnit("target", "target"))
	end)
	self:RegisterEvent("UPDATE_MOUSEOVER_UNIT", function()
		Sighting(FromUnit("mouseover", "mouseover"))
	end)
	self:RegisterEvent("PLAYER_REGEN_ENABLED", ReleaseHeld)
	-- A new zone starts the session state over, so a rare met again later alerts.
	self:RegisterEvent("LOADING_SCREEN_DISABLED", function()
		wipe(lookedAt)
		wipe(alertedSpawn)
		held = nil
	end)
end

function Module:StopRareAlert()
	-- No zone change is heard while off, so the session starts over here.
	wipe(lookedAt)
	wipe(alertedSpawn)
	held = nil
	if self.HideRareCard then
		self:HideRareCard()
	end
	K.SetMoverEnabled("RareCard", false)
end
