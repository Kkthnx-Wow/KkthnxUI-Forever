--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/Defaults.lua
	Purpose:
		The default value tree for every user facing setting. Core/Config.lua
		deep merges the active profile onto a copy of this tree and exposes the
		result as C. Add new settings here first so profiles pick them up.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

-- Debuffs kept off enemy nameplates by default. The shared part only shows with
-- Only My Debuffs off: Honorless Target, Recently Bandaged (two IDs), Forbearance,
-- Weakened Soul, Resurrection Sickness and Deserter. The class part is your own
-- passive procs: the Frost and Ice Armor and Improved Blizzard chills for mages,
-- the Aftermath daze for warlocks. IDs from the Forever 1.60.1.71091 spell data.
local HIDDEN_DEBUFFS_SHARED = "2479, 11196, 1305047, 25771, 6788, 15007, 26013"
local HIDDEN_DEBUFFS_CLASS = {
	MAGE = "6136, 7321, 12484",
	WARLOCK = "18118",
}
-- Debuffs a whole group shares, shown on enemy plates from any other caster
-- while Only My Debuffs is on, every rank, from the Forever 1.60.1.71091 spell
-- data. Without these a warrior never saw another warrior's Sunder stacks. The
-- curses are here because one warlock owns each curse in a group. Faerie Fire
-- (Feral) has no spell entry on this client, so only the caster form is listed.
-- Winter's Chill, Improved Scorch, Improved Shadow Bolt and Shadow Weaving only
-- help their own caster on Forever, so a mage or priest has nothing to share.
local SHARED_DEBUFFS = {
	-- Sunder Armor, Thunder Clap, Demoralizing Shout
	WARRIOR = "7386, 7405, 8380, 11596, 11597, 6343, 8198, 8204, 8205, 11580, 11581, 1160, 6190, 11554, 11555, 11556",
	-- Curses of Recklessness, the Elements, Tongues and Weakness
	WARLOCK = "704, 7658, 7659, 11717, 440892, 1311676, 1311677, 1311680, 1714, 11719, 702, 1108, 6205, 7646, 11707, 11708",
	-- Faerie Fire, Demoralizing Roar
	DRUID = "770, 778, 9749, 9907, 99, 1735, 9490, 9747, 9898",
	-- Expose Armor
	ROGUE = "8647, 8649, 8650, 11197, 11198",
	-- Hunter's Mark
	HUNTER = "1130, 14323, 14324, 14325",
	-- Judgements of the Crusader, Light, Wisdom and Justice
	PALADIN = "21183, 20188, 20300, 20301, 20302, 20303, 20185, 20344, 20345, 20346, 20186, 20354, 20355, 20184",
}

local function HiddenDebuffsFor(class)
	local own = HIDDEN_DEBUFFS_CLASS[class]
	return own and (HIDDEN_DEBUFFS_SHARED .. ", " .. own) or HIDDEN_DEBUFFS_SHARED
end

local function SharedDebuffsFor(class)
	return SHARED_DEBUFFS[class] or ""
end

-- Both lists are kept per class, keyed by class token. A profile is shared by
-- every character on it, and one string for all of them showed a warrior's
-- Sunder list on a mage. Every class has its default here, so a list only
-- saves when that class changed it.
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

