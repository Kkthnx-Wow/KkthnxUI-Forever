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

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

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
local type = type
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

-- The unit settings that take a new value without a reload. The rest decide what
-- a frame is made of, so a change to them waits.
local LIVE_KEYS = { "Width", "Height", "PowerHeight", "PowerGap", "Spacing", "DebuffSize", "DebuffCount", "HealthText", "BigRaidHeight" }

-- One unit's settings as the frames on screen can show them: what they were
-- built with, and the live keys as they are set now. Without this a resize would
-- already make room for, say, a power bar that only comes with the next reload.
-- The frames are built from this too. Before that it is the plain settings.
function Module.Config(key)
	local live = C.Unitframe[key]
	local built = Module.built
	if not (built and built[key]) then
		return live
	end
	local cfg = built[key]
	for _, name in ipairs(LIVE_KEYS) do
		cfg[name] = live[name]
	end
	-- Height zero means no power bar at all, so going to or from it waits too.
	local atLogin = built.powerAtLogin[key] or 0
	if (atLogin <= 0) ~= ((live.PowerHeight or 0) <= 0) then
		cfg.PowerHeight = atLogin
	end
	return cfg
end

-- Keep what the frames are about to be built with.
function Module:RememberBuilt()
	local built = { powerAtLogin = {} }
	for key, value in pairs(C.Unitframe) do
		if type(value) == "table" then
			built[key] = K.DeepCopy(value)
			built.powerAtLogin[key] = value.PowerHeight
		end
	end
	self.built = built
end

-- Whether one of the live keys still has to wait for a reload at this value.
function Module:NeedsReload(key, name)
	local built = self.built
	if not built then
		return false
	end
	if name == "PowerHeight" then
		return Module.Config(key).PowerHeight ~= C.Unitframe[key].PowerHeight
	end
	-- The big raid set is only built when it is the shorter one.
	local cfg = Module.Config("Raid")
	if key ~= "Raid" or not self.RaidHeaders or not (cfg.BigRaid and cfg.BigRaidHeight) then
		return false
	end
	return (cfg.BigRaidHeight < cfg.Height) ~= (self.BigRaidHeaders ~= nil)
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

-- Raid frames size their power strip by PowerMode and their own gap. A raid
-- child is health + gap + power, and the header, the style and the raid look of
-- the party all lay out from these two numbers, so they live in one place.
function Module.RaidPowerLayout(cfg)
	local mode = cfg.PowerMode or "All"
	local powerHeight = (mode ~= "None") and (cfg.PowerHeight or 0) or 0
	local gap = powerHeight > 0 and (cfg.PowerGap or 6) or 0
	return powerHeight, gap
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
	if IsSecret(guid) or not guid then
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
		if not IsSecret(other) and other and other == guid then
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
-- Their 6 sideways is Module.GAP, the same gap the parent's portrait keeps, so
-- the companion's bars start at the parent portrait's inner edge.

