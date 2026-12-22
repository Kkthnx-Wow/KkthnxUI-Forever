--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/Preview.lua
	Purpose:
		Test plates. Real nameplates only exist for units in view, so judging the
		layout means standing next to mobs. This spawns four frames through the
		real nameplate style (an enemy, a targeted enemy, a friendly name-only
		plate and a totem badge) pointed at the player, and fills them with stand-in content: debuff
		icons, a cast, a quest marker, an elite badge, a raid marker and private
		aura boxes. Because they are built by the same style they follow every
		nameplate setting, so spacing, overlap and clipping show up here first.

		The frames are cosmetic. They sit under a plain holder that is hidden on
		exit and whenever combat starts, since a secure frame cannot be hidden
		directly in combat but its non-secure parent can.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Nameplates")
local oUF = K.oUF

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local UnregisterUnitWatch = UnregisterUnitWatch
local ipairs = ipairs
local max = math.max
local min = math.min
local floor = math.floor

local TARGET_ACCENT = { 1, 0.9, 0.2 }

-- x is the offset from screen centre. Wide enough apart that a full row of
-- debuffs, the icons beside the bar and the target arrows never reach the next.
local VARIANTS = {
	{ x = -270, pct = 62, enemy = true, elite = true, quest = true },
	{ x = 0, pct = 35, enemy = true, target = true, marker = true, private = true },
	{ x = 270, nameOnly = true },
	-- A fire totem badge under the middle plate, shown when badges are on.
	{ x = 0, y = -90, badge = "fire" },
}

local preview

-- Blizzard draws private auras into anchors we hand it, so there is nothing to
-- fill. Plain boxes at the same size and spacing show where the row will sit.
local function ShowPrivateBoxes(frame, on)
	frame.__fakeBoxes = frame.__fakeBoxes or {}
	for i = 1, frame.num or 3 do
		local box = frame.__fakeBoxes[i]
		if not box then
			box = frame:CreateTexture(nil, "ARTWORK")
			box:SetColorTexture(0.55, 0.3, 0.85, 0.9)
			frame.__fakeBoxes[i] = box
		end
		box:ClearAllPoints()
		box:SetSize(frame.size, frame.size)
		box:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", (i - 1) * (frame.size + frame.spacing), 0)
		box:SetShown(on)
	end
end

-- The stand-in icons are placed once, when they are made. Spacing, count and
-- alignment can change while the plates are up, so the ones already made are put
-- where the live row would have them. Only a row that needs more icons than it
-- ever had makes a new set, so a drag back and forth makes none.
local ROWS = { "KKUI_Debuffs", "KKUI_Buffs", "KKUI_CrowdControl" }

local function FakeCount(opts)
	local total = 0
	for _, slot in ipairs(opts.slots) do
		total = total + slot.max
	end
	return min(total, opts.perRow * 2)
end

local function DropShortRows(plate)
	for _, key in ipairs(ROWS) do
		local row = plate[key]
		local fakes = row and row.__kkuiFakes
		if fakes and #fakes < FakeCount(row.__kkuiOpts) then
			for _, fake in ipairs(fakes) do
				fake:Hide()
			end
			row.__kkuiFakes = nil
		end
	end
end

local function ArrangeRows(plate)
	for _, key in ipairs(ROWS) do
		local row = plate[key]
		local fakes = row and row.__kkuiFakes
		if fakes then
			local opts = row.__kkuiOpts
			local count, perRow = FakeCount(opts), opts.perRow
			local step = opts.size + opts.spacing
			local side = opts.growthH == "Left" and -1 or 1
			local middle = (min(count, perRow) - 1) / 2
			for i, fake in ipairs(fakes) do
				local column, line = (i - 1) % perRow, floor((i - 1) / perRow)
				fake:ClearAllPoints()
				if opts.centred then
					fake:SetPoint("BOTTOM", row, "BOTTOM", (column - middle) * step, line * step)
				else
					fake:SetPoint(opts.anchorPoint, row, opts.anchorPoint, column * step * side, line * step)
				end
				fake:SetShown(i <= count)
			end
		end
	end
end

