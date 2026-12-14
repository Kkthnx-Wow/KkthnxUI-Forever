--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/BlizzardFonts.lua
	Purpose:
		With General > Use Font in Blizzard Windows on, Blizzard's own windows
		(quest log, mail, character sheet, tooltips, zone text ...) take the font
		picked under General > Font, so they match the rest of the UI.

		Only the typeface changes. Every font object keeps the size and outline
		Blizzard gave it, so its frames still fit their text. And only font
		objects drawn in the game's standard font are touched: the number, chat,
		damage and title fonts use other faces and stay as they are, as do other
		addons' fonts. The base font globals (STANDARD_TEXT_FONT and the like)
		are never written, since Blizzard's secure code reads them.

		Font objects are found by walking the globals once at login, and again
		after a Blizzard addon loads, since those can bring font objects of their
		own. Off, or with the game font picked, this does nothing.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local _G = _G
local gsub = string.gsub
local lower = string.lower
local next = next
local pcall = pcall
local setmetatable = setmetatable
local type = type

local done = setmetatable({}, { __mode = "k" }) -- font objects already swapped
-- Tables already found not to be fonts, so later scans skip them too.
local notFont = setmetatable({}, { __mode = "k" })
local face -- the font file to use, nil when there is nothing to do

-- Font paths compare without case, and with either slash.
local function Path(file)
	return (gsub(lower(file), "/", "\\"))
end

local function Face()
	if not (C.General and C.General.BlizzardFonts) then
		return nil
	end
	local standard = _G.STANDARD_TEXT_FONT
	local chosen = K.GetFont(C.General.Font)
	if not (standard and chosen) or Path(chosen) == Path(standard) then
		return nil
	end
	return chosen
end

-- Some global tables throw on an unknown key, so the whole test is guarded.
local function CheckFont(value)
	return type(value.GetObjectType) == "function" and type(value.GetFont) == "function" and value:GetObjectType() == "Font"
end

local function IsFont(value)
	if type(value) ~= "table" or notFont[value] then
		return false
	end
	local ok, font = pcall(CheckFont, value)
	if ok and font then
		return true
	end
	notFont[value] = true
	return false
end

local function Swap(font, standard)
	local ok, file, size, flags = pcall(font.GetFont, font)
	if ok and type(file) == "string" and size and Path(file) == standard then
		font:SetFont(face, size, flags or "")
	end
	-- Checked once either way: a font in another face stays in it.
	done[font] = true
end

-- One pass over the globals, swapping every standard-face font not seen yet.
-- Returns how many fonts it looked at, for the test.
local function Scan()
	if not face then
		return 0
	end
	local standard = Path(_G.STANDARD_TEXT_FONT)
	local seen = 0
	for _, value in next, _G do
		if not done[value] and IsFont(value) then
			Swap(value, standard)
			seen = seen + 1
		end
	end
	return seen
end
K.ScanBlizzardFonts = Scan

-- Blizzard addons arrive in bursts, so one scan on the next frame covers them all.
local function OnAddonLoaded(_, _, name)
	if face and type(name) == "string" and name:find("^Blizzard_") then
		K.Coalesce("BlizzardFonts.Scan", 0, Scan)
	end
end

function K.SetupBlizzardFonts(module)
	face = Face()
	if not face then
		return
	end
	Scan()
	module:RegisterEvent("ADDON_LOADED", OnAddonLoaded)
end
