-- Tooltip IDs (Modules/Tooltip/IDs.lua) follow the Show IDs option live:
-- turning it off stops the lines at once, with no reload, and turning it on
-- after a login with it off starts them.
local env = sandbox.env

local postCalls = {}
env.Enum = { TooltipDataType = { Item = 0, Spell = 1, Unit = 2, Currency = 5, Mount = 6, Toy = 7 } }
env.TooltipDataProcessor = {
	AddTooltipPostCall = function(kind, fn)
		postCalls[kind] = postCalls[kind] or {}
		table.insert(postCalls[kind], fn)
	end,
}

local function FakeTooltip()
	local tt = { lines = {} }
	function tt:IsForbidden()
		return false
	end
	function tt:AddDoubleLine(left, right)
		self.lines[#self.lines + 1] = left .. ": " .. right
	end
	function tt:Show() end
	return tt
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Tooltip.ShowIDs = false -- logged in with the option off

sandbox:load("Modules/Tooltip/Core.lua")
sandbox:load("Modules/Tooltip/IDs.lua")
local Module = sandbox:module("Tooltip")
Module:SetupIDs()

local function ShowSpell(id)
	local tt = FakeTooltip()
	for _, fn in ipairs(postCalls[env.Enum.TooltipDataType.Spell] or {}) do
		fn(tt, { id = id })
	end
	return tt.lines
end

check(#ShowSpell(133) == 0, "off at login: no spell id line")

K:SetConfig({ "Tooltip", "ShowIDs" }, true)
local lines = ShowSpell(133)
check(#lines == 1 and lines[1] == "Spell ID: 133", "turned on without reload: spell id shows (got " .. tostring(lines[1]) .. ")")

K:SetConfig({ "Tooltip", "ShowIDs" }, false)
check(#ShowSpell(133) == 0, "turned off without reload: no spell id line")
