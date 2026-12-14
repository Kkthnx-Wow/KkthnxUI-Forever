--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	Author: Josh "Kkthnx" Russell
	File: Core/Engine.lua
	Purpose:
		Boot the shared namespace and the module framework.
		K is the engine table, C is the config table, L is the locale table.
		Modules register through K:NewModule and receive a lightweight event
		dispatcher so no module needs its own hand rolled event frame.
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

K.Title = AddOnName
K.Version = C_AddOns.GetAddOnMetadata(AddOnName, "Version") or "dev"

-- Build tag for tracking day to day changes while the public Version stays put.
-- Bump this every time you push a change so a bug report can be pinned to an exact
-- build. Format is YYYY.MM.DD.N, N being the build number for that day.
K.Build = "2026.12.13.4"

-- oUF embeds itself onto our shared addon namespace, so it is reachable here
-- because every file in the addon receives the same private table.
K.oUF = Engine.oUF

_G.KkthnxUI = Engine

-- ---------------------------------------------------------------------------
-- Local caching
-- ---------------------------------------------------------------------------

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

-- ---------------------------------------------------------------------------
-- Client build
-- ---------------------------------------------------------------------------
-- This addon only runs on WoW Forever, so there is no client flavor to detect.
-- The interface number is kept for the bug report and the debug header.

local _, _, _, wowTOC = GetBuildInfo()
K.TOCVersion = wowTOC

-- ---------------------------------------------------------------------------
-- Safe call helper (never let one module break the chain)
-- ---------------------------------------------------------------------------

local function errorHandler(err)
	return geterrorhandler()(err)
end

local function safeCall(func, ...)
	if type(func) == "function" then
		return xpcall(func, errorHandler, ...)
	end
end
K.SafeCall = safeCall

-- ---------------------------------------------------------------------------
-- Merged updates
-- ---------------------------------------------------------------------------
-- K.Coalesce(key, delay, fn) runs fn once, delay seconds after the first call
-- (0 means the next frame). Calls made before it runs only swap in the newer fn,
-- so a burst of requests costs one run. The job is taken off before fn runs, so
-- fn may queue the key again for a later run. fn should read live state when it
-- runs, not what was true when it was queued.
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
		-- A cancel, or a cancel and a new call, leaves another job (or none) under
		-- the key. This timer then belongs to nothing and must not run it early.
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

-- ---------------------------------------------------------------------------
-- Module framework
-- ---------------------------------------------------------------------------
-- A module is a plain table with an OnEnable method. Modules can also declare
-- an OnInitialize method that runs once SavedVariables are ready. Each module
-- gets RegisterEvent / UnregisterEvent mixed in, backed by a single shared
-- dispatch frame that fans events out to the modules that asked for them.

local modules = {}        -- name -> module table
local moduleOrder = {}    -- ordered list for deterministic enable order
local moduleMixin = {}    -- shared methods mixed into every module

-- Shared event dispatch frame. One frame, one OnEvent, keyed by event then
-- module so registration and dispatch stay O(1) per handler.
local dispatch = CreateFrame("Frame")
-- event -> { [module] = { handler, ... } }
-- A module keeps a LIST of handlers per event, not a single one. Several files
-- share one module (Automation owns both AutoRepair and SellJunk, and both want
-- MERCHANT_SHOW), so storing one handler per module let whichever registered last
-- silently replace the other.
local eventMap = {}
-- module -> event -> frame, for RegisterUnitEvent below.
local unitFrames = {}
-- event -> modules in the order they first registered for it, and a set to keep
-- that list free of duplicates. Dispatch walks this list, not the map, so every
-- module sees an event in the same order on every login. pairs over the map has no
-- defined order, which made one module's handler race another's.
local eventOrder = {}
local inOrder = {}

local function CallHandler(module, handler, event, ...)
	if handler == true then
		-- No explicit handler. Call self[event](self, event, ...)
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
		-- A module that unregistered while this event was being dispatched has no
		-- list any more and is skipped.
		local list = handlers[module]
		if list then
			-- Only the handlers present when dispatch began run, so one added
			-- during it waits for the next event. A handler that unregisters
			-- itself (RegisterEventOnce) is removed with tremove, which shifts its
			-- next sibling into the same index. That index is then run again
			-- rather than stepped past, so the sibling is not skipped.
			local remaining = #list
			local i = 1
			while i <= remaining and i <= #list do
				local handler = list[i]
				-- One handler throwing must not stop the rest of the addon
				-- hearing the event. The error still goes to the error handler.
				xpcall(CallHandler, errorHandler, module, handler, event, ...)
				-- The module dropped the whole event, so its other handlers stop
				-- here too rather than running once more from this local list.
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

