--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/QuestAnnounce.lua
	Purpose:
		Tell the group when you accept or finish a quest, with a clickable quest
		link, so a party working through the same story stays in step. Nothing is
		said while solo, and world quests are left out.
		Objective progress can be told too: each finished objective, every step,
		or a few milestones sized to how many the objective needs.

		Accepting is told from the accept event. Finishing is told when a quest in
		the log turns complete, found by checking the log when it changes and
		remembering which quests have already been announced. Anything seen while
		the log is still loading after login only records, so quests that were
		already done are not repeated.

		Messages go out through a short queue, one per SAY_GAP seconds. Chat is a
		server packet, and a burst of them gets a client disconnected.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local format = string.format
local ipairs = ipairs
local ceil = math.ceil
local type = type
local wipe = wipe
local tonumber = tonumber
local strsplit = strsplit
local GetLocale = GetLocale
local IsSecret = K.IsSecret
local Channel = K.GroupChannel
local C_QuestLog = C_QuestLog
local SendChatMessage = C_ChatInfo.SendChatMessage

local done = {} -- quest id -> true once announced as complete

-- The quest log fills in over several updates after login, so completion states
-- seen inside this window are recorded but never announced.
local SETTLE_TIME = 15
local startTime = 0

-- Seconds between messages, and how many may wait. Past the cap, newest are dropped.
local SAY_GAP = 1.5
local MAX_QUEUED = 4
local outbox, draining = {}, false

local function Drain()
	local text = table.remove(outbox, 1)
	if not text then
		draining = false
		return
	end
	local channel = Channel()
	if channel and not K.ChatLocked() then
		SendChatMessage(text, channel)
	end
	if #outbox > 0 then
		C_Timer.After(SAY_GAP, Drain)
	else
		draining = false
	end
end

-- Progress lines are capped so a big pull cannot flood chat. Accepted and
-- Completed lines are the ones that matter, so they always get a place.
local function Say(text, progressLine)
	if not Channel() or (progressLine and #outbox >= MAX_QUEUED) then
		return
	end
	outbox[#outbox + 1] = text
	if not draining then
		draining = true
		C_Timer.After(0, Drain)
	end
end

local function Title(questID)
	return _G.GetQuestLink(questID) or C_QuestLog.GetTitleForQuestID(questID) or ""
end

-- French and Portuguese count 0 as singular, the other two-form locales do not.
local ZERO_IS_ONE = { frFR = true, ptBR = true }
local locale = GetLocale()

-- Which form of a |4one:many; or |4one:few:many; escape a count takes.
local function PluralForm(n, forms)
	if #forms >= 3 then
		local tens, hundreds = n % 10, n % 100
		if tens == 1 and hundreds ~= 11 then
			return forms[1]
		elseif tens >= 2 and tens <= 4 and (hundreds < 12 or hundreds > 14) then
			return forms[2]
		end
		return forms[3]
	end
	if n == 1 or (n == 0 and ZERO_IS_ONE[locale]) then
		return forms[1]
	end
	return forms[2] or forms[1]
end

-- Some locales put a plural escape in objective text (frFR kill objectives read
-- "2/5 |4personnage tue:personnages tues;"). The chat frame resolves it when it
-- draws, but the server refuses it in a sent message, so it is resolved here
-- against the last number before it.
local function ResolvePlurals(text)
	if not text:find("|4", 1, true) then
		return text
	end
	return (text:gsub("()|4([^;]*);", function(pos, body)
		local forms = { strsplit(":", body) }
		local n = tonumber(text:sub(1, pos - 1):match("(%d+)%D*$")) or 0
		return PluralForm(n, forms)
	end))
end

local function OnAccepted(_, _, questID)
	if not questID or C_QuestLog.IsWorldQuest(questID) then
		return
	end
	Say(format(L["Accepted: %s"], Title(questID)))
end

-- quest id -> { [objective index] = count fulfilled }, what was last seen.
local progress = {}
-- quest id -> { [objective index] = highest count seen }, so losing items and
-- getting them back does not repeat a milestone.
local peaks = {}

-- The last milestone reached at count out of need. Up to 2 needed, every step;
-- up to 5, halfway; up to 12, thirds; past that, quarters. Points round up.
local function Milestone(count, need)
	if count >= need then
		return need
	end
	local parts = need <= 2 and need or need <= 5 and 2 or need <= 12 and 3 or 4
	for k = parts - 1, 1, -1 do
		local point = ceil(need * k / parts)
		if count >= point then
			return point
		end
	end
	return 0
end

local function ReachedMilestone(objective, peak, count)
	local need = objective.numRequired
	if type(need) ~= "number" or IsSecret(need) or need < 1 then
		return objective.finished
	end
	return Milestone(count, need) > Milestone(peak, need)
end

-- Objective steps since the last look: "DONE" tells a newly finished objective,
-- "EVERY" each step, "MILESTONE" a step that reaches a new milestone. A quest
-- that finished in this look gets only its Completed line, and the first look
-- at a quest only records where it stands.
local function CheckObjectives(questID, settled)
	local mode = C.QoL.QuestProgress
	local objectives = C_QuestLog.GetQuestObjectives(questID)
	if not objectives then
		return
	end
	local seen = progress[questID]
	local first = seen == nil
	if first then
		seen = {}
		progress[questID] = seen
		peaks[questID] = {}
	end
	local peak = peaks[questID]
	for i, objective in ipairs(objectives) do
		local count = objective.numFulfilled
		if type(count) == "number" and not IsSecret(count) then
			local before = seen[i]
			seen[i] = count
			local highest = peak[i] or before or count
			peak[i] = count > highest and count or highest
			local text = objective.text
			if settled and not first and before and count > before and type(text) == "string" and not IsSecret(text) and text ~= "" then
				if mode == "EVERY" or (mode == "DONE" and objective.finished) or (mode == "MILESTONE" and ReachedMilestone(objective, highest, count)) then
					Say(format("%s: %s", Title(questID), ResolvePlurals(text)), true)
				end
			end
		end
	end
end

local function Scan()
	local settled = GetTime() - startTime > SETTLE_TIME
	local wantProgress = C.QoL.QuestProgress and C.QoL.QuestProgress ~= "OFF"
	for index = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(index)
		local questID = info and not info.isHeader and info.questID
		if questID and not C_QuestLog.IsWorldQuest(questID) then
			if not done[questID] and C_QuestLog.IsComplete(questID) then
				done[questID] = true
				if settled then
					Say(format(L["Completed: %s"], Title(questID)))
				end
			elseif wantProgress and not done[questID] then
				CheckObjectives(questID, settled)
			end
		end
	end
end

-- The log event comes in bursts, so one look a moment after it settles is enough.
local function OnLogChanged()
	K.Coalesce("QuestAnnounce.Scan", 0.5, Scan)
end

function Module:SetupQuestAnnounce()
	-- After a reload in a fight this runs only once the fight is over, so the
	-- window is counted from here, and the log as it stands is read at once.
	startTime = GetTime()
	OnLogChanged()
	self:RegisterEvent("QUEST_ACCEPTED", OnAccepted)
	self:RegisterEvent("QUEST_LOG_UPDATE", OnLogChanged)
	self:RegisterEvent("QUEST_REMOVED", function(_, _, questID)
		done[questID] = nil
		progress[questID] = nil
		peaks[questID] = nil
	end)
end

-- What was seen is dropped too, so switching it on again only records the log
-- first and does not announce what was finished in between.
function Module:StopQuestAnnounce()
	K.CancelCoalesce("QuestAnnounce.Scan")
	wipe(outbox)
	wipe(done)
	wipe(progress)
	wipe(peaks)
end
