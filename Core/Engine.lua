--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	Author: Josh "Kkthnx" Russell
	File: Core/Engine.lua
	Purpose:
		The shared namespace and the module framework. K is the engine table,
		C the config table, L the locale table. Modules register through
		K:NewModule and share one event dispatcher, so none needs an event
		frame of its own.
-----------------------------------------------------------------------------]]

local AddOnName, Engine = ...

-- Shared namespace. Every file pulls these out by index, for example
--   local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]
local K = {}
local C = {}
local L = {}

Engine[1] = K
Engine[2] = C
Engine[3] = L

K.Version = C_AddOns.GetAddOnMetadata(AddOnName, "Version") or "dev"

-- Raise this with every push, so a bug report can be pinned to an exact build.
-- YYYY.MM.DD.N, N being the build number for that day.
K.Build = "2026.12.23.2"

-- oUF embeds itself into the private table every file of the addon receives.
K.oUF = Engine.oUF

_G.KkthnxUI = Engine

-- Local caching

local ipairs = ipairs
local pairs = pairs
local setmetatable = setmetatable
local tostring = tostring
local type = type
local next = next
local tinsert = table.insert
local tremove = table.remove
local wipe = wipe
local xpcall = xpcall
local geterrorhandler = geterrorhandler
local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local hooksecurefunc = hooksecurefunc
local canaccessvalue = canaccessvalue
local issecretvalue = issecretvalue
local C_Timer_After = C_Timer.After

-- Kept for the bug report and the debug header.
local _, _, _, wowTOC = GetBuildInfo()
K.TOCVersion = wowTOC

-- Safe calls

local function errorHandler(err)
	return geterrorhandler()(err)
end

local function safeCall(func, ...)
	if type(func) == "function" then
		return xpcall(func, errorHandler, ...)
	end
end
K.SafeCall = safeCall

-- Merged updates

-- K.Coalesce(key, delay, fn) runs the latest fn once, delay seconds after the
-- first call. fn may queue the key again, and should read live state, not what
-- held when queued.
local coalesceJobs = {}

local function coalesce(key, delay, fn)
	if key == nil or type(fn) ~= "function" then
		return
	end
	local job = coalesceJobs[key]
	if job then
		job.fn = fn
		return
	end
	job = { fn = fn }
	coalesceJobs[key] = job
	C_Timer_After(delay or 0, function()
		-- After a cancel this timer is stale and must not run a newer job early.
		if coalesceJobs[key] ~= job then
			return
		end
		coalesceJobs[key] = nil
		safeCall(job.fn)
	end)
end
K.Coalesce = coalesce

function K.CancelCoalesce(key)
	if key ~= nil then
		coalesceJobs[key] = nil
	end
end

function K.IsCoalescePending(key)
	return key ~= nil and coalesceJobs[key] ~= nil
end

-- Module framework

-- A module is a plain table with an OnEnable method, and optionally an
-- OnInitialize method that runs once SavedVariables are ready.

local modules = {} -- name -> module table
local moduleOrder = {} -- ordered list for deterministic enable order
local moduleMixin = {} -- shared methods mixed into every module

-- One frame for every module, keyed by event and then module.
local dispatch = CreateFrame("Frame")
-- event -> { [module] = { handler, ... } }
-- A list, because several files share one module: both AutoRepair and SellJunk
-- in Automation want MERCHANT_SHOW.
local eventMap = {}
-- module -> event -> frame, for RegisterUnitEvent below.
local unitFrames = {}
-- event -> modules in the order they first registered for it, and a set that
-- keeps the list free of duplicates. Dispatch walks this list, since pairs over
-- the map has no defined order and handlers would race.
local eventOrder = {}
local inOrder = {}

local function CallHandler(module, handler, event, ...)
	if handler == true then
		local fn = module[event]
		if fn then
			fn(module, event, ...)
		end
	elseif type(handler) == "string" then
		local fn = module[handler]
		if fn then
			fn(module, event, ...)
		end
	else
		handler(module, event, ...)
	end
