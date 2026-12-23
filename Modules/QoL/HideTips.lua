--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/HideTips.lua
	Purpose:
		Turn off the glowing help tips that point at buttons. The round "i"
		buttons on panels are left out, as Forever hides those itself
		(Blizzard_HelpPlate/Camelot/HelpPlateOverrides.lua).

		Help tips are marked as seen the way Blizzard's close button does it,
		from a post hook. They stay seen after the option is turned off.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("QoL")

local InCombatLockdown = InCombatLockdown

local DRAIN_KEY = "HideTips.Drain"

-- Tips are collected first and hidden afterwards, because hiding one hands its
-- frame back to Blizzard's pool and that changes the set being walked.
local activeTips = {}

local function CloseHelpTips()
	local tips = _G.HelpTip
	if not (tips and tips.framePool) then
		return
	end
	for tip in tips.framePool:EnumerateActive() do
		activeTips[#activeTips + 1] = tip
	end
	for index = #activeTips, 1, -1 do
		local tip = activeTips[index]
		activeTips[index] = nil
		local info = tip.info
		if tip:IsShown() and info and info.cvarBitfield and info.bitfieldFlag then
			SetCVarBitfield(info.cvarBitfield, info.bitfieldFlag, true)
		end
		tip:Hide()
	end
end

-- Queued in combat, so the option can be off by the time it runs.
local function CloseHelpTipsAfterCombat()
	if Module:IsFeatureRunning("HideTips") then
		CloseHelpTips()
	end
end

local function Drain()
	-- Hiding a tip runs Blizzard's close callbacks and pool release from our
	-- code, so in a fight the tips wait for the end of it.
	if InCombatLockdown() then
		K.DeferCombat("HideTips", CloseHelpTipsAfterCombat)
	else
		CloseHelpTips()
	end
end

-- On the next frame, so nothing here runs in the middle of a Blizzard update.
local function Schedule()
	K.Coalesce(DRAIN_KEY, 0, Drain)
end

function Module:SetupHideTips()
	-- Stays at 0 after the option is turned off again. Tutorials can be
	-- switched back on in the game's own interface options.
	SetCVar("showTutorials", "0")

	if _G.HelpTip and _G.HelpTip.Show then
		self:SecureHook(_G.HelpTip, "Show", Schedule)
	end
	-- The option can be switched on in a fight from an options window left open.
	if InCombatLockdown() then
		K.DeferCombat("HideTips", CloseHelpTipsAfterCombat)
	else
		CloseHelpTips()
	end
end

-- Runs after StopFeature has switched the hooks off.
function Module:StopHideTips()
	K.CancelCoalesce(DRAIN_KEY)
end
