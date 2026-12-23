--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Test.lua
	Purpose:
		Config mode. It forces the real frames to show with the player's own data.
		Single frames are pointed at the player with their unit watch forced on. Group
		headers get a negative starting index, so the secure header spawns its full
		set of phantom frames while solo, and each child is forced the same way.

		Leaving it restores every frame. Nothing here runs in combat.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")

local ipairs = ipairs
local math_floor = math.floor
local math_min = math.min
local math_random = math.random
local UnitPower = UnitPower
local type = type
local CreateColor = CreateColor
local CreateFrame = CreateFrame
local hooksecurefunc = hooksecurefunc
local AbbreviateNumbers = K.AbbreviateNumbers
local InCombatLockdown = InCombatLockdown
local RegisterStateDriver = RegisterStateDriver
local RegisterUnitWatch = RegisterUnitWatch
local UnregisterUnitWatch = UnregisterUnitWatch

-- By module key. Boss and arena frames live in numbered lists.
local INDIVIDUAL = { "Player", "Target", "TargetOfTarget", "Pet", "Focus", "FocusTarget" }

-- Header attributes cleared in config mode so the header lays out phantom
-- frames while solo, and restored on the way out.
local GATES = { "showRaid", "showParty", "showSolo" }

-- Stand-in content

-- Blizzard draws the aura rows, and castbars only exist during a cast, so a
-- forced frame would show neither. These are fakes at the same sizes and
-- anchors, which never touch a real aura or cast.

local FAKE_ICONS = {
	"Interface\\Icons\\Spell_Holy_PowerWordShield",
	"Interface\\Icons\\Spell_Nature_Rejuvenation",
	"Interface\\Icons\\Spell_Shadow_ShadowWordPain",
	"Interface\\Icons\\Spell_Fire_FlameBolt",
	"Interface\\Icons\\Spell_Frost_FrostBolt02",
	"Interface\\Icons\\Spell_Holy_Renew",
	"Interface\\Icons\\Spell_Nature_Regeneration",
	"Interface\\Icons\\Spell_Shadow_CurseOfTounges",
}
-- Magic, curse, poison, disease, then an undispellable one.
local FAKE_DISPEL = { { 0.2, 0.6, 1 }, { 0.6, 0, 1 }, { 0, 0.6, 0 }, { 0.6, 0.4, 0 }, { 0.8, 0, 0 } }

local fakeIndex = 0

