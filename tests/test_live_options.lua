-- Options that used to need a reload: each must start and stop on its toggle,
-- leave nothing listening once off, and work again when switched back on.
local env = sandbox.env
local combat = false
env.InCombatLockdown = function()
	return combat
end

-- Chat filters, kept the way the game keeps them: one entry per callback.
local filters = {}
env.ChatFrameUtil = env.ChatFrameUtil or {}
env.ChatFrameUtil.AddMessageEventFilter = function(event, fn)
	local list = filters[event] or {}
	filters[event] = list
	for _, known in ipairs(list) do
		if known == fn then
			return
		end
	end
	list[#list + 1] = fn
end
env.ChatFrameUtil.RemoveMessageEventFilter = function(event, fn)
	for i, known in ipairs(filters[event] or {}) do
		if known == fn then
			table.remove(filters[event], i)
			return
		end
	end
end
local function Filters(event)
	return filters[event] and #filters[event] or 0
end

local drivers = {}
env.RegisterStateDriver = function(frame, state)
	drivers[frame] = state
end
env.UnregisterStateDriver = function(frame)
	drivers[frame] = nil
end
env.CancelUnitBuff = function() end
env.LoggingCombat = function()
	return false
end
env.UpdateInviteConfirmationDialogs = function() end
env.ERR_INVITED_TO_GUILD_SSS = "%s invites you to join %s-%s"
env.GetProfessions = function() end
env.C_PaperDollInfo = { GetTemporaryEnchantmentInfo = function() end }
env.C_Item = env.C_Item or {}
env.C_Item.GetItemSubClassInfo = function()
	return "Fishing Poles"
end
env.C_Item.GetItemCount = function()
	return 0
end
env.C_QuestLog = {
	GetNumQuestLogEntries = function()
		return 0, 0
	end,
	IsWorldQuest = function()
		return false
	end,
}

-- Text with a size, which the stats frame fits itself to.
local realCreate = env.CreateFrame
env.CreateFrame = function(...)
	local frame = realCreate(...)
	local makeText = frame.CreateFontString
	rawset(frame, "CreateFontString", function(self, ...)
		local text = makeText(self, ...)
		rawset(text, "GetStringWidth", function()
			return 50
		end)
		rawset(text, "GetStringHeight", function()
			return 12
		end)
		return text
	end)
	return frame
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
local movers = {}
K.SetMoverEnabled = function(key, on)
	movers[key] = on
end
sandbox:load("Modules/QoL/Core.lua")
for _, file in ipairs({ "BreathWarning", "SecondaryStats", "RareAlert", "BlockInvites", "QuestAnnounce", "AutoLog", "FastLoot", "TrainAll", "FishingBar", "CancelBuffs", "Reminders" }) do
	sandbox:load("Modules/QoL/" .. file .. ".lua")
end
local QoL = sandbox:module("QoL")
QoL.enabled = true

-- The card is art and buttons; here only that a stop takes it down matters.
local cardsHidden = 0
QoL.HideRareCard = function()
	cardsHidden = cardsHidden + 1
end

local function set(key, value)
	C.QoL[key] = value
	QoL:ApplyFeature(key)
end

-- How many events all frames together listen to.
local function Listening()
	local count = 0
	for _, frame in ipairs(sandbox.frames) do
		for _ in pairs(frame.__events) do
			count = count + 1
		end
	end
	return count
end

for _, key in ipairs({ "BreathWarning", "SecondaryStats", "RareAlert", "BlockInvites", "BlockGuildInvites", "BlockWhispers", "QuestAnnounce", "AutoLog", "FastLoot", "TrainAll", "FishingBar", "FishingSounds", "CancelBuffs", "Reminders" }) do
	set(key, false)
	-- The first run builds the frames, some of which keep a watcher of their own.
	set(key, true)
	check(QoL:IsFeatureRunning(key), key .. " starts live")
	set(key, false)
	check(not QoL:IsFeatureRunning(key), key .. " stops live")
	local idle = Listening()
	set(key, true)
	local running = Listening()
	set(key, false)
	check(Listening() == idle, key .. " leaves nothing listening (" .. Listening() .. ", was " .. idle .. ")")
	set(key, true)
	check(Listening() == running, key .. " does not stack when switched on again")
	set(key, false)
	check(#sandbox.errors == 0, key .. " raises no error: " .. tostring(sandbox.errors[1]))
end

for _, key in ipairs({ "SecondaryStats", "RareCard", "FishingBar", "Reminders" }) do
	check(movers[key] == false, key .. " leaves Move UI while off")
end

check(cardsHidden > 0, "switching Rare Alert off takes its card down")

-- The whisper memory is shared: one block stopping must not end it for another.
set("BlockWhispers", true)
set("BlockGuildInvites", true)
check(Filters("CHAT_MSG_WHISPER") == 1 and Filters("CHAT_MSG_SYSTEM") == 1, "both chat filters are in")
set("BlockWhispers", false)
check(Filters("CHAT_MSG_WHISPER") == 0, "the whisper filter comes out")
local heard = false
for _, frame in ipairs(sandbox.frames) do
	heard = heard or frame.__events.CHAT_MSG_WHISPER_INFORM ~= nil
end
check(heard, "guild invites still learn who you whispered")
set("BlockGuildInvites", false)
check(Filters("CHAT_MSG_SYSTEM") == 0, "the guild invite filter comes out")

-- Secure frames wait for the end of the fight.
set("FishingBar", true)
local bar = env.KKUI_FishingBar
check(drivers[bar] == "visibility", "the fishing bar follows its macro condition")
combat = true
set("FishingBar", false)
check(drivers[bar] == "visibility", "in a fight the bar is not touched")
combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(drivers[bar] == nil and not bar:IsShown(), "after it the bar goes")
combat = true
set("FishingBar", true)
set("FishingBar", false)
combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(drivers[bar] == nil, "on and off within one fight ends off")

set("Reminders", true)
local row = env.KKUI_Reminders
row:Show()
combat = true
set("Reminders", false)
check(row:IsShown(), "in a fight the reminder row stays")
combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
sandbox:runTimers()
check(not row:IsShown(), "after it the row is hidden")

-- ---------------------------------------------------------------------------
-- Automation
-- ---------------------------------------------------------------------------
sandbox:load("Modules/Automation/Core.lua")
for _, file in ipairs({ "DeclineDuel", "MovieSkip", "AutoRepair", "SellJunk", "Restock", "AutoAccept", "BattlegroundRelease", "WhisperInvite" }) do
	sandbox:load("Modules/Automation/" .. file .. ".lua")
end
local Auto = sandbox:module("Automation")
C.Automation.Enable, C.Automation.Restock = false, true
Auto:ApplyAutomation()
local idle = Listening()
C.Automation.Enable = true
Auto:ApplyAutomation()
check(Auto:IsFeatureRunning("Automation") and Auto:IsFeatureRunning("Restock"), "automation starts live")
local both = Listening()
C.Automation.Restock = false
Auto:ApplyAutomation()
check(Auto:IsFeatureRunning("Automation") and not Auto:IsFeatureRunning("Restock"), "Restock stops alone")
C.Automation.Restock = true
Auto:ApplyAutomation()
check(Listening() == both, "and comes back without stacking")
C.Automation.Enable = false
Auto:ApplyAutomation()
check(Listening() == idle, "off, automation leaves nothing listening")

-- ---------------------------------------------------------------------------
-- Chat
-- ---------------------------------------------------------------------------
sandbox:load("Modules/Chat/Core.lua")
for _, file in ipairs({ "Hyperlink", "Filter", "LinkInfo" }) do
	sandbox:load("Modules/Chat/" .. file .. ".lua")
end
local Chat = sandbox:module("Chat")

local flee = sandbox.L["%s attempts to run away in fear!"]
filters.CHAT_MSG_MONSTER_EMOTE = nil
Chat:EnableFleeFilter()
local Flee = filters.CHAT_MSG_MONSTER_EMOTE[1]
C.Chat.HideFleeEmotes = false
check(Flee(nil, nil, flee) == false, "flee lines show with the option off")
C.Chat.HideFleeEmotes = true
check(Flee(nil, nil, flee) == true, "and hide as soon as it is on")

filters.CHAT_MSG_SAY = nil
Chat:EnableFilter()
local Repeat = filters.CHAT_MSG_SAY[1]
C.Chat.SpamFilter = false
Repeat(nil, nil, "buy", "Ann")
check(Repeat(nil, nil, "buy", "Ann") == false, "repeats show with the filter off")
C.Chat.SpamFilter = true
Repeat(nil, nil, "buy", "Ann")
check(Repeat(nil, nil, "buy", "Ann") == true, "and are dropped as soon as it is on")

env.C_Item.GetItemIconByID = function()
	return 134400
end
filters.CHAT_MSG_LOOT = nil
Chat:SetupLinkInfo()
local Loot = filters.CHAT_MSG_LOOT[1]
local link = "|cffffffff|Hitem:2589::::::::1:::::|h[Linen Cloth]|h|r"
C.Chat.LootIcons = false
check(select(2, Loot(nil, nil, link)) == nil, "no loot icon with the option off")
C.Chat.LootIcons = true
check(select(2, Loot(nil, nil, link)) ~= nil, "and one as soon as it is on")

local opened = 0
env.GameTooltip.SetHyperlink = function()
	opened = opened + 1
end
local window = sandbox:newFrame("Frame")
Chat:HookHyperlinkFrame(window)
local hover = window:GetScript("OnHyperlinkEnter")
C.Chat.HyperlinkTooltip = false
hover(window, "item:2589")
check(opened == 0, "no hover tooltip with the option off")
C.Chat.HyperlinkTooltip = true
hover(window, "item:2589")
check(opened == 1, "and one as soon as it is on")

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
