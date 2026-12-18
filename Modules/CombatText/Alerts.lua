--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/CombatText/Alerts.lua
	Purpose:
		Low health, cooldown ready and combat enter and leave messages in the Alerts area.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("CombatText")

local gmatch = string.gmatch
local format = string.format
local tonumber = tonumber
local wipe = wipe

local UnitHealth = UnitHealth
local UnitHealthMax = UnitHealthMax
local UnitIsDeadOrGhost = UnitIsDeadOrGhost
local IsReadable = K.IsReadable
local IsSecret = K.IsSecret
local pairs = pairs

-- Used when the cooldown info has no isActive or no isOnGCD: a readable cooldown
-- longer than this is a real one, shorter reads are the global cooldown.
local GCD_LIMIT = 1.5
-- Health has to climb this many points past the threshold before the alert can fire again.
local REARM_MARGIN = 15

local watched = {}
local watchedCount = 0
local resolved = {}
-- Keyed by the listed spell ID, so a rebuilt list keeps what is cooling.
local cooling = {}
local listText
local armed = true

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

local function OnHealth()
	local o = C.CombatText
	if not o.LowHealth then
		return
	end
	if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then
		return
	end
	local health, maxHealth = UnitHealth("player"), UnitHealthMax("player")
	if not IsReadable(health) or not IsReadable(maxHealth) or maxHealth <= 0 or health <= 0 then
		return
	end
	local percent = health / maxHealth * 100
	if armed then
		if percent < o.LowHealthPercent then
			armed = false
			Module:Spawn("Alerts", { text = L["Low Health"], color = K.Colors.warning, crit = true })
		end
	elseif percent >= o.LowHealthPercent + REARM_MARGIN then
		armed = true
	end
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

local function ResolveList()
	for i = 1, watchedCount do
		resolved[i] = Resolve(watched[i]) or false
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
		watchedCount = watchedCount + 1
		watched[watchedCount] = id
		listed[id] = true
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

local function OnCooldown()
	if not C.CombatText.CooldownAlerts or watchedCount == 0 then
		return
	end
	for i = 1, watchedCount do
		local id = resolved[i]
		local info = id and C_Spell.GetSpellCooldown(id)
		if info then
			local key = watched[i]
			local isCooling = IsCooling(info)
			if isCooling then
				cooling[key] = true
			elseif isCooling == false and cooling[key] then
				cooling[key] = nil
				Ready(id)
			end
		end
	end
end

function Module:SetupAlerts()
	armed = true
	self:RefreshCooldownList()
	-- The list may not have changed, but the spells known may have while the
	-- module was off.
	ResolveList()
	self:RegisterEvent("PLAYER_REGEN_DISABLED", OnCombatStart)
	self:RegisterEvent("PLAYER_REGEN_ENABLED", OnCombatEnd)
	self:RegisterUnitEvent("UNIT_HEALTH", OnHealth, "player")
	self:RegisterEvent("SPELL_UPDATE_COOLDOWN", OnCooldown)
	self:RegisterEvent("SPELLS_CHANGED", ResolveList)
end
