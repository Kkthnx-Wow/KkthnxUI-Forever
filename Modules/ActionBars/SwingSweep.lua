--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/SwingSweep.lua
	Purpose:
		Heroic Strike, Cleave, Maul and Raptor Strike go off on your next main
		hand swing and show no cooldown while they wait. A button holding one of
		them shows that swing instead: every main hand PLAYER_SWING starts a
		tinted sweep for the swing's length, so you can see when the queued
		attack lands.

		The spells are every rank of each, the class spells flagged "on next
		swing" in the Forever 1.60.1.71091 spell data. The sweep is a Cooldown of
		our own under the button's real one, so Raptor Strike's own cooldown
		still draws on top and the library's cooldown is never touched. Nothing
		runs between swings.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("ActionBars")

local CreateFrame = CreateFrame
local GetActionInfo = GetActionInfo
local GetTime = GetTime
local IsSecret = K.IsSecret
local next = next
local pairs = pairs

local NEXT_SWING = {
	-- Heroic Strike
	[78] = true, [284] = true, [285] = true, [1608] = true, [11564] = true,
	[11565] = true, [11566] = true, [11567] = true, [25286] = true,
	-- Cleave
	[845] = true, [7369] = true, [11608] = true, [11609] = true, [20569] = true,
	-- Maul
	[6807] = true, [6808] = true, [6809] = true, [8972] = true, [9745] = true,
	[9880] = true, [9881] = true,
	-- Raptor Strike
	[2973] = true, [14260] = true, [14261] = true, [14262] = true, [14263] = true,
	[14264] = true, [14265] = true, [14266] = true,
}

-- Buttons holding a next-swing attack right now.
local holding = {}

-- The spell a slot casts, a macro's spell included, or nil.
local function SlotSpell(slot)
	local actionType, id, subType = GetActionInfo(slot)
	if not id or IsSecret(id) then
		return nil
	end
	if actionType == "spell" or (actionType == "macro" and subType == "spell") then
		return id
	end
end

local function Sweep(button)
	local sweep = button.KKUI_SwingSweep
	if not sweep then
		sweep = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
		sweep:SetAllPoints(button.icon or button)
		sweep:SetDrawEdge(false)
		sweep:SetDrawBling(false)
		sweep:SetHideCountdownNumbers(true)
		sweep:SetReverse(true)
		local accent = K.Colors.accent
		sweep:SetSwipeColor(accent[1], accent[2], accent[3], 0.45)
		-- At the button's own level, so the real cooldown one level up draws over it.
		sweep:SetFrameLevel(button:GetFrameLevel())
		button.KKUI_SwingSweep = sweep
	end
	return sweep
end

local function Check(button)
	local slot = Module.Kit:GetSlot(button)
	local spell = slot and SlotSpell(slot)
	if spell and NEXT_SWING[spell] then
		holding[button] = true
	elseif holding[button] then
		holding[button] = nil
		if button.KKUI_SwingSweep then
			button.KKUI_SwingSweep:Clear()
		end
	end
end

local function ClearAll()
	for button in pairs(holding) do
		if button.KKUI_SwingSweep then
			button.KKUI_SwingSweep:Clear()
		end
	end
end

function Module:SetupSwingSweep()
	if not C.ActionBar.SwingSweep or not (self.Kit and Enum.PlayerSwingType) then
		return
	end
	local mainHand = Enum.PlayerSwingType.MainHand

	for button in self.Kit:IterateButtons() do
		Check(button)
	end
	-- Fired whenever a button redraws, which covers a new action in the slot, a
	-- page change and a form swap.
	self.Kit.RegisterCallback(holding, "ButtonUpdated", function(_, button)
		Check(button)
	end)

	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("PLAYER_SWING")
	-- Auto attack off and death both end the swing the sweep is showing.
	watcher:RegisterEvent("PLAYER_LEAVE_COMBAT")
	watcher:RegisterEvent("PLAYER_DEAD")
	watcher:SetScript("OnEvent", function(_, event, duration, swingType)
		if event ~= "PLAYER_SWING" then
			ClearAll()
			return
		end
		if swingType ~= mainHand or not next(holding) or not duration or IsSecret(duration) then
			return
		end
		local now = GetTime()
		for button in pairs(holding) do
			if button:IsVisible() then
				Sweep(button):SetCooldown(now, duration)
			end
		end
	end)
end
