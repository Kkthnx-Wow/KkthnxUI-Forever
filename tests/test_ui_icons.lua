-- UI icons (K.Icon in Core/Media.lua): one 256 px atlas of 32 px cells, set
-- by name. Pins the texture path, the cell maths and the unknown-name guard.
local K, C = sandbox:loadCore()
sandbox:setupConfig({})

local function spy()
	local t = { calls = {} }
	function t:SetTexture(path)
		self.path = path
	end
	function t:SetTexCoord(...)
		self.coords = { ... }
	end
	return t
end

check(type(K.Icon) == "function", "K.Icon exists")
check(C.Media.Textures.UIIcons == K.MediaFolder .. "Textures\\UIIcons.tga", "the atlas is listed with the textures")

local tex = spy()
check(K.Icon(tex, "arrow-up") == true, "a known icon is set")
check(tex.path == C.Media.Textures.UIIcons, "it uses the atlas")
local c = tex.coords
check(c[1] == 0 and c[2] == 0.125 and c[3] == 0 and c[4] == 0.125, "the first cell is the top left eighth")

tex = spy()
K.Icon(tex, "chevron-down")
c = tex.coords
check(c[1] == 0.125 and c[2] == 0.25 and c[3] == 0.125 and c[4] == 0.25, "chevron-down is column 1, row 1")

tex = spy()
K.Icon(tex, "warning")
c = tex.coords
check(c[1] == 0.125 and c[2] == 0.25 and c[3] == 0.375 and c[4] == 0.5, "warning is column 1, row 3")

tex = spy()
check(K.Icon(tex, "no-such-icon") == false and tex.path == nil, "an unknown name changes nothing")
check(K.Icon(nil, "lock") == false, "no texture is a no-op")

local count = 0
for name in pairs(K.IconCoords) do
	count = count + 1
end
check(count == 43, "all 43 icons are named")
-- The divider: round ends keep their shape, the middle stretches.
sandbox.env.Enum.UITextureSliceMode = sandbox.env.Enum.UITextureSliceMode or { Stretched = 0, Tiled = 1 }
local function line(standing)
	local seen = {}
	local texture = setmetatable({}, {
		__index = function(_, method)
			return function(_, ...)
				seen[method] = { ... }
			end
		end,
	})
	K.StyleLine(texture, 1, 0.5, 0, nil, standing)
	return seen
end
local lying, standing = line(), line(true)
check(lying.SetTexture[1] == C.Media.Textures.Line and standing.SetTexture[1] == C.Media.Textures.LineVertical, "a line has art for both ways")
check(lying.SetHeight[1] == 8 and lying.SetWidth == nil and standing.SetWidth[1] == 8 and standing.SetHeight == nil, "it sets only its thickness")
check(lying.SetTextureSliceMargins[1] == 4 and lying.SetTextureSliceMargins[2] == 0, "a lying line keeps its left and right end")
check(standing.SetTextureSliceMargins[1] == 0 and standing.SetTextureSliceMargins[2] == 4, "a standing one its top and bottom")
check(lying.SetVertexColor[4] == 1, "it is solid unless told otherwise")
check(#sandbox.errors == 0, "no errors")
