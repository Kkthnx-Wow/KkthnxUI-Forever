--[[-----------------------------------------------------------------------------
	LibGlowKit-1.0

	Draws an attention glow around any frame. Every style is built from the
	client's own animation groups, so once a glow is showing no Lua runs for it
	at all. The client moves the pieces. A screen full of glowing buttons costs
	the same script time as none.

	Styles
	  Pixel    dashes that run around the frame's edge.
	  Sparkle  four rings of soft sparks at different sizes and speeds.
	  Proc     the client's own spell alert flipbook, a burst then a loop.

	How the edge runner works without OnUpdate:
	  Unroll the frame's edge into one line, the perimeter. Dashes sit along it
	  at an even spacing and all move at one speed. Each of the four sides is a
	  strip that clips its children and holds a conveyor of dashes laid out at
	  the same perimeter positions, shifted by where that side starts. Every
	  conveyor slides forward by one spacing and loops. The loop jump lands each
	  dash where the one ahead of it was, so the motion never shows a seam, and a
	  dash running off one side is already coming in on the next.

	API
	  Kit.Show(frame, style, opts) -> glow
	      Shows or updates a glow on frame. opts is optional:
	        key        name for this glow, default the style. One frame can
	                   carry several glows under different keys.
	        color      { r, g, b, a }. Pixel and Sparkle default to a warm gold.
	                   Proc keeps its own art unless a color is given.
	        offset     pixels the glow sits outside the frame edge, default 0.
	        level      frame levels above frame, default 3.
	        lines      Pixel dash count, default 8.
	        thickness  Pixel dash thickness, default 2.
	        length     Pixel dash length, default half the spacing.
	        period     seconds for one trip around, default 4 (Pixel) or 8
	                   (Sparkle, the slowest ring).
	        scale      Sparkle size, default 1. Proc size against the frame,
	                   default 1.4.
	      Showing a glow that is already up only takes the new options, it does
	      not restart the animation.
	  Kit.Hide(frame, key)    hides the glow under key (default: every glow on
	                          frame) and returns it to the pool.
	  Kit.IsShown(frame, key) -> true when that glow is up.
	  Kit.STYLES              { Pixel = true, Sparkle = true, Proc = true }

	Glows are pooled per style and reused, so the frames ever made are the most
	that were up at once.
-----------------------------------------------------------------------------]]

local MAJOR, MINOR = "LibGlowKit-1.0", 2

local Kit = LibStub:NewLibrary(MAJOR, MINOR)
if not Kit then
	return
end

local ceil = math.ceil
local floor = math.floor
local max = math.max
local ipairs = ipairs
local next = next
local pairs = pairs
local tremove = table.remove

local CreateFrame = CreateFrame

local WHITE = "Interface\\Buttons\\WHITE8X8"
local SHINE = "Interface\\ItemSocketingFrame\\UI-ItemSockets"
local SHINE_COORDS = { 0.3984375, 0.4453125, 0.40234375, 0.44921875 }
local PROC_START = "UI-HUD-ActionBar-Proc-Start-Flipbook"
local PROC_LOOP = "UI-HUD-ActionBar-Proc-Loop-Flipbook"
local GOLD = { 0.95, 0.82, 0.35, 1 }

Kit.STYLES = { Pixel = true, Sparkle = true, Proc = true }

-- frame -> { [key] = glow }. Weak keys, so a frame that is thrown away does
-- not keep its glows reachable through here.
local active = setmetatable({}, { __mode = "k" })
-- style -> list of hidden glows ready for reuse.
local pool = { Pixel = {}, Sparkle = {}, Proc = {} }

-- A texture moved by an animation lands between pixels. Snapping it to the
-- grid makes a slow dash stutter, so moving pieces opt out.
local function Unsnap(texture)
	if texture.SetSnapToPixelGrid then
		texture:SetSnapToPixelGrid(false)
		texture:SetTexelSnappingBias(0)
	end
end

-- ---------------------------------------------------------------------------
-- Edge runner
-- ---------------------------------------------------------------------------

