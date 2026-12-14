--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/PetMood.lua
	Purpose:
		Flash one line in the middle of the screen when a hunter's pet drops to
		Unhappy, with the damage it now does, so a hungry pet is noticed before
		it starts losing loyalty. An option warns at Content too.

		It only speaks when the mood goes down. The mood at login, after a
		reload and when a pet is called or swapped is learned without a word. A
		drop during a fight waits for the fight to end, and is dropped if the pet
		was fed in the meantime. Each mood warns at most once every ten minutes.
		The lasting reminder is the Feed Pet icon in Reminders and the face on
		the pet frame; this is only the moment it changes.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local format = string.format
local GetTime = GetTime
local InCombatLockdown = InCombatLockdown

local UNHAPPY, CONTENT = 1, 2
local COOLDOWN = 600

-- r, g, b and text for each mood that can warn.
local STYLE = {
	[UNHAPPY] = { 1, 0.27, 0.27, L["Pet unhappy: %d%% damage"] },
	[CONTENT] = { 1, 0.82, 0, L["Pet content: %d%% damage"] },
}

local alert
local last -- the mood we last saw, nil with no pet
local held -- a mood that dropped in combat, shown when it ends
local warnedAt = {} -- mood -> GetTime() of its last warning

local function Happiness()
	local happiness, damage = C_PetInfo.GetPetHappiness()
	return happiness, damage
end

local function Wanted(happiness)
	if happiness == CONTENT and not C.QoL.PetMoodContent then
		return false
	end
	local at = warnedAt[happiness]
	return STYLE[happiness] ~= nil and not (at and GetTime() - at < COOLDOWN)
end

local function Warn(happiness, damage)
	local style = STYLE[happiness]
	warnedAt[happiness] = GetTime()
	alert:Flash(format(style[4], damage or 100), style[1], style[2], style[3])
end

-- Note the mood without a word: login, reload, a pet called or swapped.
local function Learn()
	held = nil
	last = Happiness()
end

local function OnPetChanged(_, _, unit)
	if unit == "player" then
		Learn()
	end
end

local function OnHappiness(_, _, unit)
	if unit and unit ~= "pet" then
		return
	end
	local happiness, damage = Happiness()
	if happiness and last and happiness < last and Wanted(happiness) then
		if InCombatLockdown() then
			held = happiness
		else
			Warn(happiness, damage)
		end
	end
	last = happiness
end

local function OnCombatEnd()
	if not held then
		return
	end
	local happiness, damage = Happiness()
	-- Fed during the fight, or the pet is gone: nothing to say.
	if happiness and happiness <= held and Wanted(happiness) then
		Warn(happiness, damage)
	end
	held = nil
end

function Module:SetupPetMoodAlert()
	if K.Class ~= "HUNTER" or not (C_PetInfo and C_PetInfo.GetPetHappiness) then
		return
	end
	-- Below the other centre alerts: the -Combat text shows on the same event
	-- as a warning held through a fight.
	alert = self:RegisterAlert("PetMoodAlert", L["Pet Mood Alert"], "CENTER", 90)
	self:RegisterEvent("UNIT_HAPPINESS", OnHappiness)
	-- Not RegisterUnitEvent: the module's unit frame for UNIT_PET is shared
	-- with Reminders, and a narrower unit list here would replace its own.
	self:RegisterEvent("UNIT_PET", OnPetChanged)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", Learn)
	self:RegisterEvent("PLAYER_REGEN_ENABLED", OnCombatEnd)
	Learn()
end

function Module:StopPetMoodAlert()
	held, last = nil, nil
	if alert then
		alert:Clear()
	end
end
