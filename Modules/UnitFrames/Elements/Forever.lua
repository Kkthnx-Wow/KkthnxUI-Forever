--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Forever.lua
	Purpose:
		The pieces of the unit frames that only exist on WoW Forever: the shaman
		totem row, the PvP flag icon and the hunter pet mood. The swing bars are
		in Modules/Misc/SwingTimer.lua.

		Each one is a thin skin over an oUF element. oUF owns the events and the
		game queries, so these builders only create the widgets, give them our
		bar texture, background and border, and park them on the frame's stacks.

		The totems are a row of four bars above the frame, one per element,
		each draining as its totem runs out. The row fades out while no totem
		is down.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local CreateFrame = CreateFrame
local GetTotemInfo = GetTotemInfo
local GetTotemDuration = GetTotemDuration
local IsSecret = K.IsSecret
local ipairs = ipairs
local pcall = pcall
local floor = math.floor
local GetPVPTimer = GetPVPTimer
local IsPVPTimerRunning = IsPVPTimerRunning
local UnitIsPVPFreeForAll = UnitIsPVPFreeForAll
local C_Timer_NewTicker = C_Timer.NewTicker

local INTERPOLATION = Enum.StatusBarInterpolation.Immediate
local REMAINING = Enum.StatusBarTimerDirection.RemainingTime

-- ---------------------------------------------------------------------------
-- Shaman totems
-- ---------------------------------------------------------------------------

local TOTEM_SLOTS = 4
-- The game's totem slots by element (FIRE_TOTEM_SLOT and the rest).
local SLOT_ELEMENT = { "fire", "earth", "water", "air" }
-- Seconds left when a segment starts to pulse.
local LOW_TIME = 10
local FADE_TIME = 0.25
local ICON_ALPHA = 0.3
-- An empty segment while the row is up, so a missing totem stands out.
local EMPTY_ALPHA = 0.5

-- Fade the whole row to an alpha with an animation of its own, so nothing is
-- polled while it rests.
local function FadeRow(holder, alpha)
	if holder.target == alpha then
		return
	end
	holder.target = alpha
	local fade = holder.fade
	fade:Stop()
	fade.alpha:SetFromAlpha(holder:GetAlpha())
	fade.alpha:SetToAlpha(alpha)
	fade:Play()
end

-- The icon is drawn across the whole segment, so it is cut to a strip of the
-- segment's shape instead of being squashed into it.
local function FitIcon(segment)
	local width, height = segment:GetSize()
	if not width or width <= 1 then
		return
	end
	local span = 0.84 * math.min(1, height / width)
	segment.Icon:SetTexCoord(0.08, 0.92, 0.5 - span / 2, 0.5 + span / 2)
end

local function StopPulse(segment)
	if segment.lowTimer then
		segment.lowTimer:Cancel()
		segment.lowTimer = nil
	end
	segment.pulse:Stop()
	segment.Bar:SetAlpha(1)
end

-- The faint icon across a segment, unless the player turned it off to keep
-- the bars plain.
local function ShowIcon(segment, icon)
	segment.Icon:SetTexture(icon)
	segment.Icon:SetShown(C.Unitframe.Player.TotemIcons ~= false)
end

local function SetEmpty(segment)
	segment.start = nil
	StopPulse(segment)
	-- SetValue does not stop a timer the bar is running, so a totem recalled
	-- early would leave its fill draining. The whole bar goes instead.
	segment.Bar:Hide()
	segment.Icon:Hide()
	segment.Spark:Hide()
	segment:EnableMouse(false)
	segment:SetAlpha(EMPTY_ALPHA)
end

-- One slot, by its duration: GetTotemInfo's first value stays true for an empty
-- slot on Forever. Returns whether a totem is down, or nil when unreadable.
local function UpdateSlot(element, slot)
	local segment = element[SHAMAN_TOTEM_PRIORITIES[slot]]
	if not segment then
		return false
	end
	local _, _, start, duration, icon = GetTotemInfo(slot)
	local timer = GetTotemDuration and GetTotemDuration(slot)

	if IsSecret(duration) then
		-- No comparing a hidden number: draw it from the duration object alone
		-- and keep the tooltip reachable.
		segment.start = nil
		StopPulse(segment)
		segment.Spark:Hide()
		segment.Bar:Show()
		ShowIcon(segment, icon)
		-- Taking secret arguments is only allowed to untainted code, so a
		-- refusal leaves the bar full rather than throwing.
		if not (timer and segment.Bar.SetTimerDuration and pcall(segment.Bar.SetTimerDuration, segment.Bar, timer, INTERPOLATION, REMAINING)) then
			segment.Bar:SetValue(1)
		end
		segment:EnableMouse(true)
		segment:SetAlpha(1)
		return nil
	end

	if not (duration and duration > 0) then
		SetEmpty(segment)
		return false
	end

	ShowIcon(segment, icon)
	segment.Bar:Show()
	segment.Spark:Show()
	segment:EnableMouse(true)
	segment:SetAlpha(1)
	-- Every update reads all four slots, so a totem already drawn is left alone:
	-- re-arming it would restart a pulse already running.
	if segment.start == start then
		return true
	end
	segment.start = start
	if timer and segment.Bar.SetTimerDuration then
		segment.Bar:SetTimerDuration(timer, INTERPOLATION, REMAINING)
	else
		segment.Bar:SetValue(1)
	end

	-- Pulse through the last seconds. The timer starts the pulse at a known
	-- moment instead of the row checking the time every frame.
	StopPulse(segment)
	local left = timer and timer.GetRemainingDuration and not timer:HasSecretValues() and timer:GetRemainingDuration()
	if left and left > 0 then
		if left <= LOW_TIME then
			segment.pulse:Play()
		else
			segment.lowTimer = C_Timer.NewTimer(left - LOW_TIME, function()
				segment.lowTimer = nil
				segment.pulse:Play()
			end)
		end
	end
	return true
