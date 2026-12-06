--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/Profile.lua
	Purpose:
		Times the nameplate work in game, so a hitch can be traced to the step
		that causes it instead of guessed at.

		/kkdebug plates          start, or stop and show the report
		/kkdebug plates report   show the report so far and keep running

		While it runs it wraps the oUF nameplate driver (plates added, removed,
		target changes), each plate's events and OnUpdate scripts, every oUF
		element update and the steps of the health callback. Stopping puts every
		script back. Nothing is wrapped while it is off.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local Module = K:GetModule("Nameplates")
local oUF = K.oUF

local CreateFrame = CreateFrame
local debugprofilestop = debugprofilestop
local hooksecurefunc = hooksecurefunc
local format = string.format
local next = next
local pairs = pairs
local ipairs = ipairs
local sort = table.sort
local tconcat = table.concat
local tostring = tostring
local wipe = wipe
local GetTime = GetTime
local GetNamePlateForUnit = C_NamePlate.GetNamePlateForUnit
local C_AddOnProfiler = C_AddOnProfiler

local WORST_KEPT = 12

local running = false
local startedAt = 0
local frames = 0

-- key -> { n = calls, total = ms, max = ms }
local stats = {}
-- Plate time measured at the outermost level in the current frame, so nested
-- timings (an element inside a plate add) are not counted twice.
local frameWork, frameAdds = 0, 0
local depth = 0
-- The slowest frames seen, each { ms, plateMs, adds }.
local worst = {}

local addonStart = {}

local function Record(key, ms)
	local s = stats[key]
	if not s then
		s = { n = 0, total = 0, max = 0 }
		stats[key] = s
	end
	s.n = s.n + 1
	s.total = s.total + ms
	if ms > s.max then
		s.max = ms
	end
end

local function Measure(key, fn, ...)
	depth = depth + 1
	local t = debugprofilestop()
	fn(...)
	local ms = debugprofilestop() - t
	depth = depth - 1
	Record(key, ms)
	if depth == 0 then
		frameWork = frameWork + ms
	end
end

-- Keys built once per function and event, so a running profile does not make
-- a new string on every call.
local elementKeys = setmetatable({}, { __mode = "k" })
local function ElementKey(func, event)
	local byEvent = elementKeys[func]
	if not byEvent then
		byEvent = {}
		elementKeys[func] = byEvent
	end
	local key = byEvent[event]
	if not key then
		local name = oUF.ElementNames[func] or tostring(func)
		-- Plate adds and target changes are split out, every unit event is one bucket.
		local when = (event == "NAME_PLATE_UNIT_ADDED" or event == "PLAYER_TARGET_CHANGED") and event or "events"
		key = format("element %s (%s)", name, when)
		byEvent[event] = key
	end
	return key
end

local eventKeys = {}
local function EventKey(event)
	local key = eventKeys[event]
	if not key then
		key = "plate event " .. tostring(event)
		eventKeys[event] = key
	end
	return key
end

-- Checkpoints inside the aura button setup (Core/AuraContainer.lua). Each
-- label gets the time since the previous checkpoint, a call with no label
-- starts the clock.
local markAt = 0
local function AuraMark(label)
	local now = debugprofilestop()
	if label then
		Record(label, now - markAt)
	end
	markAt = now
end

-- ---------------------------------------------------------------------------
-- Wrapping
-- ---------------------------------------------------------------------------

-- object -> { kind = original script }
local originals = {}
-- wrapper -> true, so a wrapper is never wrapped again
local isWrapper = setmetatable({}, { __mode = "k" })
-- object -> true once its SetScript is hooked (hooks cannot be removed)
local setScriptHooked = setmetatable({}, { __mode = "k" })

local function Wrap(object, kind, label, fn)
	if not fn or isWrapper[fn] then
		return
	end
	local wrapper
	if kind == "OnEvent" then
		wrapper = function(self, event, ...)
			Measure(EventKey(event), fn, self, event, ...)
		end
	else
		wrapper = function(...)
			Measure(label, fn, ...)
		end
	end
	isWrapper[wrapper] = true
	local saved = originals[object]
	if not saved then
		saved = {}
		originals[object] = saved
	end
	saved[kind] = fn
	object:SetScript(kind, wrapper)
