--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/DisableBlizzard.lua
	Purpose:
		Fully retire the stock Blizzard bars. Reparenting to an offscreen frame,
		stripping scripts, and shutting down the controller/event frames stops
		Blizzard from ever re-showing or re-paging a bar behind ours. Run once at
		login, out of combat.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("ActionBars")

local _G = _G
local strmatch = string.match

-- Bars we reparent offscreen so they never draw.
local FRAMES_TO_HIDE = {
	"MainMenuBar",
	"MainActionBar",
	"MultiBarBottomLeft",
	"MultiBarBottomRight",
	"MultiBarLeft",
	"MultiBarRight",
	"MultiBar5",
	"MultiBar6",
	"MultiBar7",
	"PossessActionBar",
	"OverrideActionBar",
	-- Our stance bar takes its buttons. The empty stock bar is still shown and
	-- hidden by its own Update, so it goes where nothing of it can draw.
	"StanceBar",
}

-- Frames we also silence by unregistering their events. StanceBar is not on the
-- list. Its cooldown event redraws the stance cooldowns, and SetCooldown is a
-- protected call that our code cannot make on those buttons in combat.
local FRAMES_TO_DISABLE = {
	"MultiBarBottomLeft",
	"MultiBarBottomRight",
	"MultiBarLeft",
	"MultiBarRight",
	"MultiBar5",
	"MultiBar6",
	"MultiBar7",
	"PossessActionBar",
}

-- The game's totem bar buttons, which a shaman still uses on our totem bar.
local function IsTotemButton(name)
	return name and strmatch(name, "^MultiCastActionButton%d") ~= nil
end

local keepTotems = false

local function TrimButtonEventFrames(self)
	local frames = self.frames
	if not frames then
		return
	end
	for index = #frames, 1, -1 do
		local frame = frames[index]
		local name = frame:GetName()
		if not (name and strmatch(name, "ExtraActionButton%d")) and not (keepTotems and IsTotemButton(name)) then
			frames[index] = nil
		end
	end
end

-- The per action broadcaster keys its list by button. A shaman keeps it running
-- for the totem buttons only, so the hidden stock buttons in it are dropped.
local function TrimActionEventFrames(self)
	local frames = self.frames
	if not frames then
		return
	end
	for frame in pairs(frames) do
		if not IsTotemButton(frame:GetName()) then
			frames[frame] = nil
		end
	end
end

-- Shut down the controller and event frames that drive the stock bars. We keep
-- only the handful of events needed for ExtraActionButton and totems.
-- A shaman's totem buttons are stock action buttons and get their icons,
-- cooldowns, usable state and hotkeys from both broadcasters. Their events stay
-- registered as the game left them, because a registration made by our code
-- would taint every update it carries. Only the lists are trimmed.
local function DisableControllerEvents()
	keepTotems = Module:CanUseTotemBar()
	if _G.ActionBarController then
		_G.ActionBarController:UnregisterAllEvents()
		_G.ActionBarController:RegisterEvent("SETTINGS_LOADED")
		_G.ActionBarController:RegisterEvent("UPDATE_EXTRA_ACTIONBAR")
		-- The stock StanceBar shows and hides each stance button from a form count
		-- that only its Update refreshes, and this event is what calls it. Without
		-- it the count went stale and a form learned after login was hidden again
		-- at the next stance cooldown.
		_G.ActionBarController:RegisterEvent("UPDATE_SHAPESHIFT_FORMS")
	end
	local actionEvents = _G.ActionBarActionEventsFrame
	if actionEvents then
		if keepTotems then
			hooksecurefunc(actionEvents, "RegisterFrame", TrimActionEventFrames)
			TrimActionEventFrames(actionEvents)
		else
			actionEvents:UnregisterAllEvents()
		end
	end
	if _G.ActionBarButtonEventsFrame then
		if not keepTotems then
			_G.ActionBarButtonEventsFrame:UnregisterAllEvents()
			_G.ActionBarButtonEventsFrame:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
			_G.ActionBarButtonEventsFrame:RegisterEvent("ACTIONBAR_UPDATE_COOLDOWN")
		end
		hooksecurefunc(_G.ActionBarButtonEventsFrame, "RegisterFrame", TrimButtonEventFrames)
		TrimButtonEventFrames(_G.ActionBarButtonEventsFrame)
	end
end

function Module:DisableBlizzardBars()
	local hidden = K.HiddenParent

	for _, name in ipairs(FRAMES_TO_HIDE) do
		local frame = _G[name]
		if frame then
			frame:SetParent(hidden)
		end
	end

	for _, name in ipairs(FRAMES_TO_DISABLE) do
		local frame = _G[name]
		if frame then
			frame:UnregisterAllEvents()
		end
	end

	-- Our pet bar takes the stock pet buttons, but the empty stock bar stayed on
	-- UIParent, mouse enabled at MEDIUM strata, over the second bar where it ate
	-- clicks meant for those buttons. It goes on the hidden parent too, only while
	-- ours is on, since without ours it is the only pet bar. Its events are left
	-- alone: they keep the pet buttons on our bar up to date.
	local petBar = C.ActionBar.PetBar
	if petBar and petBar.Enable and _G.PetActionBar then
		_G.PetActionBar:SetParent(hidden)
	end

	DisableControllerEvents()

	-- The page number is part of the old look too. The XP and rep tracker is left
	-- to the experience bar, which hides it while ours is on and gives it back
	-- when ours is off.
	if _G.MainMenuBarPageNumber then
		_G.MainMenuBarPageNumber:Hide()
	end
end
