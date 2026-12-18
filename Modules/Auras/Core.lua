--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Auras/Core.lua
	Purpose:
		The player buff and debuff display by the minimap. Built on Blizzard's
		Midnight CustomAuraContainer intrinsic (via K.CreateAuraContainer), since
		12.1 no longer lets an addon read auras from tainted code. Blizzard renders
		the buttons untainted and we style them through the wrapper. If the
		intrinsic is unavailable we leave Blizzard's own buff frames in place so
		the player still sees their auras.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("Auras")

local _G = _G
local CreateFrame = CreateFrame

-- ---------------------------------------------------------------------------
-- Hide the Blizzard aura frames
-- ---------------------------------------------------------------------------

-- The stock buff and debuff frames are Edit Mode systems. Reparenting them,
-- unregistering their events and writing into them all reach code that Edit Mode
-- runs later, and unregistering leaves fields unset that it then reads. So they
-- are only hidden, and put back to hidden from a post hook when Blizzard shows
-- them again. Neither frame is protected.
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

-- ---------------------------------------------------------------------------
-- Enable
-- ---------------------------------------------------------------------------

-- The Sort Order option, mapped to Blizzard's own aura comparators so the
-- container sorts in its own secure code. Default puts your own auras first,
-- then keeps the order they were gained. Time and Name drop the "yours first"
-- step and sort purely by time left (untimed last) or by name.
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

-- One movable aura block. A fixed-size holder carries the mover grab box, and the
-- (dynamically sized) container hangs off the holder's top-right corner, growing
-- left then down.
local function BuildBlock(key, label, filter, size, point, cancel)
	local db = C.Auras
	local step = size + db.Spacing
	local lineSpacing = K.AuraTimerLineSpacing(size, db.Spacing)
	local height = 2 * (size + lineSpacing)
	local sortMethod, sortDirection = SortFor(db)
	local holder = CreateFrame("Frame", "KKUI_" .. key .. "Anchor", UIParent)
	holder:SetSize(db.PerRow * step, height)
	K.CreateMover(holder, key, label, point, db.PerRow * step, height, "TOPRIGHT")

	return K.CreateAuraContainer(UIParent, {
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
		-- Debuffs also get the raid-frame dispel-school badge in the corner.
		dispelIcon = filter == "HARMFUL",
		-- The initializer reads cancel at the top level, so it must live here and not
		-- only on the slot, or right-click cancel is never wired onto the buttons.
		cancel = cancel,
		slots = {
			{ key = filter == "HELPFUL" and "buffs" or "debuffs", filter = filter, max = 40, cancel = cancel, sortMethod = sortMethod, sortDirection = sortDirection },
		},
	})
end

function Module:OnEnable()
	if not C.Auras.Enable then
		return
	end

	local db = C.Auras
	local minimap = _G.Minimap or UIParent

	-- Buffs to the left of the minimap, debuffs stacked directly below the buff
	-- block (right edges aligned), both movable.
	self.Buffs = BuildBlock("PlayerBuffs", L["Player Buffs"], "HELPFUL", db.BuffSize, { "TOPRIGHT", minimap, "TOPLEFT", -6, 0 }, true)

	local buffs = _G.KKUI_PlayerBuffsAnchor
	local debuffPoint = buffs and { "TOPRIGHT", buffs, "BOTTOMRIGHT", 0, -(db.Spacing + 42) } or { "TOPRIGHT", minimap, "BOTTOMRIGHT", 0, -6 }
	self.Debuffs = BuildBlock("PlayerDebuffs", L["Player Debuffs"], "HARMFUL", db.DebuffSize, debuffPoint, false)

	-- Only take over Blizzard's own aura frames when ours actually built, so a
	-- client without the intrinsic still shows buffs the default way.
	if self.Buffs and self.Debuffs then
		self:HideBlizzard()
	end

	-- Temporary weapon enchants live in their own small row (WeaponEnchant.lua).
	if self.SetupWeaponEnchants then
		self:SetupWeaponEnchants()
	end
end
