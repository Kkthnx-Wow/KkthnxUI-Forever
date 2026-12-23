--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/GCDBar.lua
	Purpose:
		A bar tracking the global cooldown, with the icon of the spell that
		started it. Off by default.

		StatusBar:SetTimerDuration draws the duration object from
		C_Spell.GetSpellCooldownDuration in C, so no Lua runs per frame, and the
		hide is scheduled once for the moment the cooldown ends. A cooldown the
		game makes secret is not shown, since whether it is running cannot be
		read.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("GCDBar")

local CreateFrame = CreateFrame
local UnitAffectingCombat = UnitAffectingCombat
local C_Spell = C_Spell
local C_Timer = C_Timer
local GetTime = GetTime
local max = math.max

-- The hidden spell the client hangs the global cooldown on. The Retail id 61304
-- does not exist on WoW Forever.
local GCD_SPELL = 1283885

local bar, icon
local hideTimer
-- Until when a cooldown update may open the bar, set as a cast begins.
local OPEN_WINDOW = 0.3
local openUntil = 0
-- When the cooldown on the bar began.
local shownStart
-- When the last cooldown seen began, whoever opened it.
local lastStart

local function HideBar()
	if hideTimer then
		hideTimer:Cancel()
		hideTimer = nil
	end
	bar:Hide()
end

-- refreshOnly updates a bar that is already up but does not open one. A cooldown
-- update does not say which spell caused it, so opening on one would flash an
-- empty icon box.
local function Arm(refreshOnly)
	-- Checked before anything is read, since cooldown updates fire constantly.
	if refreshOnly and not bar:IsShown() then
		return
	end

	-- Always a fresh object. A stored one goes stale when a cooldown is reset and
	-- plays the original countdown again. HasSecretValues is never secret but
	-- IsActive can be, so it is asked first.
	local duration = C_Spell.GetSpellCooldownDuration(GCD_SPELL)
	if not duration or duration:HasSecretValues() or not duration:IsActive() then
		return
	end

	bar:SetTimerDuration(duration, Enum.StatusBarInterpolation.Immediate, bar.direction)
	bar:Show()
	-- A cast can begin while the cooldown before it still runs. That one leaves the
	-- window open for the cooldown of the cast itself.
	local start = duration:GetStartTime()
	if start ~= lastStart then
		lastStart = start
		openUntil = 0
	end
	-- Only the cooldown a spell opened counts as shown. An update can bring the next
	-- spell's cooldown before its SUCCEEDED event, which still has to set the icon.
	if not refreshOnly then
		shownStart = start
	end

	-- One shot at the moment the cooldown ends. The old timer is canceled, so a
	-- finished cooldown cannot hide the one that replaced it.
	if hideTimer then
		hideTimer:Cancel()
	end
	hideTimer = C_Timer.NewTimer(duration:GetRemainingDuration(), HideBar)
end

local function SetAlpha()
	local db = C.Misc
	bar:SetAlpha(UnitAffectingCombat("player") and db.GCDBarAlpha or db.GCDBarRestAlpha)
end

-- Everything about the look that can change without a reload. The icon is only
-- sized here, since whether there is one is settled when the bar is built.
local function ApplyLook()
	local db = C.Misc
	local width, height, iconSize = db.GCDBarWidth, db.GCDBarHeight, db.GCDBarIconSize
	bar:SetSize(width, height)
	bar.direction = db.GCDBarDrain and Enum.StatusBarTimerDirection.RemainingTime or Enum.StatusBarTimerDirection.ElapsedTime
	if db.GCDBarClassColor then
		bar:SetStatusBarColor(K.ClassColor.r, K.ClassColor.g, K.ClassColor.b)
	else
		local custom = db.GCDBarColor
		bar:SetStatusBarColor(custom[1], custom[2], custom[3])
	end

	-- The mover covers the icon too, or the handle in edit mode is narrower than
	-- the thing it moves.
	if bar.Holder then
		bar.Holder:SetSize(iconSize, iconSize)
		width, height = width + iconSize + 6, max(height, iconSize)
	end
	if bar.KKUI_Mover then
		bar.KKUI_Mover:SetSize(width, height)
	end
	SetAlpha()
	return width, height
end

local function ApplyNow()
	ApplyLook()
	-- A cooldown running right now takes the new fill direction too.
	Arm(true)
end

-- Called by the options after a change. A slider calls this on every step, so
-- a burst is applied once a frame.
function Module:ApplySettings()
	if bar then
		K.Coalesce("GCDBar.Settings", 0, ApplyNow)
	end
