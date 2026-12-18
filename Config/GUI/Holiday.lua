--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/Holiday.lua
	Purpose:
		December decorations for the options window: a string of lights along
		the top edge that twinkle, a snowman sitting on the window on his snow
		ledge, and snow falling behind the settings. The snow piles up on the
		panels, swirls away from the cursor and blows in gusts, and a click on
		the snowman brings a blizzard. Shown every December, gone from January
		1st. The art comes from Tools/holiday-art.py and, for the
		flakes, Tools/snow-art.py.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local GUI = K.GUI

local CreateColor = CreateColor
local CreateFrame = CreateFrame
local GetCursorPosition = GetCursorPosition
local date = date
local ipairs = ipairs
local math = math
local pairs = pairs

local MEDIA = "Interface\\AddOns\\KkthnxUI\\Media\\Holiday\\"

-- The light strings are 1024 x 64 px strips drawn at their own size: the
-- main wire repeats across the window, and each bulb is drawn on its own
-- from the bulb strips so one that would cover the title or a button can be
-- left out. The wire's middle is row 12; raised 13, it lies on the window's
-- top border and the bulbs hang inside, under it. It stops just inside the
-- corners, its last few units fading out, so no wire pokes past the border.
local STRIP = 1024
local LIGHTS_HEIGHT = 64
local LIGHTS_RAISE = 13
local LIGHTS_INSET = 2
local WIRE_FADE = 6

-- Left and right column of each bulb's piece of the strip (the cut falls
-- where its loop rises back to the wire) and the middle of its glass. From
-- Tools/holiday-art.py.
local BULBS = {
	{ 0, 54, 25 }, { 54, 75, 66 }, { 75, 127, 105 }, { 127, 158, 145 },
	{ 158, 215, 185 }, { 215, 256, 230 }, { 256, 293, 280 }, { 293, 352, 321 },
	{ 352, 382, 361 }, { 382, 413, 400 }, { 413, 449, 440 }, { 449, 515, 485 },
	{ 515, 565, 536 }, { 565, 609, 577 }, { 609, 638, 616 }, { 638, 669, 656 },
	{ 669, 726, 696 }, { 726, 767, 741 }, { 767, 822, 792 }, { 822, 864, 832 },
	{ 864, 893, 872 }, { 893, 925, 911 }, { 925, 960, 951 }, { 960, 1024, 996 },
}
-- A bulb is left out when its glass, this far either side of its middle plus
-- the gap, would meet a frame the lights must keep clear of.
local GLASS_HALF = 8
local CLEAR_GAP = 6

-- The snowman art is 256 x 128 with the figure on the bottom edge. At 210
-- wide its icicles hang the bottom 5 units, so the ledge sits on the edge.
local SNOWMAN_WIDTH = 210
local SNOWMAN_HEIGHT = SNOWMAN_WIDTH * 128 / 256
local SNOWMAN_LEFT = 40
local SNOWMAN_DROP = 5
-- How far the art reaches above the window, for the clamp to screen.
local DECOR_TOP = SNOWMAN_HEIGHT * 102 / 128 - SNOWMAN_DROP

-- Every third bulb shares a speed and the three speeds differ, so the
-- strand twinkles rather than flashing all at once.
local TWINKLE = {
	{ duration = 1.3, delay = 0 },
	{ duration = 1.7, delay = 0.4 },
	{ duration = 2.1, delay = 0.9 },
}
-- Never quite off: a lit bulb fades down to a soft glow, not to the dim glass.
local DIM_ALPHA = 0.3

-- The game menu's snow scene: 384 x 192 of art in the top-left corner of a
-- 512 x 256 file. The underside of its snow ledge is 21.2 px up from the
-- bottom, with icicles below. SCENE_OVERHANG past each side of the menu, the
-- snow ends with the border and the icicles hang over the corners.
local SCENE_WIDTH, SCENE_HEIGHT, SCENE_UNDERSIDE = 384, 192, 21.2
local SCENE_OVERHANG = 5
local SCENE_SINK = 1
-- The menu's title sits 8 under its top edge, tight under the snow; with the
-- scene on (all December) it sits this much lower, still clear of the divider.
local TITLE_DROP = 4