Module.UnitDefs = {
	{ unit = "player", key = "Player", style = "Player", mover = "PlayerFrame", point = { "BOTTOM", "UIParent", "BOTTOM", -260, 320 } },
	{ unit = "target", key = "Target", style = "Target", mover = "TargetFrame", point = { "BOTTOM", "UIParent", "BOTTOM", 260, 320 } },
	{ unit = "targettarget", key = "TargetOfTarget", style = "Small", mover = "TargetOfTargetFrame", point = { "TOPLEFT", "Target", "BOTTOMRIGHT", 6, -25 } },
	{ unit = "pet", key = "Pet", style = "Small", mover = "PetFrame", point = { "TOPRIGHT", "Player", "BOTTOMLEFT", -6, -25 } },
	{ unit = "focus", key = "Focus", label = "Focus Frame", style = "Focus", mover = "FocusFrame", point = { "BOTTOMRIGHT", "Player", "TOPLEFT", -60, 200 } },
	{ unit = "focustarget", key = "FocusTarget", style = "Small", mover = "FocusTargetFrame", point = { "TOPLEFT", "Focus", "BOTTOMRIGHT", 6, -25 } },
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
	local cfg = Module.Config(def.key)
	if not cfg or not cfg.Enable then
		return
	end

	oUF:SetActiveStyle("KkthnxUI_" .. def.style)

	local frame = oUF:Spawn(def.unit, "KKUI_" .. def.key)
	frame:SetSize(cfg.Width, Module.TotalHeight(cfg))
	-- oUF turns this one on for party and raid units only, but it reads the frame's
	-- own unit from then on, so naming a group unit here is enough.
	if def.unit == "player" and frame.ReadyCheckIndicator then
		frame:EnableElement("ReadyCheckIndicator", "party")
	end
	-- oUF only polls these units twice a second, so a new target or focus would
	-- show the old one's target for up to half a second. oUF ignores event
	-- registrations on its polled frames, so a plain frame listens instead. It also
	-- hears that unit turn to somebody else: in dungeons the GUID is secret and the
	-- poll cannot tell a new unit from the old one.
	local refreshEvent = (def.unit == "targettarget" and "PLAYER_TARGET_CHANGED") or (def.unit == "focustarget" and "PLAYER_FOCUS_CHANGED")
	if refreshEvent then
		local refresh = CreateFrame("Frame")
		refresh:RegisterEvent(refreshEvent)
		refresh:RegisterUnitEvent("UNIT_TARGET", def.unit == "targettarget" and "target" or "focus")
		refresh:SetScript("OnEvent", function(_, event)
			frame:UpdateAllElements(event)
		end)
	end

	local point = def.point
	-- The key is one word (FocusTarget). Spaced out it reads as a name on the mover.
	-- A def can name its label instead: "Focus" alone is also the hunter's
	-- resource, and some languages translate the two differently.
	K.CreateMover(frame, def.mover, L[def.label or (def.key:gsub("(%l)(%u)", "%1 %2"))], {
		point[1], self:ResolveAnchor(point[2]), point[3], point[4], point[5],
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

-- Size and place a column of boss or arena frames in its holder. Run before any
-- frame exists for the holder's size, after the spawn, and on a change.
local function PlaceStack(stack)
	local cfg, holder, reach = Module.Config(stack.key), stack.holder, stack.reach
	local height = Module.TotalHeight(cfg)
	local step = cfg.Spacing + reach
	local total = reach + height * stack.count + step * (stack.count - 1)
	holder:SetSize(cfg.Width, total)
	if holder.KKUI_Mover then
		holder.KKUI_Mover:SetSize(cfg.Width, total)
	end
	for i, frame in ipairs(stack) do
		frame:SetSize(cfg.Width, height)
		frame:ClearAllPoints()
		if i == 1 then
			frame:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -reach)
		else
			frame:SetPoint("TOPRIGHT", stack[i - 1], "BOTTOMRIGHT", 0, -step)
		end
	end
end
Module.PlaceStack = PlaceStack

function Module:SpawnBoss()
	local cfg = Module.Config("Boss")
	if not cfg or not cfg.Enable then
		return
	end

	oUF:SetActiveStyle("KkthnxUI_Boss")

	-- The mover takes in the strips and castbar above the first frame too.
	local holder = CreateFrame("Frame", "KKUI_BossHolder", UIParent)
	self.Boss = { key = "Boss", holder = holder, reach = Module.TopReach(cfg, 18), count = MAX_BOSS_FRAMES }
	PlaceStack(self.Boss)
	K.CreateMover(holder, "BossFrames", L["Boss Frames"], { "BOTTOMRIGHT", UIParent, "RIGHT", -560, 140 }, holder:GetWidth(), holder:GetHeight())

	for i = 1, MAX_BOSS_FRAMES do
		self.Boss[i] = oUF:Spawn("boss" .. i, "KKUI_Boss" .. i)
	end
	PlaceStack(self.Boss)
end

-- Enemy frames for arena1 to arena5, battleground flag carriers and arena
-- opponents. Spawning them is what makes oUF retire the game's own ones.
local MAX_ARENA_FRAMES = 5

function Module:SpawnArena()
	local cfg = Module.Config("Arena")
	if not cfg or not cfg.Enable then
		return
	end

	oUF:SetActiveStyle("KkthnxUI_Arena")

	local holder = CreateFrame("Frame", "KKUI_ArenaHolder", UIParent)
	self.Arena = { key = "Arena", holder = holder, reach = Module.TopReach(cfg, 18), count = MAX_ARENA_FRAMES }
	PlaceStack(self.Arena)
	K.CreateMover(holder, "ArenaFrames", L["Arena Frames"], { "TOPRIGHT", UIParent, "RIGHT", -320, 260 }, holder:GetWidth(), holder:GetHeight())

	for i = 1, MAX_ARENA_FRAMES do
		self.Arena[i] = oUF:Spawn("arena" .. i, "KKUI_Arena" .. i)
	end
	PlaceStack(self.Arena)
end

-- Group headers. The child size has to be baked into the secure init snippet
-- because a header configures its children inside the restricted environment.
local function InitialConfig(width, height)
	return ([[
		self:SetWidth(%d)
		self:SetHeight(%d)
	]]):format(width, height)
end

-- A new size and new gaps for a spawned header and the buttons it has. The
-- header lays out again on every attribute while it is on screen, so it is told
-- to ignore all but the last, the way the game's own header code does it.
function Module.ResizeHeader(header, width, height, xOffset, yOffset, columnSpacing)
	local ignore = header:GetAttribute("_ignore")
	header:SetAttribute("_ignore", "attributeChanges")
	header:SetAttribute("oUF-initialConfigFunction", InitialConfig(width, height) .. (header.__initExtra or ""))
	header:SetAttribute("xOffset", xOffset)
	header:SetAttribute("columnSpacing", columnSpacing)
	local i = 1
	local child = header:GetAttribute("child1")
	while child do
		child:SetSize(width, height)
		i = i + 1
		child = header:GetAttribute("child" .. i)
	end
	header:SetAttribute("_ignore", ignore)
	header:SetAttribute("yOffset", yOffset)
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

-- A party frame's width and height, the gap to the next one and the height of
-- its health bar. reach is what hangs above a frame of the standard look.
local function PartySizes(useRaid, reach)
	if useRaid then
		local raid = Module.Config("Raid")
		local power, gap = Module.RaidPowerLayout(raid)
		return raid.Width, raid.Height + gap + power, raid.Spacing or Module.GAP, raid.Height
	end
	local cfg = Module.Config("Party")
	return cfg.Width, Module.TotalHeight(cfg), (cfg.Spacing or Module.GAP) + reach, cfg.Height
end

-- The same for the target bars beside the party, and how far they stand off it.
local function PartyTargetSizes(useRaid, partyWidth, partyHeight, barHeight, partySpacing)
	local cfg = Module.Config("Party")
	local height = min(barHeight, partyHeight)
	-- Past the party's debuff row when it has one (three icons as tall as the
	-- health bar, a gap before and between them), so the two never overlap.
	local offset = Module.GAP
	if cfg.Debuffs and not useRaid then
		offset = offset + Module.GAP + 3 * cfg.Height + 2 * Module.GAP
	end
	-- The gap below one bar brings the next to the next party row.
	return max(60, floor(partyWidth * 0.6)), height, partyHeight + partySpacing - height, offset
end

-- The room the mover keeps for the portraits left of the party, see SpawnParty.
local function PartyPortraitRoom(header)
	return header.__hasPortrait and (Module.GAP + Module.TotalHeight(Module.Config("Party"))) or 0
end

local function PlacePartyHeader(header, room)
	if room > 0 then
		header:ClearAllPoints()
		header:SetPoint("TOPLEFT", header.KKUI_Mover, "TOPLEFT", room, 0)
	end
end

function Module:SpawnParty()
	local cfg = Module.Config("Party")
	if not cfg or not cfg.Enable then
		return
	end

	-- Two party looks to pick from, the standard party style, or the raid frames used
	-- as a party (five compact healing frames). The raid look routes the party header
	-- through the raid style and borrows the raid sizes, so it matches the real raid.
	local useRaid = cfg.RaidStyle
	oUF:SetActiveStyle(useRaid and "KkthnxUI_Raid" or "KkthnxUI_Party")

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
	local reach = Module.TopReach(cfg, 20)
	local width, height, partySpacing, barHeight = PartySizes(useRaid, reach)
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
	header.__raidLook, header.__reach = useRaid, reach

	-- The portrait hangs off the left of each frame, so the visible block reaches
	-- further left than the header does. Make the mover cover that extra width and
	-- sit the header inside it, so the mover edge matches the real left edge. That
	-- way the default and any drag place the whole block, portrait included, the
	-- right distance from the screen edge instead of pushing the portrait off it.
	-- The shared Show Portrait gates every portrait, so with it off the party draws
	-- none and the mover must not keep room for one.
	local hasPortrait = C.Unitframe.Portrait and cfg.Portrait and not Module.PortraitOverlay(Module.UnitPortraitStyle(cfg))
	header.__hasPortrait = not useRaid and hasPortrait
	local portraitExtent = PartyPortraitRoom(header)
	K.CreateMover(header, "PartyFrames", L["Party"], { "TOPLEFT", UIParent, "TOPLEFT", 4, -300 }, width + portraitExtent, header:GetHeight())
	PlacePartyHeader(header, portraitExtent)

	-- Show in a party but stand down inside a raid, where the raid header takes
	-- over. Optionally stay up while solo for positioning. The rules ask for the
	-- units, not for [group], which oUF reports does not answer in combat.
	local visibility = "[@raid1,exists] hide; [@party1,exists] show; hide"
	if cfg.ShowSolo then
		visibility = "[@raid1,exists] hide; show"
	end
	-- Kept on the header so leaving test mode can put the same driver back.
	header.__visibility = visibility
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

	local width, height, gap, offset = PartyTargetSizes(useRaid, partyWidth, partyHeight, barHeight, partySpacing)
	-- unitsuffix makes each child show its member's target (party1 -> party1target,
	-- player -> playertarget, the same unit as target), the way the game's secure
	-- buttons resolve units.
	local suffix = [[
		self:SetAttribute("unitsuffix", "target")
	]]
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
		"oUF-initialConfigFunction", InitialConfig(width, height) .. suffix)
	header.__initExtra = suffix

	header:SetSize(width, height * 5 + gap * 4)
	K.CreateMover(header, "PartyTargetFrames", L["Party Targets"], { "TOPLEFT", partyBlock, "TOPRIGHT", offset, 0 }, width, header:GetHeight())
	header.__visibility = visibility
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
	K.CreateMover(header, "PartyPetFrames", L["Party Pets"], { "TOPLEFT", partyBlock, "BOTTOMLEFT", 0, -24 }, width, header:GetHeight())
	header.__visibility = visibility
	RegisterStateDriver(header, "visibility", visibility)

	header.__testStart = -4
	self.PartyPets = header
	Module.PrecreateButtons(header, 5)
