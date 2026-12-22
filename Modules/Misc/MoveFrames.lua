--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/MoveFrames.lua
	Purpose:
		Drag Blizzard's windows out of the way, and size them with Ctrl and the
		mouse wheel, for as long as the session lasts.

		Nothing is saved and no position is kept. A dragged window stays where
		it was dropped until Blizzard's panel layout places it again, which
		happens when it or another managed window opens or closes. That is
		deliberate. A size set with Ctrl and the wheel lasts the session only
		(it is put back when a window that Blizzard rescales to fit the screen
		shows again), so a reload brings every window back at Blizzard's size.
		Shift and right click on a window puts it back where Blizzard had it,
		at its own size.

		The window stays part of the panel system, so Escape, panel pushing and
		Blizzard's own layout keep working, and no layout attribute is ever
		written onto a Blizzard frame.

		How a drag reaches the window. A press lands on whatever frame under the
		cursor takes the mouse. For most windows that is the window itself around
		its edges and title. Some are covered by a full size child (the character
		pane, the reputation list), so that child is hooked too and moves its
		window. Interactive children such as lists and buttons keep their clicks.
		The world map is dragged by a strip of ours over its title row, since its
		border frame covers the whole map.

		Rules kept on Blizzard frames:
			- Only HookScript, never SetScript, so their own handlers still run.
			- No fields written on them. Our state lives in weak tables.
			- Nothing is touched in combat. A protected window is never moved or
			  scaled in combat, and frames that arrive in combat are hooked once it
			  ends.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("MoveFrames")

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local IsControlKeyDown = IsControlKeyDown
local IsShiftKeyDown = IsShiftKeyDown
local floor = math.floor
local max = math.max
local min = math.min
local pairs = pairs
local setmetatable = setmetatable
local strgmatch = string.gmatch
local type = type

local IsSecret = K.IsSecret

-- Frame to hook -> what it moves.
--   true      the frame moves itself
--   "parent"  the frame moves its parent
--   "Path"    the frame moves the named frame ("Name" or "Name.key.key")
--
-- Every name here exists in the Forever 1.60.1 client: checked by loading its
-- Blizzard addon and resolving it, or for the Legacy and guild rename windows,
-- from the Forever UI source (Blizzard_LegacySystem loads only on Forever).
-- Retail windows whose addon the client refuses to load (the dungeon finder,
-- Encounter Journal, keystones, PvP queue, landing page) are not listed, and
-- neither is the retail stable or profession book, which Forever does not
-- create. The list is walked again as each Blizzard addon loads, so load on
-- demand windows are picked up then.
--
-- Left out on purpose
--   Edit Mode places itself. The world map is handled on its own (below).
--   Bank and loot windows are replaced by our bags and loot modules.
--   Death Recap and the stopwatch already drag on their own.
--   Barber shop and player choice are full screen.
--
-- Collections, talents and spellbook, professions and transmog are protected
-- frames on Forever. They are listed, and OnMouseDown refuses them in combat.
local FRAMES = {
	-- Always loaded
	AddonList = true,
	ChannelFrame = true,
	ChatConfigFrame = true,
	CharacterFrame = true,
	PaperDollFrame = "parent",
	ReputationFrame = "parent",
	TokenFrame = "parent",
	SkillsFrame = "parent",
	PVPRankFrame = "parent",
	StatisticsFrame = "parent",
	CurrencyTransferMenu = true,
	DressUpFrame = true,
	FriendsFrame = true,
	GossipFrame = true,
	GuildInviteFrame = true,
	GuildRegistrarFrame = true,
	GuildRenameFrame = true,
	HelpFrame = true,
	ItemTextFrame = true,
	LFGParentFrame = true,
	LFGBrowseFrame = "parent",
	LFGListingFrame = "parent",
	LFGWhoListFrame = "parent",
	MailFrame = true,
	SendMailFrame = "parent",
	OpenMailFrame = true,
	MerchantFrame = true,
	ModelPreviewFrame = true,
	PetitionFrame = true,
	PetStableFrame = true,
	PVPMatchResults = true,
	PVPMatchScoreboard = true,
	QuestFrame = true,
	QuestLogPopupDetailFrame = true,
	RaidParentFrame = true,
	SettingsPanel = true,
	SocialUIFrame = true,
	SplashFrame = true,
	StackSplitFrame = true,
	TabardFrame = true,
	TaxiFrame = true,
	TimeManagerFrame = true,
	TradeFrame = true,
	TutorialFrame = true,

	-- Communities, loaded at login on Forever
	CommunitiesFrame = true,
	CommunitiesGuildLogFrame = true,
	CommunitiesGuildNewsFiltersFrame = true,
	CommunitiesGuildTextEditFrame = true,
	GuildControlUI = true,

	-- Load on demand
	AchievementFrame = true,
	["AchievementFrame.Header"] = "AchievementFrame",
	AlliedRacesFrame = true,
	ArchaeologyFrame = true,
	AuctionHouseFrame = true,
	BlackMarketFrame = true,
	CalendarFrame = true,
	CalendarCreateEventFrame = true,
	ClassTrainerFrame = true,
	ClickBindingFrame = true,
	CollectionsJournal = true,
	CooldownViewerSettings = true,
	FlightMapFrame = true,
	GenericTraitFrame = true,
	GuideFrame = true,
	GuildBankFrame = true,
	InspectFrame = true,
	InspectPVPFrame = "parent",
	InspectGuildFrame = "parent",
	InspectRecipeFrame = true,
	ItemInteractionFrame = true,
	ItemSocketingFrame = true,
	ItemUpgradeFrame = true,
	LegacySystemFrame = true,
	MacroFrame = true,
	PlayerSpellsFrame = true,
	ProfessionsCustomerOrdersFrame = true,
	ProfessionsFrame = true,
	ScrappingMachineFrame = true,
	TransmogFrame = true,
	WeeklyRewardsFrame = true,
}

