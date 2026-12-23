--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/Defaults.lua
	Purpose:
		The default value of every user facing setting. Core/Config.lua deep
		merges the active profile onto a copy of this tree and exposes it as C.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

-- Debuffs kept off enemy nameplates, IDs from the Forever 1.60.1.71091 spell data.
-- Shared, seen only with Only My Debuffs off: Honorless Target, Recently Bandaged
-- (two IDs), Forbearance, Weakened Soul, Resurrection Sickness and Deserter. Per
-- class, your own passive procs: the Frost and Ice Armor and Improved Blizzard
-- chills, and the Aftermath daze.
local HIDDEN_DEBUFFS_SHARED = "2479, 11196, 1305047, 25771, 6788, 15007, 26013"
local HIDDEN_DEBUFFS_CLASS = {
	MAGE = "6136, 7321, 12484",
	WARLOCK = "18118",
}
-- Debuffs a whole group shares, every rank, shown from any other caster while Only
-- My Debuffs is on. IDs from the Forever 1.60.1.71091 spell data. Curses are here
-- because one warlock owns each curse in a group. Faerie Fire (Feral) has no spell
-- entry on this client. Winter's Chill, Improved Scorch, Improved Shadow Bolt and
-- Shadow Weaving only help their own caster on Forever, so mages and priests have
-- no list.
local SHARED_DEBUFFS = {
	-- Sunder Armor, Thunder Clap, Demoralizing Shout
	WARRIOR = "7386, 7405, 8380, 11596, 11597, 6343, 8198, 8204, 8205, 11580, 11581, 1160, 6190, 11554, 11555, 11556",
	-- Curses of Recklessness, the Elements, Tongues and Weakness
	WARLOCK = "704, 7658, 7659, 11717, 440892, 1311676, 1311677, 1311680, 1714, 11719, 702, 1108, 6205, 7646, 11707, 11708",
	-- Faerie Fire, Demoralizing Roar, Insect Swarm
	DRUID = "770, 778, 9749, 9907, 99, 1735, 9490, 9747, 9898, 5570, 24974, 24975, 24976, 24977",
	-- Expose Armor
	ROGUE = "8647, 8649, 8650, 11197, 11198",
	-- Hunter's Mark, Scorpid Sting
	HUNTER = "1130, 14323, 14324, 14325, 3043",
	-- Judgements of the Crusader, Light, Wisdom and Justice, Vindication
	PALADIN = "21183, 20188, 20300, 20301, 20302, 20303, 20185, 20344, 20345, 20346, 20186, 20354, 20355, 20184, 440667",
}

local function HiddenDebuffsFor(class)
	local own = HIDDEN_DEBUFFS_CLASS[class]
	return own and (HIDDEN_DEBUFFS_SHARED .. ", " .. own) or HIDDEN_DEBUFFS_SHARED
end

local function SharedDebuffsFor(class)
	return SHARED_DEBUFFS[class] or ""
end

-- Kept per class, keyed by class token, because characters of different classes can
-- share a profile. A list only saves when it differs from its class default.
local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

local function PerClass(build)
	local lists = {}
	for _, class in ipairs(CLASSES) do
		lists[class] = build(class)
	end
	if K.Class and not lists[K.Class] then
		lists[K.Class] = build(K.Class)
	end
	return lists
end

