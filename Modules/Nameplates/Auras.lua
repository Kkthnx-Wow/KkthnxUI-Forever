--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/Auras.lua
	Purpose:
		The aura rows over a nameplate: debuffs, the enemy buffs you can remove, the
		large crowd control icon and private auras. Where each row sits, what it
		lists, and when it is built.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Nameplates")

local CreateFrame = CreateFrame
local UnitCanAttack = UnitCanAttack
local tonumber = tonumber
local floor = math.floor
local ipairs = ipairs
local tremove = table.remove
local C_Timer_After = C_Timer.After
local pairs = pairs
local pcall = pcall
local setmetatable = setmetatable
local gmatch = string.gmatch
local type = type
local unpack = unpack
local AuraUtil = _G.AuraUtil
local IsSecret = K.IsSecret

-- How many debuffs fit across the plate, and how many rows that makes. A single
-- row of the maximum ran past the right edge of the plate whenever the icons were
-- wider than the bar, so extra icons wrap upward instead.
-- With Only My Debuffs on, the debuff row gains two small groups for auras other
-- players put on the unit. Crowd control comes first so a sheep or a stun is the
-- first icon, and the shared class debuffs (Sunder Armor, curses, Faerie Fire)
-- follow your own. Each has its own cap, so the row is sized for all three.
local CC_MAX, SHARED_MAX = 2, 3

-- These decide which aura groups a plate is built with and how big their icons
-- are. A container keeps its groups for good and its icons are sized when they are
-- made, so these hold from the first plate until a reload. The rest is read live.
-- Without this, a switch still waiting for its reload would move the rows around
-- icons that are not there yet.
local BUILT_KEYS = { "ShowDebuffs", "OnlyMyDebuffs", "CrowdControl", "CrowdControlIcon", "CrowdControlSize", "AuraSize", "EnemyBuffs", "PrivateAuras" }
local auraOptions

local function AuraOptions()
	if not auraOptions then
		auraOptions = {}
		for _, key in ipairs(BUILT_KEYS) do
			auraOptions[key] = C.Nameplate[key]
		end
		setmetatable(auraOptions, { __index = function(_, key)
			return C.Nameplate[key]
		end })
	end
	return auraOptions
end

-- The debuff lists are kept per class token.
local function ClassList(lists)
	if type(lists) == "table" then
		return lists[K.Class] or ""
	end
	return lists or ""
end

-- The large crowd control icon, beside the bar or centred above the name, or
-- nil when it is off or the client has no crowd control filter.
local function CCIconMode(db)
	if not db.ShowDebuffs then
		return
	end
	local mode = db.CrowdControlIcon
	local tokens = AuraUtil and AuraUtil.AuraFilters
	if (mode == "Beside" or mode == "Above") and tokens and tokens.CrowdControl then
		return mode
	end
end

-- Above the name the icon takes the spot where the debuff row starts, so the
-- rows over it move up by its height.
local function CCIconReserve(db)
	if CCIconMode(db) == "Above" then
		return db.CrowdControlSize + db.AuraSpacing
	end
	return 0
end

-- Where a debuff or buff row starts. Centred rows anchor by their middle. The
-- container sizes itself to the icons it shows, so the row stays centred as
-- debuffs come and go, with nothing measured while aura data is secret.
local function RowPoint(self, db, y)
	if db.DebuffAlign == "Centre" then
		return { "BOTTOM", self.Health, "TOP", 0, y }, true
	end
	return { "BOTTOMLEFT", self.Health, "TOPLEFT", 0, y }, false
end

local function ExtraDebuffGroups(db)
	if not db.OnlyMyDebuffs then
		return false, false
	end
	-- The large icon already shows everyone's crowd control.
	return db.CrowdControl == true and not CCIconMode(db), true
end

local function DebuffSlotCount(db)
	local cc, shared = ExtraDebuffGroups(db)
	return db.MaxAuras + (cc and CC_MAX or 0) + (shared and SHARED_MAX or 0)
end

local function DebuffGrid(db)
	local total = DebuffSlotCount(db)
	local step = db.AuraSize + db.AuraSpacing
	local perRow = floor((db.Width + db.AuraSpacing) / step)
	perRow = math.max(1, math.min(total, perRow))
	return perRow, math.ceil(total / perRow)
end

-- A spell ID list setting as the map the aura container takes, nil when empty.
local function SpellSet(list)
	local set
	for id in gmatch(list or "", "%d+") do
		set = set or {}
		set[tonumber(id)] = true
	end
	return set
