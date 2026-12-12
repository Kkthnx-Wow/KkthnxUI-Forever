--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Core.lua
	Purpose:
		UnitFrames module entry point. Owns the shared constants, the stacking
		helpers every element builder uses, and the spawn pass. The look of an
		individual unit lives in Units/, and reusable element builders live in
		Elements/.

		Geometry follows the original KkthnxUI: health and power are two separate
		bordered bars stacked with a gap, so a unit's outer height is
		Height + GAP + PowerHeight. Widgets that sit above the frame (name, class
		power, debuffs) and below it (buffs, castbar) are pushed onto two stacks
		so each builder only needs to know "put me next", not absolute offsets.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("UnitFrames")
Module.enableAfterCombat = true

local oUF = K.oUF

local CreateFrame = CreateFrame
local ipairs = ipairs
local pairs = pairs
local max = math.max
local min = math.min
local ceil = math.ceil
local floor = math.floor
local tostring = tostring
local wipe = wipe
local IsSecret = K.IsSecret

local MAX_BOSS_FRAMES = MAX_BOSS_FRAMES or 8

-- Gap between every detached box. Shared with the element builders.
Module.GAP = 6

-- Element builder registry, filled by the files under Elements/.
Module.Build = {}

-- Style functions, filled by the files under Units/. The key is also the oUF
-- style name so a spawn only needs to name the style it wants.
Module.Styles = {}

-- Live frames by config key, so the config GUI and other modules can reach them.
Module.frames = {}

-- Every styled frame, including header children. Settings that apply live walk
-- this rather than `frames`, which only holds the standalone units.
Module.all = {}

-- ---------------------------------------------------------------------------
-- Shared helpers
-- ---------------------------------------------------------------------------

function Module.Texture()
	return K.GetTexture(C.Unitframe.Texture)
end

-- Outer height of a unit. Health, the gap, and the power bar when it has one.
-- Effective power bar height for a unit config, zero when the user has hidden the
-- power bar (ShowPower off), otherwise the configured height. One source of truth
-- so the frame size and the power builder always agree.
function Module.PowerHeight(cfg)
	if cfg.ShowPower == false then
		return 0
	end
	return cfg.PowerHeight or 0
end

function Module.TotalHeight(cfg, gap)
	local power = Module.PowerHeight(cfg)
	if power <= 0 then
		return cfg.Height
	end
	return cfg.Height + (gap or Module.GAP) + power
end

-- Push a widget onto the upward stack above the frame. Each widget spans the
-- frame width, which also gives aura groups the room they need to wrap.
function Module.StackUp(self, region, height)
	local anchor = self.__stackUp or self.Health or self
	region:SetHeight(height)
	region:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, Module.GAP)
	region:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, Module.GAP)
	self.__stackUp = region
	return region
end

-- Push a widget onto the downward stack below the frame.
function Module.StackDown(self, region, height)
	local anchor = self.__stackDown or self.Power or self.Health or self
	region:SetHeight(height)
	region:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -Module.GAP)
	region:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -Module.GAP)
	self.__stackDown = region
	return region
end

-- Standard mouse wiring for a unit frame or a header child. `style` also lands
-- on the frame as `mystyle`, which some oUF elements read to decide whether to
-- stand down the Blizzard equivalent.
-- Blizzard's UnitFrame_OnEnter feeds self.unit straight into GameTooltip:SetUnit,
-- which errors when the unit is nil (an unassigned group slot, a frame mid-setup).
-- Guard it so hovering such a frame never throws.
-- Group frames are secure header children, and the unit they carry comes from a
-- secure attribute. A tooltip filled from that token hands the same secret token
-- back from GameTooltip:GetUnit, so everything that enriches the unit tooltip has
-- to give up on a party or raid frame in restricted content. The same unit under
-- its plain "party3" or "raid12" name has no such origin, so the tooltip is built
-- from that instead, matched by GUID.
local function CleanToken(unit)
	local guid = UnitGUID(unit)
	if not guid or IsSecret(guid) then
		return unit
	end
	if UnitGUID("player") == guid then
		return "player"
	end
	local prefix, count
	if IsInRaid() then
		prefix, count = "raid", GetNumGroupMembers()
	else
		prefix, count = "party", GetNumSubgroupMembers()
	end
	for i = 1, count do
		local token = prefix .. i
		local other = UnitGUID(token)
		if other and not IsSecret(other) and other == guid then
			return token
		end
	end
	return unit
end

