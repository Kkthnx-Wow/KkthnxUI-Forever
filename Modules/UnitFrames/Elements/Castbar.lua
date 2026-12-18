--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Castbar.lua
	Purpose:
		Castbars. The player, target, and focus bars are detached and get their
		own mover, the way the original KkthnxUI placed them. Boss and group bars
		stay attached under their unit.

		Midnight notes: cast progress is driven by the client through
		SetTimerDuration and a DurationObject, so nothing here does start/end
		arithmetic. "Can I interrupt this" arrives as a possibly secret boolean.
		A secret one goes to the bar texture through SetVertexColorFromBoolean
		(see Recolor), and only a plain one is tested with an if.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local CreateFrame = CreateFrame
local CreateColor = CreateColor
local UnitCastingInfo = _G.UnitCastingInfo
local UnitChannelInfo = UnitChannelInfo
local IsSecret = K.IsSecret
local GetNetStats = GetNetStats

-- Blizzard's cast colour language from Core/Palette.lua, gold for a cast, green
-- for a channel, silver grey for one you cannot interrupt (paired with the
-- padlock), and red when a cast is interrupted or fails.
local CAST_COLOR = K.CastColors.cast
local CHANNEL_COLOR = K.CastColors.channel
local NOINTERRUPT_COLOR = K.CastColors.noInterrupt
local FAIL_COLOR = K.CastColors.fail
-- ColorMixin objects for the secret-safe boolean colouring below.
local CAST_CLR = CreateColor(CAST_COLOR[1], CAST_COLOR[2], CAST_COLOR[3])
local CHANNEL_CLR = CreateColor(CHANNEL_COLOR[1], CHANNEL_COLOR[2], CHANNEL_COLOR[3])
local NOINTERRUPT_CLR = CreateColor(NOINTERRUPT_COLOR[1], NOINTERRUPT_COLOR[2], NOINTERRUPT_COLOR[3])
local IsChanneling = K.IsChanneling

-- ---------------------------------------------------------------------------
-- Callbacks
-- ---------------------------------------------------------------------------

-- Colour the whole bar by interruptibility. notInterruptible arrives as a
-- PostCastStart argument (the current oUF keeps it in element state, not on the
-- element), and it is a Midnight secret boolean, so we drive the colour through
-- SetVertexColorFromBoolean which handles the secret natively instead of an if.
local function Recolor(self, notInterruptible)
	local tex = self:GetStatusBarTexture()
	local base = self.__channel and CHANNEL_CLR or CAST_CLR
	-- Secret boolean (enemy casts) -> the secret-safe setter. A plain boolean or nil
	-- -> a normal branch, since the setter rejects non-secret values.
	if IsSecret(notInterruptible) then
		if tex and tex.SetVertexColorFromBoolean then
			tex:SetVertexColorFromBoolean(notInterruptible, NOINTERRUPT_CLR, base)
		end
	elseif notInterruptible then
		self:SetStatusBarColor(NOINTERRUPT_CLR:GetRGB())
	else
		self:SetStatusBarColor(base:GetRGB())
	end
end

-- Pushback, taken from how far the end of the cast has moved since it started.
-- A hit pushes a cast's end later and pulls a channel's end earlier. The client
-- also hands out a delay value, but Blizzard's own castbar never reads it, so
-- whether it counts one hit or all of them is unknown. The end time is not in
-- doubt. Only the player's own cast is readable, every other unit's is secret.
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

-- oUF sizes the latency zone as latency over the cast's length and caps it at the
-- bar, but a cast whose start and end read the same (seen on the Lesser Arcane
-- Amalgamation item cast) makes that 0 / 0, a NaN that slips past the cap. The
-- zone then covered the whole bar and ran out past the icon. Runs after oUF has
-- sized it, so anything that is not a real width inside the bar is put right.
-- Under 1ms of latency (a local realm reads 0) there is nothing to show. oUF
-- sets a width of 0 then, which a texture does not treat as empty, so the zone
-- drew anyway.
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
	-- Clear the interrupted state a previous cast may have left behind, and switch the
	-- duration binding back on since an interrupt turns it off to stop the old cast
	-- counting down.
	self.__failed = nil
	self.__channel = IsChanneling(unit)
	if self.Time and self.Time.binding then
		self.Time.binding:SetEnabled(true)
	end
	Recolor(self, notInterruptible)
	if self.__ticks then
		Module.ChannelTicks.Update(self, unit, true)
	end
	if self.Pushback then
		UpdatePushback(self, unit, true)
	end
end

-- Pushback moves the cast's end, so the ticks are placed again and the pushback
-- readout is updated.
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