end

-- The spell that just went off owns the global cooldown that follows it, so read
-- the icon here rather than guessing from the cooldown alone.
local function ShowSpell(unit, spellID)
	-- A restricted cast sends its payload secret, the unit and spell included,
	-- and comparing a secret errors. The icon then keeps the last spell.
	if K.IsSecret(unit) or unit ~= "player" or K.IsSecret(spellID) then
		return false
	end
	if icon and spellID then
		-- GetSpellTexture returns nothing for an unknown spell. The last icon
		-- then stays up instead of going blank.
		local texture = C_Spell.GetSpellTexture(spellID)
		if texture then
			icon:SetTexture(texture)
			icon:Show()
		end
	end
	return true
end

-- True while the bar shows the cooldown that is still running, so a spell that
-- goes off now did not start it.
local function SameCooldown()
	if not bar:IsShown() then
		return false
	end
	local duration = C_Spell.GetSpellCooldownDuration(GCD_SPELL)
	return duration and not duration:HasSecretValues() and duration:IsActive() and duration:GetStartTime() == shownStart or false
end

-- Instants and channels. Auto Shot comes through here too and starts no global
-- cooldown, so it is left out. Other spells without one are caught by the
-- cooldown that was already running.
function Module:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, spellID)
	if not K.IsSecret(spellID) and spellID and C_Spell.IsAutoRepeatSpell(spellID) then
		return
	end
	if SameCooldown() then
		return
	end
	if ShowSpell(unit, spellID) then
		Arm()
	end
end

-- A spell with a cast time starts the global cooldown as the cast begins, and
-- most are still casting when it ends. The cooldown can arrive a moment after
-- this event, so the next update is allowed to open the bar.
function Module:UNIT_SPELLCAST_START(_, unit, _, spellID)
	if ShowSpell(unit, spellID) then
		openUntil = GetTime() + OPEN_WINDOW
		Arm()
	end
end

-- Keeps an open bar in step with a cooldown that changed under it, and closes it
-- when the cooldown is gone early, as after a canceled cast.
function Module:SPELL_UPDATE_COOLDOWN()
	Arm(GetTime() > openUntil)
	if bar:IsShown() then
		local duration = C_Spell.GetSpellCooldownDuration(GCD_SPELL)
		if duration and duration:HasSecretValues() then
			-- The end is already timed when it could be read once.
			if not hideTimer then
				HideBar()
			end
		elseif not duration or not duration:IsActive() then
			HideBar()
		end
	end
end

function Module:PLAYER_REGEN_DISABLED()
	SetAlpha()
end

function Module:PLAYER_REGEN_ENABLED()
	SetAlpha()
end

function Module:OnEnable()
	local db = C.Misc
	if not db.GCDBar then
		return
	end

	bar = CreateFrame("StatusBar", "KKUI_GCDBar", UIParent)
	bar:SetPoint("CENTER", UIParent, "CENTER", 0, -215)
	bar:SetStatusBarTexture(K.GetTexture(C.Unitframe.Texture))
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(0)
	bar:Hide()
	K.CreateBorder(bar)

	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(K.Colors.voidDark[1], K.Colors.voidDark[2], K.Colors.voidDark[3], 0.7)

	if db.GCDBarIcon then
		-- The icon carries its own size rather than matching the bar. A GCD bar is
		-- typically a thin strip, and an icon that thin is unreadable.
		local holder = CreateFrame("Frame", nil, bar)
		holder:SetPoint("RIGHT", bar, "LEFT", -6, 0)
		K.CreateBorder(holder)

		icon = holder:CreateTexture(nil, "ARTWORK")
		icon:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
		icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		-- Nothing to show until the first cast names a spell.
		icon:Hide()
		bar.Holder = holder
	end

	local moverWidth, moverHeight = ApplyLook()
	K.CreateMover(bar, "GCDBar", L["GCD Bar"], { "CENTER", UIParent, "CENTER", 0, -215 }, moverWidth, moverHeight, "RIGHT")

	self:RegisterUnitEvent("UNIT_SPELLCAST_START", "UNIT_SPELLCAST_START", "player")
	self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_SUCCEEDED", "player")
	self:RegisterEvent("SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_COOLDOWN")
	self:RegisterEvent("PLAYER_REGEN_DISABLED", "PLAYER_REGEN_DISABLED")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "PLAYER_REGEN_ENABLED")
end
