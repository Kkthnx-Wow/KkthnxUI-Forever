--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/CombatText/Core.lua
	Purpose:
		Scrolling combat text in KkthnxUI's look: damage and heals taken, hits on
		the target, and a few alerts.

		While it runs, the game's own floating combat text is switched off so
		nothing shows twice. The player's settings are saved first and put back
		when the module is turned off. The game may refuse a CVar change in
		combat, so in a fight the change waits for it to end.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("CombatText")

local GetCVar = GetCVar
local SetCVar = SetCVar
local InCombatLockdown = InCombatLockdown
local ipairs = ipairs
local pcall = pcall
local strlower = string.lower
local type = type
local IsSecret = K.IsSecret

-- The game's three floating text settings: the text over the character and the
-- damage and heal numbers over the target.
local CVARS = {
	"enableFloatingCombatText",
	"floatingCombatTextCombatDamage_v2",
	"floatingCombatTextCombatHealing_v2",
}

local running = false
local waiting = false
-- Set while logging out, when the CVars go back for whoever plays next.
local leaving = false

-- A CVar the game will not read or write gives nil or false here instead of
-- an error, so a refusal never stops the module halfway.
local function ReadCVar(cvar)
	local ok, value = pcall(GetCVar, cvar)
	if ok then
		return value
	end
end

local function WriteCVar(cvar, value)
	pcall(SetCVar, cvar, value)
end

-- Undo our zero. True once the value is back, read again because a refused
-- write may not say so, or when the player has changed it since.
local function PutBack(cvar, value)
	local current = ReadCVar(cvar)
	if current == "0" and value ~= "0" then
		WriteCVar(cvar, value)
		current = ReadCVar(cvar)
		return current ~= nil and current ~= "0"
	end
	return current ~= nil
end

-- Turn Blizzard's combat text CVars off while the module runs and put them back
-- when it stops. Each value is saved before it is zeroed: one that is on is
-- always the player's, and a zero only counts as theirs when nothing is saved
-- for it yet, so our own zeros are never saved. The game keeps two of these in
-- Config.wtf, which every account on the computer shares, so logging out puts
-- them back (OnLogout) and the next login zeroes them again.
-- Stopping undoes only our zeros: a value the player changed since stays. An
-- entry is dropped once written back or overruled, so a refused write is tried
-- again on the next sync.
local function SyncCVars()
	waiting = false
	local db = K.DB
	if not db then
		return
	end
	if running then
		local saved = db.combatTextRestore or {}
		db.combatTextRestore = saved
		for _, cvar in ipairs(CVARS) do
			local current = ReadCVar(cvar)
			if current ~= nil and (current ~= "0" or saved[cvar] == nil) then
				saved[cvar] = current
			end
			if current ~= "0" then
				WriteCVar(cvar, "0")
			end
		end
	else
		local saved = db.combatTextRestore
		if saved then
			local left = false
			for _, cvar in ipairs(CVARS) do
				local value = saved[cvar]
				if value ~= nil then
					if PutBack(cvar, value) then
						saved[cvar] = nil
					else
						left = true
					end
				end
			end
			if not left then
				db.combatTextRestore = nil
			end
		end
	end
end

local function RequestSync()
	if InCombatLockdown() then
		if not waiting then
			waiting = true
			Module:RegisterEventOnce("PLAYER_REGEN_ENABLED", SyncCVars)
		end
		return
	end
	SyncCVars()
end

-- CVAR_UPDATE may name a setting in any case.
local WATCHED = {}
for _, cvar in ipairs(CVARS) do
	WATCHED[strlower(cvar)] = cvar
end

-- The player turned the game's own text back on while ours runs, in Options
-- or through another addon. It goes off again so nothing shows twice, and the
-- new value is what comes back when ours is turned off. Our own zeros also
-- fire this event and are passed over.
local function OnCVarUpdate(_, _, name, value)
	if leaving or type(name) ~= "string" or type(value) ~= "string" or IsSecret(name) or IsSecret(value) or value == "0" then
		return
	end
	local cvar = WATCHED[strlower(name)]
	local db = K.DB
	if not cvar or not db then
		return
	end
	db.combatTextRestore = db.combatTextRestore or {}
	db.combatTextRestore[cvar] = value
	RequestSync()
end

-- The saved set is kept: if the game does not hold on to the write, the next
-- login still knows the player's values.
local function OnLogout()
	local saved = K.DB and K.DB.combatTextRestore
	if not saved then
		return
	end
	leaving = true
	for _, cvar in ipairs(CVARS) do
		if saved[cvar] ~= nil then
			PutBack(cvar, saved[cvar])
		end
	end
end

function Module:SetupCVarGuard()
	self:RegisterEvent("PLAYER_LOGOUT", OnLogout)
	self:RegisterEvent("CVAR_UPDATE", OnCVarUpdate)
end

function Module:IsRunning()
	return running
end

function Module:Start()
	if running then
		return
	end
	running = true
	self:StartFeature("Feeds", self.SetupFeeds)
	self:StartFeature("Alerts", self.SetupAlerts)
	self:StartFeature("CVarGuard", self.SetupCVarGuard)
	if self.BuildAreas then
		self:BuildAreas()
		self:RefreshAreas()
		self:SetMoversEnabled(true)
	end
	RequestSync()
end

-- Stopping while already stopped still puts back a saved set left from an
-- earlier session: turned off in a fight and then reloaded, or saved by
-- another character on the account.
function Module:Stop()
	if not running then
		if K.DB and K.DB.combatTextRestore ~= nil then
			RequestSync()
		end
		return
	end
	running = false
	self:StopFeature("Feeds")
	self:StopFeature("Alerts")
	self:StopFeature("CVarGuard")
	RequestSync()
	if self.ClearAreas then
		self:ClearAreas()
		self:SetMoversEnabled(false)
	end
	if self.RefreshLowHealth then
		self:RefreshLowHealth()
	end
end

-- Later files hook in here: the alerts re-read the spell list when it changed,
-- and the engine re-reads each area's style and re-fonts its lines.
function Module:Refresh()
	if self.RefreshCooldownList then
		self:RefreshCooldownList()
	end
	if self.RefreshAreas then
		self:RefreshAreas()
	end
	if self.RefreshLowHealth then
		self:RefreshLowHealth()
	end
end

-- Start or stop to match the option, then push the other settings through.
function Module:Apply()
	if C.CombatText.Enable then
		self:Start()
	else
		self:Stop()
	end
	if running then
		self:Refresh()
	end
end

-- The Test button: a few sample lines in each area so the settings can be judged
-- without a fight. Does nothing while the module is off.
function Module:Test()
	if not running or not self.Spawn then
		return
	end
	local icon = "Interface/ICONS/Spell_Fire_FlameBolt"
	self:Spawn("Incoming", { fmt = "-%s", value = "1,284", color = K.Colors.negative })
	self:Spawn("Incoming", { fmt = "+%s", value = "846", color = K.Colors.positive })
	self:Spawn("Incoming", { text = L["Dodge"], color = K.Colors.muted })
	self:Spawn("Outgoing", { fmt = "%s", value = "2,310", color = K.SchoolColor(4), icon = icon })
	local crit = C.CombatText.CritHighlight and K.Colors.highlight or K.SchoolColor(4)
	self:Spawn("Outgoing", { fmt = "%s", value = "4,675", color = crit, icon = icon, crit = true })
	self:Spawn("Alerts", { text = L["+Combat"], color = K.Colors.accent })
	if self.PreviewLowHealth then
		self:PreviewLowHealth()
	end
end

function Module:OnEnable()
	self:Apply()
end
