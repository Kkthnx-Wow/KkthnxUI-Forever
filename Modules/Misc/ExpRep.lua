--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/ExpRep.lua
	Purpose:
		One movable bar that replaces the Blizzard status tracker and shows the most
		relevant progress: levelling experience (with rested and quest overlays),
		the watched reputation or honor tracked as experience. Levelling XP wins,
		then reputation, then honor.
		The tooltip lists every applicable section regardless of which one owns the
		bar. Alt right click reports the visible bar to group chat, shift right
		click resets the session leveling stats.

		Paragon, renown and Azerite power belong to later expansions and are not
		read here. Reputation values may come back secret, so that path passes
		them straight to the bar without math.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("ExpRep")

local _G = _G
local format = string.format
local math_huge = math.huge
local math_min = math.min
local math_ceil = math.ceil
local ipairs = ipairs
local pcall = pcall
local select = select
local C_QuestLog = C_QuestLog
local tonumber = tonumber
local type = type

local CreateFrame = CreateFrame
local GetTime = GetTime
local UIParent = UIParent
local UnitLevel = UnitLevel
local UnitXP = UnitXP
local UnitXPMax = UnitXPMax
local GetXPExhaustion = GetXPExhaustion
local GetMaxLevelForPlayerExpansion = GetMaxLevelForPlayerExpansion
local IsXPUserDisabled = IsXPUserDisabled
local IsRestrictedAccount = IsRestrictedAccount
local IsTrialAccount = IsTrialAccount
local IsVeteranTrialAccount = IsVeteranTrialAccount
local IsWatchingHonorAsXP = IsWatchingHonorAsXP
local IsAltKeyDown = IsAltKeyDown
local IsShiftKeyDown = IsShiftKeyDown
local IsInGroup = IsInGroup
local SendChatMessage = C_ChatInfo and C_ChatInfo.SendChatMessage
local UnitHonor = UnitHonor
local UnitHonorMax = UnitHonorMax
local UnitHonorLevel = UnitHonorLevel
local UnitExists = UnitExists
local InCombatLockdown = InCombatLockdown
local C_Timer = C_Timer
local hooksecurefunc = hooksecurefunc
local IsSecret = K.IsSecret

local C_Reputation_GetWatchedFactionData = C_Reputation and C_Reputation.GetWatchedFactionData
local C_GossipInfo_GetFriendshipReputation = C_GossipInfo and C_GossipInfo.GetFriendshipReputation

local SPARK = C.Media.Textures.Spark
local REPORT_COOLDOWN = 10
local INFO_COLOR = K.ColorHex("info")
-- Blizzard's experience blue and rested purple, and its honor orange softened
-- the same way as the power colours.
local XP_COLOR = { 0.00, 0.39, 0.88 }
local RESTED_COLOR = { 0.58, 0.00, 0.55 }
local HONOR_COLOR = { 0.90, 0.30, 0.10 }

local function BarTexture()
	return K.GetTexture(C.Unitframe and C.Unitframe.Texture or "KkthnxUI")
end


local bar
local displayText = ""
local reportLabel = ""
local lastReport = 0

local xpState, repState, honorState = {}, {}, {}

local function CreateFS(parent, size)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(fs, size, K.FontOutlineStyle())
	return fs
end

-- ---------------------------------------------------------------------------
-- Tooltip divider
-- ---------------------------------------------------------------------------
local DIVIDER_TEXTURE = "Interface\\Common\\UI-TooltipDivider-Transparent"
local dividerPool, dividerUsed = {}, 0

local function ReleaseDividers()
	for i = 1, dividerUsed do
		dividerPool[i]:Hide()
	end
	dividerUsed = 0
end

local function AcquireDivider()
	dividerUsed = dividerUsed + 1
	local tex = dividerPool[dividerUsed]
	if not tex then
		tex = _G.GameTooltip:CreateTexture(nil, "OVERLAY")
		tex:SetTexture(DIVIDER_TEXTURE)
		tex:SetHeight(8)
		dividerPool[dividerUsed] = tex
	end
	return tex
end

local function AddTooltipDivider()
	local tt = _G.GameTooltip
	tt:AddLine(" ")
	local line = _G["GameTooltipTextLeft" .. tt:NumLines()]
	if not line then
		return
	end
	local tex = AcquireDivider()
	tex:ClearAllPoints()
	tex:SetPoint("LEFT", tt, "LEFT", 10, 0)
	tex:SetPoint("RIGHT", tt, "RIGHT", -10, 0)
	tex:SetPoint("TOP", line, "TOP", 0, 0)
	tex:Show()
end

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
local function IsMaxLevel()
	local level = UnitLevel("player")
	-- GameRulesUtil knows the effective cap. Without it the XP bar kept showing
	-- a stale 0 / 100m at max level.
	local rules = _G.GameRulesUtil
	if rules and rules.IsPlayerAtEffectiveMaxLevel and rules.IsPlayerAtEffectiveMaxLevel() then
		return true
	end
	if level >= GetMaxLevelForPlayerExpansion() or IsXPUserDisabled() then
		return true
	end
	if (IsRestrictedAccount() or IsTrialAccount() or IsVeteranTrialAccount()) and level == 20 then
		return true
	end
	return false