-- Every frame builds its own tooltip rather than going through Blizzard's
-- UnitFrame_OnEnter. That keeps the right click hint ours, in the palette's
-- info colour, and left off entirely when the option says so, without
-- touching any Blizzard code. The tooltip refreshes through UpdateTooltip
-- while the cursor stays, the same way the stock one does.
local function ShowUnitTooltip(self)
	local unit = self.unit
	if not (unit and UnitExists(unit)) then
		self.UpdateTooltip = nil
		return
	end
	GameTooltip_SetDefaultAnchor(GameTooltip, self)
	if GameTooltip:SetUnit(CleanToken(unit), self.hideStatusOnTooltip) then
		if C.Tooltip.UnitFrameHint then
			GameTooltip_AddBlankLineToTooltip(GameTooltip)
			local info = K.Colors.info
			GameTooltip:AddLine(UNIT_POPUP_RIGHT_CLICK, info[1], info[2], info[3], true)
		end
		GameTooltip:Show()
		self.UpdateTooltip = ShowUnitTooltip
	else
		self.UpdateTooltip = nil
	end
end

local function SafeOnEnter(self)
	if not (self.unit and UnitExists(self.unit)) then
		return
	end
	ShowUnitTooltip(self)
end

function Module.EnableInteraction(self, style)
	self.mystyle = style
	self:RegisterForClicks("AnyUp")
	-- Group header buttons come with the secure enter and leave handlers that run
	-- click casting hover snippets. Replacing them would drop those, so hook.
	if self:GetScript("OnEnter") then
		self:HookScript("OnEnter", SafeOnEnter)
	else
		self:SetScript("OnEnter", SafeOnEnter)
	end
	if self:GetScript("OnLeave") then
		self:HookScript("OnLeave", UnitFrame_OnLeave)
	else
		self:SetScript("OnLeave", UnitFrame_OnLeave)
	end

	Module.all[#Module.all + 1] = self
end

-- ---------------------------------------------------------------------------
-- Spawn table
-- ---------------------------------------------------------------------------
-- Default anchors match the original KkthnxUI so an upgrade lands in the same
-- place. Anchor targets given as strings resolve to a frame spawned earlier.
-- The companion frames drop 25 below their owner, the 6 gap plus the 19 their
-- name strip stands above the health bar, so the name clears the frame above.

Module.UnitDefs = {
	{ unit = "player", key = "Player", style = "Player", mover = "PlayerFrame", point = { "BOTTOM", "UIParent", "BOTTOM", -260, 320 } },
	{ unit = "target", key = "Target", style = "Target", mover = "TargetFrame", point = { "BOTTOM", "UIParent", "BOTTOM", 260, 320 } },
	{ unit = "targettarget", key = "TargetOfTarget", style = "Small", mover = "TargetOfTargetFrame", point = { "TOPLEFT", "Target", "BOTTOMRIGHT", 6, -25 }, portraitShift = 1 },
	{ unit = "pet", key = "Pet", style = "Small", mover = "PetFrame", point = { "TOPRIGHT", "Player", "BOTTOMLEFT", -6, -25 }, portraitShift = -1 },
	{ unit = "focus", key = "Focus", style = "Focus", mover = "FocusFrame", point = { "BOTTOMRIGHT", "Player", "TOPLEFT", -60, 200 } },
	{ unit = "focustarget", key = "FocusTarget", style = "Small", mover = "FocusTargetFrame", point = { "TOPLEFT", "Focus", "BOTTOMRIGHT", 6, -25 }, portraitShift = 1 },
}

-- Resolve an anchor token to a real frame.
function Module:ResolveAnchor(token)
	if token == "UIParent" or not token then
		return UIParent
	end
	local frame = self.frames[token]
	return frame or UIParent
end

-- ---------------------------------------------------------------------------
-- Spawning
-- ---------------------------------------------------------------------------

function Module:SpawnUnit(def)
	local cfg = C.Unitframe[def.key]
	if not cfg or not cfg.Enable then
		return
	end

	oUF:SetActiveStyle("KkthnxUI_" .. def.style)

	local frame = oUF:Spawn(def.unit, "KKUI_" .. def.key)
	frame:SetSize(cfg.Width, Module.TotalHeight(cfg))
	-- oUF only polls these units twice a second, so a new target or focus would
	-- show the old one's target for up to half a second. oUF ignores event
	-- registrations on its polled frames, so a plain frame listens instead.
	local refreshEvent = (def.unit == "targettarget" and "PLAYER_TARGET_CHANGED") or (def.unit == "focustarget" and "PLAYER_FOCUS_CHANGED")
	if refreshEvent then
		local refresh = CreateFrame("Frame")
		refresh:RegisterEvent(refreshEvent)
		refresh:SetScript("OnEvent", function(_, event)
			frame:UpdateAllElements(event)
		end)
	end

	local point = def.point
	local x = point[4]
	-- The companion frames carry their portrait on the side facing their parent.
	-- Step them out by that portrait's width, so the portrait sits under the
	-- parent's portrait and clear of the aura rows below the parent's bar.
	if def.portraitShift and frame.PortraitHolder then
		x = x + def.portraitShift * (Module.GAP + frame:GetHeight())
	end
	-- The key is one word (FocusTarget). Spaced out it reads as a name on the mover.
	K.CreateMover(frame, def.mover, (def.key:gsub("(%l)(%u)", "%1 %2")), {
		point[1], self:ResolveAnchor(point[2]), point[3], x, point[5],
	}, frame:GetWidth(), frame:GetHeight())

	self.frames[def.key] = frame
	self[def.key] = frame

	-- The portrait box spans the full frame height and wants to be square, which
	-- we can only do once the real height is known.
	if frame.PortraitHolder then
		frame.PortraitHolder:SetWidth(frame:GetHeight())
	end

	return frame
end

-- How far a stacked frame reaches above itself: its name and level strips and,
-- when on, the castbar over them. Spacing is the gap left clear above that, so
-- the stacked frames keep the same gap whatever the font draws at.
function Module.TopReach(cfg, castbarHeight, nameSize)
	local reach = Module.StripLift(nameSize or 11)
	if C.Unitframe.Portrait and cfg.Portrait and not Module.PortraitOverlay(Module.UnitPortraitStyle(cfg)) then
		reach = max(reach, Module.StripLift(12))
	end
	-- The castbar sits on the name row, so it only adds what it stands above the
	-- strips, not its whole height.
	if castbarHeight and cfg.Castbar and C.Unitframe.Castbar.Enable then
		reach = max(reach, Module.GAP + castbarHeight)
	end
	return reach
end

function Module:SpawnBoss()
	local cfg = C.Unitframe.Boss
	if not cfg or not cfg.Enable then
		return
	end

	oUF:SetActiveStyle("KkthnxUI_Boss")

	local height = Module.TotalHeight(cfg)
	local reach = Module.TopReach(cfg, 18)
	local step = cfg.Spacing + reach
	-- The mover takes in the strips and castbar above the first frame too.
	local holder = CreateFrame("Frame", "KKUI_BossHolder", UIParent)
	holder:SetSize(cfg.Width, reach + height * MAX_BOSS_FRAMES + step * (MAX_BOSS_FRAMES - 1))
	K.CreateMover(holder, "BossFrames", "Boss Frames", { "BOTTOMRIGHT", UIParent, "RIGHT", -560, 140 }, holder:GetWidth(), holder:GetHeight())

	self.Boss = {}
	for i = 1, MAX_BOSS_FRAMES do
		local frame = oUF:Spawn("boss" .. i, "KKUI_Boss" .. i)
		frame:SetSize(cfg.Width, height)
		if i == 1 then
			frame:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -reach)
		else
			frame:SetPoint("TOPRIGHT", self.Boss[i - 1], "BOTTOMRIGHT", 0, -step)
		end
		self.Boss[i] = frame
	end
