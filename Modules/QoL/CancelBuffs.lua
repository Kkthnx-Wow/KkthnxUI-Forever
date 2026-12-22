--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/CancelBuffs.lua
	Purpose:
		Take off buffs you never want, such as a holiday costume or the shrink
		and slow fall from Noggenfogger Elixir, the moment they land on you. The
		list is spell IDs you set in the options. /kk buffs prints the buffs you
		have now with their IDs, so a new one is easy to add.

		Cancelling a buff is blocked in combat, so a listed buff that lands
		during a fight comes off as soon as it ends.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local _G = _G
local gmatch = string.gmatch
local tonumber = tonumber
local wipe = wipe

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local CancelUnitBuff = _G.CancelUnitBuff
local IsSecret = K.IsSecret
local canaccesstable = _G.canaccesstable

-- Buffs a player has at once stay well under this.
local MAX_BUFFS = 40

local unwanted = {}
local watcher

local function ReadList()
	wipe(unwanted)
	for id in gmatch(C.QoL.CancelBuffList or "", "%d+") do
		unwanted[tonumber(id)] = true
	end
end

-- Walk the buffs backwards, since removing one moves the ones after it down.
local function CancelListed()
	for index = MAX_BUFFS, 1, -1 do
		local aura = K.GetAuraData("player", index, "HELPFUL")
		if aura then
			local spellID = aura.spellId
			if not IsSecret(spellID) and spellID and unwanted[spellID] then
				CancelUnitBuff("player", index, "HELPFUL")
			end
		end
	end
end

local function Sweep()
	-- Also covers a sweep that waited for a fight to end while this was switched off.
	if not C.QoL.CancelBuffs then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("CancelBuffs", Sweep)
		return
	end
	CancelListed()
end

-- Only sweep when an added buff is on the list, or when the game sends the
-- whole set again. Most aura updates are other buffs ticking.
-- UNIT_AURA is SecretWhenAurasRestricted, so the payload table itself can be
-- out of reach, and indexing one errors.
local function Readable(value)
	return not IsSecret(value) and (type(value) ~= "table" or not canaccesstable or canaccesstable(value))
end

local function OnAura(_, _, _, info)
	if not info or not Readable(info) then
		Sweep()
		return
	end
	local fullUpdate, added = info.isFullUpdate, info.addedAuras
	-- The client can send the payload as secret values, and testing one errors.
	-- What changed is unknown then, so sweep. In combat that waits for it to end.
	if IsSecret(fullUpdate) or not Readable(added) then
		Sweep()
		return
	end
	if fullUpdate then
		Sweep()
		return
	end
	if not added then
		return
	end
	for i = 1, #added do
		local aura = added[i]
		if not Readable(aura) then
			Sweep()
			return
		end
		local spellID = aura and aura.spellId
		if not IsSecret(spellID) and spellID and unwanted[spellID] then
			Sweep()
			return
		end
	end
end

-- Called by the options when the list is edited.
function Module:RefreshCancelBuffs()
	ReadList()
	Sweep()
end

-- /kk buffs. Each current buff with its spell ID.
function Module:PrintBuffs()
	local found = false
	for index = 1, MAX_BUFFS do
		local aura, failed = K.GetAuraData("player", index, "HELPFUL")
		-- A read that threw skips that buff, only a clean nil ends the list.
		if not aura and not failed then
			break
		end
		local spellID, name = aura and aura.spellId, aura and aura.name
		if not IsSecret(spellID) and spellID and not IsSecret(name) and name then
			K.Print(name .. "  " .. K.ColorText("muted", spellID))
			found = true
		end
	end
	if not found then
		K.Print(L["You have no buffs to list."])
	end
end

function Module:SetupCancelBuffs()
	if not CancelUnitBuff then
		return
	end
	ReadList()
	-- A frame of its own. The module keeps one unit event frame per event, and
	-- registering it for the player alone would drop the pet that Reminders
	-- listens to on the same event.
	if not watcher then
		watcher = CreateFrame("Frame")
		watcher:SetScript("OnEvent", OnAura)
	end
	watcher:RegisterUnitEvent("UNIT_AURA", "player")
	Sweep()
end

function Module:StopCancelBuffs()
	if watcher then
		watcher:UnregisterAllEvents()
	end
end
