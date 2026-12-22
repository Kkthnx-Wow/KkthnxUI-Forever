--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/GroupTools.lua
	Purpose:
		A group tools panel, shown only while you are in a party or raid. A movable
		tab folds out a panel with a ready check, a role check, a pull timer, a world
		marker bar, a target icon bar, and a live tank/healer/damage count. The pull
		timer and the world markers run through the game's own countdown and secure
		marker macros, so nothing here does a protected action from tainted code, and
		the leader-only tools grey out when you cannot use them.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("GroupTools")
Module.enableAfterCombat = true

local _G = _G
local ipairs = ipairs
local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local IsSecret = K.IsSecret
local IsInGroup = IsInGroup
local IsInRaid = IsInRaid
local UnitIsGroupLeader = UnitIsGroupLeader
local UnitIsGroupAssistant = UnitIsGroupAssistant
local UnitGroupRolesAssigned = UnitGroupRolesAssigned
local GetNumGroupMembers = GetNumGroupMembers
local InitiateRolePoll = InitiateRolePoll
local UnitName = UnitName
local UnitIsUnit = UnitIsUnit
local UnitRealmRelationship = _G.UnitRealmRelationship
local floor = math.floor
local tostring = tostring
local C_PartyInfo = C_PartyInfo

local DoReadyCheck = C_PartyInfo.DoReadyCheck

-- Group roles can come back secret where identity is restricted; a secret
-- answer counts as no.
local function IsLeader()
	local leader = UnitIsGroupLeader("player")
	return not IsSecret(leader) and leader and true or false
end

-- Can the player run leader-only tools (leader anywhere, or an assist in a raid)?
local function CanLead()
	if not IsInGroup() then
		return false
	end
	if IsLeader() then
		return true
	end
	if not IsInRaid() then
		return false
	end
	local assist = UnitIsGroupAssistant("player")
	return not IsSecret(assist) and assist and true or false
end

local NAME_SEPARATORS = Constants and Constants.CharacterNameSeparatorConsts

-- The name the uninvite needs, built the way the game's own Uninvite menu entry
-- builds it. First names are not unique on Forever, so with unique names on the
-- surname is joined on and the match is exact, or a first name alone could hit
-- a different player. nil when the name can not be read.
local function UninviteName(unit)
	local name, surname = UnitName(unit)
	if IsSecret(name) or not name or IsSecret(surname) then
		return nil
	end
	if surname and surname ~= "" and NAME_SEPARATORS then
		if _G.RegionalUniqueNamesEnabled and _G.RegionalUniqueNamesEnabled() then
			return name .. NAME_SEPARATORS.CHARACTERNAME_SURNAME_SEPARATOR .. surname, true
		elseif UnitRealmRelationship(unit) ~= _G.LE_REALM_RELATION_SAME then
			return name .. NAME_SEPARATORS.CHARACTERNAME_REALMNAME_SEPARATOR .. surname, true
		end
	end
	return name, false
end

local function Uninvite(unit)
	local isPlayer = UnitIsUnit(unit, "player")
	if IsSecret(isPlayer) or isPlayer then
		return
	end
	local name, exact = UninviteName(unit)
	if name then
		C_PartyInfo.UninviteUnit(name, nil, exact)
	end
end

-- Uninvite every other member, then leave, which ends the group.
local function DisbandGroup()
	if not (IsLeader() and C_PartyInfo) then
		return
	end
	if IsInRaid() then
		for i = 1, GetNumGroupMembers() do
			Uninvite("raid" .. i)
		end
	else
		for i = GetNumGroupMembers() - 1, 1, -1 do
			Uninvite("party" .. i)
		end
	end
	if C_PartyInfo.LeaveParty then
		C_PartyInfo.LeaveParty()
	end
end

-- ---------------------------------------------------------------------------
-- Tooltips
-- ---------------------------------------------------------------------------

local MARK_NAME = {
	L["Star"], L["Circle"], L["Diamond"], L["Triangle"],
	L["Moon"], L["Square"], L["Cross"], L["Skull"],
}

