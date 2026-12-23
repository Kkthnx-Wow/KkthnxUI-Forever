--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/History.lua
	Purpose:
		Keeps recent player chat across a reload or relog. The finished line is
		captured as it reaches the chat frame, saved per character and replayed
		under a divider at the next login.

		Secret lines are never stored, and only lines with a player link are kept.
		Replay goes through AddMessage only, and is skipped while the client
		forces addon chat restrictions.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Chat")

local _G = _G
local ipairs = ipairs
local pairs = pairs
local next = next
local type = type
local wipe = wipe
local tremove = table.remove
local GetServerTime = GetServerTime
local GetCVarBool = GetCVarBool
local IsSecret = K.IsSecret

local NUM_FRAMES = Constants.ChatFrameConstants.MaxChatWindows
local MAX_LINES = 100 -- lines kept per character
local MAX_AGE = 60 * 60 * 24 * 3 -- seconds, three days
local MAX_TEXT = 4096

local buffer = {}
local restoring = false -- replayed lines must not be captured again

-- On Forever every character with the same first name shared the old "FirstName -
-- Realm" key. An entry under it is dropped, since it may belong to another
-- character.
local CharKey = K.DropLegacyCharEntry

-- Player lines carry a player link. System, loot and combat text do not. A
-- Battle.net link holds an account ID that lasts one session, so a replayed one
-- could show or whisper the wrong friend.
local function IsPlayerChat(text)
	return text:find("|Hplayer:", 1, true) and not text:find("|HBNplayer:", 1, true)
end

local function Capture(frame, text, r, g, b, _, _, _, event)
	if restoring or not C.Chat.HistoryPersist then
		return
	end
	-- Opening a whisper window copies the conversation in without the chat event.
	-- Those lines were captured when they first arrived.
	if frame.isTemporary and not event then
		return
	end
	if type(text) ~= "string" or IsSecret(text) or #text > MAX_TEXT then
		return
	end
	if not IsPlayerChat(text) then
		return
	end
	local now, id = GetServerTime(), frame:GetID()
	-- A line shown in two windows arrives once per window. Player links carry a
	-- line ID, so the same text in the same second is the same line. It is kept
	-- once, with every window it went to.
	local last = buffer[#buffer]
	if last and last.text == text and last.t == now and last.f ~= id then
		local also = last.also
		if not also then
			also = {}
			last.also = also
		end
		for _, seen in ipairs(also) do
			if seen == id then
				return
			end
		end
		also[#also + 1] = id
		return
	end
	-- The channel color comes beside the text, so it is kept too.
	local line = { text = text, t = now, f = id }
	if type(r) == "number" and type(g) == "number" and type(b) == "number" and not (IsSecret(r) or IsSecret(g) or IsSecret(b)) then
		line.r, line.g, line.b = r, g, b
	end
	buffer[#buffer + 1] = line
	if #buffer > MAX_LINES then
		tremove(buffer, 1)
	end
end

-- A replayed player link carries last session's line ID, which can name another
-- line now, and the right-click menu could report the wrong one. ID 0 is no line.
local function StaleLineIDs(text)
	return (text:gsub("(|Hplayer:[^:|]+):%d+", "%1:0"))
end

-- Each line goes back to the window it came from, or to the main window when none
-- was recorded. Fresh lines seed the buffer with their original times, so a line
-- ages out three days after it was said, not after its last replay.
local function Restore(saved)
	if not saved or #saved == 0 then
		return
	end
	local now = GetServerTime()
	-- Restricted chat: nothing is replayed, but the fresh lines still seed the
	-- buffer, or logging out would save this session's lines over them.
	if GetCVarBool and GetCVarBool("addonChatRestrictionsForced") then
		for _, line in ipairs(saved) do
			if type(line) == "table" and type(line.text) == "string" and not IsSecret(line.text) and (not line.t or (now - line.t) < MAX_AGE) then
				buffer[#buffer + 1] = line
			end
		end
		return
	end

	local dividers = {}
	local printed = {}
	restoring = true
	-- Read by the line rewrite in Core.lua: the old line IDs can point at someone
	-- else now, so names get no levels or icons.
	Module.historyRestoring = true
	for _, line in ipairs(saved) do
		-- Older saves can still hold Battle.net lines.
		if type(line) == "table" and type(line.text) == "string" and not IsSecret(line.text) and IsPlayerChat(line.text) then
			if not line.t or (now - line.t) < MAX_AGE then
				-- A whisper tab is gone after a reload, so its lines go to the
				-- main window. printed keeps a line from showing twice there.
				wipe(printed)
				local id = line.f
				local count = 1 + (type(line.also) == "table" and #line.also or 0)
				for n = 1, count do
					if n > 1 then
						id = line.also[n - 1]
					end
					local frame = type(id) == "number" and _G["ChatFrame" .. id] or _G.ChatFrame1
					if frame and not printed[frame] then
						printed[frame] = true
						if not dividers[frame] then
							dividers[frame] = true
							frame:AddMessage(" ")
							local muted = K.Colors.muted
							frame:AddMessage(K.BrandText() .. ": " .. L["previous chat"], muted[1], muted[2], muted[3])
						end
						frame:AddMessage(StaleLineIDs(line.text), line.r, line.g, line.b)
					end
				end
				if next(printed) then
					buffer[#buffer + 1] = line
				end
			end
		end
	end
	restoring = false
	Module.historyRestoring = false

	while #buffer > MAX_LINES do
		tremove(buffer, 1)
	end
end

local active = false

-- StyleFrame calls this for windows opened later. The Combat Log is never passed
-- in.
function Module:HookHistoryFrame(frame)
	if not active or frame.KKUI_HistoryHooked or not frame.AddMessage then
		return
	end
	frame.KKUI_HistoryHooked = true
	hooksecurefunc(frame, "AddMessage", Capture)
end

function Module:SetupHistory()
	if type(_G.KkthnxUIDB) ~= "table" then
		return
	end
	-- Turning the option off also forgets this character's saved chat.
	if not C.Chat.HistoryPersist then
		local saved = _G.KkthnxUIDB.chatHistory
		local key = type(saved) == "table" and CharKey(saved)
		if key then
			saved[key] = nil
		end
		return
	end
	_G.KkthnxUIDB.chatHistory = _G.KkthnxUIDB.chatHistory or {}

	local key = CharKey(_G.KkthnxUIDB.chatHistory)
	if not key then
		return
	end

	-- Lines past MAX_AGE are never replayed, so a deleted or idle character's
	-- chat goes once all of it is too old.
	local now = GetServerTime()
	for other, lines in pairs(_G.KkthnxUIDB.chatHistory) do
		if other ~= key then
			-- Restore keeps a line without a time, so it is kept here too.
			local newest = type(lines) == "table" and lines[#lines]
			if not newest or (newest.t and (now - newest.t) >= MAX_AGE) then
				_G.KkthnxUIDB.chatHistory[other] = nil
			end
		end
	end

	-- The hook gets the line before channel shortening. The replay goes through
	-- AddMessage and is shortened again.
	active = true
	for i = 1, NUM_FRAMES do
		local frame = _G["ChatFrame" .. i]
		if frame and i ~= 2 then
			self:HookHistoryFrame(frame)
		end
	end

	local saved = _G.KkthnxUIDB.chatHistory[key]
	if saved then
		Restore(saved)
	end

	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("PLAYER_LOGOUT")
	watcher:SetScript("OnEvent", function()
		if C.Chat.HistoryPersist then
			_G.KkthnxUIDB.chatHistory[key] = buffer
		end
	end)
end
