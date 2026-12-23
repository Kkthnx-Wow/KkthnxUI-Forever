--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Auras/WeaponEnchant.lua
	Purpose:
		Temporary weapon enchants (poisons, imbues, sharpening stones, oils) next to
		the player buffs. They are not auras, so the aura container never carries
		them.

		Refreshes on WEAPON_ENCHANT_CHANGED and WEAPON_SLOT_CHANGED, as Blizzard's
		buff frame does. A weapon can carry an imbue and a temporary enchant at once.
		C_Item.GetWeaponEnchantInfo lists both, while
		C_PaperDollInfo.GetTemporaryEnchantmentInfo reports only one, the imbue first,
		and is the fallback for a client without the other. The global
		GetWeaponEnchantInfo is a deprecated shim.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Auras")

local _G = _G
local CreateFrame = CreateFrame
local C_PaperDollInfo = C_PaperDollInfo
local C_Item = C_Item
local C_Timer = C_Timer
local ipairs = ipairs
local GetInventoryItemTexture = GetInventoryItemTexture
local GetTime = GetTime
local InCombatLockdown = InCombatLockdown

-- The purple of Blizzard's temporary enchant border, the epic quality color.
local ENCHANT_BORDER = { 0.64, 0.21, 0.93 }
local abs = math.abs
local ceil = math.ceil

-- Inventory slots for the main hand, off hand and ranged weapon, and their
-- Enum.WeaponSlot for C_Item.GetWeaponEnchantInfo (MainHand 0, OffHand 1,
-- Ranged 2).
local SLOTS = { 16, 17, 18 }
local WEAPON_SLOT = { [16] = 0, [17] = 1, [18] = 2 }

-- An imbue and a temporary enchant on each hand. A ranged one takes a free
-- place.
local MAX_BUTTONS = 4

-- Buttons

local function OnEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:SetInventoryItem("player", self.slot)
	GameTooltip:Show()
end

local function OnLeave()
	GameTooltip:Hide()
end

local function CreateButton(parent, size, slot)
	local button = CreateFrame("Frame", nil, parent)
	button:SetSize(size, size)
	button.slot = slot

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.Icon = icon

	local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cd:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
	cd:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	cd:SetReverse(true)
	cd:SetHideCountdownNumbers(false)
	-- Matches the buff timers beside it (Core/AuraContainer.lua) in size, place
	-- and wording.
	local countdown = cd.GetCountdownFontString and cd:GetCountdownFontString()
	if countdown then
		local textSize = K.AuraTimerSize(size)
		K.SetFont(countdown, textSize, "OUTLINE")
		-- Only small text is held below the game's font floor, as on the buffs.
		if textSize < 12 then
			K.ShrinkToAskedSize(countdown, textSize)
		end
		countdown:ClearAllPoints()
		countdown:SetPoint("CENTER", button, "BOTTOM", 0, 0)
	end
	local formatter = K.GetAuraDurationFormatter(C.Auras.TimerClassColor)
	if formatter and cd.SetCountdownFormatter then
		cd:SetCountdownFormatter(formatter)
	end
	button.Cooldown = cd

	K.CreateBorder(button)
	button:EnableMouse(true)
	button:SetScript("OnEnter", OnEnter)
	button:SetScript("OnLeave", OnLeave)
	button:Hide()
	return button
end

-- Refresh

-- The client only gives the remaining time, so it is rounded up to a likely
-- total for the ring to sweep against.
local function DurationBucket(remain)
	if remain <= 60 then
		return 60
	elseif remain <= 600 then
		return 600
	elseif remain <= 1800 then
		return 1800
	end
	return ceil(remain / 3600) * 3600
end

-- Set for the moment the soonest enchant runs out, as the documentation does
-- not say whether expiry raises WEAPON_ENCHANT_CHANGED.
local expiryTimer

local function OnExpiry()
	expiryTimer = nil
	Module:UpdateWeaponEnchants()
end

-- After a login or reload the client reads an enchant's time as zero for a
-- while, and raises no WEAPON_ENCHANT_CHANGED when it arrives. So one without a
-- time is read again once a second, this many times. One on charges stays
-- without a ring.
local RECHECK_TRIES = 10
local recheckLeft = 0

