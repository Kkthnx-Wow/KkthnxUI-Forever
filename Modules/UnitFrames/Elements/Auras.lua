--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Auras.lua
	Purpose:
		Buff and debuff rows for the unit frames, built on Blizzard's
		CustomAuraContainer intrinsic through K.CreateAuraContainer. Addon code cannot
		read auras in combat, so Blizzard renders the buttons and we style them.

		The oUF element KKUIAuras keeps each frame's containers on the frame's current
		unit through target swaps, secure group assignment and nameplate recycling.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build
local oUF = K.oUF

local tinsert = table.insert
local floor = math.floor
local max = math.max
local min = math.min
local ipairs = ipairs
local pcall = pcall

-- Unit tracking element

-- What a friend and an enemy show can differ, see DebuffFilterFor.
local function SetFilters(self, container, unit)
	local cfg = self.__kkuiKey and Module.Config(self.__kkuiKey)
	K.SetAuraFilter(container, "debuffs", Module.DebuffFilterFor(unit, cfg))
	K.SetAuraFilter(container, "buffs", Module.BuffFilterFor(unit, cfg))
end

-- oUF calls this on enable and whenever the unit changes.
local function Update(self)
	local element = self.KKUIAuras
	local unit = self.unit
	if not element or not unit then
		return
	end
	for i = 1, #element do
		local container = element[i]
		if container.__kkuiByReaction then
			SetFilters(self, container, unit)
		end
		-- SetUnit to the token it already has (such as "target") is a no-op that
		-- keeps the last unit's auras, so that case forces a read. A new token reads
		-- them itself, and doing both would read every plate's auras twice.
		if container.GetUnit and container:GetUnit() == unit then
			pcall(container.UpdateAllAuras, container)
		else
			pcall(container.SetUnit, container, unit)
		end
	end
end

-- A target can turn on you, or be charmed, without being picked again. Only a
-- filter that changed is applied.
local function UpdateReaction(self, _, unit)
	if unit ~= self.unit then
		return
	end
	for _, container in ipairs(self.KKUIAuras) do
		if container.__kkuiByReaction then
			SetFilters(self, container, unit)
		end
	end
end

local function ForceUpdate(element)
	return Update(element.__owner)
end

local function Enable(self)
	if self.KKUIAuras then
		self.KKUIAuras.__owner = self
		self.KKUIAuras.ForceUpdate = ForceUpdate
		if self.KKUIAuras.byReaction then
			self:RegisterEvent("UNIT_FACTION", UpdateReaction)
			self:RegisterEvent("UNIT_FLAGS", UpdateReaction)
		end
		return true
	end
end

local function Disable(self)
	if self.KKUIAuras and self.KKUIAuras.byReaction then
		self:UnregisterEvent("UNIT_FACTION", UpdateReaction)
		self:UnregisterEvent("UNIT_FLAGS", UpdateReaction)
	end
end

oUF:AddElement("KKUIAuras", Update, Enable, Disable)

local function Track(self, container)
	if not container then
		return
	end
	self.KKUIAuras = self.KKUIAuras or {}
	tinsert(self.KKUIAuras, container)
end
-- For the nameplate style, which is a separate module.
K.TrackAuraContainer = Track

-- Builders

-- The filter options as the game's filters. It sorts the auras itself, so this
-- works where addons cannot read them.
local NARROW = {
	Mine = "|PLAYER",
	Castable = "|RAID",
	Dispel = "|RAID_PLAYER_DISPELLABLE",
}

local function EnemyDebuffFilter(cfg)
	local mode = cfg and cfg.EnemyDebuffFilter or "Default"
	if mode == "Default" then
		mode = C.Unitframe.Auras.OnlyPlayerDebuffs and "Mine" or "All"
	end
	return "HARMFUL" .. (NARROW[mode] or "")
end
Module.EnemyDebuffFilter = EnemyDebuffFilter

