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
}

-- Frames we also silence by unregistering their events. StanceBar is not on the
-- list because we reuse its buttons in our own stance bar. Its controller is
-- silenced below with the rest, so StanceBar.lua refreshes those buttons itself.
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

local function TrimButtonEventFrames(self)
	local frames = self.frames
	if not frames then
		return
	end
	for index = #frames, 1, -1 do
		local frame = frames[index]
		local name = frame:GetName()
		if not (name and strmatch(name, "ExtraActionButton%d")) then
			frames[index] = nil
		end
	end
end

-- Shut down the controller and event frames that drive the stock bars. We keep
-- only the handful of events needed for ExtraActionButton and totems.
local function DisableControllerEvents()
	if _G.ActionBarController then
		_G.ActionBarController:UnregisterAllEvents()
		_G.ActionBarController:RegisterEvent("SETTINGS_LOADED")
		_G.ActionBarController:RegisterEvent("UPDATE_EXTRA_ACTIONBAR")
	end
	if _G.ActionBarActionEventsFrame then
		_G.ActionBarActionEventsFrame:UnregisterAllEvents()
	end
	if _G.ActionBarButtonEventsFrame then
		_G.ActionBarButtonEventsFrame:UnregisterAllEvents()
		_G.ActionBarButtonEventsFrame:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
		_G.ActionBarButtonEventsFrame:RegisterEvent("ACTIONBAR_UPDATE_COOLDOWN")
		hooksecurefunc(_G.ActionBarButtonEventsFrame, "RegisterFrame", TrimButtonEventFrames)
		TrimButtonEventFrames(_G.ActionBarButtonEventsFrame)
	end
end

function Module:DisableBlizzardBars()
	local hidden = K.HiddenParent
	self.hiddenParent = hidden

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
