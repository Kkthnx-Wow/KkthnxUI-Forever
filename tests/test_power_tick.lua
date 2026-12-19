-- The regen tick spark and the five second rule spark, driven by a fake clock
-- and the events the game sends. Forever refills mana and energy smoothly, so
-- the tick spark must stay away there, and still work if a real beat shows up.
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
local env = sandbox.env

local SECRET = setmetatable({}, { __tostring = function()
	return "<secret>"
end })
env.issecretvalue = function(v)
	return v == SECRET
end
K.IsSecret = env.issecretvalue
-- A class with mana. Warriors and rogues have no five second rule.
K.Class = "DRUID"

local power, powerType, token, dead, full = SECRET, 0, "MANA", false, false
local askedPower
env.Enum = { PowerType = { Mana = 0, Energy = 3 }, LuaCurveType = { Step = 1 } }
env.UnitPower = function()
	return power
end
env.UnitPowerType = function()
	return powerType, token
end
env.UnitIsDeadOrGhost = function()
	return dead
end
env.C_CurveUtil = { CreateCurve = function()
	return { SetType = function() end, AddPoint = function() end }
end }
-- The game runs the curve, so a full bar comes back as alpha 0.
env.UnitPowerPercent = function(_, asked)
	askedPower = asked
	return full and 0 or 1
end

