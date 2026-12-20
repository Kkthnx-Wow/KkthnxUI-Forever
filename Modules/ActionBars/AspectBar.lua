--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/AspectBar.lua
	Purpose:
		A hunter's aspects on a bar of their own. On this client aspects are plain
		spells, not stance bar forms, so the stance bar never shows them.

		One secure spell button per aspect the client has, created once out of
		combat and cast by name, which picks the highest rank learned. Only the
		ones the hunter knows are laid out, the rest stay hidden. The aspect on
		you is marked checked: one you cast wins over a group aspect from
		another hunter, which is only marked when none of yours is up.

		The bar has the stance bar's settings (size, spacing, per row, opacity,
		mouseover, combat fade, hotkey) and its own mover, above the pet bar by
		default.

		Each aspect has its own key binding (Bindings.xml, KKUI_AspectButton1 to
		9 in the order below), so a key stays on its aspect wherever the button
		sits. They show in the game's key bindings window and in /kk bind. A key
		press follows the game's cast on key down setting, a mouse click always
		casts on release. The library tells them apart (Kit:SetupClicks), since the
		game does not tell an addon's button.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("ActionBars")

local _G = _G
local ipairs = ipairs
local sort = table.sort
local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local ClearOverrideBindings = ClearOverrideBindings
local GetSpellName = C_Spell.GetSpellName
local GetSpellTexture = C_Spell.GetSpellTexture
local GetSpellInfo = C_Spell.GetSpellInfo
local IsSpellUsable = C_Spell.IsSpellUsable
local GetSpellCooldownDuration = C_Spell.GetSpellCooldownDuration
local IsSpellKnown = C_SpellBook.IsSpellKnown
local GetAuraDataBySpellName = C_UnitAuras.GetAuraDataBySpellName
local GetBindingKey = GetBindingKey
local GetBindingText = GetBindingText
local format = string.format
local IsSecret = K.IsSecret
local pcall = pcall
local type = type
local canaccesstable = _G.canaccesstable

-- First ranks, in bar order. The position is also the button's number, and so
-- its binding. A spell this client does not have is skipped, so Viper, Falcon
-- and Lionheart only appear where the game adds them.
local ASPECTS = {
	13165, -- Aspect of the Hawk
	13163, -- Aspect of the Monkey
	415423, -- Aspect of the Viper
	469145, -- Aspect of the Falcon
	409580, -- Aspect of the Lionheart
	5118, -- Aspect of the Cheetah
	13159, -- Aspect of the Pack
	13161, -- Aspect of the Beast
	20043, -- Aspect of the Wild
}

-- What each button casts. Kept out of the button so nothing secure code reads
-- is written by this file.
local spellOf = {}

local Readable = K.IsReadable

-- The binding each button answers to, and its name in the key bindings window.
local function BindingCommand(index)
	return "CLICK KKUI_AspectButton" .. index .. ":LeftButton"
end
Module.AspectBindingCommand = BindingCommand

for index, id in ipairs(ASPECTS) do
	_G["BINDING_NAME_" .. BindingCommand(index)] = GetSpellName(id) or format(L["Aspect Bar Button %d"], index)
end

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------

-- The aspect on you. Your own wins, another hunter's group aspect only counts
-- when none of yours is up. A source that cannot be read counts as another's.
-- While auras are restricted the read can fail or come back out of reach, and
-- then the second return is true so the last known mark stays.
local function ActiveButton(bar)
	local fallback
	for _, button in ipairs(bar.buttons) do
		local spell = spellOf[button]
		if spell.known then
			local ok, aura = pcall(GetAuraDataBySpellName, "player", spell.name, "HELPFUL")
			if not ok or IsSecret(aura) or (type(aura) == "table" and canaccesstable and not canaccesstable(aura)) then
				return nil, true
			end
			-- A withheld aura gives no answer at all, which is not the same as down.
			if aura == nil and K.AuraMayBeWithheld(spell.id) then
				return nil, true
			end
			if aura then
				local source = aura.sourceUnit
				if Readable(source) and source == "player" then
					return button
				end
				fallback = fallback or button
			end
		end
	end
	return fallback
end

local function UpdateChecked(bar)
	local active, unreadable = ActiveButton(bar)
	if unreadable then
		-- A click has just flipped its own button, so the last known mark goes back.
		active = bar.active
	end
	bar.active = active
	for _, button in ipairs(bar.buttons) do
		button:SetChecked(button == active)
	end
end

-- Grey while it cannot be cast, blue while the mana is short, as the action
-- buttons are tinted.
local function UpdateUsable(bar)
	local mana = C.ActionBar.ManaColor or { 0.5, 0.5, 1.0 }
	for _, button in ipairs(bar.buttons) do
		local spell = spellOf[button]
		if spell.known then
			local usable, noMana = IsSpellUsable(spell.name)
			if not (Readable(usable) and Readable(noMana)) or usable then
				button.icon:SetVertexColor(1, 1, 1)
			elseif noMana then
				button.icon:SetVertexColor(mana[1], mana[2], mana[3])
			else
				button.icon:SetVertexColor(0.4, 0.4, 0.4)
			end
		end
	end