end

-- Enemy frames for arena1 to arena5, battleground flag carriers and arena
-- opponents. Spawning them is what makes oUF retire the game's own ones.
local MAX_ARENA_FRAMES = 5

function Module:SpawnArena()
	local cfg = C.Unitframe.Arena
	if not cfg or not cfg.Enable then
		return
	end

	oUF:SetActiveStyle("KkthnxUI_Arena")

	local height = Module.TotalHeight(cfg)
	local reach = Module.TopReach(cfg, 18)
	local step = cfg.Spacing + reach
	local holder = CreateFrame("Frame", "KKUI_ArenaHolder", UIParent)
	holder:SetSize(cfg.Width, reach + height * MAX_ARENA_FRAMES + step * (MAX_ARENA_FRAMES - 1))
	K.CreateMover(holder, "ArenaFrames", "Arena Frames", { "TOPRIGHT", UIParent, "RIGHT", -320, 260 }, holder:GetWidth(), holder:GetHeight())

	self.Arena = {}
	for i = 1, MAX_ARENA_FRAMES do
		local frame = oUF:Spawn("arena" .. i, "KKUI_Arena" .. i)
		frame:SetSize(cfg.Width, height)
		if i == 1 then
			frame:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -reach)
		else
			frame:SetPoint("TOPRIGHT", self.Arena[i - 1], "BOTTOMRIGHT", 0, -step)
		end
		self.Arena[i] = frame
	end
end

-- Group headers. The child size has to be baked into the secure init snippet
-- because a header configures its children inside the restricted environment.
local function InitialConfig(width, height)
	return ([[
		self:SetWidth(%d)
		self:SetHeight(%d)
	]]):format(width, height)
end

-- A header makes its buttons only when it first needs them, and a button made in
-- combat runs the style with protected calls blocked. Build them all now from a
-- negative starting index, then go back to the real one. The header only lays
-- out while visible, so it is shown for the moment and its state put back.
-- Call after the visibility driver and after any size was read for a mover.
function Module.PrecreateButtons(header, count)
	if InCombatLockdown() then
		K.DeferCombat(header, function()
			Module.PrecreateButtons(header, count)
		end)
		return
	end
	-- Test mode drives startingIndex itself and puts it back on exit.
	if header.__cfgSaved then
		return
	end
	local shown = header:IsShown()
	header:Show()
	header:SetAttribute("startingIndex", 1 - count)
	header:SetAttribute("startingIndex", 1)
	if not shown then
		header:Hide()
	end