-- Stored on the engine so Core/Config.lua can read it without a global.
K.ConfigDefaults = {
	General = {
		AutoScale = true,
		UIScale = 0.71,
		BorderStyle = "KkthnxUI",
		BorderColor = { 1, 1, 1, 1 },
		BackdropColor = { 0.090, 0.114, 0.149 }, -- colour of the window backdrop gradient; its fade and opacity stay
		ForeverGold = false, -- use Forever's own gold trim instead of BorderColor
		ClassBorder = false, -- each character's class color instead of BorderColor
		Font = "Normal",
		FontOutline = true,
		BlizzardFonts = false, -- Blizzard's own windows take the font above (typeface only)
		WelcomeMessage = true,
		HolidaySnow = true, -- snow falls in the options window in December
		VersionCheck = true, -- tell me when a guild or group member runs a newer version
		CoordPrecision = "Game", -- Game follows the game's coordinates setting, Tenths and Whole force one
	},

	ActionBar = {
		Enable = true,
		ShowGrid = true,
		AutoUpgradeRanks = true, -- swap a newly learned spell rank into the slots holding a lower rank
		SwingSweep = true, -- main hand swing sweep on Heroic Strike, Cleave, Maul and Raptor Strike buttons
		RangeColoring = "button", -- how out-of-range shows: button, hotkey, or none
		RangeColor = { 0.8, 0.1, 0.1 }, -- out-of-range tint
		ManaColor = { 0.5, 0.5, 1.0 }, -- out-of-mana tint
		KeyDown = "Default", -- Default follows the game setting, Press casts on key press, Release on key release
		ProcGlow = "Auto", -- spell-activation glow style: Auto (follows the border style), Pixel, Autocast, or Default
		CastVisuals = true, -- cast fill, finish and interrupt flash, and target pulse on the casting button
		Font = "Normal",
		FontSize = 12,
		FontFlag = "OUTLINE",
		-- Each bar is fully self-contained, with size, spacing, layout, opacity,
		-- mouseover fade, and its own text toggles. Sizes and spacing match the
		-- original KkthnxUI (38px buttons, 6px spacing).
		Bar1 = { Enable = true, Buttons = 12, PerRow = 12, Size = 38, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar2 = { Enable = true, Buttons = 12, PerRow = 12, Size = 38, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar3 = { Enable = true, Buttons = 12, PerRow = 12, Size = 38, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar4 = { Enable = true, Buttons = 12, PerRow = 1, Size = 38, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar5 = { Enable = true, Buttons = 12, PerRow = 1, Size = 38, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		-- Bars 6-8 are the extra multibars, off by default so they do not clutter.
		Bar6 = { Enable = false, Buttons = 12, PerRow = 12, Size = 34, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar7 = { Enable = false, Buttons = 12, PerRow = 12, Size = 34, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		Bar8 = { Enable = false, Buttons = 12, PerRow = 12, Size = 34, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true, MacroName = true, Count = true },
		-- Pet, stance, and the extra/zone ability button.
		PetBar = { Enable = true, PerRow = 10, Size = 30, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true },
		StanceBar = { Enable = true, PerRow = 10, Size = 30, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true },
		AspectBar = { Enable = true, PerRow = 10, Size = 30, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true },
		TotemBar = { Enable = true, PerRow = 10, Size = 30, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true },
		PossessBar = { Enable = true, PerRow = 2, Size = 30, Space = 6, Alpha = 1, Mouseover = false, MouseoverCombat = true, FadeCombat = false, HotKey = true },
		ExtraBar = { Enable = true, Size = 46 },
		-- One bindable button for the usable item of the nearest quest in your zone.
		QuestButton = { Enable = true },
	},

	-- Unit frame geometry follows the original KkthnxUI. Health and power are two
	-- separate bordered bars stacked with a 6px gap, so a unit's outer height is
	-- Height + 6 + PowerHeight. Portraits are detached boxes beside the frame.
	Unitframe = {
		Enable = true,
		Texture = "KkthnxUI Forever",
		-- Default green, Class (class and reaction), Gradient (red to green by
		-- health), Dark (charcoal over light grey, the unit's colour on the power bar).
		HealthColor = "Default",
		ClassColorBorder = false,
		ThreatHealthColor = false, -- colour enemy health bars by your threat instead of reaction
		BarBackdrop = true,
		Portrait = true,
		PortraitStyle = "3D", -- 3D, 2D, Class, ClassArt, ClassCrayon
		PortraitPosition = "Beside", -- Beside the frame, or Overlay faded on the health bar
		PortraitOverlayAlpha = 0.35,
		ClassIconPlayersOnly = true, -- class portrait styles: NPCs and mobs show their face
		Smooth = true,
		HealthPrediction = true,
		RangeFade = true, -- dim units that are out of range
		RangeAlpha = 0.4, -- how faded an out-of-range unit gets
		GroupDispelOnly = true, -- party/raid debuffs, what your raid can dispel, plus boss mechanics
		AuraWatch = true, -- corner dots on party/raid frames for your tracked heals
		QuestieTargetIcon = true, -- with Questie loaded, its objective icon beside the target frame

		-- Text formatting shared by the units below.
		HealthFormat = "Both", -- None, Current, Percent, Both
		PowerFormat = "Current", -- None, Current, Percent, Both
		NameColor = true,
		NameLength = 18,
		FirstNameOnly = false, -- drop the surname from player names (raid frames always do)

		-- Custom power bar colours, applied over the oUF defaults. Keyed by power
		-- token so both unit frames and nameplates use them.
		-- Blizzard's hues, with the pure primaries softened so they do not glare
		-- on the dark bars. Mana uses the lighter blue Blizzard gives its own
		-- nameplate mana bar, and stays apart from the accent and the mage colour.
		PowerColors = {
			MANA = { 0.18, 0.36, 0.95 },
			RAGE = { 0.89, 0.18, 0.18 },
			FOCUS = { 1.00, 0.55, 0.25 },
			ENERGY = { 1.00, 0.90, 0.25 },
		},
		-- Reaction colours, indexed 1 (hated) to 8 (exalted). Blizzard's red,
		-- orange, yellow and green, softened the same way. Like Blizzard, every
		-- friendly standing is the same green.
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

		Player = { Enable = true, Width = 218, Height = 40, PowerHeight = 16, ShowPower = true, Buffs = false, BuffsAbove = false, Debuffs = true, ClassPower = true, AdditionalPower = true, ShowName = false, ShowLevel = true, HideMaxLevel = false, PowerTick = true, FiveSecondRule = true, CostPrediction = true, Totems = true, TotemIcons = true, PvPIcon = true, GroupStatus = true, DispelHighlight = true },
		Target = { Enable = true, Width = 218, Height = 40, PowerHeight = 16, ShowPower = true, Buffs = true, BuffsAbove = false, Debuffs = true, PvPIcon = true, Threat = false, GroupStatus = true },
		TargetOfTarget = { Enable = true, Width = 100, Height = 18, PowerHeight = 10, ShowPower = true },
		Pet = { Enable = true, Width = 100, Height = 18, PowerHeight = 10, ShowPower = true, Debuffs = false, Happiness = true, FeedMenu = true, DispelHighlight = true },
		Focus = { Enable = true, Width = 204, Height = 34, PowerHeight = 14, ShowPower = true, Debuffs = true, Buffs = false, BuffsAbove = true, PvPIcon = false, GroupStatus = true },
		FocusTarget = { Enable = true, Width = 100, Height = 18, PowerHeight = 10, ShowPower = true },
		Party = { Enable = true, Width = 150, Height = 26, PowerHeight = 10, ShowPower = true, ShowSolo = false, ShowPlayer = true, SortByRole = false, Debuffs = true, DispelHighlight = true, Portrait = true, PortraitStyle = "Default", Castbar = true, RaidStyle = false, Spacing = 6, RoleIcon = true, HealthText = "Default", NameLength = 0, ShowPets = false, ShowTargets = false, BigDefensive = false },
		-- Height is the health bar, the power bar (PowerHeight) sits below it with a
		-- PowerGap so the two read as separate bars. PowerMode: All, Mana, Healer, or None.
		Raid = { Enable = true, Width = 80, Height = 30, PowerHeight = 6, PowerGap = 6, PowerMode = "All", GroupsPerRow = 5, GroupBy = "GROUP", RaidWide = false, SortDirection = "ASC", Orientation = "DOWN_RIGHT", DispelHighlight = true, ShowGroupNumber = true, Debuffs = false, DebuffSize = 16, DebuffCount = 3, HealthText = "None", NameLength = 7, SortBy = "INDEX", Spacing = 6, RoleIcon = true, BigRaid = false, BigRaidHeight = 20, BigDefensive = false, ShowTanks = false, ShowPets = false },
		-- Spacing is the clear gap above each frame's name strip and castbar, the
		-- layout adds their height itself.
		Boss = { Enable = true, Width = 150, Height = 24, PowerHeight = 10, ShowPower = true, Spacing = 6, Debuffs = true, Castbar = true, Portrait = true },
		-- Battleground flag carriers and arena opponents, the target frame look at a
		-- smaller size. Spacing works as on the boss frames.
		Arena = { Enable = true, Width = 170, Height = 26, PowerHeight = 10, ShowPower = true, Spacing = 6, Debuffs = true, Castbar = true, Portrait = true, PvPIcon = true },

		Auras = {
			-- Spacing is the UI's one 6 pixel gap. The frame widths are picked so a
			-- full row ends flush, since seven 26 pixel icons span the 218 pixel player and
			-- target, seven 24 pixel ones the 204 pixel focus.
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

		-- Main hand, off hand and ranged swing bars, each on its own mover.
		Swing = {
			Enable = true,
			Spark = true,
			Icon = true, -- the equipped weapon's icon left of each bar
			Drain = false, -- empty the bar as the swing runs instead of filling it
			RangeCheck = true, -- dim a bar once its swing ends while the target is out of reach
			RangeAlpha = 0.4,
			HasteAdjust = true, -- stretch or shrink a running swing when attack speed changes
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
				Color = { 0.62, 0.48, 0.86 }, -- violet, so the two hands read apart. A chosen exception to the palette tokens.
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
			ShowTicks = true, -- tick marks on your own channels
			ShowPushback = true, -- seconds a hit added to your cast or took from your channel
			TimeToHold = 0.4,
			PlayerWidth = 256,
			PlayerHeight = 28,
			TargetWidth = 244,
			TargetHeight = 40,
			FocusWidth = 208,
			FocusHeight = 24,
		},

		-- Distance to the target as a band of yards, tinted by what of yours reaches
		RangeDisplay = {
			Enable = false,
			Mode = "auto", -- auto, melee or ranged: which attack counts as your main one
			Friendly = true, -- also show it for friendly targets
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
		ShowBorder = true, -- our border around the map
		ShowLocation = true, -- zone name, top of the map
		LocationFontSize = 12,
		ShowClock = true, -- time datatext, bottom of the map
		ClockFontSize = 12,
		ShowCoords = true, -- player coordinates, centered below the map
		ShowPerformance = true, -- framerate and latency datatext, movable
		PerformanceFontSize = 13,
		PerformanceSeparator = "-", -- what sits between the fps and ms readings
		PerformanceLabelColor = "White", -- White, Class, or Custom, for the fps and ms labels
		PerformanceCustomColor = { 1, 1, 1 }, -- used when the label colour is Custom
		ZoomResetDelay = 0, -- seconds of no wheel input before zoom snaps back out, 0 = off
		VolumeWheel = true, -- Ctrl + mouse wheel over the map changes the master volume
		MouseoverFade = false, -- fade the map out until you hover it
		FadeAlpha = 0.25, -- alpha while faded
		CollectButtons = true,
		ButtonCorner = "BOTTOMLEFT", -- corner the button-collector bracket sits in
		CollectedButtonSize = 22, -- size of each addon button in the collector flyout
	},

	WorldMap = {
		Enable = true,
		SmallerMap = false, -- shrink the maximized map so it does not cover the screen, off because resizing the map from addon code taints its pin layout
		Scale = 0.9,
		Coordinates = true, -- player and cursor coordinates in a corner of the map
		CoordPosition = "BOTTOMLEFT",
		Reveal = false, -- draw unexplored map areas (toggle on the map itself)
		RevealDim = true, -- dim the revealed areas so explored ground still stands out
		ZoneLevels = true, -- level range of the hovered zone on a continent map
		TravelPins = true, -- flight masters, entrances and transports on the world map
		TravelFlight = true, -- flight masters of your faction
		TravelDungeon = true, -- dungeon entrances
		TravelRaid = true, -- raid entrances
		TravelTransport = true, -- boats, zeppelins, trams and portals you captured with /kk mappin
		TravelSpirit = true, -- spirit healers (thott.bot positions)
		TravelInn = true, -- innkeepers of your faction (thott.bot positions)
		TravelTrainer = true, -- trainers for your class and professions (thott.bot positions)
		TravelCamp = true, -- starting zone campfires of your faction (thott.bot positions)
		TravelTrail = true, -- the next hiding place on the Cozy Sleeping Bag's quest chain
		TravelRares = true, -- rares you have met, where you last saw each one
		Waypoints = true, -- /way and Alt+click on the map set the game's own super-tracked waypoint
		ArrivalTime = true, -- time to arrive under the on-screen navigation distance
		NavMarker = true, -- our own on-screen marker for a tracked waypoint, Forever's own stays invisible
		FadeWhileMoving = false, -- fade the world map and zone map while moving, in place of the game's fixed fade
		FadeAlpha = 0.4, -- opacity the maps fade to while moving
		ZoneMapSkin = true, -- our border and close button on the Shift+M zone map
		ZoneMapScale = 1, -- size of the Shift+M zone map
	},

	Nameplate = {
		Enable = true,
		Width = 154, -- five 26 pixel debuffs with the 6 pixel gap span it exactly
		Height = 14,
		NameSize = 12,
		ClassColor = true,
		ShowHealthText = true,
		ShowPower = false, -- thin mana, rage or energy bar along the bottom of the health bar
		ShowQuestIcon = true,
		QuestShowParty = false, -- also mark NPCs on a party member's quest (greyed)
		QuestTypeIcons = true, -- sword for kill, bag for loot, hand for use, in place of the plain marker
		QuestProgressFormat = "Completed", -- Completed (3/7) or Remaining (4)
		QuestProgressOnTarget = false, -- only show the progress text on your target
		QuestieIcons = true, -- with Questie loaded, show its objective icon in our marker and turn off its own plate icons

		ShowClassification = true,
		FriendlyNameOnly = true,
		ShowFriendlyNPCs = true, -- plates on friendly NPCs, drawn as a name only
		EnemyCombatOnly = false, -- enemy plates hidden out of combat
		FriendlyCombatHide = false, -- friendly player and NPC plates hidden while fighting
		FriendlyLevel = true, -- level in front of the name on name-only plates
		ShowGuildName = true,
		FriendlyClassIcon = true, -- class icon beside friendly player names, tank or healer icon for group roles
		TotemBadges = true, -- totems as a small round icon ringed in their element's colour, not a full plate
		MinionBadges = false, -- enemy pets and guardians as a badge too
		BadgeSize = 22,
		ShowCastbar = true,
		CastbarHeight = 14, -- matches the health bar so a cast does not outweigh it
		InterruptName = true, -- "Interrupted: Name" on a kicked cast, held a moment so it can be read
		CastTarget = true, -- who an enemy cast is aimed at, under the castbar
		CastOnYou = true, -- red glow around a cast aimed at you
		CastImportant = true, -- purple glow around a spell the game calls important
		ShowDebuffs = true,
		OnlyMyDebuffs = true,
		HiddenDebuffs = PerClass(HiddenDebuffsFor), -- per class, spell IDs kept off the debuff row, enemy plates only
		SharedDebuffs = PerClass(SharedDebuffsFor), -- per class, group debuffs shown from any caster, with Only My Debuffs
		CrowdControl = true, -- other players' crowd control on the plate, with Only My Debuffs
		CrowdControlIcon = "Beside", -- crowd control as one large icon: Beside the plate, Above the name, or Off to keep it in the row
		CrowdControlSize = 30,
		DebuffAlign = "Left", -- Left, or Centre to grow the debuff and buff rows out from the middle of the plate
		EnemyBuffs = true, -- enemy buffs your class can remove, in a row above the debuffs
		TargetHighlight = true,
		TargetArrows = "Chevrons", -- arrows beside the target's bar: Chevrons, Barbed, Solid, Spearheads, Winged, Daggers, Framed or Off
		TargetArrowSize = 20,
		TargetArrowColor = "Gold", -- Gold, White, Class (yours) or Reaction (the target's)
		TargetPower = true, -- your class resource on the target's nameplate
		ThreatColor = true,
		ThreatHealthColor = false, -- colour enemy health bars by your threat instead of reaction
		RoleColors = false, -- colour hostile plates by caster or melee so casters stand out
		-- Muted plum, kept clear of the accent, mana, the blue and purple classes and
		-- FocusColor, at the same brightness as MeleeColor so neither plate shouts.
		CasterColor = { 0.68, 0.34, 0.66 }, -- health colour for caster enemies
		MeleeColor = { 0.85, 0.4, 0.3 }, -- health colour for melee enemies
		ExecuteRange = 0, -- tint enemy health under this percent, 0 is off
		FocusHighlight = false, -- colour your focus's health bar
		FocusColor = { 0.85, 0.45, 1 },
		NonTargetAlpha = 1, -- alpha of the other plates while you have a target, 1 is off
		RangeFade = false, -- fade enemy plates out of reach of your attacks, your target never fades
		RangeFadeAlpha = 0.5, -- opacity of an enemy plate out of reach
		ExecuteColor = { 0.6, 0.3, 1 }, -- violet, stands apart from red enemies and yellow neutrals
		MaxDistance = 60,
		MaxAuras = 5,
		AuraSize = 26,
		AuraSpacing = 6,
		PrivateAuras = true, -- Blizzard private auras (boss mechanics) on the plate
		PrivateAuraSize = 28,
		-- Custom health colours for priority mobs, keyed by npcID -> { r, g, b }.
		CustomColors = {},
	},

	Auras = {
		Enable = true,
		BuffSize = 30,
		DebuffSize = 38, -- kept two steps larger than the buffs so debuffs stand out
		PerRow = 14,
		Spacing = 6,
		WeaponEnchant = true,
		TimerClassColor = true, -- the m, h and d after a timer in your class color
		SortMethod = "Default", -- Default (yours first, then order gained), Time or Name
		SortReverse = false,
	},

	Cooldown = {
		Enable = true, -- Blizzard's native countdown numbers (the only ones that
		-- can read the secret cooldown duration on 12.1)
	},

	CombatText = {
		Enable = false, -- scrolling combat text; off until chosen, it turns the game's own floating text off while on
		FontSize = 18,
		CritScale = 1.5,
		Icons = true, -- spell icon beside outgoing hits
		SchoolColors = true, -- colour outgoing hits by spell school
		ShortNumbers = false, -- 12.3K in place of 12,345
		CritHighlight = false, -- crits in the highlight colour
		IncomingStyle = "ARC", -- ARC, STRAIGHT or STATIC
		OutgoingStyle = "ARC",
		AlertStyle = "STRAIGHT",
		IncomingDamage = true,
		IncomingHeals = true,
		IncomingAvoids = true,
		Outgoing = true,
		OutgoingInGroup = false, -- in a group the target's hits include your groupmates'
		CombatState = true, -- +Combat / -Combat, only when the QoL Combat Alert is off
		LowHealth = true,
		LowHealthPercent = 35,
		CooldownAlerts = true,
		CooldownList = "", -- comma separated spell IDs
	},

	-- Blizzard frame skins.
	Skins = {
		CharacterFrames = true, -- class background behind the model on the Character and Inspect windows
		CharacterFramesWide = true, -- give the paper doll tab and the inspect window more width for the model
		InspectItemLevel = true, -- the inspected player's average item level on the inspect window
		GearInfo = true, -- red marker for a missing enchant and the gems beside each slot
		DurabilityTab = true, -- durability under the character window, with the damaged gear on hover
		CharacterSlots = true, -- our slot look, quality border and item level on the character and inspect frames
		SocialColors = true, -- class/difficulty colour the Friends and Who panels
		LossOfControl = true, -- the stun, silence and fear alert in the middle of the screen
		MirrorTimers = true, -- breath, fatigue and feign death bars and the start countdown bar in our style
		GameMenu = true, -- skin the pause menu and add a KkthnxUI options button
		Popups = true, -- confirmation popups, ready and role checks, quest timers in the game menu's look
		ObjectiveTracker = false, -- tidy the quest tracker header/minimise and recolour its bars, off while the scenario tracker taint reports are open
		ObjectiveTrackerClassColor = true, -- class colour the tracker bars instead of the accent
		DamageMeter = true, -- the game's own damage meter in our bar, border, font and panel style
		Professions = true, -- profession rank bars in our bar texture, a colour per profession
		SpellBook = true, -- spellbook and flyout icons in our border, with our hover, pulse and trainable glows
		Details = true, -- offer a KkthnxUI skin in the damage meter's skin list, nothing changes until it is picked
	},

	-- Movable, reskinned micro menu.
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
		Friends = true, -- the friends list on the social button by the chat window
		Character = true, -- gear, gold earned and spent, every character's gold
	},

	-- Movable, reskinned bag bar.
	BagBar = {
		Enable = true,
		ButtonSize = 30,
		Spacing = 6,
		Orientation = "HORIZONTAL", -- HORIZONTAL or VERTICAL
		Order = "DEFAULT", -- DEFAULT puts the backpack first, REVERSE puts it last
		ShowKeyring = true, -- the keyring button, when the client has one
		ShowFreeSlots = true, -- free bag slots on the backpack button
		AmmoTotal = true, -- all the equipped ammo in your bags on a quiver or ammo pouch
		HideStock = true, -- hide the game's own bag bar while ours is off
	},

	-- All-in-one bag and bank replacement, auto categorised.
	Bags = {
		Enable = true,
		ButtonSize = 34,
		Spacing = 6,
		BagsPerRow = 12,
		Categories = true, -- group items into New/Junk/Equipment/etc.
		MergeStacks = false, -- fold duplicate stackable items into one button
		ShowAllEmpty = false, -- every empty slot as its own button instead of one counting button
		GroupGearBySlot = false, -- split gear into per equipment slot shelves
		ShowItemLevel = true, -- item level on equippable gear
		PawnArrows = true, -- Pawn upgrade arrows on gear (only if Pawn is installed)
		QuestColor = true, -- quest-yellow border on quest items, ! bang on starters
		ReagentBagSection = true, -- group the reagent pouch into its own section
		DetachReagentBag = false, -- give the reagent pouch its own window
		ShowBagBar = true, -- bag slot strip state, set only by the bag window's toggle button
		ShowItemBind = true, -- BoE / BoA marker on bind-on-equip gear
		ShowNewItems = true, -- glow freshly looted items
		ShowCurrencies = true, -- tracked currency row along the bottom
		JunkIcon = true, -- coin marker on grey items
		ShowEquipmentSet = false, -- marker on items that belong to a saved equipment set
		DesaturateJunk = false, -- grey out the icon of vendor trash
		TintUnusable = true, -- red icon on weapons and armor you cannot use
		DeleteButton = true, -- show the delete-cheapest-junk button
		StackOnOpen = false, -- combine partial stacks each time the bags open
		FadeQuestDone = true, -- half fade quest items no quest in the log still needs
		JunkList = {}, -- itemID -> true, items the player flagged as junk
		ReverseSort = false, -- newest items to the top-left instead
		AutoDepositReagents = false, -- push reagents to the bank on opening it
		Collapsed = {}, -- section key -> true when the player folded it away
		Favorites = {}, -- itemID -> true, pinned to their own section on top
		Groups = {}, -- group name -> order, categories folded under one header
		CategoryGroup = {}, -- category key -> group name it belongs to
		CustomCategories = {}, -- custom category key -> display name
		ItemAssignments = {}, -- itemID -> category key the player pinned it to
		SortOrder = {}, -- section or "group:" key -> position among its siblings, set from the bag sections panel
		DisabledCategories = {}, -- section key -> true when turned off, its items fall through to the next section
	},

	-- Movable experience / reputation / honor progress bar.
	ExpRep = {
		Enable = true,
		Width = 400,
		Height = 14,
		FontSize = 11,
		ShowText = true,
		TextOnHover = false, -- bar text only while the pointer is over the bar
		LevelingStats = true, -- XP per hour, time and kills to level in the tooltip
		QuestXP = true, -- show the XP of quests ready to hand in on the bar
		ShowRested = true,
		ClassColor = false, -- experience fill in your class colour instead of blue
		Fade = false,
		FadeOpacity = 0,
		FadeCombat = true,
		FadeTarget = false,
	},

	-- Collect Blizzard's alert popups on one movable anchor.
	AlertFrames = {
		Enable = true,
		StackSpacing = 0, -- gap between stacked alerts (negative overlaps art padding)
	},

	-- Group pull timer on /pull (alias /pc).
	PullCountdown = {
		Enable = true,
		Seconds = 10, -- used when /pull is typed with no number
	},

	-- The group tools panel, with ready check, role check, pull timer, world markers, and
	-- target icons, shown only while in a group.
	GroupTools = {
		Enable = true,
		PullTime = 8, -- default pull-timer countdown in seconds
		FinderRows = true, -- leader level, level colours, friends, guild and age on group finder rows
		FinderWhisper = false, -- fill in a request when you whisper a group from the group finder
		FinderWhisperText = "Hi, level {level} {class} {role} here. Room for me in {activity}?",
		PlayerNotes = true, -- private notes on players, set from their right-click menu
	},

	-- Our own compact loot window, replacing the stock pick-up list.
	Loot = {
		Enable = true,
		IconSize = 32, -- height of each loot row and its icon
		Width = 232, -- minimum window width, grown to fit the longest item name
		UnderMouse = false, -- open the window at the cursor instead of the saved spot
		RollFrames = true, -- compact group loot roll bars in place of the game's roll frames
		RollWidth = 380, -- room for the name beside four buttons and the BoP tag
		RollHeight = 26,
		RollResults = true, -- the group's picks, rolls and winner on each roll bar
	},

	-- Tint already-known collectibles green at vendors, AH, and guild bank.
	AlreadyKnown = {
		Enable = true,
	},

	-- Odds and ends that do not belong to a bigger system.
	Misc = {
		EnhancedMail = false, -- collect gold only, take all, and an attachment tooltip
		MoveFrames = false, -- drag Blizzard windows for the session, nothing saved
		MoveFramesScale = true, -- Ctrl + mouse wheel sizes a window for the session, nothing saved
		MoveFramesWorldMap = true, -- drag the windowed world map by its title row too

		AFKScreen = true, -- a full-screen view with your character while you are away
		AFKSpin = true, -- turn the camera slowly behind the AFK screen
		AFKFacts = true, -- turn through short facts and tips on the AFK screen
		AFKRested = true, -- show the rested bonus gained while away on the AFK screen's card
		AFKMail = true, -- add a line to the AFK screen's messages when new mail arrives
		DeathLog = true, -- keep what hit you in your last five deaths this session, /kkdeath to read it

		FocusModifier = "None", -- None, Shift, Ctrl or Alt, sets focus on a modified click
		FocusButton = "Left", -- Left, Right or Middle

		GCDBar = false, -- a bar tracking the global cooldown
		GCDBarWidth = 220,
		GCDBarHeight = 10,
		GCDBarIcon = true, -- show the icon of the spell that started the cooldown
		GCDBarIconSize = 24,
		GCDBarDrain = true, -- drain the bar as the cooldown runs out, rather than fill it
		GCDBarAlpha = 1, -- opacity while in combat
		GCDBarRestAlpha = 0.5, -- opacity out of combat
		GCDBarClassColor = true,
		GCDBarColor = { 0.36, 0.55, 0.81 }, -- used when class colour is off

		CursorTrail = false, -- a trail behind the mouse pointer
		CursorTrailStyle = "Comet", -- Ribbon, Particles or Comet
		CursorTrailLength = 48, -- most trail points on screen at once
		CursorTrailSpacing = 8, -- pixels the pointer must travel before another point is dropped
		CursorTrailLifetime = 0.45, -- seconds a point takes to fade out
		CursorTrailShape = "IconGlow", -- particle and spark art, a key in C.Media.TrailGlows
		CursorTrailRibbon = "GlowLine", -- ribbon art, a key in C.Media.TrailRibbons
		CursorTrailSize = 18, -- particle size and ribbon width
		CursorTrailAlpha = 0.85,
		CursorTrailShrink = true, -- taper the ribbon and shrink particles as they fade
		CursorTrailDrift = true, -- particles drift apart as they fade
		CursorTrailTwinkle = true, -- particles flicker as they fade
		CursorTrailHead = true, -- a glow on the pointer itself
		CursorTrailHeadShape = "IconGlow",
		CursorTrailHeadSize = 34,
		CursorTrailCombat = false, -- only show the trail while in combat
		CursorTrailHideTurning = true, -- hide it while turning or looking with the mouse
		CursorTrailClassColor = true,
		CursorTrailColor = { 0.36, 0.55, 0.81 }, -- used when class colour is off
		CursorTrailFade = false, -- shift from the trail colour to the tail colour as it fades
		CursorTrailTailColor = { 0.95, 0.69, 0.26 },
	},

	-- Small quality-of-life automations.
	Automation = {
		Enable = true,
		DeclineDuels = true, -- decline player duel requests
		SkipCinematics = false, -- skip cinematics and movies (off so story is not lost)
		AutoRepair = true, -- repair all gear at a repair-capable merchant
		RepairGuildFunds = false, -- spend guild bank money first when allowed
		SellJunk = false, -- sell grey items when a merchant opens, independent of the bags
		SellFlagged = true, -- the auto sell also sells items the player flagged as junk
		SellSafe = false, -- sell at most what the buyback list holds per merchant visit
		SellOldGear = false, -- also sell soulbound gear far below what is equipped
		SellOldGearPercent = 50, -- outgrown below this percent of the equipped item level
		ShiftSkipsMerchant = true, -- holding Shift as a merchant opens skips auto sell and auto repair
		Restock = true, -- Restock button at the top of the merchant window, amounts kept per character in KkthnxUIDB.restock
		AutoSummon = false, -- accept a summon after a short delay, out of combat
		AutoResurrect = false, -- accept a resurrection request, out of combat
		AutoInvite = false, -- accept group invites from friends and guild members
		WhisperInvite = false, -- invite whoever whispers the keyword below
		WhisperInviteWord = "inv",
		BattlegroundRelease = false, -- release your spirit on death in a battleground
	},

	-- Small quality of life features, most off until switched on.
	QoL = {
		AlertSize = 24, -- text size shared by the centre screen alerts
		CombatAlert = false, -- +Combat and -Combat text
		LowDurability = false, -- pulsing warning when gear is badly worn
		DurabilityThreshold = 25, -- warn below this percentage
		BreathWarning = false, -- countdown and sound before drowning or fatigue runs out
		BreathWarningSeconds = 15, -- warn with this many seconds left
		ShutdownWarning = true, -- countdown and sound when the server announces a restart or shutdown
		PetMoodAlert = true, -- hunters: one line when the pet drops to Unhappy
		PetMoodContent = false, -- also when it drops to Content
		GroupDeath = false, -- "name DIED" when a group member dies
		SecondaryStats = false, -- attack power, spell power, crit, hit and dodge readout, picked by class
		StatsSize = 13, -- text size of the stats readout
		RareAlert = false, -- announce rares that show on the minimap
		RareAlertSound = true, -- play a sound with the rare alert
		RareAlertChat = true, -- print a map link in chat with the rare alert
		RareTreasures = false, -- alert treasures too, not only rare creatures
		RareSkipGrey = false, -- no alert for rares grey to you, they are still remembered
		RareCardSeconds = 20, -- how long the rare alert card stays up
		BlockInvites = false, -- turn away group invites from strangers
		BlockRequests = false, -- also turn away requests to join your group
		BlockSharedQuests = false, -- also turn away quests a stranger in your group shares
		BlockGuildInvites = false, -- turn away guild invites from strangers
		BlockWhispers = false, -- hide whispers from strangers, /kk whispers lists them
		QuickDelete = false, -- fill in the typed word on the delete good item dialog
		LootSparkle = false, -- keep the sparkle on lootable quest items through graphics presets
		InteractIcons = false, -- the game's interact icons on herbs, ore and objects (Show All)
		MaxCameraDistance = false, -- raise the camera distance setting to the top of the game's own slider
		FishingBar = true, -- Fish and Lure buttons while a fishing pole is equipped
		FishingSounds = false, -- effects up, music and ambience off while fishing
		CancelBuffs = false, -- take off listed buffs such as costumes as soon as they land
		CancelBuffList = "16593, 16595", -- spell IDs, Noggenfogger slow fall and shrink
		FlightMap = true, -- talking to a flight master opens the flight map, Shift keeps the conversation
		FlightTimes = false, -- time flights, show them on the flight map and count down while flying
		FastLoot = false, -- take all loot at once when the game would auto loot
		ConfirmBoPSolo = false, -- confirm bind on pickup loot for you, only while not in a group
		Reminders = false, -- clickable icons for what your character is missing, out of combat
		ReminderSize = 36, -- icon size of the reminder row
		ReminderBuffs = true, -- class self-buffs such as armors and Intellect
		ReminderWeapons = true, -- poisons, oils, stones and shaman imbues
		ReminderPet = true, -- hunter pet and warlock demon
		ReminderTalents = true, -- unspent talent points and spells to train
		ReminderGroupBuffs = true, -- in a group, the group buffs you give, with how many in range lack them
		ReminderFood = true, -- not Well Fed, in dungeons and raids
		ReminderFlask = false, -- no flask or elixir, in dungeons and raids
		ReminderTracking = true, -- Find Herbs or Find Minerals known and nothing tracked
		ReminderAmmo = true, -- a hunter with less than a stack of ammo
		ReminderWorld = true, -- show the reminder row in the open world
		ReminderDungeon = true, -- show it in dungeons
		ReminderRaid = true, -- show it in raids
		ReminderCombat = false, -- keep the row up through a fight instead of hiding it
		TrainAll = false, -- Train All button on class and profession trainers
		QuestLevels = false, -- quest levels in NPC quest lists and quest text titles
		TradeInfo = false, -- label a trade partner as friend, guild member or stranger
		HideErrors = false, -- hide the red error text except the useful ones
		HideTips = false, -- hide tutorial pop ups and help tips
		QuestAnnounce = false, -- tell the group about accepted and finished quests
		QuestProgress = "MILESTONE", -- objective progress too: MILESTONE, DONE, EVERY step, or OFF
		AchievementShot = false, -- screenshot when an achievement is earned
		LevelAnnouncer = false, -- say how long each level took when you ding
		LevelChannel = "LOCAL", -- LOCAL, PARTY or GUILD
		LevelMaxMessage = true, -- a special line at the maximum level
		AutoLog = false, -- switch combat logging on in raids
	},

	-- Hands-off questing, which covers accept, turn in and reward selection.
	AutoQuest = {
		Enable = true,
		Accept = true, -- accept offered quests
		TurnIn = true, -- hand in completed quests
		RewardMode = "TAKE", -- on a choice of rewards: OFF, HIGHLIGHT the best seller, or TAKE it
		PreferUpgrades = false, -- pick a reward that upgrades worn gear before the best seller
		SkipGossip = true, -- click through a single-option gossip
		IgnoreTrivial = false, -- leave low-level (grey) quests alone
		Repeatable = false, -- daily and repeatable quests, which usually eat materials
		SkipGoldCost = true, -- leave quests that cost gold to hand in
		SkipRisky = true, -- leave escorts, path choices, reputation costs and mount picks to you
		SharedQuests = true, -- accept quests a party member shares
		Share = true, -- push accepted quests to the party
		BlockedNPCs = "", -- comma separated NPC IDs automation ignores
		PauseKey = "SHIFT", -- hold to pause automation (NONE disables the pause)
	},

	Chat = {
		Enable = true,
		Width = 420, -- Edit Mode also restores chat size, so we hold both
		Height = 180,
		Font = "Normal",
		FontSize = 13,
		FontOutline = false,
		TabSelector = "Arrows", -- mark on the selected tab: Arrows, Brackets, Underline or None
		Fade = false,
		FadeTime = 15,
		IdleFade = false, -- dim the whole chat to a resting alpha when idle, lift on hover
		IdleFadeAlpha = 0.25, -- resting alpha while idle
		MouseWheelScroll = true,
		ScrollReminder = true, -- a button counting new lines while the chat is scrolled up
		WhisperSound = true, -- play a sound on an incoming whisper
		HistoryPersist = true, -- keep recent player chat across a reload or relog
		RememberSent = true, -- the edit box arrows reach lines sent in earlier sessions
		ShortLines = false, -- "Loot: [item]" and "XP: +120" in place of the full sentences
		GroupLearned = true, -- a burst of "You have learned" lines prints as one line
		CoinIcons = true, -- our coin icons on money UI-wide (chat, bags, tooltips, merchant); set on the General page
		ChannelColorMemory = true, -- keep a channel's colour when its number changes
		KeywordHighlight = true, -- highlight your name and custom keywords in chat
		KeywordList = "", -- extra keywords, comma separated (your name is always watched)
		KeywordOwnName = true, -- your own name counts as a keyword
		KeywordColor = { 1, 0.82, 0 }, -- colour applied to a matched keyword
		KeywordSound = true, -- play a sound when a keyword is mentioned
		KeywordCount = true, -- show a badge counting unread keyword mentions
		Emojis = true, -- show :) and :shortcodes: as small icons in player chat
		SkinBubbles = true, -- give in-world chat bubbles our border and background
		BubbleName = true, -- start the bubble with who is speaking, class coloured
		BubbleChatColor = true, -- tint the bubble shadow by chat type (party, raid, yell)
		ShortenChannels = true,
		NameLevels = false, -- [42:Name] for players whose level is known
		NameClassIcon = false, -- class icon in front of a player's name
		NameRaceIcon = false, -- race icon in front of a player's name
		ClassColorNames = true,
		ColorMentions = true, -- class colour on group members' names inside messages
		URLLinks = true,
		CharacterCount = true, -- characters left to type, on the right of the chat edit box
		HyperlinkTooltip = true,
		LootIcons = true, -- item icon in front of links in loot messages
		LinkItemLevel = true, -- item level inside the brackets of weapon and armor links
		ChatBar = true,
		SideButtons = true, -- vertical icon strip on the left of the chat
		SpamFilter = false,
		HideRepeatedAway = true, -- the same AFK or DND answer shows once in five minutes
		HideFleeEmotes = true, -- drop "attempts to run away in fear!" creature emotes
		GoldSpamFilter = true, -- hide gold seller and real-money ads from strangers
		-- Comma separated; a line from a stranger with any of them is hidden. The
		-- starter list holds what the ad filter scores too low on its own: account
		-- sales, paid leveling and casino ads. Only phrases sellers use, so trade,
		-- boost and portal lines between players stay.
		BlockedWords = "powerleveling, power leveling, powerlevelling, power levelling, leveling service, levelling service, boosting service, boosting services, wts account, wts accounts, wts acc, selling account, selling accounts, selling my account, account for sale, accounts for sale, buy account, buy accounts, gold for cash, casino, free game time, onlyfans",
		LeaveChannelMenu = true, -- a Leave entry when right-clicking a channel name
		CopyButton = true,
		Timestamps = true,
		GradientBackdrop = true, -- the window backdrop, in whichever Style is picked
		Style = "Gradient", -- Gradient (fade and hairlines) or Panel (fill and border on the window, edit box, buttons and bar)
		BackdropAlpha = 0.6, -- opacity of the window backdrop, 0.6 is the original fade
	},

	Tooltip = {
		Enable = true,
		CursorAnchor = false, -- follow the cursor instead of the default corner
		CursorOutsideInstances = false, -- in dungeons, raids and PvP the tooltip goes back to its corner
		HideInCombat = false,
		ClassColorName = true,
		HealthValue = true,
		HealthBarPosition = "TOP", -- TOP or BOTTOM, outside the tooltip
		ShowTarget = true,
		ShowGuild = true, -- <Guild> line for players
		ShowItemLevel = true, -- inspect item level on players
		ItemLevelOnShift = false, -- only look it up while shift is held
		ShowIDs = true, -- spell / item / currency / mount ids
		GatherSkill = true, -- the skill a herb or ore node needs, coloured by skill-up chance
		ShowItemCount = true, -- how many of an item you hold in the bags and the bank
		ShowAltItemCount = true, -- and how many your other characters on this realm hold
		QuestItemInfo = true, -- name and status of the quest a bag item starts
		ShowIcons = true, -- icon beside the tooltip title
		ShortStats = true, -- green "Equip:" sentences as short stat text, e.g. "Equip: +1% Crit" (English clients)
		ShowMountSource = true, -- collection status/source on a player's mount buff (hold Shift)
		BorderColor = true, -- tint the tooltip border by item quality
		ShowMount = false, -- the mount a player is riding (off, since it clutters every player tooltip)
		ShowRole = true, -- tank/healer/dps icon for group members
		ShowFactionIcon = true, -- faction crest on the name, hides the faction line
		ShowRaidIcon = true, -- raid target marker ahead of the unit name
		ShowTargetedBy = true, -- who in your group is targeting this unit
		ShowTitle = true, -- swap in the player's title (PvP name)
		HidePvP = true, -- hide the big red PvP line
		UnitFrameHint = true, -- the "right click for frame settings" line on unit frame tooltips
	},
}
