-- Nameplate options applied without a reload (Module:ApplySettings): a built
-- plate takes on new sizes, parts and colors, a drag is merged into one pass,
-- combat puts it off, and the options that still need a reload stay as built.
local env = sandbox.env

-- A fake frame answers any unknown capitalized key with a function. Parts a
-- plate may not have yet have to read as nil instead.
local PARTS = {}
for _, key in ipairs({
	"Health",
	"HealthText",
	"ExecuteTint",
	"ExecuteMark",
	"KKUI_Shadow",
	"Name",
	"NameStrip",
	"NameHover",
	"NameSelect",
	"NameShadow",
	"GuildName",
	"Castbar",
	"IconHolder",
	"Shield",
	"Text",
	"Time",
	"TargetText",
	"Classification",
	"QuestIcon",
	"QuestCount",
	"QuestHolder",
	"ClassIcon",
	"PrivateAuras",
	"KKUI_Debuffs",
	"KKUI_Buffs",
	"KKUI_CrowdControl",
	"KKUIAuras",
	"Power",
	"MinionBadge",
	"TargetArrows",
	"PostUpdate",
	"ForceUpdate",
	"KKUI_SoftIcon",
	"RaidTargetIndicator",
}) do
	PARTS[key] = true
end
sandbox.frameIndexNil = {}
sandbox.frameIndex = function(_, key)
	if PARTS[key] then
		return sandbox.frameIndexNil
	end
end

local cvars, cvarWrites = {}, {}
env.GetCVar = function(name)
	return cvars[name]
