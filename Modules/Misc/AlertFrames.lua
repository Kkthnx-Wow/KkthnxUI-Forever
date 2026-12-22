--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/AlertFrames.lua
	Purpose:
		Collect Blizzard's alert popups (achievements, loot rolls, world quest
		rewards, and the rest) onto one movable anchor near the top of the screen,
		and make the group-loot roll bars stack in the same column with a
		configurable gap.

		Everything runs through hooksecurefunc, so no secure path is tainted. The
		anchor is a standard KkthnxUI mover, so it drags and resets like every
		other frame. Stacking sorts by the order alerts appeared, so a new popup
		always lands at the end of the column instead of jumping the queue.

-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("AlertFrames")

local _G = _G
local ipairs = ipairs
local select = select
local setmetatable = setmetatable
local wipe = wipe

local CreateFrame = CreateFrame
local UIParent = UIParent
local AlertFrame = AlertFrame
local GroupLootContainer = GroupLootContainer

-- Toast art (achievement/loot templates) carries transparent padding that reads
-- as an extra gap when we anchor frame edges, so trim pulls the stack tighter.
local STACK_ART_TRIM = 6

-- Current stacking direction, resynced from the mover before every anchor pass.
local POSITION, ANCHOR_POINT = "TOP", "BOTTOM"
local parentFrame

-- Monotonic counter stamped on each alert as it appears, so the stack keeps the
-- order alerts arrived in rather than pool-enumeration order.
local showSequence = 0
local showOrder = setmetatable({}, { __mode = "k" })
local hooksInstalled = false

local function IsActive()
	return C.AlertFrames and C.AlertFrames.Enable and parentFrame ~= nil
end

local function GetStackYOffset()
	local spacing = (C.AlertFrames.StackSpacing or 0) + STACK_ART_TRIM
	if POSITION == "TOP" then
		return -spacing
	end
	return spacing
end

-- ---------------------------------------------------------------------------
-- Stack ordering
--   Enumerate the active alerts of a pool, drop hidden ones (a frame can still
--   read active while its anchors are cleared mid-release), and order them by
--   appearance. Frame objects and GetTop() are never compared, tables cannot
--   use <, and cleared anchors make GetTop() nil or secret during release.
-- ---------------------------------------------------------------------------
local scratchAlerts = {}
local scratchSeen = {}
local scratchOrder = {}

-- One comparator for every anchor pass, rather than a new closure each time.
local function ByShowOrder(a, b)
	local orderA, orderB = showOrder[a] or 0, showOrder[b] or 0
	if orderA ~= orderB then
		return orderA < orderB
	end
	return (scratchOrder[a] or 0) < (scratchOrder[b] or 0)
end

