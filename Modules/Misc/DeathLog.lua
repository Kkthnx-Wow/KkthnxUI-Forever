--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/DeathLog.lua
	Purpose:
		After you die, list what led to it: each hit (and heal, if the game's
		recap carries one) with its source, ability, amount, school, overkill,
		your health after it and how long before death it landed. The last five
		deaths of the session are kept, newest first.

		Where the data comes from:
		  C_DeathRecap, the same data as the game's own Death Recap button. The
		  combat log is restricted for addons on Forever, so it is not used and
		  nothing is recorded that the recap does not hold. The recap is read
		  right after PLAYER_DEAD and copied, since the game only keeps the
		  latest one reachable without an ID. A field that comes back secret is
		  read again once combat ends, and dropped if it is still secret then.

		How it opens:
		  /kkdeath, or the small Death Log button shown while you are dead or a
		  ghost. Nothing goes to chat. The window never opens on its own and
		  closes when you enter combat alive.

		Session only: recaps are not saved, so a secret value can never reach
		the saved variables and the log starts empty on each login.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("DeathLog")

local _G = _G
local floor = math.floor
local format = string.format
local ipairs = ipairs
local tinsert = table.insert
local tremove = table.remove
local type = type

local CreateFrame = CreateFrame
local UIParent = UIParent

local IsSecret = K.IsSecret

local MAX_DEATHS = 5
-- A hit worth this share of your maximum health is drawn large.
local BIG_HIT_SHARE = 0.2
-- PLAYER_DEAD can come a moment before the recap is filled in.
local CAPTURE_TRIES = 3
local CAPTURE_DELAY = 0.5

local ROW_HEIGHT = 30

local MELEE_ICON = "Interface\\Icons\\INV_Sword_04"
local ENVIRONMENT_ICONS = {
	DROWNING = "Interface\\Icons\\Spell_Shadow_DemonBreath",
	FALLING = "Interface\\Icons\\Ability_Rogue_QuickRecovery",
	FIRE = "Interface\\Icons\\Spell_Fire_Fire",
	LAVA = "Interface\\Icons\\Spell_Fire_Fire",
	SLIME = "Interface\\Icons\\INV_Misc_Slime_01",
}
local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local SKULL_ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"

-- Spell school bits, the same bits the recap reports.
local SCHOOLS = {
	[1] = { L["Physical"], 1, 1, 0 },
	[2] = { L["Holy"], 1, 0.9, 0.5 },
	[4] = { L["Fire"], 1, 0.5, 0 },
	[8] = { L["Nature"], 0.3, 1, 0.3 },
	[16] = { L["Frost"], 0.5, 1, 1 },
	[32] = { L["Shadow"], 0.5, 0.5, 1 },
	[64] = { L["Arcane"], 1, 0.5, 1 },
}

-- Newest first, at most MAX_DEATHS.
Module.deaths = {}

-- ---------------------------------------------------------------------------
-- Reading the recap
-- ---------------------------------------------------------------------------

local function IsSecretTable(t)
	local check = _G.issecrettable
	return check ~= nil and check(t) == true
end

-- Group digits so 12345 reads 12,345, or 12.345 and 12 345 where the client
-- writes them so. The game's BreakUpLargeNumbers knows the separator. The comma
-- version below is for when it is missing, as in the headless tests.
function Module.FormatNumber(value)
	local rounded = floor(value + 0.5)
	local breakUp = _G.BreakUpLargeNumbers
	if type(breakUp) == "function" then
		return breakUp(rounded)
	end
	local text = format("%d", rounded)
	local sign, digits = text:match("^(-?)(%d+)$")
	if not digits then
		return text
	end
	digits = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return sign .. digits
end

