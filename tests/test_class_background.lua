-- Character and inspect window background: our own art, or the order hall class
-- art, cut to the shape of the area so it is never stretched.
local env = sandbox.env
local known = {
	["orderhalltalents-background-monk"] = { file = 1360700, leftTexCoord = 0, rightTexCoord = 0.5, topTexCoord = 0, bottomTexCoord = 1, width = 300, height = 400 },
	["dressingroom-background-evoker"] = { file = 2, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1, width = 400, height = 400 },
}
env.C_Texture = {
	GetAtlasInfo = function(atlas)
		return known[atlas]
	end,
}
local K = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/Skins/CharacterFrames.lua")
local Frames = sandbox:module("CharacterFrames")

local function Texture(w, h)
	local t = { w = w, h = h }
	function t:GetSize()
		return self.w, self.h
	end
	-- As in the game: after SetAtlas the coords count inside that piece of the
	-- sheet, after SetTexture they count across the whole file.
	function t:SetAtlas(atlas)
		self.file, self.piece = known[atlas].file, known[atlas]
		self:SetTexCoord(0, 1, 0, 1)
	end
	function t:SetTexture(file)
		self.file, self.piece = file, nil
	end
	function t:SetTexCoord(l, r, top, b)
		local p = self.piece
		if p then
			local w, h = p.rightTexCoord - p.leftTexCoord, p.bottomTexCoord - p.topTexCoord
			l, r, top, b = p.leftTexCoord + l * w, p.leftTexCoord + r * w, p.topTexCoord + top * h, p.topTexCoord + b * h
		end
		self.coords = { l, r, top, b }
	end
	return t
end
local function Near(a, b)
	return math.abs(a - b) < 1e-6
end

-- A class with art of our own uses that file, all of it but the cut.
local own = Texture(458, 428)
Frames.SetClassArt(own, "HUNTER")
local o = own.coords
check(tostring(own.file):find("Skins\\ClassHunter", 1, true) ~= nil, "the hunter has art of our own")
check(o and Near(o[1], 0) and Near(o[2], 1) and Near(o[3], (1 - 428 / 458) / 2) and Near(o[4], 1 - (1 - 428 / 458) / 2), "and it is cut evenly to the window")
-- The sandbox has no io, so the real one comes from the thread's globals.
for _, class in ipairs({ "Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior" }) do
	local texture = Texture(458, 428)
	Frames.SetClassArt(texture, class:upper())
	local art = getfenv(0).io.open("Media/Skins/Class" .. class .. ".blp", "rb")
	check(art ~= nil and tostring(texture.file):find("Skins\\Class" .. class, 1, true) ~= nil, class .. " has art of its own, and the file is there")
	if art then
		art:close()
	end
end

-- Classes with no art of ours fall back to Blizzard's.
local square = Texture(400, 400)
Frames.SetClassArt(square, "MONK")
check(square.file == 1360700, "the order hall art is used")
local c = square.coords
check(c and Near(c[1], 0) and Near(c[2], 0.5) and Near(c[3], 0.125) and Near(c[4], 0.875), "a wider area cuts the top and bottom evenly")

local tall = Texture(150, 400)
Frames.SetClassArt(tall, "MONK")
c = tall.coords
check(c and Near(c[1], 0.125) and Near(c[2], 0.375) and Near(c[3], 0) and Near(c[4], 1), "a taller area cuts the sides evenly")

local early = Texture(0, 0)
Frames.SetClassArt(early, "MONK")
c = early.coords
check(early.file == 1360700 and c and Near(c[2], 0.5), "an area with no size yet shows the whole painting, not the whole sheet")

local other = Texture(400, 400)
Frames.SetClassArt(other, "EVOKER")
check(other.file == 2, "a class without order hall art keeps the dressing room one")