-- Ctrl + wheel sizing, in steps, between these bounds. 1 is Blizzard's size.
local SCALE_STEP, SCALE_MIN, SCALE_MAX = 0.05, 0.5, 1.5

-- The world map's drag strip: the title row, short of the maximize and close
-- buttons at its right end and the portrait at its left.
local MAP_STRIP_LEFT, MAP_STRIP_RIGHT, MAP_STRIP_HEIGHT = 58, 70, 22

local hooked = {} -- names already hooked, so a rescan skips them
local targetOf = setmetatable({}, { __mode = "k" }) -- hooked frame -> window it moves
local watched = setmetatable({}, { __mode = "k" }) -- windows with our OnShow/OnHide hooks
local scales = setmetatable({}, { __mode = "k" }) -- window -> scale set with the wheel
local ownScale = setmetatable({}, { __mode = "k" }) -- window -> its scale before the wheel
local home = setmetatable({}, { __mode = "k" }) -- window -> Blizzard's last anchor, and the scale it was given at
local applied = setmetatable({}, { __mode = "k" }) -- window -> the offsets we last anchored it at
local wheelFrames = setmetatable({}, { __mode = "k" }) -- frame -> "pending", "hooked" or false (left alone)
local dragging -- the window being dragged, if any
local worldMap -- WorldMapFrame, once hooked

-- ---------------------------------------------------------------------------
-- Pure helpers (exposed on the module for tests)
-- ---------------------------------------------------------------------------

-- Resolve "Name" or "Name.key.key" without creating anything along the way.
local function Resolve(path)
	local frame
	for part in strgmatch(path, "[^%.]+") do
		if frame == nil then
			frame = _G[part]
		elseif type(frame) == "table" then
			frame = frame[part]
		else
			return nil
		end
		if frame == nil then
			return nil
		end
	end
	if type(frame) == "table" and frame.GetObjectType then
		return frame
	end
end
Module.Resolve = Resolve

-- One wheel notch from the current scale, snapped to the step and held in
-- bounds. A scale Blizzard picked to fit the screen (0.83) lands on the grid
-- on the first notch.
function Module.NextScale(current, delta)
	current = (type(current) == "number" and current > 0) and current or 1
	local value = current + (delta > 0 and SCALE_STEP or -SCALE_STEP)
	value = floor(value / SCALE_STEP + 0.5) * SCALE_STEP
	return max(SCALE_MIN, min(SCALE_MAX, value))
