-- Hover watchers share one poll, so one failing feature must not stop the rest.

local env = sandbox.env
local reported = 0
env.geterrorhandler = function()
	return function()
		reported = reported + 1
	end
end

local K = sandbox:loadCore()

local poll
K.NewTicker = function(_, _, fn)
	poll = fn
	return {}
end
local broken, ticks = false, 0
K.WatchHover(function()
	if broken then
		error("broken feature")
	end
	return false
end, function() end)
K.WatchHover(function()
	return false
end, function() end, function()
	ticks = ticks + 1
end)

check(poll ~= nil and ticks == 1, "both features are watched")
broken = true
poll()
check(ticks == 2, "the second feature still runs after the first failed")
check(reported == 1, "and the error is reported")