end

-- Reads all four slots each time: after a reload the first pass can run before
-- the slots are ready, and the game only names the slot that changed.
local function UpdateTotems(self)
	local element = self.Totems
	for slot = 1, TOTEM_SLOTS do
		element.down[slot] = UpdateSlot(element, slot)
	end
	-- The row shows while any totem is down, and while that cannot be read.
	local any = false
	for i = 1, TOTEM_SLOTS do
		if element.down[i] ~= false then
			any = true
			break
		end
	end
	FadeRow(element.holder, any and 1 or 0)
end

-- The bar sits a pixel inside its segment on each side.
local function SizeTotemSpark(spark)
	K.SetSpark(spark, math.max(1, C.Unitframe.ClassPower.Height - 2), true)
end

-- One segment: a bar in its element's colour that drains as the totem runs out,
-- with the totem's icon faint across it and a spark on the draining edge.
local function CreateSegment(holder, slot)
	local color = K.TotemColors[SLOT_ELEMENT[slot]]
	local r, g, b = color[1], color[2], color[3]

	local segment = CreateFrame("Button", nil, holder)
	K.CreateBackground(segment, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.CreateBorder(segment)

	local bar = CreateFrame("StatusBar", nil, segment)
	bar:SetPoint("TOPLEFT", 1, -1)
	bar:SetPoint("BOTTOMRIGHT", -1, 1)
	bar:SetStatusBarTexture(Module.Texture())
	bar:SetStatusBarColor(r, g, b)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(0)
	segment.Bar = bar

	local icon = bar:CreateTexture(nil, "ARTWORK", nil, 1)
	icon:SetAllPoints(bar)
	icon:SetAlpha(ICON_ALPHA)
	icon:Hide()
	segment.Icon = icon

	local spark = bar:CreateTexture(nil, "OVERLAY")
	SizeTotemSpark(spark)
	K.TintSpark(spark, math.min(1, r + 0.3), math.min(1, g + 0.3), math.min(1, b + 0.3))
	local fill = bar:GetStatusBarTexture()
	spark:SetPoint("TOP", fill, "TOPRIGHT", 0, 0)
	spark:SetPoint("BOTTOM", fill, "BOTTOMRIGHT", 0, 0)
	spark:Hide()
	segment.Spark = spark

	local pulse = bar:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local dim = pulse:CreateAnimation("Alpha")
	dim:SetFromAlpha(1)
	dim:SetToAlpha(0.35)
	dim:SetDuration(0.5)
	segment.pulse = pulse

	segment:SetScript("OnSizeChanged", FitIcon)
	-- oUF only gives a segment its tooltip when the mouse is on at enable time.
	-- The first update turns it off again for an empty slot.
	segment:EnableMouse(true)
	return segment
end

-- Spread the four segments across the row, like combo points.
local function LayoutRow(holder)
	local width = holder:GetWidth()
	if not width or width <= 1 then
		return
	end
	local spacing = C.Unitframe.ClassPower.Spacing
	local size = (width - spacing * (TOTEM_SLOTS - 1)) / TOTEM_SLOTS
	for i, segment in ipairs(holder.segments) do
		segment:ClearAllPoints()
		segment:SetWidth(size)
		segment:SetPoint("TOPLEFT", holder, "TOPLEFT", (i - 1) * (size + spacing), 0)
		segment:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", (i - 1) * (size + spacing), 0)
	end
end

-- A new height and spacing for a built row.
function Module.ConfigureTotems(self)
	local holder = self.Totems and self.Totems.holder
	if not holder then
		return
	end
	holder:SetHeight(C.Unitframe.ClassPower.Height)
	LayoutRow(holder)
	for _, segment in ipairs(holder.segments) do
		SizeTotemSpark(segment.Spark)
	end
end

-- Four segments above the frame, where combo points sit, in the game's totem
-- order (earth, fire, water, air). The row fades out while no totem is down.
function Build.Totems(self)
	if K.Class ~= "SHAMAN" or not C.Unitframe.Player.Totems then
		return
	end

	local holder = CreateFrame("Frame", nil, self)
	Module.StackUp(self, holder, C.Unitframe.ClassPower.Height)
	holder:SetAlpha(0)
	holder.target = 0

	local fade = holder:CreateAnimationGroup()
	fade.alpha = fade:CreateAnimation("Alpha")
	fade.alpha:SetDuration(FADE_TIME)
	fade:SetToFinalAlpha(true)
	fade:SetScript("OnFinished", function()
		holder:SetAlpha(holder.target)
	end)
	holder.fade = fade

	local totems = { holder = holder, down = {} }
	holder.segments = {}
	for i = 1, TOTEM_SLOTS do
		-- Segment i shows the slot whose priority is i, so its colour is that
		-- slot's element.
		local slot
		for s = 1, TOTEM_SLOTS do
			if SHAMAN_TOTEM_PRIORITIES[s] == i then
				slot = s
			end
		end
		local segment = CreateSegment(holder, slot or i)
		totems[i] = segment
		holder.segments[i] = segment
	end
	holder:SetScript("OnSizeChanged", LayoutRow)

	totems.Override = UpdateTotems

	self.Totems = totems
end

-- ---------------------------------------------------------------------------
-- PvP flag
-- ---------------------------------------------------------------------------

-- Which settings block holds a frame's PvPIcon switch.
local PVP_CONFIG = { player = "Player", target = "Target", focus = "Focus", arena = "Arena" }

-- The time until your own flag drops, under the badge. The game only counts once
-- you have left the fight and hostile ground, so the ticker runs just then.
local function UpdatePvPTimer(icon)
	local left
	if IsPVPTimerRunning() and not UnitIsPVPFreeForAll("player") then
		left = floor(GetPVPTimer() / 1000)
	end
	if not left or left < 0 then
		icon.Timer:Hide()
		if icon.ticker then
			icon.ticker:Cancel()
			icon.ticker = nil
		end
		return
	end
	icon.Timer:SetFormattedText("%d:%02d", floor(left / 60), left % 60)
	icon.Timer:Show()
	if not icon.ticker then
		icon.ticker = C_Timer_NewTicker(1, function()
			UpdatePvPTimer(icon)
		end)
	end
end

local function OnPvPTimer(self)
	UpdatePvPTimer(self.PvPIndicator)
end

-- The faction or free for all badge beside the portrait, on the outer side so it
-- never covers the frame. oUF picks the art and shows it only while flagged.
-- height defaults to 27, the width follows the badge's 24 by 27 shape.
function Build.PvPIndicator(self, side, height)
	local cfg = C.Unitframe[PVP_CONFIG[self.mystyle] or "Target"]
	if cfg and cfg.PvPIcon == false then
		return
	end

	local anchor = self.Portrait or self.Health
	local icon = self:CreateTexture(nil, "OVERLAY")
	height = height or 27
	icon:SetSize(K.Round(height * 24 / 27), height)
	-- The small faction circles the stock unit frames use, named here so the
	-- art stays the same whatever the game's style table says. Free for all
	-- keeps the stock icon, it has no circle. The game's PvP icon helper sizes
	-- the icon to its atlas unless told not to, so useAtlasSize false keeps the
	-- size above.
	icon.hordeAtlas = "UI-HUD-UnitFrame-SmallCircle-Horde"
	icon.allianceAtlas = "UI-HUD-UnitFrame-SmallCircle-Alliance"
	icon.useAtlasSize = false
	if side == "left" then
		icon:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
	else
		icon:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
	end

	self.PvPIndicator = icon
	if self.mystyle == "player" then
		icon.Timer = Module.NewText(self, 10)
		icon.Timer:SetPoint("TOP", icon, "BOTTOM", 0, -1)
		icon.Timer:Hide()
		icon.PostUpdate = UpdatePvPTimer
		self:RegisterEvent("PVP_TIMER_UPDATE", OnPvPTimer, true)
	end
	return icon
end

-- ---------------------------------------------------------------------------
-- Hunter pet mood
-- ---------------------------------------------------------------------------

-- Happy, content or unhappy, shown on a hunter's pet only. oUF hides it for every
-- other unit and class, so the builder can be called for any pet frame.
function Build.PetHappiness(self)
	if K.Class ~= "HUNTER" or C.Unitframe.Pet.Happiness == false then
		return
	end

	local icon = self.Health:CreateTexture(nil, "OVERLAY")
	icon:SetSize(14, 14)
	icon:SetPoint("RIGHT", self.Health, "RIGHT", -2, 0)

	self.Happiness = icon
	if C.Unitframe.Pet.FeedMenu ~= false and Module.AttachPetFeed then
		Module.AttachPetFeed(self, icon)
	end
	return icon
end