-- Raid target icon (1 Star through 8 Skull) to the ground flare that matches it.
-- The two are numbered differently, so a button showing Star has to place flare 8.
-- Blizzard keeps the translation in WORLD_RAID_MARKER_ORDER and reads it the same
-- way in its own raid manager (CRFManagerRaidIconButtonMixin runs the displayed
-- marker through it before calling PlaceRaidMarker). The local copy is only a
-- fallback for a client that has not loaded the raid frame manager yet.
local FLARE_FOR_ICON = { 8, 4, 1, 7, 2, 3, 6, 5 }

local function WorldMarkerFor(icon)
	local order = _G.WORLD_RAID_MARKER_ORDER
	return (order and order[icon]) or FLARE_FOR_ICON[icon] or icon
end

local function SetTip(button, title, line)
	button:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(title, 1, 1, 1)
		if line then
			GameTooltip:AddLine(line, K.Colors.info[1], K.Colors.info[2], K.Colors.info[3], true)
		end
		if self.KKUI_Why and not self:IsEnabled() then
			GameTooltip:AddLine(self.KKUI_Why, K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3], true)
		end
		GameTooltip:Show()
	end)
	button:HookScript("OnLeave", function()
		GameTooltip:Hide()
	end)
end

-- ---------------------------------------------------------------------------
-- Button builders
-- ---------------------------------------------------------------------------

local function TextButton(parent, width, height, text, onClick)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(width, height)
	button.Text = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(button.Text, 12, K.FontOutlineStyle())
	button.Text:SetPoint("CENTER")
	button.Text:SetText(text)
	-- Handed to the button so the skin finds it and colours it for rest, hover
	-- and disabled like every other skinned button.
	button:SetFontString(button.Text)
	K.SkinButton(button)
	-- A greyed button still shows its tooltip, which says why it is grey.
	button:SetMotionScriptsWhileDisabled(true)
	if onClick then
		button:SetScript("OnClick", onClick)
	end
	return button
end

-- A square raid-target icon. secure buttons take their action from attributes
-- (world markers), plain ones run an OnClick (target icons).
local function IconButton(parent, size, index, secure)
	local button = CreateFrame("Button", nil, parent, secure and "SecureActionButtonTemplate" or nil)
	button:SetSize(size, size)
	K.CreateGradientBackground(button, 0.9)
	K.CreateBorder(button)
	K.StyleButtonStates(button, 1)
	button:HookScript("OnEnter", function(self)
		if self.KKUI_Border then
			K.SetBorderColor(self.KKUI_Border, K.Colors.gold[1], K.Colors.gold[2], K.Colors.gold[3], 1)
		end
	end)
	button:HookScript("OnLeave", function(self)
		if self.KKUI_Border then
			K.ResetBorderColor(self.KKUI_Border)
		end
	end)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	if index and index > 0 then
		-- The eight raid marks share one 4x4 sheet. SetRaidTargetIconTexture only sets
		-- the sprite cell now, so the texture has to be set here, and cropping it by
		-- hand keeps it independent of that helper.
		icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
		local col = (index - 1) % 4
		local row = floor((index - 1) / 4)
		icon:SetTexCoord(col * 0.25, col * 0.25 + 0.25, row * 0.25, row * 0.25 + 0.25)
	else
		icon:SetAtlas("common-icon-redx")
	end
	button.Icon = icon
	return button
end

-- ---------------------------------------------------------------------------
-- Panel
-- ---------------------------------------------------------------------------

local PAD = 8
local ROW = 22
local ICON = 24
-- Space between bordered neighbours, the UI's gap rule.
local GAP = 6

local function PullText()
	return L["Pull"] .. " " .. (C.GroupTools.PullTime or 8)
end

function Module:RefreshPullTime()
	if self.PullButton then
		self.PullButton.Text:SetText(PullText())
	end
end

