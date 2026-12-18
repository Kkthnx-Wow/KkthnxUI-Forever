-- Options window fixes from the config review: a refresh pass only redraws
-- rows whose greyed state flipped, so dragging a slider no longer re-greys and
-- re-anchors every row on each step.

local env = sandbox.env
sandbox:loadCore()
local C = sandbox:setupConfig({})
local K = env.KkthnxUI[1]
sandbox:load("Config/GUI/Widgets.lua")
local GUI = K.GUI

GUI.schema = {
	{ controls = {
		{ label = "Outer", path = { "General", "AutoScale" } },
		{ label = "Inner", path = { "General", "UIScale" }, dependsOn = { "General", "AutoScale" } },
	} },
}

local function Row()
	local widget = env.CreateFrame("Frame", nil, env.UIParent)
	rawset(widget, "KKUI_LockIcon", false)
	rawset(widget, "KKUI_LockAnchor", false)
	local row = { widget = widget, calls = 0 }
	widget.KKUI_SetEnabled = function()
		row.calls = row.calls + 1
	end
	return row
end

C.General.AutoScale = false
local dependent = Row()
GUI.RegisterDependent(dependent.widget, { dependsOn = { "General", "AutoScale" } })

GUI.RefreshDependencies()
check(dependent.calls == 1, "the first pass sets a row's state")
check(dependent.widget.KKUI_Disabled == true, "a row whose setting is off is greyed")

GUI.RefreshDependencies()
GUI.RefreshDependencies()
check(dependent.calls == 1, "passes that change nothing leave the row alone, got " .. dependent.calls)

C.General.AutoScale = true
GUI.RefreshDependencies()
check(dependent.calls == 2, "a row whose setting flips is redrawn")
check(dependent.widget.KKUI_Disabled == false, "and is no longer greyed")

-- The dependency chain still walks up through the schema.
C.General.AutoScale = false
local off = GUI.OffInChain({ "General", "UIScale" })
check(off and off[2] == "AutoScale", "a setting greys with the one it depends on")