K.ConfigDefaults = {
	General = {
		AutoScale = true,
		UIScale = 0.71,
		BorderStyle = "KkthnxUI",
		BorderColor = { 1, 1, 1, 1 },
		BackdropColor = { 0.090, 0.114, 0.149 }, -- the backdrop gradient's color, its fade and opacity stay
		ForeverGold = false, -- use Forever's own gold trim instead of BorderColor
		ClassBorder = false, -- each character's class color instead of BorderColor
		Font = "Normal",
		FontOutline = true,
		BlizzardFonts = false, -- Blizzard's own windows take the font above (typeface only)
		WelcomeMessage = true,
		HolidaySnow = true, -- snow falls in the options window in December
		VersionCheck = true, -- tell you when a guild or group member runs a newer version
		CoordPrecision = "Game", -- Game follows the game's coordinates setting, Tenths and Whole force one
	},

	ActionBar = {
		Enable = true,
		ShowGrid = true,
		AutoUpgradeRanks = true, -- put a newly learned spell rank in the slots holding a lower one
		SwingSweep = true, -- main hand sweep on Heroic Strike, Cleave, Maul and Raptor Strike
		RangeColoring = "button", -- button, hotkey or none
		RangeColor = { 0.8, 0.1, 0.1 },
		ManaColor = { 0.5, 0.5, 1.0 },
		KeyDown = "Default", -- Default follows the game setting, Press or Release force one
		ProcGlow = "Auto", -- Auto (follows the border style), Pixel, Autocast or Default
		CastVisuals = true, -- cast fill, finish and interrupt flash, target pulse
		Font = "Normal",
		FontSize = 12,
		FontFlag = "OUTLINE",
		-- Sizes and spacing match the original KkthnxUI: 38px buttons, 6px apart.
		Bar1 = { Enable = true, Buttons = 12, PerRow = 12, Size = 38, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar2 = { Enable = true, Buttons = 12, PerRow = 12, Size = 38, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar3 = { Enable = true, Buttons = 12, PerRow = 12, Size = 38, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar4 = { Enable = true, Buttons = 12, PerRow = 1, Size = 38, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar5 = { Enable = true, Buttons = 12, PerRow = 1, Size = 38, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		-- Bars 6 to 8 are the extra multibars.
		Bar6 = { Enable = false, Buttons = 12, PerRow = 12, Size = 34, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar7 = { Enable = false, Buttons = 12, PerRow = 12, Size = 34, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar8 = { Enable = false, Buttons = 12, PerRow = 12, Size = 34, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		PetBar = { Enable = true, PerRow = 10, Size = 30, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true },
		StanceBar = { Enable = true, PerRow = 10, Size = 30, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true },
		AspectBar = { Enable = true, PerRow = 10, Size = 30, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true },
		TotemBar = { Enable = true, PerRow = 10, Size = 30, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true },
		PossessBar = { Enable = true, PerRow = 2, Size = 30, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true },
		ExtraBar = { Enable = true, Size = 46 },
		-- One bindable button for the usable item of the nearest quest in your zone.
		QuestButton = { Enable = true },
	},

	-- Health and power are separate bordered bars 6px apart, so a unit's outer
	-- height is Height + 6 + PowerHeight. Portraits are boxes beside the frame.
	Unitframe = {
		Enable = true,
		Texture = "KkthnxUI Forever",
		-- Default (green), Class (class and reaction), Gradient (red to green by
		-- health) or Dark (charcoal over light gray, the unit's color on the power
		-- bar).
		HealthColor = "Default",
		ClassColorBorder = false,
		ThreatHealthColor = false, -- threat instead of reaction on enemy health bars
		BarBackdrop = true,
		Portrait = true,
		PortraitStyle = "3D", -- 3D, 2D, Class, ClassArt or ClassCrayon
		PortraitPosition = "Beside", -- Beside the frame, or Overlay faded on the health bar
		PortraitOverlayAlpha = 0.35,
		ClassIconPlayersOnly = true, -- NPCs and mobs keep their face with a class portrait style
		Smooth = true,
		HealthPrediction = true,
		RangeFade = true,
		RangeAlpha = 0.4, -- opacity out of range
		GroupDispelOnly = true, -- party and raid: what your group can dispel, plus boss mechanics
		AuraWatch = true, -- corner dots on party/raid frames for your tracked heals
		-- Per class, see AuraWatchList.lua. Empty means the class's starting list.
		AuraWatchDots = PerClass(function()
			return ""
		end),
		QuestieTargetIcon = true, -- its objective icon beside the target frame, needs Questie

		-- Text on the units below
		HealthFormat = "Both", -- None, Current, Percent or Both
		PowerFormat = "Current", -- None, Current, Percent or Both
		NameColor = true,
		NameLength = 18,
		FirstNameOnly = false, -- drop the surname, raid frames always do

		-- Keyed by power token and applied over the oUF defaults, for unit frames
		-- and nameplates. Blizzard's hues with the pure primaries softened. Mana is
		-- the lighter blue of Blizzard's own nameplate mana bar.
		PowerColors = {
			MANA = { 0.18, 0.36, 0.95 },
			RAGE = { 0.89, 0.18, 0.18 },
			FOCUS = { 1.00, 0.55, 0.25 },
			ENERGY = { 1.00, 0.90, 0.25 },
		},
		-- Indexed 1 (hated) to 8 (exalted). Blizzard's hues softened the same way,
		-- with one green for every friendly standing, as Blizzard does.
		ReactionColors = {
			[1] = { 0.84, 0.27, 0.22 },
			[2] = { 0.84, 0.27, 0.22 },
			[3] = { 0.86, 0.45, 0.12 },
			[4] = { 0.93, 0.76, 0.15 },
			[5] = { 0.25, 0.72, 0.30 },
			[6] = { 0.25, 0.72, 0.30 },
			[7] = { 0.25, 0.72, 0.30 },
			[8] = { 0.25, 0.72, 0.30 },
		},

		-- The filters: All, Mine, Castable (buffs you can give) or Dispel (what your
		-- group can remove). Default follows OnlyPlayerDebuffs and GroupDispelOnly.
		Player = { Enable = true, BuffFilter = "All", DebuffFilter = "All", Width = 218, Height = 40, PowerHeight = 16, ShowPower = true, Buffs = false, BuffsAbove = false, Debuffs = true, ClassPower = true, AdditionalPower = true, ShowName = false, ShowLevel = true, HideMaxLevel = false, PowerTick = true, FiveSecondRule = true, CostPrediction = true, Totems = true, TotemIcons = true, PvPIcon = true, GroupStatus = true, DispelHighlight = true },
		Target = { Enable = true, BuffFilter = "All", EnemyBuffFilter = "All", DebuffFilter = "All", EnemyDebuffFilter = "Default", Width = 218, Height = 40, PowerHeight = 16, ShowPower = true, Buffs = true, BuffsAbove = false, Debuffs = true, PvPIcon = true, Threat = false, GroupStatus = true },
		TargetOfTarget = { Enable = true, Width = 100, Height = 18, PowerHeight = 10, ShowPower = true },
		Pet = { Enable = true, GroupDebuffFilter = "Default", Width = 100, Height = 18, PowerHeight = 10, ShowPower = true, Debuffs = false, Happiness = true, FeedMenu = true, DispelHighlight = true },
		Focus = { Enable = true, BuffFilter = "All", EnemyBuffFilter = "All", DebuffFilter = "All", EnemyDebuffFilter = "Default", Width = 204, Height = 34, PowerHeight = 14, ShowPower = true, Debuffs = true, Buffs = false, BuffsAbove = true, PvPIcon = false, GroupStatus = true },
		FocusTarget = { Enable = true, Width = 100, Height = 18, PowerHeight = 10, ShowPower = true },
		Party = { Enable = true, GroupDebuffFilter = "Default", Width = 150, Height = 26, PowerHeight = 10, ShowPower = true, ShowSolo = false, ShowPlayer = true, SortByRole = false, Debuffs = true, DispelHighlight = true, Portrait = true, PortraitStyle = "Default", Castbar = true, RaidStyle = false, Spacing = 6, RoleIcon = true, HealthText = "Default", NameLength = 0, ShowPets = false, ShowTargets = false, BigDefensive = false },
		-- Height is the health bar alone, the power bar sits PowerGap below it.
		-- PowerMode is All, Mana, Healer or None.
		Raid = { Enable = true, GroupDebuffFilter = "Default", Width = 80, Height = 30, PowerHeight = 6, PowerGap = 6, PowerMode = "All", GroupsPerRow = 5, GroupBy = "GROUP", RaidWide = false, SortDirection = "ASC", Orientation = "DOWN_RIGHT", DispelHighlight = true, ShowGroupNumber = true, Debuffs = false, DebuffSize = 16, DebuffCount = 3, HealthText = "None", NameLength = 7, SortBy = "INDEX", Spacing = 6, RoleIcon = true, BigRaid = false, BigRaidHeight = 20, BigDefensive = false, ShowTanks = false, ShowPets = false },
		-- Spacing is the clear gap above each frame's name strip and castbar. The
		-- layout adds their height itself.
		Boss = { Enable = true, EnemyDebuffFilter = "Default", Width = 150, Height = 24, PowerHeight = 10, ShowPower = true, Spacing = 6, Debuffs = true, Castbar = true, Portrait = true },
		-- Battleground flag carriers and arena opponents. Spacing works as on the
		-- boss frames.
		Arena = { Enable = true, EnemyDebuffFilter = "Default", Width = 170, Height = 26, PowerHeight = 10, ShowPower = true, Spacing = 6, Debuffs = true, Castbar = true, Portrait = true, PvPIcon = true },

		Auras = {
			-- Icon sizes are picked so a full row ends flush at the 6px gap: seven
			-- 26px icons span the 218px player and target, seven 24px ones the
			-- 204px focus.
			BuffSize = 26,
			DebuffSize = 26,
			PerRow = 7,
			NumBuffs = 12,
			NumDebuffs = 8,
			Spacing = 6,
			OnlyPlayerDebuffs = false,
		},

		ClassPower = {
			Height = 14,
			Spacing = 6,
		},

		-- Main hand, off hand and ranged swing bars, each on its own mover
		Swing = {
			Enable = true,
			Spark = true,
			Icon = true, -- the equipped weapon's icon
			Drain = false, -- empty the bar as the swing runs
			RangeCheck = true, -- dim a finished bar while the target is out of reach
			RangeAlpha = 0.4,
			HasteAdjust = true, -- rescale a running swing when attack speed changes
			MainHand = {
				Visibility = "swinging", -- always, combat, swinging or hidden
				Width = 262,
				Height = 22,
				Scale = 1,
				Alpha = 1,
				ShowTitle = true,
				ShowTime = true,
				Color = { 0.36, 0.55, 0.81 }, -- accent blue
			},
			OffHand = {
				Visibility = "swinging", -- always, combat, swinging or hidden
				Width = 262,
				Height = 22,
				Scale = 1,
				Alpha = 1,
				ShowTitle = true,
				ShowTime = true,
				Color = { 0.62, 0.48, 0.86 }, -- violet, a chosen exception to the palette, so the hands read apart
			},
			Ranged = {
				Visibility = "swinging", -- always, combat, swinging or hidden
				Width = 262,
				Height = 22,
				Scale = 1,
				Alpha = 1,
				ShowTitle = true,
				ShowTime = true,
				Color = { 0.95, 0.69, 0.26 }, -- gold
			},
		},

		Castbar = {
			Enable = true,
			ShowIcon = true,
			ShowTimer = true,
			ShowSpark = true,
			ShowLatency = true,
			ShowTicks = true, -- on your own channels
			ShowPushback = true, -- seconds a hit added to a cast or took from a channel
			TimeToHold = 0.4,
			PlayerWidth = 256,
			PlayerHeight = 28,
			TargetWidth = 244,
			TargetHeight = 40,
			FocusWidth = 208,
			FocusHeight = 24,
		},

		-- Distance to the target as a band of yards, tinted by which of your
		-- attacks reach.
		RangeDisplay = {
			Enable = false,
			Mode = "auto", -- auto, melee or ranged: which attack counts as your main one
			Friendly = true, -- also for friendly targets
			CombatOnly = false,
			Width = 120,
			Height = 22,
			FontSize = 12,
		},
	},

	Minimap = {
		Enable = true,
		Size = 200,
		Square = true,
		ShowBorder = true,
		ShowLocation = true, -- top of the map
		LocationFontSize = 12,
		ShowClock = true, -- bottom of the map
		ClockFontSize = 12,
		ShowCoords = true, -- below the map
		ShowPerformance = true, -- framerate and latency, movable
		PerformanceFontSize = 13,
		PerformanceSeparator = "-", -- between the fps and ms readings
		PerformanceLabelColor = "White", -- White, Class or Custom
		PerformanceCustomColor = { 1, 1, 1 }, -- used with Custom
		ZoomResetDelay = 0, -- seconds without wheel input before zoom resets, 0 is off
		VolumeWheel = true, -- Ctrl + mouse wheel over the map changes the master volume
		MouseoverFade = false,
		FadeAlpha = 0.25, -- opacity while faded
		CollectButtons = true,
		ButtonCorner = "BOTTOMLEFT", -- corner for the addon button collector
		CollectedButtonSize = 22, -- icon size in the collector flyout
	},

	WorldMap = {
		Enable = true,
		SmallerMap = false, -- shrinks the maximized map. Off: resizing it from addon code taints its pin layout
		Scale = 0.9,
		Coordinates = true, -- player and cursor, in a corner of the map
		CoordPosition = "BOTTOMLEFT",
		Reveal = false, -- draw unexplored areas, also a toggle on the map
		RevealDim = true, -- so explored ground still stands out
		ZoneLevels = true, -- of the hovered zone on a continent map
		TravelPins = true, -- the switch for all the pins below
		TravelFlight = true, -- of your faction
		TravelDungeon = true, -- entrances
		TravelRaid = true, -- entrances
		TravelTransport = true, -- boats, zeppelins, trams, and portals captured with /kk mappin
		TravelSpirit = true,
		TravelInn = true, -- of your faction
		TravelTrainer = true, -- for your class and professions
		TravelCamp = true, -- starting zone campfires of your faction
		TravelTrail = true, -- next hiding place of the Cozy Sleeping Bag quest chain
		TravelQuests = true, -- quests you can pick up
		TravelQuestsNew = false, -- only the ones original Classic did not have
		TravelQuestsLow = false, -- also the ones far below your level
		TravelRares = true, -- rares you have met, where you last saw them
		Waypoints = true, -- /way and Alt+click set the game's own super-tracked waypoint
		ArrivalTime = true, -- under the on-screen navigation distance
		NavMarker = true, -- our on-screen waypoint marker, Forever's own stays invisible
		FadeWhileMoving = false, -- world map and zone map, in place of the game's fixed fade
		FadeAlpha = 0.4, -- opacity while moving
		ZoneMapSkin = true, -- our border and close button on the Shift+M zone map
		ZoneMapScale = 1, -- the Shift+M zone map
	},

	Nameplate = {
		Enable = true,
		Width = 154, -- exactly five 26px debuffs with the 6px gap
		Height = 14,
		NameSize = 12,
		ClassColor = true,
		ShowHealthText = true,
		HealthFormat = "Percent", -- Percent, Current or Both
		HealthTextFull = false, -- show it at full health too
		ShowPower = false, -- thin bar along the bottom of the health bar
		ShowQuestIcon = true,
		QuestShowParty = false, -- also NPCs on a party member's quest, grayed
		QuestTypeIcons = true, -- sword for kill, bag for loot, hand for use
		QuestProgressFormat = "Completed", -- Completed (3/7) or Remaining (4)
		QuestProgressOnTarget = false, -- only show the progress text on your target
		QuestieIcons = true, -- Questie's objective icon in our marker, its own plate icons off

		ShowClassification = true,
		FriendlyNameOnly = true,
		ShowFriendlyNPCs = true, -- drawn as a name only
		EnemyCombatOnly = false, -- enemy plates hidden out of combat
		FriendlyCombatHide = false, -- friendly player and NPC plates hidden in combat
		FriendlyLevel = true, -- in front of the name on name-only plates
		ShowGuildName = true,
		FriendlyClassIcon = true, -- beside friendly player names, tank or healer icon for group roles
		TotemBadges = true, -- a round icon ringed in the element's color, not a full plate
		MinionBadges = false, -- the same for enemy pets and guardians
		BadgeSize = 22,
		ShowCastbar = true,
		CastbarHeight = 14, -- matches the health bar
		InterruptName = true, -- "Interrupted: Name" held a moment on a kicked cast
		CastTarget = true, -- who an enemy cast is aimed at, under the castbar
		CastOnYou = true, -- red glow around a cast aimed at you
		CastImportant = true, -- purple glow around a spell the game calls important
		ShowDebuffs = true,
		OnlyMyDebuffs = true,
		HiddenDebuffs = PerClass(HiddenDebuffsFor), -- spell IDs per class, enemy plates only
		SharedDebuffs = PerClass(SharedDebuffsFor), -- spell IDs per class, shown from any caster with Only My Debuffs
		CrowdControl = true, -- from other players, with Only My Debuffs
		CrowdControlIcon = "Beside", -- one large icon Beside the plate or Above the name, Off keeps it in the row
		CrowdControlSize = 30,
		DebuffAlign = "Left", -- Left, or Centre to grow the rows out from the middle
		EnemyBuffs = true, -- the ones your class can remove, in a row above the debuffs
		TargetHighlight = true,
		TargetArrows = "Chevrons", -- Chevrons, Barbed, Solid, Spearheads, Winged, Daggers, Framed or Off
		TargetArrowSize = 20,
		TargetArrowColor = "Gold", -- Gold, White, Class (yours) or Reaction (the target's)
		TargetPower = true, -- your class resource on the target's nameplate
		ThreatColor = true,
		ThreatHealthColor = false, -- threat instead of reaction on enemy health bars
		RoleColors = false, -- color hostile plates by caster or melee
		-- Muted plum, clear of the accent, mana, the blue and purple classes and
		-- FocusColor, and as bright as MeleeColor.
		CasterColor = { 0.68, 0.34, 0.66 },
		MeleeColor = { 0.85, 0.4, 0.3 },
		ExecuteRange = 0, -- tint enemy health under this percent, 0 is off
		FocusHighlight = false, -- color your focus's health bar
		FocusColor = { 0.85, 0.45, 1 },
		NonTargetAlpha = 1, -- opacity of the other plates while you have a target, 1 is off
		RangeFade = false, -- fade enemy plates out of reach, never your target
		RangeFadeAlpha = 0.5, -- opacity out of reach
		ExecuteColor = { 0.6, 0.3, 1 }, -- violet, apart from red enemies and yellow neutrals
		MaxDistance = 60,
		MaxAuras = 5,
		AuraSize = 26,
		AuraSpacing = 6,
		PrivateAuras = true, -- boss mechanics only Blizzard's code can read
		PrivateAuraSize = 28,
		-- Health colors for priority mobs, npcID -> { r, g, b }
		CustomColors = {},
	},

	Auras = {
		Enable = true,
		BuffSize = 30,
		DebuffSize = 38, -- two steps larger than the buffs
		PerRow = 14,
		Spacing = 6,
		WeaponEnchant = true,
		TimerClassColor = true, -- the m, h and d after a timer in your class color
		SortMethod = "Default", -- Default (yours first, then order gained), Time or Name
		SortReverse = false,
		HiddenBuffs = "", -- spell IDs, every rank of each
	},

	Cooldown = {
		Enable = true, -- Blizzard's countdown numbers, the only ones that can read a secret duration
	},

	CombatText = {
		Enable = false, -- turns the game's own floating text off while on
		FontSize = 18,
		CritScale = 1.5,
		Icons = true, -- beside outgoing hits
		SchoolColors = true, -- outgoing hits by spell school
		ShortNumbers = false, -- 12.3K in place of 12,345
		CritHighlight = false, -- crits in the highlight color
		IncomingStyle = "ARC", -- ARC, STRAIGHT or STATIC
		OutgoingStyle = "ARC",
		AlertStyle = "STRAIGHT",
		IncomingDamage = true,
		IncomingHeals = true,
		IncomingAvoids = true,
		Outgoing = true,
		OutgoingInGroup = false, -- in a group the target's hits include your groupmates'
		CombatState = true, -- +Combat and -Combat, only when the QoL Combat Alert is off
		LowHealth = true,
		LowHealthPercent = 35,
		CooldownAlerts = true,
		CooldownList = "", -- comma separated spell IDs
	},

	QuestTracker = {
		Enable = false, -- hides the quest part of Blizzard's tracker while on
		Width = 260,
		MaxHeight = 480, -- a longer list scrolls
		FontSize = 12,
		GroupByZone = true,
		ZoneOnly = false,
		FoldOthers = false, -- entering a zone opens it and folds the rest
		SortBy = "LEVEL", -- LEVEL, DISTANCE or TITLE
		ReadyFirst = false, -- finished quests lead their zone
		ShowLevel = true, -- [12+] in front of the title
		ShowDistance = false, -- yards to go, at the right end of the title
		ShowIcons = true, -- the kind of quest, in front of the title
		ItemButtons = true, -- the usable item beside its quest
		Background = false,
		BackgroundAlpha = 0.8,
		InDungeons = "SHOW", -- SHOW, FOLD or HIDE, in dungeons and raids
		InBattlegrounds = "SHOW", -- the same in battlegrounds and arenas
		Fade = false, -- dim until hovered
		FadeAlpha = 0.4,
	},

	Skins = {
		CharacterFrames = true, -- class background behind the model on the Character and Inspect windows
		CharacterFramesWide = true, -- wider paper doll tab and inspect window, more room for the model
		InspectItemLevel = true, -- the inspected player's average
		GearInfo = true, -- red marker for a missing enchant, and the gems beside each slot
		DurabilityTab = true, -- under the character window, with the damaged gear on hover
		CharacterSlots = true, -- our slot look, quality border and item level, character and inspect
		SocialColors = true, -- class and difficulty colors on the Friends and Who panels
		LossOfControl = true, -- the stun, silence and fear alert in the middle of the screen
		MirrorTimers = true, -- breath, fatigue, feign death and the start countdown
		GameMenu = true, -- the pause menu, with a KkthnxUI options button
		Popups = true, -- confirmation popups, ready and role checks, quest timers
		ObjectiveTracker = false, -- header, minimize button and bars. Off while scenario tracker taint reports are open
		ObjectiveTrackerClassColor = true, -- class color on the tracker bars instead of the accent
		DamageMeter = true, -- the game's own damage meter
		Professions = true, -- rank bars, with a color per profession
		SpellBook = true, -- spellbook and flyout icons, with our hover, pulse and trainable glows
		Details = true, -- offers a skin in Details' list, nothing changes until it is picked
	},

	MicroMenu = {
		Enable = true,
		ButtonSize = 28,
		Spacing = 6,
		Orientation = "HORIZONTAL", -- HORIZONTAL or VERTICAL
		Order = "DEFAULT", -- DEFAULT or REVERSE
		HideStock = true, -- hide the game's own micro menu while ours is off
	},

	-- What the guild, social and character buttons show on hover.
	MicroInfo = {
		Guild = true, -- members online on the button, the list on hover
		Friends = true, -- on the social button by the chat window
		Character = true, -- gear, gold earned and spent, every character's gold
	},

	BagBar = {
		Enable = true,
		ButtonSize = 30,
		Spacing = 6,
		Orientation = "HORIZONTAL", -- HORIZONTAL or VERTICAL
		Order = "DEFAULT", -- DEFAULT puts the backpack first, REVERSE last
		ShowKeyring = true, -- when the client has one
		ShowFreeSlots = true, -- on the backpack button
		AmmoTotal = true, -- all your equipped ammo on a quiver or ammo pouch
		HideStock = true, -- hide the game's own bag bar while ours is off
	},

	Bags = {
		Enable = true,
		ButtonSize = 34,
		Spacing = 6,
		BagsPerRow = 12,
		Categories = true, -- New, Junk, Equipment and so on
		MergeStacks = false, -- duplicate stackable items share one button
		ShowAllEmpty = false, -- every empty slot its own button instead of one with a count
		GroupGearBySlot = false, -- a shelf per equipment slot
		ShowItemLevel = true, -- on equippable gear
		PawnArrows = true, -- Pawn's upgrade arrows, needs Pawn
		QuestColor = true, -- yellow border on quest items, ! on quest starters
		ReagentBagSection = true, -- the reagent pouch in its own section
		DetachReagentBag = false, -- the reagent pouch in its own window
		ShowBagBar = true, -- set only by the bag window's toggle button
		ShowItemBind = true, -- BoE or BoA on unbound gear
		ShowNewItems = true, -- glow on freshly looted items
		ShowCurrencies = true, -- tracked currencies along the bottom
		JunkIcon = true, -- coin on gray items
		ShowEquipmentSet = false, -- marker on items of a saved equipment set
		DesaturateJunk = false,
		TintUnusable = true, -- red icon on weapons and armor you cannot use
		DeleteButton = true, -- deletes the cheapest junk
		StackOnOpen = false, -- combine partial stacks each time the bags open
		FadeQuestDone = true, -- half fade quest items no quest in the log still needs
		JunkList = {}, -- itemID -> true, flagged by the player
		ReverseSort = false, -- newest items at the top left
		AutoDepositReagents = false, -- when the bank opens
		Collapsed = {}, -- section key -> true when folded
		Favorites = {}, -- itemID -> true, pinned to their own section on top
		Groups = {}, -- group name -> order, categories folded under one header
		CategoryGroup = {}, -- category key -> group name it belongs to
		CustomCategories = {}, -- custom category key -> display name
		ItemAssignments = {}, -- itemID -> category key
		SortOrder = {}, -- section or "group:" key -> position among its siblings
		DisabledCategories = {}, -- section key -> true, its items fall through to the next section
	},

	ExpRep = {
		Enable = true,
		Width = 400,
		Height = 14,
		FontSize = 11,
		ShowText = true,
		TextOnHover = false, -- only while the pointer is over the bar
		LevelingStats = true, -- XP per hour, time and kills to level in the tooltip
		QuestXP = true, -- XP of quests ready to hand in
		ShowRested = true,
		FollowReputation = false, -- watch the faction you last gained reputation with
		ClassColor = false, -- experience fill in your class color
		Fade = false,
		FadeOpacity = 0,
		FadeCombat = true,
		FadeTarget = false,
	},

	AlertFrames = {
		Enable = true,
		StackSpacing = 0, -- a negative gap overlaps the art's padding
	},

	-- Group pull timer on /pull and /pc
	PullCountdown = {
		Enable = true,
		Seconds = 10, -- used when /pull is typed with no number
	},

	-- Ready check, role check, pull timer, world markers and target icons, shown
	-- only while in a group.
	GroupTools = {
		Enable = true,
		PullTime = 8, -- seconds
		FinderRows = true, -- leader level, level colors, friends, guild and age
		FinderWhisper = false, -- fill in a request when you whisper a group
		FinderWhisperText = "Hi, level {level} {class} {role} here. Room for me in {activity}?",
		PlayerNotes = true, -- private notes on players, in their right-click menu
	},

	Loot = {
		Enable = true,
		IconSize = 32, -- also the row height
		Width = 232, -- minimum, grows to fit the longest item name
		UnderMouse = false, -- open at the cursor instead of the saved spot
		RollFrames = true, -- replaces the game's group loot roll frames
		RollWidth = 380, -- room for the name beside four buttons and the BoP tag
		RollHeight = 26,
		RollResults = true, -- the group's picks, rolls and winner on each bar
	},

	-- Tints known collectibles green at vendors, the auction house and the guild
	-- bank.
	AlreadyKnown = {
		Enable = true,
	},

	Misc = {
		EnhancedMail = false, -- collect gold only, take all, and an attachment tooltip
		MoveFrames = false, -- for the session, nothing saved
		MoveFramesScale = true, -- Ctrl + mouse wheel sizes a window, for the session
		MoveFramesWorldMap = true, -- the windowed world map too, by its title row

		AFKScreen = true,
		AFKSpin = true, -- turn the camera slowly
		AFKFacts = true, -- short facts and tips
		AFKRested = true, -- rested bonus gained while away
		AFKMail = true, -- a line when new mail arrives
		DeathLog = true, -- what hit you in your last five deaths this session, /kkdeath

		FocusModifier = "None", -- None, Shift, Ctrl or Alt
		FocusButton = "Left", -- Left, Right or Middle

		GCDBar = false,
		GCDBarWidth = 220,
		GCDBarHeight = 10,
		GCDBarIcon = true, -- of the spell that started the cooldown
		GCDBarIconSize = 24,
		GCDBarDrain = true, -- drain rather than fill
		GCDBarAlpha = 1, -- in combat
		GCDBarRestAlpha = 0.5, -- out of combat
		GCDBarClassColor = true,
		GCDBarColor = { 0.36, 0.55, 0.81 }, -- used when class color is off

		CursorTrail = false,
		CursorTrailStyle = "Comet", -- Ribbon, Particles or Comet
		CursorTrailLength = 48, -- most trail points on screen at once
		CursorTrailSpacing = 8, -- pixels the pointer travels between points
		CursorTrailLifetime = 0.45, -- seconds a point takes to fade out
		CursorTrailShape = "IconGlow", -- particle and spark art, a key in C.Media.TrailGlows
		CursorTrailRibbon = "GlowLine", -- a key in C.Media.TrailRibbons
		CursorTrailSize = 18, -- particle size and ribbon width
		CursorTrailAlpha = 0.85,
		CursorTrailShrink = true, -- taper the ribbon and shrink particles as they fade
		CursorTrailDrift = true, -- particles drift apart as they fade
		CursorTrailTwinkle = true, -- particles flicker as they fade
		CursorTrailHead = true, -- a glow on the pointer itself
		CursorTrailHeadShape = "IconGlow",
		CursorTrailHeadSize = 34,
		CursorTrailCombat = false, -- only in combat
		CursorTrailHideTurning = true, -- while turning or looking with the mouse
		CursorTrailClassColor = true,
		CursorTrailColor = { 0.36, 0.55, 0.81 }, -- used when class color is off
		CursorTrailFade = false, -- shift to the tail color as it fades
		CursorTrailTailColor = { 0.95, 0.69, 0.26 },
	},

	Automation = {
		Enable = true,
		DeclineDuels = true,
		SkipCinematics = false, -- off so story is not lost
		AutoRepair = true,
		RepairGuildFunds = false, -- guild bank money first when allowed
		SellJunk = false, -- when a merchant opens, independent of the bags
		SellFlagged = true, -- also items the player flagged as junk
		SellSafe = false, -- at most what the buyback list holds per visit
		SellOldGear = false, -- also soulbound gear far below what is equipped
		SellOldGearPercent = 50, -- of the equipped item level
		ShiftSkipsMerchant = true, -- skips auto sell and auto repair
		Restock = true, -- button on the merchant window, amounts per character in KkthnxUIDB.restock
		AutoSummon = false, -- after a short delay, out of combat
		AutoResurrect = false, -- out of combat
		AutoInvite = false, -- from friends and guild members
		WhisperInvite = false, -- invite whoever whispers the keyword below
		WhisperInviteWord = "inv",
		BattlegroundRelease = false,
	},

	QoL = {
		AlertSize = 24, -- shared by the center screen alerts
		CombatAlert = false, -- +Combat and -Combat text
		LowDurability = false, -- pulsing warning when gear is badly worn
		DurabilityThreshold = 25, -- percent
		BreathWarning = false, -- countdown and sound before drowning or fatigue runs out
		BreathWarningSeconds = 15, -- seconds left
		ShutdownWarning = true, -- countdown and sound before a server restart or shutdown
		PetMoodAlert = true, -- hunters: one line when the pet drops to Unhappy
		PetMoodContent = false, -- also when it drops to Content
		GroupDeath = false, -- "name DIED" for group members
		SecondaryStats = false, -- attack power, spell power, crit, hit and dodge, picked by class
		StatsSize = 13,
		RareAlert = false, -- rares that show on the minimap
		RareAlertSound = true,
		RareAlertChat = true, -- a map link in chat
		RareTreasures = false, -- treasures too, not only rare creatures
		RareSkipGrey = false, -- no alert for rares gray to you, they are still remembered
		RareCardSeconds = 20,
		BlockInvites = false, -- from strangers
		BlockRequests = false, -- also requests to join your group
		BlockSharedQuests = false, -- also quests a stranger in your group shares
		BlockGuildInvites = false, -- from strangers
		BlockWhispers = false, -- from strangers, /kk whispers lists them
		QuickDelete = false, -- fill in the typed word on the delete good item dialog
		LootSparkle = false, -- on lootable quest items, through graphics presets
		InteractIcons = false, -- the game's icons on herbs, ore and objects (Show All)
		MaxCameraDistance = false, -- the top of the game's own slider
		FishingBar = true, -- Fish and Lure buttons while a fishing pole is equipped
		FishingSounds = false, -- effects up, music and ambience off while fishing
		CancelBuffs = false, -- take off listed buffs such as costumes as soon as they land
		CancelBuffList = "16593, 16595", -- spell IDs, Noggenfogger slow fall and shrink
		FlightMap = true, -- flight masters open the flight map, Shift keeps the conversation
		FlightTimes = false, -- time flights, show them on the map and count down while flying
		FastLoot = false, -- all loot at once when the game would auto loot
		ConfirmBoPSolo = false, -- confirm bind on pickup loot, only while not in a group
		Reminders = false, -- clickable icons for what your character is missing
		ReminderSize = 36,
		ReminderBuffs = true, -- class self-buffs such as armors and Intellect
		ReminderWeapons = true, -- poisons, oils, stones and shaman imbues
		ReminderPet = true, -- hunter pet and warlock demon
		ReminderTalents = true, -- unspent talent points and spells to train
		ReminderGroupBuffs = true, -- the group buffs you give, with how many in range lack them
		ReminderFood = true, -- not Well Fed, in dungeons and raids
		ReminderFlask = false, -- no flask or elixir, in dungeons and raids
		ReminderTracking = true, -- Find Herbs or Find Minerals known and nothing tracked
		ReminderAmmo = true, -- a hunter with less than a stack
		ReminderWorld = true, -- the row in the open world
		ReminderDungeon = true, -- the row in dungeons
		ReminderRaid = true, -- the row in raids
		ReminderCombat = false, -- keep the row up in combat
		TrainAll = false, -- button on class and profession trainers
		QuestLevels = false, -- in NPC quest lists and quest text titles
		ForeverStar = true, -- gold star on quests original Classic did not have
		TradeInfo = false, -- label a trade partner as friend, guild member or stranger
		HideErrors = false, -- red error text, except the useful ones
		HideTips = false, -- tutorial pop ups and help tips
		QuestAnnounce = false, -- tell the group about accepted and finished quests
		QuestProgress = "MILESTONE", -- objective progress too: MILESTONE, DONE, EVERY step or OFF
		AchievementShot = false, -- screenshot when an achievement is earned
		LevelAnnouncer = false, -- say how long each level took
		LevelChannel = "LOCAL", -- LOCAL, PARTY or GUILD
		LevelMaxMessage = true, -- a special line at the maximum level
		AutoLog = false, -- combat logging in raids
	},

	AutoQuest = {
		Enable = true,
		Accept = true,
		TurnIn = true,
		RewardMode = "TAKE", -- on a choice of rewards: OFF, HIGHLIGHT the best seller, or TAKE it
		PreferUpgrades = false, -- a reward that upgrades worn gear before the best seller
		SkipGossip = true, -- click through a single-option gossip
		IgnoreTrivial = false, -- leave low-level (gray) quests alone
		Repeatable = false, -- daily and repeatable quests, which usually eat materials
		SkipGoldCost = true, -- leave quests that cost gold to hand in
		SkipRisky = true, -- leave escorts, path choices, reputation costs and mount picks to you
		SharedQuests = true, -- accept quests a party member shares
		Share = true, -- push accepted quests to the party
		BlockedNPCs = "", -- comma separated NPC IDs
		PauseKey = "SHIFT", -- hold to pause, NONE disables it
	},

	Chat = {
		Enable = true,
		Width = 420, -- Edit Mode also restores chat size, so we hold both
		Height = 180,
		Font = "Normal",
		FontSize = 13,
		FontOutline = false,
		TabSelector = "Arrows", -- Arrows, Brackets, Underline or None
		Fade = false,
		FadeTime = 15,
		IdleFade = false, -- dim the whole chat when idle, lift on hover
		IdleFadeAlpha = 0.25, -- opacity while idle
		MouseWheelScroll = true,
		ScrollReminder = true, -- a button counting new lines while the chat is scrolled up
		WhisperSound = true,
		HistoryPersist = true, -- recent player chat across a reload or relog
		RememberSent = true, -- the edit box arrows reach lines sent in earlier sessions
		ShortLines = false, -- "Loot: [item]" and "XP: +120" in place of the full sentences
		GroupLearned = true, -- a burst of "You have learned" lines prints as one line
		CoinIcons = true, -- on money everywhere (chat, bags, tooltips, merchant), set on the General page
		ChannelColorMemory = true, -- keep a channel's color when its number changes
		KeywordHighlight = true, -- your name and the keywords below
		KeywordList = "", -- extra keywords, comma separated
		KeywordOwnName = true, -- your own name counts as a keyword
		KeywordColor = { 1, 0.82, 0 },
		KeywordSound = true,
		KeywordCount = true, -- badge counting unread mentions
		Emojis = true, -- :) and :shortcodes: as small icons in player chat
		SkinBubbles = true, -- our border and background
		BubbleName = true, -- who is speaking, class colored
		BubbleChatColor = true, -- tint the shadow by chat type (party, raid, yell)
		ShortenChannels = true,
		NameLevels = false, -- [42:Name] for players whose level is known
		NameClassIcon = false, -- in front of a player's name
		NameRaceIcon = false, -- in front of a player's name
		ClassColorNames = true,
		ColorMentions = true, -- class color on group members' names inside messages
		URLLinks = true,
		CharacterCount = true, -- characters left to type, on the edit box
		HyperlinkTooltip = true,
		LootIcons = true, -- in front of links in loot messages
		LinkItemLevel = true, -- inside the brackets of weapon and armor links
		ChatBar = true,
		SideButtons = true, -- icon strip on the left of the chat
		SpamFilter = false,
		HideRepeatedAway = true, -- the same AFK or DND answer shows once in five minutes
		HideFleeEmotes = true, -- "attempts to run away in fear!" creature emotes
		GoldSpamFilter = true, -- hide gold seller and real-money ads from strangers
		-- Comma separated. Hides a line from a stranger that has any of them. The
		-- default holds what the ad filter scores too low on its own: account
		-- sales, paid leveling and casino ads. Only phrases sellers use, so trade
		-- and boost lines between players stay.
		BlockedWords = "powerleveling, power leveling, powerlevelling, power levelling, leveling service, levelling service, boosting service, boosting services, wts account, wts accounts, wts acc, selling account, selling accounts, selling my account, account for sale, accounts for sale, buy account, buy accounts, gold for cash, casino, free game time, onlyfans",
		LeaveChannelMenu = true, -- when right-clicking a channel name
		CopyButton = true,
		Timestamps = true,
		GradientBackdrop = true, -- the window backdrop, in whichever Style is picked
		Style = "Gradient", -- Gradient (fade and hairlines) or Panel (fill and border)
		BackdropAlpha = 0.6, -- 0.6 is the original fade
	},

	Tooltip = {
		Enable = true,
		CursorAnchor = false, -- instead of the default corner
		CursorOutsideInstances = false, -- back to the corner in dungeons, raids and PvP
		HideInCombat = false,
		ClassColorName = true,
		HealthValue = true,
		HealthBarPosition = "TOP", -- TOP or BOTTOM, outside the tooltip
		ShowTarget = true,
		ShowGuild = true, -- <Guild> line for players
		ShowItemLevel = true, -- on players, by inspecting
		ItemLevelOnShift = false, -- only look it up while Shift is held
		ShowIDs = true, -- spell, item, currency and mount IDs
		GatherSkill = true, -- skill a herb or ore node needs, colored by skill-up chance
		ShowItemCount = true, -- in the bags and the bank
		ShowAltItemCount = true, -- your other characters on this realm
		QuestItemInfo = true, -- name and status of the quest a bag item starts
		ShowIcons = true, -- beside the tooltip title
		ShortStats = true, -- green "Equip:" sentences as short stats, "Equip: +1% Crit" (English clients)
		ShowMountSource = true, -- collection status and source on a mount buff (hold Shift)
		BorderColor = true, -- by item quality
		ShowMount = false, -- the mount a player is riding, off since it clutters player tooltips
		ShowRole = true, -- for group members
		ShowFactionIcon = true, -- faction crest on the name, hides the faction line
		ShowRaidIcon = true, -- ahead of the unit name
		ShowTargetedBy = true, -- who in your group is targeting this unit
		ShowTitle = true, -- the player's title (PvP name)
		HidePvP = true, -- hide the big red PvP line
		UnitFrameHint = true, -- the "right click for frame settings" line on unit frame tooltips
	},
}