end

function Module:SpawnParty()
	local cfg = C.Unitframe.Party
	if not cfg or not cfg.Enable then
		return
	end

	-- Two party looks to pick from, the standard party style, or the raid frames used
	-- as a party (five compact healing frames). The raid look routes the party header
	-- through the raid style and borrows the raid sizes, so it matches the real raid.
	local useRaid = cfg.RaidStyle
	oUF:SetActiveStyle(useRaid and "KkthnxUI_Raid" or "KkthnxUI_Party")

	local width, height
	if useRaid then
		local rc = C.Unitframe.Raid
		local rmode = rc.PowerMode or "All"
		local rpower = (rmode ~= "None") and (rc.PowerHeight or 0) or 0
		local rgap = rpower > 0 and (rc.PowerGap or 6) or 0
		width = rc.Width
		height = rc.Height + rgap + rpower
	else
		width = cfg.Width
		height = Module.TotalHeight(cfg)
	end
	-- SpawnHeader is (name, template, ...attributes). The full column recipe
	-- (maxColumns / unitsPerColumn / groupBy / sortMethod) is what a secure group
	-- header needs to actually lay out and show its children.
	-- The show* attributes only mark which unit kinds are eligible, a visibility
	-- state driver decides when the whole header is shown, mirroring the resource
	-- addons. That keeps party and raid from ever fighting over the same members.
	-- Party frames sit further apart than the raid so the debuff row beside each
	-- has room to breathe.
	-- Raid-as-party sits tight like the raid. The standard party spreads out so the
	-- debuff row beside each frame has room, and further still when the castbar is on
	-- so the bar above one frame never reaches the frame above it.
	-- The spacing setting is the visible gap between frames. The standard party adds
	-- what hangs above each frame, its name and level strips and the castbar.
	local partySpacing
	if useRaid then
		partySpacing = C.Unitframe.Raid.Spacing or Module.GAP
	else
		partySpacing = (cfg.Spacing or Module.GAP) + Module.TopReach(cfg, 20)
	end
	-- Every party member is subgroup 1, so GROUP keeps plain index order. Role
	-- sorting reads UnitGroupRolesAssigned through the header, and the header
	-- re-sorts itself on GROUP_ROSTER_UPDATE when roles change. NONE is listed
	-- so unassigned members land last in a fixed spot.
	local partyGroupBy = cfg.SortByRole and "ASSIGNEDROLE" or "GROUP"
	local partyGroupingOrder = cfg.SortByRole and "TANK,HEALER,DAMAGER,NONE" or "1,2,3,4,5,6,7,8"
	local header = oUF:SpawnHeader("KKUI_Party", nil,
		"showPlayer", cfg.ShowPlayer ~= false,
		"showSolo", cfg.ShowSolo,
		"showParty", true,
		"showRaid", true,
		"xOffset", 0,
		"yOffset", -partySpacing,
		"point", "TOP",
		"groupBy", partyGroupBy,
		"groupingOrder", partyGroupingOrder,
		"sortMethod", "INDEX",
		"maxColumns", 1,
		"unitsPerColumn", 5,
		"columnSpacing", partySpacing,
		"columnAnchorPoint", "LEFT",
		"oUF-initialConfigFunction", InitialConfig(width, height))

	header:SetSize(width, height * 5 + partySpacing * 4)

	-- The portrait hangs off the left of each frame, so the visible block reaches
	-- further left than the header does. Make the mover cover that extra width and
	-- sit the header inside it, so the mover edge matches the real left edge. That
	-- way the default and any drag place the whole block, portrait included, the
	-- right distance from the screen edge instead of pushing the portrait off it.
	-- The shared Show Portrait gates every portrait, so with it off the party draws
	-- none and the mover must not keep room for one.
	local hasPortrait = C.Unitframe.Portrait and cfg.Portrait and not Module.PortraitOverlay(Module.UnitPortraitStyle(cfg))
	local portraitExtent = (not useRaid) and hasPortrait and (Module.GAP + Module.TotalHeight(cfg)) or 0
	K.CreateMover(header, "PartyFrames", "Party", { "TOPLEFT", UIParent, "TOPLEFT", 4, -300 }, width + portraitExtent, header:GetHeight())
	if portraitExtent > 0 then
		header:ClearAllPoints()
		header:SetPoint("TOPLEFT", header.KKUI_Mover, "TOPLEFT", portraitExtent, 0)
	end

	-- Show in a party but stand down inside a raid, where the raid header takes
	-- over. Optionally stay up while solo for positioning.
	local visibility = "[group:party,nogroup:raid] show; hide"
	if cfg.ShowSolo then
		visibility = "[nogroup] show; " .. visibility
	end
	RegisterStateDriver(header, "visibility", visibility)

	-- Config mode shows five phantom frames from this starting index (player + four).
	header.__testStart = -4
	self.Party = header
	Module.PrecreateButtons(header, 5)

	if cfg.ShowPets then
		self:SpawnPartyPets(cfg, width, visibility, header.KKUI_Mover or header)
	end
	if cfg.ShowTargets then
		-- Only the health bar, the top of each party row, gets a target beside it.
		local barHeight = useRaid and C.Unitframe.Raid.Height or cfg.Height
		self:SpawnPartyTargets(cfg, width, height, barHeight, partySpacing, partyGroupBy, partyGroupingOrder, visibility, header.KKUI_Mover or header, useRaid)
	end