-- The four sides in travel order, clockwise from the top left. ax, ay is the
-- unit step along the side in screen space (y grows upward).
local SIDES = {
	{ point = "TOPLEFT", ax = 1, ay = 0 },
	{ point = "TOPRIGHT", ax = 0, ay = -1 },
	{ point = "BOTTOMRIGHT", ax = -1, ay = 0 },
	{ point = "BOTTOMLEFT", ax = 0, ay = 1 },
}

-- One runner is a ring of dashes on a holder frame. size is the thickness of
-- each side strip, which is also the dash's thickness.
local function NewRunner(holder)
	local runner = { holder = holder, sides = {} }
	for i = 1, 4 do
		local strip = CreateFrame("Frame", nil, holder)
		strip:SetClipsChildren(true)
		local belt = CreateFrame("Frame", nil, strip)
		belt:SetPoint(SIDES[i].point, strip, SIDES[i].point, 0, 0)
		belt:SetSize(1, 1)
		local group = belt:CreateAnimationGroup()
		group:SetLooping("REPEAT")
		local move = group:CreateAnimation("Translation")
		runner.sides[i] = { strip = strip, belt = belt, group = group, move = move, dashes = {} }
	end
	return runner
end

-- Lay the runner out for a holder of width w, height h. Called on show and
-- when the holder changes size, never per frame.
local function LayoutRunner(runner, w, h, count, size, length, period, texture, coords, blend, color)
	local perimeter = 2 * (w + h)
	if perimeter <= 0 or count < 1 then
		return
	end
	local spacing = perimeter / count
	length = length or spacing * 0.5
	local step = period / count
	local holder = runner.holder
	local starts = { 0, w, w + h, 2 * w + h }
	local lengths = { w, h, w, h }

	for i, side in ipairs(runner.sides) do
		local def, strip = SIDES[i], side.strip
		strip:ClearAllPoints()
		if def.ay == 0 then
			strip:SetSize(w, size)
		else
			strip:SetSize(size, h)
		end
		strip:SetPoint(def.point, holder, def.point, 0, 0)

		-- Dashes on this side's belt at perimeter positions k * spacing, made
		-- local to the side. The first one starts far enough before the side
		-- that, even after the belt slides a whole spacing, a dash is entering.
		local phase = starts[i] % spacing
		local first = -phase - spacing * (1 + ceil(length / spacing))
		local needed = ceil((lengths[i] - first) / spacing) + 1
		for k = 1, max(needed, #side.dashes) do
			local dash = side.dashes[k]
			if k > needed then
				if dash then
					dash:Hide()
				end
			else
				if not dash then
					dash = side.belt:CreateTexture(nil, "OVERLAY")
					Unsnap(dash)
					side.dashes[k] = dash
				end
				dash:SetTexture(texture)
				if coords then
					dash:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
				else
					dash:SetTexCoord(0, 1, 0, 1)
				end
				dash:SetBlendMode(blend)
				dash:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
				local along = first + (k - 1) * spacing
				dash:ClearAllPoints()
				if def.ay == 0 then
					dash:SetSize(length, size)
				else
					dash:SetSize(size, length)
				end
				-- Anchored to the belt's leading corner, measured along the side.
				dash:SetPoint(def.point, side.belt, def.point, def.ax * along, def.ay * along)
				dash:Show()
			end
		end

		side.move:SetOffset(def.ax * spacing, def.ay * spacing)
		side.move:SetDuration(step)
		if side.group:IsPlaying() then
			side.group:Stop()
		end
		side.group:Play()
	end
end

local function StopRunner(runner)
	for _, side in ipairs(runner.sides) do
		side.group:Stop()
	end
end

-- ---------------------------------------------------------------------------
-- Glow frames
-- ---------------------------------------------------------------------------

local function Place(glow, frame, opts)
	local offset = opts.offset or 0
	glow:SetParent(frame)
	glow:SetFrameLevel(frame:GetFrameLevel() + (opts.level or 3))
	glow:ClearAllPoints()
	if glow.style == "Proc" then
		-- Pinned to the frame so a new size reaches it. SizeProc makes the art larger.
		offset = 0
	end
	glow:SetPoint("TOPLEFT", frame, "TOPLEFT", -offset, offset)
	glow:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", offset, -offset)
end

-- The spell alert's art for a frame of width w, height h. The client draws the
-- loop on a frame 1.4 times a 37px button, about 52px, and the burst at 150px.
-- Kept in that proportion so other button sizes match.
local function SizeProc(glow, w, h)
	local scale = glow.opts.scale or 1.4
	glow.loop:SetSize(w * scale, h * scale)
	glow.burst:SetSize(w * scale * 150 / 52, h * scale * 150 / 52)
end

-- Sparkle rings, slowest and largest first. Size is in pixels at scale 1 and
-- speed is the share of the base period one trip takes.
local SPARKLE_RINGS = {
	{ size = 7, speed = 1 },
	{ size = 6, speed = 0.875 },
	{ size = 5, speed = 0.75 },
	{ size = 4, speed = 0.625 },
}
local SPARKS_PER_RING = 4

local function Layout(glow)
	local w, h = glow:GetSize()
	if not w or w <= 0 or h <= 0 then
		return
	end
	local opts = glow.opts
	if glow.style == "Pixel" then
		local color = opts.color or GOLD
		LayoutRunner(glow.runners[1], w, h, opts.lines or 8, opts.thickness or 2, opts.length, opts.period or 4, WHITE, nil, "BLEND", color)
	elseif glow.style == "Sparkle" then
		local color = opts.color or GOLD
		local scale = opts.scale or 1
		local period = opts.period or 8
		for i, ring in ipairs(SPARKLE_RINGS) do
			local size = max(1, floor(ring.size * scale + 0.5))
			LayoutRunner(glow.runners[i], w, h, SPARKS_PER_RING, size, size, period * ring.speed, SHINE, SHINE_COORDS, "ADD", color)
		end
	end
end

local function OnSizeChanged(glow)
	-- Nothing to do while hidden. The next Show lays it out again.
	if glow.opts then
		Layout(glow)
	end
end

local function OnProcSizeChanged(glow, w, h)
	if glow.opts then
		SizeProc(glow, w, h)
	end
end

local function NewPixel()
	local glow = CreateFrame("Frame")
	glow.runners = { NewRunner(glow) }
	glow:SetScript("OnSizeChanged", OnSizeChanged)
	return glow
end

local function NewSparkle()
	local glow = CreateFrame("Frame")
	glow.runners = {}
	for i = 1, #SPARKLE_RINGS do
		glow.runners[i] = NewRunner(glow)
	end
	glow:SetScript("OnSizeChanged", OnSizeChanged)
	return glow
end

local function NewProc()
	local glow = CreateFrame("Frame")
	local burst = glow:CreateTexture(nil, "ARTWORK")
	burst:SetAtlas(PROC_START)
	burst:SetPoint("CENTER")
	burst:SetAlpha(0)
	local loop = glow:CreateTexture(nil, "ARTWORK")
	loop:SetAtlas(PROC_LOOP)
	loop:SetPoint("CENTER")
	loop:SetAlpha(0)
	glow.burst, glow.loop = burst, loop
	glow:SetScript("OnSizeChanged", OnProcSizeChanged)

	-- The same timing as the client's own spell alert: a 0.7s burst on 30
	-- frames, then a 1s loop on 30 frames.
	local intro = glow:CreateAnimationGroup()
	intro:SetToFinalAlpha(true)
	local show = intro:CreateAnimation("Alpha")
	show:SetTarget(burst)
	show:SetFromAlpha(1)
	show:SetToAlpha(1)
	show:SetDuration(0.001)
	show:SetOrder(0)
	local flip = intro:CreateAnimation("FlipBook")
	flip:SetTarget(burst)
	flip:SetFlipBookRows(6)
	flip:SetFlipBookColumns(5)
	flip:SetFlipBookFrames(30)
	flip:SetDuration(0.7)
	flip:SetOrder(1)
	local fade = intro:CreateAnimation("Alpha")
	fade:SetTarget(burst)
	fade:SetFromAlpha(1)
	fade:SetToAlpha(0)
	fade:SetDuration(0.001)
	fade:SetOrder(2)

	local cycle = glow:CreateAnimationGroup()
	cycle:SetLooping("REPEAT")
	local on = cycle:CreateAnimation("Alpha")
	on:SetTarget(loop)
	on:SetFromAlpha(1)
	on:SetToAlpha(1)
	on:SetDuration(0.001)
	on:SetOrder(0)
	local spin = cycle:CreateAnimation("FlipBook")
	spin:SetTarget(loop)
	spin:SetFlipBookRows(6)
	spin:SetFlipBookColumns(5)
	spin:SetFlipBookFrames(30)
	spin:SetDuration(1)
	spin:SetOrder(1)

	intro:SetScript("OnFinished", function()
		cycle:Play()
	end)
	glow.intro, glow.cycle = intro, cycle
	return glow
end

local BUILD = { Pixel = NewPixel, Sparkle = NewSparkle, Proc = NewProc }

local function Paint(glow)
	if glow.style ~= "Proc" then
		return
	end
	local color = glow.opts.color
	for _, texture in ipairs({ glow.burst, glow.loop }) do
		if color then
			texture:SetDesaturated(true)
			texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
		else
			texture:SetDesaturated(false)
			texture:SetVertexColor(1, 1, 1, 1)
		end
	end
end

local function Start(glow)
	if glow.style == "Proc" then
		glow.loop:SetAlpha(0)
		glow.intro:Play()
	else
		Layout(glow)
	end
end

local function Stop(glow)
	if glow.style == "Proc" then
		glow.intro:Stop()
		glow.cycle:Stop()
	else
		for _, runner in ipairs(glow.runners) do
			StopRunner(runner)
		end
	end
end

-- ---------------------------------------------------------------------------
-- API
-- ---------------------------------------------------------------------------

local EMPTY = {}

function Kit.Show(frame, style, opts)
	if not (frame and BUILD[style]) then
		return nil
	end
	opts = opts or EMPTY
	local key = opts.key or style
	local glows = active[frame]
	if not glows then
		glows = {}
		active[frame] = glows
	end

	local glow = glows[key]
	if glow and glow.style ~= style then
		Kit.Hide(frame, key)
		glow = nil
	end
	local fresh = glow == nil
	if fresh then
		glow = tremove(pool[style]) or BUILD[style]()
		glow.style = style
		glows[key] = glow
	end
	glow.opts = opts
	Place(glow, frame, opts)
	if style == "Proc" then
		SizeProc(glow, frame:GetSize())
	end
	glow:Show()
	Paint(glow)
	if fresh then
		Start(glow)
	else
		-- New options on a glow already up. The edge styles lay out again,
		-- the Proc loop just carries on in its new colour.
		if style ~= "Proc" then
			Layout(glow)
		end
	end
	return glow
end

local function Release(glow)
	Stop(glow)
	glow:Hide()
	glow.opts = nil
	glow:ClearAllPoints()
	glow:SetParent(nil)
	local list = pool[glow.style]
	list[#list + 1] = glow
end

function Kit.Hide(frame, key)
	local glows = frame and active[frame]
	if not glows then
		return
	end
	if key then
		local glow = glows[key]
		if glow then
			glows[key] = nil
			Release(glow)
		end
	else
		for name, glow in pairs(glows) do
			glows[name] = nil
			Release(glow)
		end
	end
	if not next(glows) then
		active[frame] = nil
	end
end

function Kit.IsShown(frame, key)
	local glows = frame and active[frame]
	if not glows then
		return false
	end
	if key then
		return glows[key] ~= nil
	end
	return next(glows) ~= nil
end