-- Falling snow, three depths of it. The far flakes are small, faint and slow,
-- the near ones are crystals that turn as they fall. share is how much of the
-- snow each depth gets; sizes and speeds (units a second) are picked between
-- the two numbers.
local SNOW_DEPTHS = {
	{ share = 0.5, size = { 3, 5 }, speed = { 14, 22 }, alpha = 0.35, sway = 5, wind = 5, art = { "Snow1" } },
	{ share = 0.32, size = { 6, 8 }, speed = { 24, 34 }, alpha = 0.5, sway = 9, wind = 10, art = { "Snow1" } },
	{ share = 0.18, size = { 12, 17 }, speed = { 36, 48 }, alpha = 0.5, sway = 14, wind = 16, art = { "Snow2", "Snow3" }, spin = 0.5 },
}
-- One flake per this many square units, up to a limit for a very large window.
local SNOW_AREA = 6000
local SNOW_MAX = 150
-- The snow stops at the bottom of the panels, clear of the footer, and melts
-- away over the last stretch.
local SNOW_MELT = 60
-- Seconds for it to come in when the window opens.
local SNOW_FADE = 1
-- Flakes this close to the cursor are pushed away from it, at up to this speed.
local CURSOR_REACH = 70
local CURSOR_PUSH = 150
-- A gust comes after a wait picked between the two numbers, lasts this long and
-- blows the near flakes sideways this many times harder than the usual wind.
local GUST_WAIT = { 18, 40 }
local GUST_TIME = 4
local GUST_FORCE = 9
-- A click on the snowman: this many flakes for each usual one, in a gust of its
-- own, and the piles grow faster while it lasts.
local BLIZZARD_TIME = 9
local BLIZZARD_FLAKES = 3
local BLIZZARD_FORCE = 14
local BLIZZARD_GROW = 8
-- Where the snowman himself is in his art, as parts of its width and height.
local SNOWMAN_BODY = { left = 0.39, right = 0.61, top = 0.2, bottom = 0.87 }
-- Snow piled on the panels: its full height, the seconds of open window it
-- takes to get there, and how far outside the panel its base is. That is where
-- the bright line of the border ends, on every border style, so the snow rests
-- on the line and reaches both corners.
local PILE_HEIGHT = 8
local PILE_TIME = 90
local PILE_OUT = 1.25
local PILE_TILE = 256
local PILE_END = 32
-- A long frame, such as a loading hitch, moves the snow no further than this.
local SNOW_STEP = 0.1

-- December only: on from the 1st, gone on January 1st.
function GUI.IsHolidaySeason()
	local now = date("*t")
	return now and now.month == 12 or false
end

local function Twinkle(texture, spec)
	local group = texture:CreateAnimationGroup()
	group:SetLooping("BOUNCE")
	local fade = group:CreateAnimation("Alpha")
	fade:SetFromAlpha(DIM_ALPHA)
	fade:SetToAlpha(1)
	fade:SetDuration(spec.duration)
	fade:SetStartDelay(spec.delay)
	fade:SetSmoothing("IN_OUT")
	texture:SetAlpha(DIM_ALPHA)
	group:Play()
	return group
end

-- Where a frame sits across the lights, in units from the lights' left edge.
local function Span(frame, lights)
	local left, right, origin = frame:GetLeft(), frame:GetRight(), lights:GetLeft()
	if not (left and right and origin) then
		return
	end
	return left - origin, right - origin
end