-- Timers run on the fake clock.
local timers = {}
env.C_Timer.After = function(delay, fn)
	timers[#timers + 1] = { at = sandbox.clock + delay, fn = fn }
end
local function Advance(seconds)
	local stop = sandbox.clock + seconds
	while true do
		local nextIndex
		for i, timer in ipairs(timers) do
			if timer.at <= stop and (not nextIndex or timer.at < timers[nextIndex].at) then
				nextIndex = i
			end
		end
		if not nextIndex then
			break
		end
		local timer = table.remove(timers, nextIndex)
		sandbox.clock = timer.at
		timer.fn()
	end
	sandbox.clock = stop
end

local costs = {}
env.C_Spell = { GetSpellPowerCost = function(spellID)
	local cost = costs[spellID]
	return cost and { { type = 0, cost = cost, costPerSec = 0, requiredAuraID = 0 } } or nil
end }

K.oUF = { Tags = { Methods = {}, Events = {} }, colors = {}, AddElement = function() end }
sandbox:load("Modules/UnitFrames/Core.lua")
sandbox:load("Modules/UnitFrames/Elements/PowerTick.lua")
local Module = sandbox:module("UnitFrames")

local tick
local function Fresh(strip)
	timers = {}
	sandbox.clock = sandbox.clock + 100
	power, powerType, token, dead, full = SECRET, 0, "MANA", false, false
	costs = { [1] = 50, [2] = 0 }
	C.Unitframe.Player.PowerTick = true
	C.Unitframe.Player.FiveSecondRule = true
	local frame = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
	frame.Power = sandbox.newFrame(sandbox, "StatusBar", nil, frame)
	frame.Power:SetSize(200, 16)
	-- The fake frame answers any missing key, so no strip has to be said.
	frame.AdditionalPower = false
	if strip then
		frame.AdditionalPower = sandbox.newFrame(sandbox, "StatusBar", nil, frame)
		frame.AdditionalPower:SetSize(200, 4)
	end
	Module.Build.PowerTick(frame)
	tick = frame.Power.PowerTick
end
local function Send(event, ...)
	if tick.driver:IsEventRegistered(event) then
		tick.driver:GetScript("OnEvent")(tick.driver, event, "player", ...)
	end
end
-- One change in power, as the game reports it: the fast event always, the slow
-- one on top when asked.
local function Power(slow)
	Send("UNIT_POWER_FREQUENT", token)
	if slow then
		Send("UNIT_POWER_UPDATE", token)
	end
end
local function Frame()
	local onUpdate = tick.driver:GetScript("OnUpdate")
	if onUpdate then
		onUpdate(tick.driver, 0)
	end
end

-- ---------------------------------------------------------------------------
-- Smooth regen, as on Forever
-- ---------------------------------------------------------------------------
-- The fast event arrives every 0.1s. The slow one is throttled, and a throttle
-- near 2 seconds looks just like a tick.
local function Smooth(seconds)
	local seen = false
	for i = 1, seconds * 10 do
		Power(i % 20 == 0)
		Advance(0.1)
		seen = seen or tick.spark:IsShown()
	end
	return seen
end

Fresh()
check(not Smooth(20), "smooth mana regen never shows a tick spark")
-- Casting stops regen, and the gap that leaves must not bring the spark back.
Send("UNIT_SPELLCAST_SUCCEEDED", "cast", 1)
Power(true)
for _ = 1, 3 do
	Advance(1.8)
	Frame()
end
check(not Smooth(10), "nor does it come back after a cast")

Fresh()
powerType, token = 3, "ENERGY"
Send("UNIT_DISPLAYPOWER")
check(not Smooth(20), "smooth energy regen never shows a tick spark")
check(not tick.driver:IsEventRegistered("UNIT_POWER_FREQUENT"), "power updates are dropped once regen is known to be smooth")

-- ---------------------------------------------------------------------------
-- A real two second beat
-- ---------------------------------------------------------------------------
local function Tick()
	Power()
	Advance(0.3)
end
local function LockOn()
	for i = 1, 3 do
		Tick()
		if i < 3 then
			Advance(1.7)
		end
	end
end

Fresh()
Tick()
Advance(1.7)
Tick()
check(not tick.spark:IsShown(), "two gains are not a beat yet")
Advance(1.7)
Tick()
check(tick.spark:IsShown(), "three gains on the beat show the spark")

-- A potion between ticks does not move the beat.
local anchor = tick.lastTick
Advance(0.6)
Power()
Advance(0.3)
check(tick.lastTick == anchor, "a gain off the beat is ignored")

-- The rule takes the bar, off-beat gains during it change nothing, and the old
-- beat carries on when it ends.
Send("UNIT_SPELLCAST_SUCCEEDED", "cast", 1)
check(tick.rule.spark:IsShown() and not tick.spark:IsShown(), "the five second rule replaces the tick spark")
anchor = tick.lastTick
for _ = 1, 4 do
	Advance(0.7)
	local off = (sandbox.clock - anchor) % 2
	if off > 0.5 and off < 1.5 then
		Power()
	end
	Advance(0.3)
end
check((tick.lastTick - anchor) % 2 < 0.001, "gains during the rule do not move the beat")
Advance(1.5)
Frame()
check(tick.spark:IsShown() and not tick.rule.spark:IsShown(), "the tick spark is back after the rule")

dead = true
Send("PLAYER_DEAD")
check(not tick.spark:IsShown(), "no spark while dead")

-- Full bars: mana hides both sparks, energy keeps its beat for an opener.
Fresh()
LockOn()
full = true
Power()
check(tick.spark:GetAlpha() == 0, "the tick spark is hidden on full mana")
Fresh()
powerType, token = 3, "ENERGY"
Send("UNIT_DISPLAYPOWER")
LockOn()
full = true
Power()
check(tick.spark:IsShown() and tick.spark:GetAlpha() == 1, "the tick spark stays on full energy")

-- A totem that gives mana every two seconds while the rule runs is no beat.
Fresh()
for _ = 1, 6 do
	Send("UNIT_SPELLCAST_SUCCEEDED", "cast", 1)
	Advance(1)
	Power()
	Advance(1)
end
check(not tick.lastTick, "gains during the five second rule are not learnt as the beat")

-- ---------------------------------------------------------------------------
-- The five second rule
-- ---------------------------------------------------------------------------
Fresh()
Send("UNIT_SPELLCAST_SUCCEEDED", "a", 2)
check(not tick.rule.spark:IsShown(), "a spell without a mana cost does not start the rule")
Send("UNIT_SPELLCAST_SUCCEEDED", "b", 1)
check(tick.rule.spark:IsShown(), "a paid spell starts it")
Advance(3)
Send("UNIT_SPELLCAST_SUCCEEDED", "c", 1)
check(tick.ruleEnd == sandbox.clock + 5, "the next paid spell starts it over")
Advance(5.01)
Frame()
check(not tick.rule.spark:IsShown(), "it ends after five seconds")

-- Clearcasting is used up by the time the cast succeeds.
costs[1] = 0
Send("UNIT_SPELLCAST_SENT", "Target", "d", 1)
costs[1] = 50
Send("UNIT_SPELLCAST_START", "d", 1)
Send("UNIT_SPELLCAST_SUCCEEDED", "d", 1)
check(not tick.rule.spark:IsShown(), "a free cast does not start the rule")
-- And a cast that wins Clearcasting was still paid for.
Send("UNIT_SPELLCAST_SENT", "Target", "e", 1)
costs[1] = 0
Send("UNIT_SPELLCAST_SUCCEEDED", "e", 1)
check(tick.rule.spark:IsShown(), "a paid cast starts it even if the next one is free")

-- A channel fires two events as it starts, and its start may carry no cast GUID.
Fresh()
costs[1] = 0
Send("UNIT_SPELLCAST_SENT", "Target", "f", 1)
costs[1] = 50
Send("UNIT_SPELLCAST_CHANNEL_START", nil, 1)
Send("UNIT_SPELLCAST_SUCCEEDED", "f", 1)
check(not tick.rule.spark:IsShown(), "a free channel does not start the rule")
Send("UNIT_SPELLCAST_SENT", "Target", "g", 1)
Send("UNIT_SPELLCAST_CHANNEL_START", nil, 1)
Send("UNIT_SPELLCAST_SUCCEEDED", "g", 1)
check(tick.rule.spark:IsShown(), "a paid channel does")

for i = 1, 50 do
	Send("UNIT_SPELLCAST_SENT", "Target", "failed" .. i, 1)
end
local held = 0
for _ in pairs(tick.paid) do
	held = held + 1
end
check(held <= 10, "failed casts do not pile up, got " .. held)

-- A druid in cat form sees no mana countdown, and it is still right on the way out.
powerType, token = 3, "ENERGY"
Send("UNIT_DISPLAYPOWER")
check(not tick.rule.spark:IsShown(), "no rule spark on an energy bar")
Advance(1)
powerType, token = 0, "MANA"
Send("UNIT_DISPLAYPOWER")
check(tick.rule.spark:IsShown(), "the countdown carries on when mana is back")

-- With the mana strip there, the countdown moves to it in a form.
Fresh(true)
Send("UNIT_SPELLCAST_SUCCEEDED", "h", 1)
check(tick.rule.spark:IsShown() and not tick.stripRule.spark:IsShown(), "the countdown sits on the mana bar out of form")
Advance(1)
for _, form in ipairs({ { 3, "ENERGY" }, { 1, "RAGE" } }) do
	powerType, token = form[1], form[2]
	Send("UNIT_DISPLAYPOWER")
	Frame()
	check(tick.stripRule.spark:IsShown() and not tick.rule.spark:IsShown(), "the countdown sits on the strip with " .. token)
	check(askedPower == 0, "the strip hides by full mana, not full " .. token)
end
check(tick.stripRule.text:GetText() == "4.0", "the strip shows the time left, got " .. tostring(tick.stripRule.text:GetText()))
local points = tick.stripRule.spark.__points
check(math.abs(points[#points][4] - 40) < 0.001, "and the spark is a fifth of the way along")
powerType, token = 0, "MANA"
Send("UNIT_DISPLAYPOWER")
check(tick.rule.spark:IsShown() and not tick.stripRule.spark:IsShown(), "and goes back to the mana bar out of form")
powerType, token = 1, "RAGE"
Send("UNIT_DISPLAYPOWER")
Advance(4.01)
Frame()
check(not tick.stripRule.spark:IsShown() and not tick.stripRule.text:IsShown(), "it ends on the strip too")

-- Energy has a beat of its own to learn while mana regen is paused.
powerType, token = 3, "ENERGY"
Send("UNIT_DISPLAYPOWER")
Send("UNIT_SPELLCAST_SUCCEEDED", "i", 1)
Advance(0.3)
LockOn()
check(tick.stripRule.spark:IsShown() and tick.spark:IsShown(), "the energy tick and the mana countdown show side by side")
