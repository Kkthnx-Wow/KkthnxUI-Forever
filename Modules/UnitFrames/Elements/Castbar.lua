--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Castbar.lua
	Purpose:
		Castbars. The player, target and focus bars are detached with a mover of their
		own. Boss and group bars stay attached above their unit.

		The client drives the progress through SetTimerDuration and a DurationObject,
		so nothing here does start and end arithmetic. Whether a cast can be
		interrupted may be a secret boolean. K.ColorCastBar colors the bar for both
		kinds.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local CreateFrame = CreateFrame
local UnitCastingInfo = _G.UnitCastingInfo
local UnitChannelInfo = UnitChannelInfo
local IsSecret = K.IsSecret
local GetNetStats = GetNetStats

-- The cast colors in Core/Palette.lua: gold for a cast, green for a channel,
-- silver gray for one you cannot interrupt, red for one interrupted or failed.
local CAST_COLOR = K.CastColors.cast
local FAIL_COLOR = K.CastColors.fail
local IsChanneling = K.IsChanneling

-- Callbacks

-- How far the end of the cast has moved since it started: later for a cast,
-- earlier for a channel. Whether the client's own delay value counts one hit or
-- all of them is unknown. Only the player's own cast is readable.
local PUSHBACK_MIN_MS = 50 -- below this it is rounding, not a hit

local function CastEnd(unit)
	local name, _, _, _, endMS = UnitCastingInfo(unit)
	if name then
		return endMS, false
	end
	name, _, _, _, endMS = UnitChannelInfo(unit)
	if name then
		return endMS, true
	end
end

local function UpdatePushback(self, unit, isStart)
	local text = self.Pushback
	local endMS, channel = CastEnd(unit)
	if IsSecret(endMS) or not endMS then
		self.__pushEnd = nil
		text:SetText("")
		return
	end
	if isStart or not self.__pushEnd or self.__pushChannel ~= channel then
		self.__pushEnd = endMS
		self.__pushChannel = channel
		text:SetText("")
		return
	end
	local shift = channel and (self.__pushEnd - endMS) or (endMS - self.__pushEnd)
	if shift >= PUSHBACK_MIN_MS then
		-- Time added to a cast, or time lost from a channel.
		text:SetFormattedText(channel and "-%.1f" or "+%.1f", shift / 1000)
	else
		text:SetText("")
	end
end

-- Runs after oUF has sized the latency zone. A cast whose start and end read
-- the same (the Lesser Arcane Amalgamation item cast) makes that width 0 / 0, a
-- NaN that slips past oUF's cap. Under 1 ms of latency (a local realm reads 0)
-- oUF sets a width of 0, which a texture does not treat as empty, so the zone
-- is hidden.
local function ClampSafeZone(self)
	local safe = self.SafeZone
	if not safe then
		return
	end
	local latency = select(4, GetNetStats())
	local width, barWidth = safe:GetWidth(), self:GetWidth()
	if not latency or latency < 1 or width ~= width or width <= 0 then
		safe:SetWidth(0.001)
		safe:Hide()
	elseif width > barWidth then
		safe:SetWidth(barWidth)
		safe:Show()
	else
		safe:Show()
	end
end

local function OnCastStart(self, unit, _, notInterruptible)
	ClampSafeZone(self)
	-- An interrupt turns the duration binding off to stop the old cast counting
	-- down.
	self.__failed = nil
	self.__channel = IsChanneling(unit)
	if self.Time and self.Time.binding then
		self.Time.binding:SetEnabled(true)
	end
	K.ColorCastBar(self, notInterruptible)
	if self.__ticks then
		Module.ChannelTicks.Update(self, unit, true)
	end
	if self.Pushback then
		UpdatePushback(self, unit, true)
	end
end

-- Pushback moves the cast's end, so the ticks are placed again.
local function OnCastUpdate(self, unit)
	if self.__ticks then
		Module.ChannelTicks.Update(self, unit, false)
	end
	if self.Pushback then
		UpdatePushback(self, unit, false)
	end
end

local function OnCastStop(self)
	if self.__ticks then
		Module.ChannelTicks.Hide(self)
	end
	if self.Pushback then
		self.Pushback:SetText("")
		self.__pushEnd = nil
	end
end

-- Must not clear the failed state, or an interrupted bar still on screen for
-- its hold time would start counting again.
local function OnCastInterruptible(self, _, _, notInterruptible)
	if self.__failed then
		return
	end
	K.ColorCastBar(self, notInterruptible)
end

