--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/PowerTick.lua
	Purpose:
		Two sparks on the player's power bar.

		The five second rule. Casting a spell that costs mana stops spirit regen
		for five seconds. A gold spark sweeps the mana bar over that time with the
		seconds left beside it. Only the player's own paid casts start it, so a
		free cast, a wand or an enemy's mana burn does not. In cat and bear form it
		runs on the druid's mana strip instead.

		The regen tick. Where mana and energy come in a lump every two seconds, a
		white spark sweeps the bar and lands on the moment the next one is due.

		Forever refills both smoothly, about every tenth of a second, so it has no
		tick to mark. Nothing in the API says which kind of regen a client has, so
		it is read from UNIT_POWER_FREQUENT: a run of quick updates means smooth,
		and the tick spark is off for that power until the next reload. It only
		shows after power has gone up three times on the two second beat.
		UNIT_POWER_UPDATE is no use here. The client throttles it, and a
		throttled event looks like a tick.

		Once locked on, a gain off the beat (a potion, a proc, a totem) is
		ignored, and three in a row move the beat to the last of them. Between
		ticks the spark keeps time on its own, which carries it through the five
		second rule and a full energy bar. Both sparks hide on a full mana bar,
		where regen has nothing to do.

		Current power is secret on Forever, so no gain can be told from a spend
		by its value. An update next to one of the player's casts counts as the
		spend.

		Record what it decides with /kkdebug powertick.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local CreateFrame = CreateFrame
local C_Timer = C_Timer
local GetTime = GetTime
local UnitIsDeadOrGhost = UnitIsDeadOrGhost
local UnitPower = UnitPower
local UnitPowerPercent = UnitPowerPercent
local UnitPowerType = UnitPowerType
local ipairs = ipairs
local tremove = table.remove
local wipe = wipe
local abs = math.abs
local floor = math.floor
local format = string.format
local GetSpellPowerCost = C_Spell.GetSpellPowerCost

local IsSecret = K.IsSecret

-- The beat of the game's regen. Ticks that land this close to a multiple of it
-- count, and the spark's travel time is one beat.
local TICK_INTERVAL = 2
local TOLERANCE = 0.4
-- Past this long without a tick the beat is no longer trusted, so the next rise
-- starts a fresh anchor instead of being judged against a stale one.
local STALE_AFTER = 60
-- Smooth regen updates about every 0.1s. This many updates in a row, each this
-- close to the one before, is more than casts and procs can add up to.
local SMOOTH_GAP = 0.5
local SMOOTH_RUN = 10
-- Misses in a row before the anchor is thrown away.
local MAX_MISSES = 3

-- Until the bar has been laid out it has no height to fit the spark to.
local DEFAULT_HEIGHT = 16

-- How long spending mana stops spirit regen.
local FIVE_SECOND_RULE = 5

-- With secret power every update is a candidate tick, held this long, and dropped
-- if one of the player's casts lands within it either side. The spend and the
-- cast event can arrive in either order.
local SPEND_WINDOW = 0.25

-- Only these two have a tick worth showing.
local TICKING = { MANA = true, ENERGY = true }

local stream

local function Log(fmt, ...)
	if not stream then
		stream = K.Debug and K.Debug.Register("powertick", "What the player power sparks made of regen and casts")
	end
	if stream and stream.enabled then
		stream:Log(fmt, ...)
	end
end

-- The tick spark rides a looping animation that carries it the width of the bar
-- once per beat, so the client moves it and no Lua runs while it sweeps. The five
-- second rule spark keeps an OnUpdate, since it only runs for five seconds after a
-- spend and has a countdown to write as well.
local UpdateShown

-- True while regen of the power on the main bar is paused.
local function RuleActive(tick, now)
	return tick.ruleEnd and tick.token == "MANA" and now < tick.ruleEnd
end

-- Where the countdown goes: the main bar when that is mana, else the strip that
-- shows a druid's mana in cat and bear form. Nil when there is nothing to show.
local function ActiveRule(tick, now)
	if not tick.ruleEnd or now >= tick.ruleEnd then
		return nil
	end
	if tick.token == "MANA" then
		return tick.rule
	end
	return tick.stripRule
