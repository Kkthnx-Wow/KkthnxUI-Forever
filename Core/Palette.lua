--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/Palette.lua
	Purpose:
		The palette every color the UI draws comes from, and helpers to write
		text in it. Loaded right after Core/API.lua, so later files can build
		colored strings while they load.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local floor = math.floor
local format = string.format
local type = type
local pairs = pairs
local setmetatable = setmetatable

-- Palette ("Steel")

-- Game data keeps its own colors (class, item quality, reaction, level
-- difficulty). Everything else picks a token by what it means, not by how it
-- looks:
--
--   surfaces  bg        the backdrop behind everything
--             panel     a panel or tooltip body
--             raised    a control sitting on a panel (button, box)
--             line      hairlines and dividers
--   text      text      body text
--             secondary softer body text
--             muted     labels, hints, descriptions
--             disabled  grayed out or unavailable
--   meaning   accent    the theme color: headings, focus, selection
--             highlight a value worth reading first (item level, gold)
--             positive  good, done, friendly, on
--             warning   caution, changed, needs attention
--             negative  danger, error, hostile, off
--             info      clickable hints and information
--
-- The older names below the tokens point at the same tables.
local P = {
	bg = { 0.059, 0.075, 0.094 }, -- #0F1318
	panel = { 0.090, 0.114, 0.149 }, -- #171D26
	raised = { 0.122, 0.153, 0.200 }, -- #1F2733
	line = { 0.169, 0.212, 0.282 }, -- #2B3648
	text = { 0.925, 0.933, 0.949 }, -- #ECEEF2
	secondary = { 0.773, 0.835, 0.910 }, -- #C5D5E8
	muted = { 0.620, 0.655, 0.710 }, -- #9EA7B5
	disabled = { 0.451, 0.478, 0.529 }, -- #737A87
	accent = { 0.361, 0.545, 0.812 }, -- #5C8BCF
	highlight = { 0.953, 0.690, 0.263 }, -- #F3B043
	positive = { 0.306, 0.741, 0.529 }, -- #4EBD87
	warning = { 0.902, 0.502, 0.235 }, -- #E6803C
	negative = { 0.898, 0.325, 0.325 }, -- #E55353
	info = { 0.600, 0.800, 1.000 }, -- #99CCFF
	forever = { 0.745, 0.635, 0.447 }, -- #BEA272, the "Forever" in the name
}

K.Colors = P
P.gold = P.highlight
P.silver = P.secondary
P.voidDark = P.bg
P.borderSubtle = P.line
P.crimson = P.negative
P.jade = P.positive
P.ember = P.warning
P.offWhite = P.text

-- "|cffRRGGBB" for a token or any color table. Kept per color, since tooltips
-- ask for these on every show.
local hexCache = setmetatable({}, { __mode = "k" })
function K.ColorHex(color)
	if type(color) == "string" then
		color = P[color]
	end
	local hex = hexCache[color]
	if not hex then
		hex = K.RGBToHex(color[1], color[2], color[3])
		hexCache[color] = hex
	end
	return hex
end

function K.ColorText(color, text)
	return K.ColorHex(color) .. text .. "|r"
end

-- The addon's full name, as the .toc and the About page write it. Plain for
-- text with a color of its own (a button, a key binding header), colored
-- everywhere else.
K.BrandName = "KkthnxUI Forever"
function K.BrandText()
	return K.ColorText("accent", "KkthnxUI") .. " " .. K.ColorText("forever", "Forever")
end

-- Class colors

-- The client's own colors, so a class has the shade players know. Mage must
-- stay cyan: a darker blue reads as Shaman and as the mana bar. The table below
-- holds Blizzard's published values, for a class RAID_CLASS_COLORS is missing.
local CLASS_FALLBACK = {
	DRUID = { 1.000, 0.486, 0.039 },
	HUNTER = { 0.667, 0.827, 0.447 },
	MAGE = { 0.247, 0.780, 0.922 },
	PALADIN = { 0.957, 0.549, 0.729 },
	PRIEST = { 1.000, 1.000, 1.000 },
	ROGUE = { 1.000, 0.957, 0.408 },
	SHAMAN = { 0.000, 0.439, 0.867 },
	WARLOCK = { 0.529, 0.533, 0.933 },
	WARRIOR = { 0.776, 0.608, 0.427 },
}

K.ClassColors = {}
do
	local live = _G.RAID_CLASS_COLORS
	for class, fallback in pairs(CLASS_FALLBACK) do
		local c = live and live[class]
		K.ClassColors[class] = c and { c.r, c.g, c.b } or fallback
	end
end

-- Game state colors

-- Colors that mean the same as one in the default UI keep Blizzard's hue, with
-- pure primaries softened so they do not glare on the dark bars. The power and
-- reaction colors in the config defaults do the same.

-- As Blizzard paints them: gold while casting, green while channeling, gray
-- when it cannot be interrupted, red when it fails or is interrupted.
K.CastColors = {
	cast = { 0.85, 0.65, 0.13 },
	channel = { 0.25, 0.72, 0.30 },
	noInterrupt = { 0.60, 0.60, 0.65 },
	fail = { 0.84, 0.27, 0.22 },
}

-- One color per point, from the hostile red to the friendly green of the
-- reaction palette, so a full bar reads as ready. Points past the fifth take
-- the last color.
K.ComboColors = {
	{ 0.84, 0.27, 0.22 },
	{ 0.86, 0.45, 0.12 },
	{ 0.93, 0.76, 0.15 },
	{ 0.62, 0.76, 0.26 },
	{ 0.25, 0.72, 0.30 },
}