end
-- The AFK screen and its facts load after this file and ask the same question,
-- so they share this answer rather than a GetMaxPlayerLevel check of their own.
K.IsPlayerAtMaxLevel = IsMaxLevel

local function SetBarValues(statusbar, minValue, maxValue, value)
	-- Midnight can hand back secret reputation numbers, which cannot be compared or
	-- adjusted in Lua. The status bar C setters accept them, so pass them straight
	-- through and let the bar fill without any arithmetic here.
	if IsSecret and (IsSecret(minValue) or IsSecret(maxValue) or IsSecret(value)) then
		statusbar:SetMinMaxValues(minValue, maxValue)
		statusbar:SetValue(value)
		return
	end
	if maxValue <= minValue then
		maxValue = minValue + 1
	end
	statusbar:SetMinMaxValues(minValue, maxValue)
	statusbar:SetValue(value)
end

local function Progress(minValue, maxValue, value)
	if not maxValue or maxValue <= 0 then
		return 0, 1, 0, true, 0
	end
	local current = (value or 0) - (minValue or 0)
	local maximum = maxValue - (minValue or 0)
	if maximum <= 0 then
		maximum = 1
	end
	if current < 0 then
		current = 0
	elseif current > maximum then
		current = maximum
	end
	local percent = (current / maximum) * 100
	return current, maximum, percent, (current >= maximum), (maximum - current)
end

local function AddRemainingLine(state)
	local cur, maxV, remaining = state.cur, state.max, state.remaining
	remaining = remaining or ((maxV or 0) - (cur or 0))
	if remaining < 0 then
		remaining = 0
	end
	local percent = maxV and maxV > 0 and (remaining / maxV * 100) or 0
	local bars = maxV and maxV > 0 and (remaining / maxV * 20) or 0
	_G.GameTooltip:AddDoubleLine(L["Remaining"], format("%s (%.1f%% - %.1f %s)", K.ShortValue(remaining), percent, bars, L["Bars"]), 1, 1, 1)
end

-- The same reaction palette the unit frames use, so a standing reads the same
-- shade on the bar as on an NPC of that faction. Blizzard's table covers any
-- standing ours does not list.
local function ReactionColor(reaction)
	local index = K.ReactionColorFrom and K.ReactionColorFrom[reaction] or reaction
	local ours = C.Unitframe and C.Unitframe.ReactionColors and C.Unitframe.ReactionColors[index]
	if ours then
		return ours[1], ours[2], ours[3]
	end
	local color = _G.FACTION_BAR_COLORS and _G.FACTION_BAR_COLORS[reaction]
	if color then
		return color.r, color.g, color.b
	end
	return 1, 1, 1
end

local function HideVisibleBar()
	displayText = ""
	reportLabel = ""
	bar.text:SetText("")
	bar.rest:Hide()
	bar.quest:Hide()
	bar:Hide()
end

-- ---------------------------------------------------------------------------
-- Fade behaviour
-- ---------------------------------------------------------------------------
local FADE_DURATION = 0.25
local FADE_OUT_DELAY = 0.75
local fadeEventFrame
local hideTimer
local isMouseOver = false
-- Set from the combat events themselves. PLAYER_REGEN_DISABLED fires before the
-- lockdown starts, so InCombatLockdown() still says false at that moment and the
-- bar faded out as the fight began.
local inCombat = false

local function FadeForced()
	local cfg = C.ExpRep
	if cfg.FadeCombat and (inCombat or InCombatLockdown()) then
		return true
	end
	if cfg.FadeTarget and (UnitExists("target") or UnitExists("focus")) then
		return true
	end
	return false
end

-- Our own fade, not Blizzard's UIFrameFadeIn/Out. Those add the frame to the
-- one shared FADEFRAMES list that also fades the chat tabs and the quest frame,
-- so an addon call there spreads taint to them. A frame of our own steps the
-- alpha instead, and only while a fade runs. It never calls Show, so a bar with
-- nothing to show stays hidden.
local fader, fadeFrom, fadeTo, fadeTime

local function FadeStep(self, elapsed)
	fadeTime = fadeTime + elapsed
	local t = fadeTime / FADE_DURATION
	if t >= 1 or not bar then
		if bar then
			bar:SetAlpha(fadeTo)
		end
		self:SetScript("OnUpdate", nil)
		return
	end
	bar:SetAlpha(fadeFrom + (fadeTo - fadeFrom) * t)
end

local function StopFade()
	if fader then
		fader:SetScript("OnUpdate", nil)
	end
end

local function FadeBarTo(alpha)
	if not (bar and bar:IsShown()) then
		return
	end
	local from = bar:GetAlpha()
	if math.abs(from - alpha) < 0.01 then
		StopFade()
		bar:SetAlpha(alpha)
		return
	end
	fader = fader or CreateFrame("Frame")
	fadeFrom, fadeTo, fadeTime = from, alpha, 0
	fader:SetScript("OnUpdate", FadeStep)