end

-- Candidate filters per group. The Hidden Debuffs list rides every group. The
-- shared group always gets an include list, an empty one when the setting is
-- empty, because a group with no include list would admit every debuff.
local function DebuffGroupFilters(key)
	local db = C.Nameplate
	local hidden = SpellSet(ClassList(db.HiddenDebuffs))
	if key == "npshared" then
		local include = SpellSet(ClassList(db.SharedDebuffs)) or {}
		if hidden then
			for id in pairs(hidden) do
				include[id] = nil
			end
		end
		return { includeSpellIDs = include }
	end
	return hidden and { excludeSpellIDs = hidden } or nil
end

-- Every debuff container ever built, so a list edit reaches the plates already
-- on screen. Weak keys, because the plates are pooled and never freed anyway.
local debuffContainers = setmetatable({}, { __mode = "k" })

-- Push the current lists to every plate. An empty table, not nil, so a cleared
-- list really clears the old filter.
function Module:RefreshHiddenDebuffs()
	local db = AuraOptions()
	local ccOn, sharedOn = ExtraDebuffGroups(db)
	local keys = { "npdebuffs" }
	if CCIconMode(db) then
		keys[#keys + 1] = "npccicon"
	end
	if ccOn then
		keys[#keys + 1] = "npcc"
	end
	if sharedOn then
		keys[#keys + 1] = "npshared"
	end
	for _, key in ipairs(keys) do
		local filters = DebuffGroupFilters(key) or {}
		-- Only the crowd control icon holds npccicon, and it holds nothing else. The
		-- client asserts on a key a container lacks, so each gets only its own.
		local iconKey = key == "npccicon"
		for container in pairs(debuffContainers) do
			if container.SetAuraGroupCandidateFilters and iconKey == (container.__kkuiCCIcon == true) then
				pcall(container.SetAuraGroupCandidateFilters, container, key, filters)
			end
		end
	end
end
Module.RefreshSharedDebuffs = Module.RefreshHiddenDebuffs

-- What each class can take off an enemy, from the Forever 1.60.1.71091 spell
-- data. Dispel Magic, Purge and the Felhunter's Devour Magic remove Magic.
-- Tranquilizing Shot removes Frenzy, a dispel type with no name in the data, so
-- the aura carries no dispelName at all. Shield Slam is a Protection talent, so
-- warriors are left out.
local REMOVABLE_BUFFS = {
	PRIEST = "Magic",
	SHAMAN = "Magic",
	WARLOCK = "Magic",
	HUNTER = "Frenzy",
}

-- The filter string and candidate filters for the enemy buff row. DISPELLABLE is
-- worked out by the client itself, so it keeps working where enemy aura data is
-- secret (instanced PvP), where a candidate compare on dispelName sees nothing.
-- It admits Magic and Frenzy alike, so a hunter's row drops Magic to keep only
-- the frenzies. A client without the token falls back to matching Magic by name,
-- and hunters get no row there because Frenzy has no name to match.
local function EnemyBuffFilters(kind)
	local tokens = AuraUtil and AuraUtil.AuraFilters
	local dispellable = tokens and tokens.Dispellable
	if dispellable then
		local filter = "HELPFUL|" .. (tokens.IncludeNameplateOnly or "INCLUDE_NAME_PLATE_ONLY") .. "|" .. dispellable
		if kind == "Frenzy" then
			return filter, { excludeDispelTypes = { Magic = true, Curse = true, Disease = true, Poison = true } }
		end
		return filter, nil
	end
	if kind == "Magic" then
		return "HELPFUL", { includeDispelTypes = { Magic = true } }
	end
end

-- Height the debuff rows take, so the rows above them clear it.
local function DebuffRowsHeight(db)
	if not db.ShowDebuffs then
		return 0
	end
	local _, rows = DebuffGrid(db)
	return rows * (db.AuraSize + db.AuraSpacing)
end

-- How far above the bar each row starts. The debuffs sit clear above the name and
-- the class resource bar, the removable buffs above them, private auras on top.
local function DebuffRowY(db)
	return db.NameSize + 32 + CCIconReserve(db)
end

local function BuffRowY(db)
	return DebuffRowY(db) + DebuffRowsHeight(db)
end

local function PrivateRowY(db)
	local y = BuffRowY(db)
	-- The buff row may not be built yet (see EnsureAuraRows), so ask whether
	-- this class gets one rather than whether it exists.
	local kind = db.EnemyBuffs and REMOVABLE_BUFFS[K.Class]
	if kind and EnemyBuffFilters(kind) then
		y = y + db.AuraSize + db.AuraSpacing
	end
	return y
end

-- Beside the bar the crowd control icon sits off the left end, past the elite or
-- rare icon. Above the name the container sizes itself to its icon, so a centre
-- anchor centres it.
local function CrowdControlPoint(self, db, mode)
	if mode == "Beside" then
		local gap = db.AuraSpacing + (db.ShowClassification and db.NameSize + 7 or 0)
		return { "BOTTOMRIGHT", self.Health, "LEFT", -gap, -floor(db.CrowdControlSize / 2) }
	end
	return { "BOTTOM", self.Health, "TOP", 0, db.NameSize + 32 }
end

local function BuildDebuffs(self)
	local db = AuraOptions()
	if not db.ShowDebuffs then
		return
	end
	local perRow = DebuffGrid(db)
	local tokens = AuraUtil and AuraUtil.AuraFilters
	local filter = db.OnlyMyDebuffs and "HARMFUL|PLAYER" or "HARMFUL"
	-- Crowd control has its own large icon, so the row leaves it out.
	if CCIconMode(db) then
		filter = filter .. "|!" .. tokens.CrowdControl
	end
	-- Slots lay out in the order given. The extra groups take only what other
	-- players cast (!PLAYER, worked out by the client so it holds where aura data
	-- is secret), so nothing of yours shows twice.
	local slots = {}
	local ccOn, sharedOn = ExtraDebuffGroups(db)
	if ccOn and tokens and tokens.CrowdControl then
		slots[#slots + 1] = { key = "npcc", filter = "HARMFUL|" .. tokens.CrowdControl .. "|!PLAYER", max = CC_MAX, candidateFilters = DebuffGroupFilters("npcc") }
	end
	slots[#slots + 1] = { key = "npdebuffs", filter = filter, max = db.MaxAuras, candidateFilters = DebuffGroupFilters("npdebuffs") }
	if sharedOn then
		slots[#slots + 1] = { key = "npshared", filter = "HARMFUL|!PLAYER", max = SHARED_MAX, candidateFilters = DebuffGroupFilters("npshared") }
	end
	-- Built on the CustomAuraContainer intrinsic (12.1 blocks reading enemy auras
	-- from tainted code).
	local point, centred = RowPoint(self, db, DebuffRowY(db))
	local container = K.CreateAuraContainer(self, {
		point = point,
		centred = centred,
		size = db.AuraSize,
		spacing = db.AuraSpacing,
		perRow = perRow,
		anchorPoint = "BOTTOMLEFT",
		growthH = "Right",
		growthV = "Up",
		dispelBorder = true,
		shadow = true,
		slots = slots,
	})
	self.KKUI_Debuffs = container
	if container then
		debuffContainers[container] = true
		K.TrackAuraContainer(self, container)
	end
end

-- One row of enemy buffs the player can remove, above the debuffs. The game does
-- not let an addon pick enemy buffs by spell, only by dispel type, so the row
-- asks for what this class removes. Shown on attackable units only, see
-- UpdateEnemyBuffs.
local function BuildEnemyBuffs(self)
	local db = AuraOptions()
	local kind = db.EnemyBuffs and REMOVABLE_BUFFS[K.Class]
	local filter, candidates
	if kind then
		filter, candidates = EnemyBuffFilters(kind)
	end
	if not filter then
		return
	end
	local perRow = DebuffGrid(db)
	local point, centred = RowPoint(self, db, BuffRowY(db))
	local container = K.CreateAuraContainer(self, {
		point = point,
		centred = centred,
		size = db.AuraSize,
		spacing = db.AuraSpacing,
		perRow = perRow,
		anchorPoint = "BOTTOMLEFT",
		growthH = "Right",
		growthV = "Up",
		dispelBorder = true,
		shadow = true,
		slots = { { key = "npbuffs", filter = filter, max = perRow, candidateFilters = candidates } },
	})
	-- KKUI_Buffs is the name the test mode looks for, so Test Plates show the row.
	self.KKUI_Buffs = container
	if container then
		K.TrackAuraContainer(self, container)
	end
end

-- One large crowd control icon, from any caster, so a sheep, stun or fear is
-- seen at a glance. Beside the bar it sits off the left end, clear of the slot
-- the elite or rare icon uses. Above the name it is centred where the debuff
-- row starts, and the rows above it move up (CCIconReserve).
local function BuildCrowdControl(self)
	local db = AuraOptions()
	local mode = CCIconMode(db)
	if not mode then
		return
	end
	local key = "npccicon"
	local container = K.CreateAuraContainer(self, {
		point = CrowdControlPoint(self, db, mode),
		centred = mode == "Above",
		size = db.CrowdControlSize,
		spacing = db.AuraSpacing,
		perRow = 1,
		anchorPoint = mode == "Beside" and "BOTTOMRIGHT" or "BOTTOMLEFT",
		growthH = mode == "Beside" and "Left" or "Right",
		growthV = "Up",
		dispelBorder = true,
		shadow = true,
		slots = { { key = key, filter = "HARMFUL|" .. AuraUtil.AuraFilters.CrowdControl, max = 1, candidateFilters = DebuffGroupFilters(key) } },
	})
	-- KKUI_CrowdControl is the name the plate preview looks for.
	self.KKUI_CrowdControl = container
	if container then
		container.__kkuiCCIcon = true
		debuffContainers[container] = true
		K.TrackAuraContainer(self, container)
	end
end

-- Each aura group makes Blizzard build 10 buttons up front, and a plate has up
-- to four groups, so these rows were nearly all of a new plate's cost (about
-- 60 ms of a 65 ms build, measured with /kkdebug plates). A real plate builds
-- them the first time it shows a unit that is not name-only, so a town full of
-- friendly names never pays for rows it would hide. Preview plates build them
-- at once.
-- The debuffs come first, and the other two rows wait their turn. One is built
-- per frame over all plates, or a pull of ten enemies would build thirty rows in
-- a single one.
local LATER = { BuildEnemyBuffs, BuildCrowdControl }
local queue, building = {}, false
local UpdateEnemyBuffs

-- The tracker only repoints containers on a unit change, so point these at the
-- unit the plate already shows.
local function PointRows(self)
	local tracked = self.KKUIAuras
	if tracked and tracked.ForceUpdate then
		tracked:ForceUpdate()
	end
end

local function BuildNext()
	building = false
	local self = tremove(queue, 1)
	if not self then
		return
	end
	-- A plate that went away meanwhile asks again with its next enemy.
	self.__rowQueued = nil
	if self.unit and not self.__nameOnly then
		local step = self.__rowsLeft
		self.__rowsLeft = LATER[step + 1] and step + 1 or nil
		LATER[step](self)
		PointRows(self)
		UpdateEnemyBuffs(self)
	end
	if #queue > 0 and not building then
		building = true
		C_Timer_After(0, BuildNext)
	end
end

local function QueueRows(self)
	self.__rowQueued = true
	queue[#queue + 1] = self
	if not building then
		building = true
		C_Timer_After(0, BuildNext)
	end
end

local function EnsureAuraRows(self)
	if self.__nameOnly then
		return
	end
	self.__aurasPending = nil
	self.__rowsLeft = 1
	BuildDebuffs(self)
	PointRows(self)
end

-- The enemy buff row filters on dispel type alone, so on a friendly unit it
-- would list that unit's own Magic buffs. Hide it on anything the player cannot
-- attack. The debuff row and the crowd control icon are hidden on name-only
-- plates, which show a name and nothing under it.
function UpdateEnemyBuffs(self)
	if self.__aurasPending then
		EnsureAuraRows(self)
	end
	if self.__rowsLeft and not self.__rowQueued and not self.__nameOnly then
		QueueRows(self)
	end
	local debuffs = self.KKUI_Debuffs
	if debuffs then
		local showDebuffs = not self.__nameOnly
		if debuffs.__kkuiShown ~= showDebuffs then
			debuffs.__kkuiShown = showDebuffs
			debuffs:SetShown(showDebuffs)
		end
	end
	local cc = self.KKUI_CrowdControl
	if cc then
		local showCC = not self.__nameOnly
		if cc.__kkuiShown ~= showCC then
			cc.__kkuiShown = showCC
			cc:SetShown(showCC)
		end
	end
	local container = self.KKUI_Buffs
	if not container then
		return
	end
	local show
	if self.__previewNameOnly ~= nil then
		show = not self.__previewNameOnly
	else
		local attackable = self.unit and UnitCanAttack("player", self.unit)
		show = not IsSecret(attackable) and attackable == true and not self.__badge
	end
	if container.__kkuiShown ~= show then
		container.__kkuiShown = show
		container:SetShown(show)
	end
end

-- Moves a built row and gives it a new spacing and line length. The container's
-- own options table is kept in step, the test plates draw from it.
local function LayoutRow(container, point, centred, spacing, perRow)
	local opts = container.__kkuiOpts
	opts.point, opts.centred = point, centred
	container:ClearAllPoints()
	container:SetPoint(unpack(point))
	if opts.spacing == spacing and opts.perRow == perRow then
		return
	end
	opts.spacing, opts.perRow = spacing, perRow
	local size = opts.size
	K.SafeCall(container.SetFlowLayoutMaximumLineSize, container, perRow * (size + spacing))
	-- The client copies this, so every group can be handed the same table.
	local layout = { elementWidth = size, elementHeight = size, elementSpacing = spacing, lineSpacing = spacing }
	for _, slot in ipairs(opts.slots) do
		K.SafeCall(container.SetAuraGroupLayout, container, slot.key, layout)
	end
end

local function SetRowLimit(container, key, limit)
	for _, slot in ipairs(container.__kkuiOpts.slots) do
		if slot.key == key and slot.max ~= limit then
			slot.max = limit
			K.SafeCall(container.SetAuraGroupMaxFrameCount, container, key, limit)
		end
	end
end

local function ConfigureAuraRows(self)
	local db = AuraOptions()
	local perRow = DebuffGrid(db)
	local debuffs, buffs, cc = self.KKUI_Debuffs, self.KKUI_Buffs, self.KKUI_CrowdControl
	if debuffs then
		local point, centred = RowPoint(self, db, DebuffRowY(db))
		LayoutRow(debuffs, point, centred, db.AuraSpacing, perRow)
		SetRowLimit(debuffs, "npdebuffs", db.MaxAuras)
	end
	if buffs then
		local point, centred = RowPoint(self, db, BuffRowY(db))
		LayoutRow(buffs, point, centred, db.AuraSpacing, perRow)
		SetRowLimit(buffs, "npbuffs", perRow)
	end
	if cc then
		local mode = CCIconMode(db)
		LayoutRow(cc, CrowdControlPoint(self, db, mode), mode == "Above", db.AuraSpacing, 1)
	end
end

local PRIVATE_COUNT = 3

local function ConfigurePrivateAuras(self)
	local frame = self.PrivateAuras
	if not frame then
		return
	end
	local db = AuraOptions()
	local size, spacing = db.PrivateAuraSize or db.AuraSize, db.AuraSpacing
	frame:ClearAllPoints()
	frame:SetPoint("BOTTOM", self.Health, "TOP", 0, PrivateRowY(db))
	if frame.size == size and frame.spacing == spacing then
		return
	end
	frame.size, frame.spacing = size, spacing
	frame:SetSize(PRIVATE_COUNT * size + (PRIVATE_COUNT - 1) * spacing, size)
	-- The client takes the icon size when an anchor is handed over, so a plate on
	-- screen hands them over again. The rest do so when they next show a unit.
	if frame.ForceUpdate and self:IsVisible() then
		frame:ForceUpdate()
	end
end

-- Private auras. Boss and encounter auras Blizzard only reveals to the affected
-- player. The oUF element hands the anchor frames to the client, which draws and
-- times them, so this only sizes and positions the row. Sits above the debuffs
-- (or the health bar when debuffs are off) and grows right from a centred row.
local function BuildPrivateAuras(self)
	if not AuraOptions().PrivateAuras then
		return
	end
	if not (C_UnitAuras and C_UnitAuras.AddPrivateAuraAnchor) then
		return
	end
	local frame = CreateFrame("Frame", nil, self)
	frame.num = PRIVATE_COUNT
	frame.growthX = "RIGHT"
	frame.growthY = "UP"
	frame.initialAnchor = "BOTTOMLEFT"
	frame.maxCols = PRIVATE_COUNT
	frame.showDispelIcon = true
	self.PrivateAuras = frame
	ConfigurePrivateAuras(self)
end

-- For Style.lua, which keeps them as locals.
Module.BuildCrowdControl = BuildCrowdControl
Module.BuildDebuffs = BuildDebuffs
Module.BuildEnemyBuffs = BuildEnemyBuffs
Module.BuildPrivateAuras = BuildPrivateAuras
Module.ConfigureAuraRows = ConfigureAuraRows
Module.ConfigurePrivateAuras = ConfigurePrivateAuras
Module.UpdateEnemyBuffs = UpdateEnemyBuffs
