--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/CharacterFrames.lua
	Purpose:
		Improve the Character and Inspect windows without restyling them: a class
		background behind the model, more width for the paper doll and an item
		level line on Inspect. The slots get our border from CharacterSlots.lua.

		Built against the WoW Forever 1.60.1 frame source, not the Retail
		layout. The Character window holds a LeftPaneHost and a RightPaneHost
		and sizes itself in UpdateSize. The Inspect window is a button frame
		with an Inset and a PlayerModel.

		This file writes no field on a Blizzard table. Addon code in the panel
		show chain makes Blizzard's status bar text fail on secret values, so the
		sizes are set from post hooks on UpdateSize, ShowSubFrame and
		InspectSwitchTabs.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("CharacterFrames")

local _G = _G
local tostring = tostring
local CreateFrame = CreateFrame
local hooksecurefunc = hooksecurefunc
local InCombatLockdown = InCombatLockdown
local UnitClass = UnitClass
local CreateColor = CreateColor
local UnitGUID = UnitGUID
local C_Timer = C_Timer
local C_Texture = C_Texture
local max = math.max
local strlower = string.lower
local IsSecret = K.IsSecret

-- Extra pixels for the paper doll tab. The model, its background and both slot
-- columns are anchored to the pane edges, so they follow on their own.
local CHARACTER_EXTRA = 60
local INSPECT_EXTRA = 60

-- Blizzard's own width constants, with the 1.60.1 values as a fallback.
local FRAME_WIDTH = _G.CHARACTER_FRAME_WIDTH or 631
local FRAME_COLLAPSED_WIDTH = _G.CHARACTER_FRAME_COLLAPSED_WIDTH or 398
local INSPECT_WIDTH = 338
-- The inspect window is 60 shorter than the character window by template. It
-- takes the character window's height so the same layout fits.
local INSPECT_HEIGHT = _G.CHARACTER_FRAME_HEIGHT or 484

-- Measured in game from the character window so the two line up: columns 9 in
-- from the window sides and 79 down from the top, weapon row 9 up from the
-- bottom. The columns hang off the inset, which sits 4 in and 60 down.
local INSPECT_SLOT_X = 5
local INSPECT_SLOT_Y = -20
local INSPECT_WEAPON_BOTTOM = 10
-- The character slots are spaced 6 apart, the inspect ones 4 (both read live).
local INSPECT_SLOT_GAP = -6
local INSPECT_CHAINED = {
	"Neck",
	"Shoulder",
	"Back",
	"Chest",
	"Shirt",
	"Tabard",
	"Wrist",
	"Waist",
	"Legs",
	"Feet",
	"Finger0",
	"Finger1",
	"Trinket0",
	"Trinket1",
}

local ILVL_SIZE = 12
-- Inspect data can arrive before every link is in. The average is read again as
-- items load, at most this many times, with this wait when nothing can be loaded.
local INSPECT_LEVEL_DELAY = 0.5
local INSPECT_LEVEL_TRIES = 5

-- Our own class art. Tools\class-backgrounds.py fits the paintings to the slot
-- columns and dims and tints them, so nothing is dimmed here. A class missing
-- from this list gets the order hall art below.
local function OwnArt(name)
	return { file = K.MediaFolder .. "Skins\\Class" .. name, width = 512, height = 512, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 }
end
local OWN_ART = {
	DRUID = OwnArt("Druid"),
	HUNTER = OwnArt("Hunter"),
	MAGE = OwnArt("Mage"),
	PALADIN = OwnArt("Paladin"),
	PRIEST = OwnArt("Priest"),
	ROGUE = OwnArt("Rogue"),
	SHAMAN = OwnArt("Shaman"),
	WARLOCK = OwnArt("Warlock"),
	WARRIOR = OwnArt("Warrior"),
}

-- One atlas per class. A class the client has none for gets its dressing room
-- art, which Retail names the same way.
local CLASS_ART = "orderhalltalents-background-"
local CLASS_ART_FALLBACK = "dressingroom-background-"

local function Enabled()
	return C.Skins and C.Skins.CharacterFrames
end

local function Wide()
	return C.Skins and C.Skins.CharacterFramesWide
end

-- Dark fades around the art. The top one blends it into the level bar, the side
-- ones sit behind the slot columns, the bottom one behind the weapon row.
local EDGE_FADES = {
	{ "TOP", 40, 0.85 },
	{ "LEFT", 70, 0.6 },
	{ "RIGHT", 70, 0.6 },
	{ "BOTTOM", 50, 0.6 },
}