local function Decorate(plate, variant)
	local UnitFrames = K:GetModule("UnitFrames", true)

	plate:UpdateAllElements("KKUI_Preview")

	if variant.badge then
		-- Drawn by the health pass once the plate updates. Nothing to fill in, but
		-- the player behind it has a class, which no totem does.
		if plate.ClassIcon then
			plate.ClassIcon:Hide()
		end
		plate:SetShown(C.Nameplate.TotemBadges or C.Nameplate.MinionBadges)
		return
	end

	if variant.nameOnly then
		local guild = plate.GuildName
		if guild then
			local text = guild:GetText()
			if not text or text == "" then
				guild:SetText("<Guild Name>")
			end
		end
		-- Your own class stands in for the friendly player's.
		local icon = plate.ClassIcon
		local atlas = K.Class and ("classicon-" .. K.Class:lower())
		if icon and atlas and C_Texture.GetAtlasInfo(atlas) then
			icon:SetAtlas(atlas)
			icon.__key = nil
			icon:Show()
		end
		return
	end

	local health = plate.Health
	health:SetMinMaxValues(0, 100)
	health:SetValue(variant.pct)
	-- The live hostile colour, so the preview follows the reaction palette.
	local hostile = variant.enemy and oUF.colors.reaction[2]
	if hostile then
		health:SetStatusBarColor(hostile:GetRGB())
	end
	if plate.HealthText then
		-- Tags update from one shared frame, so silencing the plate is not enough.
		plate:Untag(plate.HealthText)
		plate.HealthText:SetText(variant.pct .. "%")
	end
	-- The player is never attackable, so show the execute tick and tint by hand.
	if plate.ExecuteMark then
		plate.ExecuteMark:SetShown(variant.enemy == true and (C.Nameplate.ExecuteRange or 0) > 0)
	end
	if plate.ExecuteTint then
		local inRange = variant.enemy and variant.pct <= (C.Nameplate.ExecuteRange or 0)
		plate.ExecuteTint:SetAlpha(inRange and Module.EXECUTE_ALPHA or 0)
	end

	if variant.elite and plate.Classification then
		plate.Classification:SetAtlas("nameplates-icon-elite-gold")
		plate.Classification.__kind = "gold"
		plate.Classification:Show()
	end
	if variant.quest and plate.QuestIcon then
		plate.QuestIcon:Show()
		plate.QuestIcon.__shown = nil
		plate.QuestCount:SetText("3/7")
	end
	if variant.marker and plate.RaidTargetIndicator and SetRaidTargetIconTexture then
		SetRaidTargetIconTexture(plate.RaidTargetIndicator, 8)
		plate.RaidTargetIndicator:Show()
	end
	if variant.target and C.Nameplate.TargetHighlight and plate.KKUI_Shadow then
		plate.KKUI_Shadow:SetBackdropBorderColor(TARGET_ACCENT[1], TARGET_ACCENT[2], TARGET_ACCENT[3], 1)
		-- Painted behind the style's back, so drop its remembered colour.
		plate.KKUI_Shadow.__r = nil
	end
	Module.UpdateTargetArrows(plate)
	if plate.PrivateAuras then
		ShowPrivateBoxes(plate.PrivateAuras, variant.private == true)
	end

	-- Debuff icons and the cast come from the unit frame test mode's stand-ins.
	if UnitFrames and UnitFrames.PreviewFrame then
		DropShortRows(plate)
		UnitFrames.PreviewFrame(plate)
		ArrangeRows(plate)
	end

	-- One plate aims its cast at you, the other casts an important spell at a
	-- party member.
	if plate.Castbar then
		Module.PreviewCastGlow(plate.Castbar, variant.target, variant.elite)
	end
	local castTarget = plate.Castbar and plate.Castbar.TargetText
	if castTarget then
		if variant.target then
			castTarget:SetText(_G.YOU or "You")
			castTarget:SetTextColor(1, 0.35, 0.3)
		else
			castTarget:SetText(K.Name or "")
			castTarget:SetTextColor(K.ClassColorRGB(K.Class))
		end
	end
end

