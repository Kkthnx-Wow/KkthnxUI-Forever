-- The border on the pixel grid: the art has a line of whole pixels, equally wide
-- on all sides and of one strength along its length, and a dragged window ends
-- on whole pixels.
local G = getfenv(0)
local game = G.require("sandbox").new(sandbox.loadList)
G.require("wowapi").install(game, { class = "WARRIOR" })
for _, path in ipairs(game.loadList) do
	game:load(path)
end
local K = game.ns[1]

-- The art, read from the file (run length coded, 32 bit, stored bottom up).
local function Pixels(path)
	local file = assert(G.io.open(path, "rb"))
	local data = file:read("*a")
	file:close()
	local width, height = data:byte(13) + data:byte(14) * 256, data:byte(15) + data:byte(16) * 256
	local topDown = math.floor(data:byte(18) / 32) % 2 == 1
	local at, out = 19 + data:byte(1), {}
	check(data:byte(3) == 10, path .. " is run length coded")
	while #out < width * height do
		local head = data:byte(at)
		at = at + 1
		for i = 1, head % 128 + 1 do
			out[#out + 1] = { data:byte(at, at + 3) }
			if head < 128 or i == head % 128 + 1 then
				at = at + 4
			end
		end
	end
	return function(x, y)
		return out[(topDown and y or height - 1 - y) * width + x + 1]
	end
end

-- style, how many pixels its line is wide
for style, wide in pairs({ KkthnxUI = 1, AzeriteUI = 2, Blizzard = 1, KkthnxUI_Filigree = 1, KkthnxUI_Steel = 2, ShestakUI = 1, ShestakUI_Shadow = 1 }) do
	local own = G.require("sandbox").new(sandbox.loadList)
	G.require("wowapi").install(own, { class = "WARRIOR" })
	for _, path in ipairs(own.loadList) do
		own:load(path)
	end
	own.ns[2].General = { BorderStyle = style }
	local size, offset = own.ns[1].GetBorderMetrics()
	check(size == 16, style .. ": a cell of 32 texels draws at 16, two to a pixel")
	-- Only art with colors of its own loses them, and only while it is tinted.
	local border = own.ns[1].CreateBorder(own.env.CreateFrame("Frame", nil, own.env.UIParent))
	local function Grey()
		return border.TOP:IsDesaturated() and border.TOPLEFT:IsDesaturated()
	end
	check(not Grey(), style .. " rests in its own colours")
	own.ns[1].SetBorderColor(border, 0.64, 0.21, 0.93)
	check(Grey() == (style == "KkthnxUI_Filigree"), style .. " under an epic item's colour")
	own.ns[1].ResetBorderColor(border)
	check(not Grey(), style .. " gets its colours back")
	-- On aura buttons the game tints the pieces itself, so colored art is gray there.
	local base = own.ns[1].PrepareEngineTint(border)
	check(Grey() == (style == "KkthnxUI_Filigree"), style .. " on a debuff")
	check((base[1] == 1) == (style ~= "KkthnxUI_Filigree" and style ~= "KkthnxUI_Steel" and not style:find("^ShestakUI")), style .. " without a dispel school")
	own.ns[1].RefreshBorderColors()
	check(Grey() == (style == "KkthnxUI_Filigree"), style .. " on a debuff, after a colour refresh")
	local blue = select(3, border.TOP:GetVertexColor())
	check((blue == 1) == (base[3] == 1) or not Grey(), style .. " keeps the colour for no school too")
	-- With auras secret, as in the sandbox, a marked border takes it all the same.
	border = own.ns[1].CreateBorder(own.env.CreateFrame("Frame", nil, own.env.UIParent), nil, nil, nil, true)
	own.ns[1].PrepareEngineTint(border)
	check(Grey() == (style == "KkthnxUI_Filigree"), style .. " on a debuff made in a fight")
	local at = Pixels("Media/Border/" .. style .. "/Border.tga")
	-- Cells 0 to 3 are left, right, top and bottom. Every row is the same.
	for cell = 0, 3 do
		local side = style .. " side " .. cell
		local first
		for row = 0, 31 do
			local lit = {}
			for texel = 0, 31 do
				local p = at(cell * 32 + (cell % 2 == 1 and 31 - texel or texel), row)
				if p[1] > 40 and p[4] > 0 then
					check(p[4] == 255, side .. ": the line is solid")
					lit[#lit + 1] = texel .. ":" .. p[1]
				end
			end
			first = first or table.concat(lit, " ")
			check(#lit == wide * 2 and table.concat(lit, " ") == first, side .. " is " .. wide .. " wide, the same all along")
		end
		-- The last lit texel lies against the frame's own edge.
		local last = tonumber(first:match("(%d+):%d+$"))
		check(math.abs(last + 1 - (size + offset) * 2) <= 2, side .. " ends at the frame's edge, at " .. last)
	end
end

-- ShestakUI with Shadow is the plain style with a shadow outside its line. It
-- never lies on the frame, stays well apart from the black line, and next to
-- nothing of it is left at the line of a button 6 away.
local plain, shaded = Pixels("Media/Border/ShestakUI/Border.tga"), Pixels("Media/Border/ShestakUI_Shadow/Border.tga")
local same, outside, dark, far = true, true, 0, 0
for row = 0, 31 do
	for x = 0, 255 do
		local a, b = plain(x, row), shaded(x, row)
		if a[4] > 0 then
			same = same and a[1] == b[1] and a[4] == b[4]
		elseif b[4] > 0 then
			dark = math.max(dark, b[4])
			local cell, across, down = math.floor(x / 32), x % 32, row
			across = cell % 2 == 1 and 31 - across or across
			down = cell < 4 and 31 or cell > 5 and 31 - down or down
			local depth = math.min(across, down)
			outside = outside and b[1] == 0 and depth >= 8 and depth < 18
			-- The next button's line is the fourth unit out.
			if depth < 12 then
				far = math.max(far, b[4])
			end
		end
	end
end
check(same, "the shadow leaves the line as it is")
check(outside, "the shadow is black, outside the line and 5 units long")
check(dark > 70 and dark < 128, "lighter than half black, so the line stands out, at most " .. dark)
check(far < 16, "and hardly there at the next button's line, at most " .. far)

-- 1440 lines at the matching scale: a unit is a pixel.
K.Pixel.perfect = 768 / 1440
local function Window(scale, left, bottom, width, height)
	local frame = game.env.CreateFrame("Frame", nil, game.env.UIParent)
	local moved = { 0, 0 }
	rawset(frame, "GetEffectiveScale", function()
		return scale
	end)
	rawset(frame, "GetSize", function()
		return width, height
	end)
	rawset(frame, "SetSize", function(_, w, h)
		width, height = w, h
	end)
	rawset(frame, "GetLeft", function()
		return left + moved[1]
	end)
	rawset(frame, "GetBottom", function()
		return bottom + moved[2]
	end)
	rawset(frame, "AdjustPointsOffset", function(_, x, y)
		moved[1], moved[2] = moved[1] + x, moved[2] + y
	end)
	return frame
end
for _, scale in ipairs({ 768 / 1440, 0.71, 1 }) do
	local frame = Window(scale, 100.33, 200.67, 900.4, 640.6)
	K.StopDrag(frame)
	local px = K.Pixel.perfect / scale
	local width, height = frame:GetSize()
	for name, value in pairs({ left = frame:GetLeft(), bottom = frame:GetBottom(), width = width, height = height }) do
		local pixels = value / px
		check(math.abs(pixels - math.floor(pixels + 0.5)) < 1e-6, name .. " is on a whole pixel at scale " .. scale)
	end
	check(math.abs(frame:GetLeft() - 100.33) <= px, "and the window hardly moves")
end