end

-- The duration object path, so no cooldown value is ever compared.
local function UpdateCooldowns(bar)
	for _, button in ipairs(bar.buttons) do
		local spell = spellOf[button]
		if spell.known then
			local duration = GetSpellCooldownDuration(spell.name)
			if duration then
				button.cooldown:SetCooldownFromDurationObject(duration)
			else
				button.cooldown:Clear()
			end
		end
	end
end

-- The first key bound to each button, shortened by the hotkey hook.
local function UpdateHotKeys(bar)
	for _, button in ipairs(bar.buttons) do
		local key = GetBindingKey(BindingCommand(spellOf[button].order))
		button.HotKey:SetText(key and GetBindingText(key, true) or "")
	end
end

-- The saved bindings click a button as the left mouse button would, which cannot
-- be told from the mouse. Each key is sent on as a key press instead. Called from
-- ReassignBindings, out of combat.
function Module:RouteAspectKeys()
	local bar = self.bars.AspectBar
	if not bar then
		return
	end
	ClearOverrideBindings(bar)
	for _, button in ipairs(bar.buttons) do
		self.RouteKeys(bar, BindingCommand(spellOf[button].order), button)
	end
end

-- The rank that would be cast, for the tooltip.
local function ShowTooltip(self)
	local spell = spellOf[self]
	if not spell or _G.GameTooltip:IsForbidden() then
		return
	end
	local info = GetSpellInfo(spell.name)
	_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
	_G.GameTooltip:SetSpellByID(info and info.spellID or spell.id)
	_G.GameTooltip:Show()
end

local function HideTooltip(self)
	if not _G.GameTooltip:IsForbidden() and _G.GameTooltip:IsOwned(self) then
		_G.GameTooltip:Hide()
	end
end

-- ---------------------------------------------------------------------------
-- Buttons and layout
-- ---------------------------------------------------------------------------

local function CreateAspectButton(bar, index, id, name)
	local button = CreateFrame("CheckButton", "KKUI_AspectButton" .. index, bar, "SecureActionButtonTemplate")
	-- The library's clicks: a bound key can cast on press, a mouse click always
	-- casts on release. RouteAspectKeys binds the keys the way they need.
	Module.Kit:SetupClicks(button, bar)
	button:SetAttribute("type", "spell")
	button:SetAttribute("spell", name)

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(GetSpellTexture(id))
	button.icon = icon

	local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cooldown:SetDrawEdge(false)
	button.cooldown = cooldown

	-- On its own frame above the cooldown, so the swipe never covers the key.
	local text = CreateFrame("Frame", nil, button)
	text:SetAllPoints()
	text:SetFrameLevel(cooldown:GetFrameLevel() + 1)
	local hotkey = text:CreateFontString(nil, "OVERLAY")
	hotkey:SetPoint("TOPRIGHT", button, "TOPRIGHT", -2, -2)
	hotkey:SetJustifyH("RIGHT")
	button.HotKey = hotkey
	Module:ApplyHotKeyFont(hotkey)

	-- Scripts first. The style below hooks them for the hover glow, and setting a
	-- script afterwards would throw those hooks away.
	-- A check button flips its own checked mark on every click. The mark follows
	-- the aura, so it is put back until the aura says otherwise.
	button:SetScript("PostClick", function()
		UpdateChecked(bar)
	end)
	button:SetScript("OnEnter", ShowTooltip)
	button:SetScript("OnLeave", HideTooltip)

	Module:StyleAuxButton(button)
	-- The pet bar sits right below and marks its active buttons in gold, so the
	-- active aspect takes the class colour to stand apart.
	local color = K.ClassColor
	K.SetCheckedColor(button, color.r, color.g, color.b)
	button:Hide()

	spellOf[button] = { id = id, name = name, order = index, known = false }
	return button
end

local function ByKnownThenOrder(a, b)
	local sa, sb = spellOf[a], spellOf[b]
	if sa.known ~= sb.known then
		return sa.known
	end
	return sa.order < sb.order
end

-- Reads which aspects are known. Returns how many, and a number with one bit per
-- known aspect, so a caller can tell whether the set changed.
local function ReadKnown(bar)
	local count, set = 0, 0
	for _, button in ipairs(bar.buttons) do
		local spell = spellOf[button]
		spell.known = IsSpellKnown(spell.id) and true or false
		if spell.known then
			count = count + 1
			set = set + 2 ^ (spell.order - 1)
		end
	end
	return count, set
end

