--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/Extras.lua
	Purpose:
		The buttons outside the numbered bars: the extra action button, the zone
		ability button and the leave vehicle button, each skinned and given its
		own mover. Blizzard still drives their visibility and contents.

		Blizzard and Edit Mode keep re-anchoring them, so a SetPoint hook puts
		them back, out of combat only, and once more when combat ends.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local _G = _G
local hooksecurefunc = hooksecurefunc
local InCombatLockdown = InCombatLockdown
local max = math.max

local Module = K:GetModule("ActionBars")

-- Pins a Blizzard-owned frame to an invisible holder that has its own mover.
-- width and height replace the frame's own size where that is mostly art we hide
-- (the zone ability frame is 256 by 128 around a 52 pixel button).
function Module:AttachExtraMover(frame, key, label, point, reparent, width, height)
	if not frame or frame.__kkuiExtra then
		return
	end
	frame.__kkuiExtra = true

	local w = width or ((frame:GetWidth() or 0) > 0 and frame:GetWidth() or C.ActionBar.ExtraBar.Size)
	local h = height or ((frame:GetHeight() or 0) > 0 and frame:GetHeight() or C.ActionBar.ExtraBar.Size)

	local holder = CreateFrame("Frame", "KKUI_" .. key .. "Holder", UIParent)
	holder:SetSize(w, h)
	frame.__kkuiMover = K.CreateMover(holder, key, label, point, w, h)
	frame.__kkuiHolder = holder

	local function Reanchor()
		if frame.__kkuiPinning then
			return
		end
		-- Moving a protected frame is blocked in combat, so it is pinned again
		-- once combat ends.
		if InCombatLockdown() then
			K.DeferCombat("ExtraAnchor:" .. key, Reanchor)
			return
		end
		frame.__kkuiPinning = true
		-- Edit Mode reparents some of these (the vehicle button back onto a hidden
		-- bar), so the parent is set again as well when asked.
		if reparent and frame:GetParent() ~= UIParent then
			frame:SetParent(UIParent)
		end
		frame:ClearAllPoints()
		frame:SetPoint("CENTER", holder, "CENTER", 0, 0)
		frame.__kkuiPinning = false
	end

	Reanchor()
	hooksecurefunc(frame, "SetPoint", Reanchor)
end

-- For a frame whose useful area changes. The zone ability row grows with the
-- number of abilities on offer.
function Module:ResizeExtraMover(frame, w, h)
	if not frame or not w or not h or w <= 0 or h <= 0 then
		return
	end
	if frame.__kkuiHolder then
		frame.__kkuiHolder:SetSize(w, h)
	end
	if frame.__kkuiMover then
		frame.__kkuiMover:SetSize(w, h)
	end
end

function Module:StyleExtraActionButton()
	local button = _G.ExtraActionButton1
	-- Forever has the frame but says it never uses it, so it gets no mover either.
	local util = _G.ActionButtonUtil
	if not button or (util and util.IsExtraActionButtonDisabled and util.IsExtraActionButtonDisabled()) then
		return
	end
	if button.style then
		button.style:SetAlpha(0)
	end
	self:StyleAuxButton(button)
	self:AttachExtraMover(button, "ExtraActionButton", L["Extra Action Button"], { "BOTTOM", UIParent, "BOTTOM", 0, 388 })
end

-- The zone ability buttons come from a pool on
-- ZoneAbilityFrame.SpellButtonContainer, filled again whenever the displayed
-- abilities change, so the active ones are styled after every update.
function Module:StyleZoneAbility()
	local frame = _G.ZoneAbilityFrame
	if not frame then
		return
	end
	if frame.Style then
		frame.Style:SetAlpha(0)
	end

	-- The template's NormalTexture is UI-Quickslot2, anchored well outside the
	-- button (-16 to +17), and reads as a second frame around ours. StyleAuxButton
	-- clears it only once per button, and a pooled button can come back wearing
	-- it.
	local function StripButtonArt(button)
		local normal = button.NormalTexture or (button.GetNormalTexture and button:GetNormalTexture())
		if normal then
			normal:SetTexture(nil)
			normal:SetAlpha(0)
		end
		if button.SetNormalTexture then
			button:SetNormalTexture(0)
		end

		-- Set again on every update, for the same reason.
		K.StyleButtonStates(button, 1)

		-- Refresh sets the icon texture again, so it is cropped and anchored again.
		if button.Icon then
			button.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			button.Icon:ClearAllPoints()
			button.Icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
			button.Icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
		end
	end

	local function StyleButtons()
		-- The update sets the frame's Style atlas every time.
		if frame.Style then
			frame.Style:SetAlpha(0)
		end
		local container = frame.SpellButtonContainer
		if not (container and container.EnumerateActive) then
			return
		end

		-- Sized to the buttons, not to the frame, whose 256 by 128 is the footprint
		-- of the hidden Style art. The row grows with the number of abilities.
		local count, width, height = 0, 0, 0
		for button in container:EnumerateActive() do
			Module:StyleAuxButton(button)
			StripButtonArt(button)
			count = count + 1
			width = width + (button:GetWidth() or 0)
			height = max(height, button:GetHeight() or 0)
		end
		if count > 0 then
			-- The container lays the buttons out with a 4 pixel gap between them.
			Module:ResizeExtraMover(frame, width + (count - 1) * 4, height)
		end
	end

	-- Starts at one button's worth. The mover comes first, so StyleButtons has a
	-- holder to size.
	local size = C.ActionBar.ExtraBar.Size
	self:AttachExtraMover(frame, "ZoneAbility", L["Zone Ability"], { "BOTTOM", UIParent, "BOTTOM", 80, 388 }, nil, size, size)

	StyleButtons()
	if frame.UpdateDisplayedZoneAbilities then
		hooksecurefunc(frame, "UpdateDisplayedZoneAbilities", StyleButtons)
	end