function Module.SchoolInfo(school)
	if type(school) ~= "number" then
		return nil
	end
	local known = SCHOOLS[school]
	if known then
		return known[1], known[2], known[3], known[4]
	end
	-- A mixed school (Spellfire, Frostfire): ask the game for its name.
	local spell = _G.C_Spell
	if spell and type(spell.GetSchoolString) == "function" then
		local ok, name = pcall(spell.GetSchoolString, school)
		if ok and type(name) == "string" and not IsSecret(name) and name ~= "" then
			return name, 1, 1, 1
		end
	end
	return nil
end

local function SpellName(spellId)
	local spell = _G.C_Spell
	if type(spellId) ~= "number" or not (spell and type(spell.GetSpellName) == "function") then
		return nil
	end
	local ok, name = pcall(spell.GetSpellName, spellId)
	if ok and type(name) == "string" and not IsSecret(name) then
		return name
	end
end

local function SpellIcon(spellId)
	local spell = _G.C_Spell
	if type(spellId) ~= "number" or not (spell and type(spell.GetSpellTexture) == "function") then
		return nil
	end
	local ok, icon = pcall(spell.GetSpellTexture, spellId)
	if ok and not IsSecret(icon) and icon ~= nil then
		return icon
	end
end

local function EnvironmentName(kind)
	local name = _G["ACTION_ENVIRONMENTAL_DAMAGE_" .. kind]
	if type(name) == "string" and name ~= "" then
		return name
	end
	return kind:sub(1, 1) .. kind:sub(2):lower()
end