-- For the nameplate totem badges and the totem row above the player frame.
K.TotemColors = {
	fire = { 0.95, 0.4, 0.18 },
	earth = { 0.72, 0.52, 0.28 },
	water = { 0.24, 0.56, 0.95 },
	air = { 0.62, 0.86, 0.95 },
}

-- Spell schools as bit masks, for scrolling combat text. Holy is a pale cream
-- so it does not read as the gold crit (highlight), and Fire a red flame so it
-- does not read as low health (warning).
K.SchoolColors = {
	[1] = P.text, -- Physical
	[2] = { 1.000, 0.941, 0.702 }, -- #FFF0B3 Holy
	[4] = { 1.000, 0.361, 0.200 }, -- #FF5C33 Fire
	[8] = { 0.396, 0.847, 0.435 }, -- #65D86F Nature
	[16] = { 0.451, 0.769, 1.000 }, -- #73C4FF Frost
	[32] = { 0.686, 0.435, 0.945 }, -- #AF6FF1 Shadow
	[64] = { 0.929, 0.447, 0.800 }, -- #ED72CC Arcane
}

-- An exact match, else the lowest set school that is not Physical, else
-- Physical. A secret or missing mask is Physical.
function K.SchoolColor(mask)
	local colors = K.SchoolColors
	if type(mask) ~= "number" or K.IsSecret(mask) then
		return colors[1]
	end
	if colors[mask] then
		return colors[mask]
	end
	local bit = 2
	while bit <= 64 do
		if math.floor(mask / bit) % 2 == 1 then
			return colors[bit]
		end
		bit = bit * 2
	end
	return colors[1]
end

-- r, g, b for a class file name ("MAGE"). White for an unknown or secret one.
function K.ClassColorRGB(class)
	local c = not K.IsSecret(class) and class and K.ClassColors[class]
	if c then
		return c[1], c[2], c[3]
	end
	return 1, 1, 1
end

-- "|cffRRGGBB" for a class file name, for text built with markup.
function K.ClassColorHex(class)
	local c = not K.IsSecret(class) and class and K.ClassColors[class]
	return c and K.ColorHex(c) or "|cffffffff"
end

-- An inline class picture for text, cut with Blizzard's CLASS_ICON_TCOORDS.
-- size 0 sizes it to the line's text. A class with no entry there gets the
-- round group finder icon, and an unknown one gives nil.
local CLASS_SHEET = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
-- Each picture has a frame painted around it, about 5 of its 64 pixels, which
-- turns muddy at text size. Cut a little past it, since a small icon is drawn
-- from a blurred copy that carries the frame further in.
local CLASS_ICON_CROP = 7
local classIconCache = {}

local function SheetPixel(v, crop)
	return floor(v * 256 + 0.5) + crop
end

function K.ClassIconMarkup(class, size)
	if type(class) ~= "string" or K.IsSecret(class) then
		return nil
	end
	size = size or 0
	local key = class .. ":" .. size
	local markup = classIconCache[key]
	if markup == nil then
		local coords = _G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[class]
		if coords then
			markup = format("|T%s:%d:%d:0:0:256:256:%d:%d:%d:%d|t", CLASS_SHEET, size, size, SheetPixel(coords[1], CLASS_ICON_CROP), SheetPixel(coords[2], -CLASS_ICON_CROP), SheetPixel(coords[3], CLASS_ICON_CROP), SheetPixel(coords[4], -CLASS_ICON_CROP))
		else
			local atlas = "groupfinder-icon-class-" .. class:lower()
			markup = (_G.C_Texture and _G.C_Texture.GetAtlasInfo(atlas)) and format("|A:%s:%d:%d|a", atlas, size, size) or false
		end
		classIconCache[key] = markup
	end
	return markup or nil
end

-- The same picture on a texture. Returns false when there is none for the
-- class.
function K.SetClassIcon(texture, class)
	if type(class) ~= "string" or K.IsSecret(class) then
		return false
	end
	local coords = _G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[class]
	if coords then
		local crop = CLASS_ICON_CROP / 256
		texture:SetTexture(CLASS_SHEET)
		texture:SetTexCoord(coords[1] + crop, coords[2] - crop, coords[3] + crop, coords[4] - crop)
		return true
	end
	local atlas = "groupfinder-icon-class-" .. class:lower()
	if _G.C_Texture and _G.C_Texture.GetAtlasInfo(atlas) then
		texture:SetAtlas(atlas)
		return true
	end
	return false
end

function K.ClassColorText(class, text)
	return K.ClassColorHex(class) .. text .. "|r"
end

-- The class file name for a localized class name ("Warlock" -> "WARLOCK"), as
-- the friends list and the who list give it. A class file passes through.
local classFileByName
function K.ClassFileFromName(name)
	if K.IsSecret(name) or not name then
		return nil
	end
	if K.ClassColors[name] then
		return name
	end
	if not classFileByName then
		classFileByName = {}
		for file, localized in pairs(_G.LOCALIZED_CLASS_NAMES_MALE or {}) do
			classFileByName[localized] = file
		end
		for file, localized in pairs(_G.LOCALIZED_CLASS_NAMES_FEMALE or {}) do
			classFileByName[localized] = file
		end
	end
	return classFileByName[name]
end

do
	local r, g, b = K.ClassColorRGB(K.Class)
	K.ClassColor = { r = r, g = g, b = b }
end
