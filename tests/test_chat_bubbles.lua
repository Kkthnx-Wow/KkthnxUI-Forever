-- Chat bubble speaker names (Chat/Bubbles.lua): each bubble takes its own
-- speaker even when two say the same words, NPCs never borrow a class color,
-- and NPC names stay whole.

local env = sandbox.env
local now = 100
env.GetTime = function()
	return now
end
env.Ambiguate = function(name)
	return (name:gsub("%-.*", ""))
end
env.GetPlayerInfoByGUID = function(guid)
	if guid == "Player-1-A" then
		return "Mage", "MAGE"
	end
	if guid == "Player-1-B" then
		return "Warrior", "WARRIOR"
	end
end
env.UnitTokenFromGUID = function()
	return nil
end
-- Brakk has only a nameplate, which the game's GUID lookup does not find.
local plates = {}
env.UnitExists = function(unit)
	return plates[unit] ~= nil
end
env.UnitGUID = function(unit)
	return plates[unit]
end
env.UnitIsPlayer = function()
	return false
end
env.UnitLevel = function()
	return 12
end

-- The frame path (SetupBubbles -> OnEvent -> OnUpdate -> Adopt -> Follow) reads
-- these when the file loads, so they go in before it.
local bubbleList = {}
env.C_ChatBubbles = {
	GetAllChatBubbles = function()
		return bubbleList
	end,
}
env.GetCVarBool = function()
	return true
end

