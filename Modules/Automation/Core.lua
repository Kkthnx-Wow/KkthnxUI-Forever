--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Automation/Core.lua
	Purpose:
		A home for automations. This file owns the module and turns each one on from
		its own file, so every one stays self contained and easy to add to:
			DeclineDuel.lua  turn away duel and pet-battle duel requests
			MovieSkip.lua    skip cinematics and movies
			AutoAccept.lua   accept summons, resurrections and friend invites
			WhisperInvite.lua  invite whoever whispers a chosen keyword
			BattlegroundRelease.lua  release on death in a battleground
			AutoRepair.lua   repair gear at a merchant, optionally on guild funds
			SellJunk.lua     sell grey items when a merchant opens
			Restock.lua      a merchant button that tops up the amounts you set
			Quest.lua        hands-off questing (Accept/TurnIn/Gossip handlers)
		Each handler re-checks its own toggle when it fires, so changes apply
		without a reload.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("Automation")

local GetTime = GetTime
local IsShiftKeyDown = IsShiftKeyDown

-- Holding Shift while a merchant opens leaves selling and repairing to you for
-- that visit. Both merchant automations ask here, in either order, and the
-- note in chat is printed once per opening.
local skipNotedAt
function Module:MerchantSkipped()
	if not (C.Automation.ShiftSkipsMerchant and IsShiftKeyDown()) then
		return false
	end
	local now = GetTime()
	if skipNotedAt ~= now then
		skipNotedAt = now
		K.Print(L["Shift held, nothing sold or repaired this visit."])
	end
	return true
end

function Module:OnEnable()
	-- The small quality-of-life automations share one toggle.
	if C.Automation.Enable then
		if self.SetupDeclineDuel then
			self:SetupDeclineDuel()
		end
		if self.SetupMovieSkip then
			self:SetupMovieSkip()
		end
		if self.SetupAutoRepair then
			self:SetupAutoRepair()
		end
		if self.SetupSellJunk then
			self:SetupSellJunk()
		end
		if self.SetupRestock then
			self:SetupRestock()
		end
		if self.SetupAutoAccept then
			self:SetupAutoAccept()
		end
		if self.SetupBattlegroundRelease then
			self:SetupBattlegroundRelease()
		end
		if self.SetupWhisperInvite then
			self:SetupWhisperInvite()
		end
	end

	-- Hands-off questing (Quest.lua) has its own C.AutoQuest toggle, so it runs
	-- independently of the small-automations toggle above.
	if self.SetupQuests then
		self:SetupQuests()
	end
end