end

-- Alpha 0 on a full bar, 1 below it. The game runs the curve, so it works on
-- secret power. Built once.
local fullHideCurve
local function FullHideCurve()
	if fullHideCurve == nil then
		fullHideCurve = false
		if C_CurveUtil and C_CurveUtil.CreateCurve and Enum.LuaCurveType then
			local curve = C_CurveUtil.CreateCurve()
			curve:SetType(Enum.LuaCurveType.Step)
			curve:AddPoint(0, 1)
			curve:AddPoint(1, 0)
			fullHideCurve = curve
		end
	end
	return fullHideCurve or nil
end

-- Secret on Forever, so the result is handed on without being tested.
local function ManaAlpha()
	local curve = FullHideCurve()
	if curve then
		return UnitPowerPercent("player", Enum.PowerType.Mana, false, curve)
	end
	return 1
end

-- Mana only. At full energy the beat still matters, to time an opener.
local function UpdateTickAlpha(tick)
	if tick.token == "MANA" then
		tick.spark:SetAlpha(ManaAlpha())
	else
		tick.spark:SetAlpha(1)
	end
end

local function UpdateRuleAlpha(rule)
	local alpha = ManaAlpha()
	rule.spark:SetAlpha(alpha)
	rule.text:SetAlpha(alpha)
end

-- Start the sweep at the point in the beat the last tick puts it, so a restart
-- (a re-sync, the rule ending, a resize) lands where the spark should be.
local function StartSweep(tick)
	local width = tick.bar:GetWidth()
	if not tick.lastTick or width <= 0 then
		return
	end
	tick.move:SetOffset(width, 0)
	local phase = (GetTime() - tick.lastTick) % TICK_INTERVAL
	tick.sweep:Stop()
	tick.sweep:Play(false, phase)
end

local function OnUpdate(driver)
	local tick = driver.tick
	local now = GetTime()
	local rule = ActiveRule(tick, now)
	if rule then
		local left = tick.ruleEnd - now
		rule.spark:SetPoint("CENTER", rule.bar, "LEFT", (1 - left / FIVE_SECOND_RULE) * rule.bar:GetWidth(), 0)
		-- The text shows tenths, so it only needs writing when they change,
		-- not on every frame.
		local tenths = floor(left * 10)
		if tenths ~= tick.ruleTenths then
			tick.ruleTenths = tenths
			rule.text:SetText(format("%.1f", tenths / 10))
			UpdateRuleAlpha(rule)
		end
		return
	end
	-- Over, so the tick spark takes the bar back.
	tick.ruleEnd = nil
	UpdateShown(tick)
end

function UpdateShown(tick)
	local alive = not UnitIsDeadOrGhost("player")
	local rule = alive and ActiveRule(tick, GetTime()) or nil
	local show = tick.showTick and tick.enabled and not tick.smooth[tick.token] and tick.lastTick and alive and not (rule and rule == tick.rule)
	show = show and true or false
	tick.spark:SetShown(show)
	if show then
		-- Every call here follows a change worth re-syncing to, an accepted tick
		-- above all, so the sweep is restarted rather than left running.
		UpdateTickAlpha(tick)
		StartSweep(tick)
	else
		tick.sweep:Stop()
	end
	for _, each in ipairs(tick.rules) do
		each.spark:SetShown(each == rule)
		each.text:SetShown(each == rule)
	end
	if rule then
		-- The text may be moving to the other bar, so it is written afresh.
		tick.ruleTenths = nil
		UpdateRuleAlpha(rule)
	end
	tick.driver:SetScript("OnUpdate", rule and OnUpdate or nil)
end

-- True when casting the spell costs mana right now. Costs tied to a form or aura the
-- player does not have right now are skipped.
local function CostsMana(spellID)
	local costs = spellID and GetSpellPowerCost and GetSpellPowerCost(spellID)
	if not costs then
		return false
	end
	local mana = Enum.PowerType.Mana
	for _, info in ipairs(costs) do
		if info.type == mana and not IsSecret(info.cost) and (info.cost > 0 or (info.costPerSec or 0) > 0) then
			if not info.requiredAuraID or info.requiredAuraID == 0 or info.hasRequiredAura then
				return true
			end
		end
	end
	return false
