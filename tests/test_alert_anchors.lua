-- Alert stacking (Misc/AlertFrames.lua) never ties two pooled alerts together.
-- Blizzard's AdjustAnchors sets BOTTOM points in pool order without clearing,
-- so a TOP point of ours could close a loop, which is an error in game.

local env = sandbox.env
local DEPENDENT = "Cannot anchor to a region dependent on it"
local ALERT_HEIGHT = 64

-- Anchoring as the game does it: one point per point name (a second SetPoint
-- with the same name replaces the first), and no anchor to a region that hangs
-- from the frame being placed, through any of its points.

local function PointsOf(frame)
	if type(frame) ~= "table" then
		return {}
	end
	local own = rawget(frame, "points")
	if own then
		return own
	end
	-- A sandbox frame (the mover, our parent frame) keeps an array of SetPoint args.
	local out = {}
	for _, p in ipairs(rawget(frame, "__points") or {}) do
		local rel = p[2]
		if type(rel) == "string" then
			rel = env[rel]
		end
		out[#out + 1] = { relativeTo = rel }
	end
	return out
end

local function DependsOn(frame, target, seen)
	if frame == target then
		return true
	end
	seen = seen or {}
	if type(frame) ~= "table" or seen[frame] then
		return false
	end
	seen[frame] = true
	for _, p in pairs(PointsOf(frame)) do
		if p.relativeTo and DependsOn(p.relativeTo, target, seen) then
			return true
		end
	end
	return false
end

local Region = {}
Region.__index = Region
function Region:SetPoint(point, relativeTo, relativePoint, x, y)
	if relativeTo and DependsOn(relativeTo, self) then
		error("Action[SetPoint] failed because[" .. DEPENDENT .. "]", 2)
	end
	self.points[point] = { relativeTo = relativeTo, relativePoint = relativePoint or point, x = x or 0, y = y or 0 }
end
function Region:ClearAllPoints()
	self.points = {}
end
function Region:GetNumPoints()
	local n = 0
	for _ in pairs(self.points) do
		n = n + 1
	end
	return n
end
function Region:GetHeight()
	return ALERT_HEIGHT
end
function Region:Show()
	self.shown = true
end
function Region:Hide()
	self.shown = false
end
function Region:IsShown()
	return self.shown
end

local function NewRegion(name)
	return setmetatable({ name = name, points = {}, shown = false }, Region)
end

-- Blizzard's side: one recipe-alert queue in the container, a pool whose
-- enumeration order the test sets, and the container's UpdateAnchors.

local active = {} -- pool enumeration order
local pool = {}
function pool:EnumerateActive()
	local i = 0
	return function()
		i = i + 1
		return active[i]
	end
end

local queue = { alertFramePool = pool }
-- AlertFrameQueueMixin:AdjustAnchors, Blizzard_FrameXML/Mainline/AlertFrames.lua:250.
function queue:AdjustAnchors(relativeAlert)
	for alertFrame in self.alertFramePool:EnumerateActive() do
		alertFrame:SetPoint("BOTTOM", relativeAlert, "TOP", 0, 10)
		relativeAlert = alertFrame
	end
	return relativeAlert
end

local AlertFrame = NewRegion("AlertFrame")
AlertFrame.alertFrameSubSystems = { queue }
AlertFrame.baseAnchorFrame = AlertFrame
-- AlertContainerMixin:UpdateAnchors (CleanAnchorPriorities left out).
function AlertFrame:UpdateAnchors()
	local relativeFrame = self.baseAnchorFrame
	for _, subSystem in ipairs(self.alertFrameSubSystems) do
		local resultFrame = subSystem:AdjustAnchors(relativeFrame)
		if not resultFrame or not resultFrame.IsInDefaultPosition or resultFrame:IsInDefaultPosition() then
			relativeFrame = resultFrame
		end
	end
end
local blizzardUpdateAnchors = AlertFrame.UpdateAnchors
env.AlertFrame = AlertFrame

env.AlertFrame_ShowNewAlert = function(frame)
	frame:Show()
end

local GroupLootContainer = sandbox.newFrame(sandbox, "Frame", "GroupLootContainer")
GroupLootContainer.rollFrames, GroupLootContainer.reservedSize, GroupLootContainer.maxIndex = {}, 100, 0

-- The mover sits in the top half of a 1080 tall screen, so alerts stack down
-- (POSITION "TOP" in the module). The sentinel keeps an unhandled key on the
-- sandbox's default lookup rather than reading nil.
sandbox.frameIndexNil = {}
sandbox.frameIndex = function(frame, k)
	if k == "GetCenter" then
		return function()
			return 960, 1000
		end
	elseif k == "GetTop" then
		return function()
			return 1080
		end
	end
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/Misc/AlertFrames.lua")
local Module = sandbox:module("AlertFrames")
C.AlertFrames.Enable = true
C.AlertFrames.StackSpacing = 0
Module:OnEnable()

check(type(Module.SetPooledAlertPoint) == "function", "the module exposes SetPooledAlertPoint")
check(rawget(AlertFrame, "UpdateAnchors") ~= blizzardUpdateAnchors, "the module post-hooks AlertFrame:UpdateAnchors")

-- Our parent frame is the region the first alert hangs from after our pass.
local function Update(label)
	local ok, err = pcall(AlertFrame.UpdateAnchors, AlertFrame)
	check(ok, label .. ": no SetPoint error: " .. tostring(err))
	return ok
end

local function Release(alert)
	-- Pool reset hides the frame and clears its points.
	alert:Hide()
	alert:ClearAllPoints()
	for i = #active, 1, -1 do
		if active[i] == alert then
			table.remove(active, i)
		end
	end
end

local function Acquire(alert, atFront)
	if atFront then
		table.insert(active, 1, alert)
	else
		active[#active + 1] = alert
	end
	env.AlertFrame_ShowNewAlert(alert)
end

-- Each alert has one point, BOTTOM, and the chain runs in show order from the
-- mover's parent frame down the screen.
local SPACING = (C.AlertFrames.StackSpacing or 0) + 6
local function CheckChain(label, ...)
	local chain = { ... }
	local root
	for i, alert in ipairs(chain) do
		check(alert:GetNumPoints() == 1, string.format("%s: %s keeps exactly one point (has %d)", label, alert.name, alert:GetNumPoints()))
		local p = alert.points.BOTTOM
		check(p ~= nil, label .. ": " .. alert.name .. " is anchored by its BOTTOM")
		if p then
			if i == 1 then
				root = p.relativeTo
				check(root ~= nil and rawget(root, "points") == nil and root ~= AlertFrame, label .. ": the first alert hangs from our parent frame, not Blizzard's container")
			else
				check(p.relativeTo == chain[i - 1], label .. ": " .. alert.name .. " hangs from " .. chain[i - 1].name)
			end
			-- stylua: ignore
			check(p.relativePoint == "BOTTOM" and p.y == -SPACING - ALERT_HEIGHT,
				string.format("%s: %s sits one alert height plus the gap below (%s %s)", label, alert.name, tostring(p.relativePoint), tostring(p.y)))
		end
	end
end

local A, B, C3 = NewRegion("A"), NewRegion("B"), NewRegion("C")

-- Two recipe alerts, pool order matching show order.
Acquire(A)
Acquire(B)
if Update("A, B in pool order") then
	CheckChain("A, B in pool order", A, B)
end

-- After a release/acquire elsewhere the pool enumerates B before A.
active = { B, A }
for i = 1, 4 do
	if Update("pool order B, A, pass " .. i) then
		CheckChain("pool order B, A, pass " .. i, A, B)
	end
end

-- A expires and a third recipe C takes its pooled slot at the front.
Release(A)
Acquire(C3, true)
for i = 1, 3 do
	if Update("C replaces A, pass " .. i) then
		CheckChain("C replaces A, pass " .. i, B, C3)
	end
end
active = { B, C3 }
if Update("C replaces A, pool order B, C") then
	CheckChain("C replaces A, pool order B, C", B, C3)
end