end

-- Bring the party, its pets and its targets to the sizes the settings hold now.
function Module:ResizeParty()
	local header = self.Party
	if not header then
		return
	end
	local width, height, spacing, barHeight = PartySizes(header.__raidLook, header.__reach)
	local room = PartyPortraitRoom(header)
	local total = height * 5 + spacing * 4
	header.KKUI_Mover:SetSize(width + room, total)
	PlacePartyHeader(header, room)
	header:SetSize(width, total)
	Module.ResizeHeader(header, width, height, 0, -spacing, spacing)

	local pets = self.PartyPets
	if pets then
		local petWidth = max(60, floor(width * 0.6))
		pets.KKUI_Mover:SetWidth(petWidth)
		pets:SetSize(petWidth, PET_HEIGHT * 5 + Module.GAP * 4)
		Module.ResizeHeader(pets, petWidth, PET_HEIGHT, 0, -Module.GAP, Module.GAP)
	end

	local targets = self.PartyTargets
	if targets then
		local barWidth, bar, gap, offset = PartyTargetSizes(header.__raidLook, width, height, barHeight, spacing)
		local mover = targets.KKUI_Mover
		total = bar * 5 + gap * 4
		mover:SetSize(barWidth, total)
		targets:SetSize(barWidth, total)
		Module.ResizeHeader(targets, barWidth, bar, 0, -gap, gap)
		K.SetMoverDefault(mover, { "TOPLEFT", header.KKUI_Mover, "TOPRIGHT", offset, 0 })
	end
