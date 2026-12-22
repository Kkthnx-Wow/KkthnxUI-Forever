--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/Core.lua
	Purpose:
		Small quality of life features, one per file, most off until switched on.
		This file owns the module, starts each feature whose toggle is set, and
		provides the one piece they share: a centre screen alert text.

			CombatAlert.lua      +Combat and -Combat text on entering or leaving combat
			Durability.lua       a pulsing warning when gear is badly worn
			GroupDeath.lua       "name DIED" text when a group member dies
			HideErrors.lua       quiet the red error spam, keep the useful ones
			HideTips.lua         turn off tutorial pop ups and help tips
			SecondaryStats.lua   class combat stats readout
			RareAlert.lua        announce rares that appear on the minimap
			BlockInvites.lua     turn away group and guild invites and whispers from strangers
			QuestAnnounce.lua    tell the group about accepted and finished quests
			AchievementShot.lua  take a screenshot when an achievement is earned
			AutoLog.lua          turn combat logging on in raids
			LevelAnnouncer.lua   say how long each level took when you ding
			LootSparkle.lua      keep the sparkle on lootable quest items
			CameraDistance.lua   let the camera pull back to the game's farthest setting
			FastLoot.lua         take all loot at once when auto looting
			Reminders.lua        clickable icons for missing buffs, enchants, pet and talents
			TrainAll.lua         a Train All button on class and profession trainers
			QuestLevels.lua      quest levels in NPC quest lists and quest text titles
			QuickDelete.lua      fill in the word the game asks for before deleting a good item
			TradeInfo.lua        say who you are trading with on the trade window
			FlightMap.lua        open the flight map straight from a flight master
			FlightTimes.lua      time each flight, show it on the flight map and count down in the air
			FlightLengths.lua    the flown length of each route, used to estimate unflown ones
			RareCard.lua         the card RareAlert shows, with waypoint and target buttons
			BreathWarning.lua    a countdown before drowning or fatigue kills you
			ShutdownWarning.lua  a countdown when the server announces a restart or shutdown
			PetMood.lua          one line when a hunter's pet drops to Unhappy
			CancelBuffs.lua      take off listed buffs such as costumes as soon as they land
			FishingBar.lua       a fishing bar with pole, lure and cast buttons, and louder fishing sounds

		A feature only registers its events when its toggle is on, so a switched
		off feature costs nothing. Every toggle switches at once, see FEATURES
		below.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("QoL")
Module.enableAfterCombat = true

local CreateFrame = CreateFrame
local UIParent = UIParent

-- ---------------------------------------------------------------------------
-- Shared alert text
-- ---------------------------------------------------------------------------
-- Module:NewAlert(key, label, point, yOffset) returns a small object that owns
-- one frame and one mover. Only features that are switched on register an alert,
-- so a feature that is off never builds one.
--
--   alert:Flash(text, r, g, b)   fade in, hold, fade out
--   alert:Pulse(text, r, g, b)   stay up and pulse until Clear
--   alert:Clear()                hide it
--   alert:Restyle()              re-read the size setting
local alertMixin = {}
alertMixin.__index = alertMixin

local HOLD_SECONDS = 1.6

function alertMixin:Build()
	if self.frame then
		return self.frame
	end

	local frame = CreateFrame("Frame", nil, UIParent)
	frame:SetFrameStrata("HIGH")
	frame:EnableMouse(false)
	frame:Hide()

	local text = frame:CreateFontString(nil, "OVERLAY")
	text:SetPoint("CENTER")
	frame.Text = text

	-- One group for a single flash, one looping group for a pulse.
	local flash = frame:CreateAnimationGroup()
	local fadeIn = flash:CreateAnimation("Alpha")
	fadeIn:SetFromAlpha(0)
	fadeIn:SetToAlpha(1)
	fadeIn:SetDuration(0.15)
	fadeIn:SetOrder(1)
	local hold = flash:CreateAnimation("Alpha")
	hold:SetFromAlpha(1)
	hold:SetToAlpha(1)
	hold:SetDuration(HOLD_SECONDS)
	hold:SetOrder(2)
	local fadeOut = flash:CreateAnimation("Alpha")
	fadeOut:SetFromAlpha(1)
	fadeOut:SetToAlpha(0)
	fadeOut:SetDuration(0.6)
	fadeOut:SetOrder(3)
	flash:SetScript("OnFinished", function()
		frame:Hide()
	end)

	local pulse = text:CreateAnimationGroup()
	local dim = pulse:CreateAnimation("Alpha")
	dim:SetFromAlpha(1)
	dim:SetToAlpha(0.3)
	dim:SetDuration(0.5)
	dim:SetOrder(1)
	local lift = pulse:CreateAnimation("Alpha")
	lift:SetFromAlpha(0.3)
	lift:SetToAlpha(1)
	lift:SetDuration(0.5)
	lift:SetOrder(2)
	pulse:SetLooping("REPEAT")

	frame:SetScript("OnHide", function()
		flash:Stop()
		pulse:Stop()
	end)

	frame.flash, frame.pulse = flash, pulse
	self.frame = frame
	self:Restyle()

	K.CreateMover(frame, self.key, self.label, { self.point, UIParent, self.point, 0, self.yOffset })
	return frame
end

function alertMixin:Restyle()
	local frame = self.frame
	if not frame then
		return
	end
	local size = C.QoL.AlertSize or 24
	K.SetFont(frame.Text, size, K.FontOutlineStyle())
	frame:SetSize(size * 8, size + 14)
