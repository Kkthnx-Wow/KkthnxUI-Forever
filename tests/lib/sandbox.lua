--[[-----------------------------------------------------------------------------
	A fake game for headless tests. Each test file gets a fresh Sandbox.

	Any global the sandbox does not define is a "hole": callable, indexable and
	assignable, so addon code that only touches the game in passing still loads.
	Define the API a test actually depends on as a real value first, e.g.
		sandbox.env.UnitLevel = function() return 60 end

	sandbox:load("Modules/Chat/Filter.lua")   run one addon file (name, ns varargs)
	sandbox:loadCore()                         Engine, locales, API, Defaults, Config
	sandbox:setupConfig(savedDB)               build C from Defaults (+ a saved table)
	sandbox:fire("PLAYER_LOGIN", ...)          send an event to every fake frame
	sandbox:module("Bags")                     K:GetModule
	sandbox.errors                             errors passed to geterrorhandler
	sandbox.newFrame(sb, type, name, parent)   make a fake frame without CreateFrame
	sb.frameIndex / sb.onCreateFrame           optional lookup of other frame keys and
	                                           a CreateFrame hook (tests/lib/wowapi.lua)
	Sandbox.holeOf(name)                       make a hole by hand
-----------------------------------------------------------------------------]]

local Sandbox = {}
Sandbox.__index = Sandbox

-- ---------------------------------------------------------------------------
-- Holes
-- ---------------------------------------------------------------------------

local holeMeta = {}
local function newHole(name)
	return setmetatable({ __holeName = name }, holeMeta)
end
holeMeta.__index = function(self, k)
	local h = newHole(tostring(rawget(self, "__holeName")) .. "." .. tostring(k))
	rawset(self, k, h)
	return h
end
holeMeta.__call = function(self, ...)
	-- A test can watch which holes get called (tests/test_boot_all.lua does, to
	-- name the missing API behind an error). Unset, a call is inert as before.
	if Sandbox.holeCallHook then
		Sandbox.holeCallHook(self, ...)
	end
	return nil
end
holeMeta.__tostring = function(self)
	return "<hole " .. tostring(rawget(self, "__holeName")) .. ">"
end
holeMeta.__concat = function(a, b)
	return tostring(a) .. tostring(b)
end

Sandbox.holeOf = newHole

local function isHole(v)
	return type(v) == "table" and getmetatable(v) == holeMeta
end
Sandbox.isHole = isHole

-- ---------------------------------------------------------------------------
-- Fake frames
-- ---------------------------------------------------------------------------