end

-- Growth. Which corner the grid builds from and which way a group runs. The Down
-- and Up choices keep each group a column of five (pillars) and set the columns
-- side by side. Right and Left turn each group into a row of five and stack the
-- rows. point and column are the secure header's own point and
-- columnAnchorPoint for that layout.
local RAID_ORIENT = {
	DOWN_RIGHT = { down = true, ltr = true },
	DOWN_LEFT = { down = true, ltr = false },
	UP_RIGHT = { down = false, ltr = true },
	UP_LEFT = { down = false, ltr = false },
	RIGHT_DOWN = { down = true, ltr = true, rows = true },
	RIGHT_UP = { down = false, ltr = true, rows = true },
	LEFT_DOWN = { down = true, ltr = false, rows = true },
	LEFT_UP = { down = false, ltr = false, rows = true },
}
for _, o in pairs(RAID_ORIENT) do
	local vertical = o.down and "TOP" or "BOTTOM"
	local horizontal = o.ltr and "LEFT" or "RIGHT"
	o.point = o.rows and horizontal or vertical
	o.column = o.rows and vertical or horizontal
end

function Module.RaidOrient(key)
	return RAID_ORIENT[key] or RAID_ORIENT.DOWN_RIGHT
end

-- The corner a raid grid grows from.
function Module.RaidAnchorCorner(orient)
	return (orient.down and "TOP" or "BOTTOM") .. (orient.ltr and "LEFT" or "RIGHT")
end

-- Room a group number takes beside its group, the label plus its gap.
local LABEL_ROOM = 16

-- A raid this size or bigger switches to the big raid frames, when they are on.
-- The macro conditions below name the same unit, raid21. They ask for units
-- rather than [group] for the reason given in SpawnParty.
Module.BIG_RAID = 21
local BIG_RAID_VISIBILITY = "[@raid21,exists] show; hide"
local SMALL_RAID_VISIBILITY = "[@raid21,exists] hide; [@raid1,exists] show; hide"
local RAID_VISIBILITY = "[@raid1,exists] show; hide"

-- How the columns are keyed. GROUP keeps raid groups together (the classic
-- look). CLASS stacks each class. ROLE sorts by assigned role using Blizzard's
-- ASSIGNEDROLE grouping, so tanks, then healers, then damage.
local GROUP_ATTR = { GROUP = "GROUP", CLASS = "CLASS", ROLE = "ASSIGNEDROLE" }
local GROUPING_ORDER = {
	GROUP = "1,2,3,4,5,6,7,8",
	CLASS = "WARRIOR,PALADIN,ROGUE,DRUID,HUNTER,MAGE,WARLOCK,PRIEST,SHAMAN",
	ROLE = "TANK,HEALER,DAMAGER",
}

-- Where group g's block sits, as distances from the corner the raid grows from.
-- Pillars fill a line of `cols` groups side by side, then open a new line below
-- (or above). Rows stack `cols` groups, then open a new column beside them. The
-- group number's room sits on the side each group grows from.
function Module.RaidGroupSlot(g, cols, blockWidth, blockHeight, spacing, labelRoom, rows)
	local index = g - 1
	local along, line = index % cols, floor(index / cols)
	if rows then
		return labelRoom + line * (labelRoom + blockWidth + spacing), along * (blockHeight + spacing)
	end
	return along * (blockWidth + spacing), labelRoom + line * (labelRoom + blockHeight + spacing)
end

-- The size of one group's block and of the frame holding all eight.
function Module.RaidGroupGrid(cols, width, height, spacing, labelRoom, rows)
	local lines = ceil(8 / cols)
	if rows then
		local blockWidth = width * 5 + spacing * 4
		return blockWidth, height, lines * (labelRoom + blockWidth) + (lines - 1) * spacing, cols * height + (cols - 1) * spacing
	end
	local blockHeight = height * 5 + spacing * 4
	return width, blockHeight, cols * width + (cols - 1) * spacing, lines * (labelRoom + blockHeight) + (lines - 1) * spacing
end

