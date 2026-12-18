-- Tooltip callbacks get Blizzard's data tables as they are. In combat a table
-- can be out of reach, and indexing it errors, so the readers check first.
local env = sandbox.env
local LOCKED = setmetatable({}, {
	__index = function()
		error("indexed a table that cannot be accessed")
	end,
})
env.canaccesstable = function(t)
	return t ~= LOCKED
end

local preCalls = {}
env.Enum = { TooltipDataType = { Item = 0, Spell = 1, Unit = 2 }, TooltipDataLineType = { None = 0 } }
env.TooltipDataProcessor = {
	AddTooltipPostCall = function() end,
	AddLinePreCall = function(kind, fn)
		preCalls[#preCalls + 1] = fn
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/Tooltip/Core.lua")
local Module = sandbox:module("Tooltip")

local tt = {}
local ok, spellID = pcall(Module.ReadTooltipAura, tt, LOCKED)
check(ok, "an aura tooltip with locked data does not error")
check(ok and spellID == nil, "locked aura data gives no spell")
local ok2, id2 = pcall(Module.ReadTooltipAura, tt, { id = 774 })
check(ok2 and id2 == 774, "readable aura data still gives its spell")
check(#sandbox.errors == 0, "no errors")