-- For a frame that shows friend and foe alike. Only an enemy's debuffs are cut
-- down to yours: on you or your tank it is the enemy's that matter.
function Module.DebuffFilterFor(unit, cfg)
	if unit and UnitCanAttack("player", unit) then
		return EnemyDebuffFilter(cfg)
	end
	return "HARMFUL" .. (cfg and NARROW[cfg.DebuffFilter] or "")
end

function Module.BuffFilterFor(unit, cfg)
	local mode
	if unit and UnitCanAttack("player", unit) then
		mode = cfg and cfg.EnemyBuffFilter
	else
		mode = cfg and cfg.BuffFilter
	end
	return "HELPFUL" .. (NARROW[mode] or "")
end

local function FollowReaction(self, container)
	if container then
		container.__kkuiByReaction = true
		self.KKUIAuras.byReaction = true
	end
end

-- Icons per row, spacing, debuff size and buff size.
local function RowNumbers(cfg)
	local db = C.Unitframe.Auras
	local width = cfg.Width or 220
	local perRow = max(1, db.PerRow)
	local spacing = db.Spacing
	-- The size sliders are a ceiling. The icons shrink when a row would be wider
	-- than the frame.
	local fit = max(8, floor((width - (perRow - 1) * spacing) / perRow))
	return perRow, spacing, min(db.DebuffSize or fit, fit), min(db.BuffSize or fit, fit)
end