end

local function FadeBarIn()
	if hideTimer then
		hideTimer:Cancel()
	end
	hideTimer = nil
	FadeBarTo(1)
end

local function FadeBarOut()
	hideTimer = nil
	FadeBarTo((C.ExpRep.FadeOpacity or 0) / 100)
end

local function ApplyFadeState()
	if not bar then
		return
	end
	if hideTimer then
		-- The leave delay is still running and nothing calls the bar back, so let
		-- it finish. A bar update right after the pointer left faded it at once.
		if C.ExpRep.Fade and not isMouseOver and not FadeForced() then
			return
		end
		hideTimer:Cancel()
	end
	hideTimer = nil

	if not C.ExpRep.Fade then
		StopFade()
		bar:SetAlpha(1)
		return
	end

	if isMouseOver or FadeForced() then
		FadeBarIn()
	else
		FadeBarOut()
	end
end

local function RefreshFade()
	if not fadeEventFrame then
		fadeEventFrame = CreateFrame("Frame")
		fadeEventFrame:SetScript("OnEvent", function(_, event)
			if event == "PLAYER_REGEN_DISABLED" then
				inCombat = true
			elseif event == "PLAYER_REGEN_ENABLED" then
				inCombat = false
			end
			ApplyFadeState()
		end)
	end
	fadeEventFrame:UnregisterAllEvents()
	-- The events may have been off for a while, so start from the real state.
	inCombat = InCombatLockdown()

	local cfg = C.ExpRep
	if cfg.Fade then
		if cfg.FadeCombat then
			fadeEventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
			fadeEventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		end
		if cfg.FadeTarget then
			fadeEventFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
			fadeEventFrame:RegisterEvent("PLAYER_FOCUS_CHANGED")
		end
	end
	ApplyFadeState()
end

-- ---------------------------------------------------------------------------
-- Data builders
-- ---------------------------------------------------------------------------
-- XP waiting in the quest log: the reward of every quest that is ready to hand
-- in. A quest the game gives no XP figure for counts as nothing.
-- The total is kept until the quest log or the level changes (questsDirty), so
-- an XP tick or a reputation change does not walk the whole log again.
local questsDirty, questTotal, questCount = true, 0, 0

local function CompletedQuestXP()
	if not C.ExpRep.QuestXP or not _G.GetQuestLogRewardXP then
		return 0, 0
	end
	if not questsDirty then
		return questTotal, questCount
	end
	questsDirty = false
	local total, count = 0, 0
	for index = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(index)
		local questID = info and not info.isHeader and info.questID
		if questID and C_QuestLog.IsComplete(questID) then
			local ok, xp = pcall(_G.GetQuestLogRewardXP, questID)
			if ok and type(xp) == "number" and not IsSecret(xp) and xp > 0 then
				total = total + xp
				count = count + 1
			end
		end
	end
	questTotal, questCount = total, count
	return total, count
end

local function BuildExperienceState()
	if IsMaxLevel() then
		xpState.available = nil
		return false
	end

	local cur = UnitXP("player") or 0
	local maxXP = UnitXPMax("player") or 1
	local rested = GetXPExhaustion() or 0
	if maxXP <= 0 then
		maxXP = 1
	end
	local percent = (cur / maxXP) * 100

	xpState.available = true
	xpState.cur, xpState.max, xpState.percent = cur, maxXP, percent
	xpState.rested, xpState.remaining = rested, maxXP - cur
	xpState.questXP, xpState.questCount = CompletedQuestXP()
	xpState.display = format("%s - %s (%.1f%%)", K.ShortValue(cur), K.ShortValue(maxXP), percent)
	return true
end

