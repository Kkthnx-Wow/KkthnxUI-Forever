--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Minimap/Buttons.lua
	Purpose:
		Gathers the addon buttons around the minimap into one bordered grid, opened
		by a bracket on the map corner. Buttons are matched by shape (a small frame
		or button parented to the minimap), with a list of frames to leave alone.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Minimap")

local _G = _G
local GameTooltip = _G.GameTooltip
local ceil = math.ceil
local ipairs = ipairs
local select = select
local strfind = string.find
local strupper = string.upper
local InCombatLockdown = InCombatLockdown

local Minimap = _G.Minimap

local IGNORE = {
	MiniMapTracking = true,
	GameTimeFrame = true,
	MinimapCluster = true,
	MinimapBackdrop = true,
	QueueStatusButton = true,
	QueueStatusMinimapButton = true,
	MiniMapMailFrame = true,
	MinimapZoneTextButton = true,
	TimeManagerClockButton = true,
	ExpansionLandingPageMinimapButton = true,
	GarrisonLandingPageMinimapButton = true,
	MiniMapLFGFrame = true,
	BattlefieldMinimap = true,
}

-- Map-pin providers (HandyNotes, GatherMate, TomTom and friends) parent icons to
-- the minimap that must never be collected. Matched as a substring.
local IGNORE_PATTERNS = {
	"HandyNotes",
	"GatherMate",
	"Pin",
	"Cluster",
	"TomTom",
	"Poi",
}

-- Blizzard's icon border and mask textures, stripped so a collected button reads as
-- a clean square. Matched by file ID or path fragment.
local STRIP_TEXTURES = {
	[136430] = true, -- MiniMap-TrackingBorder
	[136467] = true, -- old minimap button border
}

-- A masked texture (HUD atlases, addons that round their own button) rejects
-- SetTexCoord, so its mask textures go first. The pcall covers the SetMask file
-- path, which has no getter to detect.
local function SafeSetTexCoord(texture, ...)
	if not (texture and texture.SetTexCoord) then
		return
	end
	if texture.GetNumMaskTextures and texture.GetMaskTexture and texture.RemoveMaskTexture then
		for i = texture:GetNumMaskTextures(), 1, -1 do
			local mask = texture:GetMaskTexture(i)
			if mask then
				texture:RemoveMaskTexture(mask)
			end
		end
	end
	pcall(texture.SetTexCoord, texture, ...)
end

local function IsPin(name)
	for _, pattern in ipairs(IGNORE_PATTERNS) do
		if strfind(name, pattern) then
			return true
		end
	end
	return false
end

-- A Button, or a frame named like one, that is sized like an icon and is not one of
-- ours or a map pin.
local function IsCollectible(child)
	local name = child:GetName()
	if not name or IGNORE[name] then
		return false
	end
	-- Our own tab and panel would make a circular anchor, because the panel is
	-- anchored to the tab. A LibDBIcon button is never a pin, whatever word the
	-- addon has in its name.
	if strfind(name, "^KKUI") or (IsPin(name) and not strfind(name, "^LibDBIcon10_")) then
		return false
	end
	local objType = child:GetObjectType()
	if objType ~= "Button" and not (objType == "Frame" and strfind(strupper(name), "BUTTON")) then
		return false
	end
	local width = child:GetWidth()
	if not width or width < 15 or width > 40 then
		return false
	end
	return true
end

-- Icons fill the slot no matter where or how big they started. Known border and
-- background art is stripped.
local function SkinRegions(frame, button)
	for i = 1, frame:GetNumRegions() do
		local region = select(i, frame:GetRegions())
		if region and region.GetObjectType and region:GetObjectType() == "Texture" then
			local texture = region:GetTexture()
			if texture and (STRIP_TEXTURES[texture] or (type(texture) == "string" and (strfind(texture, "Border") or strfind(texture, "TrackingBorder") or strfind(texture, "Background")))) then
				region:SetTexture(nil)
				region:Hide()
			else
				region:ClearAllPoints()
				region:SetAllPoints(button)
				SafeSetTexCoord(region, 0.08, 0.92, 0.08, 0.92)
			end
		end
	end
end

-- Runs once per button.
local function KillButtonTextures(child)
	if child.__kkuiStripped then
		return
	end
	child.__kkuiStripped = true

	SkinRegions(child, child)

	-- Some addons draw their icon on a child frame, so look one level down too.
	for i = 1, child:GetNumChildren() do
		local sub = select(i, child:GetChildren())
		if sub and sub.GetNumRegions then
			SkinRegions(sub, child)
		end
	end

	-- Some buttons have a drag script that yanks them back to the map edge.
	if child.SetScript then
		if child:HasScript("OnDragStart") then
			child:SetScript("OnDragStart", nil)
		end
		if child:HasScript("OnDragStop") then
			child:SetScript("OnDragStop", nil)
		end
	end
