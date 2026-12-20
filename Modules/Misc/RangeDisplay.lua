--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/RangeDisplay.lua
	Purpose:
		A movable bar that shows how far the target is, as the band of yards
		LibRangeKit works out, and tints by whether your abilities reach:
		  green   your main attack reaches
		  yellow  something of yours reaches, or you are too close for your
		          main ranged attack
		  red     nothing of yours reaches
		  grey    the game gave no answer that settles it
		The main attack is melee or ranged by class (druids by form), or set by
		hand in the options.

		It only runs while it has a target to show: the bar is hidden, and with
		it its update, the rest of the time. Text and colour are only set when
		they change.

		/kk rangecal measures the interact distances, against a party member
		or solo by walking straight back from a target that stands still, and
		saves what it finds in KkthnxUIDB.rangeCalibration.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("RangeDisplay")

local RangeKit = LibStub("LibRangeKit-1.0")

local ipairs = ipairs
local math_floor = math.floor
local math_sqrt = math.sqrt
local string_format = string.format
local date = date

local CheckInteractDistance = CheckInteractDistance
local CreateFrame = CreateFrame
local GetShapeshiftFormID = GetShapeshiftFormID
local InCombatLockdown = InCombatLockdown
local UIParent = UIParent
local UnitCanAssist = UnitCanAssist
local UnitCanAttack = UnitCanAttack
local UnitDistanceSquared = UnitDistanceSquared
local UnitExists = UnitExists
local UnitInParty = UnitInParty
local UnitInRaid = UnitInRaid
local UnitIsUnit = UnitIsUnit
local UnitPosition = UnitPosition
local IsSpellInRange = C_Spell.IsSpellInRange
local GetSpellName = C_Spell.GetSpellName

local IsSecret = K.IsSecret

local POLL = 0.1
local AUTO_SHOT = 75

-- Melee by class when the option is on Auto. Druids follow their form.
local MELEE_CLASS = { WARRIOR = true, ROGUE = true, PALADIN = true }
local DRUID_MELEE_FORM = { [1] = true, [5] = true, [8] = true } -- cat, bear, dire bear

local STATE_COLOR = {
	main = "positive",
	near = "warning",
	out = "negative",
	unknown = "disabled",
	neutral = "muted",
}

local holder, status, text
local inCombat = false
local lastText, lastState

local Readable = K.IsReadable

-- UnitIsUnit answers secret while unit comparison is restricted, and a secret
-- cannot be tested. Unknown is taken as someone else, the range then decides.
local function TargetIsSelf()
	local isSelf = UnitIsUnit("target", "player")
	return Readable(isSelf) and isSelf
end

local function Round(yards)
	return math_floor(yards + 0.5)
end

-- ---------------------------------------------------------------------------
-- Reading
-- ---------------------------------------------------------------------------

local function MainIsMelee()
	local mode = C.Unitframe.RangeDisplay.Mode
	if mode == "melee" then
		return true
	elseif mode == "ranged" then
		return false
	elseif K.Class == "DRUID" then
		return DRUID_MELEE_FORM[GetShapeshiftFormID() or 0] or false
	end
	return MELEE_CLASS[K.Class] or false
end

-- Auto Shot for a hunter, otherwise the longest plain harmful spell.
local function MainRanged(list)
	for i = 1, #list do
		if list[i].id == AUTO_SHOT then
			return list[i]
		end
	end
	-- A hunter is judged by Auto Shot alone. Without it the longest plain spell
	-- would be Hunter's Mark at 100 yards, which called almost any distance in
	-- range, so there is no main attack instead.
	if K.Class == "HUNTER" then
		return nil
	end
	for i = 1, #list do
		local probe = list[i]
		if not probe.melee and probe.min == 0 then
			return probe
		end
	end
end