-- module:RegisterEvent("EVENT", handler)
--   handler may be a function, a method name string, or nil (uses self.EVENT).
--   Registering twice with the same handler is a no-op, so a re-run of a setup
--   function cannot stack duplicates.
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
	-- One that was already registered is marked shared: the feature leans on it
	-- but did not add it, so its stop leaves it alone, and the feature that did
	-- add it keeps it while this one still runs.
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

-- Drop this module's handlers for an event. Pass the handler to remove just that
-- one and leave the module's other handlers for the same event in place.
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

-- Unit events filtered by the game. The shared dispatch frame hears an event for
-- every unit, so a module that only cares about the player still ran its handler
-- for every nameplate and raid member. Each module and event gets its own frame
-- registered with RegisterUnitEvent instead. The unit list belongs to that frame,
-- so it is one unit set per module and event, the last call's. unitFrames is
-- declared with the other event tables above, since UnregisterAllEvents uses it.
-- Walks the list the way the shared dispatcher does, so a handler that removes
-- itself does not make its next sibling get skipped.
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

-- module:RegisterUnitEvent("UNIT_EVENT", handler, "unit1"[, "unit2"])
--   handler takes the same forms as RegisterEvent.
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

-- Removes one handler, or all of them for the event when handler is nil.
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

-- Register a one-shot event that unregisters itself after the first fire.
function moduleMixin:RegisterEventOnce(event, handler)
	local once
	once = function(mod, evt, ...)
		-- Remove only this wrapper, so a sibling handler the same module registered
		-- for the event keeps running.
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

-- Feature records hold { event, handler, unit event, shared }. Hooks and buckets
-- go in the same list with their record in the event slot and one of these in
-- the unit slot, so HandOver below needs no special case for them.
local HOOK, BUCKET = "hook", "bucket"

-- ---------------------------------------------------------------------------
-- Hooks that can be switched off
-- ---------------------------------------------------------------------------
-- hooksecurefunc and HookScript cannot be undone. Each module hooks a function
-- through one wrapper that checks a switch, so Unhook turns the switch off and a
-- later hook turns it back on with a new handler. The wrapper is made once per
-- module and hooked function, so switching a hook on and off never stacks
-- wrappers. A handler that errors goes to the error handler and does not break
-- the hooked call.
--   module:SecureHook(table, "method", handler)
--   module:SecureHook("GlobalFunction", handler)
--   module:HookScript(frame, "OnShow", handler)
-- handler is a function, called with the hooked call's own arguments as
-- hooksecurefunc calls it, or a method name, called as module:name(...).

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
		-- Already on. A feature that hooks it again leans on it but did not add
		-- it, so its stop leaves the hook on (as with events).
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
		-- Hook first: if the game refuses (no such function), nothing is stored.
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

-- Switch off this module's hook on a function or a frame script.
--   module:Unhook(table, "method"), module:Unhook("GlobalFunction"),
--   module:Unhook(frame, "OnShow")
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

function moduleMixin:UnhookAll()
	local list = moduleHooks[self]
	if list then
		for i = 1, #list do
			list[i].active = false
		end
	end
end

-- ---------------------------------------------------------------------------
-- Event buckets
-- ---------------------------------------------------------------------------
-- module:RegisterBucketEvent(events, interval, handler) collects every fire of
-- one event or a list of them for interval seconds from the first, then calls
-- handler(module, args) once. args counts each first event argument seen in that
-- window (a unit token, a bag id), so handler can update only what changed. A
-- secret or non-key argument is left out of args but still opens the window.
-- handler is a function or a method name. Returns a handle for UnregisterBucket.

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
	-- The bucket's own events are recorded as the bucket, not one by one, so a
	-- feature's stop also drops a window that is still collecting.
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

-- A feature inside a module that can be switched on and off without a reload.
-- StartFeature runs setup and records every event handler, bucket and hook
-- (SecureHook, HookScript) it registers on this module. StopFeature undoes
-- exactly those. A feature that also sets a CVar, reparents frames or owns
-- frames with their own events must undo that itself, or stay reload only.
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
	-- A setup that errored part way must not leave the feature marked running
	-- with half its handlers live. Undo what it did register.
	if not ok then
		self:StopFeature(key)
	end
end

-- Another running feature of this module that leans on the same handler. It
-- becomes the owner, so the handler comes off when that feature stops.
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

-- Create or fetch a module by name.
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

-- ---------------------------------------------------------------------------
-- Lifecycle driver
-- ---------------------------------------------------------------------------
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
	for _, module in ipairs(moduleOrder) do
		if module.OnInitialize then
			safeCall(module.OnInitialize, module)
		end
	end
end

-- A module that builds secure frames sets enableAfterCombat. Loading in combat
-- (a /reload mid fight) leaves the client refusing to create or configure those,
-- so such a module is enabled when combat ends instead.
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