end

function alertMixin:Show(text, r, g, b)
	local frame = self:Build()
	frame.flash:Stop()
	frame.pulse:Stop()
	frame.Text:SetText(text)
	frame.Text:SetTextColor(r or 1, g or 1, b or 1)
	frame:SetAlpha(1)
	frame:Show()
	return frame
end

function alertMixin:Flash(text, r, g, b)
	self:Show(text, r, g, b).flash:Play()
end

function alertMixin:Pulse(text, r, g, b)
	self:Show(text, r, g, b).pulse:Play()
end

function alertMixin:Clear()
	if self.frame then
		self.frame:Hide()
	end
end

function Module:NewAlert(key, label, point, yOffset)
	return setmetatable({ key = key, label = label, point = point or "CENTER", yOffset = yOffset or 0 }, alertMixin)
end

-- ---------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------
-- Each feature file attaches a Setup function. They are started in this order.
-- A third field marks a feature that switches on and off without a reload: its
-- events come off through StopFeature, and a Stop method name, when given, undoes
-- the rest. Hooks made with self:SecureHook or self:HookScript come off with the
-- events.
local FEATURES = {
	{ "CombatAlert", "SetupCombatAlert", "StopCombatAlert" },
	{ "LowDurability", "SetupDurability", "StopDurability" },
	{ "BreathWarning", "SetupBreathWarning", "StopBreathWarning" },
	{ "ShutdownWarning", "SetupShutdownWarning", "StopShutdownWarning" },
	{ "PetMoodAlert", "SetupPetMoodAlert", "StopPetMoodAlert" },
	{ "GroupDeath", "SetupGroupDeath", "StopGroupDeath" },
	{ "HideErrors", "SetupHideErrors", "StopHideErrors" },
	{ "HideTips", "SetupHideTips", "StopHideTips" },
	{ "SecondaryStats", "SetupSecondaryStats", "StopSecondaryStats" },
	{ "RareAlert", "SetupRareAlert", "StopRareAlert" },
	{ "BlockInvites", "SetupBlockInvites", "StopBlockInvites" },
	{ "BlockGuildInvites", "SetupBlockGuildInvites", "StopBlockGuildInvites" },
	{ "BlockWhispers", "SetupBlockWhispers", "StopBlockWhispers" },
	{ "QuestAnnounce", "SetupQuestAnnounce", "StopQuestAnnounce" },
	{ "AchievementShot", "SetupAchievementShot", true },
	{ "AutoLog", "SetupAutoLog", "RestoreAutoLog" },
	{ "LevelAnnouncer", "SetupLevelAnnouncer", true },
	{ "QuickDelete", "SetupQuickDelete", true },
	{ "TradeInfo", "SetupTradeInfo", "StopTradeInfo" },
	{ "FastLoot", "SetupFastLoot", true },
	{ "ConfirmBoPSolo", "SetupBoPConfirm", true },
	{ "Reminders", "SetupReminders", "StopReminders" },
	{ "TrainAll", "SetupTrainAll", "StopTrainAll" },
	{ "QuestLevels", "SetupQuestLevels", true },
	{ "FishingBar", "SetupFishingBar", "StopFishingBar" },
	{ "FishingSounds", "SetupFishingSounds", "StopFishingSounds" },
	{ "FlightMap", "SetupFlightMap", true },
	{ "FlightTimes", "SetupFlightTimes", "StopFlightTimes" },
	{ "CancelBuffs", "SetupCancelBuffs", "StopCancelBuffs" },
}

local featureByKey = {}
for _, feature in ipairs(FEATURES) do
	featureByKey[feature[1]] = feature
end

function Module:OnEnable()
	for _, feature in ipairs(FEATURES) do
		if C.QoL[feature[1]] then
			self:StartFeature(feature[1], self[feature[2]])
		end
	end
	self.enabled = true

	-- Runs either way. When off it puts back a game setting it changed before.
	if self.UpdateLootSparkle then
		self:UpdateLootSparkle()
	end
	if self.UpdateInteractIcons then
		self:UpdateInteractIcons()
	end
	if self.UpdateCameraDistance then
		self:UpdateCameraDistance()
	end
	if self.RestoreFishingSound then
		self.RestoreFishingSound()
	end
	if self.RestoreAutoLog then
		self:RestoreAutoLog()
	end
end

-- Match a live feature to its toggle, for the options window. Before the module
-- has started (loaded in combat, waiting for it to end) the start does it.
function Module:ApplyFeature(key)
	local feature = featureByKey[key]
	if not (feature and feature[3] and self.enabled) then
		return
	end
	if C.QoL[key] then
		self:StartFeature(key, self[feature[2]])
	elseif self:StopFeature(key) and type(feature[3]) == "string" and self[feature[3]] then
		K.SafeCall(self[feature[3]], self)
	end
end

-- Re-read the alert size on every alert that has been built, for the slider.
function Module:Refresh()
	for _, alert in pairs(self.alerts or {}) do
		alert:Restyle()
	end
end

-- Features create their alerts through here so Refresh can reach them.
function Module:RegisterAlert(key, label, point, yOffset)
	self.alerts = self.alerts or {}
	-- A feature switched off and on again gets its first alert and mover back.
	if self.alerts[key] then
		return self.alerts[key]
	end
	local alert = self:NewAlert(key, label, point, yOffset)
	self.alerts[key] = alert
	-- Built now, hidden, so its mover is there in Move UI before the first alert.
	alert:Build()
	return alert
end