local function QueuedAlertsInStackOrder(pool)
	wipe(scratchAlerts)
	wipe(scratchSeen)
	wipe(scratchOrder)
	local collectIdx = 0
	for alert in pool:EnumerateActive() do
		if alert:IsShown() and not scratchSeen[alert] then
			scratchSeen[alert] = true
			collectIdx = collectIdx + 1
			scratchOrder[alert] = collectIdx
			scratchAlerts[#scratchAlerts + 1] = alert
		end
	end
	table.sort(scratchAlerts, ByShowOrder)
	return scratchAlerts
end

-- ---------------------------------------------------------------------------
-- Anchor chain
-- ---------------------------------------------------------------------------
local function SetAlertPoint(self, relativeAlert)
	self:ClearAllPoints()
	self:SetPoint(POSITION, relativeAlert, ANCHOR_POINT, 0, GetStackYOffset())
end

-- Anchor pooled alerts by BOTTOM only. Blizzard's AdjustAnchors sets a BOTTOM
-- point in its own pool order without clearing ours, so a TOP point of ours
-- could tie two alerts together ("Cannot anchor to a region dependent on it").
-- Stacking down, the alert's own height moves its bottom below the one above.
local function SetPooledAlertPoint(alert, relativeAlert)
	alert:ClearAllPoints()
	local spacing = GetStackYOffset()
	if POSITION == "TOP" then
		local height = alert:GetHeight() or 0
		alert:SetPoint("BOTTOM", relativeAlert, "BOTTOM", 0, spacing - height)
	else
		alert:SetPoint("BOTTOM", relativeAlert, "TOP", 0, spacing)
	end
end
Module.SetPooledAlertPoint = SetPooledAlertPoint -- for the headless tests

local function AdjustQueuedAnchors(self, relativeAlert)
	local alerts = QueuedAlertsInStackOrder(self.alertFramePool)
	for i = 1, #alerts do
		SetPooledAlertPoint(alerts[i], relativeAlert)
		relativeAlert = alerts[i]
	end
	return relativeAlert
end

local function AdjustAnchors(self, relativeAlert)
	if self.alertFrame:IsShown() then
		SetAlertPoint(self.alertFrame, relativeAlert)
		return self.alertFrame
	end
	return relativeAlert
end

local function AdjustAnchorsNonAlert(self, relativeAlert)
	if self.anchorFrame:IsShown() then
		SetAlertPoint(self.anchorFrame, relativeAlert)
		return self.anchorFrame
	end
	return relativeAlert
end

-- Pick the anchor routine for a subsystem from how it stores its frames (pooled
-- queue, single alert frame, or a plain anchor frame). Blizzard's own subsystem
-- tables are only read, never written, so nothing in them carries our taint.
local function AdjustFor(subSystem, relativeAlert)
	if subSystem.alertFramePool then
		return AdjustQueuedAnchors(subSystem, relativeAlert)
	elseif not subSystem.anchorFrame then
		return AdjustAnchors(subSystem, relativeAlert)
	end
	return AdjustAnchorsNonAlert(subSystem, relativeAlert)
end

-- Flip stacking direction depending on which half of the screen the mover sits
-- in, then point the loot container at it.
local function SyncAnchorDirection()
	local y = select(2, parentFrame:GetCenter())
	local screenHeight = UIParent:GetTop()
	if y and screenHeight and y > screenHeight / 2 then
		POSITION, ANCHOR_POINT = "TOP", "BOTTOM"
	else
		POSITION, ANCHOR_POINT = "BOTTOM", "TOP"
	end

	if GroupLootContainer then
		GroupLootContainer:ClearAllPoints()
		GroupLootContainer:SetPoint(POSITION, parentFrame)
	end
end

-- Re-run the anchor chain from our mover after Blizzard's own pass has finished.
-- Blizzard has already sorted the subsystem list by then. The Talking Head is
-- skipped because Blizzard places it on its own.
local function RepositionAllAlerts(alertContainer)
	local relativeFrame = parentFrame
	for _, subSystem in ipairs(alertContainer.alertFrameSubSystems) do
		-- With our roll bars on, the game's roll container is invisible but still
		-- sized, so it is skipped rather than leaving an empty gap in the column.
		local skip = subSystem.anchorFrame == _G.TalkingHeadFrame or (K.LootRollActive and subSystem.anchorFrame == GroupLootContainer)
		if not skip then
			local resultFrame = AdjustFor(subSystem, relativeFrame)
			if not resultFrame or not resultFrame.IsInDefaultPosition or resultFrame:IsInDefaultPosition() then
				relativeFrame = resultFrame
			end
		end
	end
end

local OnGroupLootUpdate

-- The roll column is placed with our own function, not Blizzard's
-- GroupLootContainer_Update. That one also lays out the bottom managed container,
-- which holds the extra action button, and doing that from our hook in combat
-- would run Blizzard's layout as addon code.
local function OnUpdateAnchors(alertContainer)
	if not IsActive() then
		return
	end
	SyncAnchorDirection()
	RepositionAllAlerts(alertContainer)
	if GroupLootContainer then
		OnGroupLootUpdate(GroupLootContainer)
	end
end

-- Stack the group-loot roll bars in the same column and collapse to nothing when
-- there are no active rolls.
function OnGroupLootUpdate(self)
	if not IsActive() then
		return
	end
	-- Each roll frame owns reservedSize of the column, as in Blizzard's own stack,
	-- plus the user's gap. The gap used to be a multiplier on reservedSize, which
	-- at the default 0 put frames 60 apart and overlapped the 76 tall art.
	local dir = POSITION == "TOP" and -1 or 1
	local gap = C.AlertFrames.StackSpacing or 0
	local lastIdx
	for i = 1, self.maxIndex do
		local frame = self.rollFrames[i]
		if frame then
			frame:ClearAllPoints()
			frame:SetPoint("CENTER", self, POSITION, 0, dir * (self.reservedSize * (i - 0.5) + (i - 1) * gap))
			lastIdx = i
		end
	end

	if lastIdx then
		self:SetHeight(self.reservedSize * lastIdx + (lastIdx - 1) * gap)
		self:Show()
	else
		self:Hide()
	end
end

local function RefreshLayout()
	if not IsActive() then
		return
	end
	if AlertFrame and AlertFrame.UpdateAnchors then
		AlertFrame:UpdateAnchors()
	end
	if GroupLootContainer then
		OnGroupLootUpdate(GroupLootContainer)
	end
end

-- ---------------------------------------------------------------------------
-- Hook installation
-- ---------------------------------------------------------------------------
local function InstallHooks()
	if hooksInstalled then
		return
	end
	hooksInstalled = true

	GroupLootContainer:EnableMouse(false)
	GroupLootContainer.ignoreFramePositionManager = true

	hooksecurefunc(AlertFrame, "UpdateAnchors", OnUpdateAnchors)
	hooksecurefunc("GroupLootContainer_Update", OnGroupLootUpdate)

	-- Stamp appearance order so the stack keeps the sequence alerts arrived in.
	if _G.AlertFrame_ShowNewAlert then
		hooksecurefunc("AlertFrame_ShowNewAlert", function(frame)
			showSequence = showSequence + 1
			showOrder[frame] = showSequence
		end)
	end
end

-- ---------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------
-- Re-run when the stack-spacing slider changes so it applies live.
function Module:Refresh()
	RefreshLayout()
end

function Module:OnEnable()
	if not (C.AlertFrames and C.AlertFrames.Enable) then
		return
	end
	if self.setupDone then
		return
	end
	self.setupDone = true

	parentFrame = CreateFrame("Frame", nil, UIParent)
	parentFrame:SetSize(200, 30)
	-- Clear of the Group Tools button, which ends 50 below the top.
	K.CreateMover(parentFrame, "AlertFrames", L["Alert Frames"], { "TOP", UIParent, "TOP", 0, -56 })

	InstallHooks()
	RefreshLayout()
end