-- The cast flipped between interruptible and not while running. Only the colour
-- changes. It must not clear the failed state, or an interrupted bar still on screen
-- for its hold time would start counting again.
local function OnCastInterruptible(self, _, _, notInterruptible)
	if self.__failed then
		return
	end
	Recolor(self, notInterruptible)
end

local function OnCastFail(self)
	OnCastStop(self)
	self:SetStatusBarColor(FAIL_COLOR[1], FAIL_COLOR[2], FAIL_COLOR[3])
	-- Freeze the timer for the failed hold. oUF keeps the bar up for timeToHold and
	-- re-runs the time text during it, so a flag blocks those updates and the number
	-- stops instead of ticking on.
	self.__failed = true
	if self.Time then
		-- The timer text is not written by us. oUF hands the font string to a client
		-- side duration binding, which keeps counting the original cast down even
		-- after it was interrupted, straight over anything we set. Switching the
		-- binding off is what actually stops it, and it is oUF's own mechanism, the
		-- same call it makes when the element is disabled.
		if self.Time.binding then
			self.Time.binding:SetEnabled(false)
		end
		self.Time:SetText("")
	end
	-- Fill the bar so a stopped cast reads as stopped rather than frozen part way
	-- through, the same way the other UIs show an interrupt.
	self:SetMinMaxValues(0, 1)
	self:SetValue(1)
end

-- ---------------------------------------------------------------------------
-- Construction
-- ---------------------------------------------------------------------------

