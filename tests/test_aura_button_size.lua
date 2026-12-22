-- An aura button the engine makes in a fight has no size of its own, and the
-- client refuses ours then. Without one nothing on it is drawn, which left holes
-- in long aura rows. So the size comes from a template, and what is still left to
-- do waits until the client allows it.
local env = sandbox.env

env.CustomAuraContainerAuraProcessingPolicy = { ProcessAura = 1 }
env.AuraContainerSortMethod = { Default = 0 }
env.AuraContainerSortDirection = { Normal = 0, Reverse = 1 }
env.AnchorUtil = { FlowDirection = { Left = 1, Right = 2, Up = 3, Down = 4 } }

env.C_StringUtil = {
	CreateNumericRuleFormatter = function()
		return { SetBreakpoints = function() end }
	end,
}

local combat, secret = false, false
env.InCombatLockdown = function()
	return combat
end
env.C_Secrets = env.C_Secrets or {}
env.C_Secrets.ShouldAurasBeSecret = function()
	return secret
end

local groups = {}
local plainCreate = env.CreateFrame
env.CreateFrame = function(kind, ...)
	local frame = plainCreate(kind, ...)
	if kind == "AuraContainer" then
		frame.AddAuraGroup = function(_, key, _, opts)
			groups[key] = opts
		end
	end
	return frame
end

local K = sandbox:loadCore()
sandbox:setupConfig({})
if not K.CreateAuraContainer then
	sandbox:load("Core/AuraContainer.lua")
end

-- The templates the load file defines, by name.
local file = assert(getfenv(0).io.open("Core/AuraButtons.xml", "rb"))
local xml = file:read("*a")
file:close()
local sizes = {}
for name, x, y in xml:gmatch('<Frame name="([%w_]+)" virtual="true"><Size x="(%d+)" y="(%d+)"') do
	check(x == y, name .. " is square")
	sizes[name] = tonumber(x)
end
local clickThrough = xml:match('<Frame name="([%w_]+)" enableMouseClicks="false" virtual="true"')

local function SizeOf(group)
	return sizes[(group.templateNames or {})[1] or ""]
end

K.CreateAuraContainer(env.UIParent, {
	size = 30,
	spacing = 6,
	slots = {
		{ key = "debuffs", filter = "HARMFUL", size = 22 },
		{ key = "buffs", filter = "HELPFUL", cancel = true },
		{ key = "half", filter = "HARMFUL", size = 20.6 },
		{ key = "tiny", filter = "HARMFUL", size = 2 },
		{ key = "huge", filter = "HARMFUL", size = 500 },
	},
})
check(SizeOf(groups.debuffs) == 22, "a button is born at its group's size")
check(SizeOf(groups.buffs) == 30, "or at the container's")
check(SizeOf(groups.half) == 21, "a fraction takes the nearest size")
check(SizeOf(groups.tiny) and SizeOf(groups.huge), "a size past either end still gets one")
check(clickThrough and groups.debuffs.templateNames[2] == clickThrough, "a debuff lets clicks through from the start")
check(groups.buffs.templateNames[2] == nil, "a buff that can be cancelled does not")

-- A button made in a fight in a raid, where auras stay secret afterwards.
local button = sandbox.newFrame(sandbox, "Button")
local resized, clicks = 0, 0
button.SetSize = function(_, size)
	assert(not combat and not secret, "denied")
	resized = size
end
button.SetMouseClickEnabled = function()
	assert(not combat and not secret, "denied")
	clicks = clicks + 1
end
combat, secret = true, true
groups.debuffs.initializeFrame(button)
check(resized == 0, "nothing is tried in the fight")
combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
sandbox:runTimers()
check(resized == 0 and clicks == 0, "nor while auras are still secret after it")
secret = false
sandbox:fire("PLAYER_ENTERING_WORLD")
sandbox:runTimers()
check(resized == 22 and clicks == 1, "once they are not, the button gets its size and clicks (got " .. tostring(resized) .. ", " .. clicks .. ")")
sandbox:fire("PLAYER_ENTERING_WORLD")
sandbox:runTimers()
check(clicks == 1, "and that happens once")

-- Made outside a fight, it is set up at once, secret or not.
local calm = sandbox.newFrame(sandbox, "Button")
local calmSize
calm.SetSize = function(_, size)
	calmSize = size
end
secret = true
groups.debuffs.initializeFrame(calm)
check(calmSize == 22, "a button made outside a fight is sized at once")
