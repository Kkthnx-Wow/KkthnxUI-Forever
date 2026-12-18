-- The button library: which spells a flyout offers (the highest known rank, no
-- Call Pet slot without a pet, as the stock action bar flyout does) and the pet
-- events that redraw action buttons.

local env = sandbox.env

-- The secure frame's attributes and every script and event the library sets.
local attributes, scripts, registered = {}, {}, {}
local shown = {}
env.CreateFrame = function(_, name)
	local frame = sandbox.newFrame(sandbox, "Frame", name, env.UIParent)
	rawset(frame, "SetAttribute", function(_, key, value)
		if name == "LibActionButtonKitFlyout" then
			attributes[key] = value
		end
	end)
	rawset(frame, "RegisterEvent", function(_, event)
		registered[event] = "all"
	end)
	rawset(frame, "RegisterUnitEvent", function(_, event, unit)
		registered[event] = unit
	end)
	rawset(frame, "SetScript", function(_, script, fn)
		scripts[frame] = scripts[frame] or {}
		scripts[frame][script] = fn
	end)
	rawset(frame, "Show", function()
		shown[frame] = true
	end)
	rawset(frame, "Hide", function()
		shown[frame] = nil
	end)
	return frame
end
env.InCombatLockdown = function()
	return false
end

local LEVEL = { [11] = 10, [12] = 20, [13] = 30 }
env.C_Spell.GetSpellLevelLearned = function(id)
	return LEVEL[id] or 0
end
env.GetCallPetSpellInfo = function(id)
	if id == 883 then
		return 1, "Fang"
	elseif id == 83242 then
		return 2, ""
	end
end

-- flyout id -> slots of { spellID, overrideID, isKnown, name }
local FLYOUTS = {
	-- Three ranks of one spell, the last not known, then a different spell.
	[1] = { { 11, 11, true, "Bolt" }, { 12, 99, true, "Bolt" }, { 13, 13, false, "Bolt" }, { 21, 21, true, "Ward" } },
	-- Two pet slots, the second empty.
	[2] = { { 883, 883, true, "Call Pet 1" }, { 83242, 83242, true, "Call Pet 2" } },
}
env.GetNumFlyouts = function()
	return 2
end
env.GetFlyoutID = function(index)
	return index
end
env.GetFlyoutInfo = function(id)
	return "Flyout", "", #FLYOUTS[id], true
end
env.GetFlyoutSlotInfo = function(id, slot)
	local s = FLYOUTS[id][slot]
	return s[1], s[2], s[3], s[4], 0
end

-- Only the library core is real here, the drawing is counted.
env.NUM_ACTIONBAR_BUTTONS = 12
env.LibStub = { libs = {}, minors = {}, minor = 0 }
sandbox:load("Libraries/LibStub/LibStub.lua")
sandbox:load("Libraries/CallbackHandler-1.0/CallbackHandler-1.0.lua")
sandbox:load("Libraries/LibActionButtonKit-1.0/Core.lua")
local Kit = env.LibStub("LibActionButtonKit-1.0")
local calls = {}
Kit.Update = setmetatable({}, {
	__index = function(t, key)
		local fn = function()
			calls[key] = (calls[key] or 0) + 1
		end
		t[key] = fn
		return fn
	end,
})
sandbox:load("Libraries/LibActionButtonKit-1.0/Events.lua")
sandbox:load("Libraries/LibActionButtonKit-1.0/Flyout.lua")

Kit.Flyout.Rebuild()
check(attributes["fly-1-n"] == 2, "a spell's lower ranks are left out of a flyout")
check(attributes["fly-1-1"] == 99, "the highest known rank is the one offered")
check(attributes["fly-1-2"] == 21, "a different spell keeps its own place")
check(attributes["fly-2-n"] == 1 and attributes["fly-2-1"] == 883, "a Call Pet slot without a pet is left out")
check(registered.PET_STABLE_UPDATE ~= nil, "a stable change is listened for")

-- A client without the pet lookup still builds its flyouts.
env.GetCallPetSpellInfo = nil
rawset(env, "GetCallPetSpellInfo", false)
check(pcall(Kit.Flyout.Rebuild) and attributes["fly-2-n"] == 2, "flyouts build without the pet lookup")

-- Pet events. A burst in one frame redraws once, on the next frame.
check(registered.UNIT_AURA == "pet" and registered.UNIT_FLAGS == "pet", "aura and flag events are the pet's only")
check(registered.PET_BAR_UPDATE ~= nil, "the pet bar event is listened for")
Kit.data[{}] = { bar = {} }
local onEvent = scripts[Kit.Events.frame].OnEvent
calls = {}
onEvent(Kit.Events.frame, "UNIT_AURA", "pet")
onEvent(Kit.Events.frame, "UNIT_AURA", "pet")
onEvent(Kit.Events.frame, "PET_BAR_UPDATE")
check(not calls.Checked, "a pet event waits for the next frame")
local function NextFrame()
	for frame in pairs(shown) do
		local onUpdate = scripts[frame] and scripts[frame].OnUpdate
		if onUpdate then
			onUpdate(frame, 0.01)
		end
	end
end
NextFrame()
check(calls.Checked == 1 and calls.Flash == 1, "a burst of pet events redraws the state once")
NextFrame()
check(calls.Checked == 1, "and then stops")
onEvent(Kit.Events.frame, "PET_STABLE_UPDATE")
check(calls.Refresh == 1, "a stable change redraws the whole button")
