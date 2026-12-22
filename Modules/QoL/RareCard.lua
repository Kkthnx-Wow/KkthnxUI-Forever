--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/RareCard.lua
	Purpose:
		The rare alert card: the rare's icon and name, its level and kind with the
		zone, how far it is, and how often you have met it. Set Waypoint puts the
		game's waypoint on it, Target targets it. The card counts down along its
		bottom edge, holds while the cursor is on it, and closes itself after the
		chosen time. A newer alert replaces it. It has its own mover.

		Targeting is a protected action, so the card's own button cannot do it. A
		secure button on UIParent lies over the Target button and runs
		/targetexact with the rare's name. Its macro is set, and it is placed over
		the card, only out of combat, when the card appears. It is hidden as combat
		starts (PLAYER_REGEN_DISABLED comes just before the lockdown, so the hide
		is still allowed), since a protected frame anchored to the card would stop
		the card closing in a fight. The card itself stays a plain frame.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local _G = _G
local CreateVector2D = _G.CreateVector2D
local C_Map = C_Map
local C_VignetteInfo = C_VignetteInfo
local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local format = string.format
local GameTooltip = GameTooltip
local GameTooltip_Hide = GameTooltip_Hide
local UnitGUID = UnitGUID
local SetPortraitTexture = SetPortraitTexture
local sqrt = math.sqrt
local time = time

local WIDTH = 300
local ICON = 42
local PAD = 8
local GAP = 6
local LINE = 3 -- between text rows
local BUTTON_H = 22
local CLOSE = 20
-- The tallest the card gets, for its mover. Body rows are about 13px.
local HEIGHT = PAD + ICON + GAP + 13 + LINE + 13 + GAP + BUTTON_H + PAD
local TICK = 0.25
local RARE_ATLAS = "nameplates-icon-rareelite"

local card, targetButton
local shownFor -- the sighting on the card
local remaining, sinceTick = 0, 0

-- ---------------------------------------------------------------------------
-- Reading the sighting
-- ---------------------------------------------------------------------------

local function KindText(s)
	if s.kind == "treasure" then
		return L["Treasure"]
	end
	local kind = s.classification == "rareelite" and L["Rare Elite"] or L["Rare"]
	if s.level and s.level > 0 then
		return format(L["Level %d %s"], s.level, kind)
	end
	return kind
end

local function ZoneName(mapID)
	local info = mapID and C_Map.GetMapInfo(mapID)
	return info and info.name
end

-- The rare's position now. A vignette moves with its creature, so it is read
-- again. Otherwise where it was seen.
local function LivePosition(s)
	if s.vignetteGUID and s.mapID then
		local pos = C_VignetteInfo.GetVignettePosition(s.vignetteGUID, s.mapID)
		if pos then
			local x, y = pos:GetXY()
			if not K.IsSecret(x) and not K.IsSecret(y) then
				s.x, s.y = x, y
			end
		end
	end
	return s.mapID, s.x, s.y
end

-- Yards between the player and the rare, through the map's world positions.
local function Distance(s)
	local mapID, x, y = LivePosition(s)
	if not (mapID and x) then
		return nil
	end
	local here = C_Map.GetPlayerMapPosition(mapID, "player")
	if not here then
		return nil
	end
	local _, a = C_Map.GetWorldPosFromMapPos(mapID, here)
	local _, b = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(x, y))
	if not (a and b) then
		return nil
	end
	local ax, ay = a:GetXY()
	local bx, by = b:GetXY()
	-- Instances can hide where the player is.
	if K.IsSecret(ax) or K.IsSecret(ay) or K.IsSecret(bx) or K.IsSecret(by) then
		return nil
	end
	return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

local function UpdateDistance()
	local yards = shownFor and Distance(shownFor)
	if yards then
		card.Distance:SetText(format(L["%d yds"], yards))
	else
		card.Distance:SetText("")
	end
end

-- ---------------------------------------------------------------------------
-- Target button
-- ---------------------------------------------------------------------------

-- Out of combat only: set the macro and lay the secure button over Target.
local function ArmTarget(s)
	if not targetButton or InCombatLockdown() then
		return
	end
	if s.kind ~= "rare" then
		targetButton:Hide()
		return
	end
	targetButton:SetAttribute("macrotext1", "/targetexact " .. s.name)
	targetButton:ClearAllPoints()
	targetButton:SetAllPoints(card.Target)
	targetButton:Show()
end

local function DisarmTarget()
	if targetButton and not InCombatLockdown() then
		targetButton:Hide()
		targetButton:ClearAllPoints()
	end
end

-- ---------------------------------------------------------------------------
-- Card
-- ---------------------------------------------------------------------------

-- The creature's portrait while its unit is still the same creature, as from a
-- nameplate, target or mouseover. A minimap sighting has no unit, and gets the
-- game's rare elite badge.
local function SetCardIcon(s)
	local icon = card.Icon
	if s.kind ~= "rare" then
		icon:SetAtlas(s.atlas or "VignetteKill")
		return
	end
	local unit = s.unit
	local guid = unit and UnitGUID(unit)
	if K.IsReadable(guid) and guid == s.guid then
		SetPortraitTexture(icon, unit)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	else
		icon:SetAtlas(RARE_ATLAS)
	end