local function Build()
	local db = C.Nameplate
	local holder = CreateFrame("Frame", nil, UIParent)
	holder:SetSize(1, 1)
	holder:SetFrameStrata("MEDIUM")
	holder:Hide()
	-- A secure child cannot be hidden in combat, its plain parent can.
	holder:RegisterEvent("PLAYER_REGEN_DISABLED")
	holder:SetScript("OnEvent", function(self)
		Module:HidePreview()
		self:Hide()
	end)

	oUF:SetActiveStyle("KkthnxUI_NamePlate")
	local plates = {}
	for i, variant in ipairs(VARIANTS) do
		-- noHandle, or the spawn silences Blizzard's player frame, which stays gone
		-- until a reload when our unit frames are turned off.
		local plate = oUF:Spawn("player", "KKUI_NamePlatePreview" .. i, true)
		-- The unit watch would keep the frame on and fight the holder.
		UnregisterUnitWatch(plate)
		plate:SetParent(holder)
		plate:SetSize(db.Width, db.Height + 24)
		plate:SetPoint("CENTER", holder, "CENTER", variant.x, variant.y or 0)
		plate:EnableMouse(false)
		plate.__previewNameOnly = variant.nameOnly or false
		plate.__previewBadge = variant.badge or false
		plate.__previewTarget = variant.target or nil
		plate:Show()
		-- A player frame underneath, so your own health or a new target would
		-- write over the sample content.
		plate:UnregisterAllEvents()
		plates[i] = plate
	end
	return { holder = holder, plates = plates }
end

function Module:HidePreview()
	if not preview or not preview.holder:IsShown() then
		return
	end
	local UnitFrames = K:GetModule("UnitFrames", true)
	for _, plate in ipairs(preview.plates) do
		if UnitFrames and UnitFrames.ClearPreview then
			UnitFrames.ClearPreview(plate)
		end
		if plate.PrivateAuras then
			ShowPrivateBoxes(plate.PrivateAuras, false)
		end
	end
	preview.holder:Hide()
end

-- An option changed, so the test plates take it on too. Called out of combat by
-- Module:ApplySettings, since these are secure frames.
function Module:RefreshPreview()
	if not preview then
		return
	end
	local db = C.Nameplate
	local shown = preview.holder:IsShown()
	for i, plate in ipairs(preview.plates) do
		plate:SetSize(db.Width, db.Height + 24)
		-- The options pass turned some events back on, see Build.
		plate:UnregisterAllEvents()
		if shown then
			Decorate(plate, VARIANTS[i])
		end
	end
end

-- How far the row reaches from its middle, icons and long names included.
local REACH_LEFT, REACH_RIGHT, REACH_UP = 410, 360, 180

-- The middle of the screen is where the options window sits, and it hid the
-- plates its own button had just switched on. With the window open they go
-- beside it, or under it when neither side has the room.
local function PlaceHolder(holder)
	local window = K.GUI and K.GUI.window
	holder:ClearAllPoints()
	if not (window and window:IsShown() and window:GetLeft()) then
		holder:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		return
	end
	local scale = window:GetEffectiveScale() / UIParent:GetEffectiveScale()
	local left, right = window:GetLeft() * scale, window:GetRight() * scale
	local bottom = window:GetBottom() * scale
	local _, middle = window:GetCenter()
	middle = middle * scale
	if left >= REACH_LEFT + REACH_RIGHT then
		holder:SetPoint("CENTER", UIParent, "BOTTOMLEFT", left - REACH_RIGHT, middle)
	elseif UIParent:GetWidth() - right >= REACH_LEFT + REACH_RIGHT then
		holder:SetPoint("CENTER", UIParent, "BOTTOMLEFT", right + REACH_LEFT, middle)
	else
		holder:SetPoint("CENTER", UIParent, "BOTTOM", 0, max(bottom - REACH_UP, 120))
	end
end

function Module:TogglePreview()
	if InCombatLockdown() then
		K.Print(L["Cannot show the test plates in combat."])
		return
	end
	if not self.driver then
		K.Print(L["Nameplates are turned off, so there is nothing to preview."])
		return
	end

	if preview and preview.holder:IsShown() then
		self:HidePreview()
		K.Print(L["Test plates OFF."])
		return
	end

	-- Spawned on first use, so it costs nothing until it is asked for.
	preview = preview or Build()
	PlaceHolder(preview.holder)
	preview.holder:Show()
	for i, plate in ipairs(preview.plates) do
		Decorate(plate, VARIANTS[i])
	end
	K.Print(L["Test plates ON. They follow your nameplate settings. Run the command again to hide them."])
end
