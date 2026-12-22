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
local ipairs = ipairs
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

local SMALL_SETUPS = {
	"SetupDeclineDuel",
	"SetupMovieSkip",
	"SetupAutoRepair",
	"SetupSellJunk",
	"SetupAutoAccept",
	"SetupBattlegroundRelease",
	"SetupWhisperInvite",
}

-- What some of them still have going when they are switched off mid-use.
local SMALL_STOPS = {
	"StopAutoRepair",
	"StopSellJunk",
	"StopAutoAccept",
}

local function SetupSmall(self)
	for _, name in ipairs(SMALL_SETUPS) do
		if self[name] then
			self[name](self)
		end
	end
end

-- The small automations share one toggle, the Restock button has one more of its
-- own. Also called when either is changed, so both switch without a reload.
function Module:ApplyAutomation()
	local on = C.Automation.Enable
	if on then
		self:StartFeature("Automation", SetupSmall)
	elseif self:StopFeature("Automation") then
		for _, name in ipairs(SMALL_STOPS) do
			if self[name] then
				self[name](self)
			end
		end
	end
	if on and C.Automation.Restock and self.SetupRestock then
		self:StartFeature("Restock", self.SetupRestock)
	elseif self:StopFeature("Restock") then
		self:StopRestock()
	end
end

function Module:OnEnable()
	self:ApplyAutomation()

	-- Hands-off questing (Quest.lua) has its own C.AutoQuest toggle, so it runs
	-- independently of the small-automations toggle above.
	if self.SetupQuests then
		self:SetupQuests()
	end
end