end

-- Target frames for the party, one bar beside each member's row with their own
-- mover. The header copies the party header's roster and sort attributes, so the
-- same member lands in the same row in both, and each bar steps down by the
-- party's own row height so it stays level with its member. A member with no
-- target leaves the row empty.
function Module:SpawnPartyTargets(cfg, partyWidth, partyHeight, barHeight, partySpacing, groupBy, groupingOrder, visibility, partyBlock, useRaid)
	oUF:SetActiveStyle("KkthnxUI_PartyTarget")

	local width = max(60, floor(partyWidth * 0.6))
	local height = min(barHeight, partyHeight)
	-- The gap below one bar that brings the next to the next party row.
	local gap = partyHeight + partySpacing - height
	-- unitsuffix makes each child show its member's target (party1 -> party1target,
	-- player -> playertarget, the same unit as target), the way the game's secure
	-- buttons resolve units.
	local header = oUF:SpawnHeader("KKUI_PartyTargets", nil,
		"showPlayer", cfg.ShowPlayer ~= false,
		"showSolo", cfg.ShowSolo,
		"showParty", true,
		"showRaid", true,
		"xOffset", 0,
		"yOffset", -gap,
		"point", "TOP",
		"groupBy", groupBy,
		"groupingOrder", groupingOrder,
		"sortMethod", "INDEX",
		"maxColumns", 1,
		"unitsPerColumn", 5,
		"columnSpacing", gap,
		"columnAnchorPoint", "LEFT",
		"oUF-initialConfigFunction", InitialConfig(width, height) .. [[
		self:SetAttribute("unitsuffix", "target")
	]])

	header:SetSize(width, height * 5 + gap * 4)
	-- Past the party's debuff row when it has one (three icons as tall as the
	-- health bar, a gap before and between them), so the two never overlap.
	local offset = Module.GAP
	if cfg.Debuffs and not useRaid then
		offset = offset + Module.GAP + 3 * cfg.Height + 2 * Module.GAP
	end
	K.CreateMover(header, "PartyTargetFrames", "Party Targets", { "TOPLEFT", partyBlock, "TOPRIGHT", offset, 0 }, width, header:GetHeight())
	RegisterStateDriver(header, "visibility", visibility)

	header.__testStart = -4
	self.PartyTargets = header
	Module.PrecreateButtons(header, 5)
end

-- Pet frames for the party, one column below the party block with their own
-- mover. The pet header walks the same roster as the party header, so the same
-- visibility keeps the two in step.
local PET_HEIGHT = 18

function Module:SpawnPartyPets(cfg, partyWidth, visibility, partyBlock)
	oUF:SetActiveStyle("KkthnxUI_PartyPet")

	local width = max(60, floor(partyWidth * 0.6))
	local gap = Module.GAP
	local header = oUF:SpawnHeader("KKUI_PartyPets", "SecurePartyPetHeaderTemplate",
		"showPlayer", cfg.ShowPlayer ~= false,
		"showSolo", cfg.ShowSolo,
		"showParty", true,
		"showRaid", false,
		"xOffset", 0,
		"yOffset", -gap,
		"point", "TOP",
		"sortMethod", "INDEX",
		"maxColumns", 1,
		"unitsPerColumn", 5,
		"columnSpacing", gap,
		"columnAnchorPoint", "LEFT",
		"oUF-initialConfigFunction", InitialConfig(width, PET_HEIGHT))

	header:SetSize(width, PET_HEIGHT * 5 + gap * 4)
	K.CreateMover(header, "PartyPetFrames", "Party Pets", { "TOPLEFT", partyBlock, "BOTTOMLEFT", 0, -24 }, width, header:GetHeight())
	RegisterStateDriver(header, "visibility", visibility)

	header.__testStart = -4
	self.PartyPets = header
	Module.PrecreateButtons(header, 5)
end

-- The corner a raid grid grows from, for its orientation entry.
function Module.RaidAnchorCorner(orient)
	return (orient.down and "TOP" or "BOTTOM") .. (orient.column == "LEFT" and "LEFT" or "RIGHT")
