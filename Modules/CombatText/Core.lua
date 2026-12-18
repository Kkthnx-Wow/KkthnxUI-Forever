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

-- A CVar the game will not read or write gives nil or false here instead of
-- an error, so a refusal never stops the module halfway.
local function ReadCVar(cvar)
	local ok, value = pcall(GetCVar, cvar)
	if ok then
		return value
	end
end

local function WriteCVar(cvar, value)
	local ok, success = pcall(SetCVar, cvar, value)
	return ok and success ~= false
end

-- Turn Blizzard's combat text CVars off while the module runs and put them back
-- when it stops. The player's values are saved once, only when no saved set
-- exists, so a second start or a login with the module on never saves our own
-- zeros as theirs. The set lives in K.DB, account wide like the CVars.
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
		if db.combatTextRestore == nil then
			local saved = {}
			for _, cvar in ipairs(CVARS) do
				saved[cvar] = ReadCVar(cvar)
			end
			db.combatTextRestore = saved
		end
		for _, cvar in ipairs(CVARS) do
			if ReadCVar(cvar) ~= "0" then
				WriteCVar(cvar, 0)
			end
		end
	else
		local saved = db.combatTextRestore
		if saved then
			local left = false
			for _, cvar in ipairs(CVARS) do
				local value = saved[cvar]
				if value ~= nil then
					local current = ReadCVar(cvar)
					if current ~= nil and (current ~= "0" or WriteCVar(cvar, value)) then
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
	if type(name) ~= "string" or type(value) ~= "string" or IsSecret(name) or IsSecret(value) or value == "0" then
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

function Module:SetupCVarGuard()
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
	self:Spawn("Alerts", { text = L["Low Health"], color = K.Colors.warning, crit = true })
end

function Module:OnEnable()
	self:Apply()
end