end

-- A frame's top left corner in screen units, from its own left/top and
-- effective scale. Screen units do not change when the frame is scaled, so the
-- corner can be put back after a SetScale.
function Module.ScreenCorner(left, top, effectiveScale)
	if IsSecret(left) or IsSecret(top) or not (left and top and effectiveScale) or effectiveScale <= 0 then
		return nil
	end
	return { left * effectiveScale, top * effectiveScale }
end

-- SetPoint offsets from UIParent's bottom left for a screen corner. Offsets are
-- in the anchored frame's own scale.
function Module.CornerOffsets(corner, effectiveScale)
	return corner[1] / effectiveScale, corner[2] / effectiveScale
end

-- Is this anchor one we set (TOPLEFT on UIParent's BOTTOMLEFT at our offsets),
-- as opposed to one Blizzard's layout gave the window since?
function Module.IsOwnAnchor(point, relativeTo, relativePoint, x, y, last)
	if not last or point ~= "TOPLEFT" or relativePoint ~= "BOTTOMLEFT" or relativeTo ~= UIParent then
		return false
	end
	if IsSecret(x) or IsSecret(y) then
		return false
	end
	return (x - last[1]) ^ 2 + (y - last[2]) ^ 2 < 0.01
end

-- ---------------------------------------------------------------------------
-- Placing a window
-- ---------------------------------------------------------------------------

local function Locked(frame)
	return InCombatLockdown() and frame:IsProtected()
end

local function IsMaximizedMap(frame)
	return frame == worldMap and frame.IsMaximized and frame:IsMaximized()
end

local function Corner(frame)
	return Module.ScreenCorner(frame:GetLeft(), frame:GetTop(), frame:GetEffectiveScale())
end

local function AnchorAt(frame, corner)
	local x, y = Module.CornerOffsets(corner, frame:GetEffectiveScale())
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
	applied[frame] = { x, y }
end

-- Remember Blizzard's anchor while the window still has it, for the reset.
local function RememberHome(frame)
	local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
	if point and not Module.IsOwnAnchor(point, relativeTo, relativePoint, x, y, applied[frame]) then
		home[frame] = { point, relativeTo, relativePoint, x, y, frame:GetScale() }
	end
end

local ReapplyScales

-- A window that Blizzard rescaled as it showed (the panels it fits to the
-- screen go back to scale 1 first) gets its session size back, growing from
-- the corner Blizzard just gave it. Only the size: where it sits is Blizzard's.
local function ReapplyScale(frame)
	local scale = scales[frame]
	-- The game keeps a scale less exactly than Lua does, so 1.05 comes back as 1.0499999.
	if not scale or frame == dragging or math.abs(frame:GetScale() - scale) < 0.001 then
		return
	end
	if Locked(frame) then
		K.DeferCombat("MoveFramesScale", ReapplyScales)
		return
	end
	local corner = Corner(frame)
	if not corner then
		return
	end
	RememberHome(frame)
	frame:SetScale(scale)
	AnchorAt(frame, corner)
end

function ReapplyScales()
	for frame in pairs(scales) do
		if frame:IsShown() then
			ReapplyScale(frame)
		end
	end
end

local function QueueScales()
	if next(scales) then
		K.Coalesce("MoveFrames.Scales", 0, ReapplyScales)
	end
end

local function Reset(frame)
	if Locked(frame) then
		return
	end
	-- A window the game has placed again since the drag keeps that place: its
	-- anchor now is the one to go back to.
	RememberHome(frame)
	if scales[frame] then
		scales[frame] = nil
		frame:SetScale(ownScale[frame] or 1)
		ownScale[frame] = nil
	end
	local anchor = home[frame]
	if anchor and not IsMaximizedMap(frame) then
		-- Offsets are in the window's own scale, which may have changed since.
		local ratio = anchor[6] / frame:GetScale()
		frame:ClearAllPoints()
		frame:SetPoint(anchor[1], anchor[2], anchor[3], anchor[4] * ratio, anchor[5] * ratio)
	end
	applied[frame] = nil
end

-- ---------------------------------------------------------------------------
-- Dragging
-- ---------------------------------------------------------------------------

local function StopDrag()
	local frame = dragging
	if not frame then
		return
	end
	dragging = nil
	frame:StopMovingOrSizing()
	-- StartMoving marks the window as user placed, which would make the client
	-- write it to layout-cache.txt and restore it next session. This feature
	-- deliberately forgets, so take the mark off again.
	frame:SetUserPlaced(false)
	-- Anchor the drop ourselves, so it is known as ours and the reset never takes
	-- it for the game's place.
	local corner = Corner(frame)
	if corner then
		AnchorAt(frame, corner)
	end
end

local function StartDrag(frame)
	if dragging or Locked(frame) or IsMaximizedMap(frame) then
		return
	end
	RememberHome(frame)
	dragging = frame
	frame:StartMoving()
end

local function OnMouseDown(source, button)
	local frame = targetOf[source]
	if not frame then
		return
	end
	if button == "LeftButton" then
		StartDrag(frame)
	elseif button == "RightButton" and IsShiftKeyDown() then
		Reset(frame)
	end
end

local function OnMouseUp(_, button)
	if button == "LeftButton" then
		StopDrag()
	end
end

-- Ctrl + wheel sizes the window for the session. The wheel is only taken while
-- Ctrl is held (see SetWheelCapture), so the plain wheel still zooms the camera
-- over these windows.
local function OnMouseWheel(source, delta)
	if not IsControlKeyDown() then
		return
	end
	local frame = targetOf[source] or source
	if not watched[frame] or frame == worldMap or Locked(frame) or frame == dragging then
		return
	end
	local current = frame:GetScale()
	if IsSecret(current) then
		return
	end
	local scale = Module.NextScale(current, delta)
	if scale == current then
		return
	end
	RememberHome(frame)
	local corner = Corner(frame)
	if not ownScale[frame] then
		ownScale[frame] = current
	end
	scales[frame] = scale
	frame:SetScale(scale)
	-- Grow from the top left corner, so the title stays under the cursor.
	if corner then
		AnchorAt(frame, corner)
	end
end

-- A window that closes mid drag never sees the mouse come back up.
local function OnTargetHide(frame)
	if dragging == frame then
		StopDrag()
	end
end

-- Nor does a tab that closes while its window stays open.
local function OnSourceHide(source)
	if dragging and dragging == targetOf[source] then
		StopDrag()
	end
end

local function OnTargetShow(frame)
	ReapplyScale(frame)
end

-- Frames that take the wheel for sizing. A frame that already has a wheel
-- script or takes the wheel (the calendar turns months, the merchant pages)
-- is left out, so one notch never does both.
function Module.WantsWheel(frame)
	return frame.GetScript ~= nil and frame:GetScript("OnMouseWheel") == nil and not (frame.IsMouseWheelEnabled and frame:IsMouseWheelEnabled())
end

local function AddWheel(frame)
	if wheelFrames[frame] ~= nil or C.Misc.MoveFramesScale == false then
		return
	end
	wheelFrames[frame] = Module.WantsWheel(frame) and "pending" or false
end

-- Turn the wheel on for the listed frames while Ctrl is down and off when it
-- comes up. The script is hooked the first time, so a frame the player never
-- Ctrl-wheels over gets nothing. A protected frame is skipped in combat (its
-- EnableMouseWheel would be blocked); PLAYER_REGEN_DISABLED turns them all off
-- first, while that is still allowed.
local wheelOn = false
local function SetWheelCapture(on)
	if on == wheelOn then
		return
	end
	wheelOn = on
	local combat = InCombatLockdown()
	for frame, state in pairs(wheelFrames) do
		if state and not (combat and frame:IsProtected()) then
			if on and state == "pending" then
				frame:HookScript("OnMouseWheel", OnMouseWheel)
				wheelFrames[frame] = "hooked"
			end
			frame:EnableMouseWheel(on)
		end
	end
end

function Module:MODIFIER_STATE_CHANGED(_, key)
	if key == "LCTRL" or key == "RCTRL" then
		SetWheelCapture(IsControlKeyDown() and true or false)
	end
end

local function Watch(target)
	if watched[target] then
		return
	end
	watched[target] = true
	target:HookScript("OnHide", OnTargetHide)
	target:HookScript("OnShow", OnTargetShow)
	if target ~= worldMap then
		AddWheel(target)
	end
end

local function Hook(name, spec)
	local source = Resolve(name)
	if not source then
		return
	end

	local target
	if spec == true then
		target = source
	elseif spec == "parent" then
		target = source:GetParent()
	else
		target = Resolve(spec)
	end
	if not target or target == UIParent then
		return
	end

	hooked[name] = true
	targetOf[source] = target

	target:SetMovable(true)
	target:SetClampedToScreen(true)
	source:EnableMouse(true)
	source:HookScript("OnMouseDown", OnMouseDown)
	source:HookScript("OnMouseUp", OnMouseUp)
	-- A full size child under the cursor would take the wheel from its window.
	if source ~= target then
		source:HookScript("OnHide", OnSourceHide)
		AddWheel(source)
	end

	Watch(target)
end

-- The map's border frame covers the whole map at HIGH strata, so enabling the
-- mouse on it, or on its title container (above the maximize button), would
-- swallow clicks meant for the map. A strip of ours over the free part of the
-- title row takes the drag instead. Only the windowed map moves; the maximized
-- one is the game's and the WorldMap module's.
local function HookWorldMap()
	if worldMap or C.Misc.MoveFramesWorldMap == false then
		return
	end
	local map = _G.WorldMapFrame
	local border = map and map.BorderFrame
	if not border then
		return
	end
	worldMap = map
	hooked.WorldMapFrame = true

	local strip = CreateFrame("Frame", nil, border)
	strip:SetPoint("TOPLEFT", border, "TOPLEFT", MAP_STRIP_LEFT, 0)
	strip:SetPoint("TOPRIGHT", border, "TOPRIGHT", -MAP_STRIP_RIGHT, 0)
	strip:SetHeight(MAP_STRIP_HEIGHT)
	-- Level with the border itself, so its buttons (help, maximize, close), one
	-- level up, stay on top of the strip wherever they overlap it.
	strip:SetFrameLevel(border:GetFrameLevel())
	strip:EnableMouse(true)
	strip:SetScript("OnMouseDown", OnMouseDown)
	strip:SetScript("OnMouseUp", OnMouseUp)
	targetOf[strip] = map

	map:SetMovable(true)
	map:SetClampedToScreen(true)
	Watch(map)
end

local function Scan()
	-- EnableMouse and SetMovable on a protected frame are blocked in combat.
	-- Try again once it ends rather than hook half a window now.
	if InCombatLockdown() then
		K.DeferCombat("MoveFramesScan", Scan)
		return
	end
	for name, spec in pairs(FRAMES) do
		if not hooked[name] then
			Hook(name, spec)
		end
	end
	HookWorldMap()
end

function Module:ADDON_LOADED(_, addon)
	-- Only Blizzard's own addons bring windows from the list.
	if type(addon) == "string" and addon:find("^Blizzard_") then
		Scan()
	end
end

function Module:OnEnable()
	if not C.Misc.MoveFrames then
		return
	end

	Scan()
	self:RegisterEvent("ADDON_LOADED", "ADDON_LOADED")
	-- Lockdown starts after this event, so a drag still running is dropped while
	-- the window can still be let go. Ended in combat, StopMovingOrSizing on a
	-- protected window would be a blocked action.
	self:RegisterEvent("PLAYER_REGEN_DISABLED", function()
		StopDrag()
		SetWheelCapture(false)
	end)
	if C.Misc.MoveFramesScale ~= false then
		self:RegisterEvent("MODIFIER_STATE_CHANGED", "MODIFIER_STATE_CHANGED")
		-- The game fits its open panels to the screen again whenever one of them
		-- opens, closes or changes width, and that sets their scale back to 1.
		for _, name in ipairs({ "ShowUIPanel", "HideUIPanel", "UpdateUIPanelPositions", "UpdateScaleForFitForOpenPanels" }) do
			if _G[name] then
				hooksecurefunc(name, QueueScales)
			end
		end
	end
end

-- For tests: the wheel state of a frame ("pending", "hooked", false or nil).
function Module.WheelState(frame)
	return wheelFrames[frame]
end
