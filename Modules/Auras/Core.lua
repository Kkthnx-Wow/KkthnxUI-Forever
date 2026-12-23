--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Auras/Core.lua
	Purpose:
		The player's buffs and debuffs by the minimap. Addon code cannot read auras
		in combat, so this uses Blizzard's CustomAuraContainer intrinsic
		(K.CreateAuraContainer): Blizzard renders the buttons untainted and the
		wrapper styles them.

		Without the intrinsic, Blizzard's own buff frames stay in place.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("Auras")

local _G = _G
local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local ipairs = ipairs
local unpack = unpack

-- The stock frames are Edit Mode systems. Reparenting them, unregistering their
-- events or writing into them reaches code Edit Mode runs later, so they are
-- only hidden, and hidden again from a post hook. Neither frame is protected.
function Module:HideBlizzard()
	for _, name in ipairs({ "BuffFrame", "DebuffFrame" }) do
		local frame = _G[name]
		if frame then
			frame:Hide()
			hooksecurefunc(frame, "Show", function(self)
				if C.Auras.Enable then
					self:Hide()
				end
			end)
			-- Entering or leaving combat brings them back through SetShown, which
			-- does not pass through the Show hook.
			hooksecurefunc(frame, "SetShown", function(self, shown)
				if shown and C.Auras.Enable then
					self:Hide()
				end
			end)
		end
	end
end

-- Aura blocks

-- The Sort Order option as Blizzard's own comparators, so the container sorts
-- in secure code. Default puts your own auras first, then keeps the order they
-- were gained. Time (untimed last) and Name drop the "yours first" step.
local SORT_METHODS = {
	Default = "Default",
	Time = "ExpirationOnly",
	Name = "NameOnly",
}

local function SortFor(db)
	local methods = _G.AuraContainerSortMethod
	local directions = _G.AuraContainerSortDirection
	local method = methods and methods[SORT_METHODS[db.SortMethod] or "Default"]
	local direction = directions and (db.SortReverse and directions.Reverse or directions.Normal)
	return method, direction
end

-- The blocks as built. size is the one from login: Blizzard hands out the
-- buttons and draws each at the size its container was made with, so the layout
-- uses it and not the option.
local blocks = {}

local function LayoutFor(size)
	local spacing = C.Auras.Spacing
	return {
		elementWidth = size,
		elementHeight = size,
		elementSpacing = spacing,
		lineSpacing = K.AuraTimerLineSpacing(size, spacing),
	}
end

-- The room one block takes, two rows of PerRow icons.
local function BlockSize(size)
	local db = C.Auras
	return db.PerRow * (size + db.Spacing), 2 * (size + K.AuraTimerLineSpacing(size, db.Spacing))
end

-- The debuffs start this far under the buff block, which leaves room for a third
-- row of buffs at any icon size.
local function DebuffOffset(buffSize)
	local spacing = C.Auras.Spacing
	return -(spacing + buffSize + K.AuraTimerLineSpacing(buffSize, spacing))
end

-- Put an unmoved mover on its default after the default changed. A moved one is
-- pinned to the screen and not to the default's frame, so it stays.
function Module:FollowDefault(mover, point)
	local _, relative = mover:GetPoint(1)
	if relative and relative == point[2] and relative ~= UIParent then
		mover:ClearAllPoints()
		mover:SetPoint(unpack(point))
	end
end