-- How the band relates to your abilities. lo and hi are the band, hi nil
-- past the longest probe. kind is "harm" for an enemy, "help" for a friend.
local function State(lo, hi, inMelee, kind)
	local list = RangeKit.GetProbes(kind)
	local longest = list[1]
	if not longest then
		return "neutral"
	end
	if lo >= longest.max then
		return "out"
	end

	local main
	if kind == "harm" and not MainIsMelee() then
		main = MainRanged(list)
	end
	if main then
		-- The game's own answer for the main attack wins. The band only says the
		-- unit is somewhere between two ranges, so near the edge of the main
		-- attack's reach it guessed green while the attack itself, and the faded
		-- target frame that asks it, said out of range. The band is the fallback
		-- for when the spell gives no answer.
		local live = RangeKit.Answer(main.id)
		if live == true then
			return "main"
		elseif live == nil and hi and lo >= main.min and hi <= main.max then
			return "main"
		end
	elseif kind == "help" then
		-- A friend has no "main attack". Your longest helpful spell stands in.
		if hi and hi <= longest.max then
			return "main"
		end
	elseif inMelee then
		return "main"
	end

	if hi and hi <= longest.max then
		return "near"
	end
	return "unknown"
end

local function Update()
	local lo, hi, inMelee = RangeKit.GetRange("target")
	local label, state
	if lo == nil then
		label, state = "?", "unknown"
	else
		if inMelee then
			label = L["Melee"]
		elseif hi then
			label = string_format("%d - %d %s", Round(lo), Round(hi), L["yd"])
		else
			label = string_format("%d+ %s", Round(lo), L["yd"])
		end

		local canAttack = UnitCanAttack("player", "target")
		if Readable(canAttack) and canAttack then
			state = State(lo, hi, inMelee, "harm")
		else
			local canAssist = UnitCanAssist("player", "target")
			if Readable(canAssist) and canAssist then
				state = State(lo, hi, inMelee, "help")
			else
				state = "neutral"
			end
		end
	end

	if label ~= lastText then
		lastText = label
		text:SetText(label)
	end
	if state ~= lastState then
		lastState = state
		local color = K.Colors[STATE_COLOR[state]]
		status:SetStatusBarColor(color[1], color[2], color[3])
	end
end

-- ---------------------------------------------------------------------------
-- /kk rangeinfo
-- ---------------------------------------------------------------------------

-- Prints what the bar is working from for the current target: every probe with
-- its range and its answer, the interact checks, the band and the state it
-- picked, and Auto Shot asked directly. For telling a wrong band from a wrong
-- colour without guessing.
local function Answer(value)
	if value == nil then
		return L["no answer"]
	elseif IsSecret(value) then
		return L["secret"]
	end
	return value and L["in"] or L["out"]
end

local function SpellLabel(id)
	local name = GetSpellName(id)
	return string_format("%s (%d)", (not IsSecret(name) and name) and name or "?", id)
end

-- An item probe, marked so it is not read as a spell with the same number.
local function ItemLabel(id)
	local name = C_Item.GetItemNameByID(id)
	return string_format("%s (%s %d)", name or "?", L["item"], id)
end

