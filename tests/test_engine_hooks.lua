-- module:SecureHook / HookScript / Unhook, and StopFeature switching hooks off.
local K = sandbox:loadCore()
local env = sandbox.env

local mod = K:NewModule("HookProbe")
local calls = {}

-- A global function, hooked by name.
local globalRuns = 0
env.ProbeGlobal = function()
	globalRuns = globalRuns + 1
	return "result"
end

mod:SecureHook("ProbeGlobal", function(a, b)
	calls[#calls + 1] = { "global", a, b }
end)
check(env.ProbeGlobal(1, 2) == "result", "a hooked global still returns its own result")
check(#calls == 1 and calls[1][2] == 1 and calls[1][3] == 2, "the hook gets the call's own arguments")
check(mod:IsHooked("ProbeGlobal"), "IsHooked sees a live global hook")

mod:Unhook("ProbeGlobal")
env.ProbeGlobal()
check(#calls == 1, "an unhooked handler no longer runs")
check(globalRuns == 2, "the original keeps running after Unhook")
check(not mod:IsHooked("ProbeGlobal"), "IsHooked is false after Unhook")

-- Hooking again turns the same wrapper back on instead of stacking a second one.
local before = env.ProbeGlobal
mod:SecureHook("ProbeGlobal", function()
	calls[#calls + 1] = { "again" }
end)
check(env.ProbeGlobal == before, "a second SecureHook reuses the first wrapper")
env.ProbeGlobal()
check(#calls == 2 and calls[2][1] == "again", "the re-hook runs once, with the new handler")

-- A method on a table, with a method-name handler.
local target = {}
function target:Refresh(x)
	return x
end
mod.OnRefresh = function(self, obj, x)
	calls[#calls + 1] = { "method", self, obj, x }
end
mod:SecureHook(target, "Refresh", "OnRefresh")
target:Refresh(7)
local last = calls[#calls]
check(last[1] == "method" and last[2] == mod and last[3] == target and last[4] == 7, "a string handler runs as a module method with the hooked call's arguments")

-- Two modules hooking the same function keep separate switches.
local other = K:NewModule("HookProbe2")
local otherRuns = 0
other:SecureHook(target, "Refresh", function()
	otherRuns = otherRuns + 1
end)
mod:Unhook(target, "Refresh")
local count = #calls
target:Refresh(1)
check(#calls == count, "unhooking one module leaves its handler off")
check(otherRuns == 1, "another module's hook on the same function keeps running")

-- Frame scripts.
local frame = env.CreateFrame("Frame")
local shown = 0
frame:SetScript("OnShow", function() end)
mod:HookScript(frame, "OnShow", function(self)
	if self == frame then
		shown = shown + 1
	end
end)
frame:GetScript("OnShow")(frame)
check(shown == 1, "HookScript runs with the frame as its first argument")
mod:Unhook(frame, "OnShow")
frame:GetScript("OnShow")(frame)
check(shown == 1, "Unhook switches a script hook off")

-- A handler that throws does not break the hooked call.
env.ProbeThrow = function()
	return "ok"
end
mod:SecureHook("ProbeThrow", function()
	error("boom")
end)
check(env.ProbeThrow() == "ok", "a throwing hook does not break the original call")
check(#sandbox.errors >= 1, "the hook's error still reaches the error handler")
sandbox.errors = {}

-- Hooks made inside a feature come off when it stops.
env.ProbeFeature = function() end
local featureRuns = 0
mod:StartFeature("probe", function(self)
	self:SecureHook("ProbeFeature", function()
		featureRuns = featureRuns + 1
	end)
end)
env.ProbeFeature()
check(featureRuns == 1, "a hook made in StartFeature runs")
mod:StopFeature("probe")
env.ProbeFeature()
check(featureRuns == 1, "StopFeature switches the feature's hook off")
mod:StartFeature("probe", function(self)
	self:SecureHook("ProbeFeature", function()
		featureRuns = featureRuns + 1
	end)
end)
env.ProbeFeature()
check(featureRuns == 2, "starting the feature again turns its hook back on")

-- A hook that was already live before the feature is not the feature's to stop.
env.ProbeShared = function() end
local sharedRuns = 0
local function shared()
	sharedRuns = sharedRuns + 1
end
mod:SecureHook("ProbeShared", shared)
mod:StartFeature("leans", function(self)
	self:SecureHook("ProbeShared", shared)
end)
mod:StopFeature("leans")
env.ProbeShared()
check(sharedRuns == 1, "stopping a feature leaves a hook it did not add")

-- UnhookAll switches every hook of the module off.
mod:UnhookAll()
local n = featureRuns
env.ProbeFeature()
env.ProbeShared()
check(featureRuns == n and sharedRuns == 1, "UnhookAll switches every hook off")