local function BuildLights(window, level, avoid)
	local lights = CreateFrame("Frame", nil, window)
	lights:SetPoint("TOPLEFT", window, "TOPLEFT", LIGHTS_INSET, LIGHTS_RAISE)
	lights:SetPoint("TOPRIGHT", window, "TOPRIGHT", -LIGHTS_INSET, LIGHTS_RAISE)
	lights:SetHeight(LIGHTS_HEIGHT)
	lights:SetFrameLevel(level)

	-- The wire in three parts: a middle that repeats, and two short ends that
	-- fade out towards the corners.
	local wire = lights:CreateTexture(nil, "ARTWORK", nil, 0)
	wire:SetPoint("TOPLEFT", WIRE_FADE, 0)
	wire:SetPoint("BOTTOMRIGHT", -WIRE_FADE, 0)
	wire:SetTexture(MEDIA .. "Wire", "REPEAT", "CLAMP")
	local ends = {}
	for i, side in ipairs({ "LEFT", "RIGHT" }) do
		local tip = lights:CreateTexture(nil, "ARTWORK", nil, 0)
		tip:SetTexture(MEDIA .. "Wire", "REPEAT", "CLAMP")
		tip:SetPoint("TOP" .. side)
		tip:SetSize(WIRE_FADE, LIGHTS_HEIGHT)
		local solid, clear = CreateColor(1, 1, 1, 1), CreateColor(1, 1, 1, 0)
		if i == 1 then
			tip:SetGradient("HORIZONTAL", clear, solid)
		else
			tip:SetGradient("HORIZONTAL", solid, clear)
		end
		ends[side] = tip
	end

	-- One dim and one lit texture per bulb, made as the width needs them.
	local bulbs = {}
	local function Bulb(n)
		local bulb = bulbs[n]
		if not bulb then
			local dim = lights:CreateTexture(nil, "ARTWORK", nil, 1)
			dim:SetTexture(MEDIA .. "Bulbs")
			local lit = lights:CreateTexture(nil, "ARTWORK", nil, 2)
			lit:SetTexture(MEDIA .. "BulbsLit")
			Twinkle(lit, TWINKLE[(n - 1) % #TWINKLE + 1])
			bulb = { dim = dim, lit = lit }
			bulbs[n] = bulb
		end
		return bulb
	end

	local function Blocked(middle, spans)
		for _, span in ipairs(spans) do
			if middle + GLASS_HALF + CLEAR_GAP > span[1] and middle - GLASS_HALF - CLEAR_GAP < span[2] then
				return true
			end
		end
		return false
	end

	local function Fit()
		local width = lights:GetWidth()
		if not width or width <= 0 then
			return
		end
		local fade = WIRE_FADE / STRIP
		ends.LEFT:SetTexCoord(0, fade, 0, 1)
		wire:SetTexCoord(fade, (width - WIRE_FADE) / STRIP, 0, 1)
		ends.RIGHT:SetTexCoord((width - WIRE_FADE) / STRIP, width / STRIP, 0, 1)

		local spans = {}
		for _, frame in ipairs(avoid) do
			if frame:IsShown() then
				local left, right = Span(frame, lights)
				if left then
					spans[#spans + 1] = { left, right }
				end
			end
		end

		local n, start = 0, 0
		while start < width do
			for _, piece in ipairs(BULBS) do
				local left = start + piece[1]
				if left >= width then
					break
				end
				local right = math.min(start + piece[2], width)
				n = n + 1
				local bulb = Bulb(n)
				-- A bulb whose glass would be cut by the end of the strand, or
				-- would sit on the faded wire end, is left out with the rest.
				local middle = start + piece[3]
				local show = middle - GLASS_HALF > WIRE_FADE and middle + GLASS_HALF < width - WIRE_FADE
					and not Blocked(middle, spans)
				local u0, u1 = piece[1] / STRIP, (piece[1] + right - left) / STRIP
				for _, tex in pairs(bulb) do
					tex:ClearAllPoints()
					tex:SetPoint("TOPLEFT", lights, "TOPLEFT", left, 0)
					tex:SetSize(right - left, LIGHTS_HEIGHT)
					tex:SetTexCoord(u0, u1, 0, 1)
					tex:SetShown(show)
				end
			end
			start = start + STRIP
		end
		for i = n + 1, #bulbs do
			bulbs[i].dim:Hide()
			bulbs[i].lit:Hide()
		end
	end
	lights:SetScript("OnSizeChanged", Fit)
	-- The title is laid out after the window is sized, so place again on show.
	window:HookScript("OnShow", Fit)
	Fit()
	return lights
end

local function BuildSnowman(window, level)
	local snowman = CreateFrame("Frame", nil, window)
	snowman:SetSize(SNOWMAN_WIDTH, SNOWMAN_HEIGHT)
	snowman:SetPoint("BOTTOMLEFT", window, "TOPLEFT", SNOWMAN_LEFT, -SNOWMAN_DROP)
	snowman:SetFrameLevel(level)
	local art = snowman:CreateTexture(nil, "ARTWORK")
	art:SetAllPoints()
	art:SetTexture(MEDIA .. "Snowman")

	local body = CreateFrame("Button", nil, snowman)
	body:SetPoint("TOPLEFT", SNOWMAN_WIDTH * SNOWMAN_BODY.left, -SNOWMAN_HEIGHT * SNOWMAN_BODY.top)
	body:SetPoint("BOTTOMRIGHT", -SNOWMAN_WIDTH * (1 - SNOWMAN_BODY.right), SNOWMAN_HEIGHT * (1 - SNOWMAN_BODY.bottom))
	body:SetScript("OnClick", function()
		GUI.StartBlizzard()
	end)
	snowman.body = body
	return snowman
end

local function Between(range)
	return range[1] + (range[2] - range[1]) * math.random()
end

-- The snow lying along the top of a panel: a middle that repeats and two ends
-- that slope down. The art is as high halfway along as at its ends, so a whole
-- number of halves, stretched to fit, meets both end pieces.
local function BuildPile(panel)
	local middle = panel:CreateTexture(nil, "OVERLAY", nil, 7)
	middle:SetTexture(MEDIA .. "SnowPile", "REPEAT", "CLAMP")
	local left = panel:CreateTexture(nil, "OVERLAY", nil, 7)
	left:SetTexture(MEDIA .. "SnowPileEnd")
	left:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", -PILE_OUT, PILE_OUT)
	left:SetWidth(PILE_END)
	local right = panel:CreateTexture(nil, "OVERLAY", nil, 7)
	right:SetTexture(MEDIA .. "SnowPileEnd")
	right:SetTexCoord(1, 0, 0, 1)
	right:SetPoint("BOTTOMRIGHT", panel, "TOPRIGHT", PILE_OUT, PILE_OUT)
	right:SetWidth(PILE_END)
	-- Joined to the end pieces themselves, so no gap can open between them.
	middle:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT")
	middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")

	local pile = { left, middle, right }
	for _, texture in ipairs(pile) do
		-- It rises a fraction of a pixel at a time.
		K.DisablePixelSnap(texture)
	end
	function pile:Fit()
		local span = (panel:GetWidth() or 0) + (PILE_OUT - PILE_END) * 2
		middle:SetTexCoord(0, math.max(1, math.floor(span * 2 / PILE_TILE + 0.5)) / 2, 0, 1)
	end
	-- part is how much of the full height has come down so far.
	function pile:Grow(part)
		for _, texture in ipairs(self) do
			texture:SetHeight(math.max(0.01, PILE_HEIGHT * part))
			texture:SetShown(part > 0)
		end
	end
	return pile
end

-- The snow falls in front of each panel's dark fill and behind all that is on
-- the panel. The fill is a texture of the panel itself, so it moves to a frame
-- of its own below the snow and the panel goes up above it.
local function BuildSnow(window, panels)
	local base = window:GetFrameLevel()
	local piles = {}
	for i, panel in ipairs(panels) do
		piles[i] = BuildPile(panel)
		local under = CreateFrame("Frame", nil, window)
		under:SetFrameLevel(base + 1)
		under:SetAllPoints(panel)
		local fill = panel.KKUI_Background
		fill:SetParent(under)
		fill:ClearAllPoints()
		fill:SetAllPoints(under)
		panel:SetFrameLevel(base + 3)
	end

	-- The flakes sit on a child, because clipping is for a frame's children.
	local clip = CreateFrame("Frame", nil, window)
	clip:SetFrameLevel(base + 2)
	clip:SetPoint("TOPLEFT", window, "TOPLEFT", 1, -1)
	clip:SetPoint("RIGHT", window, "RIGHT", -1, 0)
	clip:SetPoint("BOTTOM", panels[1], "BOTTOM")
	clip:SetClipsChildren(true)
	local snow = CreateFrame("Frame", nil, clip)
	snow:SetFrameLevel(base + 2)
	snow:SetAllPoints(clip)

	local flakes = {}
	local count, width, height, clock = 0, 0, 0, 0
	-- settled runs from 0 to 1 and outlives a closed window, so the snow is still
	-- there when it opens again.
	local settled = 0
	local gust = { wait = Between(GUST_WAIT), at = 0, time = GUST_TIME, force = 0, side = 1 }
	local blizzard = 0

	-- The depths are dealt out in turn, so any number of flakes holds the mix.
	local dealt = {}
	local function NextDepth()
		local pick, most
		for i, depth in ipairs(SNOW_DEPTHS) do
			local owed = depth.share * (#flakes + 1) - (dealt[i] or 0)
			if not most or owed > most then
				pick, most = i, owed
			end
		end
		dealt[pick] = (dealt[pick] or 0) + 1
		return SNOW_DEPTHS[pick]
	end

	local function Drop(flake, y)
		local depth = flake.depth
		flake.size = Between(depth.size)
		flake.speed = Between(depth.speed)
		flake.x = math.random() * width
		flake.y = y or -flake.size
		flake.phase = math.random() * math.pi * 2
		flake.rate = 0.5 + math.random() * 0.6
		flake.turn = depth.spin and (math.random() * 2 - 1) * depth.spin or 0
		flake.texture:SetSize(flake.size, flake.size)
	end

	-- Have at least this many flakes. New ones start anywhere in the window when
	-- spread, or else above it, up to half its height, so they come in over time.
	local function Make(total, spread)
		while #flakes < total do
			local depth = NextDepth()
			local texture = snow:CreateTexture(nil, "ARTWORK")
			texture:SetTexture(MEDIA .. depth.art[math.random(#depth.art)])
			-- Slow flakes would step from pixel to pixel otherwise.
			K.DisablePixelSnap(texture)
			flakes[#flakes + 1] = { depth = depth, texture = texture, idle = true }
		end
		for i = 1, total do
			local flake = flakes[i]
			if flake.idle then
				flake.idle = false
				Drop(flake, spread and math.random() * height or -math.random() * height * 0.5)
				flake.texture:Show()
			end
		end
	end

	local function Fit()
		width, height = snow:GetWidth() or 0, snow:GetHeight() or 0
		if width <= 0 or height <= 0 then
			count = 0
			return
		end
		count = math.min(SNOW_MAX, math.floor(width * height / SNOW_AREA))
		-- Spread over the whole height, so it is snowing already.
		Make(count, true)
		for i = count + 1, #flakes do
			flakes[i].idle = true
			flakes[i].texture:Hide()
		end
		for _, pile in ipairs(piles) do
			pile:Fit()
		end
	end

	-- How hard a gust blows now, and to which side.
	local function Blow(elapsed)
		if gust.at <= 0 then
			gust.wait = gust.wait - elapsed
			if gust.wait > 0 then
				return 0
			end
			gust.at, gust.time, gust.force = GUST_TIME, GUST_TIME, GUST_FORCE
			gust.side = math.random(2) == 1 and 1 or -1
			gust.wait = Between(GUST_WAIT)
		end
		gust.at = math.max(0, gust.at - elapsed)
		return math.sin(gust.at / gust.time * math.pi) * gust.force * gust.side
	end

	-- The cursor in the snow's own units, or nil when it is nowhere near.
	local function Cursor()
		local scale, left, top = snow:GetEffectiveScale(), snow:GetLeft(), snow:GetTop()
		if not (scale and scale > 0 and left and top) then
			return
		end
		local x, y = GetCursorPosition()
		x, y = x / scale - left, top - y / scale
		if x > -CURSOR_REACH and x < width + CURSOR_REACH and y > -CURSOR_REACH and y < height + CURSOR_REACH then
			return x, y
		end
	end

	local function Settle(elapsed)
		if settled < 1 then
			settled = math.min(1, settled + elapsed / PILE_TIME * (blizzard > 0 and BLIZZARD_GROW or 1))
			for _, pile in ipairs(piles) do
				pile:Grow(settled)
			end
		end
	end

	local function MoveFlake(i, flake, elapsed, wind, fall, come, mouseX, mouseY)
		local depth, size = flake.depth, flake.size
		flake.y = flake.y + flake.speed * fall * elapsed
		if mouseX then
			local dx, dy = flake.x - mouseX, flake.y - mouseY
			local far = math.sqrt(dx * dx + dy * dy)
			if far < CURSOR_REACH and far > 0 then
				local push = (1 - far / CURSOR_REACH) * CURSOR_PUSH * elapsed / far
				flake.x, flake.y = flake.x + dx * push, flake.y + dy * push
			end
		end
		if flake.y > height + size then
			-- The blizzard's extra flakes fall once it is over, and stay gone.
			if i > count and blizzard <= 0 then
				flake.idle = true
				flake.texture:Hide()
				return
			end
			Drop(flake)
			size = flake.size
		end
		-- Out on one side, back in on the other, with room for the sway.
		local room = size + depth.sway
		local x = flake.x + wind * depth.wind * elapsed
		if x < -room then
			x = width + room
		elseif x > width + room then
			x = -room
		end
		flake.x = x
		local texture = flake.texture
		texture:SetPoint("CENTER", snow, "TOPLEFT", x + math.sin(clock * flake.rate + flake.phase) * depth.sway, -flake.y)
		texture:SetAlpha(depth.alpha * come * math.max(0, math.min(1, (height - flake.y) / SNOW_MELT)))
		if flake.turn ~= 0 then
			texture:SetRotation(flake.phase + clock * flake.turn)
		end
	end

	local function Fall(_, elapsed)
		elapsed = math.min(elapsed, SNOW_STEP)
		clock = clock + elapsed
		local blow = Blow(elapsed)
		-- Two slow waves that never line up, so the wind does not repeat.
		local wind = math.sin(clock * 0.17) * 0.6 + math.sin(clock * 0.41) * 0.4 + blow
		local fall = 1 + math.abs(blow) / GUST_FORCE
		local come = math.min(1, clock / SNOW_FADE)
		local mouseX, mouseY = Cursor()
		blizzard = math.max(0, blizzard - elapsed)
		Settle(elapsed)
		for i, flake in ipairs(flakes) do
			if not flake.idle then
				MoveFlake(i, flake, elapsed, wind, fall, come, mouseX, mouseY)
			end
		end
	end

	function snow:Blizzard()
		if count == 0 then
			return
		end
		blizzard = BLIZZARD_TIME
		gust.at, gust.time, gust.force = BLIZZARD_TIME, BLIZZARD_TIME, BLIZZARD_FORCE
		Make(count * BLIZZARD_FLAKES)
	end

	-- The piles belong to the panels, so the switch takes them along.
	function snow:ShowPiles(shown)
		for _, pile in ipairs(piles) do
			pile:Grow(shown and settled or 0)
		end
	end

	snow:SetScript("OnSizeChanged", Fit)
	snow:SetScript("OnShow", function()
		clock = 0
		Fit()
	end)
	snow:SetScript("OnUpdate", Fall)
	Fit()
	return snow
end

local snowWindow, snowPanels, snow

-- The switch on the General page. Nothing is built until snow is wanted.
function GUI.UpdateHolidaySnow()
	if not snowWindow then
		return
	end
	if C.General.HolidaySnow and not snow then
		snow = BuildSnow(snowWindow, snowPanels)
	end
	if snow then
		snow:SetShown(C.General.HolidaySnow)
		snow:ShowPiles(C.General.HolidaySnow)
	end
end

function GUI.StartBlizzard()
	if snow and C.General.HolidaySnow then
		snow:Blizzard()
	end
end

-- Called once the window's panels exist. above are the frames outside the
-- panels that the snow must pass behind.
function GUI.AddHolidaySnow(window, panels, above)
	if not GUI.IsHolidaySeason() then
		return
	end
	local level = window:GetFrameLevel() + 3
	for _, frame in ipairs(above) do
		frame:SetFrameLevel(math.max(level, frame:GetFrameLevel()))
	end
	snowWindow, snowPanels = window, panels
	GUI.UpdateHolidaySnow()
end

-- Called once as the game menu is skinned. The menu's width follows its
-- buttons, so the scene is sized again whenever the menu is.
function GUI.AddGameMenuDecor(menu)
	if not GUI.IsHolidaySeason() or menu.KKUI_HolidayScene then
		return
	end
	local scene = CreateFrame("Frame", nil, menu)
	scene:SetFrameLevel(menu:GetFrameLevel() + 10)
	local art = scene:CreateTexture(nil, "ARTWORK")
	art:SetAllPoints()
	art:SetTexture(MEDIA .. "GameMenu")
	art:SetTexCoord(0, SCENE_WIDTH / 512, 0, SCENE_HEIGHT / 256)
	menu.KKUI_HolidayScene = scene

	local function Fit()
		local width = (menu:GetWidth() or 0) + SCENE_OVERHANG * 2
		if width <= SCENE_OVERHANG * 2 then
			return
		end
		local scale = width / SCENE_WIDTH
		scene:SetSize(width, SCENE_HEIGHT * scale)
		scene:ClearAllPoints()
		scene:SetPoint("BOTTOM", menu, "TOP", 0, -(SCENE_UNDERSIDE * scale) - SCENE_SINK)
	end
	menu:HookScript("OnSizeChanged", Fit)
	menu:HookScript("OnShow", Fit)
	Fit()

	local title = menu.Header and menu.Header.Text
	if title and title.AdjustPointsOffset then
		title:AdjustPointsOffset(0, -TITLE_DROP)
	end
end

-- Called once as the window is built, with the frames the bulbs must keep
-- clear of (the title, the info and close buttons). The lights sit over the
-- title banner's wash, and the snowman in front of the lights and the
-- window's border, his icicles hanging over the edge.
function GUI.AddHolidayDecor(window, avoid)
	if not GUI.IsHolidaySeason() then
		return
	end
	local base = window:GetFrameLevel()
	BuildLights(window, base + 4, avoid or {})
	BuildSnowman(window, base + 8)
	-- Keep the snowman on screen when the window is dragged to the top.
	window:SetClampRectInsets(0, 0, DECOR_TOP, 0)
end
