-- K.Coalesce and module:RegisterBucketEvent.
local K = sandbox:loadCore()

-- Many calls before the timer runs merge into one run of the latest function.
local runs, which = 0, nil
for i = 1, 5 do
	K.Coalesce("probe", 0, function()
		runs = runs + 1
		which = i
	end)
end
check(runs == 0, "Coalesce waits for the timer")
sandbox:runTimers()
check(runs == 1, "five calls run once")
check(which == 5, "the run uses the latest function")

-- After it ran, a new call queues a new run.
K.Coalesce("probe", 0, function()
	runs = runs + 1
end)
sandbox:runTimers()
check(runs == 2, "a call after the run queues another")

-- A run may queue itself again; that lands in a later run, not this one.
local again = 0
local function selfQueue()
	again = again + 1
	if again == 1 then
		K.Coalesce("self", 0, selfQueue)
	end
end
K.Coalesce("self", 0, selfQueue)
sandbox:runTimers()
check(again == 2, "a job that queues itself runs once more")

-- Cancel drops a pending run, and a stale timer does not fire a later job early.
local cancelled = 0
K.Coalesce("cancel", 0, function()
	cancelled = cancelled + 1
end)
K.CancelCoalesce("cancel")
check(K.IsCoalescePending("cancel") == false, "nothing pending after cancel")
K.Coalesce("cancel", 5, function()
	cancelled = cancelled + 10
end)
local timers = sandbox.timers
local stale = table.remove(timers, 1)
stale()
check(cancelled == 0, "the cancelled timer does not run the newer job")
sandbox:runTimers()
check(cancelled == 10, "the newer job runs on its own timer")

-- Errors go to the error handler and do not wedge the key.
K.Coalesce("err", 0, function()
	error("boom")
end)
sandbox:runTimers()
check(#sandbox.errors == 1, "an error in a job reaches the error handler")
sandbox.errors = {}
local ok = 0
K.Coalesce("err", 0, function()
	ok = ok + 1
end)
sandbox:runTimers()
check(ok == 1, "the key works again after a job errored")

-- Buckets: a burst of events becomes one handler call with the args counted.
local mod = K:NewModule("BucketProbe")
local got, gotCalls = nil, 0
local handle = mod:RegisterBucketEvent({ "PROBE_A", "PROBE_B" }, 0.2, function(self, args)
	gotCalls = gotCalls + 1
	got = args
	check(self == mod, "the bucket handler gets the module")
end)
check(handle ~= nil, "RegisterBucketEvent returns a handle")
sandbox:fire("PROBE_A", "party1")
sandbox:fire("PROBE_A", "party1")
sandbox:fire("PROBE_B", "party2")
sandbox:fire("PROBE_B")
check(gotCalls == 0, "the bucket waits for its interval")
sandbox:runTimers()
check(gotCalls == 1, "a burst fires the handler once")
check(got and got.party1 == 2 and got.party2 == 1, "the handler sees each first argument counted")

sandbox:fire("PROBE_A", "raid1")
sandbox:runTimers()
check(gotCalls == 2 and got.raid1 == 1 and got.party1 == nil, "the next window starts empty")

-- A method-name handler and a single event name.
mod.OnBag = function(self, args)
	self.bagArgs = args
end
mod:RegisterBucketEvent("PROBE_BAG", 0.1, "OnBag")
sandbox:fire("PROBE_BAG", 3)
sandbox:runTimers()
check(mod.bagArgs and mod.bagArgs[3] == 1, "a method-name handler with one event works")

-- Unregistering drops events and any pending window.
sandbox:fire("PROBE_A", "party3")
mod:UnregisterBucket(handle)
sandbox:runTimers()
check(gotCalls == 2, "an unregistered bucket does not fire its pending window")
sandbox:fire("PROBE_A", "party4")
sandbox:runTimers()
check(gotCalls == 2, "an unregistered bucket no longer collects")

-- Inside a feature, StopFeature takes the bucket down.
local featureCalls = 0
mod:StartFeature("bucket", function(self)
	self:RegisterBucketEvent("PROBE_F", 0.1, function()
		featureCalls = featureCalls + 1
	end)
end)
sandbox:fire("PROBE_F", "player")
sandbox:runTimers()
check(featureCalls == 1, "a bucket in a feature fires")
sandbox:fire("PROBE_F", "player")
mod:StopFeature("bucket")
sandbox:runTimers()
sandbox:fire("PROBE_F", "player")
sandbox:runTimers()
check(featureCalls == 1, "StopFeature removes the bucket and its pending window")