end

-- A free cast (Clearcasting) can only be told while the buff is up, and it may be
-- gone by the time the cast succeeds. So the cost is read as the cast is sent and
-- again as it starts, and a cast that was free at either point was free.
local MAX_PENDING_CASTS = 10
local function NoteCost(tick, castGUID, spellID)
	if IsSecret(castGUID) or IsSecret(spellID) or not castGUID then
		return
	end
	local paid = tick.paid
	if paid[castGUID] == nil then
		-- Casts that failed never clear their entry.
		if tick.paidCount >= MAX_PENDING_CASTS then
			wipe(paid)
			tick.paidCount = 0
		end
		tick.paidCount = tick.paidCount + 1
		paid[castGUID] = CostsMana(spellID)
	else
		paid[castGUID] = paid[castGUID] and CostsMana(spellID)
	end
end

local function WasPaid(tick, castGUID, spellID)
	if IsSecret(castGUID) or IsSecret(spellID) then
		return false
	end
	local paid = castGUID and tick.paid[castGUID]
	if paid == nil then
		return CostsMana(spellID)
	end
	tick.paid[castGUID] = nil
	tick.paidCount = tick.paidCount - 1
	return paid
end

-- Power updates come ten times a second on Forever, so they are only heard while
-- there may still be a beat to find in them.
local function UpdateListening(tick)
	if tick.showTick and tick.enabled and not tick.smooth[tick.token] then
		tick.driver:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
	else
		tick.driver:UnregisterEvent("UNIT_POWER_FREQUENT")
	end
end

-- Reads the current power type. The beat survives a change, since a druid's forms
-- share one regen timer, and the miss rule puts it right if not.
local function RefreshPowerType(tick)
	local powerType, token = UnitPowerType("player")
	tick.powerType = powerType
	tick.token = token
	tick.enabled = TICKING[token] or false
	tick.fastRun = 0
	tick.misses = 0
	tick.lastUpdate = nil
	tick.pendingAt = nil
	wipe(tick.rises)

	local value = tick.enabled and UnitPower("player", powerType)
	tick.lastValue = (not IsSecret(value) and value) and value or nil
	UpdateListening(tick)
	UpdateShown(tick)
end

-- True once this power is known to refill smoothly. Every update counts, spends
-- too, since no one casts ten times in a row this fast.
local function CheckSmooth(tick, now)
	local gap = tick.lastUpdate and now - tick.lastUpdate
	tick.lastUpdate = now
	if not gap or gap == 0 then
		return false
	end
	tick.fastRun = gap < SMOOTH_GAP and tick.fastRun + 1 or 0
	if tick.fastRun < SMOOTH_RUN then
		return false
	end
	Log("%s refills smoothly (%d updates under %.1fs apart), no tick to show", tick.token, tick.fastRun, SMOOTH_GAP)
	tick.smooth[tick.token] = true
	tick.lastTick = nil
	tick.pendingAt = nil
	wipe(tick.rises)
	UpdateListening(tick)
	UpdateShown(tick)
	return true
end

