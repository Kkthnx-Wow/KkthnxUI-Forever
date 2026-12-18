--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/Extras.lua
	Purpose:
		Three optional additions to the nameplates:
			Range fade      enemy plates out of reach of your attacks fade to a
			                set alpha. Your target never fades.
			Power bar       a thin mana, rage or energy bar along the bottom of
			                the health bar.
			Minion badges   totems, and if asked enemy pets and guardians, drawn
			                as a small round icon instead of a full plate. A
			                totem's ring takes its element's colour.

		The range check has no event, so a ticker polls the plates on screen and
		stops by itself when none are left. A plate's alpha is only touched when
		its answer changes. A check that cannot be answered leaves the plate at
		full alpha, so nothing fades on a guess.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Nameplates")
local oUF = K.oUF

local ipairs = ipairs
local next = next
local type = type
local strsub = string.sub
local tsort = table.sort
local floor = math.floor
local max = math.max

local CreateFrame = CreateFrame
local CheckInteractDistance = CheckInteractDistance
local GetShapeshiftFormID = GetShapeshiftFormID
local SetPortraitTexture = SetPortraitTexture
local UnitCanAttack = UnitCanAttack
local UnitCreatureType = UnitCreatureType
local UnitIsMinion = UnitIsMinion
local UnitIsPlayer = UnitIsPlayer
local UnitName = UnitName
local C_NamePlate = C_NamePlate
local C_Spell = C_Spell
local C_SpellBook = C_SpellBook
local C_Timer = C_Timer

local IsSecret = K.IsSecret

-- ---------------------------------------------------------------------------
-- Range fade
-- ---------------------------------------------------------------------------