function Module:PrintRangeInfo()
	if not UnitExists("target") or TargetIsSelf() then
		K.Print(L["Target something first, then type /kk rangeinfo."])
		return
	end

	local lo, hi, inMelee, deadZone = RangeKit.GetRange("target")
	local canAttack = UnitCanAttack("player", "target")
	local kind = (Readable(canAttack) and canAttack) and "harm" or "help"
	local list = RangeKit.GetProbes(kind)

	K.Print(string_format(L["Band %s to %s yd, melee %s, dead zone %s, %s target"], tostring(lo), tostring(hi), tostring(inMelee), tostring(deadZone), kind))
	if lo then
		K.Print(string_format(L["Bar state: %s"], State(lo, hi, inMelee, kind)))
	end

	local main
	if kind == "harm" and not MainIsMelee() then
		main = MainRanged(list)
	end
	if main then
		K.Print(string_format(L["Main attack: %s, %s to %s yd"], SpellLabel(main.id), main.min, main.max))
	else
		K.Print(L["Main attack: none, melee or a friendly target"])
	end

	K.Print(string_format(L["%d probes, longest first:"], #list))
	for _, probe in ipairs(list) do
		local label = probe.item and ItemLabel(probe.id) or SpellLabel(probe.id)
		K.Print(string_format("  %s  %s to %s yd  %s", label, probe.min, probe.max, Answer(RangeKit.Answer(probe.key))))
	end

	for index, yards in pairs(RangeKit.GetInteract()) do
		local allowed = kind == "harm" or not InCombatLockdown()
		K.Print(string_format(L["  Interact %d (%s yd): %s"], index, yards, allowed and Answer(CheckInteractDistance("target", index)) or L["not allowed in combat"]))
	end

	-- Auto Shot asked straight, outside the library, the same way the target
	-- frame's fade asks it. If it is missing from the probes above, the flag
	-- below says why.
	if K.Class == "HUNTER" then
		local info = C_Spell.GetSpellInfo(AUTO_SHOT)
		local autoAttack = C_Spell.IsAutoAttackSpell and C_Spell.IsAutoAttackSpell(AUTO_SHOT)
		K.Print(string_format(L["Auto Shot asked directly: %s, range %s to %s yd, counted as auto attack %s"],
			Answer(IsSpellInRange(AUTO_SHOT, "target")),
			info and tostring(info.minRange) or "?",
			info and tostring(info.maxRange) or "?",
			tostring(autoAttack)))
	end
end

-- ---------------------------------------------------------------------------
-- Visibility
-- ---------------------------------------------------------------------------

local function ShouldShow()
	local db = C.Unitframe.RangeDisplay
	if not UnitExists("target") or TargetIsSelf() then
		return false
	end
	if db.CombatOnly and not inCombat then
		return false
	end
	if not db.Friendly then
		local canAttack = UnitCanAttack("player", "target")
		if not (Readable(canAttack) and canAttack) then
			return false
		end
	end
	return true
end

function Module:Refresh()
	if not holder then
		return
	end
	local show = ShouldShow()
	holder:SetShown(show)
	if show then
		-- A new target is read at once, not on the next poll.
		Update()
	end
end

function Module:PLAYER_TARGET_CHANGED()
	self:Refresh()
end

function Module:PLAYER_REGEN_DISABLED()
	inCombat = true
	self:Refresh()
end

function Module:PLAYER_REGEN_ENABLED()
	inCombat = false
	self:Refresh()
end

-- A target can turn hostile or friendly while selected (duels, mind control).
function Module:UNIT_FACTION()
	self:Refresh()
end

-- ---------------------------------------------------------------------------
-- Calibration
-- ---------------------------------------------------------------------------

-- /kk rangecal measures where each interact check really flips, in the same
-- yards spell ranges use, so LibRangeKit can carry measured numbers. Run it
-- again to stop, print and save the results (KkthnxUIDB.rangeCalibration).
--
-- Party mode, with a group member targeted: the game gives the exact distance
-- to a group member, so every check's cutoff is read straight off it. A
-- spell's cutoff minus its listed range is the reach the game adds, and taking
-- that off an interact cutoff gives the interact range in spell yards.
--
-- Solo mode, any other target that stands still: you walk straight back from
-- it, and the game gives your own position. Each check flips from yes to no at
-- one spot on that line. Two spells with different listed ranges pin the
-- line's scale and direction, and every other flip is read off it. The spells
-- in between double as a check: when they do not land where their listed range
-- says, the walk was not straight or the target moved, and the run is marked
-- as not to be trusted.

-- Off by more than this and a solo run is not trusted.
local SOLO_TOLERANCE = 0.5

local INTERACT_LABEL = { [1] = "Inspect", [2] = "Trade", [3] = "Duel", [4] = "Follow" }

local cal

local function RowAnswer(row)
	if row.interact then
		return CheckInteractDistance("target", row.interact)
	end
	return IsSpellInRange(row.spell, "target")
end

local function PartyTick()
	local distSq, checked = UnitDistanceSquared("target")
	if not (Readable(distSq) and Readable(checked) and checked) then
		return
	end
	local distance = math_sqrt(distSq)
	cal.samples = cal.samples + 1
	for _, row in ipairs(cal.rows) do
		local result = RowAnswer(row)
		if Readable(result) then
			if result then
				if not row.inMax or distance > row.inMax then
					row.inMax = distance
				end
			elseif not row.outMin or distance < row.outMin then
				row.outMin = distance
			end
		end
	end
end

-- A flip is placed halfway between where the row last answered and where it
-- answers the other way now. Flips are averaged, so walking the same line
-- more than once only sharpens them.
local function SoloTick()
	local x, y = UnitPosition("player")
	if not (Readable(x) and Readable(y)) then
		return
	end
	cal.samples = cal.samples + 1
	for _, row in ipairs(cal.rows) do
		local result = RowAnswer(row)
		if Readable(result) then
			result = result and true or false
			if row.last ~= nil and result ~= row.last then
				row.sumX = row.sumX + (x + row.lastX) / 2
				row.sumY = row.sumY + (y + row.lastY) / 2
				row.flips = row.flips + 1
			end
			row.last, row.lastX, row.lastY = result, x, y
		end
	end
end

-- Reads solo flips off the line. rows: { listed, ref, flips, sumX, sumY }.
-- ref marks a spell with a plain listed range that can anchor the line. Sets
-- row.value (spell yards) on every row with flips and returns the worst miss
-- and the number of different anchor ranges that flipped, or nil when fewer
-- than two did. Two ranges fix the scale, so only a third can check it.
-- Kept free of game calls so it can be tested on its own.
function Module.SolveLine(rows)
	local near, far
	local ranges, distinct = {}, 0
	for _, row in ipairs(rows) do
		if row.ref and row.flips > 0 then
			if not ranges[row.listed] then
				ranges[row.listed] = true
				distinct = distinct + 1
			end
			if not near or row.listed < near.listed then
				near = row
			end
			if not far or row.listed > far.listed then
				far = row
			end
		end
	end
	if not near or near.listed == far.listed then
		return nil
	end

	local nx, ny = near.sumX / near.flips, near.sumY / near.flips
	local fx, fy = far.sumX / far.flips, far.sumY / far.flips
	local length = math_sqrt((fx - nx) ^ 2 + (fy - ny) ^ 2)
	if length == 0 then
		return nil
	end
	local ux, uy = (fx - nx) / length, (fy - ny) / length

	local worst = 0
	for _, row in ipairs(rows) do
		if row.flips > 0 then
			local px, py = row.sumX / row.flips - nx, row.sumY / row.flips - ny
			row.value = near.listed + px * ux + py * uy
			-- Off the line sideways counts as a miss too.
			local side = px * uy - py * ux
			if side < 0 then
				side = -side
			end
			local miss = side
			if row.ref then
				local along = row.value - row.listed
				if along < 0 then
					along = -along
				end
				if along > miss then
					miss = along
				end
			end
			if miss > worst then
				worst = miss
			end
		end
	end
	return worst, distinct
end

local function StopCalibration(reason)
	if not cal then
		return
	end
	cal.frame:SetScript("OnUpdate", nil)
	local done = cal
	cal = nil

	if reason then
		K.Print(reason)
	end
	K.Print(string_format(L["Range calibration: %d samples."], done.samples))

	local saved = { mode = done.mode, race = K.Race, class = K.Class, date = date("%Y-%m-%d %H:%M"), samples = done.samples, rows = {} }

	if done.mode == "party" then
		-- Reach the game adds to a spell's listed range, averaged over the
		-- spells that gave a clean cutoff.
		local reachSum, reachCount = 0, 0
		for _, row in ipairs(done.rows) do
			if row.ref and row.inMax and row.outMin and row.inMax <= row.outMin then
				reachSum = reachSum + (row.inMax + row.outMin) / 2 - row.listed
				reachCount = reachCount + 1
			end
		end
		local reach = reachCount > 0 and reachSum / reachCount or nil
		saved.reach = reach
		for _, row in ipairs(done.rows) do
			if row.inMax and row.outMin and row.inMax <= row.outMin then
				local cutoff = (row.inMax + row.outMin) / 2
				row.value = reach and cutoff - reach or nil
				K.Print(string_format("%s: %.2f %s", row.label, cutoff, reach and string_format("(%s %.2f %s)", L["as spell range"], row.value, L["yd"]) or ""))
			elseif row.inMax or row.outMin then
				K.Print(string_format("%s: %s", row.label, L["did not flip, walk further"]))
			end
		end
		if not reach then
			K.Print(L["No spell gave a clean cutoff, so interact ranges cannot be put in spell yards."])
		end
	else
		local worst, distinct = Module.SolveLine(done.rows)
		saved.worst, saved.anchors = worst, distinct
		if not worst then
			K.Print(L["Need flips from two spells with different ranges. Walk straight back from the target until you are past your longest spell."])
		else
			for _, row in ipairs(done.rows) do
				if row.value then
					K.Print(string_format("%s: %.2f %s", row.label, row.value, L["yd"]))
				elseif row.flips then
					K.Print(string_format("%s: %s", row.label, L["did not flip, walk further"]))
				end
			end
			if worst > SOLO_TOLERANCE then
				K.Print(string_format(L["Not trusted, off by %.2f yd. Walk straight back without turning, from a target that stands still, and try again."], worst))
			elseif distinct < 3 then
				K.Print(string_format(L["Line check passed, worst miss %.2f yd. Only two spell ranges flipped, so the scale was not cross-checked."], worst))
			else
				K.Print(string_format(L["Line check passed, worst miss %.2f yd, checked against %d spell ranges."], worst, distinct))
			end
		end
	end

	for _, row in ipairs(done.rows) do
		saved.rows[#saved.rows + 1] = { label = row.label, interact = row.interact, spell = row.spell, listed = row.listed, value = row.value, inMax = row.inMax, outMin = row.outMin, flips = row.flips }
	end
	K.DB.rangeCalibration = saved
end

local function BuildRows(kind, solo)
	local rows = {}
	for index = 1, 4 do
		rows[#rows + 1] = { label = INTERACT_LABEL[index], interact = index }
	end
	if kind then
		for _, probe in ipairs(RangeKit.GetProbes(kind)) do
			-- Calibration asks each row as a spell, so the item probes stay out.
			if not probe.item then
				rows[#rows + 1] = {
					label = (GetSpellName(probe.id) or probe.id) .. " (" .. (probe.melee and L["Melee"] or probe.max) .. ")",
					spell = probe.id,
					listed = probe.max,
					-- Melee and minimum range spells do not flip at their listed range.
					ref = not probe.melee and probe.min == 0,
				}
			end
		end
	end
	if solo then
		for _, row in ipairs(rows) do
			row.flips, row.sumX, row.sumY = 0, 0, 0
		end
	end
	return rows
end

function Module:ToggleCalibration()
	if cal then
		StopCalibration()
		return
	end
	if InCombatLockdown() then
		K.Print(L["Range calibration cannot run in combat."])
		return
	end
	if not UnitExists("target") or TargetIsSelf() then
		K.Print(L["Target something that stands still first, a friendly guard works best, then type /kk rangecal."])
		return
	end

	local canAttack = UnitCanAttack("player", "target")
	local canAssist = UnitCanAssist("player", "target")
	local kind
	if Readable(canAttack) and canAttack then
		kind = "harm"
	elseif Readable(canAssist) and canAssist then
		kind = "help"
	end

	local mode
	-- Being in the raid can be secret, being in the party cannot.
	local raidIndex = UnitInRaid("target")
	if UnitInParty("target") or (Readable(raidIndex) and raidIndex) then
		local _, checked = UnitDistanceSquared("target")
		if Readable(checked) and checked then
			mode = "party"
		end
	end
	if not mode then
		local x = UnitPosition("player")
		if not Readable(x) then
			K.Print(L["The game hides your position here. Try outdoors, outside an instance."])
			return
		end
		mode = "solo"
	end

	local frame = Module.calFrame or CreateFrame("Frame")
	Module.calFrame = frame
	cal = { mode = mode, rows = BuildRows(kind, mode == "solo"), samples = 0, frame = frame }
	-- About 20 samples a second is plenty, and keeps a high frame rate from
	-- asking every probe every frame.
	local tick, elapsed = mode == "party" and PartyTick or SoloTick, 0
	frame:SetScript("OnUpdate", function(self, delta)
		elapsed = elapsed + delta
		if elapsed >= 0.05 then
			tick(self, elapsed)
			elapsed = 0
		end
	end)
	if mode == "party" then
		K.Print(L["Range calibration on. Walk slowly away from your target and back a few times, then type /kk rangecal again."])
	else
		K.Print(L["Range calibration on. Stand on your target, then hold S to walk straight back until you are past your longest spell. Type /kk rangecal again when done."])
	end
end

-- Combat or a new target ends a run, so its numbers stay clean.
local function CalibrationGuard()
	if cal then
		StopCalibration(L["Range calibration stopped early."])
	end
end

-- ---------------------------------------------------------------------------
-- Building and settings
-- ---------------------------------------------------------------------------

function Module:ApplySettings()
	if not holder then
		return
	end
	local db = C.Unitframe.RangeDisplay
	holder:SetSize(db.Width, db.Height)
	local mover = holder.KKUI_Mover
	if mover then
		mover:SetSize(db.Width, db.Height)
	end
	status:SetStatusBarTexture(K.GetTexture(C.Unitframe.Texture))
	K.SetFont(text, db.FontSize, K.FontOutlineStyle())
	-- Colour is re-applied on the next update.
	lastState = nil
	self:Refresh()
end

function Module:OnEnable()
	local db = C.Unitframe.RangeDisplay
	if not (db and db.Enable) then
		return
	end

	holder = CreateFrame("Frame", "KKUI_RangeDisplay", UIParent)
	holder:SetFrameStrata("LOW")
	holder:Hide()

	status = CreateFrame("StatusBar", nil, holder)
	status:SetAllPoints()
	status:SetMinMaxValues(0, 1)
	status:SetValue(1)
	K.CreateBorder(status)

	local bg = status:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints()
	bg:SetColorTexture(K.Colors.voidDark[1], K.Colors.voidDark[2], K.Colors.voidDark[3], 0.8)

	text = status:CreateFontString(nil, "OVERLAY")
	K.SetFont(text, db.FontSize, K.FontOutlineStyle())
	text:SetPoint("CENTER", status, "CENTER", 0, 0)

	K.CreateMover(holder, "RangeDisplay", L["Range Display"], { "CENTER", UIParent, "CENTER", 0, -160 }, db.Width, db.Height)
	-- Polled while the bar is up. Range has no event, and the ticker runs nothing
	-- between polls where a throttled OnUpdate ran on every frame.
	K.NewTicker(holder, POLL, Update)

	inCombat = InCombatLockdown() and true or false
	self:RegisterEvent("PLAYER_TARGET_CHANGED")
	self:RegisterEvent("PLAYER_REGEN_DISABLED")
	self:RegisterEvent("PLAYER_REGEN_ENABLED")
	self:RegisterUnitEvent("UNIT_FACTION", nil, "target")
	self:ApplySettings()
end

-- Calibration works with the bar off too, so its guard has its own frame.
local guard = CreateFrame("Frame")
guard:RegisterEvent("PLAYER_TARGET_CHANGED")
guard:RegisterEvent("PLAYER_REGEN_DISABLED")
guard:SetScript("OnEvent", CalibrationGuard)