-- Looks for a beat: a rise now, one a beat ago and one two beats ago. Gains that
-- fall in between do not get in the way.
local function FindBeat(tick, now)
	local rises = tick.rises
	local one, two
	for i = #rises, 1, -1 do
		local age = now - rises[i]
		if age > 2 * TICK_INTERVAL + TOLERANCE then
			tremove(rises, i)
		elseif abs(age - TICK_INTERVAL) <= TOLERANCE then
			one = true
		elseif abs(age - 2 * TICK_INTERVAL) <= TOLERANCE then
			two = true
		end
	end
	rises[#rises + 1] = now
	return one and two
end

local function OnRise(tick, now)
	-- Spirit regen is paused, so what comes in now is gear, a blessing or a totem,
	-- some of them on a beat of their own.
	local paused = RuleActive(tick, now)
	local last = tick.lastTick
	if not last then
		if paused or not FindBeat(tick, now) then
			return
		end
		Log("%s rose three times on the beat, spark on", tick.token)
	else
		local elapsed = now - last
		if elapsed < STALE_AFTER then
			local beats = floor(elapsed / TICK_INTERVAL + 0.5)
			local off = abs(elapsed - beats * TICK_INTERVAL)
			if beats < 1 or off > TOLERANCE then
				if paused then
					return
				end
				tick.misses = tick.misses + 1
				if tick.misses < MAX_MISSES then
					Log("ignored rise, %.2fs after the last tick, %.2fs off the beat (miss %d)", elapsed, off, tick.misses)
					return
				end
				Log("ignored rise %d times running, re-anchoring on this one", tick.misses)
			else
				Log("tick, %.2fs after the last (%d beat%s, %.2fs off)", elapsed, beats, beats == 1 and "" or "s", off)
			end
		else
			Log("first rise after %.0fs, anchoring", elapsed)
		end
	end

	tick.misses = 0
	tick.lastTick = now
	UpdateShown(tick)
end

-- Settles a held power update once the spend window has passed. Anything the
-- player cast or channelled near it was the cost going out, not a tick.
local function SettlePending(tick)
	local at = tick.pendingAt
	tick.pendingAt = nil
	if not at or tick.channeling then
		return
	end
	local spent = tick.lastCast
	if spent and abs(spent - at) <= SPEND_WINDOW then
		Log("power update at %.2f was a spend, skipped", at)
		return
	end
	OnRise(tick, at)
end

local function OnEvent(driver, event, unit, token, spellID, sentSpellID)
	local tick = driver.tick

	if event == "UNIT_SPELLCAST_SENT" then
		-- The payload is unit, target name, cast GUID, spell.
		NoteCost(tick, spellID, sentSpellID)
	elseif event == "UNIT_SPELLCAST_START" then
		NoteCost(tick, token, spellID)
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_CHANNEL_START" then
		-- token is the cast GUID here.
		tick.lastCast = GetTime()
		if event == "UNIT_SPELLCAST_CHANNEL_START" then
			tick.channeling = true
		end
		-- A channel fires both events. Only the success carries a cast GUID to
		-- match with the cost noted earlier.
		if event == "UNIT_SPELLCAST_SUCCEEDED" and WasPaid(tick, token, spellID) then
			tick.ruleEnd = GetTime() + FIVE_SECOND_RULE
			Log("mana spent, five second rule until %.1f", tick.ruleEnd)
			UpdateShown(tick)
		end
	elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
		tick.channeling = false
		tick.lastCast = GetTime()
	elseif event == "UNIT_POWER_FREQUENT" then
		if not tick.enabled or token ~= tick.token then
			return
		end
		if CheckSmooth(tick, GetTime()) then
			return
		end
		if tick.spark:IsShown() then
			UpdateTickAlpha(tick)
		end
		local value = UnitPower("player", tick.powerType)
		if IsSecret(value) then
			-- Nothing to compare, so hold it and let the spend window decide.
			tick.lastValue = nil
			if not tick.channeling and not tick.pendingAt then
				tick.pendingAt = GetTime()
				C_Timer.After(SPEND_WINDOW, tick.settle)
			end
			return
		end
		local last = tick.lastValue
		tick.lastValue = value
		if last and value > last then
			OnRise(tick, GetTime())
		end
	elseif event == "UNIT_DISPLAYPOWER" then
		RefreshPowerType(tick)
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- A new zone or a reload restarts the game's regen timer, so the old beat is
		-- no use. The spark waits until it has seen the new one.
		tick.lastTick = nil
		tick.ruleEnd = nil
		tick.channeling = false
		RefreshPowerType(tick)
	else
		-- Death, release and resurrection.
		UpdateShown(tick)
	end
end

-- The gold spark and its seconds on one bar. They belong to the bar, so they hide
-- with it.
local function CreateRule(tick, bar, inside)
	local gold = K.Colors.gold or K.Colors.accent
	local spark = bar:CreateTexture(nil, "OVERLAY", nil, 7)
	K.SetSpark(spark, bar:GetHeight() > 0 and bar:GetHeight() or DEFAULT_HEIGHT, inside)
	spark:SetPoint("CENTER", bar, "LEFT", 0, 0)
	spark:Hide()
	bar:HookScript("OnSizeChanged", function(_, _, height)
		if height and height > 0 then
			K.SetSpark(spark, height, inside)
		end
	end)

	local text = bar:CreateFontString(nil, "OVERLAY")
	K.SetFont(text, 10, K.FontOutlineStyle())
	text:SetTextColor(gold[1], gold[2], gold[3])
	text:Hide()

	local rule = { bar = bar, spark = spark, text = text }
	tick.rules[#tick.rules + 1] = rule
	return rule
end

-- Player only. Hangs the spark on the power bar, so it is gone with the bar when
-- the power bar is switched off. Build.AdditionalPower has to run first, so the
-- druid's mana strip is there to take the countdown.
function Build.PowerTick(self)
	local bar = self.Power
	local db = C.Unitframe.Player
	-- Warriors and rogues never spend mana, so the rule cannot start for them.
	local showRule = db.FiveSecondRule ~= false and K.Class ~= "WARRIOR" and K.Class ~= "ROGUE"
	if not bar or not (db.PowerTick or showRule) then
		return
	end

	local spark = bar:CreateTexture(nil, "OVERLAY", nil, 7)
	K.SetSpark(spark, bar:GetHeight() > 0 and bar:GetHeight() or DEFAULT_HEIGHT, true)
	-- White, so it is not taken for the gold countdown.
	K.TintSpark(spark, 1, 1, 1, 0.8)
	-- One anchor only, at the start of the bar. The sweep below moves the spark
	-- from there, and the height follows the bar instead of coming from extra
	-- anchors, which would fight the animation.
	spark:SetPoint("CENTER", bar, "LEFT", 0, 0)
	spark:Hide()

	-- One beat across the full bar, repeating. The offset is the bar's width,
	-- set when the sweep starts.
	local sweep = spark:CreateAnimationGroup()
	sweep:SetLooping("REPEAT")
	local move = sweep:CreateAnimation("Translation")
	move:SetDuration(TICK_INTERVAL)
	move:SetSmoothing("NONE")

	local driver = CreateFrame("Frame", nil, bar)
	local tick = { bar = bar, spark = spark, driver = driver, sweep = sweep, move = move, showTick = db.PowerTick and true or false, rules = {}, smooth = {}, rises = {}, paid = {}, paidCount = 0 }
	driver.tick = tick

	bar:HookScript("OnSizeChanged", function(_, _, height)
		if height and height > 0 then
			K.SetSpark(spark, height, true)
		end
		-- A new width needs a new offset, so a running sweep starts again at
		-- the same point in the beat.
		if spark:IsShown() then
			StartSweep(tick)
		end
	end)
	-- Made once, so a held power update does not build a closure each time.
	tick.settle = function()
		SettlePending(tick)
	end

	if showRule then
		-- The power value sits in the middle, so the seconds go on the left edge.
		tick.rule = CreateRule(tick, bar, true)
		tick.rule.text:SetPoint("LEFT", bar, "LEFT", 3, 0)

		-- The strip is too thin for the seconds, so they sit on top of it, at the
		-- right end because the combat icon is on the left. The spark stands out of
		-- the strip a little to be seen.
		local strip = self.AdditionalPower
		if strip then
			tick.stripRule = CreateRule(tick, strip, false)
			tick.stripRule.text:SetPoint("BOTTOMRIGHT", strip, "TOPRIGHT", -3, 1)
		end
	end
	-- Casts feed the five second rule and, with secret mana, tell a spend from a
	-- tick, so they are watched either way.
	driver:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
	driver:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
	driver:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	driver:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
	driver:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
	driver:SetScript("OnEvent", OnEvent)
	driver:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
	driver:RegisterEvent("PLAYER_ENTERING_WORLD")
	driver:RegisterEvent("PLAYER_DEAD")
	driver:RegisterEvent("PLAYER_ALIVE")
	driver:RegisterEvent("PLAYER_UNGHOST")

	RefreshPowerType(tick)
	bar.PowerTick = tick
end