-- The settings both raid layouts share, read once.
local function RaidLayout(cfg)
	local groupByCfg = cfg.GroupBy or "GROUP"
	local orient = Module.RaidOrient(cfg.Orientation)
	local spacing = cfg.Spacing or Module.GAP
	local step = (orient.rows and orient.ltr or (not orient.rows and not orient.down)) and spacing or -spacing
	return {
		cfg = cfg,
		cols = min(cfg.GroupsPerRow, 8),
		orient = orient,
		spacing = spacing,
		-- Units in a group step sideways in rows and up or down in pillars. A
		-- non-zero offset on the other axis would stagger every frame.
		xOffset = orient.rows and step or 0,
		yOffset = orient.rows and 0 or step,
		groupBy = GROUP_ATTR[groupByCfg] or "GROUP",
		groupingOrder = GROUPING_ORDER[groupByCfg] or GROUPING_ORDER.GROUP,
		-- Raid-wide sorting spreads the whole raid across the lines as one sorted
		-- list. Off keeps each raid group in its own block of five. Class and role
		-- grouping have no per-group meaning, so they force raid-wide on.
		raidWide = cfg.RaidWide or groupByCfg ~= "GROUP",
		-- Order within a group. Ascending (index order) or descending (reversed).
		sortDir = cfg.SortDirection == "DESC" and "DESC" or "ASC",
		sortMethod = cfg.SortBy == "NAME" and "NAME" or "INDEX",
		labels = cfg.ShowGroupNumber,
	}
end

-- Size a raid layout's box and put its groups and their numbers in place, for
-- the first time or on a change. Returns the size of the box, which the mover
-- takes over.
local function PlaceRaidLayout(frame, layout, headers, width, height)
	local orient, spacing, cols = layout.orient, layout.spacing, layout.cols
	if layout.raidWide then
		local perLine = ceil(40 / cols)
		local totalWidth, totalHeight
		if orient.rows then
			totalWidth, totalHeight = perLine * width + (perLine - 1) * spacing, cols * height + (cols - 1) * spacing
		else
			totalWidth, totalHeight = cols * width + (cols - 1) * spacing, perLine * height + (perLine - 1) * spacing
		end
		frame:SetSize(totalWidth, totalHeight)
		return totalWidth, totalHeight
	end

	local labelRoom = layout.labels and LABEL_ROOM or 0
	local blockWidth, blockHeight, totalWidth, totalHeight = Module.RaidGroupGrid(cols, width, height, spacing, labelRoom, orient.rows)
	local corner = Module.RaidAnchorCorner(orient)
	local xSign = orient.ltr and 1 or -1
	local ySign = orient.down and -1 or 1
	frame:SetSize(totalWidth, totalHeight)
	for g, header in ipairs(headers) do
		local x, y = Module.RaidGroupSlot(g, cols, blockWidth, blockHeight, spacing, labelRoom, orient.rows)
		header:SetSize(blockWidth, blockHeight)
		header:ClearAllPoints()
		header:SetPoint(corner, frame, corner, xSign * x, ySign * y)

		local label = frame.__labels and frame.__labels[g]
		if label then
			label:ClearAllPoints()
			if orient.rows then
				-- Level with the row, in the room before its first frame.
				label:SetPoint(orient.ltr and "RIGHT" or "LEFT", frame, corner, xSign * (x - 3), ySign * (y + blockHeight * 0.5))
			else
				-- Centred over (or under) the column, in the room before its first frame.
				label:SetPoint(orient.down and "BOTTOM" or "TOP", frame, corner, xSign * (x + blockWidth * 0.5), ySign * (y - 3))
			end
		end
	end
	return totalWidth, totalHeight
end

-- Bring the raid frames, the big set included, to the sizes the settings hold now.
function Module:ResizeRaid()
	local frame = self.raidFrame
	if not frame then
		return
	end
	local cfg = Module.Config("Raid")
	local power, gap = Module.RaidPowerLayout(cfg)
	local layout = RaidLayout(cfg)

	local function Resize(box, headers, healthHeight)
		local height = healthHeight + gap + power
		local totalWidth, totalHeight = PlaceRaidLayout(box, layout, headers, cfg.Width, height)
		for _, header in ipairs(headers) do
			Module.ResizeHeader(header, cfg.Width, height, layout.xOffset, layout.yOffset, layout.spacing)
		end
		return totalWidth, totalHeight
	end

	frame.KKUI_Mover:SetSize(Resize(frame, self.RaidHeaders, cfg.Height))
	if self.BigRaidHeaders then
		-- Never taller than the normal set, whose box the mover is sized for.
		Resize(self.bigRaidFrame, self.BigRaidHeaders, min(cfg.BigRaidHeight, cfg.Height))
	end
	self:ResizeRaidExtras(cfg)
end

