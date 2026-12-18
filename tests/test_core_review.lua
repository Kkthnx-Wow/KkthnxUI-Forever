-- Fixes from the Core review: the invisible font is no longer a font choice,
-- shared validation and colour helpers, the tank read asks about restrictions
-- once, the gamepad wait goes through K.DeferCombat, and a highlight host
-- watches its own size instead of growing a watcher frame.

local env = sandbox.env
sandbox:loadCore()
local C = sandbox:setupConfig({})
local K = env.KkthnxUI[1]

-- The invisible font is not offered, and a profile that picked it gets the
-- normal font back.
check(C.Media.Fonts.Blank == nil, "the invisible font is not in the font list")
for name, path in pairs(C.Media.Fonts) do
	check(not tostring(path):find("Invisible"), "no listed font is the invisible one: " .. name)
end
check(K.GetFont("Blank") == C.Media.Fonts.Normal, "a saved Blank font falls back to the normal font")

-- One finite check and one anchor list for import and movers.
check(K.IsFinite(12.5) and K.IsFinite(-3), "plain numbers are finite")
check(not K.IsFinite(0 / 0), "NaN is not finite")
check(not K.IsFinite(math.huge) and not K.IsFinite(-math.huge), "infinity is not finite")
check(not K.IsFinite("5"), "a string is not finite")
check(K.ValidAnchors.TOPLEFT and K.ValidAnchors.CENTER and not K.ValidAnchors.top, "anchor names are the SetPoint ones")

-- ColorHex and RGBToHex give the same code.
check(K.ColorHex({ 0.5, 0.25, 1 }) == K.RGBToHex(0.5, 0.25, 1), "ColorHex and RGBToHex agree")
check(K.ColorHex({ 1, 0, 0 }) == "|cffff0000", "ColorHex still builds the code")

-- A spell asked with the restriction answer passed in skips the restriction calls.
local restrictionCalls = 0
env.Enum.AddOnRestrictionType = { Combat = 1, Encounter = 2, ChallengeMode = 3, PvPMatch = 4 }
env.C_RestrictedActions = {
	IsAddOnRestrictionActive = function()
		restrictionCalls = restrictionCalls + 1
		return false
	end,
}
env.C_Secrets = {
	ShouldSpellAuraBeSecret = function()
		return true
	end,
}
check(K.AuraMayBeWithheld(71, true) == true, "a passed restricted answer is used")
check(K.AuraMayBeWithheld(71, false) == false, "a passed unrestricted answer is used")
check(restrictionCalls == 0, "no restriction checks when the answer is passed")
check(K.AuraMayBeWithheld(71) == false, "without an answer it still asks")
check(restrictionCalls == 4, "and asks every restriction type once")

-- The tank read asks about restrictions once, not once per tank aura.
env.UnitGroupRolesAssigned = function()
	return "NONE"
end
env.C_UnitAuras = {
	GetPlayerAuraBySpellID = function()
		return nil
	end,
}
restrictionCalls = 0
sandbox:fire("UNIT_AURA", "player")
check(K.PlayerIsTank() == false, "no tank aura means not a tank")
check(restrictionCalls == 4, "the tank read made one round of restriction checks, got " .. restrictionCalls)

-- Gamepad frames wait in K.DeferCombat, one job per frame, apart from the
-- IgnoreGamepadNav job keyed by the frame itself.
local shown, hidden = 0, 0
env.InputUtil = {
	IsGamepadUIEnabled = function()
		return true
	end,
}
env.GamepadMode = {
	FrameControlsManager = {
		FrameShown = function()
			shown = shown + 1
		end,
		FrameHidden = function()
			hidden = hidden + 1
		end,
	},
}
local marked = 0
env.SmartNavigation_MarkFrameIgnored = function()
	marked = marked + 1
end
local window = env.CreateFrame("Frame", nil, env.UIParent)
-- Stand-in frames answer unknown keys with a function; a real one has no flag yet.
rawset(window, "KKUI_GamepadFrame", false)
window:Hide()
sandbox.inCombat = true
env.C_RestrictedActions.IsAddOnRestrictionActive = function()
	return sandbox.inCombat
end
K.RegisterGamepadFrame(window)
window:Show()
window.__scripts.OnShow(window)
window:Hide()
window.__scripts.OnHide(window)
window:Show()
window.__scripts.OnShow(window)
K.IgnoreGamepadNav(window)
check(shown == 0 and hidden == 0 and marked == 0, "nothing reaches the gamepad manager in combat")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(shown == 1 and hidden == 0, "after combat the frame is synced once, to its last state")
check(marked == 1, "the IgnoreGamepadNav job for the same frame still runs")

-- A highlight host is our own frame and carries its own size script.
sandbox.onCreateFrame = function(frame)
	rawset(frame, "KKUI_Border", false)
end
local parent = env.CreateFrame("Frame", nil, env.UIParent)
local function CountFrames()
	local n = 0
	for _, frame in ipairs(sandbox.frames) do
		if frame.__type == "Frame" then
			n = n + 1
		end
	end
	return n
end
local before = CountFrames()
local host = K.CreateHighlightBorder(parent, 1, 1, 1, 1)
local added = CountFrames() - before
check(added == 1, "a highlight border adds only its host frame, got " .. added)
check(type(host.__scripts.OnSizeChanged) == "function", "the host watches its own size")
local ok = pcall(host.__scripts.OnSizeChanged, host)
check(ok, "the host's size script runs")

-- TaintScan names regions with the debug helper.
check(type(K.Debug.Describe) == "function", "the debug Describe helper is shared")
check(K.Debug.Describe(nil) == "nil", "Describe prints plain values")

-- SetupUIScale has no init path left and still scales UIParent.
local scaled
env.UIParent.SetScale = function(_, value)
	scaled = value
end
K:SetupUIScale()
check(type(scaled) == "number", "SetupUIScale sets the UIParent scale")