local function NewFakeAura(host, size, harmful, i, shadow)
	local button = CreateFrame("Frame", nil, host)
	button:SetSize(size, size)
	local c = FAKE_DISPEL[(i - 1) % #FAKE_DISPEL + 1]
	if shadow then
		-- Nameplate icons wear the soft shadow, tinted by dispel school. A debuff
		-- with no school keeps the plain black one.
		K.CreateShadow(button, 3)
		if harmful and i % #FAKE_DISPEL ~= 0 then
			K.SetShadowColor(button, c[1], c[2], c[3], 1)
		end
	else
		K.CreateBorder(button)
		local border = button.KKUI_Border
		if harmful and border then
			K.PrepareEngineTint(border)
			for _, part in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT", "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
				if border[part] then
					border[part]:SetVertexColor(c[1], c[2], c[3], 1)
				end
			end
		end
	end
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:SetTexture(FAKE_ICONS[(i - 1) % #FAKE_ICONS + 1])
	local count = K.AuraIconText(button, size)
	count:SetPoint("BOTTOMRIGHT", 2, -1)
	count:SetText(i % 3 == 0 and (i % 5 + 2) or "")
	local time = K.AuraIconText(button, size)
	time:SetPoint("CENTER", 0, 0)
	time:SetText(i % 2 == 0 and (i * 7) or "")
	button.size, button.Count, button.Time = size, count, time
	return button
end

-- As the flow layout does: from the anchor corner along the horizontal growth,
-- wrapping to the vertical growth after perRow.
local function PreviewContainer(container)
	local opts = container.__kkuiOpts
	if not opts then
		return
	end
	local size, spacing = opts.size or 26, opts.spacing or 6
	local perRow = opts.perRow or 8
	local total = 0
	for _, slot in ipairs(opts.slots or {}) do
		total = total + (slot.max or 8)
	end
	local count = math_min(total, perRow * 2)
	if count < 1 then
		return
	end

	-- The ones already made are used again, so a size or count can be dragged with
	-- the preview up.
	local fakes = container.__kkuiFakes
	if not fakes then
		fakes = {}
		container.__kkuiFakes = fakes
	end
	local first = opts.slots and opts.slots[1]
	local harmful = first and type(first.filter) == "string" and first.filter:find("HARMFUL", 1, true) ~= nil
	local stepX = (size + spacing) * (opts.growthH == "Left" and -1 or 1)
	local stepY = (size + spacing) * (opts.growthV == "Up" and 1 or -1)
	local anchor = opts.anchorPoint or "TOPLEFT"
	-- A centered row is anchored by its middle. Like the live container, a short
	-- wrapped line starts at the left edge of the full line above it.
	local lineLength = math_min(count, perRow)
	local parent = container:GetParent()
	local level = (parent and parent:GetFrameLevel() or 1) + 12
	for i = 1, count do
		local fake = fakes[i]
		if not fake then
			fake = NewFakeAura(container, size, harmful, i, opts.shadow)
			fakes[i] = fake
		elseif fake.size ~= size then
			fake.size = size
			fake:SetSize(size, size)
			K.ResizeAuraIconText(fake.Count, size)
			K.ResizeAuraIconText(fake.Time, size)
		end
		local column, line = (i - 1) % perRow, math_floor((i - 1) / perRow)
		fake:ClearAllPoints()
		if opts.centered then
			fake:SetPoint("BOTTOM", container, "BOTTOM", (column - (lineLength - 1) / 2) * (size + spacing), line * stepY)
		else
			fake:SetPoint(anchor, container, anchor, column * stepX, line * stepY)
		end
		fake:SetFrameLevel(level)
		fake:SetIgnoreParentAlpha(true)
		fake:Show()
	end
	for i = count + 1, #fakes do
		fakes[i]:Hide()
	end
	-- The real icons sit below and are hidden, so the two never double up.
	container:SetAlpha(0)
	container.__kkuiFakesShown = true
end

local function ClearContainer(container)
	if not container.__kkuiFakesShown then
		return
	end
	container.__kkuiFakesShown = nil
	container:SetAlpha(1)
	for _, fake in ipairs(container.__kkuiFakes or {}) do
		fake:Hide()
	end
end

-- oUF's OnUpdate hides a bar with no cast in progress, so it is held off while
-- the stand-in is shown.
local function ReleaseCast(cast)
	cast.__kkuiFake = nil
	if cast.__kkuiHeldUpdate then
		cast:SetScript("OnUpdate", cast.__kkuiHeldUpdate)
		cast.__kkuiHeldUpdate = nil
	end
end

-- A half finished cast, held still. A real cast starting takes over through
-- oUF.
local function PreviewCast(cast, spell)
	if not cast then
		return
	end
	if not cast.__kkuiFake then
		cast.__kkuiHeldUpdate = cast:GetScript("OnUpdate")
		cast:SetScript("OnUpdate", nil)
	end
	if not cast.__kkuiCastHooked and cast.PostCastStart then
		cast.__kkuiCastHooked = true
		hooksecurefunc(cast, "PostCastStart", ReleaseCast)
	end
	cast:SetMinMaxValues(0, 1)
	cast:SetValue(0.6)
	local castColor = K.CastColors.cast
	cast:SetStatusBarColor(castColor[1], castColor[2], castColor[3])
	if cast.Text then
		cast.Text:SetText(spell or "Fake Spell Name")
	end
	if cast.Time then
		cast.Time:SetText("1.2")
	end
	if cast.Icon then
		cast.Icon:SetTexture(FAKE_ICONS[2])
	end
	cast.__kkuiFake = true
	cast:Show()
end

local function ClearCast(cast)
	if cast and cast.__kkuiFake then
		ReleaseCast(cast)
		cast:Hide()
	end
end

-- Percent. A spread of fill levels, so the missing health, percent and current
-- looks all have something to show. Group frames only.
local FAKE_LEVELS = { 100, 73, 45, 18, 88, 60, 32, 96 }
local FAKE_MAX = 58300

local function SampleHealthText(mode, pct)
	local cur = math_floor(FAKE_MAX * pct / 100)
	if mode == "Deficit" then
		return pct >= 100 and "" or ("-" .. AbbreviateNumbers(FAKE_MAX - cur))
	elseif mode == "Percent" then
		return pct .. "%"
	elseif mode == "Current" then
		return AbbreviateNumbers(cur)
	end
	-- No mode of its own, so it follows the shared Health Format.
	local shared = C.Unitframe.HealthFormat
	if shared == "Current" then
		return AbbreviateNumbers(cur)
	elseif shared == "Percent" then
		return pct .. "%"
	end
	return pct >= 100 and AbbreviateNumbers(cur) or (AbbreviateNumbers(cur) .. " - " .. pct .. "%")
end

-- The sample health is kept on the frame, so a new text format can be shown
-- without rolling a new member.
local function PreviewHealthText(frame)
	local health, sample = frame.Health, frame.__kkuiSample
	local text = health and health.__kkuiText
	if text and sample then
		text:SetAlpha(1)
		text:SetText(type(sample) == "string" and sample or SampleHealthText(health.__kkuiMode, sample))
	end
end

-- As the chosen Health Color mode would color a unit of this color at this
-- health.
local function PaintSampleHealth(health, color, pct)
	local mode = C.Unitframe.HealthColor
	if mode == "Dark" then
		-- Neutral in this mode, the class color shows on the power bar.
		Module.FinishHealthColor(health)
		return
	elseif mode == "Gradient" then
		local curve = health.__owner and health.__owner.colors.health:GetCurve()
		color = curve and curve:Evaluate(pct / 100)
	elseif mode ~= "Class" then
		return
	end
	if color then
		health:SetStatusBarColor(color:GetRGB())
		Module.FinishHealthColor(health)
	end
end

-- Random members for the group frames, which all point at the player and would
-- read the same. Names go through the live trimming rules, so Name Length can
-- be judged on long ones.
local FAKE_CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local FAKE_NAMES = {
	"Al",
	"Bob",
	"Thrall",
	"Mograine",
	"Xanthippe",
	"Arthanasius",
	"Lightbringer",
	"Zul'jin",
	"Wolfenstein",
	"Eowyn",
	"Grimtotem",
	"Sylvanas",
	"Jaina",
	"Tyrande",
	"Bartholomew",
	"Kaz",
	"Nightshade",
	"Ironforge",
	"Highmountain",
	"Pyromancer",
}
-- The role a class tends to fill, so the icon and the class mostly agree.
local FAKE_ROLES = { WARRIOR = "TANK", PALADIN = "HEALER", PRIEST = "HEALER", DRUID = "HEALER", SHAMAN = "HEALER" }
local FAKE_DISPEL_COLORS = { { 0.2, 0.6, 1 }, { 0.6, 0, 1 }, { 0, 0.6, 0 }, { 0.6, 0.4, 0 } }
-- Every other class has mana. Hunters use mana on Forever too, focus is only on
-- their pet.
local FAKE_POWER = { WARRIOR = "RAGE", ROGUE = "ENERGY" }

local function Pick(list)
	return list[math_random(#list)]
end

-- Colored by class only when the bar is not already carrying it.
local function PreviewName(frame)
	local name, color = frame.__kkuiSampleName, frame.__kkuiSampleColor
	if not (name and frame.Name) then
		return
	end
	local text
	if frame.style == "KkthnxUI_Boss" then
		text = K.FormatName(name)
		-- With the portrait over the bar the level leads the name, as on a real boss.
		if frame.__kkuiLevelInName then
			text = "|cffff2020??|r " .. text
		end
	else
		text = frame.style == "KkthnxUI_Raid" and K.FormatRaidName(name) or K.FormatPartyName(name)
	end
	if color and C.Unitframe.NameColor and C.Unitframe.HealthColor ~= "Class" then
		text = color:GenerateHexColorMarkup() .. text .. "|r"
	end
	frame.Name:SetText(text)
end

-- A name option redraws every name from its unit, which is the player on all of
-- the preview's frames. This puts the made up ones back.
function Module.RefreshPreviewNames()
	for _, frame in ipairs(Module.all) do
		PreviewName(frame)
	end
end

local function PreviewMember(frame)
	local health = frame.Health
	if not health or (frame.style ~= "KkthnxUI_Party" and frame.style ~= "KkthnxUI_Raid") then
		return
	end
	fakeIndex = fakeIndex + 1

	local class = Pick(FAKE_CLASSES)
	local name = Pick(FAKE_NAMES)
	local color = frame.colors and frame.colors.class and frame.colors.class[class]
	local pct = FAKE_LEVELS[math_random(#FAKE_LEVELS)]
	local roll = math_random(100)
	local dead, offline = roll <= 8, roll > 8 and roll <= 14
	if dead then
		pct = 0
	end

	health:SetMinMaxValues(0, 100)
	health:SetValue(pct)
	PaintSampleHealth(health, color, pct)
	frame.__kkuiSample = dead and DEAD or offline and PLAYER_OFFLINE or pct
	PreviewHealthText(frame)

	frame.__kkuiSampleName, frame.__kkuiSampleColor = name, color
	PreviewName(frame)

	local power = frame.Power
	if power and power:IsShown() then
		-- The Dark health mode moves the class color to the power bar.
		local powers = frame.colors and frame.colors.power
		local pcolor = powers and powers[FAKE_POWER[class] or "MANA"]
		if C.Unitframe.HealthColor == "Dark" then
			pcolor = color or pcolor
		end
		power:SetMinMaxValues(0, 100)
		power:SetValue(FAKE_POWER[class] == "RAGE" and math_random(0, 60) or math_random(30, 100))
		local texture = power:GetStatusBarTexture()
		if pcolor and texture and not texture:GetAtlas() then
			power:SetStatusBarColor(pcolor:GetRGB())
			if power.PostUpdateColor == Module.ShadeBar or power.__shaded then
				Module.ShadeBar(power)
			end
		end
	end

	-- Damage dealers get no icon, as on the live frames.
	local role = FAKE_ROLES[class] or "DAMAGER"
	if fakeIndex == 1 then
		role = "TANK"
	end
	local roleIcon = frame.GroupRoleIndicator
	if roleIcon then
		if role == "TANK" then
			roleIcon:SetAtlas("icons_16x16_tank")
			roleIcon:Show()
		elseif role == "HEALER" then
			roleIcon:SetAtlas("icons_16x16_heal")
			roleIcon:Show()
		else
			roleIcon:Hide()
		end
	end

	-- The first member leads, a few carry a raid marker.
	if frame.LeaderIndicator then
		frame.LeaderIndicator:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
		frame.LeaderIndicator:SetShown(fakeIndex == 1)
	end
	if frame.RaidTargetIndicator and SetRaidTargetIconTexture then
		if math_random(100) <= 30 then
			SetRaidTargetIconTexture(frame.RaidTargetIndicator, math_random(8))
			frame.RaidTargetIndicator:Show()
		else
			frame.RaidTargetIndicator:Hide()
		end
	end

	-- Class on the border, and a dispellable debuff color on a quarter of them.
	frame.__unitColor = color or frame.__unitColor
	if frame.DispelHighlight and math_random(100) <= 25 then
		local c = Pick(FAKE_DISPEL_COLORS)
		frame.__dispelColor = CreateColor(c[1], c[2], c[3])
	end
	Module.RefreshHealthBorder(frame)
end

-- The dots, so their places can be checked for overlap with the role, leader
-- and marker icons.
local function PreviewWatch(frame, on)
	-- Your own buffs would light the dots the game draws, over the samples.
	if frame.KKUI_AuraWatch then
		frame.KKUI_AuraWatch:SetAlpha(on and 0 or 1)
	end
	local watch = frame.AuraWatch
	if not watch or not watch.corners or not Module.GetWatchCorner then
		return
	end
	watch.isPreview = on
	-- Your list, in its colors. A later entry covers one in the same place.
	local colors = {}
	for _, entry in ipairs(on and K.GetAuraWatch() or {}) do
		colors[entry.corner] = entry.color
	end
	for _, corner in ipairs(K.AURA_WATCH_PLACES) do
		local color = colors[corner]
		local button = (color or watch.corners[corner]) and Module.GetWatchCorner(watch, corner)
		if color then
			button.Icon:Hide()
			button.Cooldown:Hide()
			button.Dot:SetVertexColor(color[1], color[2], color[3])
			button.Dot:Show()
			button.Count:SetText("")
			button:Show()
		elseif button then
			button:Hide()
		end
	end
end
Module.PreviewWatch = PreviewWatch

-- Mostly long names, since those are what clip. The level reads as "??".
local FAKE_BOSSES = {
	"Ragnaros",
	"Onyxia",
	"Nefarian",
	"Kel'Thuzad",
	"Illidan Stormrage",
	"Archimonde",
	"Kil'jaeden",
	"Lady Vashj",
	"Gruul the Dragonkiller",
	"Magtheridon",
	"Hakkar the Soulflayer",
	"C'Thun",
	"Prince Malchezaar",
	"High Astromancer Solarian",
	"Lord Marrowgar",
	"Mandokir",
	"Edwin VanCleef",
	"Chromaggus",
	"Vaelastrasz the Corrupt",
	"Patchwerk",
}
local FAKE_BOSS_SPELLS = {
	"Shadow Bolt Volley",
	"Rain of Fire",
	"Cleave",
	"Frost Nova",
	"Mass Fear",
	"Flame Breath",
	"Chain Lightning",
	"Soul Rend",
	"Corrupted Blood",
	"Arcane Explosion",
	"Summon Adds",
}

local function PreviewBoss(frame)
	local health = frame.Health
	if not health or frame.style ~= "KkthnxUI_Boss" then
		return
	end
	local pct = math_random(15, 100)
	health:SetMinMaxValues(0, 100)
	health:SetValue(pct)
	local hostile = frame.colors and frame.colors.reaction and frame.colors.reaction[2]
	PaintSampleHealth(health, hostile, pct)
	local mode = C.Unitframe.HealthColor
	if hostile and (mode == "Class" or mode == "Dark") then
		frame.__unitColor = hostile
		Module.RefreshHealthBorder(frame)
	end
	frame.__kkuiSample = pct
	PreviewHealthText(frame)
	frame.__kkuiSampleName = Pick(FAKE_BOSSES)
	PreviewName(frame)
	if frame.LevelText then
		frame.LevelText:SetText("|cffff2020??|r")
	end
	local power = frame.Power
	if power and power:IsShown() then
		power:SetMinMaxValues(0, 100)
		power:SetValue(math_random(20, 100))
	end
	PreviewCast(frame.Castbar, Pick(FAKE_BOSS_SPELLS))
end

local function PreviewFrame(frame)
	if frame.KKUI_Debuffs then
		PreviewContainer(frame.KKUI_Debuffs)
	end
	if frame.KKUI_Buffs then
		PreviewContainer(frame.KKUI_Buffs)
	end
	if frame.KKUI_CrowdControl then
		PreviewContainer(frame.KKUI_CrowdControl)
	end
	-- PreviewBoss gives those an ability name.
	if frame.style ~= "KkthnxUI_Boss" then
		PreviewCast(frame.Castbar)
	end
	PreviewWatch(frame, true)
	PreviewBoss(frame)
	PreviewMember(frame)
end

local function ClearPreview(frame)
	if frame.KKUI_Debuffs then
		ClearContainer(frame.KKUI_Debuffs)
	end
	if frame.KKUI_Buffs then
		ClearContainer(frame.KKUI_Buffs)
	end
	if frame.KKUI_CrowdControl then
		ClearContainer(frame.KKUI_CrowdControl)
	end
	ClearCast(frame.Castbar)
	PreviewWatch(frame, false)
	frame.__kkuiSample, frame.__kkuiSampleName, frame.__kkuiSampleColor = nil, nil, nil
end

-- A setting changed while the preview is up. The stand-ins follow it, and the
-- made up members stay who they are.
function Module.RefreshPreview(frame)
	for _, key in ipairs({ "KKUI_Debuffs", "KKUI_Buffs" }) do
		local container = frame[key]
		if container and container.__kkuiFakesShown then
			PreviewContainer(container)
		end
	end
	local cast = frame.Castbar
	if cast and cast.__kkuiFake then
		PreviewCast(cast, cast.Text and cast.Text:GetText())
	end
	PreviewHealthText(frame)
	-- The power text reads the player on every sample. Only the text is redrawn,
	-- the bar under it keeps its made up fill.
	local power = frame.Power
	if power and power.__kkuiText and power.PostUpdate and frame.unit then
		power:PostUpdate(frame.unit, UnitPower(frame.unit))
	end
end

-- The nameplate preview draws its stand-ins the same way.
Module.PreviewFrame = PreviewFrame
Module.ClearPreview = ClearPreview

-- Forcing a frame

-- The forced unit watch keeps the frame shown.
local function ForceFrame(frame)
	if not frame or frame.__kkuiForced then
		return
	end
	frame.__kkuiForced = true
	-- Not __realUnit, which is oUF's own and is cleared when it looks at the unit
	-- again, as it does on a loading screen.
	frame.__kkuiSavedUnit = frame.unit
	frame.unit = "player"
	frame.__unit = "player"
	frame:EnableMouse(false)
	UnregisterUnitWatch(frame)
	RegisterUnitWatch(frame, true)
	frame:Show()
	if frame.UpdateAllElements then
		frame:UpdateAllElements("KKUI_ConfigMode")
	end
	PreviewFrame(frame)
end

local function UnforceFrame(frame)
	if not frame or not frame.__kkuiForced then
		return
	end
	ClearPreview(frame)
	frame.__kkuiForced = nil
	frame.unit = frame.__kkuiSavedUnit
	frame.__unit = frame.__kkuiSavedUnit
	frame.__kkuiSavedUnit = nil
	frame.__realUnit = nil
	frame:EnableMouse(true)
	UnregisterUnitWatch(frame)
	RegisterUnitWatch(frame)
	if frame.UpdateAllElements then
		frame:UpdateAllElements("KKUI_ConfigMode")
	end
end

-- Group headers

-- Walks the child1..childN attributes. GetChildren would also catch frames that
-- are not unit buttons and miss any that spawn on the same frame.
local function ForEachChild(header, func)
	local i = 1
	local child = header:GetAttribute("child" .. i)
	while child do
		func(child)
		i = i + 1
		child = header:GetAttribute("child" .. i)
	end
end

local function ForceHeader(header)
	if not header then
		return
	end
	header.__cfgSaved = {}
	for _, key in ipairs(GATES) do
		header.__cfgSaved[key] = header:GetAttribute(key)
		header:SetAttribute(key, nil)
	end
	header.__cfgStart = header:GetAttribute("startingIndex")

	RegisterStateDriver(header, "visibility", "show")
	header:Show()
	-- A negative index makes the header lay out its full phantom set.
	header:SetAttribute("startingIndex", header.__testStart or -4)
	ForEachChild(header, ForceFrame)
	-- The secure header can finish spawning its children on the next frame, so
	-- sweep once more then. Children already forced are left alone, and the guard
	-- means a sweep after exit does nothing.
	C_Timer.After(0, function()
		-- ForceFrame touches secure header children, which is blocked in combat, so a
		-- pull that starts in this frame skips the sweep.
		if header.__cfgSaved and not InCombatLockdown() then
			ForEachChild(header, ForceFrame)
		end
	end)
end

local function UnforceHeader(header, visibility)
	if not header then
		return
	end
	ForEachChild(header, UnforceFrame)
	if header.__cfgSaved then
		for _, key in ipairs(GATES) do
			header:SetAttribute(key, header.__cfgSaved[key])
		end
		header.__cfgSaved = nil
	end
	header:SetAttribute("startingIndex", header.__cfgStart or 1)
	header.__cfgStart = nil
	RegisterStateDriver(header, "visibility", visibility)
end

-- The party with its pets and targets, the raid, or the big raid set (the raid
-- when that set is off) with its tanks and pets.
local function PreviewedHeaders(self)
	local group = self.testGroup
	local list = {}
	local extras = { self.Party or false, self.PartyPets or false, self.PartyTargets or false }
	if group == "raid" or group == "bigraid" then
		for i, header in ipairs((group == "bigraid" and self.BigRaidHeaders) or self.RaidHeaders or {}) do
			list[i] = header
		end
		extras = { self.RaidTanks or false, self.RaidTankTargets or false, self.RaidPets or false }
	end
	for _, header in ipairs(extras) do
		if header then
			list[#list + 1] = header
		end
	end
	return list
end

-- Enter and exit

function Module:EnterConfigMode()
	if InCombatLockdown() then
		return
	end
	fakeIndex = 0
	for _, key in ipairs(INDIVIDUAL) do
		ForceFrame(self[key])
	end
	for _, list in ipairs({ self.Boss or false, self.Arena or false }) do
		for _, frame in ipairs(list or {}) do
			ForceFrame(frame)
		end
	end
	-- One group kind at a time. Party and raid share a corner of the screen and
	-- never show together in play.
	for _, header in ipairs(PreviewedHeaders(self)) do
		ForceHeader(header)
	end
	if self.UpdateRaidGroupLabels then
		self:UpdateRaidGroupLabels()
	end
end

function Module:ExitConfigMode()
	if InCombatLockdown() then
		return
	end
	for _, key in ipairs(INDIVIDUAL) do
		UnforceFrame(self[key])
	end
	for _, list in ipairs({ self.Boss or false, self.Arena or false }) do
		for _, frame in ipairs(list or {}) do
			UnforceFrame(frame)
		end
	end
	for _, header in ipairs(PreviewedHeaders(self)) do
		UnforceHeader(header, header.__visibility)
	end
	if self.UpdateRaidGroupLabels then
		self:UpdateRaidGroupLabels()
	end
end
