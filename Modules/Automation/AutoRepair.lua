--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Automation/AutoRepair.lua
	Purpose:
		Repair all gear the moment a repair-capable merchant opens, optionally out
		of guild funds first, then fall back to your own coin.

		How the game handles a guild repair, from the Blizzard merchant code on
		Forever: what the guild can pay is the player's withdraw allowance
		(GetGuildBankWithdrawMoney, -1 for the guild master), capped by the money
		actually in the guild bank (GetGuildBankMoney). Its tooltip shows any rest
		of the bill as "Personal amount to be spent", so a guild repair the guild
		can only partly cover takes the rest from the player. A guild that cannot
		pay at all is refused with ERR_GUILD_NOT_ENOUGH_MONEY.

		Nothing is reported until the game confirms it:
		  gear mended (UPDATE_INVENTORY_DURABILITY, then the bill is read again)
		  or the server refused (UI_ERROR_MESSAGE)
		  or nothing came back in a few seconds.
		A guild attempt that is refused or comes to nothing falls back to the
		player's own money once.

		The amount in chat is worked out from the bill and the guild's share, not
		from the change in the player's money: junk is sold on the same merchant
		visit, and that money would land in the middle.

		With not enough money for the bill, the repair waits on PLAYER_MONEY while
		the merchant stays open, so the coin from the junk sale can pay for it.

		The events are only registered while a repair is in flight or waiting.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Automation")

local math_huge = math.huge
local math_min = math.min
local CanGuildBankRepair = CanGuildBankRepair
local CanMerchantRepair = CanMerchantRepair
local GetGuildBankMoney = GetGuildBankMoney
local GetGuildBankWithdrawMoney = GetGuildBankWithdrawMoney
local GetMoney = GetMoney
local GetRepairAllCost = GetRepairAllCost
local IsInGuild = IsInGuild
local C_Timer = C_Timer
local CoinString = K.CoinString

-- Seconds to wait for the server before an attempt counts as having done
-- nothing, and for the durability events of one repair to settle.
local TIMEOUT = 3
local SETTLE = 0.2

-- The attempt in flight: { cost, guild, guildShare }. nil when idle.
local pending
-- The personal money a repair is waiting for while the merchant is open, or
-- nil.
local waiting
-- The guild refused this visit, so only the player's money is tried again.
local guildRefused = false
local timeoutTimer, settleTimer

local Attempt

local Readable = K.IsReadable

local function Money(copper)
	return CoinString(copper)
end

-- The bill for repairing everything, or nil when nothing needs it.
local function Bill()
	local cost, canRepair = GetRepairAllCost()
	if not (Readable(cost) and Readable(canRepair)) or not canRepair or cost <= 0 then
		return nil
	end
	return cost
end

-- What the guild can pay toward a repair right now. The guild bank balance can
-- read 0 before the bank has been looked at this session, so a 0 balance does
-- not cap the allowance. If it really is empty the server refuses, and that
-- falls back to the player's money.
local function GuildAllowance()
	if guildRefused or not (C.Automation.RepairGuildFunds and IsInGuild() and CanGuildBankRepair()) then
		return 0
	end
	local allowance = GetGuildBankWithdrawMoney()
	local bank = GetGuildBankMoney()
	if not Readable(allowance) then
		return 0
	end
	local known = Readable(bank) and bank > 0
	if allowance == -1 then
		-- Guild master: no personal limit, only the bank balance.
		return known and bank or math_huge
	end
	return known and math_min(allowance, bank) or allowance
end

local function CancelTimers()
	if timeoutTimer then
		timeoutTimer:Cancel()
		timeoutTimer = nil
	end
	if settleTimer then
		settleTimer:Cancel()
		settleTimer = nil
	end
end

local function StopWatching()
	pending = nil
	CancelTimers()
	Module:UnregisterEvent("UPDATE_INVENTORY_DURABILITY", Module.UPDATE_INVENTORY_DURABILITY)
	Module:UnregisterEvent("UI_ERROR_MESSAGE", Module.UI_ERROR_MESSAGE_REPAIR)
	if not waiting then
		Module:UnregisterEvent("MERCHANT_CLOSED", Module.MERCHANT_CLOSED_REPAIR)
	end
end

local function StopWaiting()
	waiting = nil
	Module:UnregisterEvent("PLAYER_MONEY", Module.PLAYER_MONEY_REPAIR)
	if not pending then
		Module:UnregisterEvent("MERCHANT_CLOSED", Module.MERCHANT_CLOSED_REPAIR)
	end
end

local function Report(attempt)
	local guildPaid = attempt.guild and attempt.guildShare or 0
	local personal = attempt.cost - guildPaid
	if guildPaid > 0 and personal > 0 then
		K.Print(L["Repaired for %s (%s from guild funds)."], Money(attempt.cost), Money(guildPaid))
	elseif guildPaid > 0 then
		K.Print(L["Repaired for %s from guild funds."], Money(attempt.cost))
	else
		K.Print(L["Repaired for %s."], Money(attempt.cost))
	end
