--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Minimap/Tracking.lua
	Purpose:
		The minimap right-click context menu: a Tracking submenu of live toggles
		plus calendar and clock window shortcuts, built with the modern MenuUtil
		descriptor API. Left-click still pings the map.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local Module = K:GetModule("Minimap")

local _G = _G
local ToggleCalendar = _G.ToggleCalendar
local ToggleTimeManager = _G.ToggleTimeManager
local C_Minimap = _G.C_Minimap
local CreateFrame = _G.CreateFrame
local ipairs = ipairs
local InCombatLockdown = _G.InCombatLockdown

local Minimap = _G.Minimap

-- Toggle one tracking type by index using the verified C_Minimap API.
local function IsTracking(index)
	local info = C_Minimap and C_Minimap.GetTrackingInfo(index)
	return info and info.active
end
-- Toggle through MinimapUtil, the way Blizzard's own tracking menu does. Some
-- filters (a handful of gathering and quest trackings) are backed by a saved
-- setting, so a plain C_Minimap.SetTracking is re-asserted from that setting and
-- the toggle appears to revert (GitHub #135). MinimapUtil syncs the setting too.
local function SetTracking(index)
	local util = _G.MinimapUtil
	if util and util.SetTrackingFilterByFilterIndex then
		util.SetTrackingFilterByFilterIndex(index, not IsTracking(index))
	elseif C_Minimap and C_Minimap.SetTracking then
		C_Minimap.SetTracking(index, not IsTracking(index))
	end
end

-- Offer the same filters Blizzard's own tracking menu does. Quest POIs and
-- completed account quests are meant to stay on and Target is set by the game,
-- so only the optional townsfolk filters and spell trackings are listed, unless
-- the minimapTrackingShowAll setting asks for everything.
local function CanShow(index, showAll)
	if showAll then
		return true
	end
	local constants = _G.MinimapConstants
	if not (constants and constants.OPTIONAL_FILTERS and C_Minimap.GetTrackingFilter) then
		return true
	end
	local filter = C_Minimap.GetTrackingFilter(index)
	if not filter then
		return false
	end
	return constants.OPTIONAL_FILTERS[filter.filterID] or filter.spellID ~= nil
end

-- A realm can turn in-game tracking off, and Blizzard then builds no menu.
local function TrackingDisabled()
	local rules = _G.C_GameRules
	local rule = _G.Enum and _G.Enum.GameRule and _G.Enum.GameRule.IngameTrackingDisabled
	return rules and rules.IsGameRuleActive and rule and rules.IsGameRuleActive(rule) or false
end

-- Build the right-click context menu.
local function BuildMenu(_, root)
	root:CreateTitle(_G.MINIMAP_LABEL or "Minimap")

	if C_Minimap and C_Minimap.GetNumTrackingTypes and not TrackingDisabled() then
		local showAll = _G.GetCVarBool and _G.GetCVarBool("minimapTrackingShowAll")
		local tracking = root:CreateButton(_G.TRACKING or "Tracking")
		for i = 1, C_Minimap.GetNumTrackingTypes() do
			local info = C_Minimap.GetTrackingInfo(i)
			if info and info.name and info.name ~= "" and CanShow(i, showAll) then
				tracking:CreateCheckbox(info.name, IsTracking, SetTracking, i)
			end
		end
	end

	root:CreateButton(L["Calendar"], function()
		if ToggleCalendar then
			ToggleCalendar()
		end
	end)
	root:CreateButton(_G.TIMEMANAGER_TITLE or L["Stopwatch"], function()
		if ToggleTimeManager then
			ToggleTimeManager()
		end
	end)

	-- The addons that open from Blizzard's addon compartment, which the square
	-- map hides. Each entry runs the compartment's own handler for that addon,
	-- which loads it first if it is load on demand.
	local compartment = _G.AddonCompartmentFrame
	local list = compartment and compartment.registeredAddons
	if type(list) == "table" and #list > 0 then
		local addons = root:CreateButton(_G.ADDONS or "AddOns")
		for _, data in ipairs(list) do
			if data.text and data.func then
				local entry = addons:CreateButton(data.text, data.func)
				-- Every mouse button reaches the addon, as in Blizzard's own list.
				if entry.AddInitializer then
					entry:AddInitializer(function(button)
						button:RegisterForClicks("AnyUp")
					end)
				end
				if data.funcOnEnter then
					entry:SetOnEnter(data.funcOnEnter)
				end
				if data.funcOnLeave then
					entry:SetOnLeave(data.funcOnLeave)
				end
			end
		end
	end
end

-- Right-click opens our context menu. The click is caught by a see-through
-- frame laid over the map, so a right click never reaches Blizzard's own
-- mouse-up handler, which pings with the protected Minimap:PingLocation for any
-- button. Hooking that handler ran our menu in the same protected click and the
-- game answered "Interface action failed". Left and middle clicks pass through
-- the overlay untouched and still ping. Mouse motion passes through too, so the
-- map keeps its hover tooltips and fade.
local function OnMouseUp(_, button)
	if button ~= "RightButton" or K.MenuBlocked() then
		return
	end
	if _G.MenuUtil and _G.MenuUtil.CreateContextMenu then
		_G.MenuUtil.CreateContextMenu(Minimap, BuildMenu)
	elseif _G.MinimapCluster and _G.MinimapCluster.Tracking and _G.MinimapCluster.Tracking.Button then
		_G.MinimapCluster.Tracking.Button:OpenMenu()
	end
end

-- The overlay covers the whole square, so the wheel is handed to the map's own
-- zoom handler from here too, which also reaches the corners of a square map.
local function OnMouseWheel(_, delta)
	local zoom = Minimap:GetScript("OnMouseWheel")
	if zoom then
		zoom(Minimap, delta)
	end
end

local clicker
local BuildClicker
-- SetPassThroughButtons and SetPropagateMouseMotion are refused to addons in
-- combat, so a reload in combat builds the overlay once combat ends.
function BuildClicker()
	if clicker then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("MinimapClicker", BuildClicker)
		return
	end
	clicker = CreateFrame("Frame", nil, Minimap)
	clicker:SetAllPoints(Minimap)
	clicker:SetFrameLevel(Minimap:GetFrameLevel() + 1)
	clicker:EnableMouse(true)
	clicker:SetPassThroughButtons("LeftButton", "MiddleButton")
	clicker:SetPropagateMouseMotion(true)
	clicker:EnableMouseWheel(true)
	clicker:SetScript("OnMouseUp", OnMouseUp)
	clicker:SetScript("OnMouseWheel", OnMouseWheel)
	-- Built late when a reload landed in combat, so lift the map's buttons now.
	Module:RaiseOverClicker()
end

-- Our clock, the queue eye, the mail and difficulty badges and any loose addon
-- button sit on the map at the overlay's level, and which of two frames on the
-- same level gets a click is not defined. Lift every clickable child above it so
-- their own right click still works. Run once the map's children are built.
function Module:RaiseOverClicker()
	if not clicker then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("MinimapClickerLevels", function()
			Module:RaiseOverClicker()
		end)
		return
	end
	local above = clicker:GetFrameLevel() + 1
	for _, child in ipairs({ Minimap:GetChildren() }) do
		if child ~= clicker and child.IsMouseEnabled and child:IsMouseEnabled() and child:GetFrameLevel() < above and not child:IsProtected() then
			child:SetFrameLevel(above)
		end
	end
end

-- With the Gamepad UI on, menus opened from addon code taint the gamepad frame
-- manager (WoWUIBugs #896), so the map keeps Blizzard's own click there.
function Module:SetupClickMenu()
	if K.IsGamepadUI() then
		return
	end
	BuildClicker()
end
