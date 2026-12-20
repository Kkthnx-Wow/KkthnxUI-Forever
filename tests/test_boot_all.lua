--[[-----------------------------------------------------------------------------
	Boot smoke test: the whole addon, libraries included, loads in XML order in
	the sandbox, then logs in the way the client does:
		ADDON_LOADED("KkthnxUI"), PLAYER_LOGIN, PLAYER_ENTERING_WORLD(true, false),
		then ADDON_LOADED for each load-on-demand Blizzard addon the UI waits on
		(as the player opens those windows), timers drained after each step.
	Any Lua error raised by a file while loading, by an event handler, or passed
	to geterrorhandler (the engine's safeCall routes module errors there) fails
	the test with its stack and the last missing APIs (holes) that were called.

	It also fails when loading creates a global that is not on the allow-list
	below: a forgotten `local` shows up here instead of in somebody's /dump.

	Boots run: a first login as a warrior (no saved variables), a /reload of
	that character (its KkthnxUIDB fed back in), then a first login as each
	other class, since several modules only run for one class. Each boot has
	its own sandbox; all errors land in the test's list with the boot named.

	KKUI_BOOT_HOLES=1 also lists the missing APIs the boots called (holes),
	most called first: the place to look for the next fake worth writing.

	The fake game lives in tests/lib/wowapi.lua. When this test fails, decide
	first whether the fake is wrong (fix wowapi.lua) or the addon is (report it).
-----------------------------------------------------------------------------]]

local G = getfenv(0)
local Sandbox = G.require("sandbox")
local WoWAPI = G.require("wowapi")

local isHole = Sandbox.isHole

-- ---------------------------------------------------------------------------
-- Error capture
-- ---------------------------------------------------------------------------

-- The last holes called before an error usually name the missing fake.
local recentHoles = {}
local holeCounts = {}
local function onHoleCall(hole)
	local name = tostring(hole)
	holeCounts[name] = (holeCounts[name] or 0) + 1
	recentHoles[#recentHoles + 1] = name
	if #recentHoles > 6 then
		table.remove(recentHoles, 1)
	end
end

local phase = "load"
local function describe(err)
	local trace = debug.traceback("", 3)
	-- Keep only the addon's own frames and drop the harness's.
	local lines = {}
	for line in trace:gmatch("[^\n]+") do
		if not line:find("tests/") and not line:find("%[C%]") and line:find("%.lua:%d+") then
			lines[#lines + 1] = "      " .. line:gsub("^%s+", "")
			if #lines >= 8 then
				break
			end
		end
	end
	local holes = #recentHoles > 0 and ("\n      last holes called: " .. table.concat(recentHoles, ", ")) or ""
	return string.format("[%s] %s\n%s%s", phase, tostring(err), table.concat(lines, "\n"), holes)
end

-- Every boot reports into this test's own sandbox, which run.lua lists.
local function report(err)
	sandbox.errors[#sandbox.errors + 1] = describe(err)
end

-- The client runs each frame's OnEvent on its own: one that throws goes to the
-- error handler and the rest still hear the event.
local function fire(sb, event, ...)
	local frames = {}
	for i, frame in ipairs(sb.frames) do
		frames[i] = frame
	end
	for _, frame in ipairs(frames) do
		if frame.__events[event] then
			local fn = frame.__scripts.OnEvent
			if fn then
				xpcall(fn, report, frame, event, ...)
			end
		end
	end
end

local function drainTimers(sb)
	local guard = 0
	while sb.timers and #sb.timers > 0 and guard < 2000 do
		local fn = table.remove(sb.timers, 1)
		xpcall(fn, report)
		guard = guard + 1
	end
	return guard
end

-- ---------------------------------------------------------------------------
-- Globals
-- ---------------------------------------------------------------------------
-- Allowed: the addon namespace and its saved variables, named frames (the client
-- puts every named frame in _G itself), slash command and keybinding names (the
-- client reads them from _G), and the globals the embedded libraries are
-- documented to create.

local allowedNames = {
	GetMinimapShape = true, -- asked by addons that put buttons on the map
	KkthnxUI = "addon namespace (Core/Engine.lua)",
	KkthnxUIDB = "SavedVariables (KkthnxUI.toc)",
	LibStub = "Libraries/LibStub: the shared library registry, global by design",
	ClickCastFrames = "Libraries/oUF/ouf.lua: the click-cast registry Clique and other click-cast addons read",
}
local allowedPatterns = {
	{ "^SLASH_", "slash command names, read by the client from _G" },
	{ "^BINDING_", "keybinding labels, read by the client from _G" },
}

local function isFrame(v)
	return type(v) == "table" and rawget(v, "__events") ~= nil
end

local function newGlobals(sb, before)
	local unexpected = {}
	for k, v in pairs(sb.env) do
		-- Holes, Blizzard's own frames and hooked Blizzard functions stand for
		-- globals the client already has.
		local blizzard = isHole(v) or (isFrame(v) and rawget(v, "__blizzard")) or sb.hookedGlobals[k]
		if not blizzard and before[k] ~= v then
			local ok = allowedNames[k] or (isFrame(v) and rawget(v, "__name") == k)
			if not ok and type(k) == "string" then
				for _, p in ipairs(allowedPatterns) do
					if k:find(p[1]) then
						ok = true
						break
					end
				end
			end
			if not ok then
				unexpected[#unexpected + 1] = tostring(k) .. " (" .. type(v) .. ")"
			end
		end
	end
	table.sort(unexpected)
	return unexpected
end

-- ---------------------------------------------------------------------------
-- Boot
-- ---------------------------------------------------------------------------

local function boot(sb, label, class, savedDB)
	local env = sb.env
	phase = label .. ": setup"
	WoWAPI.install(sb, { class = class })
	env.geterrorhandler = function()
		return report
	end

	local before = {}
	for k, v in pairs(env) do
		before[k] = v
	end

	phase = label .. ": load"
	local loaded, failedFiles = 0, 0
	for _, path in ipairs(sb.loadList) do
		local chunk, err = G.loadfile(path)
		if not chunk then
			report("cannot compile " .. path .. ": " .. tostring(err))
			failedFiles = failedFiles + 1
		else
			setfenv(chunk, env)
			local ok = xpcall(function()
				chunk("KkthnxUI", sb.ns)
			end, report)
			if ok then
				loaded = loaded + 1
			else
				failedFiles = failedFiles + 1
			end
		end
	end
	check(failedFiles == 0, label .. ": " .. failedFiles .. " file(s) raised an error while loading")
	check(loaded == #sb.loadList, string.format("%s: loaded %d of %d files", label, loaded, #sb.loadList))

	local K = sb.ns[1]
	check(type(K) == "table" and env.KkthnxUI == sb.ns, label .. ": KkthnxUI global is the addon namespace")

	-- SavedVariables are read in just before ADDON_LOADED.
	phase = label .. ": ADDON_LOADED"
	env.KkthnxUIDB = savedDB
	fire(sb, "ADDON_LOADED", "KkthnxUI", false)
	drainTimers(sb)

	phase = label .. ": PLAYER_LOGIN"
	WoWAPI.setLoggedIn(sb)
	fire(sb, "PLAYER_LOGIN")
	drainTimers(sb)

	phase = label .. ": PLAYER_ENTERING_WORLD"
	fire(sb, "PLAYER_ENTERING_WORLD", savedDB == nil, savedDB ~= nil)
	local ran = drainTimers(sb)
	check(ran < 2000, label .. ": timers settle after login (a timer that queues itself forever?)")

	-- Load-on-demand Blizzard windows the UI skins or hooks, as the player opens them.
	phase = label .. ": ADDON_LOADED (Blizzard)"
	for _, name in ipairs(WoWAPI.loadedBlizzardAddOns) do
		fire(sb, "ADDON_LOADED", name, true)
	end
	drainTimers(sb)

	-- A minute of ordinary play: the events most handlers wait on, once each,
	-- with the payloads the client sends (Blizzard_APIDocumentationGenerated).
	phase = label .. ": play"
	for _, e in ipairs(WoWAPI.playEvents) do
		-- Lockdown starts after REGEN_DISABLED and ends before REGEN_ENABLED.
		if e[1] == "PLAYER_REGEN_ENABLED" then
			sb.inCombat = false
		end
		fire(sb, e[1], unpack(e, 2))
		if e[1] == "PLAYER_REGEN_DISABLED" then
			sb.inCombat = true
		end
		drainTimers(sb)
	end

	check(type(env.KkthnxUIDB) == "table", label .. ": KkthnxUIDB exists after login")
	local core = K and K.GetModule and K:GetModule("Core", true)
	check(core and core.__enabled == true, label .. ": Core module was enabled at PLAYER_LOGIN")
	check(type(env.SlashCmdList.KKTHNXUI) == "function", label .. ": /kk is registered")

	-- A style picked now waits for the reload, so two styles never mix.
	local general = sb.ns[2].General
	local drawn, picked = K.GetBorderStyle(), general.BorderStyle
	general.BorderStyle = drawn == "AzeriteUI" and "KkthnxUI" or "AzeriteUI"
	check(K.GetBorderStyle() == drawn, label .. ": the border style is fixed once the addon is up")
	general.BorderStyle = picked

	local unexpected = newGlobals(sb, before)
	check(#unexpected == 0, label .. ": unexpected globals created during boot and login: " .. table.concat(unexpected, ", "))
	return env.KkthnxUIDB
end

local function run()
	local saved = boot(sandbox, "warrior first login", "WARRIOR", nil)

	-- A /reload: the same character, its saved variables written out and read back.
	local reload = Sandbox.new(sandbox.loadList)
	boot(reload, "warrior reload", "WARRIOR", type(saved) == "table" and CopyTable(saved) or nil)

	local classes = {}
	for token in pairs(WoWAPI.classes) do
		if token ~= "WARRIOR" then
			classes[#classes + 1] = token
		end
	end
	table.sort(classes)
	for _, token in ipairs(classes) do
		boot(Sandbox.new(sandbox.loadList), token:lower() .. " first login", token, nil)
	end

	local errorCount = #sandbox.errors
	check(errorCount == 0, errorCount .. " Lua error(s) during the boots (listed as addon errors)")
end

Sandbox.holeCallHook = onHoleCall
local ok, err = xpcall(run, debug.traceback)
Sandbox.holeCallHook = nil
if not ok then
	error(err, 0)
end

if G.os.getenv("KKUI_BOOT_HOLES") then
	local list = {}
	for name, n in pairs(holeCounts) do
		list[#list + 1] = { name, n }
	end
	table.sort(list, function(a, b)
		return a[2] > b[2]
	end)
	for i = 1, #list do
		print(string.format("    %5d %s", list[i][2], list[i][1]))
	end
end
