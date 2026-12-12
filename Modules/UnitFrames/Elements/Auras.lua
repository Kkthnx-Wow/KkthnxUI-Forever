--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Auras.lua
	Purpose:
		Buff and debuff displays for the unit frames, built on Blizzard's Midnight
		CustomAuraContainer intrinsic through K.CreateAuraContainer. Addons can no
		longer read auras from tainted code on 12.1, so Blizzard renders the aura
		buttons and we only style them.

		A tiny oUF element (KKUIAuras) keeps each frame's containers pointed at the
		frame's current unit, so target swaps, secure party/raid assignment, and
		nameplate recycling all repoint the auras automatically.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build
local oUF = K.oUF

local tinsert = table.insert
local floor = math.floor
local max = math.max
local min = math.min
local pcall = pcall

-- ---------------------------------------------------------------------------
-- Unit tracking element
-- ---------------------------------------------------------------------------

-- Point every attached container at the frame's current unit. oUF calls this on
-- enable and whenever the unit changes (target/focus swap, group assignment,
-- nameplate add), so the containers always follow the right unit.
local function Update(self)
	local element = self.KKUIAuras
	local unit = self.unit
	if not element or not unit then
		return
	end
	for i = 1, #element do
		local container = element[i]
		-- SetUnit to a new token already refreshes everything. SetUnit to the same
		-- token (e.g. "target") is a no-op, so the container would keep the previous
		-- unit's auras when you retarget, and UpdateAllAuras forces that re-read.
		-- Doing both every time read every plate's auras twice on each plate add.
		if container.GetUnit and container:GetUnit() == unit then
			pcall(container.UpdateAllAuras, container)
		else
			pcall(container.SetUnit, container, unit)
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
		return true
	end
end

local function Disable() end

oUF:AddElement("KKUIAuras", Update, Enable, Disable)

-- Register a container so the element keeps it pointed at the frame's unit.
local function Track(self, container)
	if not container then
		return
	end
	self.KKUIAuras = self.KKUIAuras or {}
	tinsert(self.KKUIAuras, container)
end
-- Exposed so the nameplate style (a separate module) can track its container too.
K.TrackAuraContainer = Track

-- ---------------------------------------------------------------------------
-- Builders
-- ---------------------------------------------------------------------------

-- Debuffs sit above the frame and grow right then up, buffs below growing right
-- then down, filling the frame width.
function Build.Auras(self, cfg)
	local db = C.Unitframe.Auras
	local width = cfg.Width or 220
	local perRow = max(1, db.PerRow)
	local spacing = db.Spacing
	-- The size sliders are a ceiling. A row can never be wider than the frame, so the
	-- icon shrinks to fit when the chosen size would not (a narrow focus frame, or a
	-- high icons per row count).
	local fit = max(8, floor((width - (perRow - 1) * spacing) / perRow))
	local debuffSize = min(db.DebuffSize or fit, fit)
	local buffSize = min(db.BuffSize or fit, fit)
	local filter = db.OnlyPlayerDebuffs and "HARMFUL|PLAYER" or "HARMFUL"

	-- Buffs above the frame. The containers are secure and never grow to fit what
	-- they show, so a second row cannot sit on top of the first. One container
	-- holds both groups instead, debuffs first so they stay nearest the frame,
	-- and the buffs carry on in the same rows above them.
	if cfg.Buffs and cfg.BuffsAbove then
		local slots = {}
		if cfg.Debuffs then
			slots[#slots + 1] = { key = "debuffs", filter = filter, max = db.NumDebuffs, size = debuffSize }
		end
		-- Only the buffs cancel on right-click. The debuffs stay click-through, so a
		-- right-click on them still turns the camera.
		local isPlayer = self.unit == "player"
		slots[#slots + 1] = { key = "buffs", filter = "HELPFUL", max = db.NumBuffs, cancel = isPlayer, noDispel = true, size = buffSize }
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
			slots = slots,
		})
		-- Debuffs is the name test mode previews, so the combined row shows there.
		self.KKUI_Debuffs = container
		Track(self, container)
		return
	end

	if cfg.Debuffs then
		-- Sit 6px above the name gradient (the stack-up anchor) rather than the
		-- frame's top, so the debuffs clear the name texture cleanly.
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
			-- The raid-frame dispel badge in the corner, same as the player debuffs.
			dispelIcon = true,
			slots = { { key = "debuffs", filter = filter, max = db.NumDebuffs } },
		})
		self.KKUI_Debuffs = container
		Track(self, container)
	end

	if cfg.Buffs then
		local container = K.CreateAuraContainer(self, {
			point = { "TOPLEFT", self.__stackDown or self, "BOTTOMLEFT", 0, -Module.GAP },
			size = buffSize,
			spacing = spacing,
			perRow = perRow,
			anchorPoint = "TOPLEFT",
			growthH = "Right",
			growthV = "Down",
			-- The container reads cancel at the top level when it wires the buttons,
			-- so it has to be here as well as on the slot.
			cancel = self.unit == "player",
			slots = { { key = "buffs", filter = "HELPFUL", max = db.NumBuffs, cancel = self.unit == "player" } },
		})
		self.KKUI_Buffs = container
		Track(self, container)
	end
