--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/CombatText/Engine.lua
	Purpose:
		The scroll areas: the pool of text lines, the single update loop and the
		three motion styles.

		Each area (Incoming, Outgoing, Alerts) is a box the player can place with
		Move UI. A line of text is a pooled holder frame with a font string and an
		optional icon. An area keeps twelve at full life, and a thirteenth pushes the
		oldest out with a short fade. One driver frame runs the only OnUpdate and
		hides itself as soon as every area is empty.

		Styles:
			Arc       rises and curves out to the side, away from the character
			Straight  rises in its column
			Static    stacks in lanes, newest at the bottom, fades in place

		A crit is drawn larger, lives a little longer and lands with a short
		punch: it starts oversized and settles to its size. A line that arrives
		before the previous one has risen clear takes the next sideways slot, so
		a burst or a fast weapon sits side by side instead of on one spot.

		The amount and the icon in a message may be secret values. The engine
		never looks at them: it only hands them to SetFormattedText and SetTexture.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("CombatText")

local CreateFrame = CreateFrame
local GetTime = GetTime
local UIParent = UIParent
local floor = math.floor
local max = math.max
local min = math.min
local IsSecret = K.IsSecret
local tremove = table.remove

local MAX_PER_AREA = 12
-- A line pushed out by the cap fades over this long instead of vanishing. The
-- fading ones still count toward a hard ceiling, so a long burst cannot grow
-- the pool without bound.
local EVICT_FADE = 0.2
local HARD_CAP = MAX_PER_AREA + 4
local LIFE = 2.0
local CRIT_LIFE = 2.5
local POW_TIME = 0.15
local POW_SCALE = 1.6

-- Alpha falls to zero over the last third of a line's life, and rises over the
-- first few hundredths of a second so a line does not blink into place.
local FADE_FROM = 2 / 3
local FADE_IN = 0.06

-- Motion, in pixels from the bottom centre of the area box (120 x 200).
local AREA_WIDTH = 120
local AREA_HEIGHT = 200
local START_Y = 24
local RISE = 150
local ARC_WIDTH = 60

-- A line spawned while the area's newest line has risen less than this many
-- of its font sizes counts as a burst: it takes the next slot, middle, right,
-- left, then the same three a line lower. Rising alone would leave hits 0.1 s
-- apart only about ten pixels apart, which reads as one smeared line.
-- Lines close up by a third as they slow down, hence more than one line.
local CLEAR_LINES = 1.6
local SLOTS = { 0, 1, -1 }
-- The step between slots in font sizes: room for a five character number, and
-- for the icon beside it.
local SLOT_WIDTH = 2.6
local SLOT_WIDTH_ICON = 3.8

-- Static lanes: line spacing as a share of the font size, and how fast a pushed
-- line slides to its new lane (per second, exponential approach).
local LANE_SPACING = 1.2
local SLIDE_RATE = 18

local STYLES = { ARC = true, STRAIGHT = true, STATIC = true }
local FALLBACK_STYLE = "STRAIGHT"

-- Space between a line's icon and its text.
local ICON_GAP = 4

-- key, option holding its style, mover default x and y, sideways direction for
-- the arc (0 alternates, for the alerts above the character)
local AREA_DEFS = {
	{ key = "Incoming", option = "IncomingStyle", label = "Incoming Combat Text", x = -260, y = 0, dir = -1 },
	{ key = "Outgoing", option = "OutgoingStyle", label = "Outgoing Combat Text", x = 260, y = 0, dir = 1 },
	{ key = "Alerts", option = "AlertStyle", label = "Combat Text Alerts", x = 0, y = 180, dir = 0 },
}

-- Same list as Module.Areas, in a fixed order for the update loop.
local areaList = {}

-- ---------------------------------------------------------------------------
-- Holders
-- ---------------------------------------------------------------------------

local function FontSizeFor(crit)
	local db = C.CombatText
	local size = db.FontSize or 18
	if crit then
		size = size * (db.CritScale or 1.5)
	end
	return floor(size + 0.5)
end

Module.FontSizeFor = FontSizeFor

local function WantsIcon(msg)
	return C.CombatText.Icons and (IsSecret(msg.icon) or msg.icon ~= nil) and true or false
end

-- How far a line has risen after t seconds: a little quicker at first, easing
-- near the top but never stopping. It runs on time alone, so lines spawned one after
-- another keep their spacing and a hit never catches up with the longer lived
-- crit above it.
local function Risen(t)
	local p = t / LIFE
	return RISE * p * (1.2 - 0.2 * p)
end

-- Icon and text are centred together: with the icon shown, the text moves
-- right by half the icon and its gap.
local function PlaceText(holder)
	local text = holder.text
	local shift = holder.icon:IsShown() and (holder.size + ICON_GAP) / 2 or 0
	text:ClearAllPoints()
	text:SetPoint("CENTER", holder.content, "CENTER", shift, 0)
end

local function SetIconShown(holder, shown)
	holder.icon:SetShown(shown)
	PlaceText(holder)
end