local function OnCastFail(self)
	OnCastStop(self)
	self:SetStatusBarColor(FAIL_COLOR[1], FAIL_COLOR[2], FAIL_COLOR[3])
	-- oUF keeps the bar up for timeToHold. The flag holds back recolors meanwhile.
	self.__failed = true
	if self.Time then
		-- oUF hands the font string to a client side duration binding, which keeps
		-- counting the original cast down over anything set here. Switching it off
		-- stops it, the same call oUF makes when the element is disabled.
		if self.Time.binding then
			self.Time.binding:SetEnabled(false)
		end
		self.Time:SetText("")
	end
	-- Full, so a stopped cast reads as stopped and not frozen part way through.
	self:SetMinMaxValues(0, 1)
	self:SetValue(1)
end

-- Construction

-- Parented to the bar and not the holder, so oUF hiding the bar takes the icon
-- with it.
local function AddIcon(cast, side, gradient)
	local holder = CreateFrame("Frame", nil, cast)
	if side == "right" then
		holder:SetPoint("LEFT", cast, "RIGHT", Module.GAP, 0)
	else
		holder:SetPoint("RIGHT", cast, "LEFT", -Module.GAP, 0)
	end
	if gradient then
		K.CreateGradientBackground(holder, 0.9)
	else
		K.CreateBackground(holder, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	end
	K.CreateBorder(holder)

	local icon = holder:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	cast.Icon = icon
	cast.IconHolder = holder
	return holder
end

-- Runs at login and after a change. A part is made when first wanted. One
-- switched off is hidden and taken off the bar, so oUF leaves it alone. The
-- timer is only hidden, as oUF ties it to the cast when the bar is enabled.
local function ConfigureBar(cast)
	local db, opts = C.Unitframe.Castbar, cast.__opts
	local height = opts.height
	-- The fixed height bars on the group and boss frames keep one font size.
	local fontSize = opts.fontSize or (height >= 24 and 12 or 11)

	cast:SetHeight(height)
	cast.timeToHold = db.TimeToHold

	local shield = cast.Shield
	if shield then
		local lock = height * 1.1
		shield:SetSize(lock * (63 / 76), lock) -- the atlas aspect ratio
	end

	local spark = cast.__spark
	if db.ShowSpark then
		if not spark then
			spark = cast:CreateTexture(nil, "OVERLAY")
			spark:SetPoint("CENTER", cast:GetStatusBarTexture(), "RIGHT", 0, 0)
			cast.__spark = spark
		end
		K.SetSpark(spark, height, true)
		if not cast.Spark then
			-- A failed cast held in red has no spark.
			spark:SetShown(not cast.__failed)
		end
	elseif spark then
		spark:Hide()
	end
	cast.Spark = db.ShowSpark and spark or nil

	local name, time = cast.Text, cast.Time
	K.SetFont(name, fontSize, K.FontOutlineStyle())
	K.SetFont(time, fontSize, K.FontOutlineStyle())
	time:SetShown(db.ShowTimer and true or false)

	-- The right edge the spell name stops at, the timer when there is one.
	local nameEnd, nameGap = cast, -4
	if db.ShowTimer then
		nameEnd, nameGap = time, opts.timerGap or -6
	end

	local push = cast.__push
	if opts.pushback and db.ShowPushback then
		if not push then
			-- Not named Delay, which oUF would write from its own delay sum on every
			-- frame.
			push = Module.NewText(cast, fontSize - 1)
			local red = K.Colors.negative
			push:SetTextColor(red[1], red[2], red[3])
			push:SetJustifyH("RIGHT")
			cast.__push = push
		end
		K.SetFont(push, fontSize - 1, K.FontOutlineStyle())
		push:ClearAllPoints()
		if nameEnd == cast then
			push:SetPoint("RIGHT", cast, "RIGHT", -4, 0)
		else
			push:SetPoint("RIGHT", nameEnd, "LEFT", -2, 0)
		end
		push:Show()
		cast.Pushback = push
		-- Empty most of the time, so the name keeps the same gap it had.
		nameEnd, nameGap = push, (nameEnd == cast) and 0 or (nameGap + 2)
	elseif push then
		push:Hide()
		push:SetText("")
		cast.Pushback, cast.__pushEnd = nil, nil
	end

	name:ClearAllPoints()
	name:SetPoint("LEFT", cast, "LEFT", 4, 0)
	if nameEnd == cast then
		name:SetPoint("RIGHT", cast, "RIGHT", nameGap, 0)
	else
		name:SetPoint("RIGHT", nameEnd, "LEFT", nameGap, 0)
	end

	local showIcon = opts.iconAlways or db.ShowIcon
	local newIcon = showIcon and not cast.IconHolder
	if newIcon then
		AddIcon(cast, opts.iconSide, opts.iconAlways)
	end
	if cast.IconHolder then
		cast.IconHolder:SetSize(height, height)
		cast.IconHolder:SetShown(showIcon and true or false)
	end

	local safe = cast.__safe
	if opts.latency and db.ShowLatency then
		if not safe then
			-- The bar's own texture, so it reads as part of the bar. Under the overlay
			-- layer, so the timer stays readable.
			safe = cast:CreateTexture(nil, "ARTWORK", nil, 2)
			K.SetTextureAsset(safe, Module.Texture())
			local red = K.Colors.negative
			safe:SetVertexColor(red[1], red[2], red[3], 0.75)
			cast.__safe = safe
		end
		if not cast.SafeZone then
			-- Nothing to mark until a cast has placed it.
			safe:Hide()
			cast.SafeZone = safe
		end
	elseif safe then
		safe:Hide()
		cast.SafeZone = nil
	end

	if opts.ticks and db.ShowTicks then
		if not cast.__ticks then
			cast.__ticks = cast.__tickLines
			if not cast.__ticks then
				Module.ChannelTicks.Attach(cast)
				cast.__tickLines = cast.__ticks
			end
		end
	elseif cast.__ticks then
		Module.ChannelTicks.Hide(cast)
		cast.__ticks = nil
	end

	local follows = cast.__ticks or cast.Pushback
	cast.PostCastUpdate = follows and OnCastUpdate or nil
	cast.PostCastStop = follows and OnCastStop or nil
	return newIcon
end

-- A group member who leaves the client's sight in the middle of a cast sends no
-- stop event. A bar whose unit has had no cast for longer than a stopped one is
-- held goes away. A child of the bar, so it runs only while the bar shows.
local LOST_CAST_CHECK = 0.5

local function WatchForLostCast(self, cast)
	local watch = CreateFrame("Frame", nil, cast)
	local elapsed, idle = 0, 0
	watch:SetScript("OnShow", function()
		elapsed, idle = 0, 0
	end)
	watch:SetScript("OnUpdate", function(_, delta)
		elapsed = elapsed + delta
		if elapsed < LOST_CAST_CHECK then
			return
		end
		local unit = self.unit
		if cast.__kkuiFake or not unit or UnitCastingInfo(unit) or UnitChannelInfo(unit) then
			idle = 0
		else
			idle = idle + elapsed
			if idle > (cast.timeToHold or 0) + LOST_CAST_CHECK then
				cast:Hide()
			end
		end
		elapsed = 0
	end)
	cast.LostCastWatch = watch
end

-- The bar itself with the parts every bar has. opts stays on the bar for
-- ConfigureBar:
--   height          bar height
--   iconSide        "left" (default) or "right"
--   iconAlways      the icon does not follow Show Cast Icon
--   fontSize        fixed text size, otherwise it follows the height
--   timerGap        gap between the spell name and the timer
--   latency         show the latency safe zone (player only)
--   ticks           show channel tick marks (player only)
--   pushback        show how much a hit pushed the cast back (player only)
--   shield          the padlock on a cast that cannot be interrupted
local function CreateBar(self, parent, opts)
	local cast = CreateFrame("StatusBar", nil, parent)
	cast.__opts = opts
	cast:SetStatusBarTexture(Module.Texture())
	cast:SetStatusBarColor(CAST_COLOR[1], CAST_COLOR[2], CAST_COLOR[3])
	K.CreateGradientBackground(cast, 0.9)
	K.CreateBorder(cast)

	-- timeToHold keeps a stopped cast up in red. Without it oUF hides the bar the
	-- frame after a kick, and the fail color is never seen.
	cast.PostCastStart = OnCastStart
	-- A cast can turn interruptible while it runs, say when a kick immunity drops.
	cast.PostCastInterruptible = OnCastInterruptible
	cast.PostCastFail = OnCastFail
	cast.PostCastInterrupted = OnCastFail

	WatchForLostCast(self, cast)

	-- oUF drives the padlock's alpha from notInterruptible.
	if opts.shield then
		local shield = cast:CreateTexture(nil, "OVERLAY")
		shield:SetAtlas("UI-CharacterCreate-PadLock", false)
		shield:SetPoint("CENTER", cast, "CENTER", 0, 0)
		shield:SetAlpha(0)
		cast.Shield = shield
	end

	local name = Module.NewText(cast, opts.fontSize or 11)
	name:SetJustifyH("LEFT")
	cast.Text = name

	local time = Module.NewText(cast, opts.fontSize or 11)
	time:SetPoint("RIGHT", cast, "RIGHT", -4, 0)
	time:SetJustifyH("RIGHT")
	cast.Time = time

	ConfigureBar(cast)
	self.Castbar = cast
	return cast
end

-- size names the pair of settings.
local function DetachedSize(size)
	local db = C.Unitframe.Castbar
	return db[size .. "Width"], db[size .. "Height"]
end

local function SizeDetached(cast)
	local width, height = DetachedSize(cast.__size)
	local total = C.Unitframe.Castbar.ShowIcon and (width + height + Module.GAP) or width
	cast.Holder:SetSize(total, height)
	-- oUF sizes the latency zone as a cast starts, so a running one is scaled
	-- along.
	local safe, before = cast.SafeZone, cast:GetWidth()
	if safe and before and before > 0 and before ~= width then
		safe:SetWidth(safe:GetWidth() * width / before)
	end
	cast:SetWidth(width)
	local mover = cast.Holder.KKUI_Mover
	if mover then
		mover:SetSize(total, height)
	end
	return total, height
end

function Module.ConfigureCastbar(self)
	local cast = self.Castbar
	if not cast or not cast.__opts then
		return
	end
	if cast.__size then
		local _, height = DetachedSize(cast.__size)
		cast.__opts.height = height
		SizeDetached(cast)
	end
	-- An icon made in the middle of a cast has no art yet, so the cast is read
	-- again. A held or sample bar has no cast to read and would be taken down.
	local newIcon = ConfigureBar(cast)
	if not cast:IsVisible() or cast.__failed or cast.__kkuiFake then
		return
	end
	if newIcon then
		cast:ForceUpdate()
	end
	-- The tick lines stand where the old width had them.
	if cast.__ticks then
		Module.ChannelTicks.Update(cast, self.unit, false)
	end
end

-- Both bars sit centered between the player and target frames, the target's
-- level with the target's health bar and the player's PLAYER_DROP under it. 320
-- is the frame bottom both frames default to in Core.lua.
local FRAME_BOTTOM = 320
local PLAYER_DROP = 18
function Module.CastColumn()
	local db = C.Unitframe.Castbar
	local power = Module.PowerHeight(Module.Config("Target"))
	local top = FRAME_BOTTOM + (power > 0 and (power + Module.GAP) or 0)
	return top - PLAYER_DROP - db.PlayerHeight, top
end

-- The bar and its icon live in a holder on UIParent, which the mover grabs, so
-- the bar keeps its own alpha and visibility. size is "Player", "Target" or
-- "Focus", the settings it takes its size from.
function Build.DetachedCastbar(self, key, label, size, point, iconSide)
	if not C.Unitframe.Castbar.Enable then
		return
	end

	local holder = CreateFrame("Frame", nil, UIParent)
	local own = self.unit == "player"
	local _, height = DetachedSize(size)
	local cast = CreateBar(self, holder, {
		height = height,
		iconSide = iconSide,
		latency = own,
		ticks = own,
		pushback = own,
		shield = true,
	})
	local side = iconSide == "right" and "LEFT" or "RIGHT"
	cast:SetPoint(side, holder, side, 0, 0)
	cast.Holder = holder
	cast.__size = size
	local totalWidth
	totalWidth, height = SizeDetached(cast)

	-- A target dropped mid cast sends no stop event, and oUF's UpdateAllElements
	-- returns early once the unit is gone, so a bar on UIParent would tick forever
	-- (#146). Hiding it stops its OnUpdate until the next cast.
	self:HookScript("OnHide", function()
		cast:Hide()
	end)

	K.CreateMover(holder, key, L[label], point, totalWidth, height)
	return cast
end

-- The strips are the text and the gradient behind it.
local function SetLabelsShown(self, shown)
	local alpha = shown and 1 or 0
	for _, label in ipairs({ self.Name or false, self.LevelText or false }) do
		if label then
			label:SetAlpha(alpha)
			local shade = label.Shade
			if shade then
				shade.Left:SetAlpha(alpha)
				shade.Right:SetAlpha(alpha)
			end
		end
	end
end

-- A castbar on the name row, as wide as the frame with its portrait. The spell
-- icon has a slot of its own on the portrait side, left by default.
function Build.TopCastbar(self, height, side)
	if not C.Unitframe.Castbar.Enable or not self.Health then
		return
	end
	height = height or 16
	local rightSide = side == "right"

	-- The icon is part of the bar's shape here, whatever Show Cast Icon says.
	local cast = CreateBar(self, self, {
		height = height,
		iconSide = side,
		iconAlways = true,
		fontSize = 11,
		timerGap = -4,
	})
	local outer = self.PortraitHolder or self
	-- On the name row. Above the strips it stood so close to the next frame that
	-- it read as that frame's cast.
	local y = Module.GAP
	if rightSide then
		cast:SetPoint("BOTTOMLEFT", self, "TOPLEFT", 0, y)
		cast:SetPoint("BOTTOMRIGHT", outer, "TOPRIGHT", -(height + Module.GAP), y)
	else
		cast:SetPoint("BOTTOMLEFT", outer, "TOPLEFT", height + Module.GAP, y)
		cast:SetPoint("BOTTOMRIGHT", self, "TOPRIGHT", 0, y)
	end
	-- The bar covers the name and level strips, whose ends would peek out around
	-- it.
	cast:HookScript("OnShow", function()
		SetLabelsShown(self, false)
	end)
	cast:HookScript("OnHide", function()
		SetLabelsShown(self, true)
	end)
	return cast
end