-- The holder has a fixed size and carries the mover. The container changes
-- size, so it hangs off the holder's top right corner and grows left, then
-- down.
local function BuildBlock(key, label, filter, size, point, cancel)
	local db = C.Auras
	local lineSpacing = K.AuraTimerLineSpacing(size, db.Spacing)
	local width, height = BlockSize(size)
	local slotKey = filter == "HELPFUL" and "buffs" or "debuffs"
	local sortMethod, sortDirection = SortFor(db)
	local holder = CreateFrame("Frame", "KKUI_" .. key .. "Anchor", UIParent)
	holder:SetSize(width, height)
	local mover = K.CreateMover(holder, key, label, point, width, height, "TOPRIGHT")

	local container = K.CreateAuraContainer(UIParent, {
		point = { "TOPRIGHT", holder, "TOPRIGHT", 0, 0 },
		size = size,
		perRow = db.PerRow,
		spacing = db.Spacing,
		lineSpacing = lineSpacing,
		timerOnBorder = true,
		timerClassColor = db.TimerClassColor,
		anchorPoint = "TOPRIGHT",
		growthH = "Left",
		growthV = "Down",
		unit = "player",
		dispelBorder = filter == "HARMFUL",
		dispelIcon = filter == "HARMFUL",
		-- The initializer reads cancel here and not from the slot. Without it
		-- right-click cancel is never wired onto the buttons.
		cancel = cancel,
		slots = {
			{ key = slotKey, filter = filter, max = 40, cancel = cancel, sortMethod = sortMethod, sortDirection = sortDirection },
		},
	})
	blocks[#blocks + 1] = { container = container, holder = holder, mover = mover, slotKey = slotKey, size = size, point = point }
	return container
end

-- Every rank of the Hidden Buffs list. An empty table, as nil would not clear a
-- filter that is set.
local function BuffFilters()
	return { excludeSpellIDs = K.SpellRankSet(C.Auras.HiddenBuffs, Module.ApplyHiddenBuffs) }
end

-- Also called when the ranks of a spell have been looked up.
function Module.ApplyHiddenBuffs()
	local container = Module.Buffs
	if container and container.SetAuraGroupCandidateFilters then
		K.SafeCall(container.SetAuraGroupCandidateFilters, container, "buffs", BuffFilters())
	end
end

-- The containers hold secure buttons, so none of this may run in combat.
local function ApplyNow()
	if InCombatLockdown() then
		K.DeferCombat("AuraSettings", ApplyNow)
		return
	end
	local db = C.Auras
	local sortMethod, sortDirection = SortFor(db)
	for _, block in ipairs(blocks) do
		local width, height = BlockSize(block.size)
		block.holder:SetSize(width, height)
		if block.mover then
			block.mover:SetSize(width, height)
			if block.slotKey == "debuffs" and block.point[2] == _G.KKUI_PlayerBuffsAnchor then
				block.point[5] = DebuffOffset(blocks[1].size)
				Module:FollowDefault(block.mover, block.point)
			end
		end
		local container = block.container
		if container then
			K.SafeCall(container.SetFlowLayoutMaximumLineSize, container, width)
			K.SafeCall(container.SetAuraGroupLayout, container, block.slotKey, LayoutFor(block.size))
			if sortMethod and sortDirection then
				K.SafeCall(container.SetAuraGroupSortMethod, container, block.slotKey, sortMethod, sortDirection)
			end
		end
	end
	Module.ApplyHiddenBuffs()
	Module:ApplyEnchantLayout()
	Module:RefreshPreview()
end

-- A slider calls this on every step, so a burst is applied once a frame.
function Module:ApplySettings()
	if blocks[1] then
		K.Coalesce("Auras.Settings", 0, ApplyNow)
	end
end

function Module:OnEnable()
	if not C.Auras.Enable then
		return
	end

	local db = C.Auras
	local minimap = _G.Minimap or UIParent

	self.Buffs = BuildBlock("PlayerBuffs", L["Player Buffs"], "HELPFUL", db.BuffSize, { "TOPRIGHT", minimap, "TOPLEFT", -6, 0 }, true)

	local buffs = _G.KKUI_PlayerBuffsAnchor
	local debuffPoint = buffs and { "TOPRIGHT", buffs, "BOTTOMRIGHT", 0, DebuffOffset(db.BuffSize) } or { "TOPRIGHT", minimap, "BOTTOMRIGHT", 0, -6 }
	self.Debuffs = BuildBlock("PlayerDebuffs", L["Player Debuffs"], "HARMFUL", db.DebuffSize, debuffPoint, false)

	if self.Buffs and C.Auras.HiddenBuffs ~= "" then
		self.ApplyHiddenBuffs()
	end

	-- A client without the intrinsic keeps Blizzard's frames.
	if self.Buffs and self.Debuffs then
		self:HideBlizzard()
	end

	if self.SetupWeaponEnchants then
		self:SetupWeaponEnchants()
	end
end