local function SetHolderFont(holder, size)
	K.SetFont(holder.text, size, K.FontOutlineStyle())
	holder.icon:SetSize(size, size)
	holder.size = size
	PlaceText(holder)
end

local function StyleFor(option)
	local style = C.CombatText[option]
	if STYLES[style] then
		return style
	end
	return FALLBACK_STYLE
end

-- The holder is placed; its content frame is the one that scales. Content is
-- centred on the holder, so the crit punch grows from the middle of the line
-- and never moves the anchor.
local function NewHolder(area)
	local holder = CreateFrame("Frame", nil, area.frame)
	holder:SetSize(1, 1)
	holder:Hide()

	local content = CreateFrame("Frame", nil, holder)
	content:SetSize(1, 1)
	content:SetPoint("CENTER", holder, "CENTER", 0, 0)
	holder.content = content

	local text = content:CreateFontString(nil, "OVERLAY")
	text:SetPoint("CENTER", content, "CENTER", 0, 0)
	holder.text = text

	local icon = content:CreateTexture(nil, "OVERLAY")
	icon:SetPoint("RIGHT", text, "LEFT", -ICON_GAP, 0)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:Hide()
	holder.icon = icon

	return holder
end

local function Recycle(area, holder)
	holder:Hide()
	holder.msg = nil
	holder.cut = nil
	if area.newest == holder then
		area.newest = nil
	end
	holder.y = nil
	holder.ty = nil
	area.pool[#area.pool + 1] = holder
end

local function SetPosition(area, holder, x, y)
	holder:ClearAllPoints()
	holder:SetPoint("CENTER", area.frame, "BOTTOM", x, y)
end

-- Static lanes, from the newest line at the bottom upward. Spacing uses both
-- neighbours' sizes so a crit gets the room it needs. A line without a lane yet
-- (just spawned) snaps there; the others slide in the update loop.
local function Relayout(area)
	local active = area.active
	local y = START_Y
	local below
	for i = #active, 1, -1 do
		local holder = active[i]
		if below then
			y = y + (below + holder.size) * 0.5 * LANE_SPACING
		end
		below = holder.size
		holder.ty = y
		if not holder.y then
			holder.y = y
			SetPosition(area, holder, 0, y)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Update
-- ---------------------------------------------------------------------------

local function UpdateHolder(area, holder, t, elapsed)
	local p = t / holder.life

	local alpha = 1
	if t < FADE_IN then
		alpha = t / FADE_IN
	elseif p > FADE_FROM then
		alpha = (1 - p) / (1 - FADE_FROM)
	end
	local cut = holder.cut
	if cut then
		local left = 1 - (t - cut) / EVICT_FADE
		alpha = alpha * (left > 0 and left or 0)
	end
	holder:SetAlpha(alpha)

	if holder.powing then
		if t >= POW_TIME then
			holder.powing = false
			holder.content:SetScale(1)
		else
			local q = 1 - t / POW_TIME
			holder.content:SetScale(1 + (POW_SCALE - 1) * q * q)
		end
	end

	local style = area.style
	if style == "STATIC" then
		local y, ty = holder.y, holder.ty
		if y and ty and y ~= ty then
			local step = (ty - y) * min(1, elapsed * SLIDE_RATE)
			y = y + step
			if (ty - y) * (ty - y) < 0.25 then
				y = ty
			end
			holder.y = y
			SetPosition(area, holder, 0, y)
		end
		return
	end

	local y = START_Y + holder.oy + Risen(t)
	local x = holder.ox
	if style == "ARC" then
		local left = 1 - min(1, t / LIFE)
		x = x + holder.dir * ARC_WIDTH * (1 - left * left)
	end
	SetPosition(area, holder, x, y)
end

local function OnUpdate(self, elapsed)
	local now = GetTime()
	local busy = false
	for a = 1, #areaList do
		local area = areaList[a]
		local active = area.active
		local n = #active
		if n > 0 then
			local kept = 0
			for i = 1, n do
				local holder = active[i]
				local t = now - holder.start
				if t >= holder.stop then
					Recycle(area, holder)
				else
					kept = kept + 1
					active[kept] = holder
					UpdateHolder(area, holder, t, elapsed)
				end
			end
			for i = kept + 1, n do
				active[i] = nil
			end
			if kept > 0 then
				busy = true
				if kept < n and area.style == "STATIC" then
					Relayout(area)
				end
			end
		end
	end
	if not busy then
		self:Hide()
	end
end

-- ---------------------------------------------------------------------------
-- Areas
-- ---------------------------------------------------------------------------

function Module:BuildAreas()
	if self.Areas then
		return
	end

	local driver = CreateFrame("Frame")
	driver:Hide()
	driver:SetScript("OnUpdate", OnUpdate)
	self.driver = driver

	local areas = {}
	for i, def in ipairs(AREA_DEFS) do
		local frame = CreateFrame("Frame", "KKUI_CombatText" .. def.key, UIParent)
		frame:SetSize(AREA_WIDTH, AREA_HEIGHT)
		-- Above the options window (HIGH), so Test lines show over it, and below
		-- tooltips and full-screen dialogs.
		frame:SetFrameStrata("DIALOG")
		K.CreateMover(frame, "CombatText_" .. def.key, L[def.label], { "CENTER", UIParent, "CENTER", def.x, def.y }, AREA_WIDTH, AREA_HEIGHT)

		local area = {
			key = def.key,
			option = def.option,
			dir = def.dir,
			frame = frame,
			active = {},
			pool = {},
			style = StyleFor(def.option),
			burst = 0,
			flip = 1,
		}
		areas[def.key] = area
		areaList[i] = area
	end
	self.Areas = areas
end

-- Read each area's style, re-font every line (live and pooled) and show or hide
-- icons. Safe with text on screen.
function Module:RefreshAreas()
	if not self.Areas then
		return
	end
	for _, area in ipairs(areaList) do
		local style = StyleFor(area.option)
		local wasStatic = area.style == "STATIC"
		area.style = style

		for _, holder in ipairs(area.pool) do
			SetHolderFont(holder, FontSizeFor(holder.crit))
		end
		for _, holder in ipairs(area.active) do
			SetHolderFont(holder, FontSizeFor(holder.crit))
			SetIconShown(holder, WantsIcon(holder.msg))
			if style == "STATIC" and not wasStatic then
				holder.y = nil
			end
		end
		if style == "STATIC" then
			Relayout(area)
		end
	end
end

-- Show or hide the areas' movers in Move UI, to match whether the module runs.
function Module:SetMoversEnabled(enabled)
	for _, def in ipairs(AREA_DEFS) do
		K.SetMoverEnabled("CombatText_" .. def.key, enabled)
	end
end

-- Recycle every live line and stop the update loop.
function Module:ClearAreas()
	if not self.Areas then
		return
	end
	for _, area in ipairs(areaList) do
		local active = area.active
		for i = #active, 1, -1 do
			Recycle(area, active[i])
			active[i] = nil
		end
	end
	self.driver:Hide()
end

-- msg = { fmt, value, text, color = {r, g, b}, icon, crit }. With fmt the line
-- is SetFormattedText(fmt, value), otherwise SetText(text).
function Module:Spawn(areaKey, msg)
	local area = self.Areas and self.Areas[areaKey]
	if not area or not msg then
		return
	end

	local active = area.active
	local now = GetTime()
	if #active >= HARD_CAP then
		Recycle(area, tremove(active, 1))
	end
	-- Past the cap, the oldest line still at full life starts a short fade and
	-- the update loop recycles it. Its motion is untouched, so it does not jump.
	local whole, oldest = 0, nil
	for i = 1, #active do
		local h = active[i]
		if not h.cut then
			whole = whole + 1
			oldest = oldest or h
		end
	end
	if whole >= MAX_PER_AREA then
		local t = now - oldest.start
		oldest.cut = t
		if t + EVICT_FADE < oldest.stop then
			oldest.stop = t + EVICT_FADE
		end
	end
	local holder = tremove(area.pool) or NewHolder(area)

	local crit = msg.crit and true or false
	local size = FontSizeFor(crit)
	if holder.size ~= size then
		SetHolderFont(holder, size)
	end

	local text = holder.text
	if msg.fmt then
		text:SetFormattedText(msg.fmt, msg.value)
	else
		text:SetText(msg.text or "")
	end
	local color = msg.color or K.Colors.text
	text:SetTextColor(color[1], color[2], color[3])

	-- The texture is set even with icons off, so turning them on later shows the
	-- right one on lines already moving.
	local icon = holder.icon
	if IsSecret(msg.icon) or msg.icon then
		icon:SetTexture(msg.icon)
	end
	local hasIcon = WantsIcon(msg)
	SetIconShown(holder, hasIcon)

	local newest = area.newest
	local crowded = newest and newest.oy + Risen(now - newest.start) < CLEAR_LINES * newest.size
	local widest = max(size, crowded and newest.size or 0)
	if crowded then
		area.burst = area.burst + 1
	else
		area.burst = 0
	end
	area.newest = holder
	local burst = area.burst
	holder.ox = SLOTS[burst % #SLOTS + 1] * widest * (hasIcon and SLOT_WIDTH_ICON or SLOT_WIDTH)
	holder.oy = -(floor(burst / #SLOTS) % 2) * size * LANE_SPACING

	local dir = area.dir
	if dir == 0 then
		area.flip = -area.flip
		dir = area.flip
	end
	holder.dir = dir

	holder.msg = msg
	holder.crit = crit
	holder.start = now
	holder.life = crit and CRIT_LIFE or LIFE
	holder.stop = holder.life
	holder.cut = nil
	holder.powing = crit
	holder.content:SetScale(crit and POW_SCALE or 1)
	holder:SetAlpha(0)

	active[#active + 1] = holder
	if area.style == "STATIC" then
		Relayout(area)
	else
		UpdateHolder(area, holder, 0, 0)
	end

	holder:Show()
	self.driver:Show()
end
