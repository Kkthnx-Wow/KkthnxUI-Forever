--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/Anchor.lua
	Purpose:
		A movable anchor for the default tooltip position, set in the Move UI
		screen like every other frame, plus the cursor-anchor and hide-in-combat
		options.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Tooltip")

local _G = _G
local CreateFrame = CreateFrame
local UIParent = UIParent
local hooksecurefunc = hooksecurefunc
local InCombatLockdown = InCombatLockdown
local IsInInstance = IsInInstance

-- Dungeons, raids, battlegrounds and arenas, where a tooltip on the cursor sits
-- over the fight. The world and its cities keep it on the cursor.
local GROUP_CONTENT = { party = true, raid = true, pvp = true, arena = true, scenario = true }

local function InGroupContent()
	local inInstance, instanceType = IsInInstance()
	return inInstance and GROUP_CONTENT[instanceType] or false
end

-- Runs with the quality option off too, or a colour from before it was turned
-- off would stay.
local function ResetTipBorder(tt)
	local border = K.GetBorder(tt)
	if border then
		K.ResetBorderColor(border)
	end
end

function Module:SetupAnchor()
	-- Blizzard re-anchors GameTooltip on each show, so we re-point it to the
	-- anchor in the SetDefaultAnchor hook rather than attaching it once.
	local anchor = CreateFrame("Frame", "KKUI_TooltipAnchor", UIParent)
	anchor:SetSize(130, 34)

	-- Pin the mover 6px left of the bag bar, whose bottom already sits 6px above
	-- the micro menu, falling back to the corner when the bag bar is off.
	--
	-- The bag bar module is enabled after this one, so KKUI_BagBar does not exist
	-- yet. PLAYER_ENTERING_WORLD fires after every module has been enabled, which
	-- is the point where the frame is known to be there. After a /reload in combat
	-- the bag bar waits for the fight to end, and so does the tooltip's place by it.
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

	-- Reset the border on every tooltip show so a previous item's quality colour
	-- cannot stick to the next tooltip. The reference UIs reset on OnTooltipCleared
	-- through a secure script hook, but a raw HookScript there taints the map POI
	-- widget build (GitHub #138). SetOwner is a plain function, so hooksecurefunc on
	-- it is taint free, and it runs at the start of every show before any widget or
	-- item data is added, so the item and unit colouring that follows still wins.
	-- True while GameTooltip is placed by the default anchor, so Hide In Combat
	-- leaves tooltips that frames anchor themselves alone. Any new owner clears it.
	local defaultAnchored = false

	if _G.GameTooltip and _G.GameTooltip.SetOwner then
		hooksecurefunc(_G.GameTooltip, "SetOwner", function(tt)
			defaultAnchored = false
			ResetTipBorder(tt)
		end)
	end

	-- The tooltip of a clicked chat link. One link after another goes into it
	-- without a new owner, so it is also reset when its data comes in. The client
	-- runs this before the item post call, which then colours an item.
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
		-- Fresh border for each default-anchored tooltip so a previous unit or item
		-- colour does not carry over. Safe from here (a hooksecurefunc, not an insecure
		-- script hook), and map POIs do not use this anchor, so nothing taints them.
		ResetTipBorder(tt)
		-- Set after our own SetOwner above, which clears it.
		defaultAnchored = tt == _G.GameTooltip
	end)

	-- Hide In Combat. Hiding inside the anchor hook did nothing, since the caller
	-- fills and shows the tooltip after anchoring it. Unit frames call Show after
	-- SetUnit, world units are shown by the client with no Lua Show, so both the
	-- Show method and the data post call are watched.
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
