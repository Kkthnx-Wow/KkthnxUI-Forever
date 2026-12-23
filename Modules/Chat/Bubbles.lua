--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Bubbles.lua
	Purpose:
		Replaces the in-world chat bubbles with compact ones. Blizzard's bubble
		stays, invisible, and ours follows its position every frame while any
		bubble is on screen.

		Bubbles in instances are forbidden to addons and bubbles with secret text
		cannot be read, so both keep the client's look.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Chat")

local pairs = pairs
local wipe = wipe
local tremove = table.remove
local strfind = string.find
local abs = math.abs
local floor = math.floor
local math_min = math.min
local GetTime = GetTime
local GetCVarBool = GetCVarBool
local CreateFrame = CreateFrame
local WorldFrame = _G.WorldFrame
local Ambiguate = Ambiguate
local GetPlayerInfoByGUID = GetPlayerInfoByGUID
local UnitTokenFromGUID = UnitTokenFromGUID
local UnitLevel = UnitLevel
local UnitGUID = UnitGUID
local UnitExists = UnitExists
local UnitIsPlayer = UnitIsPlayer
local GetMaxLevelForPlayerExpansion = GetMaxLevelForPlayerExpansion
local IsSecret = K.IsSecret
local GetAllChatBubbles = C_ChatBubbles and C_ChatBubbles.GetAllChatBubbles

-- The events that spawn a bubble, with the cvar that turns each kind on.
local SPAWN_EVENTS = {
	CHAT_MSG_SAY = "chatBubbles",
	CHAT_MSG_YELL = "chatBubbles",
	CHAT_MSG_MONSTER_SAY = "chatBubbles",
	CHAT_MSG_MONSTER_YELL = "chatBubbles",
	CHAT_MSG_PARTY = "chatBubblesParty",
	CHAT_MSG_PARTY_LEADER = "chatBubblesParty",
	CHAT_MSG_MONSTER_PARTY = "chatBubblesParty",
	CHAT_MSG_RAID = "chatBubblesRaid",
	CHAT_MSG_RAID_LEADER = "chatBubblesRaid",
	CHAT_MSG_RAID_WARNING = "chatBubblesRaid",
}

local PADDING = 8
-- Width cap in characters of chat font, so a bigger font gets a wider bubble.
local WIDTH_PER_FONT_PX = 22
-- How long to look for the new bubble after a chat event. It is not on the list
-- yet on the frame the message arrives.
local SCAN_WINDOW = 0.5
local FADE_IN = 0.15

-- Bubbles hold only the words, so speakers are queued under the text and each
-- bubble showing it takes the oldest. A bubble that repeats its words leaves an
-- entry over, hence STASH_LIFE and the cap.
local speakers = {} -- message -> { { sender, guid, at }, ... } oldest first
local stashed = 0
local MAX_STASHED = 300
local STASH_LIFE = 10

local layer -- holds every bubble of ours, scaled to match UIParent
local driver -- runs the scan and the follow loop, only while there is work
local mirrors = {} -- Blizzard bubble -> our bubble, for every bubble adopted
local scanUntil = 0
local nextLevel = 0

local function FontSize()
	return C.Chat.FontSize or 13
end

-- UnitTokenFromGUID misses NPCs that only have a nameplate, which is most quest
-- givers, so the visible plates are walked too. NPCs seen in the last minute are
-- remembered, so one that walked off screen still gets its color.
local MAX_PLATES = 40
local SEEN_LIFE = 60
local MAX_SEEN = 200
local seen = {} -- guid -> { reaction index, level text, time }
local seenCount = 0

local function ReadGUID(unit)
	local guid = UnitGUID(unit)
	if not IsSecret(guid) and guid then
		return guid
	end
end

local function UnitForGUID(guid)
	local unit = UnitTokenFromGUID and UnitTokenFromGUID(guid)
	if not IsSecret(unit) and unit then
		return unit
	end
	for i = 1, MAX_PLATES do
		local token = "nameplate" .. i
		if UnitExists(token) and ReadGUID(token) == guid then
			return token
		end
	end
end