function Module:SpawnRaid()
	local cfg = Module.Config("Raid")
	if not cfg or not cfg.Enable then
		return
	end

	oUF:SetActiveStyle("KkthnxUI_Raid")

	-- Child height is health + gap + power. Mana mode reserves the power slot so
	-- every frame stays the same size, non-mana members just fill it with health.
	local powerHeight, gap = Module.RaidPowerLayout(cfg)
	local layout = RaidLayout(cfg)

	-- Big raids can get shorter frames. That is a second full set built at the
	-- other height, and a macro condition hands over between the two, which the
	-- game checks in combat too, where a secure frame can no longer be resized.
	-- Only a shorter height splits: one mover places both sets, sized for the
	-- normal one, so a taller big set would hang out past it.
	local bigHeight = cfg.BigRaid and cfg.BigRaidHeight
	local split = bigHeight and bigHeight < cfg.Height

	local frame, headers = self:BuildRaidLayout(layout, cfg.Height + gap + powerHeight, "")
	-- The header shrinks to the members it shows, so pin it by the corner the grid
	-- grows from, or an upward or right-to-left raid drifts as people join.
	local corner = Module.RaidAnchorCorner(layout.orient)
	K.CreateMover(frame, "RaidFrames", L["Raid"], { "TOPLEFT", UIParent, "TOPLEFT", 4, -180 }, frame:GetWidth(), frame:GetHeight(), corner)
	self.RaidHeaders, self.raidFrame = headers, frame
	self:FinishRaidLayout(frame, layout, headers, split and SMALL_RAID_VISIBILITY or RAID_VISIBILITY, split and "small" or nil)

	if split then
		local bigFrame, bigHeaders = self:BuildRaidLayout(layout, bigHeight + gap + powerHeight, "Big")
		-- One mover places both, from the corner they grow out of.
		bigFrame:ClearAllPoints()
		bigFrame:SetPoint(corner, frame.KKUI_Mover, corner, 0, 0)
		self.BigRaidHeaders, self.bigRaidFrame = bigHeaders, bigFrame
		self:FinishRaidLayout(bigFrame, layout, bigHeaders, BIG_RAID_VISIBILITY, "big")
	end

	if cfg.ShowTanks then
		self:SpawnRaidTanks(frame.KKUI_Mover)
	end
	if cfg.ShowPets then
		self:SpawnRaidPets(frame.KKUI_Mover)
	end
end

-- The main tanks and main assists, and what each has targeted. The game keeps
-- those two roles in the raid roster, so the list follows the raid leader's picks.
local MAX_TANKS = 8

-- A tank frame's size, the gap between two, and the height of the target bar
-- level with its health bar.
local function RaidTankSizes(cfg)
	local power, gap = Module.RaidPowerLayout(cfg)
	return cfg.Width, cfg.Height + gap + power, cfg.Spacing or Module.GAP, cfg.Height
end

-- What the two tank headers share, so a tank and its target land in the same row.
local function TankHeader(name, width, height, gap, extra)
	local header = oUF:SpawnHeader(name, nil,
		"showPlayer", true,
		"showParty", false,
		"showRaid", true,
		"showSolo", false,
		"roleFilter", "MAINTANK,MAINASSIST",
		"groupBy", "ROLE",
		"groupingOrder", "MAINTANK,MAINASSIST",
		"sortMethod", "INDEX",
		"xOffset", 0,
		"yOffset", -gap,
		"point", "TOP",
		"maxColumns", 1,
		"unitsPerColumn", MAX_TANKS,
		"columnSpacing", gap,
		"columnAnchorPoint", "LEFT",
		"oUF-initialConfigFunction", InitialConfig(width, height) .. (extra or ""))
	header.__initExtra = extra
	header:SetSize(width, height * MAX_TANKS + gap * (MAX_TANKS - 1))
	header.__testStart = 1 - MAX_TANKS
	header.__visibility = RAID_VISIBILITY
	return header
end

function Module:SpawnRaidTanks(raidMover)
	local width, height, gap, bar = RaidTankSizes(Module.Config("Raid"))

	oUF:SetActiveStyle("KkthnxUI_Raid")
	local tanks = TankHeader("KKUI_RaidTanks", width, height, gap)
	K.CreateMover(tanks, "RaidTankFrames", L["Main Tanks"], { "TOPLEFT", raidMover, "TOPRIGHT", 12, 0 }, width, tanks:GetHeight())

	oUF:SetActiveStyle("KkthnxUI_PartyTarget")
	local targets = TankHeader("KKUI_RaidTankTargets", width, bar, height + gap - bar, [[
		self:SetAttribute("unitsuffix", "target")
	]])
	K.CreateMover(targets, "RaidTankTargetFrames", L["Main Tank Targets"], { "TOPLEFT", tanks.KKUI_Mover or tanks, "TOPRIGHT", Module.GAP, 0 }, width, targets:GetHeight())

	self.RaidTanks, self.RaidTankTargets = tanks, targets
	for _, header in ipairs({ tanks, targets }) do
		RegisterStateDriver(header, "visibility", RAID_VISIBILITY)
		Module.PrecreateButtons(header, MAX_TANKS)
	end
end

-- Pets of the whole raid, in columns of five below it.
local function RaidPetSizes(cfg)
	local width, gap = max(60, floor(cfg.Width * 0.75)), Module.GAP
	return width, gap, width * 8 + gap * 7, PET_HEIGHT * 5 + gap * 4
end