local function AddEdgeFades(art, sublevel)
	local parent = art:GetParent()
	local fades = {}
	for _, spec in ipairs(EDGE_FADES) do
		local side, size, alpha = spec[1], spec[2], spec[3]
		local dark = CreateColor(0, 0, 0, alpha)
		local clear = CreateColor(0, 0, 0, 0)
		local fade = parent:CreateTexture(nil, "BACKGROUND", nil, sublevel)
		fade:SetColorTexture(1, 1, 1)
		if side == "TOP" or side == "BOTTOM" then
			fade:SetPoint(side .. "LEFT", art)
			fade:SetPoint(side .. "RIGHT", art)
			fade:SetHeight(size)
			-- A vertical gradient runs from the bottom color to the top one.
			if side == "TOP" then
				fade:SetGradient("VERTICAL", clear, dark)
			else
				fade:SetGradient("VERTICAL", dark, clear)
			end
		else
			fade:SetPoint("TOP" .. side, art)
			fade:SetPoint("BOTTOM" .. side, art)
			fade:SetWidth(size)
			if side == "LEFT" then
				fade:SetGradient("HORIZONTAL", dark, clear)
			else
				fade:SetGradient("HORIZONTAL", clear, dark)
			end
		end
		fades[#fades + 1] = fade
	end
	return fades
end

-- Cut evenly from two opposite sides, so a taller or wider window never
-- stretches the art.
local function CropArt(texture, info)
	local left, right, top, bottom = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
	local width, height = texture:GetSize()
	if IsSecret(width) or IsSecret(height) or width <= 0 or height <= 0 then
		texture:SetTexCoord(left, right, top, bottom)
		return
	end
	local scale = max(width / info.width, height / info.height)
	local cutX = (right - left) * (1 - width / (info.width * scale)) / 2
	local cutY = (bottom - top) * (1 - height / (info.height * scale)) / 2
	texture:SetTexCoord(left + cutX, right - cutX, top + cutY, bottom - cutY)
end

local artInfo = {}

local function SetClassArt(texture, class)
	local name = strlower(class)
	local info = OWN_ART[class] or C_Texture.GetAtlasInfo(CLASS_ART .. name) or C_Texture.GetAtlasInfo(CLASS_ART_FALLBACK .. name)
	artInfo[texture] = info
	if info then
		-- The sheet file, not SetAtlas. After SetAtlas the game counts texture
		-- coordinates inside the atlas piece, so the crop would be applied twice.
		texture:SetTexture(info.file or info.filename)
		CropArt(texture, info)
	end
end
Module.SetClassArt = SetClassArt

-- The area changes size with the window.
local function FollowSize(frame, texture)
	frame:HookScript("OnSizeChanged", function()
		local info = artInfo[texture]
		if info then
			CropArt(texture, info)
		end
	end)
end

-- Character window

local leftBase

-- UpdateSize resets the width to the stock value whenever the tab or the
-- details pane changes, so it is worked out from the same two facts Blizzard
-- uses rather than remembered.
local function CharacterTargets(frame)
	local detailsShown = frame.RightPaneHost and frame.RightPaneHost:IsShown()
	local base = detailsShown and FRAME_WIDTH or FRAME_COLLAPSED_WIDTH
	local extra = (Wide() and frame.activeSubframe == "PaperDollFrame") and CHARACTER_EXTRA or 0
	return base + extra, leftBase + extra
end

local function ApplyCharacterWidth(frame)
	-- The character window is not protected, so it resizes in combat too. Only a
	-- window that became protected (a secure child) waits for the fight to end.
	if InCombatLockdown() and frame:IsProtected() then
		K.DeferCombat("CharacterWidth", function()
			ApplyCharacterWidth(frame)
		end)
		return
	end
	local width, leftWidth = CharacterTargets(frame)
	if frame:GetWidth() ~= width then
		frame:SetWidth(width)
	end
	local host = frame.LeftPaneHost
	if host and host:GetWidth() ~= leftWidth then
		host:SetWidth(leftWidth)
	end
end

-- Retail sits the slot columns close to the window edge and the weapon row close
-- to the bottom. Forever leaves 24px on the left, 20 on the right and 30 below.
local SLOT_EDGE = 10
local WEAPON_BOTTOM = 10

-- Moves one slot's single anchor. The rest of its column is chained to it and
-- follows. Nil leaves that offset as it is.
local function NudgeSlot(slot, x, y)
	if not slot or slot:GetNumPoints() ~= 1 then
		return
	end
	local point, relativeTo, relativePoint, offsetX, offsetY = slot:GetPoint(1)
	slot:ClearAllPoints()
	slot:SetPoint(point, relativeTo, relativePoint, x or offsetX, y or offsetY)
end

local characterStyled

-- The gold frame and glows that play when gear is enchanted are fixed-size art
-- for the stock model area (the frame art is 387 by 420). Ours is larger, so
-- each time the effect shows, the art is stretched to it.
local ENCHANT_FRAME_W, ENCHANT_FRAME_H = 387, 420
local ENCHANT_GLOW, ENCHANT_SPARKLES = 650, 585
local ENCHANT_MASK_W, ENCHANT_MASK_H = 855, 670

local function FitEnchantAnimation(scene)
	local anim = scene.GearEnchantAnimation
	local fx = anim and anim.FrameFX
	local top = anim and anim.TopFrame
	if not (fx and top and top.Frame) then
		return
	end
	local function Fit()
		local w, h = scene:GetSize()
		if not w or w <= 0 or h <= 0 then
			return
		end
		local sx, sy = w / ENCHANT_FRAME_W, h / ENCHANT_FRAME_H
		top.Frame:ClearAllPoints()
		top.Frame:SetPoint("TOPLEFT", scene, "TOPLEFT", 0, 0)
		top.Frame:SetPoint("BOTTOMRIGHT", scene, "BOTTOMRIGHT", 0, 0)
		-- The glows spin, so they stay square and grow by the larger stretch.
		-- The mask stretches each way on its own.
		local grow = sx > sy and sx or sy
		for _, key in ipairs({ "PurpleGlow", "BlueGlow" }) do
			if fx[key] then
				fx[key]:SetSize(ENCHANT_GLOW * grow, ENCHANT_GLOW * grow)
			end
		end
		if fx.Sparkles then
			fx.Sparkles:SetSize(ENCHANT_SPARKLES * grow, ENCHANT_SPARKLES * grow)
		end
		if fx.Mask then
			fx.Mask:SetSize(ENCHANT_MASK_W * sx, ENCHANT_MASK_H * sy)
		end
	end
	fx:HookScript("OnShow", Fit)
	top:HookScript("OnShow", Fit)
end

local function StyleCharacterFrame()
	if characterStyled then
		return
	end
	local frame = _G.CharacterFrame
	local scene = _G.CharacterModelScene
	if not (frame and frame.LeftPaneHost and scene) then
		return
	end
	characterStyled = true

	leftBase = frame.LeftPaneHost:GetWidth()

	-- Head starts the left column, Hands the right one, main hand the weapon row.
	NudgeSlot(_G.CharacterHeadSlot, SLOT_EDGE)
	NudgeSlot(_G.CharacterHandsSlot, -SLOT_EDGE)
	NudgeSlot(_G.CharacterMainHandSlot, nil, WEAPON_BOTTOM)

	-- Blizzard only ever gives these four pieces a new texture, so hiding them
	-- by alpha holds.
	for _, key in ipairs({ "BackgroundTopLeft", "BackgroundTopRight", "BackgroundBotLeft", "BackgroundBotRight" }) do
		local piece = scene[key]
		if piece then
			piece:SetAlpha(0)
		end
	end

	-- SetPaperDollBackground sets the darkening overlay's alpha back to 0.85 on
	-- every update, so alpha cannot hide it. It is the only region on the
	-- scene's border layer, so the whole layer is switched off.
	scene:DisableDrawLayer("BORDER")

	FitEnchantAnimation(scene)

	local _, class = UnitClass("player")
	if class then
		local art = scene:CreateTexture(nil, "BACKGROUND", nil, -8)
		art:SetAllPoints()
		SetClassArt(art, class)
		FollowSize(scene, art)
		AddEdgeFades(art, -7)
	end

	if Wide() then
		-- Only UpdateSize puts the stock width back, and ShowSubFrame decides
		-- which tab gets the extra width.
		local function Reapply()
			ApplyCharacterWidth(frame)
		end
		if frame.UpdateSize then
			hooksecurefunc(frame, "UpdateSize", Reapply)
		end
		if frame.ShowSubFrame then
			hooksecurefunc(frame, "ShowSubFrame", Reapply)
		end
		frame:HookScript("OnShow", Reapply)
		if frame:IsShown() then
			Reapply()
		end
	end
end

-- Inspect window

local inspectStyled
local inspectArt, inspectFades, inspectLevel, inspectShade, inspectClass

local function ApplyInspectWidth(frame)
	-- InspectFrame is a plain ButtonFrameTemplate, not protected, so it resizes
	-- in combat too.
	if InCombatLockdown() and frame:IsProtected() then
		K.DeferCombat("InspectWidth", function()
			ApplyInspectWidth(frame)
		end)
		return
	end
	local paperDollShown = _G.InspectPaperDollFrame and _G.InspectPaperDollFrame:IsShown()
	local width = INSPECT_WIDTH + ((Wide() and paperDollShown) and INSPECT_EXTRA or 0)
	if frame:GetWidth() ~= width then
		frame:SetWidth(width)
	end
	if frame:GetHeight() ~= INSPECT_HEIGHT then
		frame:SetHeight(INSPECT_HEIGHT)
	end
end

-- The art only shows on the Character tab, the other tabs keep the stock inset.
-- It can only change on a tab switch or a new inspect, so no timer is needed.
local function RefreshInspectInfo(frame)
	local paperDoll = _G.InspectPaperDollFrame
	local shown = paperDoll and paperDoll:IsShown() or false
	inspectArt:SetShown(shown)
	for _, fade in ipairs(inspectFades) do
		fade:SetShown(shown)
	end

	local unit = frame.unit
	if not unit then
		return
	end

	local _, class = UnitClass(unit)
	if not IsSecret(class) and class and class ~= inspectClass then
		inspectClass = class
		SetClassArt(inspectArt, class)
	end
end

-- Read when inspect data arrives or gear changes. Each read bumps the token, so
-- a late retry or item load for an older read is dropped.
local inspectLinks = {}
local inspectToken = 0
-- Off unless switched on with /kkdebug ilvl.
local stream = K.Debug.Register("ilvl", "Tooltip and inspect window item level steps")

local function ShowInspectLevel(level)
	if level and level > 0 then
		inspectLevel:SetFormattedText("%s: %.1f", _G.STAT_AVERAGE_ITEM_LEVEL or "Item Level", level)
	else
		inspectLevel:SetText("")
	end
	-- Never as an empty bar.
	if inspectShade then
		inspectShade:SetShown(level and level > 0 or false)
	end
end

local function UpdateInspectLevel(frame, tries)
	if tries == 0 then
		inspectToken = inspectToken + 1
	end
	local token = inspectToken
	local unit = frame.unit
	if not (C.Skins.InspectItemLevel and unit and frame:IsShown()) then
		ShowInspectLevel(nil)
		return
	end

	local level, reason = K.GetInspectAverage(unit, inspectLinks)
	stream:Log("window unit=%s try=%d level=%s reason=%s visible=%s", tostring(unit), tries, tostring(level), tostring(reason), tostring(inspectLevel:IsVisible()))
	if reason == "partial" then
		-- Links are still arriving. Read again once the missing items load, or
		-- after a short wait. Past the cap it stays blank until the next
		-- inspect reply or gear change.
		if tries < INSPECT_LEVEL_TRIES then
			local function Again()
				if token == inspectToken then
					UpdateInspectLevel(frame, tries + 1)
				end
			end
			if not K.LoadMissingGear(unit, Again) then
				C_Timer.After(INSPECT_LEVEL_DELAY, Again)
			end
		end
		return
	elseif reason == "loading" then
		K.LoadGearLinks(inspectLinks, function()
			if token == inspectToken then
				ShowInspectLevel(K.AverageFromLinks(inspectLinks))
			end
		end)
		return
	end
	ShowInspectLevel(level)
end

local function WatchInspectLevel(frame)
	local events = CreateFrame("Frame", nil, frame)
	-- A child frame shows and hides with the window, so events are only listened
	-- to while it is open, without hooking the Blizzard frame's own scripts.
	events:SetScript("OnShow", function(self)
		stream:Log("window shown unit=%s", tostring(frame.unit))
		self:RegisterEvent("INSPECT_READY")
		self:RegisterEvent("UNIT_INVENTORY_CHANGED")
		RefreshInspectInfo(frame)
		UpdateInspectLevel(frame, 0)
	end)
	events:SetScript("OnHide", function(self)
		self:UnregisterAllEvents()
		inspectToken = inspectToken + 1
		ShowInspectLevel(nil)
	end)
	events:SetScript("OnEvent", function(_, event, arg)
		local unit = frame.unit
		stream:Log("window event %s arg=%s unit=%s", event, IsSecret(arg) and "<secret>" or tostring(arg), tostring(unit))
		if not unit then
			return
		end
		if event == "INSPECT_READY" then
			local guid = UnitGUID(unit)
			if IsSecret(arg) or IsSecret(guid) or not guid or arg ~= guid then
				return
			end
			-- A new player in the same open window brings their class art.
			RefreshInspectInfo(frame)
		elseif IsSecret(arg) or arg ~= unit then
			return
		end
		UpdateInspectLevel(frame, 0)
	end)
	if frame:IsShown() then
		events:GetScript("OnShow")(events)
	end
end

local function StyleInspectFrame()
	if inspectStyled then
		return
	end
	local frame = _G.InspectFrame
	local model = _G.InspectModelFrame
	local inset = frame and frame.Inset
	if not (frame and model and inset) then
		return
	end
	inspectStyled = true

	-- Over the inset's marble, so the marble is never touched.
	inspectArt = inset:CreateTexture(nil, "BACKGROUND", nil, -4)
	inspectArt:SetAllPoints()
	FollowSize(inset, inspectArt)
	inspectFades = AddEdgeFades(inspectArt, -3)
	local _, class = UnitClass("player")
	if class then
		SetClassArt(inspectArt, class)
	end

	-- The race background pieces, the overlay and the ornate corner borders.
	model:DisableDrawLayer("BACKGROUND")
	model:DisableDrawLayer("BORDER")
	model:DisableDrawLayer("OVERLAY")

	if _G.InspectGuildFrameBG then
		_G.InspectGuildFrameBG:SetAlpha(0)
	end

	local paperDoll = _G.InspectPaperDollFrame
	inspectLevel = (paperDoll or frame):CreateFontString(nil, "OVERLAY")
	K.SetFont(inspectLevel, ILVL_SIZE, K.FontOutlineStyle())
	inspectLevel:SetJustifyH("CENTER")
	-- Hung off the middle weapon slot. The weapon row is placed from the window's
	-- bottom edge, so a line placed from the inset would sit behind the slots.
	local weaponRow = _G.InspectSecondaryHandSlot or _G.InspectMainHandSlot
	if weaponRow then
		-- Above the gem and enchant markers too (GearInfo.lua), which sit in a
		-- 14 pixel strip 6 above the weapon row.
		inspectLevel:SetPoint("BOTTOM", weaponRow, "TOP", 0, 6 + 14 + 6)
	else
		inspectLevel:SetPoint("BOTTOM", inset, "BOTTOM", 0, 32)
	end
	-- The same fading strip the minimap readouts and unit frame names sit on.
	inspectShade = K.CreateTextShade(paperDoll or frame, "ARTWORK", 6)
	inspectShade:SetRegion(inspectLevel, 12, 3)
	inspectShade:SetColor(K.StripColor[1], K.StripColor[2], K.StripColor[3], K.GradientAlpha.strip)
	WatchInspectLevel(frame)

	-- Head starts the left column and Hands the right one, the rest are chained.
	NudgeSlot(_G.InspectHeadSlot, INSPECT_SLOT_X, INSPECT_SLOT_Y)
	NudgeSlot(_G.InspectHandsSlot, -INSPECT_SLOT_X, INSPECT_SLOT_Y)
	NudgeSlot(_G.InspectMainHandSlot, nil, INSPECT_WEAPON_BOTTOM)
	for _, name in ipairs(INSPECT_CHAINED) do
		NudgeSlot(_G["Inspect" .. name .. "Slot"], nil, INSPECT_SLOT_GAP)
	end

	-- The wider layout re-centers the model and the weapon row. Both are
	-- anchored to the window, so they follow the width from then on.
	if Wide() then
		model:ClearAllPoints()
		model:SetPoint("TOPLEFT", inset, "TOPLEFT", 46, -4)
		model:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -46, 48)

		local main, off, ranged = _G.InspectMainHandSlot, _G.InspectSecondaryHandSlot, _G.InspectRangedSlot
		if main and off and ranged then
			-- Three slots 37 wide with a 6 gap, centered as a row on the window.
			main:ClearAllPoints()
			main:SetPoint("BOTTOM", frame, "BOTTOM", -43, INSPECT_WEAPON_BOTTOM)
			off:ClearAllPoints()
			off:SetPoint("LEFT", main, "RIGHT", 6, 0)
			ranged:ClearAllPoints()
			ranged:SetPoint("LEFT", off, "RIGHT", 6, 0)
		end
	end

	-- The panel manager places windows from their size before showing them, so
	-- a size applied after the window opens comes too late. Blizzard calls
	-- InspectSwitchTabs before ShowUIPanel and on tab clicks. Runs always, for
	-- the height. The width only grows when the wide layout is on.
	if _G.InspectSwitchTabs then
		hooksecurefunc("InspectSwitchTabs", function()
			ApplyInspectWidth(frame)
			RefreshInspectInfo(frame)
		end)
	end
	ApplyInspectWidth(frame)
	RefreshInspectInfo(frame)
end

function Module:OnEnable()
	if not Enabled() then
		return
	end

	StyleCharacterFrame()

	K.OnAddOnLoaded("Blizzard_InspectUI", StyleInspectFrame)
end