local function BuildReputationState(data)
	data = data or (C_Reputation_GetWatchedFactionData and C_Reputation_GetWatchedFactionData())
	-- Faction 0 is the empty watch slot the game hands back, not a faction.
	if not data or not data.name or data.factionID == 0 then
		repState.available = nil
		return false
	end

	local name = data.name
	local reaction = data.reaction or 1
	local curThreshold = data.currentReactionThreshold or 0
	local nextThreshold = data.nextReactionThreshold or 1
	local standing = data.currentStanding or 0
	local factionID = data.factionID
	local label

	if factionID and C_GossipInfo_GetFriendshipReputation then
		local friend = C_GossipInfo_GetFriendshipReputation(factionID)
		if friend and friend.friendshipFactionID and friend.friendshipFactionID > 0 then
			label = friend.reaction
			curThreshold = friend.reactionThreshold or 0
			nextThreshold = friend.nextThreshold or math_huge
			standing = friend.standing or standing
		end
	end

	if not label then
		label = _G["FACTION_STANDING_LABEL" .. reaction] or _G.UNKNOWN
	end

	repState.available = true
	repState.name, repState.label = name, label
	repState.reaction = reaction

	-- When the standing or thresholds are secret, no Lua comparison or arithmetic
	-- is allowed on them, so hand the raw numbers to the bar (its C setters take
	-- them) and drop the percent from the text rather than erroring the whole
	-- update, which left the bar blank.
	repState.secret = IsSecret and (IsSecret(standing) or IsSecret(curThreshold) or IsSecret(nextThreshold)) or nil
	if repState.secret then
		repState.minValue, repState.maxValue, repState.value = curThreshold, nextThreshold, standing
		repState.cur, repState.max, repState.percent, repState.remaining, repState.capped = 0, 1, 0, 0, false
		repState.display = format("%s [%s]", name, label)
		return true
	end

	-- The top standing comes back either with no next threshold or with both
	-- thresholds equal. Both are a full bar, never a 0 of 1 span.
	local capped = nextThreshold == math_huge or curThreshold >= nextThreshold
	repState.minValue = capped and 0 or curThreshold
	repState.maxValue = capped and 1 or nextThreshold
	repState.value = capped and 1 or standing

	if capped then
		repState.cur, repState.max, repState.percent, repState.remaining, repState.capped = 0, 1, 100, 0, true
		repState.display = format("%s: [%s]", name, label)
	else
		local cur, maxP, pct, full, remaining = Progress(curThreshold, nextThreshold, standing)
		repState.cur, repState.max, repState.percent, repState.remaining, repState.capped = cur, maxP, pct, remaining, full
		repState.display = format("%s: %s - %s (%.1f%%) [%s]", name, K.ShortValue(cur), K.ShortValue(maxP), pct, label)
	end
	return true
end

local function BuildHonorState()
	if not (IsWatchingHonorAsXP and IsWatchingHonorAsXP()) then
		honorState.available = nil
		return false
	end

	local cur = UnitHonor("player") or 0
	local maxHonor = UnitHonorMax("player") or 1
	local level = UnitHonorLevel("player") or 0
	if maxHonor <= 0 then
		maxHonor = 1
	end
	local percent = (cur / maxHonor) * 100

	honorState.available = true
	honorState.cur, honorState.max, honorState.percent = cur, maxHonor, percent
	honorState.level, honorState.remaining = level, maxHonor - cur
	honorState.display = format("%s - %s (%.1f%%) [%s]", K.ShortValue(cur), K.ShortValue(maxHonor), percent, level)
	return true
end

-- ---------------------------------------------------------------------------
-- Visible bar modes
-- ---------------------------------------------------------------------------
local function ShowExperience()
	reportLabel = _G.COMBAT_XP_GAIN or "Experience"
	displayText = xpState.display or ""

	local class = C.ExpRep.ClassColor and K.ClassColor
	if class then
		bar.fill:SetStatusBarColor(class.r, class.g, class.b, 1)
	else
		bar.fill:SetStatusBarColor(XP_COLOR[1], XP_COLOR[2], XP_COLOR[3], 1)
	end
	SetBarValues(bar.fill, 0, xpState.max, xpState.cur)

	local showQuest = C.ExpRep.QuestXP and xpState.questXP and xpState.questXP > 0
	-- Rested sits past the quest XP waiting in the log, not under it, so the
	-- quest layer never covers it. Both are clamped to the end of the bar.
	local showRested = C.ExpRep.ShowRested and xpState.rested and xpState.rested > 0
	if showRested then
		local start = xpState.cur + (showQuest and xpState.questXP or 0)
		bar.rest:SetStatusBarColor(RESTED_COLOR[1], RESTED_COLOR[2], RESTED_COLOR[3], 0.6)
		SetBarValues(bar.rest, 0, xpState.max, math_min(start + xpState.rested, xpState.max))
	end

	bar.rest:SetShown(showRested)

	if showQuest then
		local c = K.Colors.highlight
		bar.quest:SetStatusBarColor(c[1], c[2], c[3], 0.55)
		SetBarValues(bar.quest, 0, xpState.max, math_min(xpState.cur + xpState.questXP, xpState.max))
	end
	bar.quest:SetShown(showQuest)
	bar.text:SetText(displayText)
	bar:Show()
end

local function ShowReputation()
	reportLabel = _G.REPUTATION or "Reputation"
	displayText = repState.display

	local r, g, b = ReactionColor(repState.reaction)
	bar.fill:SetStatusBarColor(r, g, b, 1)
	SetBarValues(bar.fill, repState.minValue, repState.maxValue, repState.value)

	bar.rest:Hide()
	bar.quest:Hide()
	bar.text:SetText(displayText)
	bar:Show()
end

local function ShowHonor()
	reportLabel = _G.HONOR or "Honor"
	displayText = honorState.display or ""

	bar.fill:SetStatusBarColor(HONOR_COLOR[1], HONOR_COLOR[2], HONOR_COLOR[3], 1)
	SetBarValues(bar.fill, 0, honorState.max, honorState.cur)

	bar.rest:Hide()
	bar.quest:Hide()
	bar.text:SetText(displayText)
	bar:Show()
