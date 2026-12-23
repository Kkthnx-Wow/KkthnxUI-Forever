--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Debug.lua
	Purpose:
		Records who touches the chat window's position and size when it moves on a
		zone change: the chat frame, our holder, the dock and every Blizzard
		function that restores chat geometry. Off until switched on. The stream
		engine is in Core/Debug.lua.

			/kkdebug chat
			teleport
			/kkdebug dump chat
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:NewModule("ChatDebug")

-- Registered at load, so /kkdebug lists the stream even if later setup fails.
local stream = K.Debug.Register("chat", "Chat window position and size")

-- The hooks sit on functions the game calls all the time and cannot be taken off
-- again, so they go on only when somebody asks for them.
local installed = false

function stream:Setup()
	local chat = _G.ChatFrame1
	if installed or not chat then
		return
	end
	installed = true
	stream:Watch(chat, "ChatFrame1")
	stream:Watch(_G.GeneralDockManager, "Dock")

	-- The chat stays anchored to the holder, so its position also changes when
	-- the holder or the mover under it moves.
	local holder = _G.KKUI_ChatHolder
	local mover = holder and holder.KKUI_Mover
	if holder then
		stream:Watch(holder, "Holder")
	else
		stream:Log("WARNING: KKUI_ChatHolder does not exist, holder is unwatched")
	end
	if mover then
		stream:Watch(mover, "Mover")
	else
		stream:Log("WARNING: no mover on the holder, mover is unwatched")
	end

	-- Blizzard's restore paths. One that fires right before the window lands
	-- somewhere new is the cause.
	for _, name in ipairs({
		"FCF_RestorePositionAndDimensions",
		"FCF_SavePositionAndDimensions",
		"FloatingChatFrame_Update",
		"FCF_DockFrame",
		"FCF_UnDockFrame",
		"FCFDock_UpdateTabs",
		"FCF_SetWindowSize",
		"ChatFrame_Update",
	}) do
		stream:WatchGlobal(name)
	end

	if _G.EditModeManagerFrame then
		stream:WatchMethod(_G.EditModeManagerFrame, "UpdateLayoutInfo", "EditMode:UpdateLayoutInfo")
		stream:WatchMethod(_G.EditModeManagerFrame, "UpdateSystems", "EditMode:UpdateSystems")
	end
	stream:WatchMethod(chat, "ApplySystemAnchor", "Chat:ApplySystemAnchor")
	stream:WatchMethod(chat, "UpdateSystemSettingWidth", "Chat:UpdateSystemSettingWidth")
	stream:WatchMethod(chat, "UpdateSystemSettingHeight", "Chat:UpdateSystemSettingHeight")

	-- Everything around a zone change, so the log has a before and an after.
	stream:Events({
		"PLAYER_LEAVING_WORLD",
		"PLAYER_ENTERING_WORLD",
		"LOADING_SCREEN_DISABLED",
		"UPDATE_CHAT_WINDOWS",
		"UPDATE_FLOATING_CHAT_WINDOWS",
		"UI_SCALE_CHANGED",
		"DISPLAY_SIZE_CHANGED",
		"EDIT_MODE_LAYOUTS_UPDATED",
	}, chat)

	-- The holder and the mover too: the chat can be anchored correctly while
	-- something above it in the chain moves.
	local chain = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "LOADING_SCREEN_DISABLED", "EDIT_MODE_LAYOUTS_UPDATED", "PLAYER_LEAVING_WORLD" }) do
		chain:RegisterEvent(event)
	end
	chain:SetScript("OnEvent", function(_, event)
		stream:Snapshot(_G.KKUI_ChatHolder, event .. " holder")
		stream:Snapshot(_G.KKUI_ChatHolder and _G.KKUI_ChatHolder.KKUI_Mover, event .. " mover")
		-- The settled reads show where things really are.
		stream:SnapshotSettled(_G.KKUI_ChatHolder, event .. " holder")
		stream:SnapshotSettled(_G.GeneralDockManager, event .. " dock")
	end)
end

function Module:OnEnable()
	if stream.enabled then
		stream:Setup()
	end
end
