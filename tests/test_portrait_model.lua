-- 3D portraits (UnitFrames/Elements/Portrait.lua). Every model reload blanks the
-- box for a frame or two, and some units fire model events about 30 times a
-- second, so the model is only reloaded when it has to be:
--   * a different unit, or one going offline or out of sight, loads at once;
--   * the first model event within 2 s of a load reloads at once (the model may
--     not have been ready when it loaded, and stays blank until loaded again);
--   * after that a burst of model events reloads once it has been quiet for
--     0.5 s, or after 3 s at most, so a unit that never goes quiet still shows
--     a real change and a blank model still recovers;
--   * on oUF's timer (eventless units such as target of target) only a change
--     of unit or of visibility reloads, as in oUF;
--   * those units hear everybody's model events, and only their own count.

local env = sandbox.env

-- Timers run when the test moves the clock past them.
local timers = {}
env.C_Timer.NewTimer = function(delay, fn)
	local t = { due = sandbox.clock + delay, fn = fn }
	timers[#timers + 1] = t
	return t
end
local function pending()
	local n = 0
	for _, t in ipairs(timers) do
		if not t.ran then
			n = n + 1
		end
	end
	return n
end
-- Move the clock forward in small steps, running timers as they come due, and
-- call each(step) at every step (to send events along the way).
local function advance(seconds, each)
	local step = 0.1
	local steps = math.floor(seconds / step + 0.5)
	for i = 1, steps do
		sandbox.clock = sandbox.clock + step
		if each then
			each(i)
		end
		-- Only timers made before this step, so one made now waits for the next.
		for n = 1, #timers do
			local t = timers[n]
			if not t.ran and t.due <= sandbox.clock + 1e-9 then
				t.ran = true
				t.fn()
			end
		end
	end
end

local unit = { guid = "Player-1", connected = true, visible = true }
local guids
env.UnitGUID = function(u)
	if guids then
		return guids[u]
	end
	return unit.guid
end
local answer
env.UnitIsUnit = function()
	return answer
end
env.UnitIsConnected = function()
	return unit.connected
end
env.UnitIsVisible = function()
	return unit.visible
end

local K = sandbox:loadCore()
sandbox:setupConfig({})
K.CreateBorder = function() end
K.CreateBackground = function() end
-- Secret values are stood in for by one table.
local SECRET = {}
K.IsSecret = function(v)
	return v == SECRET
end
sandbox:load("Modules/UnitFrames/Core.lua")
sandbox:load("Modules/UnitFrames/Elements/Portrait.lua")
local Module = sandbox:module("UnitFrames")
local C = env.KkthnxUI[2]
C.Unitframe.Portrait = true
C.Unitframe.PortraitPosition = "Beside"

local frame = env.CreateFrame("Button", nil, env.UIParent)
frame.__unit = "target"
Module.Build.Portrait(frame, "left", nil, "3D")
local portrait = frame.Portrait
check(portrait and type(portrait.Override) == "function", "3D portraits get the settled update")

local loads, marks, shown = 0, 0, true
rawset(portrait, "SetUnit", function()
	loads = loads + 1
end)
rawset(portrait, "SetModel", function()
	marks = marks + 1
end)
rawset(portrait, "IsVisible", function()
	return shown
end)
for _, name in ipairs({ "ClearModel", "SetCamDistanceScale", "SetPortraitZoom", "SetPosition" }) do
	rawset(portrait, name, function() end)
end

local function update(event)
	portrait.Override(frame, event)
end
local function storm()
	update("UNIT_MODEL_CHANGED")
	update("UNIT_PORTRAIT_UPDATE")
end

-- A new target loads once.
update("PLAYER_TARGET_CHANGED")
check(loads == 1, "a new unit loads at once")

-- The first model event soon after is the model becoming ready: one reload.
update("UNIT_MODEL_CHANGED")
check(loads == 2, "the first model event after a load reloads at once")

-- A short burst reloads once, half a second after it stops, with one timer.
for _ = 1, 30 do
	storm()
end
check(loads == 2, "a burst does not reload while it lasts")
check(pending() == 1, "a burst keeps one timer, not one per event")
advance(0.6)
check(loads == 3, "the burst reloads once it has been quiet")

-- A storm that never stops still reloads, at most every 3 s.
sandbox.clock = sandbox.clock + 5
local before = loads
advance(9, function()
	storm()
end)
local storms = loads - before
check(storms >= 2 and storms <= 3, "a never-ending storm reloads every 3 s (got " .. storms .. ")")

-- oUF's timer on an eventless unit: same unit, nothing; a new one loads.
sandbox.clock = sandbox.clock + 5
advance(1)
before = loads
update("OnUpdate")
check(loads == before, "the timer leaves the same unit alone")
unit.guid = "Player-2"
update("OnUpdate")
check(loads == before + 1, "the timer loads a different unit at once")

-- A secret GUID: oUF's timer treats it as no change, and model events are
-- still held back instead of reloading every time.
unit.guid = SECRET
update("OnUpdate")
check(loads == before + 1, "a secret GUID on the timer is no change")
sandbox.clock = sandbox.clock + 5
for _ = 1, 30 do
	storm()
end
check(loads == before + 1, "model events with a secret GUID are held back")
advance(0.6)
check(loads == before + 2, "and reload once")
unit.guid = "Player-2"

-- Out of sight shows the question mark at once, and its model events do
-- nothing; back in sight loads the unit.
unit.visible = false
update("UNIT_MODEL_CHANGED")
check(marks == 1, "a unit out of sight shows the question mark")
before = loads
sandbox.clock = sandbox.clock + 5
storm()
advance(1)
check(marks == 1 and loads == before, "the question mark is not reloaded")
unit.visible = true
update("OnUpdate")
check(loads == before + 1, "a unit back in sight loads at once")

-- A burst that ends after the frame lost its unit, or while it is hidden,
-- does nothing.
sandbox.clock = sandbox.clock + 5
before = loads
storm()
frame.__unit = nil
advance(1)
check(loads == before, "a burst ending with no unit does not load")
frame.__unit = "target"
storm()
shown = false
advance(1)
check(loads == before, "a burst ending while hidden does not load")
shown = true

-- A burst overtaken by a new unit: the new unit loads, the burst does not add
-- a second load.
sandbox.clock = sandbox.clock + 5
storm()
unit.guid = "Player-3"
update("PLAYER_TARGET_CHANGED")
before = loads
advance(1)
check(loads == before, "a burst overtaken by a new load does not reload again")

-- Target of target has no events of its own, so it hears the model events of
-- every unit. The game compares some pairs of units, answers with a secret for
-- others and with nothing for the rest.
local polled = env.CreateFrame("Button", nil, env.UIParent)
polled.__unit = "targettarget"
polled.IsEventless = function()
	return true
end
Module.Build.Portrait(polled, "left", nil, "3D")
for _, name in ipairs({ "ClearModel", "SetCamDistanceScale", "SetPortraitZoom", "SetPosition" }) do
	rawset(polled.Portrait, name, function() end)
end
loads = 0
rawset(polled.Portrait, "SetUnit", function()
	loads = loads + 1
end)
rawset(polled.Portrait, "IsVisible", function()
	return true
end)
guids = { targettarget = "Creature-1", nameplate7 = "Creature-7", nameplate1 = "Creature-1" }
local function event(u)
	polled.Portrait.Override(polled, "UNIT_MODEL_CHANGED", u)
end
local function quiet()
	advance(10)
	loads = 0
end

polled.Portrait.Override(polled, "OnUpdate")
check(loads == 1, "target of target loads at once")
quiet()

-- The game says it is someone else.
answer = false
advance(9, function()
	event("nameplate7")
end)
check(loads == 0, "another unit's model events do not reload target of target (got " .. loads .. ")")

-- The game says nothing, the GUIDs do.
answer = nil
advance(9, function()
	event("nameplate7")
end)
check(loads == 0, "nor when only the GUIDs tell them apart (got " .. loads .. ")")
event("nameplate1")
advance(1)
check(loads == 1, "its own model event under another name still reloads")
quiet()
answer = true
event("nameplate7")
advance(1)
check(loads == 1, "so does one the game says is the same unit")
quiet()

-- Nobody can tell: in a dungeon the answer and the GUIDs are secret.
answer = SECRET
guids.targettarget, guids.nameplate7 = SECRET, SECRET
advance(9, function()
	event("nameplate7")
end)
check(loads == 0, "events nobody can place do not reload a model that had its time (got " .. loads .. ")")
-- Right after a load they may be the sign that the model is ready.
polled.Portrait.Override(polled, "ForceUpdate", "targettarget")
loads = 0
event("nameplate7")
check(loads == 1, "right after a load such an event reloads, the model may have been blank")
advance(30, function()
	event("nameplate7")
end)
check(loads <= 2, "and then it is left alone (got " .. loads .. ")")
-- The target turning to somebody else (see test_polled_refresh.lua).
quiet()
polled.Portrait.Override(polled, "UNIT_TARGET")
check(loads == 1, "a new target's target loads at once, secret or not")

-- 2D portraits keep oUF's own update.
local flat = env.CreateFrame("Button", nil, env.UIParent)
Module.Build.Portrait(flat, "left", nil, "2D")
check(flat.Portrait and rawget(flat.Portrait, "Override") == nil, "2D portraits are left to oUF")

check(#sandbox.errors == 0, "no errors")