end

-- ---------------------------------------------------------------------------
-- Tooltip
-- ---------------------------------------------------------------------------
-- ---------------------------------------------------------------------------
-- Leveling stats for this session
-- ---------------------------------------------------------------------------

-- Gains are added up from the XP the player has, so nothing is missed between
-- events. A level up counts what was left of the old level plus the new XP.
-- Quest XP comes from the turn-in event, kill XP is read from the combat XP
-- line the game prints, using its own text, so it works in every language.
local MIN_RATE_TIME = 300
-- A gap between gains longer than this counts as idle. Only this much of it is
-- added to the played time, so AFK or a long stop in town does not drag the
-- rate down.
local IDLE_GAP = 300
local session = {}
local countXP = K.NewXPCounter()
local killPatterns

local function ResetSession()
	local now = GetTime()
	session.lastGain, session.active = now, 0
	session.xp, session.quest = 0, 0
	session.lastKill, session.restRatio = nil, nil
end
ResetSession()

-- Seconds of play behind the session's XP, idle gaps cut down to IDLE_GAP.
local function ActiveTime()
	return session.active + math_min(GetTime() - session.lastGain, IDLE_GAP)
end

local function TrackXP()
	local gained = countXP(UnitLevel("player"), UnitXP("player"), UnitXPMax("player"))
	if gained > 0 then
		session.active = ActiveTime()
		session.lastGain = GetTime()
		session.xp = session.xp + gained
	end
end

-- The kill line puts the rested bonus or tired penalty in the third capture as
-- text such as "+150 exp". Kills To Level uses the kill's base XP, so the bonus
-- comes off (and a penalty goes back on).
local function ReadKill(text)
	for i = 1, #killPatterns do
		local entry = killPatterns[i]
		local _, xp, third, fourth = text:match(entry.pattern)
		xp = tonumber(xp)
		if xp then
			if entry.sign == 0 then
				return xp
			end
			-- Some languages put the bonus word before the amount, so take the
			-- digits from whichever capture has them, without thousands marks.
			local digits = (third and third:match("%d[%d,%.%s]*")) or (fourth and fourth:match("%d[%d,%.%s]*"))
			local amount = digits and tonumber((digits:gsub("[^%d]", "")))
			if amount and amount > 0 then
				local base = xp - entry.sign * amount
				if base > 0 then
					if entry.sign > 0 then
						session.restRatio = amount / base
					end
					return base
				end
			end
			-- A rested or tired kill whose amount could not be read would give a
			-- wrong base, so keep the last good one instead.
			return nil
		end
	end
end

local function OnTrackerEvent(_, event, ...)
	if event == "QUEST_TURNED_IN" then
		local xp = select(2, ...)
		if type(xp) == "number" and not IsSecret(xp) then
			session.quest = session.quest + xp
		end
	elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
		local text = ...
		if type(text) == "string" and not IsSecret(text) then
			session.lastKill = ReadKill(text) or session.lastKill
		end
	elseif event == "PLAYER_LEVEL_UP" then
		-- A kill from the old level is worth a different amount at the new one.
		session.lastKill = nil
	else
		TrackXP()
	end
end