function Module:BuildPanel(tab)
	local panel = CreateFrame("Frame", "KKUI_GroupToolsPanel", tab)
	-- Open below the role bar (which sits under the tab), or the tab if there is none.
	panel:SetPoint("TOP", self.RoleBar or tab, "BOTTOM", 0, -4)
	-- Wide enough for the marker rows, eight marks plus a clear button, evenly spaced.
	panel:SetWidth(9 * ICON + 8 * GAP + PAD * 2)
	K.CreateGradientBackground(panel, 0.95)
	K.CreateBorder(panel)
	panel:Hide()

	local y = -PAD
	self.leaderButtons = {}

	-- Ready check and role check side by side.
	local half = (panel:GetWidth() - PAD * 2 - GAP) / 2
	local ready = TextButton(panel, half, ROW, READY_CHECK or L["Ready Check"], function()
		if DoReadyCheck then
			DoReadyCheck()
		end
	end)
	ready:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, y)
	local role = TextButton(panel, half, ROW, ROLE_POLL or L["Role Check"], function()
		if InitiateRolePoll then
			InitiateRolePoll()
		end
	end)
	role:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, y)
	SetTip(ready, READY_CHECK or L["Ready Check"], L["Ask the group to ready up."])
	SetTip(role, ROLE_POLL or L["Role Check"], L["Ask everyone to confirm their role."])
	self.leaderButtons[#self.leaderButtons + 1] = ready
	self.leaderButtons[#self.leaderButtons + 1] = role
	y = y - ROW - PAD

	-- Pull timer. The configured default and a cancel.
	local pull = TextButton(panel, half, ROW, PullText(), function()
		if C_PartyInfo and C_PartyInfo.DoCountdown then
			C_PartyInfo.DoCountdown(C.GroupTools.PullTime or 8)
		end
	end)
	pull:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, y)
	self.PullButton = pull
	local cancel = TextButton(panel, half, ROW, CANCEL or L["Cancel"], function()
		if C_PartyInfo and C_PartyInfo.DoCountdown then
			C_PartyInfo.DoCountdown(0)
		end
	end)
	cancel:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, y)
	SetTip(pull, L["Pull Timer"], L["Start an on-screen countdown for the group."])
	SetTip(cancel, CANCEL or L["Cancel"], L["Cancel a running pull timer."])
	self.leaderButtons[#self.leaderButtons + 1] = pull
	self.leaderButtons[#self.leaderButtons + 1] = cancel
	y = y - ROW - PAD

	-- Quick pull presets for common timers.
	local presets = { 3, 5, 8, 10 }
	local pw = (panel:GetWidth() - PAD * 2 - (#presets - 1) * GAP) / #presets
	local px = PAD
	for _, sec in ipairs(presets) do
		local preset = TextButton(panel, pw, ROW, tostring(sec), function()
			if C_PartyInfo and C_PartyInfo.DoCountdown then
				C_PartyInfo.DoCountdown(sec)
			end
		end)
		preset:SetPoint("TOPLEFT", panel, "TOPLEFT", px, y)
		SetTip(preset, sec .. "s " .. L["Pull"], L["Start a countdown of this length."])
		self.leaderButtons[#self.leaderButtons + 1] = preset
		px = px + pw + GAP
	end
	y = y - ROW - PAD

	-- Battle rez charges, the one raid number worth having in front of you, on a
	-- client that has the shared charge pool at all.
	if self:BuildCombatRes(panel, y) then
		y = y - ICON - PAD
	end

	-- World marker bar. Secure worldmarker action, left places, right clears.
	local wmLabel = panel:CreateFontString(nil, "OVERLAY")
	K.SetFont(wmLabel, 11, K.FontOutlineStyle())
	wmLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, y)
	wmLabel:SetText(L["World Markers"])
	wmLabel:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	y = y - 14

	local x = PAD
	for i = 1, 8 do
		local button = IconButton(panel, ICON, i, true)
		button:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
		-- Both edges, because the secure handler acts on the down edge when the
		-- ActionButtonUseKeyDown cvar is on and on the up edge when it is off.
		button:RegisterForClicks("AnyUp", "AnyDown")
		-- Secure worldmarker action. Left toggles the ground marker, right clears it.
		-- The ground flare is NOT numbered the same way as the raid target icon, so
		-- placing marker i under icon i drops a different colour than the button
		-- shows. Blizzard keeps the translation in WORLD_RAID_MARKER_ORDER and its
		-- own raid manager runs every click through it, so use that same table.
		button:SetAttribute("marker", WorldMarkerFor(i))
		button:SetAttribute("type1", "worldmarker")
		button:SetAttribute("action1", "toggle")
		button:SetAttribute("type2", "worldmarker")
		button:SetAttribute("action2", "clear")
		SetTip(button, MARK_NAME[i], L["Left-click places the marker at your cursor, right-click clears it."])
		x = x + ICON + GAP
	end
	local wmClear = IconButton(panel, ICON, 0, true)
	wmClear:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
	wmClear:RegisterForClicks("AnyUp", "AnyDown")
	-- No marker on the clear action clears every ground marker.
	wmClear:SetAttribute("type1", "worldmarker")
	wmClear:SetAttribute("action1", "clear")
	SetTip(wmClear, L["Clear Markers"], L["Clear every ground marker."])
	y = y - ICON - PAD

	-- Target icon bar. Mark the current target, or clear it.
	local tiLabel = panel:CreateFontString(nil, "OVERLAY")
	K.SetFont(tiLabel, 11, K.FontOutlineStyle())
	tiLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, y)
	tiLabel:SetText(L["Target Icons"])
	tiLabel:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	y = y - 14

	x = PAD
	for i = 1, 8 do
		local button = IconButton(panel, ICON, i, true)
		button:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
		button:RegisterForClicks("AnyUp", "AnyDown")
		-- Secure raidtarget action. Toggle mark i on the current target.
		button:SetAttribute("unit", "target")
		button:SetAttribute("type1", "raidtarget")
		button:SetAttribute("marker", i)
		SetTip(button, MARK_NAME[i], L["Mark your current target."])
		x = x + ICON + GAP
	end
	local tiClear = IconButton(panel, ICON, 0, true)
	tiClear:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
	tiClear:RegisterForClicks("AnyUp", "AnyDown")
	tiClear:SetAttribute("unit", "target")
	tiClear:SetAttribute("type1", "raidtarget")
	tiClear:SetAttribute("marker", 0)
	SetTip(tiClear, L["Clear Icon"], L["Remove the mark from your target."])
	y = y - ICON - PAD

	-- Convert to raid and disband, leader only.
	local convert = TextButton(panel, half, ROW, CONVERT_TO_RAID or L["Convert to Raid"], function()
		if C_PartyInfo and C_PartyInfo.ConvertToRaid and not IsInRaid() then
			C_PartyInfo.ConvertToRaid()
		end
	end)
	convert:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, y)
	local disband = TextButton(panel, half, ROW, TEAM_DISBAND or L["Disband"], function()
		K.Confirm(L["Disband the group?"], DisbandGroup)
	end)
	disband:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, y)
	SetTip(convert, CONVERT_TO_RAID or L["Convert to Raid"], L["Turn the party into a raid."])
	SetTip(disband, TEAM_DISBAND or L["Disband"], L["Remove everyone and leave the group."])
	self.leaderButtons[#self.leaderButtons + 1] = convert
	self.leaderButtons[#self.leaderButtons + 1] = disband
	self.convertButton, self.disbandButton = convert, disband
	y = y - ROW - PAD

	-- Role summary along the bottom of the panel too, so it stays visible while the
	-- panel is open (the bar under the tab is hidden then).
	local roleContainer = CreateFrame("Frame", nil, panel)
	roleContainer:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
	roleContainer:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, y)
	roleContainer:SetHeight(ROW)
	self.PanelRoleWidgets = self:BuildRoleWidgets(roleContainer)
	y = y - ROW

	panel:SetHeight(-y + PAD)
	self.Panel = panel
	return panel
end

-- Battle rez charges. Every class that can combat res draws from one shared pool,
-- and Rebirth is the spell the game exposes it through, so its charges are the
-- group's charges whatever you play.
--
-- Midnight note. GetSpellCharges is flagged secret when cooldowns are restricted,
-- and only maxCharges and isActive are never secret. So the count goes out through
-- SetFormattedText, which is a C call that accepts a secret, the colour is only
-- applied when the value can actually be compared, and the recharge time is drawn
-- by a real Cooldown frame rather than by us subtracting timestamps.
--
-- On Forever, Rebirth is a plain 30 minute cooldown with no charges, so
-- GetSpellCharges gives nothing and the row would only ever be an empty band in
-- the panel. It is built, and its events heard, only when the pool is there.
local BATTLE_REZ = 20484

function Module:BuildCombatRes(panel, y)
	local getCharges = C_Spell and C_Spell.GetSpellCharges
	local pool = getCharges and getCharges(BATTLE_REZ)
	if type(pool) ~= "table" then
		return nil
	end

	local row = CreateFrame("Frame", nil, panel)
	row:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, y)
	row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, y)
	row:SetHeight(ICON)

	local holder = CreateFrame("Frame", nil, row)
	holder:SetSize(ICON, ICON)
	holder:SetPoint("LEFT")
	K.CreateGradientBackground(holder, 0.9)
	K.CreateBorder(holder)

	local icon = holder:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexture(C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(BATTLE_REZ))
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local cooldown = CreateFrame("Cooldown", nil, holder, "CooldownFrameTemplate")
	cooldown:SetAllPoints(icon)
	cooldown:SetHideCountdownNumbers(false)
	K.StyleCooldownSwipe(cooldown)

	local label = row:CreateFontString(nil, "OVERLAY")
	K.SetFont(label, 12, K.FontOutlineStyle())
	label:SetPoint("LEFT", holder, "RIGHT", 8, 0)
	label:SetText(L["Battle Rez"])
	label:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])

	local count = row:CreateFontString(nil, "OVERLAY")
	K.SetFont(count, 14, K.FontOutlineStyle())
	count:SetPoint("RIGHT", row, "RIGHT", -2, 0)

	row.Cooldown, row.Count = cooldown, count
	SetTip(holder, L["Battle Rez"], L["Combat resurrection charges the group has left, and how long until the next one."])
	self.ResRow = row
	return row