end
env.SetCVar = function(name, value)
	cvars[name] = tostring(value)
	cvarWrites[#cvarWrites + 1] = name
end
env.IsInInstance = function()
	return false
end
env.IsInGroup = function()
	return false
end
env.UnitCanAttack = function()
	return true
end
local reaction = 2
env.UnitReaction = function()
	return reaction
end
env.UnitIsPlayer = function()
	return false
end
env.AuraUtil = { AuraFilters = { CrowdControl = "CROWD_CONTROL", Dispellable = "DISPELLABLE" } }
env.C_UnitAuras = { AddPrivateAuraAnchor = function() end }
env.C_NamePlate = { GetNamePlateForUnit = function() end }
env.UnitHealthPercent = function()
	return 0
end
local points
env.Enum = { LuaCurveType = { Linear = 1 }, PowerType = { ComboPoints = 4 } }
env.C_CurveUtil = {
	CreateCurve = function()
		points = {}
		return {
			SetType = function() end,
			AddPoint = function(_, x)
				points[#points + 1] = x
			end,
		}
	end,
}

local group = { on = false, roles = {}, threat = {} }
env.IsInGroup = function()
	return group.on
end
env.IsInRaid = function()
	return false
end
env.UnitExists = function(unit)
	return unit == "party1" or unit == "party2" or not unit:find("^party")
end
env.UnitGroupRolesAssigned = function(unit)
	return group.roles[unit] or "NONE"
end
env.GetPartyAssignment = function()
	return false
end
env.UnitThreatSituation = function(unit)
	return group.threat[unit]
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
local db = C.Nameplate
K.Class = "MAGE"

-- Just enough oUF: a driver that keeps its size, and the tag tables.
local driver = { sets = 0, SetRemovedCallback = function() end }
function driver:SetAddedCallback(fn)
	self.added = fn
end
function driver:SetSize(w, h)
	self.sets, self.plateWidth, self.plateHeight = self.sets + 1, w, h
end
K.oUF = {
	objects = {},
	Tags = { Methods = {}, Events = {} },
	colors = { class = {}, reaction = {} },
	RegisterStyle = function() end,
	SetActiveStyle = function() end,
	SpawnNamePlates = function()
		return driver
	end,
}

-- The aura container, with the client's own calls written down.
local calls = {}
local trackedRows = 0
K.TrackAuraContainer = function()
	trackedRows = trackedRows + 1
end
K.CreateAuraContainer = function(parent, opts)
	local container = sandbox.newFrame(sandbox, "AuraContainer", nil, parent)
	container.__kkuiOpts = opts
	container:SetPoint(unpack(opts.point))
	container.SetFlowLayoutMaximumLineSize = function(self, size)
		self.line = size
	end
	container.SetAuraGroupLayout = function(_, key, layout)
		calls[key .. ".spacing"] = layout.elementSpacing
		calls[key .. ".width"] = layout.elementWidth
	end
	container.SetAuraGroupMaxFrameCount = function(_, key, limit)
		calls[key .. ".max"] = limit
	end
	return container
end

sandbox:load("Modules/Nameplates/Core.lua")
sandbox:load("Modules/Nameplates/Quest.lua")
sandbox:load("Modules/Nameplates/Castbar.lua")
sandbox:load("Modules/Nameplates/Auras.lua")
sandbox:load("Modules/Nameplates/Style.lua")
sandbox:load("Modules/Nameplates/Extras.lua")
sandbox:load("Modules/Nameplates/TargetArrows.lua")
local NP = sandbox:module("Nameplates")

local moduleEvents = {}
NP.RegisterEvent = function(_, event)
	moduleEvents[event] = true
end
NP.UnregisterEvent = function(_, event)
	moduleEvents[event] = nil
end

NP:ApplySettings()
check(not K.IsCoalescePending("Nameplates.Settings"), "with nameplates off there is nothing to apply")
local blizzardDriver = { UpdateNamePlateSize = function() end }
function blizzardDriver:UpdateNamePlateOptions()
	self:UpdateNamePlateSize()
end
env.NamePlateDriverFrame = blizzardDriver
NP:OnEnable()
check(driver.plateWidth == db.Width, "the click area is sized at login")
driver.sets = 0
blizzardDriver:UpdateNamePlateOptions()
check(driver.sets == 1, "our size goes back once after Blizzard's options pass")
blizzardDriver:UpdateNamePlateSize()
check(driver.sets == 2, "and after a pass that only writes the size")

-- A plate the way the driver hands it to the style, or a test plate.
local function NewPlate(hidden, preview)
	local plate = sandbox.newFrame(sandbox, "Button")
	plate.isNamePlate, plate.unit = not preview, "nameplate1"
	plate.__shown = not hidden
	plate.elements, plate.tags, plate.forced, plate.tagged = {}, {}, 0, 0
	plate.Tag = function(self, text, tag)
		self.tags[text] = tag
	end
	plate.Untag = function(self, text)
		self.tags[text] = nil
	end
	plate.UpdateTags = function(self)
		self.tagged = self.tagged + 1
	end
	plate.IsElementEnabled = function(self, name)
		return self.elements[name]
	end
	plate.EnableElement = function(self, name)
		self.elements[name] = true
		self[name].ForceUpdate = function() end
	end
	plate.DisableElement = function(self, name)
		self.elements[name] = nil
	end
	plate.handlers = {}
	local register = plate.RegisterEvent
	plate.RegisterEvent = function(self, event, fn)
		self.handlers[event] = fn
		return register(self, event, fn)
	end
	NP.Style(plate)
	plate.RegisterEvent = nil
	plate.Health.__owner = plate
	plate.Health.ForceUpdate = function(health)
		plate.forced = plate.forced + 1
		health:PostUpdate(plate.unit)
	end
	if plate.Power then
		plate.elements.Power = true
	end
	K.oUF.objects[#K.oUF.objects + 1] = plate
	return plate
end

local function Apply()
	NP:ApplySettings()
	sandbox:runTimers()
end

local function Y(region)
	return (select(5, region:GetPoint(1)))
end

local plate = NewPlate()
plate.Health:ForceUpdate()
check(plate.KKUI_Debuffs and not plate.KKUI_Buffs and not plate.KKUI_CrowdControl, "the first enemy builds the debuffs at once")
plate.Health:ForceUpdate()
sandbox:runTimers()
local debuffs, cc = plate.KKUI_Debuffs, plate.KKUI_CrowdControl
check(cc, "and the other rows right after")
local before = trackedRows
plate.Health:ForceUpdate()
sandbox:runTimers()
check(trackedRows == before, "each only once")

-- Three enemies in one frame: one row each frame, the debuffs of all three first.
do
	local pack = { NewPlate(), NewPlate(), NewPlate() }
	local function Built(row)
		local count = 0
		for i = 1, 3 do
			count = count + (pack[i][row] and 1 or 0)
		end
		return count
	end
	sandbox.clock = sandbox.clock + 1
	for i = 1, 3 do
		pack[i].Health:ForceUpdate()
	end
	check(Built("KKUI_Debuffs") == 1, "a pack builds one debuff row at once, got " .. Built("KKUI_Debuffs"))
	local order = {}
	while #sandbox.timers > 0 and #order < 30 do
		local had = Built("KKUI_Debuffs") + Built("KKUI_CrowdControl") + Built("KKUI_Buffs")
		sandbox.clock = sandbox.clock + 0.01
		table.remove(sandbox.timers, 1)()
		local has = Built("KKUI_Debuffs") + Built("KKUI_CrowdControl") + Built("KKUI_Buffs")
		check(has - had <= 1, "never two rows in one frame")
		order[#order + 1] = Built("KKUI_Debuffs")
	end
	check(order[2] == 3, "the debuffs of the whole pack come before the other rows")
	check(Built("KKUI_CrowdControl") == 3, "and every plate gets all of its rows")

	-- Same frame as a build: the next plate waits. One that left is passed over,
	-- and builds at once for its next enemy.
	local first, left = NewPlate(), NewPlate()
	sandbox.clock = sandbox.clock + 1
	first.Health:ForceUpdate()
	left.Health:ForceUpdate()
	check(first.KKUI_Debuffs and not left.KKUI_Debuffs, "one build in a frame")
	left.__gone = true
	sandbox:runTimers()
	check(first.KKUI_CrowdControl and not left.KKUI_Debuffs, "a plate that left builds nothing")
	left.__gone = nil
	sandbox.clock = sandbox.clock + 1
	left.Health:ForceUpdate()
	check(left.KKUI_Debuffs, "and has its debuffs at once when it is back")
	sandbox:runTimers()
	check(left.KKUI_CrowdControl, "with the rest after")
end
check(plate.HealthText and plate.Classification and not plate.Power and not plate.ExecuteTint, "parts follow the defaults")
local oldText, oldIcon = plate.HealthText, plate.Classification

-- Sizes

local pooled = NewPlate(true)
plate.forced, pooled.forced, driver.sets = 0, 0, 0
for width = 160, 200, 2 do
	db.Width = width
	NP:ApplySettings()
end
check(plate.forced == 0, "a drag does not touch the plates on every step")
db.Height, db.NameSize, db.CastbarHeight = 20, 16, 22
sandbox:runTimers()
check(plate.forced == 1 and driver.sets == 1, "the whole drag is one pass")
check(plate.tagged == 1, "and its texts are read again")
check(pooled.forced == 0, "a pooled plate is not repainted")
check(plate.Health:GetWidth() == 200 and plate.Health:GetHeight() == 20, "the bar is resized")
check(pooled.Health:GetWidth() == 200, "so is the one on a pooled plate")
check(driver.plateWidth == 200 and driver.plateHeight == 44, "and the click area with it")
check(plate.NameStrip.Holder:GetHeight() == 22, "the name strip follows the name size")
check(plate.Castbar:GetHeight() == 22 and plate.Castbar.IconHolder:GetWidth() == 22, "the castbar and its icon are resized")
check(plate.Castbar.TargetText:GetWidth() == 200, "the cast target line follows the width")
check(plate.Classification:GetWidth() == 22 and plate.QuestIcon:GetWidth() == 24, "the icons follow the name size")
check(Y(debuffs) == 16 + 32, "the debuffs move up for a larger name")
check(plate.HealthText == oldText and plate.Classification == oldIcon, "nothing is built twice")
check(NewPlate().Health:GetWidth() == 200, "a plate made later has the new size")

Apply()
check(driver.sets == 1, "the plate size is only written when it changed")

-- Parts on and off

db.ShowHealthText, db.ShowClassification, db.ShowPower, db.ExecuteRange = false, false, true, 20
local ccX = select(4, cc:GetPoint(1))
Apply()
check(plate.HealthText == nil and not oldText:IsShown() and plate.tags[oldText] == nil, "health text goes, tag and all")
check(plate.Classification == nil and not oldIcon:IsShown(), "the elite icon goes")
check(select(4, cc:GetPoint(1)) > ccX, "and the crowd control icon closes the gap")
check(plate.Power and plate.elements.Power and plate.Power:GetHeight() == 5, "the power bar is built and turned on")
check(plate.ExecuteTint and plate.ExecuteMark:IsShown(), "the execute tint and tick are built")
check(select(4, plate.ExecuteMark:GetPoint(1)) == 40, "the tick sits at 20 percent of the bar")
check(points and points[2] == 0.2, "the curve uses the range")

local power, tint = plate.Power, plate.ExecuteTint
db.ShowHealthText, db.ShowClassification, db.ShowPower, db.ExecuteRange = true, true, false, 35
Apply()
check(plate.HealthText == oldText and oldText:IsShown() and plate.tags[oldText], "health text comes back as the same text")
check(plate.Classification == oldIcon, "so does the elite icon")
check(not plate.elements.Power, "the power bar is turned off")
check(points[2] == 0.35 and plate.ExecuteTint == tint, "a new range makes a new curve, not a new tint")
db.ExecuteRange, db.ShowPower = 0, true
Apply()
check(not plate.ExecuteMark:IsShown() and plate.ExecuteTint:GetAlpha() == 0, "range zero hides both")
check(plate.Power == power and plate.elements.Power, "the power bar is reused")

db.TotemBadges, db.MinionBadges, db.BadgeSize = true, false, 33
Apply()
check(plate.MinionBadge:GetWidth() == 33, "the badge size is live")

-- Aura rows

db.AuraSpacing, db.MaxAuras, db.DebuffAlign, db.PrivateAuraSize = 2, 7, "Centre", 40
Apply()
check(calls["npdebuffs.spacing"] == 2 and calls["npdebuffs.max"] == 7, "spacing and count reach the client")
check(calls["npdebuffs.width"] == 26 and debuffs.line == 7 * 28, "seven debuffs of 26 fit across 200")
check(debuffs:GetPoint(1) == "BOTTOM" and debuffs:GetNumPoints() == 1, "the row is centred")
check(plate.PrivateAuras.size == 40 and plate.PrivateAuras:GetHeight() == 40, "private auras are resized")

-- The icon size and the groups need a reload, so the layout keeps to what is built.
calls = {}
local y = Y(plate.PrivateAuras)
db.AuraSize, db.ShowDebuffs, db.OnlyMyDebuffs = 40, false, false
Apply()
check(Y(plate.PrivateAuras) == y and next(calls) == nil, "a switch waiting for a reload moves nothing")
local late = NewPlate()
late.Health:ForceUpdate()
check(late.KKUI_Debuffs and late.KKUI_Debuffs.__kkuiOpts.size == 26, "and a later plate matches the rest until then")

-- Colors, events, console variables

db.ClassColor, db.ThreatColor, db.ThreatHealthColor = false, false, false
Apply()
check(plate.Health.colorClass == false, "class colour is handed to the bar")
check(not plate.__events.UNIT_THREAT_LIST_UPDATE, "no threat option, no threat event")
db.ThreatHealthColor = true
Apply()
check(plate.__events.UNIT_THREAT_LIST_UPDATE and plate.__repaintOnTarget, "threat colour brings its events back")

-- A mob on the other tank gets its own color, a loose one stays red.
do
	local isTank, painted = K.PlayerIsTank, nil
	K.PlayerIsTank = function()
		return true
	end
	local health = {
		__owner = plate,
		SetStatusBarColor = function(_, r)
			painted = r
		end,
	}
	local function OffTank()
		painted = nil
		plate.Health.PostUpdateColor(health, "nameplate1")
		return painted == 0.3
	end
	group.on, group.roles.party2 = true, "TANK"
	group.threat = { player = 0, party2 = 3 }
	check(OffTank(), "a mob the other tank holds is calm (got " .. tostring(painted) .. ")")
	group.threat = { player = 0, party1 = 3, party2 = 0 }
	check(not OffTank() and painted, "one on a damage dealer is not")
	group.roles.party1 = "TANK"
	check(not OffTank(), "the tanks are remembered")
	NP.ForgetGroupTanks()
	check(OffTank(), "until the group changes")
	group.on, K.PlayerIsTank = false, isTank
end

check(not moduleEvents.PLAYER_FOCUS_CHANGED, "focus is not watched by default")
db.FocusHighlight = true
Apply()
check(moduleEvents.PLAYER_FOCUS_CHANGED, "Focus Color starts watching it")
db.FocusHighlight = false
Apply()
check(not moduleEvents.PLAYER_FOCUS_CHANGED, "and stops")

db.NonTargetAlpha, db.MaxDistance = 0.5, 80
Apply()
check(cvars.nameplateNotSelectedAlpha == "0.5" and cvars.nameplateMaxDistance == "80", "opacity and distance are written")
cvarWrites = {}
Apply()
check(#cvarWrites == 0, "and not written again when nothing changed")

-- Combat

sandbox.inCombat = true
db.Width, plate.forced = 120, 0
Apply()
check(plate.Health:GetWidth() == 200 and plate.forced == 0, "nothing is touched in combat")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(plate.Health:GetWidth() == 120 and driver.plateWidth == 120, "it is applied when the fight ends")

-- Test plates

-- The unit frame test mode draws the stand-in icons. Here it only makes them.
local UF = K:NewModule("UnitFrames")
local made = 0
UF.ClearPreview = function() end
UF.PreviewFrame = function(frame)
	local row = frame.KKUI_Debuffs
	if row.__kkuiFakes then
		for _, fake in ipairs(row.__kkuiFakes) do
			fake:Show()
		end
		return
	end
	row.__kkuiFakes = {}
	local total = 0
	for _, slot in ipairs(row.__kkuiOpts.slots) do
		total = total + slot.max
	end
	for i = 1, math.min(total, row.__kkuiOpts.perRow * 2) do
		made = made + 1
		row.__kkuiFakes[i] = sandbox.newFrame(sandbox, "Frame", nil, row)
	end
end
local spawned = {}
K.oUF.Spawn = function()
	local test = NewPlate(false, true)
	test.UpdateAllElements = function() end
	test.Untag = function(self, text)
		self.untagged = text
	end
	spawned[#spawned + 1] = test
	return test
end
K.Print = function() end
sandbox:load("Modules/Nameplates/Preview.lua")

db.Width, db.MaxAuras, db.AuraSpacing, db.DebuffAlign = 200, 5, 4, "Left"
NP:TogglePreview()
local row = spawned[1].KKUI_Debuffs
local first = made
check(#spawned == 4 and first > 0, "four test plates come up")
check(spawned[1].HealthText and spawned[1].untagged == spawned[1].HealthText, "your own health does not write over the sample text")

local function Shown()
	local n = 0
	for _, fake in ipairs(row.__kkuiFakes) do
		n = n + (fake:IsShown() and 1 or 0)
	end
	return n
end
local before = Shown()
db.Width, db.MaxAuras, db.AuraSpacing = 180, 3, 10
Apply()
check(spawned[1]:GetWidth() == 180, "the test plates are resized")
check(made == first and Shown() == before - 2, "fewer debuffs hide icons and make none")
check(select(4, row.__kkuiFakes[2]:GetPoint(1)) == 36, "the icons take the new spacing")
db.MaxAuras = 5
Apply()
check(made == first and Shown() == before, "and the same icons come back")
db.DebuffAlign = "Centre"
Apply()
check(row.__kkuiFakes[1]:GetPoint(1) == "BOTTOM" and select(4, row.__kkuiFakes[1]:GetPoint(1)) == -72, "a centred row grows from its middle")
db.MaxAuras = 10
Apply()
check(made > first and Shown() == #row.__kkuiFakes, "a longer row gets the icons it lacks")

-- The cast bar element takes Blizzard's own cast bars off screen for a "player"
-- frame, unless the frame counts as a child.
check(spawned[1].isChild == true, "the test plates leave Blizzard's cast bars alone")
check(not plate.isChild, "a real plate is not marked")

-- A unit that changes sides

db.FriendlyNameOnly, db.TotemBadges, db.MinionBadges = true, false, false
K.UnitReactionIndex = function()
	return reaction
end
reaction = 4
local mob = NewPlate()
local casts = 0
mob.elements.Castbar = true
mob.Castbar.ForceUpdate = function()
	casts = casts + 1
end
mob.Health:ForceUpdate()
mob.handlers.UNIT_FLAGS(mob, "UNIT_FLAGS", "nameplate1")
mob.forced, mob.tagged, casts = 0, 0, 0
mob.handlers.UNIT_FLAGS(mob, "UNIT_FLAGS", "nameplate1")
check(mob.forced == 0 and mob.tagged == 0, "a flag change on the same side costs no full pass")
reaction = 2
mob.handlers.UNIT_FLAGS(mob, "UNIT_FLAGS", "nameplate1")
check(mob.tagged == 1, "a mob that turns hostile gets its name coloured again")
check(casts == 0, "a bar that was there all along is not started over")

reaction = 5
mob.handlers.UNIT_FACTION(mob, "UNIT_FACTION", "nameplate1")
check(mob.__nameOnly and casts == 0, "a friendly unit is a name only")
reaction = 2
mob.handlers.UNIT_FACTION(mob, "UNIT_FACTION", "nameplate1")
check(not mob.__nameOnly and casts == 1, "a cast already running gets its bar when the unit turns hostile")
reaction = 5
mob.handlers.UNIT_FLAGS(mob, "UNIT_FLAGS", "nameplate1")
reaction = 2
mob.handlers.UNIT_FLAGS(mob, "UNIT_FLAGS", "nameplate1")
check(casts == 2, "the same when only the flags event says so")

-- Health can be the first to notice, and the switch can be turned off mid cast.
reaction = 5
mob.Health:ForceUpdate()
reaction = 2
mob.Health:ForceUpdate()
check(casts == 3, "and when a health event comes before either")

-- The plate goes on to another unit.
reaction = 4
driver.added(mob, "NAME_PLATE_UNIT_ADDED", "nameplate1")
mob.tagged = 0
mob.handlers.UNIT_FLAGS(mob, "UNIT_FLAGS", "nameplate1")
check(mob.tagged == 0, "a reused plate starts with its new unit's side")
reaction = 2
mob.handlers.UNIT_FLAGS(mob, "UNIT_FLAGS", "nameplate1")
check(mob.tagged == 1, "and colours the name again when that one turns hostile")
reaction = 4
mob.handlers.UNIT_FACTION(mob, "UNIT_FACTION", "nameplate1")
reaction, mob.tagged = 2, 0
mob.handlers.UNIT_FLAGS(mob, "UNIT_FLAGS", "nameplate1")
check(mob.tagged == 1, "also after a faction event in between")

-- Click area

local base = sandbox.newFrame(sandbox, "Frame")
local area, unitToken, allowed, writes = "ours", "nameplate1", true, 0
base.CanChangeHitTestPoints = function()
	return allowed
end
base.ClearAllHitTestPoints = function()
	area = nil
end
base.SetAllHitTestPoints = function(_, frame)
	area, writes = frame, writes + 1
end
local blizzard = { SoftTargetFrame = false }
function blizzard:GetNamePlateFrame()
	return base
end
function blizzard:UpdateHitTestArea()
	area = "blizzard"
end
base.UnitFrame, base.unitFrame = blizzard, mob
mob.__parent = base
mob.GetParent = function()
	return base
end
mob.GetAttribute = function(_, name)
	return name == "unit" and unitToken or nil
end
driver.added(mob, "NAME_PLATE_UNIT_ADDED", "nameplate1")
driver.added(mob, "NAME_PLATE_UNIT_ADDED", "nameplate1")
blizzard:UpdateHitTestArea()
check(writes == 1, "a plate used again is hooked only once")
check(area == mob, "Blizzard's own layout pass leaves our click area in place")
unitToken = nil
blizzard:UpdateHitTestArea()
check(area == "blizzard", "a plate that is not showing a unit of ours is left alone")
unitToken, blizzard.widgetsOnlyMode = "nameplate1", true
blizzard:UpdateHitTestArea()
check(area == "blizzard", "so is a widget plate")
blizzard.widgetsOnlyMode, allowed = false, false
blizzard:UpdateHitTestArea()
check(area == "blizzard", "nothing is written while the game forbids it")

-- Custom colors

sandbox:runTimers()
env.KkthnxUI[1].GUI = env.KkthnxUI[1].GUI or {}
local source = getfenv(0).io.open("Config/GUI/NameplateColors.lua"):read("*a")
check(source:match("local function ApplyColors%(%).-\nend"):find("ApplySettings", 1, true) ~= nil, "a new custom colour is put on the plates at once")

-- The health text.
do
	local read = K.oUF.Tags.Methods["kkui:nphealth"]
	local cur, max = 1, 4000
	env.UnitHealth = function()
		return cur
	end
	env.UnitHealthMax = function()
		return max
	end
	-- The addon's own shortening, as on the unit frames, not the client's.
	env.AbbreviateNumbers = function()
		return "client"
	end
	K.AbbreviateNumbers = tostring
	sandbox:load("Modules/Nameplates/Style.lua")
	read = K.oUF.Tags.Methods["kkui:nphealth"]
	check(read("nameplate1") == "1%", "a living unit never reads 0%, got " .. read("nameplate1"))
	cur = 1000
	check(read("nameplate1") == "25%", "percent is the default")
	db.HealthFormat = "Current"
	check(read("nameplate1") == "1000", "or the number")
	db.HealthFormat = "Both"
	check(read("nameplate1") == "1000 - 25%", "or both")
	cur = max
	check(read("nameplate1") == "", "blank at full health")
	db.HealthTextFull = true
	check(read("nameplate1") == "4000 - 100%", "unless asked for")
	db.HealthFormat, db.HealthTextFull = "Percent", false
end