end

function Module:SpawnRaid()
	local cfg = C.Unitframe.Raid
	if not cfg or not cfg.Enable then
		return
	end

	oUF:SetActiveStyle("KkthnxUI_Raid")

	-- Child height is health + gap + power. Mana mode reserves the power slot so
	-- every frame stays the same size, non-mana members just fill it with health.
	local mode = cfg.PowerMode or "All"
	local powerHeight = (mode ~= "None") and (cfg.PowerHeight or 0) or 0
	local gap = powerHeight > 0 and (cfg.PowerGap or 6) or 0
	local height = cfg.Height + gap + powerHeight
	local cols = min(cfg.GroupsPerRow, 8)

	-- How the columns are keyed. GROUP keeps raid groups together (the classic
	-- look). CLASS stacks each class. ROLE sorts by assigned role using Blizzard's
	-- ASSIGNEDROLE grouping, so tanks, then healers, then damage.
	local GROUP_ATTR = { GROUP = "GROUP", CLASS = "CLASS", ROLE = "ASSIGNEDROLE" }
	local GROUPING_ORDER = {
		GROUP = "1,2,3,4,5,6,7,8",
		CLASS = "WARRIOR,PALADIN,ROGUE,DRUID,HUNTER,MAGE,WARLOCK,PRIEST,SHAMAN",
		ROLE = "TANK,HEALER,DAMAGER",
	}
	local groupByCfg = cfg.GroupBy or "GROUP"
	local groupBy = GROUP_ATTR[groupByCfg] or "GROUP"
	local groupingOrder = GROUPING_ORDER[groupByCfg] or GROUPING_ORDER.GROUP

	-- Raid-wide sorting spreads the whole raid across GroupsPerRow columns as one
	-- sorted list. Off keeps each raid group as its own column of five. Class and
	-- role grouping have no per-group meaning, so they force raid-wide on.
	local raidWide = cfg.RaidWide or groupByCfg ~= "GROUP"

	-- Growth. Which corner the grid builds from. All four keep vertical columns, so
	-- only the anchor point, the column direction, and the vertical step change.
	local ORIENT = {
		DOWN_RIGHT = { point = "TOP", column = "LEFT", down = true },
		DOWN_LEFT = { point = "TOP", column = "RIGHT", down = true },
		UP_RIGHT = { point = "BOTTOM", column = "LEFT", down = false },
		UP_LEFT = { point = "BOTTOM", column = "RIGHT", down = false },
	}
	local orient = ORIENT[cfg.Orientation] or ORIENT.DOWN_RIGHT
	local spacing = cfg.Spacing or Module.GAP
	local yOffset = orient.down and -spacing or spacing

	-- Order within a column. Ascending (index order) or descending (reversed).
	local sortDir = cfg.SortDirection == "DESC" and "DESC" or "ASC"
	local sortMethod = cfg.SortBy == "NAME" and "NAME" or "INDEX"

	if not raidWide then
		self:SpawnRaidGroups(cfg, cols, height, spacing, yOffset, orient, sortMethod, sortDir)
		return
	end

	local perColumn = ceil(40 / cols)
	local rows = perColumn

	-- Single header, the whole raid as one sorted list. Vertical layout, units
	-- stack along a column, so the per-unit offset is vertical only (xOffset 0) and
	-- columnSpacing opens the gap between columns. A non-zero xOffset here
	-- staggers every frame sideways.
	local header = oUF:SpawnHeader("KKUI_Raid", nil,
		"showPlayer", true,
		"showParty", false,
		"showRaid", true,
		"showSolo", false,
		"xOffset", 0,
		"yOffset", yOffset,
		"point", orient.point,
		"groupBy", groupBy,
		"groupingOrder", groupingOrder,
		"sortMethod", sortMethod,
		"sortDir", sortDir,
		"maxColumns", cols,
		"unitsPerColumn", perColumn,
		"columnSpacing", spacing,
		"columnAnchorPoint", orient.column,
		"oUF-initialConfigFunction", InitialConfig(cfg.Width, height))

	header:SetSize(cols * cfg.Width + (cols - 1) * spacing, height * rows + spacing * (rows - 1))
	-- The header shrinks to the members it shows, so pin it by the corner the grid
	-- grows from, or an upward or right-to-left raid drifts as people join.
	K.CreateMover(header, "RaidFrames", "Raid", { "TOPLEFT", UIParent, "TOPLEFT", 4, -180 }, header:GetWidth(), header:GetHeight(), Module.RaidAnchorCorner(orient))

	-- Only up inside a raid, the party header covers 5-man groups.
	RegisterStateDriver(header, "visibility", "[group:raid] show; hide")

	-- Config mode shows the full configured grid as phantom frames.
	header.__testStart = -(min(40, cols * perColumn) + 1)
	self.RaidHeaders = { header }
	Module.PrecreateButtons(header, min(40, cols * perColumn))