end

function Module:UpdateCombatRes()
	local row = self.ResRow
	if not row then
		return
	end

	local info = C_Spell and C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(BATTLE_REZ)
	if not info then
		-- No charge pool here, so there is nothing to report. Outside a raid this is
		-- the normal case.
		row:Hide()
		return
	end
	row:Show()

	local charges = info.currentCharges
	row.Count:SetFormattedText("%s", charges)
	if IsSecret(charges) then
		row.Count:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])
	elseif charges > 0 then
		row.Count:SetTextColor(K.Colors.jade[1], K.Colors.jade[2], K.Colors.jade[3])
	else
		row.Count:SetTextColor(K.Colors.crimson[1], K.Colors.crimson[2], K.Colors.crimson[3])
	end

	-- SetCooldown refuses secret arguments from addon code (its API doc says
	-- AllowedWhenUntainted), and the charge times can be secret in combat. Then
	-- the countdown is left off and only the charge count shows.
	local start, duration = info.cooldownStartTime, info.cooldownDuration
	if IsSecret(start) or IsSecret(duration) then
		row.Cooldown:Clear()
	else
		row.Cooldown:SetCooldown(start, duration)
	end
end

-- A centred row of the three role icons with a live tally, in any parent. Each
-- count has a fixed width so the whole group centres cleanly.
function Module:BuildRoleWidgets(parent)
	local group = CreateFrame("Frame", nil, parent)
	group:SetHeight(18)
	group:SetPoint("CENTER", parent, "CENTER", 0, 0)

	local roleData = {
		{ atlas = "icons_16x16_damage", key = "damage" },
		{ atlas = "icons_16x16_tank", key = "tank" },
		{ atlas = "icons_16x16_heal", key = "heal" },
	}
	local widgets = {}
	local x = 0
	for i, data in ipairs(roleData) do
		local roleIcon = group:CreateTexture(nil, "OVERLAY")
		roleIcon:SetSize(16, 16)
		roleIcon:SetPoint("LEFT", group, "LEFT", x, 0)
		roleIcon:SetAtlas(data.atlas)
		local count = group:CreateFontString(nil, "OVERLAY")
		K.SetFont(count, 12, K.FontOutlineStyle())
		count:SetSize(16, 16)
		count:SetJustifyH("LEFT")
		count:SetPoint("LEFT", roleIcon, "RIGHT", 3, 0)
		count:SetText("0")
		widgets[data.key] = count
		x = x + 16 + 3 + 16 + (i < #roleData and 4 or 0)
	end
	group:SetWidth(x)
	return widgets
end

-- The always-on role summary under the tab, on the same gradient strip the unit
-- frame names use, no border so it reads as a name plate.
function Module:BuildRoleBar(tab)
	local bar = CreateFrame("Frame", "KKUI_GroupToolsRoleBar", tab)
	bar:SetSize(tab:GetWidth(), 22)
	bar:SetPoint("TOP", tab, "BOTTOM", 0, -4)
	-- Our own gradient rather than the AftLevelup-ToastBG atlas, so this strip and
	-- the unit frame name strips are the same colour and alpha, set in one place.
	local shade = K.CreateTextShade(bar, "BACKGROUND")
	shade.Holder:SetAllPoints(bar)
	shade:SetColor(K.StripColor[1], K.StripColor[2], K.StripColor[3], K.GradientAlpha.strip)
	shade:Show()
	bar:Hide()

	self.RoleWidgets = self:BuildRoleWidgets(bar)
	self.RoleBar = bar
	return bar
end

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------

-- Grey the leader-only tools when the player cannot use them.
function Module:UpdateLeaderState()
	if not self.leaderButtons then
		return
	end
	local canLead, isLeader = CanLead(), IsLeader()
	for _, button in ipairs(self.leaderButtons) do
		local why
		if button == self.disbandButton then
			-- An assistant cannot disband.
			why = not isLeader and L["Only the group leader can do this."] or nil
		elseif not canLead then
			why = L["Only the group leader or an assistant can do this."]
		elseif button == self.convertButton and IsInRaid() then
			why = L["The group is already a raid."]
		end
		local on = not why
		button.KKUI_Why = why
		button:SetEnabled(on)
		local c = on and K.Colors.text or K.Colors.disabled
		button.Text:SetTextColor(c[1], c[2], c[3])
	end
end

-- Count the assigned roles across the group, including the player.
function Module:UpdateRoleCount()
	if not self.RoleWidgets then
		return
	end
	local tanks, heals, damage = 0, 0, 0
	-- raid1..raidN already include the player. A party is the player plus
	-- party1..party(N-1). Solo still counts the player.
	local raid = IsInRaid()
	local prefix = raid and "raid" or "party"
	local first = raid and 1 or 0
	local last = raid and GetNumGroupMembers() or math.max(GetNumGroupMembers() - 1, 0)
	for i = first, last do
		local unit = i == 0 and "player" or (prefix .. i)
		-- UnitGroupRolesAssigned is secret when that member's identity is
		-- restricted, and a secret cannot be compared, so an unreadable member is
		-- left out of the tally rather than throwing.
		local role = UnitGroupRolesAssigned(unit)
		if IsSecret(role) then
			role = nil
		end
		if role == "TANK" then
			tanks = tanks + 1
		elseif role == "HEALER" then
			heals = heals + 1
		elseif role == "DAMAGER" then
			damage = damage + 1
		end
	end
	for _, widgets in ipairs({ self.RoleWidgets, self.PanelRoleWidgets }) do
		if widgets then
			widgets.tank:SetText(tanks)
			widgets.heal:SetText(heals)
			widgets.damage:SetText(damage)
		end
	end
end

-- Panel holds secure marker buttons, so showing or hiding it is blocked in
-- combat, either way round. A hide the roster asked for is deferred to when the
-- fight ends. Returns whether the panel changed.
function Module:SetPanelShown(show)
	if not self.Panel then
		return false
	end
	if InCombatLockdown() then
		if not show then
			-- UpdateVisibility runs again once combat ends and calls back here.
			K.DeferCombat("GroupToolsVisibility", function()
				Module:UpdateVisibility()
			end)
		end
		return false
	end
	self.Panel:SetShown(show)
	return true
end

-- Show the tab only in a group, and refresh the tools while it is up.
function Module:UpdateVisibility()
	if not self.Tab then
		return
	end

	local inGroup = IsInGroup()

	-- The leader greying and the role counts touch plain buttons and font strings,
	-- so they stay live during a fight.
	if inGroup then
		self:UpdateLeaderState()
		self:UpdateRoleCount()
		self:UpdateCombatRes()
	end

	-- The panel carries secure world marker buttons, and that makes showing or
	-- hiding anything above them protected too, the tab included. GROUP_ROSTER_UPDATE
	-- fires plenty mid fight (someone joining, leaving, or being replaced), so any
	-- visibility change has to wait for combat to drop or the client blocks it
	-- (GitHub #148).
	if InCombatLockdown() then
		K.DeferCombat("GroupToolsVisibility", function()
			Module:UpdateVisibility()
		end)
		return
	end

	if inGroup then
		self.Tab:Show()
		-- Role bar is up whenever the panel is closed.
		if self.RoleBar then
			self.RoleBar:SetShown(not (self.Panel and self.Panel:IsShown()))
		end
	else
		self.Tab:Hide()
		if self.RoleBar then
			self.RoleBar:Hide()
		end
		self:SetPanelShown(false)
	end
end

-- ---------------------------------------------------------------------------
-- Enable
-- ---------------------------------------------------------------------------

function Module:OnEnable()
	if not C.GroupTools.Enable then
		return
	end

	-- The tab. A small labelled button that folds the panel out. Movable, and shown
	-- only in a group.
	local tab = CreateFrame("Button", "KKUI_GroupToolsTab", UIParent)
	tab:SetSize(120, 24)
	tab.Text = tab:CreateFontString(nil, "OVERLAY")
	K.SetFont(tab.Text, 12, K.FontOutlineStyle())
	tab.Text:SetPoint("CENTER")
	tab.Text:SetText(L["Group Tools"])
	-- Longer in other languages.
	local tabWidth = math.max(120, math.ceil(tab.Text:GetStringWidth() or 0) + 16)
	tab:SetWidth(tabWidth)
	tab:SetFontString(tab.Text)
	K.SkinButton(tab)
	tab:Hide()
	self.Tab = tab

	K.CreateMover(tab, "GroupTools", L["Group Tools"], { "TOP", UIParent, "TOP", 0, -26 }, tabWidth, 24)

	self:BuildRoleBar(tab)
	self:BuildPanel(tab)
	tab:SetScript("OnClick", function()
		-- The secure marker buttons cannot be shown or hidden mid fight, so the
		-- panel stays as it is until combat ends.
		if InCombatLockdown() then
			if UIErrorsFrame and ERR_NOT_IN_COMBAT then
				UIErrorsFrame:AddExternalErrorMessage(ERR_NOT_IN_COMBAT)
			end
			return
		end
		-- The role summary and the full panel swap, opening the panel hides the role
		-- bar, closing it brings the role bar back.
		local openPanel = not self.Panel:IsShown()
		if self:SetPanelShown(openPanel) and self.RoleBar then
			self.RoleBar:SetShown(not openPanel)
		end
	end)

	self:RegisterEvent("GROUP_ROSTER_UPDATE", "UpdateVisibility")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "UpdateVisibility")
	self:RegisterEvent("PARTY_LEADER_CHANGED", "UpdateVisibility")
	self:RegisterEvent("PLAYER_ROLES_ASSIGNED", "UpdateRoleCount")
	-- The spell events fire on every global cooldown, and the res row they feed
	-- sits inside the panel, so they are only heard while the panel is open, and
	-- not at all when there is no row.
	if self.ResRow then
		self.Panel:HookScript("OnShow", function()
			Module:RegisterEvent("SPELL_UPDATE_CHARGES", "UpdateCombatRes")
			Module:RegisterEvent("SPELL_UPDATE_COOLDOWN", "UpdateCombatRes")
			Module:UpdateCombatRes()
		end)
		self.Panel:HookScript("OnHide", function()
			Module:UnregisterEvent("SPELL_UPDATE_CHARGES", "UpdateCombatRes")
			Module:UnregisterEvent("SPELL_UPDATE_COOLDOWN", "UpdateCombatRes")
		end)
		self:RegisterEvent("ENCOUNTER_START", "UpdateCombatRes")
		self:RegisterEvent("ENCOUNTER_END", "UpdateCombatRes")
	end
	self:UpdateVisibility()
end
