-- Move Blizzard Windows: dragging, Ctrl + wheel sizing and the Shift + right
-- click reset, on windows that have a place on the screen.

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Misc.MoveFrames = true
C.Misc.MoveFramesScale = true
C.Misc.MoveFramesWorldMap = false

local env = sandbox.env
local UIParent = env.UIParent
local function near(a, b)
	return math.abs(a - b) < 1e-6
end
-- The module keeps its own references, so these go in before it loads.
local shift, ctrl = false, false
env.IsShiftKeyDown = function()
	return shift
end
env.IsControlKeyDown = function()
	return ctrl
end

-- Left and top follow from the anchor and the scale, as in the game. A drag
-- leaves the window anchored by its top left corner to the screen's.
local SCREEN = 768
local function placed(name)
	local f = sandbox.newFrame(sandbox, "Frame", name, UIParent)
	local scale, anchor = 1, nil
	f.GetScale = function()
		return scale
	end
	f.SetScale = function(_, value)
		scale = value
	end
	f.GetEffectiveScale = f.GetScale
	f.ClearAllPoints = function()
		anchor = nil
	end
	f.SetPoint = function(_, ...)
		anchor = { ... }
	end
	f.GetPoint = function()
		if anchor then
			return unpack(anchor)
		end
	end
	f.GetLeft = function()
		return anchor[4]
	end
	f.GetTop = function()
		return anchor[3] == "TOPLEFT" and SCREEN / scale + anchor[5] or anchor[5]
	end
	f.StartMoving = function() end
	f.StopMovingOrSizing = function() end
	f.SetUserPlaced = function() end
	f.IsProtected = function()
		return false
	end
	f.GetObjectType = function()
		return "Frame"
	end
	env[name] = f
	return f
end

local function run(frame, script, ...)
	frame:GetScript(script)(frame, ...)
end
local function drag(frame, left, top)
	run(frame, "OnMouseDown", "LeftButton")
	frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left, top)
	run(frame, "OnMouseUp", "LeftButton")
end
local function reset(frame)
	shift = true
	run(frame, "OnMouseDown", "RightButton")
	shift = false
end

local mail, character = placed("MailFrame"), placed("CharacterFrame")
local function tab(name, parent)
	local f = placed(name)
	f.GetParent = function()
		return parent
	end
	return f
end
local skills = tab("SkillsFrame", character)
local tabs = { PVPRankFrame = character, StatisticsFrame = character }
for name, parent in pairs({ InspectPVPFrame = "InspectFrame", InspectGuildFrame = "InspectFrame", LFGBrowseFrame = "LFGParentFrame", LFGListingFrame = "LFGParentFrame", LFGWhoListFrame = "LFGParentFrame" }) do
	tabs[name] = rawget(env, parent .. "Placed") or placed(parent)
	env[parent .. "Placed"] = tabs[name]
end
for name, parent in pairs(tabs) do
	tab(name, parent)
end

sandbox:load("Modules/Misc/MoveFrames.lua")
local M = sandbox:module("MoveFrames")
M:OnEnable()

local function wheel(frame, delta)
	ctrl = true
	sandbox:fire("MODIFIER_STATE_CHANGED", "LCTRL", 1)
	run(frame, "OnMouseWheel", delta)
	ctrl = false
	sandbox:fire("MODIFIER_STATE_CHANGED", "LCTRL", 0)
end
local function blizzard(frame, left)
	frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left / frame:GetScale(), -116 / frame:GetScale())
end
-- Where a window sits on the screen, whatever its scale.
local function screenLeft(frame)
	return frame:GetLeft() * frame:GetScale()
end
local function screenTop(frame)
	return frame:GetTop() * frame:GetScale()
end

-- Reset after dragging
blizzard(mail, 16)
drag(mail, 200, -300)
check(near(mail:GetLeft(), 200) and near(mail:GetTop(), SCREEN - 300), "a dragged window stays where it was dropped")
reset(mail)
check(mail:GetLeft() == 16 and mail:GetTop() == SCREEN - 116, "reset after one drag returns to the game's place")

drag(mail, 200, -300)
drag(mail, 500, -50)
reset(mail)
check(mail:GetLeft() == 16 and mail:GetTop() == SCREEN - 116, "reset after two drags returns to the game's place, not the first drop")

drag(mail, 200, -300)
blizzard(mail, 700)
reset(mail)
check(mail:GetLeft() == 700, "reset leaves a window the game has placed again where it is")

-- Reset after sizing
blizzard(mail, 16)
wheel(mail, -1)
wheel(mail, -1)
check(near(mail:GetScale(), 0.9) and near(screenLeft(mail), 16), "sizing keeps the top left corner")
reset(mail)
check(mail:GetScale() == 1 and near(screenLeft(mail), 16) and near(screenTop(mail), SCREEN - 116), "reset gives the size back, in the game's place")

wheel(mail, -1)
wheel(mail, -1)
blizzard(mail, 360)
reset(mail)
check(mail:GetScale() == 1 and near(screenLeft(mail), 360), "reset after the game placed the sized window keeps its corner")

-- Tabs that cover their window
blizzard(character, 16)
run(skills, "OnMouseDown", "LeftButton")
character:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 300, -200)
run(skills, "OnMouseUp", "LeftButton")
check(near(character:GetLeft(), 300), "the skills tab moves the character window")
for name in pairs(tabs) do
	check(env[name]:GetScript("OnMouseDown") ~= nil, name .. " takes the drag for its window")
end

-- A tab that closes mid drag never sees the button come up
local stopped = 0
character.StopMovingOrSizing = function()
	stopped = stopped + 1
end
run(skills, "OnMouseDown", "LeftButton")
if skills:GetScript("OnHide") then
	run(skills, "OnHide")
end
check(stopped == 1, "a tab that closes mid drag lets the window go")