end

-- Room a group number takes beside its group, the label plus its gap.
local LABEL_ROOM = 16

-- Where group g sits in the grid of groups. Groups fill a row of `cols` group
-- columns, then start the next row. Returns the slot's left edge and its start
-- edge measured from the holder's top (growing down) or bottom (growing up).
function Module.RaidGroupSlot(g, cols, width, spacing, groupHeight, rowGap, leftToRight)
	local index = g - 1
	local col = index % cols
	local row = floor(index / cols)
	if not leftToRight then
		col = cols - 1 - col
	end
	return col * (width + spacing), row * (groupHeight + rowGap)
end

-- One secure header per raid group. A single header fills its columns five at a
-- time in roster order and never starts a new column where a group ends, so with
-- part-full groups players from two groups shared a column and the numbers above
-- them were wrong. A header per group keeps every group in its own column, in a
-- fixed spot, with open slots left open.
function Module:SpawnRaidGroups(cfg, cols, height, spacing, yOffset, orient, sortMethod, sortDir)
	local width = cfg.Width
	local labels = cfg.ShowGroupNumber
	local groupHeight = height * 5 + spacing * 4
	local labelRoom = labels and LABEL_ROOM or 0
	local rowGap = spacing + labelRoom
	local groupRows = ceil(8 / cols)
	local holderWidth = cols * width + (cols - 1) * spacing
	-- The first row's numbers get room inside the holder too, so the mover box
	-- covers them and dragging it places the whole block.
	local holderHeight = labelRoom + groupRows * groupHeight + (groupRows - 1) * rowGap
	local down = orient.point == "TOP"
	local leftToRight = orient.column == "LEFT"
	local edge = down and "TOPLEFT" or "BOTTOMLEFT"

	-- A plain frame the mover places. The headers hang inside it in a fixed grid.
	local holder = CreateFrame("Frame", "KKUI_RaidHolder", UIParent)
	holder:SetSize(holderWidth, holderHeight)
	K.CreateMover(holder, "RaidFrames", "Raid", { "TOPLEFT", UIParent, "TOPLEFT", 4, -180 }, holderWidth, holderHeight)

	local headers = {}
	for g = 1, 8 do
		local header = oUF:SpawnHeader("KKUI_RaidGroup" .. g, nil,
			"showPlayer", true,
			"showParty", false,
			"showRaid", true,
			"showSolo", false,
			"groupFilter", tostring(g),
			"xOffset", 0,
			"yOffset", yOffset,
			"point", orient.point,
			"sortMethod", sortMethod,
			"sortDir", sortDir,
			"maxColumns", 1,
			"unitsPerColumn", 5,
			"columnSpacing", spacing,
			"columnAnchorPoint", orient.column,
			"oUF-initialConfigFunction", InitialConfig(width, height))
		header:SetSize(width, groupHeight)

		local x, offset = Module.RaidGroupSlot(g, cols, width, spacing, groupHeight, rowGap, leftToRight)
		offset = offset + labelRoom
		header:ClearAllPoints()
		header:SetPoint(edge, holder, edge, x, down and -offset or offset)
		RegisterStateDriver(header, "visibility", "[group:raid] show; hide")
		-- Config mode shows the group's full five as phantom frames.
		header.__testStart = -4
		header.__raidGroup = g
		headers[g] = header
		Module.PrecreateButtons(header, 5)
	end
	self.RaidHeaders = headers

	if labels then
		self:BuildRaidGroupLabels(holder, cols, width, spacing, groupHeight, rowGap, labelRoom, down, leftToRight)
	end
end

-- The group number beside the start of each group, on the side its frames grow
-- from. Shown only for groups that have members, refreshed on roster changes.
function Module:BuildRaidGroupLabels(holder, cols, width, spacing, groupHeight, rowGap, top, down, leftToRight)
	local labels = {}
	for g = 1, 8 do
		local fs = holder:CreateFontString(nil, "OVERLAY")
		K.SetFont(fs, 12, K.FontOutlineStyle())
		fs:SetTextColor(K.Colors.info[1], K.Colors.info[2], K.Colors.info[3])
		fs:SetText(g)
		local x, offset = Module.RaidGroupSlot(g, cols, width, spacing, groupHeight, rowGap, leftToRight)
		x = x + width * 0.5
		offset = offset + top
		if down then
			fs:SetPoint("BOTTOM", holder, "TOPLEFT", x, -offset + 3)
		else
			fs:SetPoint("TOP", holder, "BOTTOMLEFT", x, offset - 3)
		end
		fs:Hide()
		labels[g] = fs
	end
	self.raidGroupLabels = labels

	self:RegisterEvent("GROUP_ROSTER_UPDATE", "UpdateRaidGroupLabels")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "UpdateRaidGroupLabels")
	self:UpdateRaidGroupLabels()
