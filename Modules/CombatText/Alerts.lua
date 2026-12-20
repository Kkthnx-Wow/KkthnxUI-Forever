--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/CombatText/Alerts.lua
	Purpose:
		Cooldown ready and combat enter and leave messages in the Alerts area, and a
		low health warning under them.

		Health is a secret value, so nothing here can tell that it is low. The
		warning is always there and a curve turns the health into its alpha:
		shown below the chosen percentage, invisible above it.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("CombatText")

local gmatch = string.gmatch
local format = string.format
local tonumber = tonumber
local wipe = wipe

local GetTime = GetTime
local UnitHealthPercent = UnitHealthPercent
local UnitIsDeadOrGhost = UnitIsDeadOrGhost
local IsReadable = K.IsReadable
local IsSecret = K.IsSecret
local next = next
local pairs = pairs

-- Used when the cooldown info has no isActive or no isOnGCD: a readable cooldown
-- longer than this is a real one, shorter reads are the global cooldown.
local GCD_LIMIT = 1.5
-- How often a cooling spell is looked at in between events, which may not come
-- when a cooldown simply runs out.
local POLL = 0.25
-- How long the Test button shows the low health warning.
local PREVIEW_TIME = 3

local watched = {}
local watchedCount = 0
local resolved = {}
-- Keyed by the listed spell ID, so a rebuilt list keeps what is cooling.
local cooling = {}
local listText
local poller

local warning
local curve, curvePercent
local previewUntil = 0

local function OnCombatStart()
	if C.CombatText.CombatState and not C.QoL.CombatAlert then
		Module:Spawn("Alerts", { text = L["+Combat"], color = K.Colors.accent })
	end
end

-- Dying also ends combat; "-Combat" over a corpse tells the player nothing.
local function OnCombatEnd()
	if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then
		return
	end
	if C.CombatText.CombatState and not C.QoL.CombatAlert then
		Module:Spawn("Alerts", { text = L["-Combat"], color = K.Colors.accent })
	end
end

-- Health fraction to alpha, with a steep ramp at the threshold rather than a
-- step, so it does not matter how a step curve snaps.
local function LowHealthCurve()
	local percent = C.CombatText.LowHealthPercent
	if curvePercent ~= percent and C_CurveUtil and C_CurveUtil.CreateCurve and Enum.LuaCurveType then
		curve = C_CurveUtil.CreateCurve()
		curve:SetType(Enum.LuaCurveType.Linear)
		curve:AddPoint(0, 1)
		curve:AddPoint(percent / 100 - 0.0001, 1)
		curve:AddPoint(percent / 100, 0)
		curve:AddPoint(1, 0)
		curvePercent = percent
	end
	return curve
end

local function UpdateLowHealth()
	if not warning then
		return
	end
	if Module:IsRunning() and GetTime() < previewUntil then
		warning:SetAlpha(1)
		warning:Show()
		return
	end
	local alpha = Module:IsRunning() and C.CombatText.LowHealth and UnitHealthPercent and LowHealthCurve()
	if not alpha or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then
		warning:Hide()
		return
	end
	warning:SetAlpha(UnitHealthPercent("player", true, alpha))
	warning:Show()
end

-- Crit sized, just below the spot where the alerts start.
function Module:RefreshLowHealth()
	local area = self.Areas and self.Areas.Alerts
	if not area then
		return
	end
	if not warning then
		warning = area.frame:CreateFontString(nil, "OVERLAY")
		warning:SetPoint("TOP", area.frame, "BOTTOM", 0, 6)
		warning:SetTextColor(K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3])
		self.LowHealthText = warning
	end
	K.SetFont(warning, self.FontSizeFor(true), K.FontOutlineStyle())
	warning:SetText(L["Low Health"])
	UpdateLowHealth()
end

function Module:PreviewLowHealth()
	if not C.CombatText.LowHealth then
		return
	end
	previewUntil = GetTime() + PREVIEW_TIME
	UpdateLowHealth()
	K.Coalesce("CombatTextPreview", PREVIEW_TIME + 0.1, UpdateLowHealth)
end

local function IsKnown(id)
	return C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(id)
end