end

-- OnUpdate scripts come and go (hover glow, casts), so later ones are caught
-- through SetScript as well.
local function WatchOnUpdate(object, label)
	if not object or not object.GetScript then
		return
	end
	Wrap(object, "OnUpdate", label, object:GetScript("OnUpdate"))
	if not setScriptHooked[object] then
		setScriptHooked[object] = true
		hooksecurefunc(object, "SetScript", function(self, kind, fn)
			if running and kind == "OnUpdate" and fn and not isWrapper[fn] then
				Wrap(self, "OnUpdate", label, fn)
			end
		end)
	end
end

local wrappedPlates = {}

local function WrapPlate(frame)
	if not frame or wrappedPlates[frame] then
		return
	end
	wrappedPlates[frame] = true
	Wrap(frame, "OnEvent", nil, frame:GetScript("OnEvent"))
	WatchOnUpdate(frame, "plate OnUpdate (hover glow)")
	WatchOnUpdate(frame.Castbar, "castbar OnUpdate")
	WatchOnUpdate(frame.Health, "health OnUpdate")
end

local function WrapDriver()
	local driver = Module.driver
	local handler = driver and driver:GetScript("OnEvent")
	if not handler or isWrapper[handler] then
		return
	end
	local wrapper = function(self, event, unit, ...)
		local key
		if event == "NAME_PLATE_UNIT_ADDED" then
			local plate = unit and GetNamePlateForUnit(unit)
			key = (plate and plate.unitFrame) and "plate added (reused frame)" or "plate added (new frame)"
			frameAdds = frameAdds + 1
		elseif event == "NAME_PLATE_UNIT_REMOVED" then
			key = "plate removed"
		else
			key = "driver " .. tostring(event)
		end
		Measure(key, handler, self, event, unit, ...)
		if event == "NAME_PLATE_UNIT_ADDED" then
			local plate = unit and GetNamePlateForUnit(unit)
			if plate and plate.unitFrame then
				WrapPlate(plate.unitFrame)
			end
		end
	end
	isWrapper[wrapper] = true
	originals[driver] = { OnEvent = handler }
	driver:SetScript("OnEvent", wrapper)
end

local function Unwrap()
	for object, saved in pairs(originals) do
		for kind, fn in pairs(saved) do
			local current = object:GetScript(kind)
			-- Put the original back only where our wrapper still sits. A script
			-- the plate cleared or replaced meanwhile is left as it is.
			if current and isWrapper[current] then
				object:SetScript(kind, fn)
			end
		end
	end
	wipe(originals)
	wipe(wrappedPlates)
end

-- ---------------------------------------------------------------------------
-- Frame timing
-- ---------------------------------------------------------------------------

local clock = CreateFrame("Frame")
clock:Hide()
clock:SetScript("OnUpdate", function(_, elapsed)
	frames = frames + 1
	local ms = elapsed * 1000
	local n = #worst
	if n < WORST_KEPT or ms > worst[n][1] then
		local entry = n < WORST_KEPT and {} or worst[n]
		entry[1], entry[2], entry[3] = ms, frameWork, frameAdds
		if n < WORST_KEPT then
			worst[n + 1] = entry
		end
		sort(worst, function(a, b)
			return a[1] > b[1]
		end)
	end
	frameWork, frameAdds = 0, 0
end)

-- ---------------------------------------------------------------------------
-- Addon-wide numbers from the game's own profiler
-- ---------------------------------------------------------------------------

local function Metric(name)
	local enum = Enum.AddOnProfilerMetric
	if not (C_AddOnProfiler and C_AddOnProfiler.GetAddOnMetric and enum and enum[name]) then
		return nil
	end
	return C_AddOnProfiler.GetAddOnMetric("KkthnxUI", enum[name])
end

local COUNTERS = { "CountTimeOver1Ms", "CountTimeOver5Ms", "CountTimeOver10Ms", "CountTimeOver50Ms" }