end

local function Close()
	shownFor = nil
	card:Hide()
	DisarmTarget()
end

function Module:HideRareCard()
	if card then
		Close()
	end
end

local function OnUpdate(self, elapsed)
	-- The countdown holds while the cursor is on the card or its Target overlay.
	local hovered = self:IsMouseOver() or (targetButton and targetButton:IsShown() and targetButton:IsMouseOver())
	if not hovered then
		remaining = remaining - elapsed
		if remaining <= 0 then
			Close()
			return
		end
	end
	self.Timer:SetValue(remaining)
	sinceTick = sinceTick + elapsed
	if sinceTick >= TICK then
		sinceTick = 0
		UpdateDistance()
	end
end

local function NewButton(parent, text, width)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, BUTTON_H)
	b:SetText(text)
	K.SkinButton(b)
	local fs = b:GetFontString()
	if fs then
		K.SetFont(fs, 12, "")
	end
	return b
end

-- The shown buttons share the bottom row in equal widths, one alone takes it all.
local function LayoutButtons()
	local shown = {}
	if card.Target:IsShown() then
		shown[#shown + 1] = card.Target
	end
	if card.Waypoint:IsShown() then
		shown[#shown + 1] = card.Waypoint
	end
	local n = #shown
	if n == 0 then
		return false
	end
	local w = (WIDTH - PAD * 2 - GAP * (n - 1)) / n
	for i = 1, n do
		local b = shown[i]
		b:ClearAllPoints()
		b:SetSize(w, BUTTON_H)
		b:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", PAD + (i - 1) * (w + GAP), PAD)
	end
	return true
end

-- The card fits its rows, so an empty seen line or button row leaves no hole.
local function FitHeight()
	local h = PAD + ICON + GAP + card.Zone:GetStringHeight()
	local seen = card.Seen:GetText()
	if seen and seen ~= "" then
		h = h + LINE + card.Seen:GetStringHeight()
	end
	if LayoutButtons() then
		h = h + GAP + BUTTON_H
	end
	card:SetHeight(h + PAD)
end

-- The secure overlay. Out of combat only: the option can be switched on in a
-- fight, and a secure button cannot be set up there.
local function CreateTargetButton()
	local target = card.Target
	targetButton = CreateFrame("Button", "KKUI_RareCardTarget", UIParent, "SecureActionButtonTemplate")
	targetButton:SetFrameStrata("HIGH")
	targetButton:SetFrameLevel(card:GetFrameLevel() + 20)
	targetButton:RegisterForClicks("AnyUp", "AnyDown")
	targetButton:SetAttribute("type1", "macro")
	targetButton:Hide()
	-- The visible button lights with the overlay, since it never gets the mouse.
	targetButton:SetScript("OnEnter", function()
		target:LockHighlight()
	end)
	targetButton:SetScript("OnLeave", function()
		target:UnlockHighlight()
	end)
end

function Module:CreateRareCard()
	if card then
		return card
	end
	card = CreateFrame("Frame", "KKUI_RareCard", UIParent)
	card:SetSize(WIDTH, HEIGHT)
	card:SetFrameStrata("HIGH")
	card:EnableMouse(true)
	K.CreateGradientBackground(card, 0.95)
	K.CreateBorder(card)
	card:Hide()

	local iconFrame = CreateFrame("Frame", nil, card)
	iconFrame:SetSize(ICON, ICON)
	iconFrame:SetPoint("TOPLEFT", PAD, -PAD)
	K.CreateBorder(iconFrame)
	local icon = iconFrame:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	card.Icon = icon

	-- The close button sits inside the padding, level with the icon top.
	local close = CreateFrame("Button", nil, card, "UIPanelCloseButton")
	close:SetScript("OnClick", Close)
	K.SkinCloseButton(close)
	-- The skin forces its own size, so this comes after it.
	close:SetSize(CLOSE, CLOSE)
	close:ClearAllPoints()
	close:SetPoint("TOPRIGHT", card, "TOPRIGHT", -PAD, -PAD)

	-- Header: name on the icon's top edge, level and kind on its bottom edge.
	local name = card:CreateFontString(nil, "OVERLAY")
	K.SetFont(name, 16, K.FontOutlineStyle())
	name:SetPoint("TOPLEFT", iconFrame, "TOPRIGHT", GAP, -1)
	name:SetPoint("RIGHT", card, "RIGHT", -(PAD + CLOSE + GAP), 0)
	name:SetJustifyH("LEFT")
	name:SetWordWrap(false)
	card.Name = name

	local kind = card:CreateFontString(nil, "OVERLAY")
	K.SetFont(kind, 12, K.FontOutlineStyle())
	kind:SetPoint("BOTTOMLEFT", iconFrame, "BOTTOMRIGHT", GAP, 1)
	kind:SetPoint("RIGHT", card, "RIGHT", -PAD, 0)
	kind:SetJustifyH("LEFT")
	kind:SetWordWrap(false)
	local soft = K.Colors.secondary
	kind:SetTextColor(soft[1], soft[2], soft[3])
	card.Kind = kind

	-- Body rows run the full width from the icon's left edge. The zone gives way
	-- to the distance, which keeps the right edge.
	local distance = card:CreateFontString(nil, "OVERLAY")
	K.SetFont(distance, 12, K.FontOutlineStyle())
	distance:SetPoint("TOPRIGHT", card, "TOPRIGHT", -PAD, -(PAD + ICON + GAP))
	distance:SetJustifyH("RIGHT")
	distance:SetTextColor(1, 0.82, 0)
	card.Distance = distance

	local zone = card:CreateFontString(nil, "OVERLAY")
	K.SetFont(zone, 12, K.FontOutlineStyle())
	zone:SetPoint("TOPLEFT", card, "TOPLEFT", PAD, -(PAD + ICON + GAP))
	zone:SetPoint("RIGHT", distance, "LEFT", -GAP, 0)
	zone:SetJustifyH("LEFT")
	zone:SetWordWrap(false)
	card.Zone = zone

	local seen = card:CreateFontString(nil, "OVERLAY")
	K.SetFont(seen, 12, K.FontOutlineStyle())
	seen:SetPoint("TOPLEFT", zone, "BOTTOMLEFT", 0, -LINE)
	seen:SetPoint("RIGHT", card, "RIGHT", -PAD, 0)
	seen:SetJustifyH("LEFT")
	seen:SetWordWrap(false)
	local muted = K.Colors.muted
	seen:SetTextColor(muted[1], muted[2], muted[3])
	card.Seen = seen

	-- Placed in LayoutButtons, since either button can be absent.
	local waypoint = NewButton(card, L["Set Waypoint"], 1)
	waypoint:SetScript("OnClick", function()
		local s = shownFor
		local map = K:GetModule("WorldMap", true)
		if s and s.mapID and s.x and map and map.SetWaypointAt then
			map.SetWaypointAt(s.mapID, s.x, s.y)
		end
	end)
	card.Waypoint = waypoint

	-- The look of the Target button. The click goes to the secure overlay.
	local target = NewButton(card, L["Target"], 1)
	card.Target = target

	local timer = CreateFrame("StatusBar", nil, card)
	timer:SetPoint("BOTTOMLEFT", 1, 1)
	timer:SetPoint("BOTTOMRIGHT", -1, 1)
	timer:SetHeight(2)
	timer:SetStatusBarTexture(K.GetTexture(C.Unitframe.Texture))
	local accent = K.Colors.accent
	timer:SetStatusBarColor(accent[1], accent[2], accent[3])
	card.Timer = timer

	card:SetScript("OnUpdate", OnUpdate)

	-- Right-click turns this rare's alerts off for good, /kk rares unignore undoes it.
	card:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" and shownFor then
			Module:IgnoreRare(shownFor)
			Close()
		end
	end)
	card:SetScript("OnEnter", function(self)
		if not (shownFor and shownFor.id) then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM", 0, -4)
		GameTooltip:SetText(L["Right-click to stop alerts for this one."], 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	card:SetScript("OnLeave", GameTooltip_Hide)

	if not InCombatLockdown() then
		CreateTargetButton()
	end

	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
	watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
	watcher:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_REGEN_DISABLED" then
			-- Just before the lockdown, so the secure overlay can still hide and let
			-- go of the card, which then stays free to close in the fight.
			if targetButton then
				targetButton:Hide()
				targetButton:ClearAllPoints()
			end
			target:Disable()
		else
			if not targetButton then
				CreateTargetButton()
			end
			target:Enable()
			if shownFor and card:IsShown() then
				ArmTarget(shownFor)
			end
		end
	end)

	K.CreateMover(card, "RareCard", L["Rare Alert"], { "TOP", UIParent, "TOP", 0, -170 }, WIDTH, HEIGHT)
	return card
end

-- Show the card for a sighting, replacing any card already up. entry is the
-- rare's history, for how often it has been met.
function Module:ShowRareCard(s, entry)
	if not card then
		self:CreateRareCard()
	end
	shownFor = s

	SetCardIcon(s)
	card.Name:SetText(s.name)
	card.Kind:SetText(KindText(s))
	card.Zone:SetText(ZoneName(s.mapID) or "")

	if entry and entry.n and entry.n > 1 then
		card.Seen:SetText(format(L["Seen %d times, first %s"], entry.n, Module.RareAgo(time() - entry.first)))
	elseif s.kind == "rare" then
		card.Seen:SetText(L["First time seen"])
	else
		card.Seen:SetText("")
	end

	card.Waypoint:SetShown(s.mapID and s.x and true or false)
	card.Target:SetShown(s.kind == "rare")
	if InCombatLockdown() then
		card.Target:Disable()
	else
		card.Target:Enable()
	end
	FitHeight()

	remaining = C.QoL.RareCardSeconds or 20
	card.Timer:SetMinMaxValues(0, remaining)
	card.Timer:SetValue(remaining)
	sinceTick = TICK
	card:Show()
	UpdateDistance()
	ArmTarget(s)
end