end

dispatch:SetScript("OnEvent", function(_, event, ...)
	local handlers = eventMap[event]
	local order = eventOrder[event]
	if not handlers or not order then
		return
	end
	for m = 1, #order do
		local module = order[m]
		-- A module that unregistered during this dispatch has no list any more.
		local list = handlers[module]
		if list then
			-- A handler added during dispatch waits for the next event. One
			-- that unregisters itself (RegisterEventOnce) shifts its next
			-- sibling into the same index, which is then run again so the
			-- sibling is not skipped.
			local remaining = #list
			local i = 1
			while i <= remaining and i <= #list do
				local handler = list[i]
				-- One handler throwing must not stop the rest of the addon
				-- hearing the event.
				xpcall(CallHandler, errorHandler, module, handler, event, ...)
				-- The module dropped the whole event, so its other handlers
				-- stop here too.
				if handlers[module] ~= list then
					break
				end
				if list[i] == handler then
					i = i + 1
				else
					remaining = remaining - 1
				end
			end
		end
	end
end)

-- handler is a function, a method name, or nil for self.EVENT. Registering the
-- same handler twice does nothing, so a repeated setup cannot stack duplicates.
function moduleMixin:RegisterEvent(event, handler)
	local handlers = eventMap[event]
	if not handlers then
		handlers = {}
		eventMap[event] = handlers
		dispatch:RegisterEvent(event)
	end
	handler = handler or true
	local list = handlers[self]
	if not list then
		list = {}
		handlers[self] = list
	end
	-- Inside StartFeature, remember the handler so StopFeature can take it out.
	-- One that was already registered is marked shared, and this feature's stop
	-- leaves it alone.
	local recording = self.__recording
	for i = 1, #list do
		if list[i] == handler then
			if recording then
				recording[#recording + 1] = { event, handler, false, true }
			end
			return
		end
	end
	list[#list + 1] = handler
	if recording then
		recording[#recording + 1] = { event, handler, false }
	end

	local order = eventOrder[event]
	if not order then
		order = {}
		eventOrder[event] = order
		inOrder[event] = {}
	end
	if not inOrder[event][self] then
		inOrder[event][self] = true
		order[#order + 1] = self
	end
end

-- With a handler, removes only that one and leaves the module's others.
function moduleMixin:UnregisterEvent(event, handler)
	local handlers = eventMap[event]
	if not handlers then
		return
	end
	local list = handlers[self]
	if not list then
		return
	end
	if handler ~= nil then
		for i = #list, 1, -1 do
			if list[i] == handler then
				tremove(list, i)
			end
		end
		if #list > 0 then
			return
		end
	end
	handlers[self] = nil
	if not next(handlers) then
		eventMap[event] = nil
		eventOrder[event] = nil
		inOrder[event] = nil
		dispatch:UnregisterEvent(event)
	end
end

function moduleMixin:UnregisterAllEvents()
	local byEvent = unitFrames[self]
	if byEvent then
		for event, frame in pairs(byEvent) do
			wipe(frame.handlers)
			frame:UnregisterEvent(event)
		end
	end
	for event, handlers in pairs(eventMap) do
		if handlers[self] then
			handlers[self] = nil
			if not next(handlers) then
				eventMap[event] = nil
				eventOrder[event] = nil
				inOrder[event] = nil
				dispatch:UnregisterEvent(event)
			end
		end
	end
end

-- The shared dispatch frame hears an event for every nameplate and raid member,
-- so each module and event gets its own frame with RegisterUnitEvent. The frame
-- holds one unit set, the last call's.
local function UnitDispatch(frame, event, ...)
	local list = frame.handlers
	local remaining = #list
	local i = 1
	while i <= remaining and i <= #list do
		local handler = list[i]
		xpcall(CallHandler, errorHandler, frame.module, handler, event, ...)
		if list[i] == handler then
			i = i + 1
		else
			remaining = remaining - 1
		end
	end
end

-- handler takes the same forms as in RegisterEvent. unit2 is optional.
function moduleMixin:RegisterUnitEvent(event, handler, unit1, unit2)
	local byEvent = unitFrames[self]
	if not byEvent then
		byEvent = {}
		unitFrames[self] = byEvent
	end
	local frame = byEvent[event]
	if not frame then
		frame = CreateFrame("Frame")
		frame.module = self
		frame.handlers = {}
		frame:SetScript("OnEvent", UnitDispatch)
		byEvent[event] = frame
	end
	frame:RegisterUnitEvent(event, unit1, unit2)
	handler = handler or true
	local list = frame.handlers
	local recording = self.__recording
	for i = 1, #list do
		if list[i] == handler then
			if recording then
				recording[#recording + 1] = { event, handler, true, true }
			end
			return
		end
	end
	list[#list + 1] = handler
	if recording then
		recording[#recording + 1] = { event, handler, true }
	end
end

-- Without a handler, removes all of them for the event.
function moduleMixin:UnregisterUnitEvent(event, handler)
	local frame = unitFrames[self] and unitFrames[self][event]
	if not frame then
		return
	end
	local list = frame.handlers
	if handler ~= nil then
		for i = #list, 1, -1 do
			if list[i] == handler then
				tremove(list, i)
			end
		end
	else
		wipe(list)
	end
	if #list == 0 then
		frame:UnregisterEvent(event)
	end
end

function moduleMixin:RegisterEventOnce(event, handler)
	local once
	once = function(mod, evt, ...)
		-- Only this wrapper, so a sibling handler for the event keeps running.
		mod:UnregisterEvent(evt, once)
		if type(handler) == "string" then
			local fn = mod[handler]
			if fn then
				fn(mod, evt, ...)
			end
		elseif handler then
			handler(mod, evt, ...)
		else
			local fn = mod[evt]
			if fn then
				fn(mod, evt, ...)
			end
		end
	end
	self:RegisterEvent(event, once)
end

-- Feature records hold { event, handler, unit event, shared }. Hooks and
-- buckets put their record in the event slot and one of these in the unit slot,
-- so HandOver needs no special case.
local HOOK, BUCKET = "hook", "bucket"

-- Hooks

-- hooksecurefunc and HookScript cannot be undone, so each module and target
-- gets one wrapper with a switch: Unhook turns it off, hooking again turns it
-- back on without stacking.
--   module:SecureHook(table, "method", handler)
--   module:SecureHook("GlobalFunction", handler)
--   module:HookScript(frame, "OnShow", handler)
-- handler is a function (gets the hooked call's arguments) or a method name.

local GLOBAL = {}
-- kind ("func" or "script") -> target -> method or script -> module -> record.
-- Targets are weak, so a hooked frame or table that goes away is not held here.
local hookRegistry = {
	func = setmetatable({}, { __mode = "k" }),
	script = setmetatable({}, { __mode = "k" }),
}
-- module -> list of its records, for UnhookAll.
local moduleHooks = {}

local function RunHook(record, ...)
	if not record.active then
		return
	end
	local handler = record.handler
	if type(handler) == "string" then
		local module = record.module
		local fn = module[handler]
		if fn then
			xpcall(fn, errorHandler, module, ...)
		end
	else
		xpcall(handler, errorHandler, ...)
	end
end

local function FindHook(kind, target, method, module)
	local byTarget = hookRegistry[kind][target]
	local byMethod = byTarget and byTarget[method]
	return byMethod and byMethod[module]
end

local function Hook(module, kind, target, method, handler)
	if type(handler) ~= "function" and type(handler) ~= "string" then
		error("KkthnxUI hook: handler must be a function or a method name.", 3)
	end
	local recording = module.__recording
	local record = FindHook(kind, target, method, module)
	if record and record.active then
		-- Already on: this feature did not add it, so its stop leaves it on.
		record.handler = handler
		if recording then
			recording[#recording + 1] = { record, nil, HOOK, true }
		end
		return
	end
	if record then
		record.handler = handler
		record.active = true
	else
		record = { module = module, handler = handler, active = true }
		local function wrapper(...)
			RunHook(record, ...)
		end
		-- First, so nothing is stored when the game refuses (no such function).
		if kind == "script" then
			target:HookScript(method, wrapper)
		elseif target == GLOBAL then
			hooksecurefunc(method, wrapper)
		else
			hooksecurefunc(target, method, wrapper)
		end
		local byKind = hookRegistry[kind]
		byKind[target] = byKind[target] or {}
		byKind[target][method] = byKind[target][method] or {}
		byKind[target][method][module] = record
		local list = moduleHooks[module]
		if not list then
			list = {}
			moduleHooks[module] = list
		end
		list[#list + 1] = record
	end
	if recording then
		recording[#recording + 1] = { record, nil, HOOK }
	end
end

function moduleMixin:SecureHook(target, method, handler)
	if type(target) == "string" then
		target, method, handler = GLOBAL, target, method
	end
	Hook(self, "func", target, method, handler)
end

function moduleMixin:HookScript(frame, script, handler)
	Hook(self, "script", frame, script, handler)
end

-- Takes (table, "method"), ("GlobalFunction") or (frame, "OnShow").
function moduleMixin:Unhook(target, method)
	if type(target) == "string" then
		target, method = GLOBAL, target
	end
	local found = false
	for kind in pairs(hookRegistry) do
		local record = FindHook(kind, target, method, self)
		if record then
			record.active = false
			found = true
		end
	end
	return found
end

function moduleMixin:IsHooked(target, method)
	if type(target) == "string" then
		target, method = GLOBAL, target
	end
	for kind in pairs(hookRegistry) do
		local record = FindHook(kind, target, method, self)
		if record and record.active then
			return true
		end
	end
	return false
end

-- No module calls this today. It is kept as part of the module API, and
-- tests/test_engine_hooks.lua covers it.
function moduleMixin:UnhookAll()
	local list = moduleHooks[self]
	if list then
		for i = 1, #list do
			list[i].active = false
		end
	end
end

-- Event buckets

-- module:RegisterBucketEvent(events, interval, handler) calls handler(module,
-- args) once per window. args counts first event arguments (unit, bag ID), and
-- a secret one is left out.
-- No module uses buckets today, they use K.Coalesce. Kept as module API for a
-- handler that needs the counted arguments, and tests/test_engine_coalesce.lua
-- covers them.

local function FireBucket(bucket)
	if not bucket.live then
		return
	end
	local args = bucket.args
	bucket.args = {}
	local module, handler = bucket.module, bucket.handler
	if type(handler) == "string" then
		local fn = module[handler]
		if fn then
			fn(module, args)
		end
	else
		handler(module, args)
	end
end

function moduleMixin:RegisterBucketEvent(events, interval, handler)
	if type(events) == "string" then
		events = { events }
	end
	if type(handler) ~= "function" and type(handler) ~= "string" then
		error("RegisterBucketEvent: handler must be a function or a method name.", 2)
	end
	local bucket = { module = self, handler = handler, events = events, args = {}, live = true }
	local function fire()
		FireBucket(bucket)
	end
	bucket.collect = function(_, _, arg1)
		local kind = type(arg1)
		if (kind == "string" or kind == "number") and not (issecretvalue and issecretvalue(arg1)) and (not canaccessvalue or canaccessvalue(arg1)) and arg1 == arg1 then
			local args = bucket.args
			args[arg1] = (args[arg1] or 0) + 1
		end
		coalesce(bucket, interval, fire)
	end
	-- Recorded as the bucket and not one by one, so a feature's stop also drops
	-- a window that is still collecting.
	local recording = self.__recording
	self.__recording = nil
	for i = 1, #events do
		self:RegisterEvent(events[i], bucket.collect)
	end
	self.__recording = recording
	if recording then
		recording[#recording + 1] = { bucket, nil, BUCKET }
	end
	return bucket
end

function moduleMixin:UnregisterBucket(bucket)
	if type(bucket) ~= "table" or not bucket.live or bucket.module ~= self then
		return
	end
	bucket.live = false
	K.CancelCoalesce(bucket)
	for i = 1, #bucket.events do
		self:UnregisterEvent(bucket.events[i], bucket.collect)
	end
end

-- A feature that can be switched without a reload. StopFeature undoes the
-- events, buckets and hooks that setup registered on this module. CVars,
-- reparented frames and frames with their own events need their own undo.
function moduleMixin:StartFeature(key, setup, ...)
	local features = self.__features
	if not features then
		features = {}
		self.__features = features
	end
	if features[key] or type(setup) ~= "function" then
		return
	end
	local recorded = {}
	features[key] = recorded
	local previous = self.__recording
	self.__recording = recorded
	local ok = safeCall(setup, self, ...)
	self.__recording = previous
	-- A setup that errored part way must not leave half its handlers live.
	if not ok then
		self:StopFeature(key)
	end
end

-- Another running feature that leans on the same handler becomes the owner, so
-- the handler comes off when that feature stops.
local function HandOver(features, event, handler, unit)
	for _, recorded in pairs(features) do
		for i = 1, #recorded do
			local entry = recorded[i]
			if entry[1] == event and entry[2] == handler and entry[3] == unit then
				entry[4] = nil
				return true
			end
		end
	end
	return false
end

function moduleMixin:StopFeature(key)
	local features = self.__features
	local recorded = features and features[key]
	if not recorded then
		return false
	end
	features[key] = nil
	for i = 1, #recorded do
		local entry = recorded[i]
		-- entry: event, handler, unit event, shared (was there before this feature)
		if not entry[4] and not HandOver(features, entry[1], entry[2], entry[3]) then
			if entry[3] == HOOK then
				entry[1].active = false
			elseif entry[3] == BUCKET then
				self:UnregisterBucket(entry[1])
			elseif entry[3] then
				self:UnregisterUnitEvent(entry[1], entry[2])
			else
				self:UnregisterEvent(entry[1], entry[2])
			end
		end
	end
	return true
end

function moduleMixin:IsFeatureRunning(key)
	return self.__features ~= nil and self.__features[key] ~= nil
end

-- Creates the module, or returns the one of that name.
function K:NewModule(name)
	if modules[name] then
		return modules[name]
	end
	local module = setmetatable({ moduleName = name, enabledState = true }, { __index = moduleMixin })
	modules[name] = module
	tinsert(moduleOrder, module)
	return module
end

function K:GetModule(name, silent)
	local module = modules[name]
	if not module and not silent then
		error("K:GetModule: module '" .. tostring(name) .. "' does not exist.", 2)
	end
	return module
end

-- Lifecycle

-- OnInitialize runs on our ADDON_LOADED (SavedVariables ready).
-- OnEnable runs on PLAYER_LOGIN (game data ready), in registration order.

local initialized = false

local function InitializeModules()
	if initialized then
		return
	end
	initialized = true
	if K.SetupConfig then
		K:SetupConfig()
	end
	if K.LockBorderStyle then
		K.LockBorderStyle()
	end
	for _, module in ipairs(moduleOrder) do
		if module.OnInitialize then
			safeCall(module.OnInitialize, module)
		end
	end
end

-- A module that builds secure frames sets enableAfterCombat. After a /reload
-- mid fight the client refuses to create or configure those until combat ends.
local function EnableModules()
	for _, module in ipairs(moduleOrder) do
		if module.enabledState and not module.__enabled and module.OnEnable then
			module.__enabled = true
			if module.enableAfterCombat and InCombatLockdown() then
				K.DeferCombat("Enable:" .. module.moduleName, function()
					safeCall(module.OnEnable, module)
				end)
			else
				safeCall(module.OnEnable, module)
			end
		end
	end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == AddOnName then
			self:UnregisterEvent("ADDON_LOADED")
			InitializeModules()
		end
	elseif event == "PLAYER_LOGIN" then
		self:UnregisterEvent("PLAYER_LOGIN")
		InitializeModules()
		EnableModules()
	end
end)
