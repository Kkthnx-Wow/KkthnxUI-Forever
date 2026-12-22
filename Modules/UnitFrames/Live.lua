--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Live.lua
	Purpose:
		Settings that take hold without a reload. Module:ApplySettings brings every
		built frame in line with the sizes, aura rows, texts and castbar parts the
		options hold now. The builders set the same things through the same
		functions, so a frame looks alike before and after a reload.

		What a frame is made of (its portrait, its power bar, which rows it has)
		still waits for one. Module.Config in Core.lua keeps the two apart.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")

local InCombatLockdown = InCombatLockdown
local UIParent = UIParent
local ipairs = ipairs

local APPLY_KEY = "UnitFrames.Settings"

-- ---------------------------------------------------------------------------
-- One frame
-- ---------------------------------------------------------------------------

-- The debuffs that stand beside or above the smaller frames, by unit: how many
-- pixels smaller than the health bar an icon is, and whether the unit is an enemy.
local SIDE_DEBUFFS = {
	Party = { trim = 0 },
	Pet = { trim = 0 },
	TargetOfTarget = { trim = 0 },
	FocusTarget = { trim = 0 },
	Boss = { trim = 2, enemy = true },
	Arena = { trim = 2, enemy = true },
}

-- Returns false when the icons have to wait, see K.UpdateAuraContainer.
local function ConfigureRows(self, key, cfg)
	if key == "Raid" then
		local size, room = Module.RaidDebuffSize(self, cfg)
		return Module.ConfigureRaidDebuffs(self, cfg.DebuffCount or 3, size, room)
	end
	local side = SIDE_DEBUFFS[key]
	if side then
		return Module.ConfigureGroupDebuffs(self, cfg.Height - side.trim, side.enemy and Module.EnemyDebuffFilter() or nil)
	end
	return Module.ConfigureAuras(self, cfg)
end

-- The bars inside a frame whose own size is already set.
local function SizeBars(self, key, cfg)
	if key == "Raid" then
		Module.SizeRaidBars(self, cfg)
		return
	end
	self.Health:SetHeight(cfg.Height)
	if self.Power then
		self.Power:SetHeight(Module.PowerHeight(cfg))
	end
	if self.PortraitHolder then
		self.PortraitHolder:SetWidth(Module.TotalHeight(cfg))
	end
end

local function ConfigureFrame(self, textChanged)
	Module.ConfigureBars(self)
	Module.ConfigurePortrait(self)
	Module.ConfigureRange(self)

	-- The pet and target bars beside the party have no settings of their own.
	local key = self.__kkuiKey
	if not key then
		return true
	end
	local cfg = Module.Config(key)
	SizeBars(self, key, cfg)
	if key == "Raid" then
		Module.PlaceRaidName(self, cfg)
	end
	Module.ConfigureHealthText(self)
	Module.ConfigurePowerText(self)
	Module.ConfigureCastbar(self)
	if key == "Player" then
		Module.ConfigureClassPower(self)
		Module.ConfigureTotems(self)
	end
	local done = ConfigureRows(self, key, cfg)
	if self.KKUI_BigDefensive then
		local barHeight = key == "Raid" and Module.RaidHealthHeight(self, cfg) or cfg.Height
		done = Module.ConfigureBigDefensive(self, barHeight) and done
	end

	if self.__kkuiForced then
		Module.RefreshPreview(self)
	end
	-- A new text format or colour rule shows with the next update, which a resting
	-- unit may not have for a long time. The made up members of the preview have no
	-- unit to read, RefreshPreview did those.
	if textChanged and self.unit and self:IsVisible() and not self.__kkuiSample then
		self.Health:ForceUpdate()
		if self.Power then
			self.Power:ForceUpdate()
		end
	end
	return done
end

-- ---------------------------------------------------------------------------
-- All of them
-- ---------------------------------------------------------------------------

local function ResizeUnits(self)
	for _, def in ipairs(Module.UnitDefs) do
		local frame = self.frames[def.key]
		if frame then
			local cfg = Module.Config(def.key)
			local height = Module.TotalHeight(cfg)
			frame:SetSize(cfg.Width, height)
			frame.KKUI_Mover:SetSize(cfg.Width, height)
		end
	end
end

-- The player and target castbars stand in a column worked out from the power bar
-- and castbar heights, and the swing bars hang below them. Only the ones nobody
-- has moved go along.
local function PlaceCastColumn(self)
	local bottom, top = Module.CastColumn()
	for key, y in next, { Player = bottom, Target = top } do
		local cast = self.frames[key] and self.frames[key].Castbar
		local mover = cast and cast.Holder and cast.Holder.KKUI_Mover
		if mover and mover.moverDefault[5] ~= y then
			K.SetMoverDefault(mover, { "BOTTOM", UIParent, "BOTTOM", 0, y })
		end
	end
	local swing = K:GetModule("SwingTimer", true)
	if swing and swing.PlaceBars then
		swing:PlaceBars()
	end
end

-- The settings that change what a bar's text or colour says, as one value.
local function TextLook()
	local db = C.Unitframe
	return db.HealthFormat .. db.PowerFormat .. (db.Raid.HealthText or "") .. (db.Party.HealthText or "") .. (db.ThreatHealthColor and "t" or "")
end

local lastLook

local function ApplySettingsNow()
	-- Unit buttons and group headers are secure, so the whole pass waits for the
	-- end of combat and stays in one piece.
	if InCombatLockdown() then
		K.DeferCombat(APPLY_KEY, ApplySettingsNow)
		return
	end

	ResizeUnits(Module)
	for _, stack in ipairs({ Module.Boss or false, Module.Arena or false }) do
		if stack then
			Module.PlaceStack(stack)
		end
	end
	Module:ResizeParty()
	Module:ResizeRaid()

	local look = TextLook()
	local textChanged = look ~= lastLook
	lastLook = look
	local done = true
	for _, frame in ipairs(Module.all) do
		if not ConfigureFrame(frame, textChanged) then
			done = false
		end
	end
	PlaceCastColumn(Module)
	Module.aurasWaiting = not done
end

-- The client locks aura icons while auras are secret, in a battleground for one.
-- Icons that could not take a new size get it once that has ended.
function Module:RetryAuras()
	if self.aurasWaiting then
		self:ApplySettings()
	end
end

-- Bring the frames in line with the options. Safe at any time: a burst of changes
-- runs once, and in combat it waits for the end.
function Module:ApplySettings()
	if not self.built then
		return
	end
	if not lastLook then
		-- What the frames were built with is gone by now, so the first pass
		-- refreshes every value.
		self:RegisterEvent("PLAYER_ENTERING_WORLD", "RetryAuras")
		self:RegisterEvent("PLAYER_REGEN_ENABLED", "RetryAuras")
	end
	K.Coalesce(APPLY_KEY, 0.05, ApplySettingsNow)
end