local RANGE_POLL = 0.25
-- CheckInteractDistance index 3 is duel distance, about 7 yards on Forever
-- (LibRangeKit's measurement). It still answers on enemies in combat.
local DUEL = 3

-- Attacks asked per class, lowest rank. A plate is in range when any known one
-- reaches it. Attacks that go off on the next swing (Heroic Strike, Raptor
-- Strike, Maul, Cleave) are left out: the game calls them in range at any
-- distance. Melee is also caught by the duel distance check.
local HARM = {
	DRUID = { 5176, 8921 }, -- Wrath, Moonfire
	HUNTER = { 75, 2974, 1495 }, -- Auto Shot, Wing Clip, Mongoose Bite
	MAGE = { 133, 116, 5143 }, -- Fireball, Frostbolt, Arcane Missiles
	PALADIN = { 20271, 853 }, -- Judgement, Hammer of Justice
	PRIEST = { 585, 589 }, -- Smite, Shadow Word: Pain
	ROGUE = { 1752, 2764, 3018 }, -- Sinister Strike, Throw, Shoot
	SHAMAN = { 403, 8042 }, -- Lightning Bolt, Earth Shock
	WARLOCK = { 686, 172 }, -- Shadow Bolt, Corruption
	WARRIOR = { 772, 1715, 100, 2764, 3018 }, -- Rend, Hamstring, Charge, Throw, Shoot
}

-- A druid in cat or bear form fights in melee, whatever caster spells it knows.
-- GetShapeshiftFormID: 1 cat, 5 bear, 8 dire bear.
local FORM_HARM = {
	[1] = { 1082 }, -- Claw
	[5] = { 6795, 5211 }, -- Growl, Bash
	[8] = { 6795, 5211 },
}

local probeCache = {}

-- The rank the player knows of a probe. Forever can teach a spell's ranks under
-- new IDs, so a lowest rank that is not known is looked up again by its name,
-- which finds the rank in the spellbook.
local function KnownRank(id)
	if C_SpellBook.IsSpellKnown(id) then
		return id
	end
	local name = C_Spell.GetSpellName(id)
	local info = name and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(name)
	local known = info and info.spellID
	if known and known ~= id and C_SpellBook.IsSpellKnown(known) then
		return known
	end
end
Module.KnownRank = KnownRank

local function KnownList(list)
	local known = {}
	for _, id in ipairs(list or {}) do
		local rank = KnownRank(id)
		if rank then
			known[#known + 1] = rank
		end
	end
	return known
end

local function ActiveProbes()
	local form = K.Class == "DRUID" and GetShapeshiftFormID and GetShapeshiftFormID()
	local key = (not IsSecret(form) and form and FORM_HARM[form]) and form or "class"
	local list = probeCache[key]
	if not list then
		list = KnownList(key == "class" and HARM[K.Class] or FORM_HARM[key])
		probeCache[key] = list
	end
	return list
end

local function ResetProbes()
	for key in next, probeCache do
		probeCache[key] = nil
	end
end

-- Returns inRange (true, false, or nil when nothing could tell), then the first
-- secret answer and a plain flag saying there was one. The secret is never
-- tested here, only handed to SetAlphaFromBoolean.
function Module.ProbeRange(unit, probes)
	probes = probes or ActiveProbes()
	local answered, hasSecret, secret = false, false, nil
	for i = 1, #probes do
		local inRange = C_Spell.IsSpellInRange(probes[i], unit)
		if IsSecret(inRange) then
			if not hasSecret then
				hasSecret = true
				secret = inRange
			end
		elseif inRange == true then
			return true, nil, false
		elseif inRange == false then
			answered = true
		end
	end
	if answered or hasSecret then
		local close = CheckInteractDistance(unit, DUEL)
		if not IsSecret(close) and close == true then
			return true, nil, false
		end
	end
	if hasSecret then
		return nil, secret, true
	end
	if answered then
		return false, nil, false
	end
	return nil, nil, false
end

-- The alpha a plate should have. Only a plate known to be out of reach, on a
-- unit you can attack, that is not your target fades.
function Module.RangeFadeAlpha(isTarget, attackable, inRange, fadeAlpha)
	if isTarget or attackable ~= true or inRange ~= false then
		return 1
	end
	if type(fadeAlpha) ~= "number" then
		return 1
	elseif fadeAlpha < 0 then
		return 0
	elseif fadeAlpha > 1 then
		return 1
	end
	return fadeAlpha
end

-- Whether a plate still needs the poll: anything that may be attackable. A
-- friendly plate never fades, so a town full of them stops the ticker.
function Module.RangeNeedsPoll(attackable)
	return attackable ~= false
end

local activePlates = {}
local targetPlate
local ticker

-- Read fresh at the start of every pass, since the target's plate can appear
-- after the target change and a reused plate can be handed to another unit.
-- Only the pass reads it, so nothing else needs to look it up.
local function RefreshTargetPlate()
	targetPlate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit("target") or nil
end

local function SetPlateAlpha(frame, alpha)
	if frame.__rangeAlpha ~= alpha then
		frame.__rangeAlpha = alpha
		frame:SetAlpha(alpha)
	end
end

-- Returns whether this plate still needs polling.
local function ApplyRange(frame, probes)
	local unit = frame.unit
	if not unit then
		return false
	end
	-- Compared by plate, not UnitIsUnit, which can be secret for plate tokens.
	local isTarget = targetPlate ~= nil and frame:GetParent() == targetPlate
	local attackable = UnitCanAttack("player", unit)
	if IsSecret(attackable) then
		attackable = nil
	end
	local inRange, secret, hasSecret
	if attackable == true and not isTarget then
		inRange, secret, hasSecret = Module.ProbeRange(unit, probes)
	end
	if hasSecret then
		-- The game's answer goes straight to the frame. Forget the cached alpha so
		-- the next readable answer is written again.
		frame.__rangeAlpha = nil
		frame:SetAlphaFromBoolean(secret, 1, Module.RangeFadeAlpha(false, true, false, C.Nameplate.RangeFadeAlpha))
	else
		SetPlateAlpha(frame, Module.RangeFadeAlpha(isTarget, attackable, inRange, C.Nameplate.RangeFadeAlpha))
	end
	return Module.RangeNeedsPoll(attackable)
end

local function Tick()
	RefreshTargetPlate()
	-- The probe list depends only on class and form, so it is read once a tick.
	local probes = ActiveProbes()
	local any = false
	for frame in next, activePlates do
		if frame.unit and frame:IsVisible() and ApplyRange(frame, probes) then
			any = true
		end
	end
	if not any and ticker then
		ticker:Cancel()
		ticker = nil
	end
	return any
end

local function StartRangeTicker()
	if not ticker and C.Nameplate.RangeFade then
		ticker = C_Timer.NewTicker(RANGE_POLL, Tick)
	end
end

-- Runs one pass now and keeps the poll going if any plate needs it. Called on
-- a target change, a new plate, and a unit changing sides (Style.lua).
function Module.WakeRangeFade()
	if C.Nameplate.RangeFade and Tick() then
		StartRangeTicker()
	end
end

local function OnTargetChanged()
	Module.WakeRangeFade()
end

-- Live toggle from the options. Switching off puts every plate back to full.
function Module:RefreshRangeFade()
	if C.Nameplate.RangeFade then
		Module.WakeRangeFade()
		return
	end
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	for frame in next, activePlates do
		SetPlateAlpha(frame, 1)
	end
end

-- ---------------------------------------------------------------------------
-- Minion badges
-- ---------------------------------------------------------------------------

-- The game's creature type for totems (CreatureType.db2).
local TOTEM_CREATURE_TYPE = 11

Module.TOTEM_ELEMENT_COLORS = K.TotemColors

-- Each totem's first rank by element. A plate is matched by the start of its
-- name, read from the spell name in the client's language, so every rank (and
-- a numbered NPC name such as Searing Totem II) matches.
local TOTEM_SPELLS = {
	{ "fire", 3599 }, -- Searing Totem
	{ "fire", 8190 }, -- Magma Totem
	{ "fire", 8227 }, -- Flametongue Totem
	{ "fire", 8181 }, -- Frost Resistance Totem
	{ "earth", 8071 }, -- Stoneskin Totem
	{ "earth", 2484 }, -- Earthbind Totem
	{ "earth", 5730 }, -- Stoneclaw Totem
	{ "earth", 8075 }, -- Strength of Earth Totem
	{ "earth", 8143 }, -- Tremor Totem
	{ "water", 5394 }, -- Healing Stream Totem
	{ "water", 5675 }, -- Mana Spring Totem
	{ "water", 16190 }, -- Mana Tide Totem
	{ "water", 8166 }, -- Poison Cleansing Totem
	{ "water", 8170 }, -- Disease Cleansing Totem
	{ "water", 8184 }, -- Fire Resistance Totem
	{ "air", 8177 }, -- Grounding Totem
	{ "air", 8512 }, -- Windfury Totem
	{ "air", 8835 }, -- Grace of Air Totem
	{ "air", 10595 }, -- Nature Resistance Totem
	{ "air", 15107 }, -- Windwall Totem
	{ "air", 6495 }, -- Sentry Totem
}

-- Built on first use, after the spell data is in. Longest names first, so a
-- shorter name that starts a longer one in some language cannot take its match.
local totemNames
local function TotemNames()
	if totemNames then
		return totemNames
	end
	local list = {}
	for _, entry in ipairs(TOTEM_SPELLS) do
		local name = C_Spell.GetSpellName(entry[2])
		if type(name) == "string" and not IsSecret(name) and name ~= "" then
			list[#list + 1] = { name = name, element = entry[1], spell = entry[2] }
		end
	end
	tsort(list, function(a, b)
		return #a.name > #b.name
	end)
	-- An empty list may only mean the spell data was not loaded yet.
	if #list > 0 then
		totemNames = list
	end
	return list
end

-- The element and first-rank spell of a totem name, or nil.
function Module.TotemElement(name)
	if type(name) ~= "string" or IsSecret(name) or name == "" then
		return nil
	end
	for _, entry in ipairs(TotemNames()) do
		if strsub(name, 1, #entry.name) == entry.name then
			return entry.element, entry.spell
		end
	end
	return nil
end

-- "totem", "minion" or false. Every argument must already be readable: a
-- secret one is passed in as nil.
function Module.ClassifyMinion(creatureTypeID, element, isMinion, attackable, isPlayer, db)
	if isPlayer == true then
		return false
	end
	if db.TotemBadges and (creatureTypeID == TOTEM_CREATURE_TYPE or element ~= nil) then
		return "totem"
	end
	if db.MinionBadges and isMinion == true and attackable == true then
		return "minion"
	end
	return false
end

-- A value only when it can be read.
local function Readable(value)
	if IsSecret(value) then
		return nil
	end
	return value
end

-- Worked out once per unit on a plate, and again on a faction change. A plate
-- that shows another unit has its cache dropped by Module.OnPlateAdded.
local function Classify(self)
	local db = C.Nameplate
	if self.__previewBadge ~= nil then
		local element = self.__previewBadge or nil
		local spell
		for _, entry in ipairs(TOTEM_SPELLS) do
			if entry[1] == element then
				spell = entry[2]
				break
			end
		end
		return element and "totem" or false, element, spell
	end
	local unit = self.unit
	if not unit or not (db.TotemBadges or db.MinionBadges) then
		return false
	end
	local _, typeID = UnitCreatureType(unit)
	local element, spell = Module.TotemElement(Readable(UnitName(unit)))
	local isMinion = UnitIsMinion and Readable(UnitIsMinion(unit))
	local kind = Module.ClassifyMinion(Readable(typeID), element, isMinion, Readable(UnitCanAttack("player", unit)), Readable(UnitIsPlayer(unit)), db)
	return kind, element, spell
end

-- Ring colour: the element's, else the unit's reaction colour.
local function RingColor(self, element)
	local col = element and Module.TOTEM_ELEMENT_COLORS[element]
	if col then
		return col[1], col[2], col[3]
	end
	local reaction = self.unit and K.UnitReactionIndex and K.UnitReactionIndex(self.unit)
	local color = reaction and oUF.colors.reaction[reaction]
	if color then
		return color:GetRGB()
	end
	return 0.6, 0.6, 0.6
end

local function PaintBadge(self, element, spell)
	local badge = self.MinionBadge
	local texture = spell and C_Spell.GetSpellTexture(spell)
	if texture then
		badge.Icon:SetTexture(texture)
		badge.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	elseif self.unit then
		badge.Icon:SetTexCoord(0, 1, 0, 1)
		SetPortraitTexture(badge.Icon, self.unit)
	end
	badge.Ring:SetVertexColor(RingColor(self, element))
end

-- Returns whether this plate is a badge right now, and shows or hides the badge
-- to match. Called from the name-only pass in Style.lua, on every health event,
-- so the classification is cached.
function Module.UpdateBadge(self)
	local badge = self.MinionBadge
	if not badge then
		return false
	end
	local kind = self.__badgeKind
	if kind == nil then
		local element, spell
		kind, element, spell = Classify(self)
		self.__badgeKind = kind
		if kind then
			PaintBadge(self, element, spell)
		end
	end
	local on = kind and true or false
	if badge:IsShown() ~= on then
		badge:SetShown(on)
	end
	return on
end

function Module.PaintBadgeTarget(self, isTarget)
	local badge = self.MinionBadge
	if badge then
		badge.Glow:SetShown(isTarget and true or false)
	end
end

-- Drops the cached look, for a reused plate or a unit that changed sides.
function Module.ResetBadge(self)
	self.__badgeKind = nil
end

local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

function Module.BuildBadge(self)
	local db = C.Nameplate
	if not (db.TotemBadges or db.MinionBadges) then
		return
	end
	local size = db.BadgeSize or 22
	local badge = CreateFrame("Frame", nil, self)
	badge:SetSize(size, size)
	badge:SetPoint("CENTER", self, "CENTER", 0, 0)
	badge:SetFrameLevel(self.Health:GetFrameLevel() + 2)

	-- A dark edge, the coloured ring, then the masked icon inside it.
	local edge = badge:CreateTexture(nil, "BACKGROUND", nil, -1)
	edge:SetTexture(CIRCLE)
	edge:SetVertexColor(0, 0, 0, 0.9)
	edge:SetPoint("TOPLEFT", -1, 1)
	edge:SetPoint("BOTTOMRIGHT", 1, -1)

	local ring = badge:CreateTexture(nil, "BORDER")
	ring:SetTexture(CIRCLE)
	ring:SetAllPoints()
	badge.Ring = ring

	local icon = badge:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 2, -2)
	icon:SetPoint("BOTTOMRIGHT", -2, 2)
	local mask = badge:CreateMaskTexture()
	mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(icon)
	icon:AddMaskTexture(mask)
	badge.Icon = icon

	-- Target cue, a soft ring in the target accent behind the badge.
	local glow = badge:CreateTexture(nil, "BACKGROUND", nil, -2)
	glow:SetTexture(CIRCLE)
	glow:SetVertexColor(1, 0.9, 0.2, 0.9)
	glow:SetPoint("TOPLEFT", -3, 3)
	glow:SetPoint("BOTTOMRIGHT", 3, -3)
	glow:Hide()
	badge.Glow = glow

	badge:Hide()
	self.MinionBadge = badge
end

-- ---------------------------------------------------------------------------
-- Power bar
-- ---------------------------------------------------------------------------

-- A unit with no power at all (most beasts read 0 max mana) gets no empty bar.
-- The max can be secret, and then the bar stays as oUF left it.
local function PostUpdatePower(element, _, _, _, top)
	if not IsSecret(top) and top == 0 then
		element:Hide()
	end
end

-- Along the inside of the health bar's bottom edge, so it needs no room of its
-- own and goes wherever the health bar goes (name-only and badge plates hide it
-- with the bar).
local function PowerHeight(db)
	return max(2, floor(db.Height / 4))
end

function Module.BuildPower(self)
	local db = C.Nameplate
	if not db.ShowPower then
		return
	end
	local power = CreateFrame("StatusBar", nil, self.Health)
	power:SetStatusBarTexture(K.GetTexture(C.Unitframe and C.Unitframe.Texture or "KkthnxUI"))
	power:SetPoint("BOTTOMLEFT", self.Health, "BOTTOMLEFT", 0, 0)
	power:SetPoint("BOTTOMRIGHT", self.Health, "BOTTOMRIGHT", 0, 0)
	power:SetHeight(PowerHeight(db))
	power:SetFrameLevel(self.Health:GetFrameLevel() + 1)

	local bg = power:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.05, 0.05, 0.05, 0.9)
	-- A one pixel line between the two bars.
	local line = power:CreateTexture(nil, "OVERLAY")
	line:SetColorTexture(0, 0, 0, 1)
	line:SetPoint("BOTTOMLEFT", power, "TOPLEFT", 0, 0)
	line:SetPoint("BOTTOMRIGHT", power, "TOPRIGHT", 0, 0)
	line:SetHeight(K.Mult or 1)

	power.colorPower = true
	power.PostUpdate = PostUpdatePower
	self.Power = power
end

-- ---------------------------------------------------------------------------
-- Plate lifecycle, called from the driver callbacks in Core.lua
-- ---------------------------------------------------------------------------

function Module.OnPlateAdded(frame)
	Module.ResetBadge(frame)
	activePlates[frame] = true
	if C.Nameplate.RangeFade then
		-- A pooled plate may still carry the last unit's fade.
		SetPlateAlpha(frame, 1)
		StartRangeTicker()
	end
end

function Module.OnPlateRemoved(frame)
	activePlates[frame] = nil
	Module.ResetBadge(frame)
	if frame.__rangeAlpha ~= 1 then
		frame.__rangeAlpha = nil
		SetPlateAlpha(frame, 1)
	end
end

function Module:SetupExtras()
	self:RegisterEvent("PLAYER_TARGET_CHANGED", OnTargetChanged)
	-- New spells or a new form change which attacks are asked.
	self:RegisterEvent("SPELLS_CHANGED", ResetProbes)
end

-- The power bar and the badge, built with the plate by Module.Style.
function Module.BuildExtras(self)
	Module.BuildPower(self)
	Module.BuildBadge(self)
end

-- Brings a built plate in line with the options, for Module:ApplySettings
-- (Style.lua). A part is built the first time it is wanted and kept after that.
function Module.ConfigureExtras(self)
	local db = C.Nameplate

	if db.ShowPower and not self.Power then
		Module.BuildPower(self)
	end
	if self.Power then
		self.Power:SetHeight(PowerHeight(db))
		local wanted = db.ShowPower and true or false
		if wanted ~= (self:IsElementEnabled("Power") and true or false) then
			if wanted then
				self:EnableElement("Power")
				if self:IsVisible() then
					self.Power:ForceUpdate()
				end
			else
				self:DisableElement("Power")
			end
		end
	end

	if not self.MinionBadge then
		Module.BuildBadge(self)
	end
	if self.MinionBadge then
		local size = db.BadgeSize or 22
		self.MinionBadge:SetSize(size, size)
		-- Which units count as a badge may have changed.
		Module.ResetBadge(self)
	end
end
