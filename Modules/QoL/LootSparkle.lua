--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/LootSparkle.lua
	Purpose:
		Keep the game's sparkle on lootable quest items switched on. Every
		graphics preset turns its console setting off, so it is set again at
		login and after a graphics quality change. The value from before is kept
		account wide and put back when the option is turned off. A sparkle that
		was on only goes away after a restart, which is said in chat.

		Stands aside when another addon that keeps this setting is loaded.

		Herbs, ore and other objects get the game's own interact icons instead. A
		sparkle there would need a nameplate forced onto whatever the interact key
		picks, and then spells cast without a target can land on nearby players.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local CreateFrame = CreateFrame
local GetCVar = GetCVar
local SetCVar = SetCVar
local InCombatLockdown = InCombatLockdown
local pcall = pcall
local pairs = pairs
local tonumber = tonumber
local band = bit.band
local strlower = string.lower
local type = type

local CVAR = "outlineModeShowLootEffectWhenDisabled"

-- Settings whose change can reset the sparkle. Lower case, as CVAR_UPDATE may
-- name them in any case.
local WATCHED = {
	[strlower(CVAR)] = true,
	graphicsquality = true,
	raidgraphicsquality = true,
}

local OTHER_KEEPERS = { "ForeverLootSparkles" }

local watcher
local writing = false
local shownThisSession = false

local function OtherKeeperLoaded()
	local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded
	if not isLoaded then
		return false
	end
	for i = 1, #OTHER_KEEPERS do
		if isLoaded(OTHER_KEEPERS[i]) then
			return true
		end
	end
	return false
end

local function Write(value)
	if GetCVar(CVAR) == value then
		return
	end
	writing = true
	pcall(SetCVar, CVAR, value)
	writing = false
end

local function Apply()
	if not C.QoL.LootSparkle or OtherKeeperLoaded() then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("LootSparkle", Apply)
		return
	end
	local current = GetCVar(CVAR)
	if current == nil then
		return
	end
	local db = K.DB
	if db and db.lootSparkleRestore == nil and current ~= "1" then
		db.lootSparkleRestore = current
	end
	shownThisSession = true
	Write("1")
end

-- A preset change writes several settings in a row. Look again once it settles.
local function QueueRecheck()
	K.Coalesce("LootSparkle.Recheck", 1, Apply)
end

local function OnEvent(_, event, name)
	if event == "CVAR_UPDATE" and not writing and type(name) == "string" and WATCHED[strlower(name)] then
		QueueRecheck()
	end
end

-- Runs at enable and whenever the option is toggled in the config.
function Module:UpdateLootSparkle()
	if C.QoL.LootSparkle and not OtherKeeperLoaded() then
		if not watcher then
			watcher = CreateFrame("Frame")
			watcher:SetScript("OnEvent", OnEvent)
		end
		watcher:RegisterEvent("CVAR_UPDATE")
		Apply()
		return
	end

	if watcher then
		watcher:UnregisterAllEvents()
	end

	-- Left alone when another addon owns it.
	local db = K.DB
	local restore = db and db.lootSparkleRestore
	if restore == nil or OtherKeeperLoaded() then
		return
	end
	-- The queued run reads the toggle as it is by then.
	if InCombatLockdown() then
		K.DeferCombat("LootSparkle", function()
			Module:UpdateLootSparkle()
		end)
		return
	end
	db.lootSparkleRestore = nil
	if GetCVar(CVAR) == "1" then
		Write(restore)
		if shownThisSession then
			K.Print(L["Quest loot sparkles stay until you restart the game. A reload is not enough."])
		end
	end
end

-- Interact icons on herbs, ore and objects

-- The game marks what the interact key would use with an icon, but skips game
-- objects by default. This switches its Interact Key Icons option to Show All,
-- the same four settings the Accessibility page writes. The interact key and
-- targeting are left alone.
local ICON_CVARS = {
	SoftTargetIconEnemy = "1",
	SoftTargetIconInteract = "1",
	SoftTargetIconGameObject = "1",
	SoftTargetLowPriorityIcons = "1",
}
local INTERACT_CVAR = "softTargetInteract"
local KBM_FLAG = Enum.SoftTargetEnableFlags and Enum.SoftTargetEnableFlags.Kbm or 2
local function ApplyInteractIcons()
	if InCombatLockdown() then
		K.DeferCombat("InteractIcons", ApplyInteractIcons)
		return
	end
	local db = K.DB
	if not db then
		return
	end
	if C.QoL.InteractIcons then
		if not db.interactIconsRestore then
			local saved = {}
			for cvar in pairs(ICON_CVARS) do
				saved[cvar] = GetCVar(cvar)
			end
			db.interactIconsRestore = saved
		end
		for cvar, value in pairs(ICON_CVARS) do
			if GetCVar(cvar) ~= value then
				pcall(SetCVar, cvar, value)
			end
		end
		-- Mouse and keyboard only get the icons once the interact key is on for
		-- them. Said once, not on every login.
		local mode = tonumber(GetCVar(INTERACT_CVAR)) or 0
		if not db.interactHintShown and band(mode, KBM_FLAG) == 0 then
			db.interactHintShown = true
			K.Print(L["Interact icons show once Enable Interact Key is on in the game's Controls settings."])
		end
	elseif db.interactIconsRestore then
		for cvar, value in pairs(db.interactIconsRestore) do
			if value ~= nil and GetCVar(cvar) ~= value then
				pcall(SetCVar, cvar, value)
			end
		end
		db.interactIconsRestore = nil
	end
end

function Module:UpdateInteractIcons()
	ApplyInteractIcons()
end