function Module:SpawnRaidPets(raidMover)
	oUF:SetActiveStyle("KkthnxUI_PartyPet")

	local width, gap, totalWidth, totalHeight = RaidPetSizes(Module.Config("Raid"))
	local header = oUF:SpawnHeader("KKUI_RaidPets", "SecureRaidPetHeaderTemplate",
		"showPlayer", true,
		"showParty", false,
		"showRaid", true,
		"showSolo", false,
		"xOffset", 0,
		"yOffset", -gap,
		"point", "TOP",
		"sortMethod", "INDEX",
		"maxColumns", 8,
		"unitsPerColumn", 5,
		"columnSpacing", gap,
		"columnAnchorPoint", "LEFT",
		"oUF-initialConfigFunction", InitialConfig(width, PET_HEIGHT))

	header:SetSize(totalWidth, totalHeight)
	K.CreateMover(header, "RaidPetFrames", L["Raid Pets"], { "TOPLEFT", raidMover, "BOTTOMLEFT", 0, -24 }, totalWidth, totalHeight)
	header.__visibility = RAID_VISIBILITY
	RegisterStateDriver(header, "visibility", RAID_VISIBILITY)

	header.__testStart = -39
	self.RaidPets = header
	Module.PrecreateButtons(header, 40)
end

function Module:ResizeRaidExtras(cfg)
	local tanks, targets, pets = self.RaidTanks, self.RaidTankTargets, self.RaidPets
	if tanks then
		local width, height, gap, bar = RaidTankSizes(cfg)
		for header, own in pairs({ [tanks] = height, [targets] = bar }) do
			local step = height + gap - own
			local total = own * MAX_TANKS + step * (MAX_TANKS - 1)
			header.KKUI_Mover:SetSize(width, total)
			header:SetSize(width, total)
			Module.ResizeHeader(header, width, own, 0, -step, step)
		end
	end
	if pets then
		local width, gap, totalWidth, totalHeight = RaidPetSizes(cfg)
		pets.KKUI_Mover:SetSize(totalWidth, totalHeight)
		pets:SetSize(totalWidth, totalHeight)
		Module.ResizeHeader(pets, width, PET_HEIGHT, 0, -gap, gap)
	end
end

-- Build one raid layout at the given frame height. Returns the frame to place,
-- the single header (raid-wide) or the holder of the per-group headers, and the
-- list of headers. Nothing is shown yet, so a mover can read the full size.
function Module:BuildRaidLayout(layout, height, suffix)
	local cfg, orient, spacing = layout.cfg, layout.orient, layout.spacing
	local width = cfg.Width

	if not layout.raidWide then
		return self:BuildRaidGroups(layout, width, height, suffix)
	end

	-- Single header, the whole raid as one sorted list across `cols` lines.
	local lines = layout.cols
	local perLine = ceil(40 / lines)
	local header = oUF:SpawnHeader("KKUI_Raid" .. suffix, nil,
		"showPlayer", true,
		"showParty", false,
		"showRaid", true,
		"showSolo", false,
		"xOffset", layout.xOffset,
		"yOffset", layout.yOffset,
		"point", orient.point,
		"groupBy", layout.groupBy,
		"groupingOrder", layout.groupingOrder,
		"sortMethod", layout.sortMethod,
		"sortDir", layout.sortDir,
		"maxColumns", lines,
		"unitsPerColumn", perLine,
		"columnSpacing", spacing,
		"columnAnchorPoint", orient.column,
		"oUF-initialConfigFunction", InitialConfig(width, height))

	PlaceRaidLayout(header, layout, nil, width, height)
	-- Config mode shows the full configured grid as phantom frames.
	header.__testStart = -(min(40, lines * perLine) + 1)
	header.__precreate = min(40, lines * perLine)
	return header, { header }
end

-- One secure header per raid group. A single header fills its columns five at a
-- time in roster order and never starts a new column where a group ends, so with
-- part-full groups players from two groups shared a column and the numbers above
-- them were wrong. A header per group keeps every group in its own block, in a
-- fixed spot, with open slots left open.
function Module:BuildRaidGroups(layout, width, height, suffix)
	local orient, spacing = layout.orient, layout.spacing

	-- A plain frame the mover places. The headers hang inside it in a fixed grid,
	-- the group numbers' room included, so dragging it places the whole block.
	local holder = CreateFrame("Frame", "KKUI_Raid" .. suffix .. "Holder", UIParent)

	local headers = {}
	for g = 1, 8 do
		local header = oUF:SpawnHeader("KKUI_Raid" .. suffix .. "Group" .. g, nil,
			"showPlayer", true,
			"showParty", false,
			"showRaid", true,
			"showSolo", false,
			"groupFilter", tostring(g),
			"xOffset", layout.xOffset,
			"yOffset", layout.yOffset,
			"point", orient.point,
			"sortMethod", layout.sortMethod,
			"sortDir", layout.sortDir,
			"maxColumns", 1,
			"unitsPerColumn", 5,
			"columnSpacing", spacing,
			"columnAnchorPoint", orient.column,
			"oUF-initialConfigFunction", InitialConfig(width, height))
		-- Config mode shows the group's full five as phantom frames.
		header.__testStart = -4
		header.__precreate = 5
		headers[g] = header
	end

	if layout.labels then
		self:BuildRaidGroupLabels(holder)
	end
	PlaceRaidLayout(holder, layout, headers, width, height)
	return holder, headers