-- Empty at the level cap, for a secret level and for an unknown one.
local function LevelText(unit)
	local level = UnitLevel(unit)
	local cap = GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion()
	if IsSecret(level) or not level or level <= 0 or (cap and level >= cap) then
		return ""
	end
	local color = K.UnitDifficultyColor and K.UnitDifficultyColor(unit)
	if color then
		return K.RGBToHex(color.r, color.g, color.b) .. level .. "|r "
	end
	-- An explicit white, or it takes the chat color of the text around it.
	return "|cffffffff" .. level .. "|r "
end

local function ReactionIndex(unit)
	local index = K.UnitReactionIndex and K.UnitReactionIndex(unit)
	return index and K.ReactionColorFrom and K.ReactionColorFrom[index] or index
end

-- Players are skipped: their class color comes from the GUID.
local function Remember(unit)
	if not C.Chat.BubbleName or not unit or not UnitExists(unit) or UnitIsPlayer(unit) then
		return
	end
	local guid = ReadGUID(unit)
	if not guid then
		return
	end
	if not seen[guid] then
		if seenCount >= MAX_SEEN then
			wipe(seen)
			seenCount = 0
		end
		seenCount = seenCount + 1
	end
	seen[guid] = { ReactionIndex(unit), LevelText(unit), GetTime() }
end

-- Reaction index and level text, or nil and "" for an unknown speaker.
local function DescribeSpeaker(guid)
	local unit = UnitForGUID(guid)
	if unit then
		return ReactionIndex(unit), LevelText(unit)
	end
	local memory = seen[guid]
	if memory and GetTime() - memory[3] <= SEEN_LIFE then
		return memory[1], memory[2]
	end
	return nil, ""
end

-- The oldest speaker still waiting for this text.
local function TakeSpeaker(text)
	local queue = speakers[text]
	if not queue then
		return nil
	end
	local now = GetTime()
	while queue[1] and now - queue[1][3] > STASH_LIFE do
		tremove(queue, 1)
		stashed = stashed - 1
	end
	local entry = tremove(queue, 1)
	if entry then
		stashed = stashed - 1
	end
	if not queue[1] then
		speakers[text] = nil
	end
	return entry
end

-- Silver is no class color, so an NPC we cannot place never passes for a player.
local UNKNOWN_SPEAKER = K.Colors.silver

local function SpeakerPrefix(entry)
	if not C.Chat.BubbleName or not entry then
		return ""
	end
	local sender, guid = entry[1], entry[2]
	local color, level = nil, ""
	if guid and guid ~= "" then
		local _, class = GetPlayerInfoByGUID(guid)
		if not IsSecret(class) and class then
			color = K.ClassColors[class]
		end
		-- An NPC takes the reaction color of its nameplate and health bar.
		local index
		index, level = DescribeSpeaker(guid)
		if not color and index then
			local palette = C.Unitframe and C.Unitframe.ReactionColors
			color = palette and palette[index]
		end
	end
	color = color or UNKNOWN_SPEAKER
	local r, g, b = color.r or color[1], color.g or color[2], color.b or color[3]
	return level .. K.RGBToHex(r, g, b) .. sender .. ":|r "
end

local function CreateMirror()
	local frame = CreateFrame("Frame", nil, layer)
	frame:Hide()
	K.CreateGradientBackground(frame, 0.85)
	K.CreateShadow(frame)

	local text = frame:CreateFontString(nil, "OVERLAY")
	text:SetPoint("TOPLEFT", PADDING, -PADDING)
	text:SetJustifyH("LEFT")
	text:SetWordWrap(true)
	-- A link or a long word without spaces wraps too, as in Blizzard's bubbles.
	if text.SetNonSpaceWrap then
		text:SetNonSpaceWrap(true)
	end
	frame.text = text

	local fade = frame:CreateAnimationGroup()
	local alpha = fade:CreateAnimation("Alpha")
	alpha:SetFromAlpha(0)
	alpha:SetToAlpha(1)
	alpha:SetDuration(FADE_IN)
	frame.fade = fade
	return frame
end

-- The client colors the text by chat type (party blue, yell red, NPC yellow) and
-- the shadow borrows that color. White text keeps the black shadow, since a white
-- glow would only blur it.
local TINT_ALPHA = 0.6