local function Recheck()
	Module:UpdateWeaponEnchants()
end

local function ScheduleRecheck(untimed)
	if not untimed then
		recheckLeft = RECHECK_TRIES
		return
	end
	if K.IsCoalescePending("WeaponEnchant.Recheck") or recheckLeft <= 0 then
		return
	end
	recheckLeft = recheckLeft - 1
	K.Coalesce("WeaponEnchant.Recheck", 1, Recheck)
end

local function ArmExpiry(soonest)
	if expiryTimer then
		expiryTimer:Cancel()
		expiryTimer = nil
	end
	-- A little past the expiry, so the client has dropped the enchant by then.
	if soonest and soonest > 0 then
		expiryTimer = C_Timer.NewTimer(soonest + 0.1, OnExpiry)
	end
end

-- Every enchant on the weapons as { slot, icon, remain }, remain in seconds or
-- nil for one that only runs out on charges. Reused between refreshes.
local entries = {}

local function AddEntry(count, slot, icon, remain)
	local entry = entries[count]
	if not entry then
		entry = {}
		entries[count] = entry
	end
	entry.slot, entry.icon, entry.remain = slot, icon, remain
end

local function CollectEnchants()
	local count = 0
	for _, slot in ipairs(SLOTS) do
		local itemIcon = GetInventoryItemTexture("player", slot)
		if C_Item and C_Item.GetWeaponEnchantInfo then
			for _, enchant in ipairs(C_Item.GetWeaponEnchantInfo(WEAPON_SLOT[slot]) or {}) do
				-- A permanent enchant never runs out, so it has no place beside the buffs.
				local permanent = Enum.ItemEnchantType and enchant.enchantType == Enum.ItemEnchantType.Permanent
				if enchant.hasEnchant and not permanent and count < MAX_BUTTONS then
					count = count + 1
					-- The enchant's own icon tells a poison from the stone on the same weapon.
					local icon = (enchant.enchantIconID and enchant.enchantIconID > 0) and enchant.enchantIconID or itemIcon
					local remain = (enchant.timeLeft and enchant.timeLeft > 0) and enchant.timeLeft / 1000 or nil
					AddEntry(count, slot, icon, remain)
				end
			end
		else
			local info = C_PaperDollInfo.GetTemporaryEnchantmentInfo(slot)
			if info then
				count = count + 1
				AddEntry(count, slot, itemIcon, info.hasExpirationTime and info.remainingTimeMs / 1000 or nil)
			end
		end
	end
	return count
end

function Module:UpdateWeaponEnchants()
	local buttons = self.EnchantButtons
	if not buttons then
		return
	end
	-- /kk auras fills these with stand-ins. An event, the expiry timer or a
	-- re-read would put the real state back mid preview. Turning it off refreshes
	-- them.
	if self.PreviewOn then
		return
	end

	local count = CollectEnchants()
	local soonest
	local untimed = false

	for i = 1, MAX_BUTTONS do
		local button = buttons[i]
		local entry = i <= count and entries[i]
		if entry then
			local slot = entry.slot
			-- A button that now holds another entry has a stale ring, so it restarts.
			local changed = button.slot ~= slot or button.iconID ~= entry.icon
			button.slot = slot
			button.iconID = entry.icon
			button.Icon:SetTexture(entry.icon)

			K.SetBorderColor(button.KKUI_Border, ENCHANT_BORDER[1], ENCHANT_BORDER[2], ENCHANT_BORDER[3], 1)

			local remain = entry.remain
			if remain then
				local ends = GetTime() + remain

				-- Restarting an unchanged timer would reset the sweep on every refresh.
				if changed or not button:IsShown() or abs(ends - (button.ends or 0)) > 1 then
					local duration = DurationBucket(remain)
					button.Cooldown:SetCooldown(ends - duration, duration)
					button.ends = ends
				end

				if not soonest or remain < soonest then
					soonest = remain
				end
			else
				button.Cooldown:Clear()
				button.ends = nil
				untimed = true
			end

			button:Show()
		else
			button.ends = nil
			button.iconID = nil
			button:Hide()
		end
	end

	self.WeaponEnchant:SetShown(count > 0)
	self:MakeRoomForEnchants(count)
	ArmExpiry(soonest)
	ScheduleRecheck(untimed)
