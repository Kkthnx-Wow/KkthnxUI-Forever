--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Auras/Preview.lua
	Purpose:
		Placeholder icons for the player buffs, debuffs and weapon enchants, to judge
		size, spacing and position. Blizzard's container only ever holds real auras,
		so the icons are drawn on the holders. Toggled with /kk auras.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Auras")

local _G = _G
local CreateFrame = CreateFrame
local GetTime = GetTime

local PLACEHOLDER = "Interface\\ICONS\\Spell_Nature_MoonGlow"

-- The dispel school colors the engine tints real debuffs with.
local DISPEL_TINTS = {
	{ 0.20, 0.60, 1.00 }, -- Magic
	{ 0.60, 0.00, 1.00 }, -- Curse
	{ 0.60, 0.40, 0.00 }, -- Disease
	{ 0.00, 0.60, 0.00 }, -- Poison
}

-- The raid-frame dispel badges, in the same order as the tints above.
local DISPEL_ATLASES = {
	"RaidFrame-Icon-DebuffMagic",
	"RaidFrame-Icon-DebuffCurse",
	"RaidFrame-Icon-DebuffDisease",
	"RaidFrame-Icon-DebuffPoison",
}

-- Seconds, so the preview shows every unit a timer can have.
local SAMPLE_TIMES = { 45, 3540, 7200, 172800 }

-- Laid out as the real container grows: from the top right, leftward, then down
-- after perRow. shift moves the block left by that many cells, as the real one
-- makes room for weapon enchants (MakeRoomForEnchants).
local function FillBlock(store, holder, count, size, perRow, spacing, tints, shift)
	if not holder then
		return
	end
	local step = size + spacing
	local rowStep = size + K.AuraTimerLineSpacing(size, spacing)
	local formatter = K.GetAuraDurationFormatter(C.Auras.TimerClassColor)
	for i = 1, count do
		local icon = store[i]
		if not icon then
			icon = CreateFrame("Frame", nil, holder)
			local tex = icon:CreateTexture(nil, "ARTWORK")
			tex:SetPoint("TOPLEFT", icon, "TOPLEFT", 1, -1)
			tex:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
			tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			tex:SetTexture(PLACEHOLDER)
			K.CreateBorder(icon)
			local badge = icon:CreateTexture(nil, "OVERLAY", nil, 3)
			badge:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
			icon.Badge = badge
			local timer = K.AuraIconText(icon, size, K.AuraTimerSize(size))
			timer:SetDrawLayer("OVERLAY", 7)
			timer:SetPoint("CENTER", icon, "BOTTOM", 0, 0)
			timer:SetText(formatter and formatter:FormatNumber(SAMPLE_TIMES[(i - 1) % #SAMPLE_TIMES + 1]) or "")
			store[i] = icon
		end
		icon:SetFrameLevel(holder:GetFrameLevel() + 10)
		icon:SetSize(size, size)
		icon.Badge:SetSize(size * 0.45, size * 0.45)
		local col = (i - 1) % perRow
		local row = math.floor((i - 1) / perRow)
		icon:ClearAllPoints()
		icon:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -((shift or 0) + col) * step, -row * rowStep)

		if tints and icon.KKUI_Border then
			local slot = ((i - 1) % #tints) + 1
			local tint = tints[slot]
			K.SetBorderColor(icon.KKUI_Border, tint[1], tint[2], tint[3])
			icon.Badge:SetAtlas(DISPEL_ATLASES[slot])
			icon.Badge:Show()
		else
			if icon.KKUI_Border then
				K.ResetBorderColor(icon.KKUI_Border)
			end
			icon.Badge:Hide()
		end
		icon:Show()
	end
	for i = count + 1, #store do
		store[i]:Hide()
	end
end

local function HideStore(store)
	for _, icon in ipairs(store) do
		icon:Hide()
	end
end

function Module:RefreshPreview()
	if not self.PreviewOn then
		return
	end
	local db = C.Auras
	-- More than one row of each, so wrapping shows. The enchant stand-ins take the
	-- start of the buff row when they hang off the buff block.
	local enchantShift = (self.EnchantButtons and self.enchantAnchor) and #self.EnchantButtons or 0
	FillBlock(self.PreviewBuffs, _G.KKUI_PlayerBuffsAnchor, db.PerRow + 4, db.BuffSize, db.PerRow, db.Spacing, nil, enchantShift)
	FillBlock(self.PreviewDebuffs, _G.KKUI_PlayerDebuffsAnchor, db.PerRow + 4, db.DebuffSize, db.PerRow, db.Spacing, DISPEL_TINTS)
end

function Module:ToggleTest()
	local db = C.Auras
	if not db.Enable then
		K.Print(L["Enable the aura display first."])
		return
	end
	-- Switched on, but not built before the reload.
	if not _G.KKUI_PlayerBuffsAnchor then
		K.Print(L["Takes effect after a reload."])
		return
	end

	self.PreviewOn = not self.PreviewOn
	self.PreviewBuffs = self.PreviewBuffs or {}
	self.PreviewDebuffs = self.PreviewDebuffs or {}

	if self.PreviewOn then
		self:RefreshPreview()

		if self.EnchantButtons then
			for _, button in ipairs(self.EnchantButtons) do
				button.Icon:SetTexture(PLACEHOLDER)
				button.Cooldown:SetCooldown(GetTime() - 60, 300)
				button.ends = nil
				button:Show()
			end
			if self.WeaponEnchant then
				self.WeaponEnchant:Show()
			end
		end
		K.Print(L["Aura preview on. Run /kk auras again to clear."])
	else
		HideStore(self.PreviewBuffs)
		HideStore(self.PreviewDebuffs)
		if self.UpdateWeaponEnchants then
			self:UpdateWeaponEnchants()
		end
		K.Print(L["Aura preview off."])
	end
end