end

local function StyleVehicleHighlight(button)
	if button.__kkuiHighlighting then
		return
	end
	-- Our own SetHighlightTexture call below would re-enter the hook.
	button.__kkuiHighlighting = true
	button:SetHighlightTexture(K.GetBorderMedia("ButtonHighlight"), "ADD")
	local highlight = button:GetHighlightTexture()
	if highlight then
		highlight:SetTexCoord(0, 1, 0, 1)
		highlight:ClearAllPoints()
		highlight:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		highlight:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
		highlight:SetVertexColor(1, 1, 1, 0.5)
	end
	button.__kkuiHighlighting = false
end

-- Blizzard's secure leave vehicle button, skinned and moved. It shows and hides
-- itself, so it needs no state driver.
function Module:StyleVehicleLeave()
	local button = _G.MainMenuBarVehicleLeaveButton
	if not button then
		return
	end

	-- It is a child of MainActionBar, which sits on a hidden frame.
	button:SetParent(UIParent)
	-- At the end of bar 1 by default, so it takes that bar's button size and
	-- spacing.
	local bar1 = C.ActionBar.Bar1
	button:SetSize(bar1.Size, bar1.Size)

	-- Its icon is the normal texture, so that is cropped past the button frame's
	-- padding and fitted inside our border instead of being stripped.
	local normal = button:GetNormalTexture()
	if normal then
		normal:SetTexCoord(0.220625, 0.799375, 0.220625, 0.779375)
		normal:ClearAllPoints()
		normal:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		normal:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	end
	local pushed = button:GetPushedTexture()
	if pushed then
		pushed:SetAllPoints(button)
	end
	-- Hover only. Its pushed texture is the icon art itself, so the square pressed
	-- shadow would blank the button while held.
	StyleVehicleHighlight(button)
	K.AddBorderHover(button, 1, 1, 1, 0.5)

	if not button.__kkuiVehicle then
		button.__kkuiVehicle = true
		-- The mixin sets its own highlight on every update, and a different one
		-- after a taxi landing click.
		hooksecurefunc(button, "SetHighlightTexture", StyleVehicleHighlight)
		K.CreateBackground(button, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
		K.CreateBorder(button)
		-- These stock scripts taint through EditModeManager. The mixin still drives
		-- visibility through its own events.
		button:SetScript("OnShow", nil)
		button:SetScript("OnHide", nil)
	end

	local anchor = self.bars and self.bars.Bar1 and self.bars.Bar1.KKUI_Mover
	local point = anchor and { "BOTTOMLEFT", anchor, "BOTTOMRIGHT", bar1.Space, 0 } or { "BOTTOM", UIParent, "BOTTOM", -80, 320 }
	self:AttachExtraMover(button, "VehicleLeave", L["Leave Vehicle"], point, true)
end

function Module:SizeVehicleLeave()
	local button = _G.MainMenuBarVehicleLeaveButton
	if not (button and button.__kkuiHolder) then
		return
	end
	local size = C.ActionBar.Bar1.Size
	button:SetSize(size, size)
	button.__kkuiHolder:SetSize(size, size)
	if button.__kkuiMover then
		button.__kkuiMover:SetSize(size, size)
	end
end

function Module:CreateExtras()
	-- Always, as the game's own place for it is on the main bar, which is hidden.
	-- Without this there is no way out of a vehicle or an early landing.
	self:StyleVehicleLeave()
	if not C.ActionBar.ExtraBar.Enable then
		return
	end
	self:StyleExtraActionButton()
	self:StyleZoneAbility()
end