end

-- Repair now if the money is there, guild share first, or wait for the
-- player's part while the merchant stays open.
local function Decide()
	local cost = Bill()
	if not cost then
		return
	end
	local guild = GuildAllowance()
	if guild >= cost then
		Attempt(cost, true, cost)
		return
	end
	local personal = cost - guild
	if GetMoney() >= personal then
		if guild > 0 then
			-- The guild covers part and the game takes the rest from the player.
			Attempt(cost, true, guild)
		else
			Attempt(cost, false, 0)
		end
		return
	end
	if not waiting then
		K.Print(L["Not enough money to repair (%s). Repairing once you have it, while this merchant is open."], Money(personal))
	end
	waiting = personal
	Module:RegisterEvent("PLAYER_MONEY", Module.PLAYER_MONEY_REPAIR)
	Module:RegisterEvent("MERCHANT_CLOSED", Module.MERCHANT_CLOSED_REPAIR)
end

-- The guild refused or the attempt did nothing. Try once more with the
-- player's money only.
local function FallBack()
	guildRefused = true
	StopWatching()
	Decide()
end

local function Settle()
	settleTimer = nil
	if not pending then
		return
	end
	local remaining = Bill()
	if not remaining then
		local done = pending
		StopWatching()
		Report(done)
	elseif pending.guild then
		-- The guild paid for some of it and the rest was not taken. Pay the rest.
		local done = pending
		done.cost, done.guildShare = done.cost - remaining, done.cost - remaining
		StopWatching()
		if done.cost > 0 then
			Report(done)
		end
		guildRefused = true
		Decide()
	end
	-- A personal repair that left something damaged keeps waiting for more
	-- durability events until the timeout.
end

local function OnTimeout()
	timeoutTimer = nil
	if not pending then
		return
	end
	if pending.guild then
		FallBack()
	else
		StopWatching()
		if Bill() then
			K.Print(L["The repair did not go through."])
		end
	end
end

function Attempt(cost, useGuild, guildShare)
	CancelTimers()
	pending = { cost = cost, guild = useGuild, guildShare = guildShare }
	Module:RegisterEvent("UPDATE_INVENTORY_DURABILITY", Module.UPDATE_INVENTORY_DURABILITY)
	Module:RegisterEvent("UI_ERROR_MESSAGE", Module.UI_ERROR_MESSAGE_REPAIR)
	Module:RegisterEvent("MERCHANT_CLOSED", Module.MERCHANT_CLOSED_REPAIR)
	timeoutTimer = C_Timer.NewTimer(TIMEOUT, OnTimeout)
	-- Called through _G, not a local: the gold ledger hooks the global, and a
	-- cached copy would pass the hook by.
	_G.RepairAllItems(useGuild)
end

function Module:MERCHANT_SHOW_REPAIR()
	if not C.Automation.AutoRepair or pending or not CanMerchantRepair() or self:MerchantSkipped() then
		return
	end
	guildRefused = false
	Decide()
end

-- Durability changes in a burst as each item mends. Read the bill once they
-- settle.
function Module:UPDATE_INVENTORY_DURABILITY()
	if not pending then
		return
	end
	if settleTimer then
		settleTimer:Cancel()
	end
	settleTimer = C_Timer.NewTimer(SETTLE, Settle)
end

-- The payload is (errorType, message). Only the money errors matter here.
function Module:UI_ERROR_MESSAGE_REPAIR(_, _, message)
	if not pending or not Readable(message) then
		return
	end
	if message == _G.ERR_GUILD_NOT_ENOUGH_MONEY and pending.guild then
		FallBack()
	elseif message == _G.ERR_NOT_ENOUGH_MONEY then
		-- A guild attempt the player could not top up is not tried again, or the
		-- same request would repeat on every reply until the merchant closed. A
		-- refused personal repair is left alone for the same reason.
		local guild = pending.guild
		StopWatching()
		if guild then
			guildRefused = true
			Decide()
		end
	end
end

function Module:PLAYER_MONEY_REPAIR()
	if waiting and not pending and GetMoney() >= waiting then
		StopWaiting()
		Decide()
	end
end

-- Walking away from the merchant ends everything, so no watch outlives the
-- visit that started it.
function Module:MERCHANT_CLOSED_REPAIR()
	StopWaiting()
	StopWatching()
end

function Module:SetupAutoRepair()
	self:RegisterEvent("MERCHANT_SHOW", "MERCHANT_SHOW_REPAIR")
end

-- A repair that is waiting for gold or for an answer registered its events after
-- the setup, so they come off here, the same as when the merchant closes.
function Module:StopAutoRepair()
	self:MERCHANT_CLOSED_REPAIR()
end