-- The known buttons first, in bar order, so the grid lays them out without gaps.
-- Also run by the options and the mover, which change size and spacing.
function Module:LayoutAspectBar()
	local bar = self.bars.AspectBar
	if not bar or InCombatLockdown() then
		return
	end
	local known, set = ReadKnown(bar)
	sort(bar.buttons, ByKnownThenOrder)
	self:LayoutAuxGrid(bar, C.ActionBar.AspectBar, known)
	local keyDown = self:GetKeyDownSetting()
	for i, button in ipairs(bar.buttons) do
		button:SetShown(i <= known)
		self.Kit:SetKeyDown(button, keyDown)
	end
	bar.known, bar.knownSet = known, set
	-- The mana tint can change in the options, which lays the bar out again.
	UpdateUsable(bar)
end

-- Moves and shows protected buttons, so a change in combat waits for it to end.
-- SPELLS_CHANGED also fires on zoning and mounting, so the bar is only laid out
-- again when the known set moved.
function Module:UpdateAspectBar()
	local bar = self.bars.AspectBar
	if not bar then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("AspectBar", function()
			Module:UpdateAspectBar()
		end)
		return
	end
	local _, set = ReadKnown(bar)
	if set ~= bar.knownSet then
		self:LayoutAspectBar()
	end
	-- Spells change on zoning and mounting too, so the driver is only touched when
	-- the bar goes from no aspects to some or back.
	local want = bar.known > 0
	if want ~= bar.driverOn then
		bar.driverOn = want
		if want then
			RegisterStateDriver(bar, "visibility", "[petbattle][vehicleui][overridebar] hide; show")
		else
			UnregisterStateDriver(bar, "visibility")
			bar:Hide()
		end
	end
	UpdateChecked(bar)
	UpdateUsable(bar)
	UpdateCooldowns(bar)
end

-- Above the pet bar, which takes the stance bar's spot on a hunter.
local function DefaultPoint()
	local pet = Module.bars.PetBar
	local mover = pet and pet.KKUI_Mover
	if mover then
		return { "BOTTOMLEFT", mover, "TOPLEFT", 0, 6 }
	end
	return Module:AuxBarDefaultPoint()
end

function Module:CreateAspectBar()
	local cfg = C.ActionBar.AspectBar
	if K.Class ~= "HUNTER" or not (cfg and cfg.Enable) then
		return
	end

	local bar = CreateFrame("Frame", "KKUI_AspectBar", UIParent, "SecureHandlerStateTemplate")
	bar.key = "AspectBar"
	bar.buttons = {}
	bar.known = 0
	for index, id in ipairs(ASPECTS) do
		local name = GetSpellName(id)
		if name then
			bar.buttons[#bar.buttons + 1] = CreateAspectButton(bar, index, id, name)
		end
	end
	self.bars.AspectBar = bar

	self:LayoutAspectBar()
	self:ApplyAuxHotKeys(bar, cfg)
	self:SetupFade(bar, cfg)
	local w, h = bar:GetWidth(), bar:GetHeight()
	if not w or w <= 0 then
		w, h = cfg.Size, cfg.Size
	end
	K.CreateMover(bar, "AspectBar", L["Aspect Bar"], DefaultPoint(), w, h)

	-- A new aspect or rank can be learned at any level.
	self:RegisterEvent("SPELLS_CHANGED", function()
		Module:UpdateAspectBar()
	end)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
		Module:UpdateAspectBar()
	end)
	-- Aspects change rarely and the player's auras change many times a second in
	-- a fight, so an event that only ticked, stacked or refreshed an aura (no
	-- aura added or removed) cannot have changed the aspect and is skipped. A
	-- payload that is missing, a full update or one that cannot be read rescans.
	-- In combat the table itself can be readable while its fields are secret,
	-- and testing a secret errors, so each field is checked before it is used.
	self:RegisterUnitEvent("UNIT_AURA", function(_, _, _, info)
		if type(info) == "table" and not IsSecret(info) and not (canaccesstable and not canaccesstable(info)) then
			local full, added, removed = info.isFullUpdate, info.addedAuras, info.removedAuraInstanceIDs
			if not IsSecret(full) and not IsSecret(added) and not IsSecret(removed) and not full and not added and not removed then
				return
			end
		end
		UpdateChecked(bar)
	end, "player")
	-- Marks left alone while auras were withheld are set again once they are not.
	self:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED", function()
		UpdateChecked(bar)
	end)
	self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
		UpdateChecked(bar)
	end)
	self:RegisterEvent("SPELL_UPDATE_USABLE", function()
		UpdateUsable(bar)
	end)
	self:RegisterEvent("SPELL_UPDATE_COOLDOWN", function()
		UpdateCooldowns(bar)
	end)
	self:RegisterEvent("UPDATE_BINDINGS", function()
		UpdateHotKeys(bar)
	end)
	UpdateHotKeys(bar)

	self:UpdateAspectBar()
	return bar
end