-- The ID the player really knows for a listed one. A lower rank still tests as
-- known after a higher one is learnt (Range.lua's rank 1 probes rely on that), so
-- the lookup by name is for an ID the player never learnt: a rank above theirs,
-- or a wrong rank in the list.
local function Resolve(id)
	if IsKnown(id) then
		return id
	end
	local name = C_Spell.GetSpellName and C_Spell.GetSpellName(id)
	local info = name and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(name)
	local byName = info and info.spellID
	if byName and byName ~= id and IsKnown(byName) then
		return byName
	end
end

-- Two listed ranks can resolve to the same spell, which is then watched once.
local function ResolveList()
	local taken = {}
	for i = 1, watchedCount do
		local id = Resolve(watched[i])
		resolved[i] = id and not taken[id] and id or false
		if id then
			taken[id] = true
		end
	end
end

-- Read the comma separated spell IDs again, only when the text changed. A
-- spell still listed keeps its cooling state; one no longer listed is forgotten.
function Module:RefreshCooldownList()
	local text = C.CombatText.CooldownList or ""
	if text == listText then
		return
	end
	listText = text
	wipe(watched)
	wipe(resolved)
	watchedCount = 0
	local listed = {}
	for id in gmatch(text, "%d+") do
		id = tonumber(id)
		if not listed[id] then
			watchedCount = watchedCount + 1
			watched[watchedCount] = id
			listed[id] = true
		end
	end
	for id in pairs(cooling) do
		if not listed[id] then
			cooling[id] = nil
		end
	end
	ResolveList()
end

local function Ready(id)
	local name = C_Spell.GetSpellName(id)
	if name then
		Module:Spawn("Alerts", { text = format(L["%s Ready"], name), icon = C_Spell.GetSpellTexture(id), color = K.Colors.accent })
	end
end

-- In combat the cooldown's times are secret, but isActive and isOnGCD are
-- documented as never secret (isOnGCD is guarded anyway, in case a build
-- differs). A spell is cooling while its own cooldown is active, and ready once
-- it is not, or only the global cooldown is left. Without isOnGCD an active read
-- could be just the global cooldown, so the duration decides, and an unreadable
-- one leaves the spell as it was. A client without isActive uses the duration too.
local function IsCooling(info)
	local active = info.isActive
	if IsReadable(active) then
		if not active then
			return false
		end
		local onGCD = info.isOnGCD
		if IsSecret(onGCD) then
			return nil
		end
		if onGCD ~= nil then
			return not onGCD
		end
	end
	local duration = info.duration
	if IsReadable(duration) then
		return duration > GCD_LIMIT
	end
end

-- Also run by the poller. isOnGCD is only good inside the event, so in between
-- a spell can only be found ready, by no longer being active at all.
local function OnCooldown(_, event)
	-- The poller is not an event, so it still runs once after combat text stops.
	local on = Module:IsRunning() and C.CombatText.CooldownAlerts
	if not on then
		-- What finishes while the alert is off is old news when it comes back on.
		wipe(cooling)
	end
	if not on or watchedCount == 0 then
		poller:Hide()
		return
	end
	for i = 1, watchedCount do
		local id = resolved[i]
		local info = id and C_Spell.GetSpellCooldown(id)
		if not id then
			-- Unlearned on cooldown: nothing to wait for, or the poller never rests.
			cooling[watched[i]] = nil
		elseif info then
			local key = watched[i]
			local isCooling
			if event then
				isCooling = IsCooling(info)
			elseif IsReadable(info.isActive) and not info.isActive then
				isCooling = false
			end
			if isCooling then
				cooling[key] = true
			elseif isCooling == false and cooling[key] then
				cooling[key] = nil
				Ready(id)
			end
		end
	end
	poller:SetShown(next(cooling) ~= nil)
end

function Module:SetupAlerts()
	if not poller then
		poller = CreateFrame("Frame")
		poller:Hide()
		K.NewTicker(poller, POLL, function()
			OnCooldown()
		end)
	end
	-- A cooldown that ended while the module was off is not announced now.
	wipe(cooling)
	self:RefreshCooldownList()
	-- The list may not have changed, but the spells known may have while the
	-- module was off.
	ResolveList()
	self:RegisterEvent("PLAYER_REGEN_DISABLED", OnCombatStart)
	self:RegisterEvent("PLAYER_REGEN_ENABLED", OnCombatEnd)
	self:RegisterUnitEvent("UNIT_HEALTH", UpdateLowHealth, "player")
	self:RegisterUnitEvent("UNIT_MAXHEALTH", UpdateLowHealth, "player")
	self:RegisterEvent("PLAYER_DEAD", UpdateLowHealth)
	self:RegisterEvent("PLAYER_ALIVE", UpdateLowHealth)
	self:RegisterEvent("PLAYER_UNGHOST", UpdateLowHealth)
	self:RegisterEvent("SPELL_UPDATE_COOLDOWN", OnCooldown)
	self:RegisterEvent("SPELLS_CHANGED", ResolveList)
end