local function TintShadow(mirror, r, g, b)
	if C.Chat.BubbleChatColor and not (r > 0.95 and g > 0.95 and b > 0.95) then
		K.SetShadowColor(mirror, r, g, b, TINT_ALPHA)
	else
		K.SetShadowColor(mirror, 0, 0, 0, 1)
	end
end

-- prefix is the speaker part, worked out once when the words first show.
local function SetMirrorText(mirror, message, r, g, b, prefix)
	local fs = mirror.text
	local size = FontSize()
	fs:SetFont(K.GetFont(C.Chat.Font), size, C.Chat.FontOutline and "OUTLINE" or "")
	fs:SetShadowColor(0, 0, 0, 1)
	fs:SetShadowOffset(1, -1)
	fs:SetTextColor(r, g, b)
	TintShadow(mirror, r, g, b)

	local shown = prefix .. (Module.Emojify and Module.Emojify(message) or message)
	fs:SetText(shown)
	fs:SetWidth(0)
	local natural = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
	local width = math_min(natural, size * WIDTH_PER_FONT_PX)
	fs:SetWidth(width + 1)
	-- Wrapped lines are often shorter than the cap, so the box hugs them.
	local wrapped = fs.GetWrappedWidth and fs:GetWrappedWidth()
	if not IsSecret(wrapped) and wrapped and wrapped > 0 and wrapped < width then
		width = wrapped
		fs:SetWidth(width + 1)
	end
	mirror:SetSize(floor(width + 1 + PADDING * 2 + 0.5), floor(fs:GetStringHeight() + PADDING * 2 + 0.5))

	-- Newest bubble on top where two overlap.
	nextLevel = nextLevel % 100 + 1
	mirror:SetFrameLevel(nextLevel * 3)
	mirror.message = message
	mirror:Show()
	mirror.fade:Play()
end

local function Release(bubble, holder)
	local mirror = mirrors[bubble]
	if mirror then
		mirror:Hide()
		mirror.message = nil
	end
	if holder then
		holder:SetAlpha(1)
	end
end

-- Returns true while the bubble is on screen.
local function Follow(bubble, mirror)
	if bubble:IsForbidden() or not bubble:IsShown() then
		mirror:Hide()
		mirror.message = nil
		return false
	end
	local holder = bubble:GetChildren()
	local str = holder and holder.String
	if not str then
		mirror:Hide()
		return false
	end

	local message = str:GetText()
	-- Test for secret first: comparing a secret value is an error.
	if IsSecret(message) or not message or message == "" then
		-- Nothing we may read, so the client's own bubble shows again.
		Release(bubble, holder)
		return false
	end
	holder:SetAlpha(0)

	-- Colors go into locals first: a call in the middle of an argument list
	-- passes only its first value.
	if message ~= mirror.message then
		-- New words, so a new speaker comes off the queue.
		mirror.prefix = SpeakerPrefix(TakeSpeaker(message))
		mirror.resize = nil
		local r, g, b = str:GetTextColor()
		SetMirrorText(mirror, message, r, g, b, mirror.prefix)
	elseif mirror.resize then
		-- The same words after a scale change: resize, keep the speaker.
		mirror.resize = nil
		local r, g, b = str:GetTextColor()
		SetMirrorText(mirror, message, r, g, b, mirror.prefix or "")
	end

	-- Our bottom center on the bubble's, in our layer's coordinates.
	local cx, bottom = holder:GetCenter(), holder:GetBottom()
	if not cx or not bottom then
		return true
	end
	local ratio = holder:GetEffectiveScale() / layer:GetEffectiveScale()
	local x, y = cx * ratio, bottom * ratio
	if not mirror.x or abs(mirror.x - x) > 0.5 or abs(mirror.y - y) > 0.5 then
		mirror.x, mirror.y = x, y
		mirror:ClearAllPoints()
		mirror:SetPoint("BOTTOM", layer, "BOTTOMLEFT", x, y)
	end
	return true
end

local function Adopt(bubble)
	if mirrors[bubble] or bubble:IsForbidden() then
		return
	end
	local holder = bubble:GetChildren()
	if not holder or holder:IsForbidden() or not holder.String then
		return
	end
	mirrors[bubble] = CreateMirror()
	-- The client reuses bubbles and ours keeps this one invisible, so the follow
	-- loop has to wake whenever it shows again, whatever chat type brought it.
	bubble:HookScript("OnShow", function()
		driver:Show()
	end)
