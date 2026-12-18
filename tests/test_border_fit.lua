-- Border corners on frames smaller than the corners reach (Core/Border.lua).
-- A style pulls its corners offset units inside the frame. On a frame shorter
-- than twice that (the 6 unit slider track under the Rounded style, offset 5)
-- the top and bottom corners crossed and the side edges turned inside out. On
-- such a frame the corners now go out until they meet, and come back when the
-- frame grows.

local env = sandbox.env
sandbox:loadCore()
local C = sandbox:setupConfig()
local K = env.KkthnxUI[1]
C.General.BorderStyle = "KkthnxUI_Rounded"

local _, offset = K.GetBorderMetrics()
check(offset < 0, "the Rounded style pulls its corners inside the frame")
local base = K.Scale(offset)

local function Frame(w, h)
	local f = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
	f:SetSize(w, h)
	-- Stand-in frames answer unknown keys with a function; a real one has no border yet.
	rawset(f, "KKUI_Border", false)
	return f
end

-- The size watcher the border puts on its frame, as the layout pass would run it.
local function Resize(frame, w, h)
	frame:SetSize(w, h)
	for _, child in ipairs(sandbox.frames) do
		if child.__parent == frame and child.__scripts.OnSizeChanged then
			child.__scripts.OnSizeChanged(child)
		end
	end
end

-- x, y of the last anchor the top left corner got.
local function Corner(border)
	local points = border.TOPLEFT.__points
	local p = points[#points]
	return p[4], p[5]
end

local big = Frame(200, 40)
local border = K.CreateBorder(big)
local x, y = Corner(border)
check(x == -base and y == base, "a large frame keeps the style's offset")

local track = Frame(200, 6)
local thin = K.CreateBorder(track)
x, y = Corner(thin)
check(x == 3 and y == -3, "a 6 unit track pulls the corners in 3, half its height")
check(thin.__offset == -3, "the tiles are counted from the offset in use")

Resize(track, 200, 40)
x, y = Corner(thin)
check(x == -base and y == base, "the offset comes back when the frame grows")

-- Narrow but tall: the width is the short side.
local narrow = Frame(4, 100)
x = Corner(K.CreateBorder(narrow))
check(x == 2, "a 4 unit wide frame pulls the corners in 2")

-- Not laid out yet (no size): the style's offset until a size comes in.
local unsized = Frame(0, 0)
x = Corner(K.CreateBorder(unsized))
check(x == -base, "a frame with no size yet keeps the style's offset")

-- The side edges tile down the frame's height, the top and bottom across its
-- width. A tall narrow frame tiled its sides by the width and stretched them.
local tall = Frame(20, 300)
local tb = K.CreateBorder(tall)
local coords = {}
for _, edge in ipairs({ "TOP", "LEFT", "RIGHT" }) do
	rawset(tb[edge], "SetTexCoord", function(_, ...)
		coords[edge] = { ... }
	end)
end
Resize(tall, 20, 300)
local size = tb.__size or K.BorderSize
local off = tb.__offset or 0
local down = (300 + 2 * off) / size
local across = (20 + 2 * off) / size
check(coords.LEFT and coords.LEFT[4] == down, "left edge tiles by the height, want " .. down .. " got " .. tostring(coords.LEFT and coords.LEFT[4]))
check(coords.RIGHT and coords.RIGHT[4] == down, "right edge tiles by the height")
check(coords.TOP and coords.TOP[2] == across, "top edge tiles by the width")