-- Copy one recap into a plain record. Secret fields become nil and mark the
-- record partial. Returns nil when there is nothing to show.
function Module.BuildRecord(rawEvents, maxHealth, stamp, zone)
	if type(rawEvents) ~= "table" or IsSecretTable(rawEvents) then
		return nil
	end
	local partial = false
	local function Plain(v, kind)
		if IsSecret(v) then
			partial = true
			return nil
		end
		if v == nil then
			return nil
		end
		if type(v) ~= kind then
			return nil
		end
		return v
	end

	maxHealth = Plain(maxHealth, "number")
	if maxHealth and maxHealth <= 0 then
		maxHealth = nil
	end

	local events = {}
	local deathTime
	for _, raw in ipairs(rawEvents) do
		if type(raw) == "table" and not IsSecretTable(raw) then
			local ev = {
				event = Plain(raw.event, "string") or "",
				timestamp = Plain(raw.timestamp, "number"),
				spellId = Plain(raw.spellId, "number"),
				amount = Plain(raw.amount, "number"),
				overkill = Plain(raw.overkill, "number"),
				absorbed = Plain(raw.absorbed, "number"),
				resisted = Plain(raw.resisted, "number"),
				blocked = Plain(raw.blocked, "number"),
				critical = Plain(raw.critical, "boolean"),
				school = Plain(raw.school, "number"),
				hp = Plain(raw.currentHP, "number"),
			}
			local hideCaster = Plain(raw.hideCaster, "boolean")
			if not hideCaster then
				ev.source = Plain(raw.sourceName, "string")
				if ev.source == "" then
					ev.source = nil
				end
			end

			local eventName = ev.event
			ev.kind = eventName:find("HEAL", 1, true) and "heal" or "damage"
			if eventName == "SWING_DAMAGE" then
				ev.ability = L["Melee"]
				ev.icon = MELEE_ICON
			elseif eventName == "ENVIRONMENTAL_DAMAGE" then
				local kind = Plain(raw.environmentalType, "string")
				kind = kind and kind:upper() or "FATIGUE"
				ev.ability = EnvironmentName(kind)
				ev.icon = ENVIRONMENT_ICONS[kind] or DEFAULT_ICON
			else
				ev.ability = Plain(raw.spellName, "string") or SpellName(ev.spellId)
				ev.icon = SpellIcon(ev.spellId)
			end
			if not ev.ability or ev.ability == "" then
				ev.ability = L["Unknown"]
			end
			ev.icon = ev.icon or DEFAULT_ICON

			if ev.hp and maxHealth then
				ev.hpPct = floor(ev.hp / maxHealth * 100 + 0.5)
				if ev.hpPct < 0 then
					ev.hpPct = 0
				end
			end
			if ev.timestamp and (not deathTime or ev.timestamp > deathTime) then
				deathTime = ev.timestamp
			end
			events[#events + 1] = ev
		end
	end
	if #events == 0 then
		return nil
	end

	-- The game lists the recap newest first, so the first hit is the one that
	-- killed. The biggest hit is marked like the game's own recap does.
	local killer, biggest
	for _, ev in ipairs(events) do
		if deathTime and ev.timestamp then
			ev.ago = deathTime - ev.timestamp
		end
		if ev.kind == "damage" and ev.amount then
			if not killer then
				killer = ev
			end
			if not biggest or ev.amount > biggest.amount then
				biggest = ev
			end
			if maxHealth and ev.amount >= maxHealth * BIG_HIT_SHARE then
				ev.big = true
			end
		end
	end
	if killer then
		killer.killingBlow = true
	end
	if biggest then
		biggest.big = true
	end

	return {
		time = stamp,
		zone = zone,
		maxHealth = maxHealth,
		events = events,
		partial = partial,
		killer = killer,
		signature = format("%s:%s:%s", tostring(deathTime), tostring(killer and killer.amount), tostring(killer and killer.ability)),
	}
end

-- Keep the newest MAX_DEATHS. The same recap read twice is stored once.
-- replaceLatest: a second read of the death stored last (it was partial),
-- which takes its place instead of counting as another death.
function Module:Push(record, replaceLatest)
	if not record then
		return false
	end
	local deaths = self.deaths
	local last = deaths[1]
	if last and replaceLatest and last.partial then
		deaths[1] = record
		return true
	end
	if last and last.signature == record.signature then
		return false
	end
	tinsert(deaths, 1, record)
	while #deaths > MAX_DEATHS do
		tremove(deaths)
	end
	return true
end

-- ---------------------------------------------------------------------------
-- Formatting
-- ---------------------------------------------------------------------------

function Module.FormatAgo(seconds)
	if not seconds then
		return ""
	end
	if seconds < 0.05 then
		return L["Death"]
	end
	return format("-%.1fs", seconds)
end

function Module.FormatAmount(ev)
	if not ev.amount then
		return "?"
	end
	if ev.kind == "heal" then
		return "+" .. Module.FormatNumber(ev.amount)
	end
	return "-" .. Module.FormatNumber(ev.amount)
end

-- The parts of a hit that did not land, and the crit, on one line.
function Module.FormatDetails(ev)
	local parts = {}
	local school = Module.SchoolInfo(ev.school)
	if school and ev.kind == "damage" then
		parts[#parts + 1] = school
	end
	if ev.critical then
		parts[#parts + 1] = L["Critical"]
	end
	if ev.overkill and ev.overkill > 0 then
		parts[#parts + 1] = format(L["%s overkill"], Module.FormatNumber(ev.overkill))
	end
	if ev.absorbed and ev.absorbed > 0 then
		parts[#parts + 1] = format(L["%s absorbed"], Module.FormatNumber(ev.absorbed))
	end
	if ev.resisted and ev.resisted > 0 then
		parts[#parts + 1] = format(L["%s resisted"], Module.FormatNumber(ev.resisted))
	end
	if ev.blocked and ev.blocked > 0 then
		parts[#parts + 1] = format(L["%s blocked"], Module.FormatNumber(ev.blocked))
	end
	return table.concat(parts, ", ")
end

function Module.FormatHealth(ev)
	if ev.hpPct then
		return format("%d%%", ev.hpPct)
	end
	if ev.hp then
		return Module.FormatNumber(ev.hp)
	end
	return ""
end

-- "Killed by Hogger (Melee)" or just the ability for environment deaths.
function Module.FormatHeadline(record)
	local killer = record and record.killer
	if not killer then
		return L["Cause unknown"]
	end
	if killer.source then
		return format(L["Killed by %s (%s)"], killer.source, killer.ability)
	end
	return format(L["Killed by %s"], killer.ability)
end

function Module.FormatWhen(record)
	local clock = record.time and date("%H:%M", record.time) or ""
	if record.zone and record.zone ~= "" then
		return format("%s, %s", clock, record.zone)
	end
	return clock
end

-- ---------------------------------------------------------------------------
-- Capture
-- ---------------------------------------------------------------------------

local function Recap()
	local recap = _G.C_DeathRecap
	if type(recap) == "table" and type(recap.GetRecapEvents) == "function" then
		return recap
	end
end

local function ZoneName()
	local get = _G.GetRealZoneText
	if type(get) == "function" then
		local zone = get()
		if type(zone) == "string" and not IsSecret(zone) then
			return zone
		end
	end
end

-- Read the latest recap. Returns "done", "retry" (not filled in yet) or
-- "secret" (fields hidden while in combat).
function Module:Capture(replaceLatest)
	local recap = Recap()
	if not recap then
		return "done"
	end
	if type(recap.HasRecapEvents) == "function" then
		local has = recap.HasRecapEvents()
		if IsSecret(has) then
			return "secret"
		end
		if not has then
			return "retry"
		end
	end
	local events = recap.GetRecapEvents()
	local maxHealth = type(recap.GetRecapMaxHealth) == "function" and recap.GetRecapMaxHealth() or nil
	local record = Module.BuildRecord(events, maxHealth, time(), ZoneName())
	if record then
		record.capturedAt = self.deathCount
	end
	if not record then
		if events ~= nil and (IsSecret(events) or IsSecretTable(events)) then
			return "secret"
		end
		return "retry"
	end
	-- The recap can still be the one from the death before this. Ask again
	-- rather than take it for this death.
	local last = self.deaths[1]
	if not replaceLatest and not record.partial and last and last.signature == record.signature and last.capturedAt ~= self.deathCount then
		return "retry"
	end
	self:Push(record, replaceLatest)
	self:Refresh()
	if record.partial then
		return "secret"
	end
	return "done"
end

function Module:TryCapture(triesLeft, replaceLatest)
	local result = self:Capture(replaceLatest)
	if result == "retry" and triesLeft > 1 then
		C_Timer.After(CAPTURE_DELAY, function()
			if Module.waitingForRecap then
				Module:TryCapture(triesLeft - 1, replaceLatest)
			end
		end)
		return
	end
	Module.waitingForRecap = false
	if result == "secret" then
		-- Read it again once the fight is over. Still dead, so it is still the
		-- latest recap. A partial copy already stored gets replaced then.
		Module.secretPending = true
		Module.storedPartial = self.deaths[1] ~= nil and self.deaths[1].partial == true and self.deaths[1].capturedAt == Module.deathCount
	end
	-- The last try can come after a very quick resurrection. A death the game kept
	-- no recap for gets no button, or it would open the death before it.
	local latest = self.deaths[1]
	if latest and latest.capturedAt == self.deathCount and UnitIsDeadOrGhost("player") then
		self:ShowDeathButton()
	end
end

function Module:OnPlayerDead()
	self.deathCount = (self.deathCount or 0) + 1
	self.waitingForRecap = true
	self.secretPending = false
	self:TryCapture(CAPTURE_TRIES)
end

function Module:OnRegenEnabled()
	if not self.secretPending then
		return
	end
	local replace = self.storedPartial
	self.secretPending, self.storedPartial = false, false
	local dead = _G.UnitIsDeadOrGhost
	if type(dead) == "function" and dead("player") then
		-- The game may need a moment here too before it has the recap.
		self.waitingForRecap = true
		self:TryCapture(CAPTURE_TRIES, replace)
	end
end

function Module:OnRegenDisabled()
	-- Never in the way of a fight: close the window when combat starts.
	if self.frame and self.frame:IsShown() then
		self.frame:Hide()
	end
end

function Module:OnPlayerAlive()
	local dead = _G.UnitIsDeadOrGhost
	if type(dead) == "function" and dead("player") then
		-- Released to a ghost: keep the button, away from the popup that closed.
		self:PlaceDeathButton()
		return
	end
	self:HideDeathButton()
end

function Module:OnPlayerUnghost()
	self:HideDeathButton()
end

-- ---------------------------------------------------------------------------
-- Death button, shown while dead or a ghost
-- ---------------------------------------------------------------------------

-- Placed against UIParent, never anchored to the dialog: popup frames are
-- reused, and an anchored button would follow the next popup (an invite, a
-- summons) shown in the same frame. The dialog's position is only read here.

-- When the death popup closes, move to the spot that does not depend on it.
-- Other popups reuse the frame, so this only acts while the button is up.
local function OnDialogHide()
	if Module.deathButton and Module.deathButton:IsShown() then
		Module:PlaceDeathButton()
	end
end

local function DialogBottom(dialog)
	if type(dialog) ~= "table" or not (dialog.IsShown and dialog:IsShown()) then
		return nil
	end
	local bottom = dialog:GetBottom()
	local scale = dialog:GetEffectiveScale()
	local parentScale = UIParent:GetEffectiveScale()
	if type(bottom) ~= "number" or type(scale) ~= "number" or type(parentScale) ~= "number" or parentScale <= 0 then
		return nil
	end
	if IsSecret(bottom) or IsSecret(scale) or IsSecret(parentScale) then
		return nil
	end
	return bottom * scale / parentScale
end

function Module:PlaceDeathButton()
	local button = self.deathButton
	if not button then
		return
	end
	button:ClearAllPoints()
	local visible = _G.StaticPopup_Visible
	local dialog
	if type(visible) == "function" then
		local _, frame = visible("DEATH")
		dialog = frame
	end
	local bottom = DialogBottom(dialog)
	if bottom then
		button:SetPoint("TOP", UIParent, "BOTTOM", 0, bottom - 6)
		-- A plain hook: the popup is not protected. Made from an event, outside
		-- the feature, so turning the log off leaves it on; it does nothing then.
		if dialog.HookScript and not self:IsHooked(dialog, "OnHide") then
			self:HookScript(dialog, "OnHide", OnDialogHide)
		end
	else
		button:SetPoint("TOP", UIParent, "TOP", 0, -170)
	end
end

function Module:ShowDeathButton()
	if not self.deathButton then
		local button = CreateFrame("Button", "KKUI_DeathLogButton", UIParent, "UIPanelButtonTemplate")
		button:SetSize(120, 24)
		button:SetFrameStrata("DIALOG")
		button:SetText(L["Death Log"])
		K.SkinButton(button)
		button:SetScript("OnClick", function()
			Module:Toggle()
		end)
		self.deathButton = button
	end
	self:PlaceDeathButton()
	self.deathButton:Show()
end

function Module:HideDeathButton()
	if self.deathButton then
		self.deathButton:Hide()
	end
end

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------

local function SetColor(fs, color, alpha)
	fs:SetTextColor(color[1], color[2], color[3], alpha or 1)
end

local function RowOnEnter(row)
	local ev = row.ev
	if not ev then
		return
	end
	local tip = _G.GameTooltip
	tip:SetOwner(row, "ANCHOR_RIGHT")
	if ev.spellId and ev.event ~= "SWING_DAMAGE" and ev.event ~= "ENVIRONMENTAL_DAMAGE" then
		tip:SetSpellByID(ev.spellId)
	else
		tip:SetText(ev.ability)
	end
	if ev.source then
		tip:AddLine(format(L["From %s"], ev.source), 1, 1, 1)
	end
	local details = Module.FormatDetails(ev)
	if details ~= "" then
		tip:AddLine(details, 1, 0.82, 0)
	end
	tip:Show()
end

local function RowOnLeave()
	_G.GameTooltip:Hide()
end

local function CreateRow(parent)
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(ROW_HEIGHT)
	row:EnableMouse(true)
	row:SetScript("OnEnter", RowOnEnter)
	row:SetScript("OnLeave", RowOnLeave)

	row.bg = row:CreateTexture(nil, "BACKGROUND")
	row.bg:SetAllPoints()
	row.bg:SetColorTexture(1, 1, 1, 0)

	row.ago = row:CreateFontString(nil, "OVERLAY")
	K.SetFont(row.ago, 11, K.FontOutlineStyle())
	row.ago:SetPoint("LEFT", 4, 0)
	row.ago:SetWidth(46)
	row.ago:SetJustifyH("RIGHT")

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(22, 22)
	row.icon:SetPoint("LEFT", row.ago, "RIGHT", 6, 0)
	row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	row.skull = row:CreateTexture(nil, "OVERLAY")
	row.skull:SetSize(14, 14)
	row.skull:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 4, -4)
	row.skull:SetTexture(SKULL_ICON)

	row.health = row:CreateFontString(nil, "OVERLAY")
	K.SetFont(row.health, 11, K.FontOutlineStyle())
	row.health:SetPoint("RIGHT", -4, 0)
	row.health:SetWidth(40)
	row.health:SetJustifyH("RIGHT")

	row.amount = row:CreateFontString(nil, "OVERLAY")
	row.amount:SetPoint("RIGHT", row.health, "LEFT", -8, 0)
	row.amount:SetJustifyH("RIGHT")

	row.ability = row:CreateFontString(nil, "OVERLAY")
	K.SetFont(row.ability, 12, K.FontOutlineStyle())
	row.ability:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 1)
	row.ability:SetPoint("RIGHT", row.amount, "LEFT", -6, 0)
	row.ability:SetJustifyH("LEFT")
	row.ability:SetWordWrap(false)

	row.detail = row:CreateFontString(nil, "OVERLAY")
	K.SetFont(row.detail, 11, K.FontOutlineStyle())
	row.detail:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, -1)
	row.detail:SetPoint("RIGHT", row.amount, "LEFT", -6, 0)
	row.detail:SetJustifyH("LEFT")
	row.detail:SetWordWrap(false)
	SetColor(row.detail, K.Colors.muted)

	return row
end

local function FillRow(row, ev)
	row.ev = ev
	local colors = K.Colors
	row.ago:SetText(Module.FormatAgo(ev.ago))
	SetColor(row.ago, ev.killingBlow and colors.negative or colors.muted)
	row.icon:SetTexture(ev.icon)
	row.skull:SetShown(ev.killingBlow == true)

	row.ability:SetText(ev.ability)
	local _, r, g, b = Module.SchoolInfo(ev.school)
	if ev.kind == "damage" and r then
		row.ability:SetTextColor(r, g, b)
	else
		SetColor(row.ability, colors.text)
	end

	local detail = ev.source or ""
	local extra = Module.FormatDetails(ev)
	if extra ~= "" then
		detail = detail ~= "" and (detail .. "  " .. extra) or extra
	end
	row.detail:SetText(detail)

	K.SetFont(row.amount, ev.big and 15 or 12, K.FontOutlineStyle())
	row.amount:SetText(Module.FormatAmount(ev))
	if ev.kind == "heal" then
		SetColor(row.amount, colors.positive)
	elseif ev.big then
		SetColor(row.amount, colors.warning)
	else
		SetColor(row.amount, colors.negative)
	end

	row.health:SetText(Module.FormatHealth(ev))
	SetColor(row.health, colors.secondary)

	if ev.killingBlow then
		row.bg:SetColorTexture(colors.negative[1], colors.negative[2], colors.negative[3], 0.18)
	elseif ev.big then
		row.bg:SetColorTexture(colors.warning[1], colors.warning[2], colors.warning[3], 0.10)
	else
		row.bg:SetColorTexture(1, 1, 1, 0)
	end
	row:Show()
end

function Module:BuildWindow()
	local frame = CreateFrame("Frame", "KKUI_DeathLog", UIParent)
	frame:SetSize(460, 420)
	frame:SetPoint("CENTER", 0, 60)
	frame:SetFrameStrata("DIALOG")
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", K.StopDrag)
	K.CreateGradientBackground(frame, 0.96)
	K.CreateBorder(frame)
	frame:Hide()
	tinsert(_G.UISpecialFrames, "KKUI_DeathLog")

	local title = frame:CreateFontString(nil, "OVERLAY")
	K.SetFont(title, 15, K.FontOutlineStyle())
	SetColor(title, K.Colors.accent)
	title:SetPoint("TOP", 0, -12)
	title:SetText(L["Death Log"])

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)
	K.SkinCloseButton(close)

	-- One button per stored death, newest on the left.
	frame.tabs = {}
	for i = 1, MAX_DEATHS do
		local tab = CreateFrame("Button", nil, frame)
		tab:SetSize(82, 22)
		tab:SetPoint("TOPLEFT", 14 + (i - 1) * 87, -36)
		tab.Text = tab:CreateFontString(nil, "OVERLAY")
		K.SetFont(tab.Text, 12, K.FontOutlineStyle())
		tab.Text:SetPoint("CENTER")
		tab:SetFontString(tab.Text)
		-- The look of the tabs in the options, where the open one is pushed in.
		K.GUI.SetupStateButton(tab)
		K.GUI.HookStateButton(tab, K.GUI.PaintStateButton)
		tab:SetScript("OnClick", function()
			Module.selected = i
			Module:Refresh()
		end)
		frame.tabs[i] = tab
	end

	frame.headline = frame:CreateFontString(nil, "OVERLAY")
	K.SetFont(frame.headline, 13, K.FontOutlineStyle())
	frame.headline:SetPoint("TOPLEFT", 14, -68)
	frame.headline:SetPoint("RIGHT", -14, 0)
	frame.headline:SetJustifyH("LEFT")
	SetColor(frame.headline, K.Colors.text)

	frame.when = frame:CreateFontString(nil, "OVERLAY")
	K.SetFont(frame.when, 11, K.FontOutlineStyle())
	frame.when:SetPoint("TOPLEFT", frame.headline, "BOTTOMLEFT", 0, -3)
	frame.when:SetPoint("RIGHT", -14, 0)
	frame.when:SetJustifyH("LEFT")
	SetColor(frame.when, K.Colors.muted)

	local box = CreateFrame("Frame", nil, frame)
	box:SetPoint("TOPLEFT", 14, -106)
	box:SetPoint("BOTTOMRIGHT", -14, 14)
	K.CreateBackground(box, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.85)
	K.CreateBorder(box)

	local scroll = CreateFrame("ScrollFrame", "KKUI_DeathLogScroll", box, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", -24, 4)
	if scroll.ScrollBar then
		K.SkinScrollBar(scroll.ScrollBar)
	end
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(380, 1)
	scroll:SetScrollChild(content)
	scroll:SetScript("OnSizeChanged", function(_, w)
		if w and w > 0 then
			content:SetWidth(w)
		end
	end)

	frame.empty = box:CreateFontString(nil, "OVERLAY")
	K.SetFont(frame.empty, 12, K.FontOutlineStyle())
	frame.empty:SetPoint("TOPLEFT", 10, -10)
	frame.empty:SetPoint("RIGHT", -10, 0)
	frame.empty:SetJustifyH("LEFT")
	SetColor(frame.empty, K.Colors.muted)

	frame.scroll = scroll
	frame.content = content
	frame.rows = {}

	self.frame = frame
	return frame
end

function Module:Refresh()
	local frame = self.frame
	if not frame or not frame:IsShown() then
		return
	end
	local deaths = self.deaths
	local count = #deaths
	if not self.selected or self.selected > count then
		self.selected = 1
	end

	for i, tab in ipairs(frame.tabs) do
		local record = deaths[i]
		if record then
			tab:SetText(i == 1 and L["Last"] or (record.time and date("%H:%M", record.time) or tostring(i)))
			tab:Show()
			tab.KKUI_Active = i == self.selected
			K.GUI.PaintStateButton(tab)
		else
			tab:Hide()
		end
	end

	local record = deaths[self.selected]
	for _, row in ipairs(frame.rows) do
		row:Hide()
	end
	if not record then
		frame.headline:SetText("")
		frame.when:SetText("")
		frame.empty:SetText(L["No deaths this session. After you die, what hit you shows here."])
		frame.empty:Show()
		return
	end
	frame.empty:Hide()
	frame.headline:SetText(Module.FormatHeadline(record))
	local when = Module.FormatWhen(record)
	if record.partial then
		when = when .. "  " .. L["(some details were hidden by the game)"]
	end
	frame.when:SetText(when)

	for i, ev in ipairs(record.events) do
		local row = frame.rows[i]
		if not row then
			row = CreateRow(frame.content)
			row:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_HEIGHT + 2))
			row:SetPoint("RIGHT", frame.content, "RIGHT", 0, 0)
			frame.rows[i] = row
		end
		FillRow(row, ev)
	end
	frame.content:SetHeight(#record.events * (ROW_HEIGHT + 2))
	frame.scroll:SetVerticalScroll(0)
end

function Module:Toggle()
	-- Every way in (/kkdeath, /kk deaths, the button) answers the same when off.
	if not C.Misc.DeathLog then
		if self.frame then
			self.frame:Hide()
		end
		K.Print(L["The death log is off. Turn it on in %s, Misc."], K.ColorText("accent", "/kk"))
		return
	end
	if not self.frame then
		self:BuildWindow()
	end
	if self.frame:IsShown() then
		self.frame:Hide()
		return
	end
	-- A click mid-fight would cover the screen, so it waits until combat ends.
	local dead = _G.UnitIsDeadOrGhost
	if _G.InCombatLockdown() and not (type(dead) == "function" and dead("player")) then
		_G.UIErrorsFrame:AddMessage(L["The death log opens after combat."], 1, 0.1, 0.1)
		return
	end
	self.selected = 1
	self.frame:Show()
	self:Refresh()
end

-- ---------------------------------------------------------------------------
-- Enable / disable
-- ---------------------------------------------------------------------------

local function StartLog(self)
	self:RegisterEvent("PLAYER_DEAD", "OnPlayerDead")
	self:RegisterEvent("PLAYER_ALIVE", "OnPlayerAlive")
	self:RegisterEvent("PLAYER_UNGHOST", "OnPlayerUnghost")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnRegenEnabled")
	self:RegisterEvent("PLAYER_REGEN_DISABLED", "OnRegenDisabled")
end

function Module:ApplySettings()
	if C.Misc.DeathLog then
		self:StartFeature("DeathLog", StartLog)
	else
		self:StopFeature("DeathLog")
		self.waitingForRecap = false
		self.secretPending = false
		self:HideDeathButton()
		if self.frame then
			self.frame:Hide()
		end
	end
end

function Module:OnEnable()
	self:ApplySettings()

	_G.SLASH_KKUI_DEATHLOG1 = "/kkdeath"
	_G.SLASH_KKUI_DEATHLOG2 = "/kkdeaths"
	_G.SlashCmdList.KKUI_DEATHLOG = function()
		Module:Toggle()
	end
end

-- Let other panels open it.
K.ToggleDeathLog = function()
	Module:Toggle()
end