end

local occupied = {}

function Module:UpdateRaidGroupLabels()
	local labels = self.raidGroupLabels
	if not labels then
		return
	end

	wipe(occupied)
	local members = IsInRaid() and GetNumGroupMembers() or 0
	for i = 1, members do
		local _, _, subgroup = GetRaidRosterInfo(i)
		if subgroup and not IsSecret(subgroup) then
			occupied[subgroup] = true
		end
	end

	-- Test mode fills every group, so every number shows with it.
	local all = self.testMode
	for g, fs in ipairs(labels) do
		fs:SetShown(all or occupied[g] == true)
	end
end

-- ---------------------------------------------------------------------------
-- Disable the Blizzard raid / party compact frames
-- ---------------------------------------------------------------------------
-- oUF:DisableBlizzard only handles the party unit frames, not the compact raid
-- container. Its events are cut and it is parked on a hidden parent, both
-- widget calls, so nothing of Blizzard's runs from here. Out of combat only.
-- Each stock frame goes only when ours replaces it, so party frames alone leave
-- Blizzard's raid frames working in a raid, and raid frames alone leave its
-- party frames.

function Module:DisableBlizzardRaid()
	if InCombatLockdown() then
		return
	end

	local hidden = K.HiddenParent

	if C.Unitframe.Party.Enable and CompactPartyFrame then
		CompactPartyFrame:UnregisterAllEvents()
	end
	if not C.Unitframe.Raid.Enable then
		return
	end

	-- Reparent the container and manager to a hidden frame, which keeps them
	-- invisible even when Blizzard calls Show on them later. The raid profile's
	-- IsShown setting is not used: CompactRaidFrameManager_SetSetting run from
	-- here wrote container.enabled under our taint, and Blizzard reads that on
	-- every roster change before showing or hiding the protected container,
	-- which a raid roster change in combat would block.
	if CompactRaidFrameContainer then
		CompactRaidFrameContainer:UnregisterAllEvents()
		CompactRaidFrameContainer:SetParent(hidden)
	end
	if CompactRaidFrameManager then
		CompactRaidFrameManager:UnregisterAllEvents()
		CompactRaidFrameManager:SetParent(hidden)
	end
end

-- ---------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------

function Module:OnEnable()
	if not C.Unitframe.Enable then
		return
	end

	-- Apply our power/reaction palette to the oUF colour tables before any frame
	-- spawns. This runs here, not at file load, because the config table is only
	-- built at ADDON_LOADED.
	if K.ApplyUnitColors then
		K.ApplyUnitColors()
	end

	for name, style in pairs(Module.Styles) do
		oUF:RegisterStyle("KkthnxUI_" .. name, function(frame, ...)
			style(frame, ...)
			Module.FinishOverlayPortrait(frame)
		end)
	end

	-- Get the stock party/raid frames out of the way if we replace them.
	if C.Unitframe.Party.Enable or C.Unitframe.Raid.Enable then
		self:DisableBlizzardRaid()
	end

	for _, def in ipairs(Module.UnitDefs) do
		self:SpawnUnit(def)
	end

	self:SpawnBoss()
	self:SpawnArena()
	self:SpawnParty()
	self:SpawnRaid()

	K.RefreshBorderColors()
end

-- ---------------------------------------------------------------------------
-- Test / preview mode
-- ---------------------------------------------------------------------------
-- Secure group headers can only show real units, so the preview forces the
-- party and raid headers to display you (and any real group members) while
-- solo. It is enough to position and style the frames without a group. Toggling
-- is out of combat only, since it changes secure header attributes.

function Module:ToggleTest()
	if InCombatLockdown() then
		K.Print("Cannot toggle test mode in combat.")
		return
	end

	self.testMode = not self.testMode
	local on = self.testMode

	-- Force the real frames to show with the player's data (Test.lua), so what
	-- you position and judge is the actual frame and styling, not a mock.
	if on then
		self:EnterConfigMode()
		-- Forced frames point at the player with the mouse off, which leaves no
		-- usable target or party frames in a fight and cannot be undone once
		-- locked. This event fires just before the lockdown starts, so the
		-- frames can still be put back here.
		self:RegisterEvent("PLAYER_REGEN_DISABLED", "EndTestForCombat")
		K.Print("Unit frame test mode ON. Every frame is forced on with your data so you can position them.")
	else
		self:UnregisterEvent("PLAYER_REGEN_DISABLED", "EndTestForCombat")
		self:ExitConfigMode()
		K.Print("Unit frame test mode OFF.")
	end
end

function Module:EndTestForCombat()
	self:UnregisterEvent("PLAYER_REGEN_DISABLED", "EndTestForCombat")
	if self.testMode and not InCombatLockdown() then
		self.testMode = false
		self:ExitConfigMode()
		K.Print("Unit frame test mode OFF, combat started.")
	end
end