end

-- The aura groups a party or raid debuff row is made of. Healers usually only
-- want what they can act on, so with GroupDispelOnly the row holds what the
-- player's raid can dispel, then the debuffs the game flags for raid frames in
-- combat (boss mechanics) that are not already in the first group. The second
-- filter excludes the first, so nothing shows twice. Off, every debuff shows.
local DISPELLABLE = "HARMFUL|RAID_PLAYER_DISPELLABLE"
local BOSS_MECHANICS = "HARMFUL|RAID_IN_COMBAT|!RAID_PLAYER_DISPELLABLE"
local BOSS_SLOTS = 2
local RAID_DEBUFF_SPACING = 3

local function GroupDebuffSlots(count, bossSlots)
	if C.Unitframe.GroupDispelOnly then
		return {
			{ key = "gdispel", filter = DISPELLABLE, max = count },
			{ key = "gboss", filter = BOSS_MECHANICS, max = bossSlots or BOSS_SLOTS },
		}
	end
	return { { key = "gdebuffs", filter = "HARMFUL", max = count } }
end

-- Compact debuff row beside a group frame's health bar. side "right" clears the
-- party portrait, "left" is the default for the raid. slots replaces the group
-- filters for frames on enemies, such as the boss frames.
function Build.GroupDebuffs(self, count, size, side, slots)
	local spacing = Module.GAP
	-- The container is a 1 px point the icons flow up from, so it sits on the bar's
	-- bottom corner. Pinned to the bar's middle, the first row started halfway up
	-- the bar and a second row rose well above the frame.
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
		slots = slots or GroupDebuffSlots(count),
	})
	self.KKUI_Debuffs = container
	Track(self, container)
	return container
end

-- Debuffs laid over the bottom corner of a raid frame, which has no room beside
-- it. Same filters as the party row, growing in from the right edge. They wear
-- the soft shadow the nameplate auras use, tinted by dispel school, since a hard
-- border on a 14 pixel icon left little of the spell art to read. The groups
-- add up to one row, so a second row never climbs out of the frame.
function Build.RaidDebuffs(self, count, size, room)
	-- One row only, so a count wider than the bar is cut to what fits across it.
	-- Floored, since an imported setting can hold a fraction.
	count = max(1, floor(count))
	if room then
		count = max(1, min(count, floor((room + RAID_DEBUFF_SPACING) / (size + RAID_DEBUFF_SPACING))))
	end
	local slots
	if C.Unitframe.GroupDispelOnly and count == 1 then
		-- No room for the boss slot beside it, so the one icon is the dispel.
		slots = { GroupDebuffSlots(1)[1] }
	elseif C.Unitframe.GroupDispelOnly then
		slots = GroupDebuffSlots(count - 1, 1)
	else
		slots = GroupDebuffSlots(count)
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
		slots = slots,
	})
	self.KKUI_Debuffs = container
	Track(self, container)
	return container
end
