--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/Core.lua
	Purpose:
		The ActionBars module: the bar definitions, default anchors and movers,
		and the order everything is built in. The bars, their styling and their
		extras live in the other files of this folder.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("ActionBars")

-- Our own secure action button library (Libraries/LibActionButtonKit-1.0).
Module.Kit = LibStub and LibStub("LibActionButtonKit-1.0", true)

Module.bars = {}
Module.enableAfterCombat = true

-- page is the bar's action page, or "main" for the paged primary bar. An anchor
-- target that is a string names a bar created earlier. bindName is the Blizzard
-- binding prefix for that page. It drives the hotkey text and the override
-- bindings that make keys click our buttons.
Module.BarDefs = {
	{ key = "Bar1", page = "main", bindName = "ACTIONBUTTON", point = { "BOTTOM", "UIParent", "BOTTOM", 0, 6 } },
	{ key = "Bar2", page = 6, bindName = "MULTIACTIONBAR1BUTTON", point = { "BOTTOM", "Bar1", "TOP", 0, 6 } },
	{ key = "Bar3", page = 5, bindName = "MULTIACTIONBAR2BUTTON", point = { "BOTTOM", "Bar2", "TOP", 0, 6 } },
	{ key = "Bar4", page = 3, bindName = "MULTIACTIONBAR3BUTTON", point = { "RIGHT", "UIParent", "RIGHT", -6, 0 } },
	{ key = "Bar5", page = 4, bindName = "MULTIACTIONBAR4BUTTON", point = { "RIGHT", "Bar4", "LEFT", -6, 0 } },
	-- The extra multibars, stacked near the center and off by default.
	{ key = "Bar6", page = 13, bindName = "MULTIACTIONBAR5BUTTON", point = { "CENTER", "UIParent", "CENTER", 0, 0 } },
	{ key = "Bar7", page = 14, bindName = "MULTIACTIONBAR6BUTTON", point = { "CENTER", "UIParent", "CENTER", 0, 44 } },
	{ key = "Bar8", page = 15, bindName = "MULTIACTIONBAR7BUTTON", point = { "CENTER", "UIParent", "CENTER", 0, 88 } },
}

function Module:ResolveAnchor(token)
	if token == "UIParent" then
		return UIParent
	end
	local bar = self.bars[token]
	return bar or UIParent
end

-- The mover of the highest stacked bar, where the pet and stance bars sit by
-- default. nil when none of the three has a mover.
function Module:TopBarAnchor()
	for _, key in ipairs({ "Bar3", "Bar2", "Bar1" }) do
		local bar = self.bars and self.bars[key]
		if bar and bar.KKUI_Mover then
			return bar.KKUI_Mover
		end
	end
	return nil
end

function Module:AuxBarDefaultPoint()
	local anchor = self:TopBarAnchor()
	if anchor then
		return { "BOTTOMLEFT", anchor, "TOPLEFT", 0, 6 }
	end
	return { "BOTTOM", UIParent, "BOTTOM", 0, 210 }
end

-- Gives a bar its own mover. A bar that sits on another by default anchors its
-- mover to that bar's mover, so the stack holds until the player drags one
-- loose.
-- When the bar it sits on is turned off, it takes that bar's own default spot,
-- so Bar 5 moves to the outer slot.
function Module:AttachMover(def, bar)
	local p = def.point
	local relFrame = UIParent
	local seen = {}
	while p[2] ~= "UIParent" and not seen[p[2]] do
		local other = self.bars[p[2]]
		if other and other.KKUI_Mover then
			relFrame = other.KKUI_Mover
			break
		end
		seen[p[2]] = true
		local fallback
		for _, otherDef in ipairs(self.BarDefs) do
			if otherDef.key == p[2] then
				fallback = otherDef.point
				break
			end
		end
		if not fallback then
			break
		end
		p = fallback
	end

	local label = L["Action Bar %s"]:format((def.key:gsub("Bar", "")))
	local mover = K.CreateMover(bar, "ActionBar_" .. def.key, label, { p[1], relFrame, p[3], p[4], p[5] }, bar:GetWidth(), bar:GetHeight())
	-- Flyouts open away from the screen edge the bar sits near, so a moved bar
	-- needs them pointed again.
	mover.OnMoved = function()
		Module:UpdateBar(def.key)
	end
	self:UpdateBar(def.key)
end

function Module:OnEnable()
	if not C.ActionBar.Enable then
		return
	end
	if not self.Kit then
		K.Print(L["LibActionButtonKit is missing, action bars disabled."])
		return
	end

	-- With the Gamepad UI on, the game swaps its stock bars for the ones in
	-- Blizzard_GamepadActionBars and drives them itself, including the protected
	-- SetPreferredGamepadInteractTarget. Our bars step aside and leave them alone.
	-- The setting needs a reload to take effect either way.
	local inputUtil = _G.InputUtil
	if inputUtil and inputUtil.IsGamepadUIEnabled and inputUtil.IsGamepadUIEnabled() then
		K.Print(L["Gamepad UI is on, so the KkthnxUI action bars are off and the game's gamepad bars are used."])
		return
	end

	self:DisableBlizzardBars()

	if self.SetupProcGlow then
		self:SetupProcGlow()
	end
	if self.SetupCastVisuals then
		self:SetupCastVisuals()
	end
	if self.SetupSpellHighlight then
		self:SetupSpellHighlight()
	end

	for _, def in ipairs(self.BarDefs) do
		local bar = self:CreateBar(def)
		if bar then
			if def.page == "main" then
				self:SetupMainBar(bar)
				RegisterStateDriver(bar, "visibility", "[petbattle] hide; show")
			else
				self:AssignPage(bar, def.page)
				-- Secondary bars also step aside for vehicle, override, possess and
				-- shapeshift.
				RegisterStateDriver(bar, "visibility", "[petbattle][overridebar][vehicleui][possessbar,@vehicle,exists][shapeshift] hide; show")
			end
			-- Sized first, so the mover box matches.
			self:UpdateBar(def.key)
			self:AttachMover(def, bar)
		end
	end

	-- The library's flyout buttons get the skin of the stock buttons we reuse.
	-- Some may exist already, the rest arrive through the callback.
	for _, button in ipairs(self.Kit.Flyout.buttons) do
		self:StyleAuxButton(button)
		self:HookFlyoutFade(button)
	end
	self.Kit.RegisterCallback(self, "FlyoutButtonCreated", function(_, button)
		Module:StyleAuxButton(button)
		Module:HookFlyoutFade(button)
	end)

	-- The aspect bar sits above the pet bar, so it comes after it.
	self:CreatePetBar()
	self:CreateStanceBar()
	self:CreateAspectBar()
	self:CreateTotemBar()
	self:CreatePossessBar()
	self:CreateExtras()

	self:SetupRankUpgrade()
	if self.SetupSwingSweep then
		self:SetupSwingSweep()
	end

	self:ReassignBindings()
	self.bindingsReady = true
	self:RegisterEvent("UPDATE_BINDINGS", "ReassignBindings")

	K.RefreshBorderColors()
end
