-- Combat text engine (CombatText/Engine.lua): three areas share one pool of
-- text lines and one OnUpdate. Covers the line cap per area, expiry, crits, the
-- motion styles, stopping and live fonts.

local env = sandbox.env
env.GetCVar = function()
	return "0"
end
env.SetCVar = function()
	return true
end

sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/CombatText/Core.lua")
-- The sandbox's SetFrameStrata does nothing, so the area frames record theirs.
local strata = {}
local createFrame = env.CreateFrame
env.CreateFrame = function(kind, name, ...)
	local frame = createFrame(kind, name, ...)
	if name then
		frame.SetFrameStrata = function(_, value)
			strata[name] = value
		end
	end
	return frame
end

sandbox:load("Modules/CombatText/Engine.lua")
local Module = sandbox:module("CombatText")
local C = env.KkthnxUI[2]
local K = env.KkthnxUI[1]

C.CombatText.Enable = true
Module:Apply()

local Areas = Module.Areas
-- The areas draw above the options window (HIGH), so Test lines show over it.
check(strata.KKUI_CombatTextIncoming == "DIALOG", "areas draw above the options window, got " .. tostring(strata.KKUI_CombatTextIncoming))
check(Areas and Areas.Incoming and Areas.Outgoing and Areas.Alerts, "three areas built")
check(Module.driver ~= nil, "one driver frame")
check(Module.driver.__shown == false, "driver idle before any text")

-- Building twice reuses the same areas.
local incoming = Areas.Incoming
Module:BuildAreas()
check(Module.Areas.Incoming == incoming, "BuildAreas is idempotent")

local function tick(dt)
	sandbox.clock = sandbox.clock + dt
	local onUpdate = Module.driver.__scripts.OnUpdate
	if Module.driver.__shown and onUpdate then
		onUpdate(Module.driver, dt)
	end
end

local function point(holder)
	local _, _, _, x, y = holder:GetPoint(1)
	return x, y
end

local function msg(n, crit)
	return { fmt = "%s", value = n, color = K.Colors.text, crit = crit }
end