-- Parented to the bar rather than the holder so oUF hiding the bar takes the
-- icon with it. Sticking out past the bar's edge is fine, children are not
-- clipped to their parent.
local function AddIcon(cast, size, side)
	local holder = CreateFrame("Frame", nil, cast)
	holder:SetSize(size, size)
	if side == "right" then
		holder:SetPoint("LEFT", cast, "RIGHT", Module.GAP, 0)
	else
		holder:SetPoint("RIGHT", cast, "LEFT", -Module.GAP, 0)
	end
	K.CreateBackground(holder, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.CreateBorder(holder)

	local icon = holder:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	cast.Icon = icon
	cast.IconHolder = holder
	return holder
end

-- opts:
--   width, height   bar size
--   iconSide        "left" (default) or "right"
--   latency         show the latency safe zone (player only)
--   ticks           show channel tick marks (player only)
--   pushback        show how much a hit pushed the cast back (player only)
--   parent          frame the bar lives on, defaults to the unit frame
local function CreateBar(self, opts)
	local db = C.Unitframe.Castbar
	local parent = opts.parent or self

	local cast = CreateFrame("StatusBar", nil, parent)
	cast:SetStatusBarTexture(Module.Texture())
	cast:SetStatusBarColor(CAST_COLOR[1], CAST_COLOR[2], CAST_COLOR[3])
	cast:SetHeight(opts.height)
	-- Same blue gradient backdrop as the health and power bars so the empty part of
	-- the castbar matches the rest of the frame instead of reading flat black.
	K.CreateGradientBackground(cast, 0.9)
	K.CreateBorder(cast)

	cast.timeToHold = db.TimeToHold
	cast.PostCastStart = OnCastStart
	-- Same colouring when a cast flips interruptible mid-cast (a kick immunity
	-- dropping, say).
	cast.PostCastInterruptible = OnCastInterruptible
	cast.PostCastFail = OnCastFail
	cast.PostCastInterrupted = OnCastFail

	-- A padlock over the bar while the cast cannot be interrupted (with the grey
	-- bar colour from OnCastStart). oUF drives its alpha from notInterruptible, so
	-- it only shows on non-interruptible casts. Replaces the stock shield art.
	local shield = cast:CreateTexture(nil, "OVERLAY")
	shield:SetAtlas("UI-CharacterCreate-PadLock", false)
	local lock = opts.height * 1.1
	shield:SetSize(lock * (63 / 76), lock) -- keep the atlas aspect ratio
	shield:SetPoint("CENTER", cast, "CENTER", 0, 0)
	shield:SetAlpha(0)
	cast.Shield = shield

	if db.ShowSpark then
		local spark = cast:CreateTexture(nil, "OVERLAY")
		spark:SetTexture(C.Media.Textures.Spark)
		spark:SetBlendMode("ADD")
		-- A touch taller than the bar. Drawn at the texture's own width so the core
		-- stays a crisp 2px line inside its halo.
		spark:SetSize(16, opts.height + 4)
		spark:SetPoint("CENTER", cast:GetStatusBarTexture(), "RIGHT", 0, 0)
		cast.Spark = spark
	end

	local name = Module.NewText(cast, opts.height >= 24 and 12 or 11)
	name:SetPoint("LEFT", cast, "LEFT", 4, 0)
	name:SetJustifyH("LEFT")
	cast.Text = name

	-- The right edge the spell name stops at, the timer when there is one.
	local nameEnd, nameGap = cast, -4
	if db.ShowTimer then
		local time = Module.NewText(cast, opts.height >= 24 and 12 or 11)
		time:SetPoint("RIGHT", cast, "RIGHT", -4, 0)
		time:SetJustifyH("RIGHT")
		cast.Time = time
		nameEnd, nameGap = time, -6
	end

	if opts.pushback and db.ShowPushback then
		-- Red seconds just left of the timer. Not named Delay, which oUF would
		-- write from its own delay sum on every frame.
		local push = Module.NewText(cast, opts.height >= 24 and 11 or 10)
		local red = K.Colors.negative
		push:SetTextColor(red[1], red[2], red[3])
		push:SetJustifyH("RIGHT")
		if nameEnd == cast then
			push:SetPoint("RIGHT", cast, "RIGHT", -4, 0)
		else
			push:SetPoint("RIGHT", nameEnd, "LEFT", -2, 0)
		end
		cast.Pushback = push
		-- Empty most of the time, so the name keeps the same gap it had.
		nameEnd, nameGap = push, (nameEnd == cast) and 0 or (nameGap + 2)
	end

	-- Keep the spell name from running under the timer.
	if nameEnd == cast then
		name:SetPoint("RIGHT", cast, "RIGHT", nameGap, 0)
	else
		name:SetPoint("RIGHT", nameEnd, "LEFT", nameGap, 0)
	end

	if db.ShowIcon then
		AddIcon(cast, opts.height, opts.iconSide)
	end

	if opts.latency and db.ShowLatency then
		-- Drawn with the bar's own texture so it reads as part of the bar, not a
		-- flat block, and kept under the overlay layer so the timer stays readable.
		local safe = cast:CreateTexture(nil, "ARTWORK", nil, 2)
		K.SetTextureAsset(safe, Module.Texture())
		local red = K.Colors.negative
		safe:SetVertexColor(red[1], red[2], red[3], 0.75)
		cast.SafeZone = safe
	end

	if opts.ticks and db.ShowTicks then
		Module.ChannelTicks.Attach(cast)
	end
	if cast.__ticks or cast.Pushback then
		cast.PostCastUpdate = OnCastUpdate
		cast.PostCastStop = OnCastStop
	end

	self.Castbar = cast
	return cast
end

-- The player and target bars sit centred between the player and target frames.
-- The target bar is level with the target's health bar and the player bar sits
-- PLAYER_DROP under it. Their default widths fill the gap between the frames,
-- icon included, 6 short of each. 320 is the frame bottom the player and target
-- movers default to in Core.lua.
local FRAME_BOTTOM = 320
local PLAYER_DROP = 18
function Module.CastColumn()
	local db = C.Unitframe.Castbar
	local power = Module.PowerHeight(C.Unitframe.Target)
	local top = FRAME_BOTTOM + (power > 0 and (power + Module.GAP) or 0)
	-- Player bar bottom, target bar bottom.
	return top - PLAYER_DROP - db.PlayerHeight, top
end

-- A free floating castbar. The bar and its icon live inside a holder parented to
-- UIParent, which is what the mover grabs. Detaching from the unit frame also
-- means the bar keeps its own alpha and visibility.

function Build.DetachedCastbar(self, key, label, width, height, point, iconSide)
	local db = C.Unitframe.Castbar
	if not db.Enable then
		return
	end

	local holder = CreateFrame("Frame", nil, UIParent)
	local totalWidth = db.ShowIcon and (width + height + Module.GAP) or width
	holder:SetSize(totalWidth, height)

	local cast = CreateBar(self, {
		height = height,
		iconSide = iconSide or "left",
		latency = self.unit == "player",
		ticks = self.unit == "player",
		pushback = self.unit == "player",
		parent = holder,
	})
	cast:SetWidth(width)
	if (iconSide or "left") == "left" and db.ShowIcon then
		cast:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
	else
		cast:SetPoint("LEFT", holder, "LEFT", 0, 0)
	end

	cast.Holder = holder

	-- Drop a target mid cast and no stop event ever arrives, because the unit is
	-- simply gone rather than finishing or being interrupted. oUF cannot help there
	-- either. UpdateAllElements returns early once the unit stops existing. So its
	-- OnUpdate just keeps running with the cast still flagged as in progress, and a
	-- detached bar sits on UIParent where nothing hides it, ticking forever (#146).
	--
	-- Hiding the bar stops that OnUpdate dead, and the next cast start shows it
	-- again. Only the bar is touched, never the holder, the holder is an empty
	-- positioning box for the mover, and everything with art hangs off the bar.
	self:HookScript("OnHide", function()
		cast:Hide()
	end)

	K.CreateMover(holder, key, L[label], point, totalWidth, height)
	return cast
end

-- An attached castbar, pushed onto the frame's downward stack.
function Build.Castbar(self, height, iconSide)
	local db = C.Unitframe.Castbar
	if not db.Enable then
		return
	end

	local cast = CreateBar(self, {
		height = height,
		iconSide = iconSide or "left",
	})
	Module.StackDown(self, cast, height)
	return cast
end

-- Fade the name and level strips, text and gradient both, in or out.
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

-- A castbar on the name row, spanning the full width (portrait included) so a
-- compact frame keeps its own bar without a hanging icon. Its own background
-- and border, a square spell icon in its own slot beside the bar, name and timer.
-- side is the portrait side ("right" puts the icon slot on the right, matching a
-- right-hand portrait), defaulting to a left-hand slot.
function Build.TopCastbar(self, height, side)
	local db = C.Unitframe.Castbar
	if not db.Enable then
		return
	end
	local health = self.Health
	if not health then
		return
	end
	height = height or 16
	local rightSide = side == "right"

	local cast = CreateFrame("StatusBar", nil, self)
	cast:SetStatusBarTexture(Module.Texture())
	cast:SetStatusBarColor(CAST_COLOR[1], CAST_COLOR[2], CAST_COLOR[3])
	cast:SetHeight(height)
	-- The bar leaves a square-plus-gap for the icon on the portrait side and spans to
	-- the other edge of the frame, a small gap above the top.
	local outer = self.PortraitHolder or self
	-- On the name row, the gap rule clear of the health bar. Lifted above the
	-- strips it stood so close to the frame above that it read as that frame's
	-- cast. The strips it covers fade out while it runs, see below.
	local y = Module.GAP
	if rightSide then
		cast:SetPoint("BOTTOMLEFT", self, "TOPLEFT", 0, y)
		cast:SetPoint("BOTTOMRIGHT", outer, "TOPRIGHT", -(height + Module.GAP), y)
	else
		cast:SetPoint("BOTTOMLEFT", outer, "TOPLEFT", height + Module.GAP, y)
		cast:SetPoint("BOTTOMRIGHT", self, "TOPRIGHT", 0, y)
	end
	K.CreateGradientBackground(cast, 0.9)
	K.CreateBorder(cast)
	-- The name and level strips sit under the bar, so they fade out while it
	-- shows, or their ends and the name peek out around it.
	cast:HookScript("OnShow", function()
		SetLabelsShown(self, false)
	end)
	cast:HookScript("OnHide", function()
		SetLabelsShown(self, true)
	end)

	-- Same hold and red interrupt as the other bars. Without a hold oUF hid the
	-- bar the frame after a kick, so the fail colour was never seen.
	cast.timeToHold = db.TimeToHold
	cast.PostCastStart = OnCastStart
	cast.PostCastInterruptible = OnCastInterruptible
	cast.PostCastFail = OnCastFail
	cast.PostCastInterrupted = OnCastFail

	-- Square spell icon in its own slot beside the bar. Parented to the bar so it
	-- hides with it when no cast is running.
	local holder = CreateFrame("Frame", nil, cast)
	holder:SetSize(height, height)
	if rightSide then
		holder:SetPoint("LEFT", cast, "RIGHT", Module.GAP, 0)
	else
		holder:SetPoint("RIGHT", cast, "LEFT", -Module.GAP, 0)
	end
	K.CreateGradientBackground(holder, 0.9)
	K.CreateBorder(holder)
	local icon = holder:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	cast.Icon = icon
	cast.IconHolder = holder

	if db.ShowSpark then
		local spark = cast:CreateTexture(nil, "OVERLAY")
		spark:SetTexture(C.Media.Textures.Spark)
		spark:SetBlendMode("ADD")
		spark:SetSize(16, height)
		spark:SetPoint("CENTER", cast:GetStatusBarTexture(), "RIGHT", 0, 0)
		cast.Spark = spark
	end

	local name = Module.NewText(cast, 11)
	name:SetPoint("LEFT", cast, "LEFT", 4, 0)
	name:SetJustifyH("LEFT")
	cast.Text = name

	if db.ShowTimer then
		local time = Module.NewText(cast, 11)
		time:SetPoint("RIGHT", cast, "RIGHT", -4, 0)
		time:SetJustifyH("RIGHT")
		cast.Time = time
		name:SetPoint("RIGHT", time, "LEFT", -4, 0)
	else
		name:SetPoint("RIGHT", cast, "RIGHT", -4, 0)
	end

	self.Castbar = cast
	return cast
end