-- Debuffs sit above the frame and grow right then up, buffs below growing right
-- then down.
function Build.Auras(self, cfg)
	local db = C.Unitframe.Auras
	local perRow, spacing, debuffSize, buffSize = RowNumbers(cfg)
	local filter = Module.DebuffFilterFor(self.unit, cfg)
	local buffFilter = Module.BuffFilterFor(self.unit, cfg)

	-- The containers are secure and never grow to fit what they show, so a second
	-- row cannot sit on top of the first. One container holds both groups, debuffs
	-- first so they stay nearest the frame.
	if cfg.Buffs and cfg.BuffsAbove then
		local slots = {}
		if cfg.Debuffs then
			slots[#slots + 1] = { key = "debuffs", filter = filter, max = db.NumDebuffs, size = debuffSize }
		end
		-- The debuffs stay click-through, so a right-click on them turns the camera.
		local isPlayer = self.unit == "player"
		slots[#slots + 1] = { key = "buffs", filter = buffFilter, max = db.NumBuffs, cancel = isPlayer, noDispel = true, size = buffSize }
		local container = K.CreateAuraContainer(self, {
			point = { "BOTTOMLEFT", self.__stackUp or self, "TOPLEFT", 0, Module.GAP },
			size = cfg.Debuffs and debuffSize or buffSize,
			spacing = spacing,
			perRow = perRow,
			anchorPoint = "BOTTOMLEFT",
			growthH = "Right",
			growthV = "Up",
			dispelBorder = cfg.Debuffs,
			dispelIcon = cfg.Debuffs,
			resizable = true,
			slots = slots,
		})
		-- Test mode previews this name, so the combined row shows there.
		self.KKUI_Debuffs = container
		Track(self, container)
		FollowReaction(self, container)
		return
	end

	if cfg.Debuffs then
		-- Above the name gradient (the stack-up anchor), not the frame's top.
		local anchorTo = self.__stackUp or self
		local container = K.CreateAuraContainer(self, {
			point = { "BOTTOMLEFT", anchorTo, "TOPLEFT", 0, Module.GAP },
			size = debuffSize,
			spacing = spacing,
			perRow = perRow,
			anchorPoint = "BOTTOMLEFT",
			growthH = "Right",
			growthV = "Up",
			dispelBorder = true,
			dispelIcon = true,
			resizable = true,
			slots = { { key = "debuffs", filter = filter, max = db.NumDebuffs } },
		})
		self.KKUI_Debuffs = container
		Track(self, container)
		FollowReaction(self, container)
	end

	if cfg.Buffs then
		local container = K.CreateAuraContainer(self, {
			point = { "TOPLEFT", self, "BOTTOMLEFT", 0, -Module.GAP },
			size = buffSize,
			spacing = spacing,
			perRow = perRow,
			anchorPoint = "TOPLEFT",
			growthH = "Right",
			growthV = "Down",
			-- The container reads cancel at the top level when it wires the buttons, so
			-- it has to be here as well as on the slot.
			cancel = self.unit == "player",
			resizable = true,
			slots = { { key = "buffs", filter = buffFilter, max = db.NumBuffs, cancel = self.unit == "player" } },
		})
		self.KKUI_Buffs = container
		Track(self, container)
		FollowReaction(self, container)
	end
end

-- Returns false when the icons could not be resized yet, see
-- K.UpdateAuraContainer.
function Module.ConfigureAuras(self, cfg)
	local db = C.Unitframe.Auras
	local perRow, spacing, debuffSize, buffSize = RowNumbers(cfg)
	local groups = {
		debuffs = { size = debuffSize, max = db.NumDebuffs, filter = Module.DebuffFilterFor(self.unit, cfg) },
		buffs = { size = buffSize, max = db.NumBuffs, filter = Module.BuffFilterFor(self.unit, cfg) },
	}
	local done = true
	for _, key in ipairs({ "KKUI_Debuffs", "KKUI_Buffs" }) do
		local container = self[key]
		if container and not K.UpdateAuraContainer(container, perRow, spacing, groups) then
			done = false
		end
	end
	return done
end

-- With GroupDispelOnly the row holds what your group can dispel, then the
-- debuffs the game flags for raid frames in combat (boss mechanics). The second
-- filter excludes the first, so nothing shows twice.
local DISPELLABLE = "HARMFUL|RAID_PLAYER_DISPELLABLE"
local BOSS_MECHANICS = "HARMFUL|RAID_IN_COMBAT|!RAID_PLAYER_DISPELLABLE"
local BOSS_SLOTS = 2
local RAID_DEBUFF_SPACING = 3

-- By the frame's own setting or the shared one.
local function DispelOnly(self)
	local cfg = self.__kkuiKey and Module.Config(self.__kkuiKey)
	local mode = cfg and cfg.GroupDebuffFilter or "Default"
	if mode == "Default" then
		return C.Unitframe.GroupDispelOnly
	end
	return mode == "Dispel"
end

local function GroupDebuffSlots(dispelOnly, count, bossSlots)
	if dispelOnly then
		return {
			{ key = "gdispel", filter = DISPELLABLE, max = count },
			{ key = "gboss", filter = BOSS_MECHANICS, max = bossSlots or BOSS_SLOTS },
		}
	end
	return { { key = "gdebuffs", filter = "HARMFUL", max = count } }
end

-- side "right" clears the party portrait, "left" is the default. slots replaces
-- the group filters for frames on enemies, such as the boss frames.
function Build.GroupDebuffs(self, count, size, side, slots)
	local spacing = Module.GAP
	-- The container is a 1 px point the icons flow up from. On the bar's middle
	-- the first row would start halfway up it.
	local point, anchorPoint, growthH
	if side == "right" then
		point = { "BOTTOMLEFT", self.Health, "BOTTOMRIGHT", spacing, 0 }
		anchorPoint, growthH = "BOTTOMLEFT", "Right"
	else
		point = { "BOTTOMRIGHT", self.Health, "BOTTOMLEFT", -spacing, 0 }
		anchorPoint, growthH = "BOTTOMRIGHT", "Left"
	end

	local container = K.CreateAuraContainer(self, {
		point = point,
		size = size,
		spacing = spacing,
		perRow = count,
		anchorPoint = anchorPoint,
		growthH = growthH,
		growthV = "Up",
		dispelBorder = true,
		resizable = true,
		slots = slots or GroupDebuffSlots(DispelOnly(self), count),
	})
	self.KKUI_Debuffs = container
	Track(self, container)
	return container
end

-- One icon in the middle of a group frame while the game counts one of its
-- buffs as a big defensive cooldown. Which spells those are is the game's own
-- list.
local function BigDefensiveSize(barHeight)
	return max(8, min(24, barHeight - 4))
end

local function PlaceBigDefensive(self, container, size)
	container:ClearAllPoints()
	container:SetPoint("TOPLEFT", self.Health, "CENTER", -size / 2, size / 2)
end

function Build.BigDefensive(self, barHeight)
	local size = BigDefensiveSize(barHeight)
	local container = K.CreateAuraContainer(self, {
		size = size,
		spacing = 0,
		perRow = 1,
		anchorPoint = "TOPLEFT",
		growthH = "Right",
		growthV = "Down",
		resizable = true,
		slots = { { key = "bigdefensive", filter = "HELPFUL|BIG_DEFENSIVE", max = 1 } },
	})
	if not container then
		return
	end
	PlaceBigDefensive(self, container, size)
	self.KKUI_BigDefensive = container
	Track(self, container)
end

-- Returns false when it has to wait.
function Module.ConfigureBigDefensive(self, barHeight)
	local container = self.KKUI_BigDefensive
	if not container then
		return true
	end
	local size = BigDefensiveSize(barHeight)
	local done = K.UpdateAuraContainer(container, nil, nil, { bigdefensive = { size = size } })
	if done then
		PlaceBigDefensive(self, container, size)
	end
	return done
end

-- filter is for the frames on enemies.
function Module.ConfigureGroupDebuffs(self, size, filter)
	local container = self.KKUI_Debuffs
	if not container then
		return true
	end
	local groups = {}
	for _, slot in ipairs(container.__kkuiOpts.slots) do
		groups[slot.key] = { size = size, filter = filter }
	end
	return K.UpdateAuraContainer(container, nil, nil, groups)
end

-- Raid debuffs lie over the bottom corner of the frame, which has no room
-- beside it. They wear the nameplate auras' soft shadow, tinted by dispel
-- school, since a hard border on a 14 pixel icon left little of the art to
-- read.
local function RaidDebuffCount(count, size, room)
	-- One row only, so the count is cut to what fits across the bar. Floored,
	-- since an imported setting can hold a fraction.
	count = max(1, floor(count))
	if room then
		count = max(1, min(count, floor((room + RAID_DEBUFF_SPACING) / (size + RAID_DEBUFF_SPACING))))
	end
	return count
end

-- The dispel group and the boss one share the row. A single icon is the dispel.
local function SplitRaidDebuffs(count)
	if count == 1 then
		return 1, 0
	end
	return count - 1, 1
end

function Build.RaidDebuffs(self, count, size, room)
	count = RaidDebuffCount(count, size, room)
	local slots
	if DispelOnly(self) then
		slots = GroupDebuffSlots(true, SplitRaidDebuffs(count))
	else
		slots = GroupDebuffSlots(false, count)
	end
	local container = K.CreateAuraContainer(self, {
		point = { "BOTTOMRIGHT", self.Health, "BOTTOMRIGHT", -2, 2 },
		size = size,
		spacing = RAID_DEBUFF_SPACING,
		perRow = count,
		anchorPoint = "BOTTOMRIGHT",
		growthH = "Left",
		growthV = "Up",
		dispelBorder = true,
		shadow = true,
		resizable = true,
		slots = slots,
	})
	self.KKUI_Debuffs = container
	Track(self, container)
	return container
end

function Module.ConfigureRaidDebuffs(self, count, size, room)
	local container = self.KKUI_Debuffs
	if not container then
		return true
	end
	count = RaidDebuffCount(count, size, room)
	local dispels, bosses = SplitRaidDebuffs(count)
	return K.UpdateAuraContainer(container, count, nil, {
		gdebuffs = { size = size, max = count },
		gdispel = { size = size, max = dispels },
		gboss = { size = size, max = bosses },
	})
end
