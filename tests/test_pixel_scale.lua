-- Pixel perfect scaling (K.Pixel in Core/API.lua): auto scale, K.Scale and
-- mult, the size of a physical pixel in UI units. At a UIParent scale s, mult
-- is (768 / physicalHeight) / s, and a size x covers x / mult physical pixels.

local env = sandbox.env

-- API.lua keeps its own reference to GetPhysicalScreenSize, so the stub reads
-- a variable the test can change.
local screenW, screenH = 1920, 1080
env.GetPhysicalScreenSize = function()
	return screenW, screenH
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
local Pixel = K.Pixel

local function near(a, b)
	return math.abs(a - b) < 1e-6
end

-- Physical pixels a UI size covers at the current mult.
local function pixels(x)
	return x / Pixel.mult
end

local function isWholePixels(x)
	local p = pixels(x)
	return math.abs(p - math.floor(p + 0.5)) < 1e-6
end

local function useScreen(w, h, auto, scale)
	screenW, screenH = w, h
	C.General.AutoScale = auto
	C.General.UIScale = scale
	K:SetupUIScale()
end

-- Auto scale: 768 / height, clamped to 0.4 .. 1.15. Below a height of 1920 it
-- is exactly pixel perfect and one UI unit is one physical pixel.
for _, case in ipairs({
	{ 1920, 1080, 768 / 1080 },
	{ 2560, 1440, 768 / 1440 },
	{ 3440, 1440, 768 / 1440 }, -- ultrawide: only the height counts
	{ 1920, 1200, 0.64 },
	{ 2560, 1600, 0.48 },
	{ 1366, 768, 1 },
	{ 1280, 720, 768 / 720 },
}) do
	local w, h, want = case[1], case[2], case[3]
	useScreen(w, h, true)
	local label = w .. "x" .. h
	check(near(env.UIParent:GetScale(), want), label .. ": auto scale is 768/height")
	check(near(Pixel.mult, 1), label .. ": one UI unit is one pixel")
	check(K.Scale(K.BorderSize) == K.BorderSize, label .. ": border size is left as is")
end

-- Taller than 1920: one pixel per unit would need a scale under the 0.4 floor,
-- so auto scale uses the fewest whole pixels per unit that keep it at 0.4 or
-- more. Every whole unit then lands on whole pixels.
for _, case in ipairs({
	{ 3840, 2160, 2 }, -- 4K: 0.711, the same size on screen as 1080p
	{ 5120, 2880, 2 }, -- 5K: 0.533
	{ 7680, 4320, 3 }, -- 8K: 0.533
	{ 2560, 1920, 1 }, -- exactly 0.4 stays at one pixel per unit
}) do
	local w, h, k = case[1], case[2], case[3]
	local label = w .. "x" .. h
	useScreen(w, h, true)
	check(near(env.UIParent:GetScale(), k * 768 / h), label .. ": auto scale is " .. k .. " pixels per unit")
	check(env.UIParent:GetScale() >= 0.4 - 1e-9, label .. ": auto scale is not under 0.4")
	check(near(Pixel.mult, 1 / k), label .. ": mult is 1/" .. k)
	check(near(pixels(K.Scale(K.BorderSize)), K.BorderSize * k), label .. ": 12 unit border is " .. 12 * k .. " px")
	check(near(pixels(K.Scale(1)), k), label .. ": one unit is " .. k .. " px")
end

-- 4K with Auto Scale off at 0.4: one unit is 1.125 pixels, and sizes still
-- land on whole pixels.
useScreen(3840, 2160, false, 0.4)
check(near(env.UIParent:GetScale(), 0.4), "4K manual 0.4: UIParent gets the slider value")
check(near(Pixel.mult, (768 / 2160) / 0.4), "4K manual 0.4: mult is perfect / scale")
check(isWholePixels(K.Scale(K.BorderSize)), "4K manual 0.4: border is a whole number of pixels")
check(math.floor(pixels(K.Scale(K.BorderSize)) + 0.5) == 14, "4K manual 0.4: 12 units (13.5 px) round half up to 14 px, like PixelUtil")
check(math.floor(pixels(K.Scale(1)) + 0.5) == 1, "4K manual 0.4: one unit is one pixel")