end

function Module:CollectButtons()
	local panel = CreateFrame("Frame", "KKUI_MinimapButtonPanel", Minimap)
	panel:SetFrameStrata("MEDIUM")
	panel:SetFrameLevel(Minimap:GetFrameLevel() + 4)
	K.CreateGradientBackground(panel, 0.92)
	K.CreateBorder(panel)
	panel:Hide()
	self.buttonPanel = panel

	local collected = {}
	local positioning = false
	-- Buttons their own addon has hidden, such as a minimap icon turned off in that
	-- addon's settings. They keep no slot and we never show them again.
	local ownerHidden = setmetatable({}, { __mode = "k" })
	local shownButtons = {}
	-- Created below, but Layout hides it when there is nothing to collect.
	local tab

	-- The grid grows away from the corner the bracket lives in, so the first button
	-- always sits nearest the bracket.
	local corner = C.Minimap.ButtonCorner or "BOTTOMLEFT"
	local anchorV = strfind(corner, "TOP") and "TOP" or "BOTTOM"
	local anchorH = strfind(corner, "LEFT") and "RIGHT" or "LEFT"
	local buttonAnchor = anchorV .. anchorH

	-- No border per button, because the panel already frames them. Each is drawn at
	-- our own size, not the one its addon gave it.
	local GAP = 6
	local PAD = 6
	local PER_ROW = 8

	local function Layout()
		local size = C.Minimap.CollectedButtonSize or 22
		wipe(shownButtons)
		for _, button in ipairs(collected) do
			if not ownerHidden[button] then
				shownButtons[#shownButtons + 1] = button
			end
		end
		local count = #shownButtons
		if tab then
			tab:SetShown(count > 0)
		end
		if count == 0 then
			panel:Hide()
			panel:SetSize(size + PAD * 2, size + PAD * 2)
			return
		end

		local perRow = count < PER_ROW and count or PER_ROW
		local rows = ceil(count / perRow)
		panel:SetSize(perRow * size + (perRow - 1) * GAP + PAD * 2, rows * size + (rows - 1) * GAP + PAD * 2)

		-- A protected button cannot be reparented or moved in combat. It stays
		-- where it is and the grid is laid out again once combat ends.
		local locked = InCombatLockdown()
		positioning = true
		for i, button in ipairs(shownButtons) do
			local col = (i - 1) % perRow
			local row = ceil(i / perRow) - 1
			if locked and button:IsProtected() then
				K.DeferCombat("MinimapButtons", Layout)
			else
				button:SetParent(panel)
				-- Above the panel's own background and border textures, which would
				-- otherwise cover a low-level addon button.
				button:SetFrameLevel(panel:GetFrameLevel() + 2)
				button:SetSize(size, size)
				button:ClearAllPoints()
				-- Offsets are positive toward the opposite edge, negative when the
				-- anchor is on the far side.
				local dx = PAD + col * (size + GAP)
				local dy = PAD + row * (size + GAP)
				button:SetPoint(buttonAnchor, panel, buttonAnchor, anchorH == "LEFT" and dx or -dx, anchorV == "BOTTOM" and dy or -dy)
				button:Show()
				KillButtonTextures(button)
			end
		end
		positioning = false
	end
	self.LayoutButtons = Layout

	-- Owner Show and Hide and stray SetPoint calls fold into one layout next frame.
	local function LayoutSoon()
		K.Coalesce("MinimapButtons.Layout", 0, Layout)
	end

	local function Scan()
		for _, child in ipairs({ Minimap:GetChildren() }) do
			if IsCollectible(child) and not child.__collected then
				child.__collected = true
				collected[#collected + 1] = child
				if not child:IsShown() then
					ownerHidden[child] = true
				end
				-- Our own Show and Hide run with positioning set, so only the
				-- owning addon's calls change whether a button keeps a slot.
				hooksecurefunc(child, "Hide", function()
					if not positioning and not ownerHidden[child] then
						ownerHidden[child] = true
						LayoutSoon()
					end
				end)
				hooksecurefunc(child, "Show", function()
					if not positioning and ownerHidden[child] then
						ownerHidden[child] = nil
						LayoutSoon()
					end
				end)
				-- SetShown does not go through Show or Hide.
				hooksecurefunc(child, "SetShown", function(_, shown)
					if positioning or (not shown) == (ownerHidden[child] == true) then
						return
					end
					ownerHidden[child] = (not shown) or nil
					LayoutSoon()
				end)
				-- Some library buttons yank themselves back to the minimap edge on
				-- their own events.
				hooksecurefunc(child, "SetPoint", function()
					if not positioning then
						LayoutSoon()
					end
				end)
			end
		end
		Layout()
	end

	-- A bracket on the map's corner opens and closes the grid. It reads as part of
	-- the border and covers none of the map itself.
	tab = CreateFrame("Button", "KKUI_MinimapButtonTab", Minimap)
	tab:SetSize(16, 16)
	-- The button starts at the outer corner of the border's cell, so most of it
	-- lies off the map and clicks on the map stay the map's.
	local outX, outY = strfind(corner, "LEFT") and -1 or 1, strfind(corner, "TOP") and 1 or -1
	local cell, offset = K.GetBorderMetrics()
	cell, offset = K.Scale(cell), K.Scale(offset)
	tab:SetPoint(corner, Minimap, corner, (cell + offset) * outX, (cell + offset) * outY)
	tab:SetFrameLevel(Minimap:GetFrameLevel() + 6)

	-- Cut from the border style's own art and placed the way the border places it:
	-- two cells wide, its outer corner on the outer corner of the border's cell.
	-- Pixel snapping stays on as on the border, or the two lines could land a pixel
	-- apart.
	local icon = tab:CreateTexture(nil, "ARTWORK")
	icon:SetSize(cell * 2, cell * 2)
	icon:SetPoint(corner, Minimap, corner, (cell + offset) * outX, (cell + offset) * outY)
	icon:SetTexture(K.GetBorderMedia("Corner"))
	local right, bottom = strfind(corner, "RIGHT") and 0.5 or 0, strfind(corner, "BOTTOM") and 0.5 or 0
	icon:SetTexCoord(right, right + 0.5, bottom, bottom + 0.5)

	-- Darker at rest rather than see-through, or the border's line would show in
	-- it.
	local function Light(on)
		local r, g, b = K.GetCornerColor()
		local shade = on and 1 or 0.8
		icon:SetVertexColor(r * shade, g * shade, b * shade)
	end
	Light(false)

	-- The grid opens away from the minimap, left from a left corner and right from
	-- a right one, aligned to the bracket's top or bottom edge.
	local flyLeft = strfind(corner, "LEFT")
	panel:ClearAllPoints()
	panel:SetPoint(anchorV .. (flyLeft and "RIGHT" or "LEFT"), icon, anchorV .. (flyLeft and "LEFT" or "RIGHT"), flyLeft and -6 or 6, 0)

	local function ClosePanel()
		panel:Hide()
		Light(false)
	end
	local function OpenPanel()
		panel.__idle = 0
		panel:Show()
		Light(true)
	end

	-- Seconds the cursor is away from both the bracket and the grid before the
	-- panel closes itself.
	local IDLE_CLOSE = 1.5
	tab:SetScript("OnClick", function()
		if panel:IsShown() then
			ClosePanel()
		else
			OpenPanel()
		end
	end)
	-- Seconds between hover checks. The ticker only runs while the panel is open.
	local HOVER_CHECK = 0.1
	K.NewTicker(panel, HOVER_CHECK, function()
		if tab:IsMouseOver() or panel:IsMouseOver() then
			panel.__idle = 0
		else
			panel.__idle = (panel.__idle or 0) + HOVER_CHECK
			if panel.__idle > IDLE_CLOSE then
				ClosePanel()
			end
		end
	end)

	-- Anchored away from the minimap edge, so it never spills off screen from a
	-- right-hand corner.
	local tipAnchor = strfind(corner, "LEFT") and "ANCHOR_RIGHT" or "ANCHOR_LEFT"
	tab:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, tipAnchor)
		GameTooltip:AddLine(L["Minimap Buttons"])
		GameTooltip:AddLine(L["Click to open or close the collected addon buttons."], K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3], true)
		GameTooltip:Show()
	end)
	tab:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	-- Again shortly after login, because some addons add their button late.
	Scan()
	C_Timer.After(5, Scan)

	-- Buttons can come much later: a load-on-demand addon, or an icon switched back
	-- on in an addon's settings. LibDBIcon says when it makes one, and any addon
	-- loading gets one more look, folded into one scan.
	local function ScanSoon()
		K.Coalesce("MinimapButtons.Scan", 1, Scan)
	end
	local icons = _G.LibStub and _G.LibStub("LibDBIcon-1.0", true)
	if icons and icons.RegisterCallback then
		icons.RegisterCallback(self, "LibDBIcon_IconCreated", ScanSoon)
	end
	self:RegisterEvent("ADDON_LOADED", ScanSoon)
end