-- Spawning shows the driver.
Module:Spawn("Incoming", msg(1))
check(#Areas.Incoming.active == 1, "spawn adds one live line")
check(Module.driver.__shown == true, "spawn shows the driver")
check(Areas.Incoming.active[1].msg.value == 1, "holder keeps its msg")

-- A plain text message uses SetText.
Module:Spawn("Alerts", { text = "Ready", color = K.Colors.accent })
check(Areas.Alerts.active[1].text:GetText() == "Ready", "plain text goes through SetText")

-- Expiry recycles lines and idles the driver.
tick(3)
check(#Areas.Incoming.active == 0 and #Areas.Alerts.active == 0, "everything expired after 3 s")
check(Module.driver.__shown == false, "driver hidden once idle")

-- A thirteenth line pushes the oldest out with a short fade, not a blink.
for i = 1, 12 do
	Module:Spawn("Outgoing", msg(i))
end
tick(0.1)
local oldest = Areas.Outgoing.active[1]
check(oldest:GetAlpha() == 1, "oldest line fully shown before the cap")
Module:Spawn("Outgoing", msg(13))
check(Areas.Outgoing.active[1] == oldest and oldest.__shown == true, "evicted line stays on screen to fade")
tick(0.1)
check(oldest:GetAlpha() > 0 and oldest:GetAlpha() < 1, "evicted line fades, alpha " .. oldest:GetAlpha())
tick(0.15)
check(oldest.msg == nil and oldest.__shown == false, "evicted line recycled once faded")
check(#Areas.Outgoing.active == 12, "twelve left after the fade, got " .. #Areas.Outgoing.active)
tick(3)
check(#Areas.Outgoing.active == 0, "cap check cleared")

-- 50 in one frame: twelve lines stay, a few more fade out, the pool is bounded.
for i = 1, 50 do
	Module:Spawn("Outgoing", msg(i))
end
check(#Areas.Outgoing.active <= 16, "live lines bounded at 16, got " .. #Areas.Outgoing.active)
check(Areas.Outgoing.active[#Areas.Outgoing.active].msg.value == 50, "newest live line is the last spawn")
local holders = {}
for _, h in ipairs(Areas.Outgoing.active) do
	holders[h] = true
end
local distinct = 0
for _ in pairs(holders) do
	distinct = distinct + 1
end
check(distinct == #Areas.Outgoing.active, "no holder is live twice")
check(#Areas.Outgoing.pool + #Areas.Outgoing.active <= 16, "pool never grows past the hard ceiling")
-- A burst fans out: the lines spawned together do not all sit on one spot.
tick(0.3)
check(#Areas.Outgoing.active == 12, "evicted lines gone after their fade, got " .. #Areas.Outgoing.active)
check(Areas.Outgoing.active[1].msg.value == 39, "oldest live line is the 39th spawn")
local spots = {}
local spread = 0
for _, h in ipairs(Areas.Outgoing.active) do
	local x, y = point(h)
	local key = string.format("%.1f:%.1f", x, y)
	if not spots[key] then
		spots[key] = true
		spread = spread + 1
	end
end
check(spread > 1, "a burst fans out")
tick(3)
check(#Areas.Outgoing.active == 0 and Module.driver.__shown == false, "burst cleared")

-- Hits 0.1 s apart (a fast weapon, two spells) do not smear into one spot: at
-- any moment the two lines sit at least a font size apart, sideways or up.
for _, size in ipairs({ 18, 30 }) do
	C.CombatText.FontSize = size
	C.CombatText.OutgoingStyle = "STRAIGHT"
	Module:RefreshAreas()
	Module:Spawn("Outgoing", msg(1))
	local first = Areas.Outgoing.active[1]
	tick(0.1)
	Module:Spawn("Outgoing", msg(2))
	local second = Areas.Outgoing.active[2]
	tick(0.05)
	local fx, fy = point(first)
	local sx, sy = point(second)
	local dx, dy = math.abs(fx - sx), math.abs(fy - sy)
	check(dx >= size or dy >= size, "size " .. size .. ": lines 0.1 s apart sit apart, dx " .. dx .. " dy " .. dy)
	-- A line that has risen well clear lets the next one start back in the middle.
	tick(1)
	Module:Spawn("Outgoing", msg(3))
	check(Areas.Outgoing.active[#Areas.Outgoing.active].ox == 0, "size " .. size .. ": clear of the last line, back to the centre slot")
	tick(3)
end
C.CombatText.FontSize = 18
Module:RefreshAreas()

-- A hit after a crit never catches up with it, although the crit lives longer.
-- Six lines in one frame each get room for a five character number.
local function apart(one, two, size)
	local ax, ay = point(one)
	local bx, by = point(two)
	return math.abs(ax - bx) >= 2.5 * size or math.abs(ay - by) >= size
end
for _, style in ipairs({ "STRAIGHT", "ARC" }) do
	C.CombatText.OutgoingStyle = style
	Module:RefreshAreas()
	for _, wait in ipairs({ 0.05, 0.1, 0.2, 0.25, 0.3, 0.4, 0.6 }) do
		Module:Spawn("Outgoing", msg(1, true))
		local crit = Areas.Outgoing.active[1]
		tick(wait)
		Module:Spawn("Outgoing", msg(2))
		local hit = Areas.Outgoing.active[2]
		local clear = true
		for _ = 1, 50 do
			tick(0.03)
			clear = clear and apart(crit, hit, 18)
		end
		check(clear, style .. ": a hit " .. wait .. " s after a crit stays clear of it")
		tick(3)
	end
	for i = 1, 6 do
		Module:Spawn("Outgoing", msg(i))
	end
	tick(0.5)
	local live, clear = Areas.Outgoing.active, true
	for i = 1, 6 do
		for j = i + 1, 6 do
			clear = clear and apart(live[i], live[j], 18)
		end
	end
	check(clear, style .. ": six lines in one frame do not overlap")
	tick(3)
end

-- A used line comes back clean: size, scale, color, icon and fade.
Module:Spawn("Outgoing", { fmt = "%s", value = 1, color = K.Colors.negative, icon = 135274, crit = true })
local used = Areas.Outgoing.active[1]
tick(3)
Module:Spawn("Outgoing", msg(2))
check(Areas.Outgoing.active[1] == used, "the line is used again")
check(used.size == 18 and used.content:GetScale() == 1 and not used.icon:IsShown() and not used.cut, "without the old size, punch, icon or fade")
tick(3)

-- A crit lives longer and pows.
C.CombatText.IncomingStyle = "STRAIGHT"
Module:RefreshAreas()
Module:Spawn("Incoming", msg(1, true))
Module:Spawn("Incoming", msg(2))
local crit = Areas.Incoming.active[1]
check(crit.msg.crit == true, "crit holder first")
check(crit.content:GetScale() > 1, "crit pows right after spawn")
check(Areas.Incoming.active[2].content:GetScale() == 1, "plain hit has no pow")
tick(0.3)
check(crit.content:GetScale() == 1, "pow settles after its time")
tick(1.9)
check(#Areas.Incoming.active == 1 and Areas.Incoming.active[1] == crit, "after 2.2 s only the crit is left")
check(crit:GetAlpha() < 1, "crit is fading in its last third")
tick(1)
check(#Areas.Incoming.active == 0, "crit gone after its life")

-- Each style moves its line.
for _, style in ipairs({ "ARC", "STRAIGHT" }) do
	C.CombatText.IncomingStyle = style
	Module:RefreshAreas()
	check(Areas.Incoming.style == style, style .. " style read from config")
	Module:Spawn("Incoming", msg(1))
	local h = Areas.Incoming.active[1]
	tick(0.1)
	local x1, y1 = point(h)
	tick(0.9)
	local x2, y2 = point(h)
	check(y2 > y1, style .. " rises")
	if style == "ARC" then
		check(x2 < x1, "incoming arc drifts left, away from the character")
	else
		check(x2 == x1, "straight stays in its column")
	end
	tick(3)
end

C.CombatText.OutgoingStyle = "ARC"
Module:RefreshAreas()
Module:Spawn("Outgoing", msg(1))
local out = Areas.Outgoing.active[1]
tick(0.1)
local ox1 = point(out)
tick(0.9)
local ox2 = point(out)
check(ox2 > ox1, "outgoing arc drifts right")
tick(3)

C.CombatText.IncomingStyle = "STATIC"
Module:RefreshAreas()
Module:Spawn("Incoming", msg(1))
local older = Areas.Incoming.active[1]
tick(0.3)
local sx1, sy1 = point(older)
tick(0.3)
local sx2, sy2 = point(older)
check(sx1 == sx2 and sy1 == sy2, "static line stays put over time")
Module:Spawn("Incoming", msg(2))
local newer = Areas.Incoming.active[2]
tick(0.3)
local nx, ny = point(newer)
local px, py = point(older)
check(py > ny, "newer static line sits below the older one")
check(py > sy1, "older static line pushed up")
tick(0.3)
local qx, qy = point(older)
check(qx == px and qy == py, "pushed line then stays put")
tick(3)

-- Fonts change live.
for i = 1, 5 do
	Module:Spawn("Incoming", msg(i, i == 3))
	Module:Spawn("Outgoing", { fmt = "%s", value = i, color = K.Colors.text, icon = 135274 })
end
-- A line with an icon is centered as a whole: the text moves right by half the
-- icon and its gap.
local function textX(holder)
	local _, _, _, x = holder.text:GetPoint(1)
	return x
end
local withIcon = Areas.Outgoing.active[1]
check(withIcon.text:GetNumPoints() == 1, "text has one anchor")
check(textX(withIcon) > 0 and textX(withIcon) == (withIcon.size + 4) / 2, "text shifted by half the icon and gap")
check(textX(Areas.Incoming.active[1]) == 0, "a line without an icon stays centred")
C.CombatText.FontSize = 26
C.CombatText.Icons = false
Module:RefreshAreas()
check(#sandbox.errors == 0, "re-font with text on screen raises no errors")
check(Areas.Outgoing.active[1].icon.__shown == false, "icons hidden when the option is off")
check(textX(Areas.Outgoing.active[1]) == 0, "text back in the middle with icons off")
for i, h in ipairs(Areas.Incoming.active) do
	local want = h.crit and 39 or 26
	check(h.size == want, "live line " .. i .. " re-sized to " .. want)
end
C.CombatText.Icons = true
Module:RefreshAreas()
check(Areas.Outgoing.active[1].icon.__shown == true, "icons back when the option is on")
check(textX(Areas.Outgoing.active[1]) == (26 + 4) / 2, "icon shift follows the new size")

-- A secret amount only ever reaches SetFormattedText.
local function boom()
	error("secret value touched")
end
local secret = setmetatable({}, { __concat = boom, __lt = boom, __le = boom, __add = boom, __sub = boom, __tostring = boom, __len = boom, __index = boom })
Module:Spawn("Incoming", { fmt = "-%s", value = secret, color = K.Colors.negative, crit = true })
tick(0.1)
tick(3)
check(#sandbox.errors == 0, "secret value passes through the engine")

-- Stopping clears the lines.
C.CombatText.Enable = false
Module:Apply()
check(#Areas.Incoming.active == 0 and #Areas.Outgoing.active == 0 and #Areas.Alerts.active == 0, "stop empties every area")
check(Module.driver.__shown == false, "stop hides the driver")
for _, h in ipairs(Areas.Incoming.pool) do
	check(h.__shown == false, "pooled holder hidden")
end

-- The movers only show in Move UI while the module runs. The movers are shown
-- or hidden before Move UI builds its panel, which needs more of the game than
-- the sandbox has, so a panel error is ignored here.
local function moveUI(show)
	pcall(K.ToggleMovers, show)
end
local mover = Areas.Incoming.frame.KKUI_Mover
check(mover ~= nil, "incoming area has a mover")
moveUI(true)
check(mover.__shown == false, "stopped: no mover in Move UI")
moveUI(false)
C.CombatText.Enable = true
Module:Apply()
moveUI(true)
check(mover.__shown == true, "running: mover in Move UI")
C.CombatText.Enable = false
Module:Apply()
check(mover.__shown == false, "stopping while Move UI is open hides the mover")
local listed = false
for _, entry in ipairs(K.GetMoverList()) do
	if entry.key == "CombatText_Incoming" then
		listed = true
	end
end
check(not listed, "stopped: not in the mover list")
moveUI(false)

-- A style the options do not know falls back to Straight.
C.CombatText.IncomingStyle = "BOGUS"
Module:RefreshAreas()
check(Areas.Incoming.style == "STRAIGHT", "unknown style falls back to Straight")
C.CombatText.IncomingStyle = "ARC"
check(#sandbox.errors == 0, "no errors anywhere")
