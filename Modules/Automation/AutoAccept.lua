--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Automation/AutoAccept.lua
	Purpose:
		Three small accept-for-me automations, each off until switched on.

		Summons are accepted after a delay, so a summon into somewhere dangerous can
		still be cancelled by hand, and only once you are out of combat. Resurrection
		requests are accepted out of combat only, so a wipe is never undone mid
		encounter by accident. Group invites are accepted only from friends,
		Battle.net friends and guild members, going by the sender's GUID, and never
		while you are already grouped or queued.

		Each handler checks its toggle when it fires, so a change applies without a
		reload.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Automation")

local C_InstanceEncounter = C_InstanceEncounter
local C_SummonInfo = C_SummonInfo
local C_Timer = C_Timer
local AcceptGroup = AcceptGroup
local AcceptResurrect = AcceptResurrect
local GetCorpseRecoveryDelay = GetCorpseRecoveryDelay
local HideSummonConfirmationDialogs = HideSummonConfirmationDialogs
local InCombatLockdown = InCombatLockdown
local IsInGroup = IsInGroup
local IsSummonConfirmationDialogVisible = IsSummonConfirmationDialogVisible
local PlayerCanTeleport = PlayerCanTeleport
local StaticPopup_FindVisible = StaticPopup_FindVisible
local StaticPopup_Hide = StaticPopup_Hide
local format = string.format
local IsSecret = K.IsSecret

-- Seconds a summon waits before it is taken, long enough to cancel it by hand.
local SUMMON_DELAY = 10

-- ---------------------------------------------------------------------------
-- Summons
-- ---------------------------------------------------------------------------
local function TakeSummon(summoner, area)
	-- The popup may have been answered or replaced during the wait, so only take
	-- the same summon that was announced, while its popup is still open. The last
	-- test is the one Blizzard's own Accept button makes; where it fails the popup
	-- stays for you.
	if not C.Automation.AutoSummon or not IsSummonConfirmationDialogVisible() or not PlayerCanTeleport() then
		return
	end
	if C_SummonInfo.GetSummonConfirmSummoner() == summoner and C_SummonInfo.GetSummonConfirmAreaName() == area then
		C_SummonInfo.ConfirmSummon()
		HideSummonConfirmationDialogs()
	end
end

local summonTimer

local function CancelSummonTimer()
	if summonTimer then
		summonTimer:Cancel()
		summonTimer = nil
	end
end

local function OnSummon()
	-- A new summon gets its own full wait, not the rest of the last one's.
	CancelSummonTimer()
	if not C.Automation.AutoSummon or InCombatLockdown() then
		return
	end
	local summoner = C_SummonInfo.GetSummonConfirmSummoner()
	local area = C_SummonInfo.GetSummonConfirmAreaName()
	if IsSecret(summoner) or IsSecret(area) or not summoner or not area then
		return
	end
	K.Print(format(L["Accepting a summon from %s to %s in %d seconds."], summoner, area, SUMMON_DELAY))
	summonTimer = C_Timer.NewTimer(SUMMON_DELAY, function()
		summonTimer = nil
		if not InCombatLockdown() then
			TakeSummon(summoner, area)
		end
	end)
end

-- ---------------------------------------------------------------------------
-- Resurrections
-- ---------------------------------------------------------------------------
-- A dead player is out of combat even while the group still fights the boss. The
-- popup stays for you then, since the moment to get up is yours to pick.
local function OnResurrect()
	if not C.Automation.AutoResurrect or InCombatLockdown() or C_InstanceEncounter.IsEncounterInProgress() then
		return
	end
	-- After several deaths the game keeps its own Accept button off for a while. The
	-- popup stays, or a refused accept would leave nothing to click.
	if (GetCorpseRecoveryDelay() or 0) > 0 then
		return
	end
	AcceptResurrect()
	StaticPopup_Hide("RESURRECT_NO_TIMER")
	StaticPopup_Hide("RESURRECT_NO_SICKNESS")
	StaticPopup_Hide("RESURRECT")
end

-- ---------------------------------------------------------------------------
-- Group invites
-- ---------------------------------------------------------------------------
local lastInviter

-- Accept through the dialog's own button when it is up. Its OnAccept accepts and
-- marks the dialog, and its OnHide declines any invite that was not marked, so
-- accepting and then hiding it ourselves sent a decline straight after. Run a
-- frame later, since the dialog is shown from the same event.
local function AcceptInvite()
	local dialog = StaticPopup_FindVisible("PARTY_INVITE")
	local button = dialog and dialog.GetButton1 and dialog:GetButton1()
	if button and button:IsEnabled() then
		button:Click()
	else
		AcceptGroup()
	end
end

local function OnInvite(_, _, _, tank, healer, damage, _, _, guid)
	if not C.Automation.AutoInvite or IsSecret(guid) or not guid then
		return
	end
	-- An invite that asks for a role opens its own window, and the role is your pick.
	if tank or healer or damage then
		return
	end
	-- Already grouped, queued, or the same person asking again after a decline.
	local queue = _G.QueueStatusButton
	if IsInGroup() or (queue and queue:IsShown()) or guid == lastInviter then
		return
	end
	if K.IsKnownPlayer(guid) then
		lastInviter = guid
		C_Timer.After(0, AcceptInvite)
	end
end

local function OnRosterUpdate()
	lastInviter = nil
end

function Module:SetupAutoAccept()
	self:RegisterEvent("CONFIRM_SUMMON", OnSummon)
	self:RegisterEvent("CANCEL_SUMMON", CancelSummonTimer)
	self:RegisterEvent("RESURRECT_REQUEST", OnResurrect)
	self:RegisterEvent("PARTY_INVITE_REQUEST", OnInvite)
	self:RegisterEvent("GROUP_ROSTER_UPDATE", OnRosterUpdate)
end

function Module:StopAutoAccept()
	CancelSummonTimer()
end