local function SetupLevelingStats()
	killPatterns = {}
	-- Every kill form with the mob name first, rested (bonus, sign 1) and tired
	-- (penalty, sign -1), solo, group and raid. Each pattern is anchored at both
	-- ends, and the longer group and raid forms are tried first.
	for _, info in ipairs({
		{ "COMBATLOG_XPGAIN_EXHAUSTION1_GROUP", 1 },
		{ "COMBATLOG_XPGAIN_EXHAUSTION1_RAID", 1 },
		{ "COMBATLOG_XPGAIN_EXHAUSTION1", 1 },
		{ "COMBATLOG_XPGAIN_EXHAUSTION4_GROUP", -1 },
		{ "COMBATLOG_XPGAIN_EXHAUSTION4_RAID", -1 },
		{ "COMBATLOG_XPGAIN_EXHAUSTION4", -1 },
		{ "COMBATLOG_XPGAIN_FIRSTPERSON_GROUP", 0 },
		{ "COMBATLOG_XPGAIN_FIRSTPERSON_RAID", 0 },
		{ "COMBATLOG_XPGAIN_FIRSTPERSON", 0 },
	}) do
		local pattern = K.FormatToPattern(_G[info[1]])
		if pattern then
			killPatterns[#killPatterns + 1] = { pattern = pattern, sign = info[2] }
		end
	end
	TrackXP()
	local tracker = CreateFrame("Frame")
	tracker:RegisterEvent("PLAYER_XP_UPDATE")
	tracker:RegisterEvent("PLAYER_LEVEL_UP")
	tracker:RegisterEvent("QUEST_TURNED_IN")
	tracker:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
	tracker:SetScript("OnEvent", OnTrackerEvent)
end

-- While rested, a kill gives its base XP plus ratio times that, and the bonus is
-- taken from the rested pool. Once the pool runs dry kills give base XP only.
local function KillsToLevel(remaining, base, rested)
	local ratio = session.restRatio or 1
	if rested and rested > 0 and ratio > 0 then
		local fromRested = rested * (1 + ratio) / ratio
		if remaining <= fromRested then
			return math_ceil(remaining / (base * (1 + ratio)))
		end
		return math_ceil((remaining - rested) / base)
	end
	return math_ceil(remaining / base)
end

local function AddLevelingLines(remaining)
	local elapsed = ActiveTime()
	if elapsed < MIN_RATE_TIME or session.xp <= 0 then
		return
	end
	_G.GameTooltip:AddLine(" ")
	local perHour = session.xp / elapsed * 3600
	_G.GameTooltip:AddDoubleLine(L["XP Per Hour"], K.ShortValue(perHour), 1, 1, 1)
	if remaining and remaining > 0 then
		_G.GameTooltip:AddDoubleLine(L["Time To Level"], _G.SecondsToTime(remaining / perHour * 3600, true, false, 2), 1, 1, 1)
		if session.lastKill and session.lastKill > 0 then
			local kills = KillsToLevel(remaining, session.lastKill, xpState.rested)
			_G.GameTooltip:AddDoubleLine(L["Kills To Level"], format("%d", kills), 1, 1, 1)
		end
	end
	local fromQuests = math_min(session.quest, session.xp) / session.xp * 100
	_G.GameTooltip:AddDoubleLine(L["From Quests"], format("%.0f%%", fromQuests), 1, 1, 1)
end

local function AddExperienceTooltip()
	if not xpState.available then
		return false
	end
	_G.GameTooltip:AddDoubleLine(K.ColorText("accent", _G.COMBAT_XP_GAIN or "Experience"), format("%s %d", _G.LEVEL or "Level", UnitLevel("player")))
	_G.GameTooltip:AddLine(" ")
	_G.GameTooltip:AddDoubleLine(L["XP"], format("%s - %s (%.1f%%)", K.ShortValue(xpState.cur), K.ShortValue(xpState.max), xpState.percent or 0), 1, 1, 1)
	AddRemainingLine(xpState)
	if xpState.rested and xpState.rested > 0 then
		local pct = xpState.max and xpState.max > 0 and (xpState.rested / xpState.max * 100) or 0
		_G.GameTooltip:AddDoubleLine(L["Rested"], format("+%s (%.1f%%)", K.ShortValue(xpState.rested), pct), 1, 1, 1)
	end
	if xpState.questXP and xpState.questXP > 0 then
		_G.GameTooltip:AddDoubleLine(L["Quests Ready"], format("+%s (%d)", K.ShortValue(xpState.questXP), xpState.questCount or 0), 1, 1, 1)
	end
	if C.ExpRep.LevelingStats then
		AddLevelingLines(xpState.remaining or ((xpState.max or 0) - (xpState.cur or 0)))
	end
	return true
end

local function AddReputationTooltip(addSpacing)
	if not repState.available then
		return false
	end
	if addSpacing then
		AddTooltipDivider()
	end
	_G.GameTooltip:AddDoubleLine(K.ColorText("accent", repState.name or ""), repState.label or "", 1, 1, 1)
	_G.GameTooltip:AddLine(" ")
	if repState.capped then
		_G.GameTooltip:AddLine(repState.display, 1, 1, 1, true)
	else
		_G.GameTooltip:AddDoubleLine(_G.REPUTATION or "Reputation", format("%s - %s (%.1f%%)", K.ShortValue(repState.cur), K.ShortValue(repState.max), repState.percent or 0), 1, 1, 1)
		AddRemainingLine(repState)
	end
	return true
end

local function AddHonorTooltip(addSpacing)
	if not honorState.available then
		return false
	end
	if addSpacing then
		AddTooltipDivider()
	end
	local levelText = (_G.LEVEL or "Level") .. " " .. (honorState.level or 0)
	_G.GameTooltip:AddDoubleLine(K.ColorText("accent", _G.HONOR or "Honor"), levelText)
	_G.GameTooltip:AddLine(" ")
	_G.GameTooltip:AddDoubleLine(L["Honor XP"], format("%s - %s (%.1f%%)", K.ShortValue(honorState.cur), K.ShortValue(honorState.max), honorState.percent or 0), 1, 1, 1)
	AddRemainingLine(honorState)
	return true
end

-- Text is either always on, off, or only while the pointer is over the bar.
local function UpdateTextVisibility()
	if not bar then
		return
	end
	local cfg = C.ExpRep
	bar.text:SetShown(cfg.ShowText and (not cfg.TextOnHover or isMouseOver))
end

local function OnEnter()
	isMouseOver = true
	UpdateTextVisibility()
	if C.ExpRep.Fade then
		FadeBarIn()
	end
	if _G.GameTooltip:IsForbidden() then
		return
	end
	_G.GameTooltip:ClearLines()
	ReleaseDividers()
	_G.GameTooltip:SetOwner(bar, "ANCHOR_CURSOR")

	local any = AddExperienceTooltip()
	local addedRep = AddReputationTooltip(any)
	any = any or addedRep
	local addedHonor = AddHonorTooltip(any)
	any = any or addedHonor

	if any then
		_G.GameTooltip:AddLine(" ")
	end
	_G.GameTooltip:AddLine(INFO_COLOR .. L["Alt + Right-Click to report to party chat."] .. "|r")
	if C.ExpRep.LevelingStats and xpState.available then
		_G.GameTooltip:AddLine(INFO_COLOR .. L["Shift + Right-Click to reset leveling stats."] .. "|r")
	end
	_G.GameTooltip:Show()
end

local function OnLeave()
	isMouseOver = false
	UpdateTextVisibility()
	if C.ExpRep.Fade and not FadeForced() then
		if hideTimer then
			hideTimer:Cancel()
		end
		hideTimer = C_Timer.NewTimer(FADE_OUT_DELAY, FadeBarOut)
	end
	ReleaseDividers()
	if not _G.GameTooltip:IsForbidden() then
		_G.GameTooltip:Hide()
	end
end

local function OnMouseUp(_, button)
	if button == "RightButton" and IsShiftKeyDown() and C.ExpRep.LevelingStats then
		ResetSession()
		K.Print(L["Leveling stats reset."])
		return
	end
	if not (IsAltKeyDown() and button == "RightButton") then
		return
	end
	if displayText == "" then
		return
	end
	if (GetTime() - lastReport) < REPORT_COOLDOWN then
		return
	end
	if not IsInGroup() then
		K.Print(_G.ERR_QUEST_PUSH_NOT_IN_PARTY_S or "Not in a party.")
		return
	end
	if K.ChatLocked() then
		K.Print(L["Group chat is locked right now, so nothing was sent."])
		return
	end
	lastReport = GetTime()
	if SendChatMessage then
		-- PARTY only reaches your own subgroup in a raid and fails in an instance
		-- group, so pick the channel the group actually uses.
		SendChatMessage(reportLabel .. ": " .. displayText, K.GroupChannel())
	end
end

-- ---------------------------------------------------------------------------
-- Update / appearance
-- ---------------------------------------------------------------------------
local function UpdateBar()
	if not C.ExpRep.Enable or not bar then
		return
	end

	BuildExperienceState()
	BuildReputationState()
	BuildHonorState()

	if xpState.available then
		ShowExperience()
	elseif repState.available then
		ShowReputation()
	elseif honorState.available then
		ShowHonor()
	else
		HideVisibleBar()
	end

	if C.ExpRep.Fade and bar:IsShown() then
		ApplyFadeState()
	end
end

local ApplyAppearance

-- Bursty events (UPDATE_FACTION, quest log churn) coalesce into one end-of-frame
-- rebuild. A scale change also redoes the text size, one frame later so the
-- core module has applied the new scale first.
local appearanceQueued
local function RunQueuedUpdate()
	if appearanceQueued then
		appearanceQueued = false
		ApplyAppearance()
		-- In combat the core module holds the new scale back until combat ends,
		-- so the text was just measured at the old scale. Its deferred job was
		-- queued first, so this one runs after the scale has landed.
		if InCombatLockdown() then
			K.DeferCombat("ExpRepAppearance", ApplyAppearance)
		end
	end
	UpdateBar()
end

local function QueueBarUpdate(withAppearance)
	if withAppearance then
		appearanceQueued = true
	end
	K.Coalesce("ExpRep.Update", 0, RunQueuedUpdate)
end

function ApplyAppearance()
	if not bar then
		return
	end
	local cfg = C.ExpRep
	bar:SetSize(cfg.Width, cfg.Height)
	bar.spark:SetHeight(cfg.Height + 6)
	-- A glyph draws at about 0.7 of its size, so a size up to the bar height still
	-- sits inside the bar. The old 0.7 cap held every size at 9 on the 14px bar.
	local size = K.FitFontSize(cfg.FontSize, cfg.Height, 1)
	-- Reset the scale from the last pass, then undo the small font floor so each
	-- slider step draws at its own size even at a low UI scale.
	bar.text:SetTextScale(1)
	K.SetFont(bar.text, size, K.FontOutlineStyle())
	K.ShrinkToAskedSize(bar.text, size)
	-- Keep both edges inside the bar so a long line is cut, not spread past it.
	bar.text:ClearAllPoints()
	bar.text:SetPoint("LEFT", bar, "LEFT", 4, 0)
	bar.text:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
	UpdateTextVisibility()
	RefreshFade()
end

local EVENTS = {
	"PLAYER_ENTERING_WORLD",
	"PLAYER_LEVEL_UP",
	"UPDATE_EXHAUSTION",
	"PLAYER_XP_UPDATE",
	"ENABLE_XP_GAIN",
	"DISABLE_XP_GAIN",
	"UPDATE_FACTION",
	"QUEST_FINISHED",
	"HONOR_XP_UPDATE",
	"UI_SCALE_CHANGED",
	"DISPLAY_SIZE_CHANGED",
	"PLAYER_MAX_LEVEL_UPDATE",
	"CVAR_UPDATE",
}

-- Events after which the quest XP total is worked out again.
local QUEST_EVENTS = {
	QUEST_LOG_UPDATE = true,
	QUEST_FINISHED = true,
	PLAYER_LEVEL_UP = true,
	PLAYER_ENTERING_WORLD = true,
}

local function OnBarEvent(_, event, arg1)
	if event == "CVAR_UPDATE" then
		-- Only "show honor as experience" decides what this bar shows.
		if type(arg1) ~= "string" or arg1:lower() ~= "showhonorasexperience" then
			return
		end
	end
	if QUEST_EVENTS[event] then
		questsDirty = true
	end
	if event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
		QueueBarUpdate(true)
	else
		QueueBarUpdate()
	end
end

-- ---------------------------------------------------------------------------
-- Construction
-- ---------------------------------------------------------------------------
local function BuildBar()
	if bar then
		return bar
	end

	local f = CreateFrame("Frame", "KKUI_ExpRepBar", UIParent)
	f:SetFrameStrata("LOW")
	f:EnableMouse(true)

	local base = f:GetFrameLevel()

	local trough = f:CreateTexture(nil, "BACKGROUND")
	trough:SetAllPoints()
	trough:SetColorTexture(0, 0, 0, 0.6)
	f.trough = trough

	local rest = CreateFrame("StatusBar", nil, f)
	rest:SetAllPoints()
	rest:SetFrameLevel(base + 1)
	rest:SetStatusBarTexture(BarTexture())
	rest:SetStatusBarColor(RESTED_COLOR[1], RESTED_COLOR[2], RESTED_COLOR[3], 0.6)
	rest:Hide()
	f.rest = rest

	-- How far handing in the finished quests would take you, between the rested
	-- layer and the XP fill.
	local quest = CreateFrame("StatusBar", nil, f)
	quest:SetAllPoints()
	quest:SetFrameLevel(base + 2)
	quest:SetStatusBarTexture(BarTexture())
	quest:Hide()
	f.quest = quest

	local fill = CreateFrame("StatusBar", nil, f)
	fill:SetAllPoints()
	fill:SetFrameLevel(base + 3)
	fill:SetStatusBarTexture(BarTexture())
	f.fill = fill

	-- Our border on the top bar so it draws above both fills and the trough,
	-- keeping the configured border colour rather than black.
	K.CreateBorder(fill)

	local spark = fill:CreateTexture(nil, "OVERLAY")
	spark:SetTexture(SPARK)
	spark:SetBlendMode("ADD")
	spark:SetAlpha(0.6)
	spark:SetWidth(16)
	spark:SetPoint("CENTER", fill:GetStatusBarTexture(), "RIGHT", 0, 0)
	f.spark = spark

	local text = CreateFS(fill, C.ExpRep.FontSize)
	text:SetPoint("CENTER")
	text:SetWordWrap(false)
	text:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])
	text:SetDrawLayer("OVERLAY", 7)
	f.text = text

	f:SetScript("OnEvent", OnBarEvent)
	f:SetScript("OnEnter", OnEnter)
	f:SetScript("OnLeave", OnLeave)
	f:SetScript("OnMouseUp", OnMouseUp)

	bar = f
	return f