local function newFrame(sb, frameType, name, parent)
	local frame = {
		__events = {},
		__scripts = {},
		__shown = true,
		__type = frameType or "Frame",
		__name = name,
		__parent = parent,
		__points = {},
	}
	local methods = {}
	function methods:RegisterEvent(e)
		self.__events[e] = true
	end
	function methods:RegisterUnitEvent(e)
		self.__events[e] = true
	end
	function methods:UnregisterEvent(e)
		self.__events[e] = nil
	end
	function methods:UnregisterAllEvents()
		self.__events = {}
	end
	function methods:IsEventRegistered(e)
		return self.__events[e] == true
	end
	function methods:SetScript(s, fn)
		self.__scripts[s] = fn
	end
	function methods:GetScript(s)
		return self.__scripts[s]
	end
	function methods:HookScript(s, fn)
		local old = self.__scripts[s]
		self.__scripts[s] = old and function(...)
			old(...)
			fn(...)
		end or fn
	end
	function methods:HasScript()
		return true
	end
	function methods:Show()
		self.__shown = true
	end
	function methods:Hide()
		self.__shown = false
	end
	function methods:SetShown(v)
		self.__shown = v and true or false
	end
	function methods:IsShown()
		return self.__shown
	end
	function methods:IsVisible()
		return self.__shown
	end
	function methods:GetName()
		return self.__name
	end
	function methods:GetParent()
		return self.__parent
	end
	function methods:SetParent(p)
		self.__parent = p
	end
	function methods:GetObjectType()
		return self.__type
	end
	function methods:IsObjectType(t)
		return t == self.__type or t == "Frame"
	end
	function methods:SetPoint(...)
		self.__points[#self.__points + 1] = { ... }
	end
	function methods:ClearAllPoints()
		self.__points = {}
	end
	function methods:GetNumPoints()
		return #self.__points
	end
	function methods:GetPoint(i)
		local p = self.__points[i or 1]
		if p then
			return unpack(p)
		end
	end
	function methods:SetText(t)
		self.__text = t
	end
	function methods:GetText()
		return self.__text
	end
	function methods:SetAlpha(a)
		self.__alpha = a
	end
	function methods:GetAlpha()
		return self.__alpha or 1
	end
	function methods:SetScale(s)
		self.__scale = s
	end
	function methods:GetScale()
		return self.__scale or 1
	end
	function methods:GetEffectiveScale()
		return self.__scale or 1
	end
	function methods:SetWidth(w)
		self.__w = w
	end
	function methods:SetHeight(h)
		self.__h = h
	end
	function methods:SetSize(w, h)
		self.__w, self.__h = w, h or w
	end
	function methods:GetWidth()
		return self.__w or 0
	end
	function methods:GetHeight()
		return self.__h or 0
	end
	function methods:GetSize()
		return self.__w or 0, self.__h or 0
	end
	function methods:GetFrameLevel()
		return 1
	end
	function methods:GetFrameStrata()
		return "MEDIUM"
	end
	function methods:IsProtected()
		return false
	end
	function methods:IsForbidden()
		return false
	end
	local function child(kind)
		return function(self, childName)
			return newFrame(sb, kind, childName, self)
		end
	end
	methods.CreateTexture = child("Texture")
	methods.CreateFontString = child("FontString")
	methods.CreateMaskTexture = child("MaskTexture")
	methods.CreateLine = child("Line")
	methods.CreateAnimationGroup = child("AnimationGroup")
	methods.CreateAnimation = child("Animation")

	setmetatable(frame, {
		__index = function(self, k)
			local m = methods[k]
			if m then
				return m
			end
			-- A test can take over the lookup of every other key for this sandbox
			-- (tests/lib/wowapi.lua does). Returning sb.frameIndexNil means nil.
			if sb.frameIndex then
				local v = sb.frameIndex(self, k)
				if v == sb.frameIndexNil then
					return nil
				elseif v ~= nil then
					return v
				end
			end
			-- Any other widget method: a no-op that returns nothing. Our own
			-- KKUI_ fields are nil until set, as in game.
			if type(k) == "string" and k:match("^[A-Z]") and not k:match("^KKUI_") then
				return function() end
			end
		end,
	})
	sb.frames[#sb.frames + 1] = frame
	if name then
		sb.env[name] = frame
	end
	return frame
end

Sandbox.newFrame = function(sb, frameType, name, parent)
	return newFrame(sb, frameType, name, parent)
end

-- ---------------------------------------------------------------------------
-- Environment
-- ---------------------------------------------------------------------------

local function strsplit(sep, str, limit)
	local out, start, count = {}, 1, 1
	while true do
		local s, e = str:find(sep, start, true)
		if not s or (limit and count >= limit) then
			out[#out + 1] = str:sub(start)
			break
		end
		out[#out + 1] = str:sub(start, s - 1)
		start = e + 1
		count = count + 1
	end
	return unpack(out)
end

local function strtrim(s, chars)
	chars = chars or " \t\r\n"
	local set = "[" .. chars:gsub("[%]%^%-]", "%%%0") .. "]"
	return (s:gsub("^" .. set .. "+", ""):gsub(set .. "+$", ""))
end

local function wipe(t)
	for k in pairs(t) do
		t[k] = nil
	end
	return t
end

local function copyTable(t)
	if type(t) ~= "table" then
		return t
	end
	local out = {}
	for k, v in pairs(t) do
		out[k] = copyTable(v)
	end
	return out
end

function Sandbox.new(loadList)
	local sb = setmetatable({ frames = {}, errors = {}, loadList = loadList or {}, ns = {} }, Sandbox)
	local env = {}
	sb.env = env

	for _, k in ipairs({
		"assert", "error", "ipairs", "next", "pairs", "pcall", "print", "rawequal", "rawget", "rawset",
		"select", "setmetatable", "getmetatable", "tonumber", "tostring", "type", "unpack", "xpcall",
		"loadstring", "setfenv", "getfenv", "string", "table", "math", "bit", "coroutine", "debug", "os",
	}) do
		env[k] = _G[k]
	end
	env._G = env
	env.date, env.time = os.date, os.time
	env.format, env.gsub, env.strfind, env.strmatch, env.gmatch =
		string.format, string.gsub, string.find, string.match, string.gmatch
	env.strsub, env.strlen, env.strlower, env.strupper, env.strrep, env.strbyte, env.strchar =
		string.sub, string.len, string.lower, string.upper, string.rep, string.byte, string.char
	env.strsplit, env.strtrim = strsplit, strtrim
	env.strjoin = function(sep, ...)
		return table.concat({ ... }, sep)
	end
	env.tinsert, env.tremove, env.sort, env.tconcat = table.insert, table.remove, table.sort, table.concat
	env.floor, env.ceil, env.abs, env.min, env.max, env.sqrt = math.floor, math.ceil, math.abs, math.min, math.max, math.sqrt
	env.mod = math.fmod
	env.random = math.random
	env.wipe = wipe
	env.CopyTable = copyTable
	env.tContains = function(t, v)
		for _, x in pairs(t) do
			if x == v then
				return true
			end
		end
		return false
	end
	env.Mixin = function(obj, ...)
		for i = 1, select("#", ...) do
			for k, v in pairs((select(i, ...))) do
				obj[k] = v
			end
		end
		return obj
	end
	env.CreateFromMixins = function(...)
		return env.Mixin({}, ...)
	end

	sb.clock = 1000
	env.GetTime = function()
		return sb.clock
	end
	env.GetServerTime = function()
		return os.time()
	end
	env.debugprofilestop = function()
		return sb.clock * 1000
	end
	env.geterrorhandler = function()
		return function(err)
			sb.errors[#sb.errors + 1] = err
		end
	end
	env.seterrorhandler = function() end
	env.issecretvalue = function()
		return false
	end
	env.canaccessvalue = function()
		return true
	end
	env.issecurevariable = function()
		return true
	end
	env.InCombatLockdown = function()
		return sb.inCombat or false
	end
	env.hooksecurefunc = function(a, b, c)
		local tbl, key, fn = a, b, c
		if type(a) == "string" then
			tbl, key, fn = env, a, b
		end
		-- A widget method comes from the metatable, not from the frame itself.
		local old = rawget(tbl, key)
		if old == nil and tbl ~= env then
			old = tbl[key]
		end
		if type(old) == "function" then
			rawset(tbl, key, function(...)
				local r = { old(...) }
				fn(...)
				return unpack(r)
			end)
		end
	end
	env.GetLocale = function()
		return "enUS"
	end
	env.GetBuildInfo = function()
		return "1.60.1", "71091", "Dec 1 2026", 16001
	end
	env.UnitName = function()
		return "Tester", nil
	end
	env.UnitClass = function()
		return "Warrior", "WARRIOR", 1
	end
	env.UnitRace = function()
		return "Human", "Human", 1
	end
	env.UnitFactionGroup = function()
		return "Alliance", "Alliance"
	end
	env.UnitLevel = function()
		return 60
	end
	env.UnitGUID = function()
		return "Player-1-00000001"
	end
	env.GetRealmName = function()
		return "Test Realm"
	end
	env.GetNormalizedRealmName = function()
		return "TestRealm"
	end
	env.GetPhysicalScreenSize = function()
		return 1920, 1080
	end
	env.GetScreenWidth = function()
		return 1920
	end
	env.GetScreenHeight = function()
		return 1080
	end
	env.C_AddOns = {
		GetAddOnMetadata = function(_, field)
			return field == "Version" and "test" or nil
		end,
		IsAddOnLoaded = function()
			return false
		end,
		GetAddOnEnableState = function()
			return 0
		end,
	}
	env.C_Timer = {
		After = function(_, fn)
			sb.timers = sb.timers or {}
			sb.timers[#sb.timers + 1] = fn
		end,
		NewTimer = function(_, fn)
			sb.timers = sb.timers or {}
			local cancelled = false
			sb.timers[#sb.timers + 1] = function()
				if not cancelled then
					fn()
				end
			end
			return { Cancel = function()
				cancelled = true
			end, IsCancelled = function()
				return cancelled
			end }
		end,
		NewTicker = function()
			return { Cancel = function() end, IsCancelled = function()
				return false
			end }
		end,
	}
	env.CreateFrame = function(frameType, name, parent, template)
		local frame = newFrame(sb, frameType, name, parent)
		-- sb.onCreateFrame lets a test give templated frames their children.
		if sb.onCreateFrame then
			sb.onCreateFrame(frame, frameType, name, parent, template)
		end
		return frame
	end
	env.UIParent = newFrame(sb, "Frame", "UIParent")
	env.WorldFrame = newFrame(sb, "Frame", "WorldFrame")
	env.SlashCmdList = {}
	env.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
	env.RAID_CLASS_COLORS = setmetatable({}, {
		__index = function()
			return { r = 1, g = 1, b = 1, colorStr = "ffffffff" }
		end,
	})

	setmetatable(env, {
		__index = function(t, k)
			local h = newHole(k)
			rawset(t, k, h)
			return h
		end,
	})
	return sb
end

-- Drain C_Timer.After callbacks queued so far (and any they queue).
function Sandbox:runTimers()
	local guard = 0
	while self.timers and #self.timers > 0 and guard < 1000 do
		local fn = table.remove(self.timers, 1)
		fn()
		guard = guard + 1
	end
end

function Sandbox:load(path)
	local chunk, err = loadfile(path)
	if not chunk then
		error("cannot load " .. path .. ": " .. tostring(err), 2)
	end
	setfenv(chunk, self.env)
	return chunk("KkthnxUI", self.ns)
end

-- Load every file in load order up to (not including) the first module or GUI
-- file: the engine, locales, API, Defaults, Config and the core services.
-- Libraries are skipped; tests that need one load it themselves.
function Sandbox:loadCore()
	for _, path in ipairs(self.loadList) do
		if path:find("^Config/GUI/") or path:find("^Modules/") then
			break
		end
		if not path:find("^Libraries/") then
			local ok, err = pcall(self.load, self, path)
			if not ok then
				error("core file failed to load: " .. path .. ": " .. tostring(err), 2)
			end
		end
	end
	self.K, self.C, self.L = self.ns[1], self.ns[2], self.ns[3]
	return self.K, self.C, self.L
end

function Sandbox:setupConfig(saved)
	self.env.KkthnxUIDB = saved or {}
	if self.K and self.K.SetupConfig then
		self.K:SetupConfig()
	end
	return self.C
end

function Sandbox:module(name)
	return self.K:GetModule(name, true)
end

function Sandbox:fire(event, ...)
	for _, frame in ipairs(self.frames) do
		if frame.__events[event] then
			local fn = frame.__scripts.OnEvent
			if fn then
				fn(frame, event, ...)
			end
		end
	end
end

return Sandbox
