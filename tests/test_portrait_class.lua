-- Class portraits (UnitFrames/Elements/Portrait.lua) show a class for players
-- only. NPCs and mobs have a class too, so oUF gave a warrior mob the warrior
-- icon; they now get their 2D face like the 2D style.

local env = sandbox.env

local SECRET = {}
local unit = { player = true, class = "WARRIOR" }
env.UnitIsPlayer = function()
	return unit.player
end
env.UnitClass = function()
	return "Warrior", unit.class
end

local K = sandbox:loadCore()
sandbox:setupConfig({})
K.CreateBorder = function() end
K.CreateBackground = function() end
K.IsSecret = function(v)
	return v == SECRET
end
sandbox:load("Modules/UnitFrames/Core.lua")
sandbox:load("Modules/UnitFrames/Elements/Portrait.lua")
local Module = sandbox:module("UnitFrames")
local C = env.KkthnxUI[2]
C.Unitframe.Portrait = true
C.Unitframe.PortraitPosition = "Beside"

local function Build(style)
	local frame = env.CreateFrame("Button", nil, env.UIParent)
	frame.__unit = "target"
	Module.Build.Portrait(frame, "left", nil, style)
	return frame.Portrait
end

-- The game's class icon style.
local icon = Build("Class")
check(type(icon.PreUpdate) == "function", "the class style checks the unit before each update")
icon:PreUpdate("target")
check(icon.showClass == true, "a player shows the class icon")
unit.player = false
icon:PreUpdate("target")
check(icon.showClass == false, "an NPC shows its face")
unit.player = SECRET
icon:PreUpdate("target")
check(icon.showClass == false, "a secret answer shows the face")

-- The painted class icon style swaps art only for players.
local painted = Build("ClassArt")
local textures, crops = {}, 0
rawset(painted, "SetTexture", function(_, file)
	textures[#textures + 1] = file
end)
rawset(painted, "SetTexCoord", function(_, a)
	if a == 0.15 then
		crops = crops + 1
	end
end)
rawset(painted, "GetAtlas", function() end)

unit.player = true
painted:PreUpdate("target")
painted:PostUpdate("target", true)
check(#textures == 1 and textures[1]:find("ClassIcons", 1, true), "a player gets the painted class icon")
check(crops == 0, "the painted icon is not cropped like a face")

unit.player = false
painted:PreUpdate("target")
painted:PostUpdate("target", true)
check(#textures == 1, "an NPC gets no painted class icon")
check(crops == 1, "an NPC's face is cropped like the 2D style")

-- Class Icons for Players Only turned off: every unit with a class gets one.
C.Unitframe.ClassIconPlayersOnly = false
unit.player = false
icon:PreUpdate("target")
check(icon.showClass == true, "with the option off an NPC shows its class icon")
C.Unitframe.ClassIconPlayersOnly = true

-- The 2D style has no class check at all.
local face = Build("2D")
check(rawget(face, "PreUpdate") == nil and not rawget(face, "showClass"), "the 2D style never shows a class")

-- The crayon style is the painted one with the other sheet.
unit.player = true
local crayon = Build("ClassCrayon")
local drawn, coord
rawset(crayon, "SetTexture", function(_, file)
	drawn = file
end)
rawset(crayon, "SetTexCoord", function(_, a)
	coord = a
end)
rawset(crayon, "GetAtlas", function() end)
check(type(rawget(crayon, "PreUpdate")) == "function", "the crayon style checks the unit before each update")
crayon:PreUpdate("target")
crayon:PostUpdate("target", true)
check(drawn and drawn:find("ClassIconsCrayon.tga", 1, true), "a player gets the crayon class icon")
check(coord and coord ~= 0.15, "the crayon icon is cut from its cell, not cropped like a face")
check(textures[1]:find("ClassIcons.tga", 1, true), "the painted style keeps its own sheet")

drawn, coord = nil, nil
unit.player = false
crayon:PreUpdate("target")
crayon:PostUpdate("target", true)
check(drawn == nil and coord == 0.15, "an NPC shows its face in the crayon style")