end

-- The enchants sit at the start of the buff row, as on Blizzard's buff frame,
-- so the buff block slides left by one button for each. The container carries
-- secure buttons, so a move in combat waits for it to end.
function Module:MakeRoomForEnchants(count)
	local container, anchor = self.Buffs, self.enchantAnchor
	-- Kept for a move already waiting on combat, which takes the latest count.
	self.enchantCount = count
	if not (container and anchor) or self.enchantRoom == count then
		return
	end
	if InCombatLockdown() and container:IsProtected() then
		K.DeferCombat("WeaponEnchantRoom", function()
			Module:MakeRoomForEnchants(Module.enchantCount)
		end)
		return
	end
	self.enchantRoom = count
	local step = (self.enchantSize or C.Auras.BuffSize) + C.Auras.Spacing
	container:ClearAllPoints()
	container:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -count * step, 0)
end

-- Build

-- The icons keep the size they were built at, like the buffs beside them. Runs
-- out of combat only (ApplySettings in Core.lua).
function Module:ApplyEnchantLayout()
	local buttons, holder = self.EnchantButtons, self.WeaponEnchant
	if not buttons then
		return
	end
	local size, spacing = self.enchantSize, C.Auras.Spacing
	local width = MAX_BUTTONS * (size + spacing)
	holder:SetSize(width, size)
	if self.enchantMover then
		self.enchantMover:SetSize(width, size)
		self.enchantPoint[5] = -spacing
		self:FollowDefault(self.enchantMover, self.enchantPoint)
	end
	for i = 2, MAX_BUTTONS do
		buttons[i]:ClearAllPoints()
		buttons[i]:SetPoint("RIGHT", buttons[i - 1], "LEFT", -spacing, 0)
	end
	-- The room for the same number of enchants is a different width now.
	self.enchantRoom = nil
	self:MakeRoomForEnchants(self.enchantCount or 0)
end

function Module:SetupWeaponEnchants()
	if not C.Auras.WeaponEnchant then
		return
	end

	local db = C.Auras
	local size = db.BuffSize
	local step = size + db.Spacing

	-- With the buff block up the row takes the start of the buff row and moves
	-- with that block. Without it, it has a mover of its own.
	local holder = CreateFrame("Frame", "KKUI_WeaponEnchantAnchor", UIParent)
	holder:SetSize(MAX_BUTTONS * step, size)

	local buffs = self.Buffs and _G.KKUI_PlayerBuffsAnchor
	if buffs then
		holder:SetPoint("TOPRIGHT", buffs, "TOPRIGHT", 0, 0)
		self.enchantAnchor = buffs
	else
		local point = { "TOPRIGHT", _G.Minimap or UIParent, "BOTTOMRIGHT", 0, -db.Spacing }
		self.enchantPoint = point
		self.enchantMover = K.CreateMover(holder, "WeaponEnchant", L["Weapon Enchants"], point, MAX_BUTTONS * step, size, "TOPRIGHT")
	end

	self.WeaponEnchant = holder
	self.enchantSize = size
	self.EnchantButtons = {}
	-- UpdateWeaponEnchants sets each button's real slot.
	for i = 1, MAX_BUTTONS do
		local button = CreateButton(holder, size, SLOTS[1])
		if i == 1 then
			button:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, 0)
		else
			button:SetPoint("RIGHT", self.EnchantButtons[i - 1], "LEFT", -db.Spacing, 0)
		end
		self.EnchantButtons[i] = button
	end

	holder:RegisterEvent("WEAPON_ENCHANT_CHANGED")
	holder:RegisterEvent("WEAPON_SLOT_CHANGED")
	holder:RegisterEvent("PLAYER_ENTERING_WORLD")
	holder:SetScript("OnEvent", function(_, event)
		-- A fresh enchant or a new zone gets the full set of re-reads again.
		if event ~= "WEAPON_SLOT_CHANGED" then
			recheckLeft = RECHECK_TRIES
		end
		Module:UpdateWeaponEnchants()
	end)

	self:UpdateWeaponEnchants()
end