-- ---------------------------------------------------------------------------
-- Report
-- ---------------------------------------------------------------------------

local function Report()
	local seconds = GetTime() - startedAt
	local out = {}
	local function Add(...)
		out[#out + 1] = format(...)
	end

	Add("KkthnxUI nameplate profile, %.1f s, %d frames (%.0f fps average)", seconds, frames, seconds > 0 and frames / seconds or 0)

	local plateTotal = 0
	for key, s in pairs(stats) do
		-- Outermost buckets only. Element and health steps run inside a plate event
		-- or add, the quest refresh runs from its own timer.
		if not key:find("^element ") and not key:find("^health: ") and not key:find("^build: ") and not key:find("^style: ") and not key:find("^aura button: ") then
			plateTotal = plateTotal + s.total
		end
	end
	Add("Plate work: %.1f ms in all, %.3f ms per frame on average", plateTotal, frames > 0 and plateTotal / frames or 0)

	local recent, peak = Metric("RecentAverageTime"), Metric("PeakTime")
	if recent then
		Add("Whole addon (game profiler): %.3f ms recent average per frame, %.1f ms peak since login", recent, peak or 0)
		local parts = {}
		for _, name in ipairs(COUNTERS) do
			local now = Metric(name)
			if now and addonStart[name] then
				parts[#parts + 1] = format("%s ms +%d", (name:gsub("CountTimeOver(%d+)Ms", "%1")), now - addonStart[name])
			end
		end
		if #parts > 0 then
			Add("Frames where the whole addon took longer than: %s", tconcat(parts, ", "))
		end
	end

	Add("")
	Add("Slowest frames (frame ms | plate ms in it | plates added in it):")
	for _, w in ipairs(worst) do
		Add("  %6.1f | %6.2f | %d", w[1], w[2], w[3])
	end

	Add("")
	Add("By total time (calls | total ms | average ms | max ms | what):")
	local keys = {}
	for key in pairs(stats) do
		keys[#keys + 1] = key
	end
	sort(keys, function(a, b)
		return stats[a].total > stats[b].total
	end)
	for _, key in ipairs(keys) do
		local s = stats[key]
		Add("  %7d | %8.2f | %7.4f | %7.3f | %s", s.n, s.total, s.total / s.n, s.max, key)
	end
	Add("")
	Add("Element, health, build, style and aura button lines run inside the plate lines above them, so they are not extra time.")

	K.ShowCopyText(L["Nameplate Profile"], tconcat(out, "\n"))
end

-- ---------------------------------------------------------------------------
-- Start and stop
-- ---------------------------------------------------------------------------

local function Start()
	if not Module.driver then
		K.Print(L["Nameplates are off, so there is nothing to profile."])
		return
	end
	wipe(stats)
	wipe(worst)
	frames, frameWork, frameAdds, depth = 0, 0, 0, 0
	for _, name in ipairs(COUNTERS) do
		addonStart[name] = Metric(name)
	end
	running = true
	startedAt = GetTime()

	Module.ProfileRun = Measure
	oUF.ProfileBuild = Measure
	K.ProfileAuraMark = AuraMark
	oUF.ProfileElement = function(func, self, event, unit)
		Measure(ElementKey(func, event), func, self, event, unit)
	end
	WrapDriver()
	for _, frame in next, oUF.objects do
		if frame.isNamePlate then
			WrapPlate(frame)
		end
	end
	clock:Show()
	K.Print(L["Nameplate profile started. Go where the hitch happens, then type /kkdebug plates again."])
end

local function Stop()
	running = false
	clock:Hide()
	Module.ProfileRun = nil
	oUF.ProfileBuild = nil
	K.ProfileAuraMark = nil
	oUF.ProfileElement = nil
	Unwrap()
	Report()
end

K.Debug.Command("plates", "Time the nameplate work, start and stop with the same command", function(argument)
	if argument == "report" then
		if running then
			Report()
		else
			K.Print(L["The nameplate profile is not running."])
		end
		return
	end
	if running then
		Stop()
	else
		Start()
	end
end)