-- Auto scale off: the slider's 0.71 at 1080p makes one unit 0.998 pixels. A 12
-- unit border is 11.98 pixels and must draw as 12, not lose a whole pixel.
useScreen(1920, 1080, false, 0.71)
check(near(env.UIParent:GetScale(), 0.71), "manual 0.71: UIParent gets the slider value")
check(math.floor(pixels(K.Scale(12)) + 0.5) == 12, "manual 0.71 at 1080p: 12 units draw as 12 px")
check(math.floor(pixels(K.Scale(1)) + 0.5) == 1, "manual 0.71 at 1080p: 1 unit draws as 1 px")

-- 0.64 at 1080p: one unit is 0.9 pixels, 12 units are 10.8 pixels, nearest is 11.
useScreen(1920, 1080, false, 0.64)
check(math.floor(pixels(K.Scale(12)) + 0.5) == 11, "manual 0.64 at 1080p: 12 units draw as 11 px")

-- Snapping is symmetric, never returns zero for a non zero size, and always
-- lands on whole pixels.
for _, scale in ipairs({ 0.4, 0.53, 0.64, 0.71, 0.9, 1.15 }) do
	useScreen(1920, 1080, false, scale)
	for _, x in ipairs({ 0.2, 1, 2, 3, 7.5, 12, 25, 100 }) do
		local s = K.Scale(x)
		local tag = ("scale %.2f, %s"):format(scale, x)
		check(s == -K.Scale(-x), tag .. ": symmetric")
		check(s > 0, tag .. ": never zero")
		check(isWholePixels(s), tag .. ": whole pixels")
		check(math.abs(pixels(s) - pixels(x)) <= 0.5 + 1e-6 or pixels(s) == 1, tag .. ": nearest pixel")
	end
end
check(K.Scale(0) == 0, "zero stays zero")

-- A damaged saved scale is clamped to the slider's range before it reaches
-- UIParent, and the pixel math reads the same clamped value.
useScreen(1920, 1080, false, 5)
check(near(env.UIParent:GetScale(), 1.15), "a huge saved scale is clamped to 1.15")
check(near(Pixel.mult, (768 / 1080) / 1.15), "mult follows the clamped scale")
useScreen(1920, 1080, false, 0 / 0)
check(near(env.UIParent:GetScale(), 768 / 1080), "a NaN saved scale falls back to the auto scale")

-- A resolution change (DISPLAY_SIZE_CHANGED) picks the auto scale from the new
-- height in one pass, not from the height before the change.
useScreen(1920, 1080, true)
screenW, screenH = 2560, 1440
K:SetupUIScale()
check(near(env.UIParent:GetScale(), 768 / 1440), "1080p to 1440p: auto scale follows the new height")
check(near(Pixel.mult, 1), "1080p to 1440p: still one pixel per unit")
screenW, screenH = 1920, 1080
K:SetupUIScale()
check(near(env.UIParent:GetScale(), 768 / 1080), "1440p to 1080p: auto scale follows the new height")

-- In combat the scale waits for the fight to end; mult keeps the scale UIParent
-- still has, so sizes made meanwhile stay on its pixel grid.
useScreen(1920, 1080, true)
sandbox.inCombat = true
screenW, screenH = 2560, 1440
K:SetupUIScale()
check(near(env.UIParent:GetScale(), 768 / 1080), "in combat: UIParent is not rescaled")
check(near(Pixel.mult, 1), "in combat: mult still matches UIParent")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
sandbox:runTimers()
check(near(env.UIParent:GetScale(), 768 / 1440), "after combat: the new scale is applied")
check(near(Pixel.mult, 1), "after combat: mult matches the new scale")

-- A display change that briefly reports no size keeps the last good size
-- instead of turning every snap into inf or NaN.
screenW, screenH = 0, 0
K:SetupUIScale()
check(near(env.UIParent:GetScale(), 768 / 1440), "zero screen height keeps the last scale")
check(near(Pixel.mult, 1), "zero screen height keeps mult finite")