end

-- Replace Blizzard's status tracker. The frame is not protected, so unregistering
-- and hiding it avoids a duplicate bar without tainting secure gameplay frames.
local blizzardHidden = false
local function HideBlizzard()
	local mgr = _G.StatusTrackingBarManager
	if not mgr or blizzardHidden then
		return
	end
	blizzardHidden = true
	mgr:UnregisterAllEvents()
	mgr:Hide()
	hooksecurefunc(mgr, "Show", mgr.Hide)
end

-- ---------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------
local function RegisterBarEvents()
	if not bar or bar.kkuiEventsRegistered then
		return
	end
	for i = 1, #EVENTS do
		pcall(bar.RegisterEvent, bar, EVENTS[i])
	end
	-- A quest turning complete changes the quest XP layer. The burst of log
	-- events is folded into one rebuild like every other bar event.
	if C.ExpRep.QuestXP then
		bar:RegisterEvent("QUEST_LOG_UPDATE")
	end
	bar.kkuiEventsRegistered = true
end

function Module:Refresh()
	questsDirty = true
	ApplyAppearance()
	UpdateBar()
end

function Module:OnEnable()
	if not C.ExpRep.Enable then
		return
	end
	if self.setupDone then
		return
	end
	self.setupDone = true

	BuildBar()
	HideBlizzard()
	ApplyAppearance()
	K.CreateMover(bar, "ExpRepBar", L["Experience Bar"], { "TOP", UIParent, "TOP", 0, -4 }, C.ExpRep.Width, C.ExpRep.Height)

	RegisterBarEvents()
	UpdateBar()
	if C.ExpRep.LevelingStats then
		SetupLevelingStats()
	end
end
