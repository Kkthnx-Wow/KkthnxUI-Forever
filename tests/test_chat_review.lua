-- Chat review fixes (Modules/Chat/Core.lua, Extras.lua):
-- the channel and name rewrite changes the stored line through the frame's
-- own TransformMessages instead of writing into the history entry, coin icons
-- go back to words for Copy Chat and /find, and the friend online line is
-- sent through the locale table like its offline neighbour.
local env = sandbox.env

env.ChatFrameUtil = { AddMessageEventFilter = function() end }
env.issecretvalue = function(v)
	return type(v) == "table" and v.secret == true
end
env.GOLD_AMOUNT = "%d Gold"
env.SILVER_AMOUNT = "%d Silver"
env.COPPER_AMOUNT = "%d Copper"
env.ERR_FRIEND_ONLINE_SS = "|Hplayer:%s|h[%s]|h has come online."

local K, C, L = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/Chat/Core.lua")
sandbox:load("Modules/Chat/Extras.lua")
local Chat = K:GetModule("Chat")

-- ---------------------------------------------------------------------------
-- The rewrite goes through TransformMessages
-- ---------------------------------------------------------------------------

-- A chat frame with a history buffer whose entries refuse a field write, so a
-- direct `entry.message = ...` from addon code fails the test.
local function NewFrame()
	local frame = { stored = {}, transforms = 0, dirty = 0, directWrites = 0 }
	local function Entry(message, r, g, b)
		local real = { message = message, r = r, g = g, b = b }
		return setmetatable({}, {
			__index = real,
			__newindex = function()
				frame.directWrites = frame.directWrites + 1
			end,
		})
	end
	frame.historyBuffer = {
		GetEntryAtIndex = function(_, index)
			return frame.stored[#frame.stored - index + 1]
		end,
	}
	function frame:AddMessage(text, r, g, b)
		self.stored[#self.stored + 1] = Entry(text, r, g, b)
	end
	function frame:MarkDisplayDirty()
		self.dirty = self.dirty + 1
	end
	-- As ScrollingMessageFrameMixin: each entry is unpacked, tested and, when
	-- it matches, replaced by a new entry built from the transform's result.
	function frame:TransformMessages(predicate, transform)
		self.transforms = self.transforms + 1
		for i, entry in ipairs(self.stored) do
			if predicate(entry.message, entry.r, entry.g, entry.b) then
				self.stored[i] = Entry(transform(entry.message, entry.r, entry.g, entry.b))
			end
		end
	end
	return frame
end

check(type(Chat.HookShortening) == "function", "the rewrite hook is reachable")

C.Chat.ShortenChannels = true
C.Chat.NameLevels = false
C.Chat.NameClassIcon = false
C.Chat.NameRaceIcon = false

local frame = NewFrame()
Chat.HookShortening(frame)

local OLD = "|Hchannel:channel:1|h[1. General]|h Hello"
frame:AddMessage("an older line", 1, 1, 1)
frame:AddMessage(OLD, 1, 0.75, 0.75)
local newest = frame.stored[#frame.stored]
check(newest.message == "|Hchannel:channel:1|h[1]|h Hello", "the channel tag is shortened (got " .. tostring(newest.message) .. ")")
check(newest.r == 1 and newest.g == 0.75 and newest.b == 0.75, "the colour is kept")
check(frame.stored[1].message == "an older line", "older lines are left as they were")
check(frame.directWrites == 0, "no field of a stored entry is written from addon code")
check(frame.transforms == 1, "the line is changed through TransformMessages")

-- A line with nothing to shorten does not walk the buffer.
frame:AddMessage("|Hplayer:Bob|h[Bob]|h waves", 1, 1, 1)
check(frame.transforms == 1, "a line that stays the same makes no transform")

-- Another addon's print with Blizzard's coin markup never passes a message
-- filter, so the stored line takes our coins here.
C.Chat.CoinIcons = true
local blizzGold = "Repair cost: 2|TInterface\\MoneyFrame\\UI-GoldIcon:14:14:2:0|t"
frame:AddMessage(blizzGold, 1, 1, 1)
local coinLine = frame.stored[#frame.stored].message
check(coinLine == "Repair cost: 2|TInterface\\AddOns\\KkthnxUI\\Media\\Textures\\Coin_Gold.tga:0|t", "an addon's coin markup takes our coins (got " .. tostring(coinLine) .. ")")
check(frame.transforms == 2, "the coin line is changed through TransformMessages")
C.Chat.CoinIcons = false
frame:AddMessage(blizzGold, 1, 1, 1)
check(frame.stored[#frame.stored].message == blizzGold, "coin icons off leaves the markup")
check(frame.transforms == 2, "and makes no transform")
C.Chat.CoinIcons = true
frame:AddMessage("|TInterface\\Icons\\Spell_Holy_Heal:0|t healed", 1, 1, 1)
check(frame.transforms == 2, "other icons make no transform")

-- ---------------------------------------------------------------------------
-- Coin icons back to words
-- ---------------------------------------------------------------------------
check(type(Chat.RestoreCoins) == "function", "coins can be turned back into words")
local iconLine = Chat.CoinText("Money: 5 Gold, 3 Silver, 20 Copper")
check(iconLine:find("Coin_Gold", 1, true) ~= nil, "the test line has coin icons")
local words = Chat.RestoreCoins(iconLine)
check(words == "Money: 5 Gold 3 Silver 20 Copper", "coin icons read as amounts again (got " .. tostring(words) .. ")")
check(Chat.RestoreCoins("no money here") == "no money here", "a line without coins is unchanged")

-- ---------------------------------------------------------------------------
-- Friend online goes through the locale table
-- ---------------------------------------------------------------------------
local seen = {}
local proxy = getmetatable(L)
local oldIndex = proxy.__index
proxy.__index = function(t, key)
	seen[key] = true
	return oldIndex(t, key)
end
C.Chat.ShortLines = true
C.Chat.CoinIcons = false
C.Chat.RememberSent = false
C.Chat.ChannelColorMemory = false
C.Chat.GroupLearned = false
Chat:SetupExtras()
proxy.__index = oldIndex
check(seen["|Hplayer:%1$s|h[%2$s]|h online"] == true, "the friend online template is looked up in the locale table")