-- Every fake FontString keeps its color and sizes. SetTextColor throws on a bad
-- argument, as the game's does.
local textErrors = {}
sandbox.frameIndexNil = {} -- a sentinel of our own, so a nil below means "not handled"
sandbox.frameIndex = function(frame, k)
	-- KKUI_Shadow and the like are fields the addon sets, not widget methods, so an
	-- unset one reads nil as in game rather than the sandbox's no-op method.
	if type(k) == "string" and k:find("^KKUI_") then
		return sandbox.frameIndexNil
	end
	if frame.__type ~= "FontString" then
		return nil
	end
	if k == "SetTextColor" then
		return function(self, r, g, b, a)
			if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then
				local msg = "bad argument to 'SetTextColor' (" .. type(r) .. ", " .. type(g) .. ", " .. type(b) .. ")"
				textErrors[#textErrors + 1] = msg
				error(msg, 2)
			end
			self.__color = { r, g, b, a }
		end
	elseif k == "GetTextColor" then
		return function(self)
			local c = self.__color or { 1, 1, 1, 1 }
			return c[1], c[2], c[3], c[4] or 1
		end
	elseif k == "GetStringWidth" or k == "GetUnboundedStringWidth" then
		return function(self)
			return #(self.__text or "") * 7
		end
	elseif k == "GetStringHeight" then
		return function()
			return 14
		end
	end
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K:NewModule("Chat")
sandbox:load("Modules/Chat/Bubbles.lua")
local Chat = sandbox:module("Chat")
C.Chat.BubbleName = true

Chat.BubbleStash("hi", "Jaina-Realm", "Player-1-A")
Chat.BubbleStash("hi", "Garrosh-Realm", "Player-1-B")
local first, second = Chat.BubbleSpeaker("hi"), Chat.BubbleSpeaker("hi")
check(first:find("Jaina:", 1, true) and first:find(K.ClassColorHex("MAGE"), 1, true), "the first bubble takes the first speaker")
check(second:find("Garrosh:", 1, true) and second:find(K.ClassColorHex("WARRIOR"), 1, true), "the second bubble its own speaker")
check(Chat.BubbleSpeaker("hi") == "", "a bubble with no speaker left gets no name")

Chat.BubbleStash("Welcome, traveller.", "Master Gadrin", "Creature-0-1-2-3-3188-0", true)
local npc = Chat.BubbleSpeaker("Welcome, traveller.")
local SILVER = K.RGBToHex(K.Colors.silver[1], K.Colors.silver[2], K.Colors.silver[3])
check(npc == SILVER .. "Master Gadrin:|r ", "an NPC we cannot place reads in our silver, not the words' colour or a class colour")

-- A quest giver with only a nameplate: found by walking the plates, so he takes
-- the friendly reaction color and shows his level.
C.Unitframe.ReactionColors = C.Unitframe.ReactionColors or {}
C.Unitframe.ReactionColors[5] = { 0.2, 0.8, 0.2 }
K.UnitReactionIndex = function()
	return 5
end
K.UnitDifficultyColor = function()
	return { r = 1, g = 1, b = 0 }
end
plates.nameplate3 = "Creature-0-1-2-3-265809-0"
Chat.BubbleStash("Have a seat.", "Brakk", "Creature-0-1-2-3-265809-0", true)
local brakk = Chat.BubbleSpeaker("Have a seat.")
check(brakk:find(K.RGBToHex(0.2, 0.8, 0.2) .. "Brakk:|r", 1, true), "an NPC with only a nameplate takes its reaction colour: " .. brakk)
check(brakk:find("12|r ", 1, true), "and shows its level")

-- Off the plates and never seen: silver.
plates.nameplate3 = nil
Chat.BubbleStash("Still here.", "Brakk", "Creature-0-1-2-3-265809-0", true)
check(Chat.BubbleSpeaker("Still here."):find(SILVER .. "Brakk:", 1, true), "a speaker never seen falls back to silver")

Chat.BubbleStash("For the Alliance!", "Ironforge-Guard", "Creature-0-1-2-3-5595-0", true)
check(Chat.BubbleSpeaker("For the Alliance!"):find("Ironforge-Guard", 1, true), "an NPC name with a hyphen stays whole")

Chat.BubbleStash("old", "Jaina-Realm", "Player-1-A")
now = now + 30
check(Chat.BubbleSpeaker("old") == "", "a speaker no bubble took goes stale")

-- The frame path: an NPC bubble on screen, adopted and drawn over by our own.
C.Chat.SkinBubbles = true
C.Chat.BubbleName = true

local function FakeBubble(words)
	local bubble = sandbox.newFrame(sandbox, "Frame")
	local holder = sandbox.newFrame(sandbox, "Frame", nil, bubble)
	local str = sandbox.newFrame(sandbox, "FontString", nil, holder)
	str.__text = words
	str.__color = { 1, 0.82, 0 } -- NPC yellow
	holder.String = str
	holder.GetCenter = function()
		return 400, 300
	end
	holder.GetBottom = function()
		return 280
	end
	bubble.GetChildren = function()
		return holder
	end
	return bubble, holder
end

-- Our mirrors are the FontStrings that show a given text, other than the bubble's own.
local function MirrorTexts(shown)
	local found = {}
	for _, frame in ipairs(sandbox.frames) do
		local text = frame.__type == "FontString" and frame.__text
		-- The speaker's name carries color codes; compare the plain words.
		text = text and text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		if text == shown and not rawget(frame.__parent, "String") then
			found[#found + 1] = frame
		end
	end
	return found
end

Chat:SetupBubbles()
local driver
for _, frame in ipairs(sandbox.frames) do
	if frame.__events.CHAT_MSG_MONSTER_SAY then
		driver = frame
	end
end
check(driver and driver.__scripts.OnUpdate, "SetupBubbles makes a driver with an OnUpdate")

local WORDS = "You there, peon!"
local GUID = "Creature-0-1-2-3-3188-0"
local bubble1, holder1 = FakeBubble(WORDS)
bubbleList[1] = bubble1
-- Arg 12 of a chat event is the speaker's GUID.
sandbox:fire("CHAT_MSG_MONSTER_SAY", WORDS, "Brakk", "", "", "", "", 0, 0, "", 0, 0, GUID)
check(driver.__shown, "a spawning chat event wakes the driver")

local ok, err = pcall(driver.__scripts.OnUpdate, driver, 0.016)
check(ok, "the follow loop runs without an error: " .. tostring(err))
check(#textErrors == 0, "SetTextColor gets three numbers: " .. tostring(textErrors[1]))

local mirror1 = MirrorTexts("Brakk: " .. WORDS)[1]
check(mirror1, "our bubble shows the NPC's name before the words")
local r, g, b
if mirror1 then
	r, g, b = mirror1:GetTextColor()
end
check(r == 1 and g == 0.82 and b == 0, "our bubble keeps the NPC yellow of the client's text")
check(holder1:GetAlpha() == 0, "the client's bubble is made invisible under ours")

-- Another speaker says the same words a moment later, in a second bubble.
local bubble2, holder2 = FakeBubble(WORDS)
bubbleList[2] = bubble2
now = now + 0.1
sandbox:fire("CHAT_MSG_MONSTER_SAY", WORDS, "Grunt Logash", "", "", "", "", 0, 0, "", 0, 0, "Creature-0-1-2-3-3296-0")
ok, err = pcall(driver.__scripts.OnUpdate, driver, 0.016)
check(ok, "the second bubble follows without an error: " .. tostring(err))
check(#MirrorTexts("Grunt Logash: " .. WORDS) == 1, "a second bubble with the same words takes its own speaker")
check(#MirrorTexts("Brakk: " .. WORDS) == 1, "the first bubble keeps its speaker")
check(holder2:GetAlpha() == 0, "the second client bubble is hidden under ours too")

-- A speaker whose plate showed a moment ago and has since gone is remembered.
plates.nameplate4 = "Creature-0-1-2-3-3143-0"
sandbox:fire("NAME_PLATE_UNIT_ADDED", "nameplate4")
plates.nameplate4 = nil
Chat.BubbleStash("Lok'tar!", "Grunt Gritch", "Creature-0-1-2-3-3143-0", true)
check(Chat.BubbleSpeaker("Lok'tar!"):find(K.RGBToHex(0.2, 0.8, 0.2) .. "Grunt Gritch:|r", 1, true), "a speaker whose plate just left keeps its reaction colour")
