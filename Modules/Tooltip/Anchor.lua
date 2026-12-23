--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/Anchor.lua
	Purpose:
		The movable anchor for the default tooltip position, with the cursor
		anchor and Hide In Combat options.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Tooltip")

local _G = _G
local CreateFrame = CreateFrame
local UIParent = UIParent
local hooksecurefunc = hooksecurefunc
local InCombatLockdown = InCombatLockdown
local IsInInstance = IsInInstance

-- Where a tooltip on the cursor sits over the fight. The world and its cities
-- keep it on the cursor.
local GROUP_CONTENT = { party = true, raid = true, pvp = true, arena = true, scenario = true }

local function InGroupContent()
	local inInstance, instanceType = IsInInstance()
	return inInstance and GROUP_CONTENT[instanceType] or false
end

-- Runs with the quality option off too, or an old color would stay.
local function ResetTipBorder(tt)
	local border = K.GetBorder(tt)
	if border then
		K.ResetBorderColor(border)
	end
end

function Module:SetupAnchor()
	-- Blizzard anchors GameTooltip again on each show, so the hook on
	-- GameTooltip_SetDefaultAnchor below points it here every time.
	local anchor = CreateFrame("Frame", "KKUI_TooltipAnchor", UIParent)
	anchor:SetSize(130, 34)

	-- The default place is 6px left of the bag bar, or the corner without one.
	-- KKUI_BagBar is made after this module and exists by PLAYER_ENTERING_WORLD.
	-- After a /reload in combat the bag bar waits for the fight to end, and so
	-- does this default.
	self:RegisterEventOnce("PLAYER_ENTERING_WORLD", function()
		local function DefaultPoint()
			local bagbar = _G.KKUI_BagBar
			return bagbar and { "BOTTOMRIGHT", bagbar, "BOTTOMLEFT", -6, 0 } or { "BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -220, 240 }
		end
		local mover = K.CreateMover(anchor, "GameTooltip", L["Tooltip"], DefaultPoint(), 130, 34)
		if not _G.KKUI_BagBar and InCombatLockdown() then
			K.DeferCombat("TooltipAnchor", function()
				K.SetMoverDefault(mover, DefaultPoint())
			end)
		end
	end)

	-- True while GameTooltip is placed by the default anchor, so Hide In Combat
	-- leaves tooltips that frames anchor themselves alone. Any new owner clears
	-- it.
	local defaultAnchored = false

	-- An item's quality color must not stick to the next tooltip. A HookScript on
	-- OnTooltipCleared taints the map POI widget build (GitHub #138). A
	-- hooksecurefunc on SetOwner is taint free and runs before any data is added,
	-- so later coloring wins.
	if _G.GameTooltip and _G.GameTooltip.SetOwner then
		hooksecurefunc(_G.GameTooltip, "SetOwner", function(tt)
			defaultAnchored = false
			ResetTipBorder(tt)
		end)
	end

	-- Chat links go into this tooltip one after another without a new owner, so
	-- it is also reset when its data comes in. The client runs this before the
	-- item post call, which then colors an item.
	local refTip = _G.ItemRefTooltip
	if refTip then
		if refTip.SetOwner then
			hooksecurefunc(refTip, "SetOwner", ResetTipBorder)
		end
		if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and TooltipDataProcessor.AllTypes then
			TooltipDataProcessor.AddTooltipPostCall(TooltipDataProcessor.AllTypes, function(tt)
				if tt == refTip then
					ResetTipBorder(tt)
				end
			end)
		end
	end

	hooksecurefunc("GameTooltip_SetDefaultAnchor", function(tt, parent)
		if C.Tooltip.CursorAnchor and not (C.Tooltip.CursorOutsideInstances and InGroupContent()) then
			tt:SetOwner(parent, "ANCHOR_CURSOR")
		else
			tt:SetOwner(parent, "ANCHOR_NONE")
			tt:ClearAllPoints()
			tt:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 0, 0)
		end
		-- A hooksecurefunc, not a script hook, and map POIs do not use this
		-- anchor, so nothing taints them.
		ResetTipBorder(tt)
		-- After our own SetOwner above, which clears it.
		defaultAnchored = tt == _G.GameTooltip
	end)

	-- The caller fills and shows the tooltip after anchoring it, so hiding in the
	-- anchor hook does nothing. Unit frames call Show after SetUnit, but the
	-- client shows world units without a Lua Show, so the data post call is
	-- watched too.
	local function HideIfCombat(tt)
		if defaultAnchored and tt == _G.GameTooltip and C.Tooltip.HideInCombat and InCombatLockdown() then
			tt:Hide()
		end
	end
	if _G.GameTooltip then
		hooksecurefunc(_G.GameTooltip, "Show", HideIfCombat)
	end
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and TooltipDataProcessor.AllTypes then
		TooltipDataProcessor.AddTooltipPostCall(TooltipDataProcessor.AllTypes, HideIfCombat)
	end
end