end

-- Show rules, the buttons made up front, and the group numbers. Call after the
-- mover read the layout's size. `size` is nil when there is one raid layout, or
-- "small" / "big" for the two halves of a split.
function Module:FinishRaidLayout(frame, layout, headers, visibility, size)
	for _, header in ipairs(headers) do
		header.__visibility = visibility
		RegisterStateDriver(header, "visibility", visibility)
		Module.PrecreateButtons(header, header.__precreate)
	end
	local labels = frame.__labels
	if not labels then
		return
	end
	labels.size = size
	if not self.raidGroupLabels then
		self.raidGroupLabels = {}
		self:RegisterEvent("GROUP_ROSTER_UPDATE", "UpdateRaidGroupLabels")
		self:RegisterEvent("PLAYER_ENTERING_WORLD", "UpdateRaidGroupLabels")
	end
	self.raidGroupLabels[#self.raidGroupLabels + 1] = labels
	self:UpdateRaidGroupLabels()
end

-- The group number beside the start of each group, on the side its frames grow
-- from. Shown only for groups that have members, refreshed on roster changes.
-- PlaceRaidLayout puts them in place.
function Module:BuildRaidGroupLabels(holder)
	local labels = {}
	for g = 1, 8 do
		local fs = holder:CreateFontString(nil, "OVERLAY")
		K.SetFont(fs, 12, K.FontOutlineStyle())
		fs:SetTextColor(K.Colors.info[1], K.Colors.info[2], K.Colors.info[3])
		fs:SetText(g)
		fs:Hide()
		labels[g] = fs
	end
	holder.__labels = labels
end

local occupied = {}

-- Whether a set of group numbers belongs to the raid frames on screen now. With
-- the big raid frames on, the small set stands down at 21 players and the big
-- set takes over, the same switch the frames make.
local function LabelsActive(self, size, members)
	if self.testMode then
		return self.testGroup == (size == "big" and "bigraid" or "raid")
	end
	if size == "small" then
		return members < Module.BIG_RAID
	elseif size == "big" then
		return members >= Module.BIG_RAID
	end
	return true
end

function Module:UpdateRaidGroupLabels()
	local sets = self.raidGroupLabels
	if not sets then
		return
	end

	wipe(occupied)
	local members = IsInRaid() and GetNumGroupMembers() or 0
	for i = 1, members do
		local _, _, subgroup = GetRaidRosterInfo(i)
		if not IsSecret(subgroup) and subgroup then
			occupied[subgroup] = true
		end
	end

	-- Test mode fills every group, so every number of the previewed set shows.
	for _, labels in ipairs(sets) do
		local active = LabelsActive(self, labels.size, members)
		for g, fs in ipairs(labels) do
			fs:SetShown(active and (self.testMode or occupied[g] == true))
		end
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

	self:RememberBuilt()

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

-- The previews to pick from. Party is the default, the raid ones show the raid
-- grid alone so it can be judged without the party frames on top of it.
local TEST_GROUPS = { party = true, raid = true, bigraid = true }
local TEST_MESSAGES = {
	party = L["Unit frame test mode on. Every frame is forced on with your data so you can position them. /kk test raid shows the raid frames instead of the party."],
	raid = L["Unit frame test mode on, with the raid frames in place of the party. /kk test turns it off."],
	bigraid = L["Unit frame test mode on, with the big raid frames in place of the party. /kk test turns it off."],
}

-- group is "party", "raid" or "bigraid", or nil for a plain toggle. Naming a
-- different preview while one is on switches to it, anything else turns it off.
function Module:ToggleTest(group)
	if InCombatLockdown() then
		K.Print(L["Cannot toggle test mode in combat."])
		return
	end
	group = TEST_GROUPS[group] and group or nil
	-- With no big raid set the big preview is the normal raid, so say that.
	if group == "bigraid" and not self.BigRaidHeaders then
		group = "raid"
	end

	if self.testMode then
		self.testMode = false
		self:ExitConfigMode()
		if not group or group == self.testGroup then
			self:UnregisterEvent("PLAYER_REGEN_DISABLED", "EndTestForCombat")
			K.Print(L["Unit frame test mode off."])
			return
		end
	end

	-- Force the real frames to show with the player's data (Test.lua), so what
	-- you position and judge is the actual frame and styling, not a mock.
	self.testMode = true
	self.testGroup = group or "party"
	self:EnterConfigMode()
	-- Forced frames point at the player with the mouse off, which leaves no
	-- usable target or party frames in a fight and cannot be undone once
	-- locked. This event fires just before the lockdown starts, so the
	-- frames can still be put back here.
	self:RegisterEvent("PLAYER_REGEN_DISABLED", "EndTestForCombat")
	K.Print(TEST_MESSAGES[self.testGroup])
end

function Module:EndTestForCombat()
	self:UnregisterEvent("PLAYER_REGEN_DISABLED", "EndTestForCombat")
	if self.testMode and not InCombatLockdown() then
		self.testMode = false
		self:ExitConfigMode()
		K.Print(L["Unit frame test mode off, combat started."])
	end
end