end

local function OnUpdate(self)
	if GetTime() < scanUntil then
		-- The list can come back as a secret table, which cannot be walked.
		local list = GetAllChatBubbles()
		if not IsSecret(list) and list then
			for _, bubble in pairs(list) do
				Adopt(bubble)
			end
		end
	end

	local active = false
	for bubble, mirror in pairs(mirrors) do
		if Follow(bubble, mirror) then
			active = true
		end
	end

	-- A chat event or a bubble's OnShow wakes the loop again.
	if not active and GetTime() >= scanUntil then
		self:Hide()
	end
end

-- NPC names are left whole: Ambiguate would cut one with a hyphen in it.
local function Stash(message, sender, guid, isNPC)
	if IsSecret(message) or IsSecret(sender) or not (message and sender) then
		return
	end
	if stashed >= MAX_STASHED then
		wipe(speakers)
		stashed = 0
	end
	stashed = stashed + 1
	local queue = speakers[message]
	if not queue then
		queue = {}
		speakers[message] = queue
	end
	queue[#queue + 1] = { isNPC and sender or Ambiguate(sender, "none"), (not IsSecret(guid) and guid) and guid or nil, GetTime() }
end

local function OnEvent(self, event, message, sender, _, _, _, _, _, _, _, _, _, guid)
	if event == "PLAYER_ENTERING_WORLD" then
		wipe(speakers)
		stashed = 0
		wipe(seen)
		seenCount = 0
		for bubble in pairs(mirrors) do
			mirrors[bubble]:Hide()
			mirrors[bubble].message = nil
		end
		-- A bubble still up after the load is invisible, so the follow loop has
		-- to look at it again.
		self:Show()
		return
	end
	if event == "NAME_PLATE_UNIT_ADDED" then
		Remember(message)
		return
	elseif event == "PLAYER_TARGET_CHANGED" then
		Remember("target")
		return
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		Remember("mouseover")
		return
	end
	if event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
		layer:SetScale(UIParent:GetEffectiveScale() / WorldFrame:GetEffectiveScale())
		for _, mirror in pairs(mirrors) do
			mirror.x = nil
			mirror.resize = true -- resize on the next frame, same speaker
		end
		self:Show()
		return
	end

	local cvar = SPAWN_EVENTS[event]
	if not (cvar and GetCVarBool(cvar)) then
		return
	end
	Stash(message, sender, guid, strfind(event, "MONSTER", 1, true) ~= nil)
	scanUntil = GetTime() + SCAN_WINDOW
	self:Show()
end

function Module:SetupBubbles()
	if not C.Chat.SkinBubbles or not GetAllChatBubbles then
		return
	end

	-- On the WorldFrame, so bubbles stay when the UI is hidden, as the client's
	-- do. Scaled so the shadow and font match the rest of the UI.
	layer = CreateFrame("Frame", nil, WorldFrame)
	layer:SetAllPoints(WorldFrame)
	layer:SetFrameStrata("BACKGROUND")
	layer:SetScale(UIParent:GetEffectiveScale() / WorldFrame:GetEffectiveScale())

	driver = CreateFrame("Frame", nil, layer)
	driver:Hide()
	for event in pairs(SPAWN_EVENTS) do
		driver:RegisterEvent(event)
	end
	driver:RegisterEvent("PLAYER_ENTERING_WORLD")
	-- Registered even while Bubble Speaker Name is off, so it can be turned on
	-- without a reload. Remember does nothing until then.
	driver:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	driver:RegisterEvent("PLAYER_TARGET_CHANGED")
	driver:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
	driver:RegisterEvent("UI_SCALE_CHANGED")
	driver:RegisterEvent("DISPLAY_SIZE_CHANGED")
	driver:SetScript("OnEvent", OnEvent)
	driver:SetScript("OnUpdate", OnUpdate)
end

-- For the headless tests.
Module.BubbleStash = function(message, sender, guid, isNPC)
	Stash(message, sender, guid, isNPC)
end
Module.BubbleSpeaker = function(message)
	return SpeakerPrefix(TakeSpeaker(message))
end
