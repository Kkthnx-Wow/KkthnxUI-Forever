--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/AFKFacts.lua
	Purpose:
		The short facts and tips the AFK screen turns through, and the rules
		for picking them. Every written fact was checked against Forever's own
		data (thott.bot: game files, community data, Blizzard's Forever news)
		or the client's own UI code; anything that could not be checked was
		left out rather than guessed.

		Picking:
		  A deck holds every fact once, so nothing repeats until all have been
		  shown. The deck is shuffled with weights: a tip for the player's own
		  class and the facts about the player come up early, so they show more
		  often in a normal stretch away. The deck lives for the whole login, so
		  the next time away carries on where the last one stopped.

		Facts about the player are worked out when drawn, from the game's own
		numbers. One that has nothing to say right now (no rested bonus, at the
		level cap) is skipped.
-----------------------------------------------------------------------------]]

local K, _, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local _G = _G
local floor = math.floor
local format = string.format
local ipairs = ipairs
local type = type

local IsSecret = K.IsSecret

local Facts = {}
K.AFKFacts = Facts

-- A fact longer than this would need a third line on the card.
Facts.MAX_LENGTH = 140
-- Shuffle weights. A weight of 3 puts a fact well ahead of the others on
-- average, without fixing the order.
Facts.CLASS_WEIGHT = 3
Facts.PLAYER_WEIGHT = 2

-- Swapped for a fixed sequence in the tests.
Facts.random = math.random

Facts.CATEGORIES = {
	lore = L["Lore"],
	places = L["Dungeons and Zones"],
	class = L["Class Tip"],
	professions = L["Professions"],
	tips = L["Tip"],
	forever = L["New in Forever"],
	you = L["About You"],
}

-- category, text, and for class tips the class files it is meant for.
-- Sources are noted per group.
Facts.LIST = {
	-- Dungeons and raids (thott.bot topic:dungeons-raids, instance entries).
	{ category = "places", text = L["The Deadmines entrance is in Westfall, and you can go in from level 10."] },
	{ category = "places", text = L["Edwin VanCleef and Cookie are both bosses of the Deadmines."] },
	{ category = "places", text = L["Wailing Caverns lies in The Barrens, and you can enter from level 10."] },
	{ category = "places", text = L["Naralex is found deep in Wailing Caverns. Nalpak and Ebru, his disciples, give quests near the entrance."] },
	{ category = "places", text = L["Mutanus the Devourer is one of the bosses of Wailing Caverns, along with Lord Cobrahn and Lady Anacondra."] },
	{ category = "places", text = L["Scarlet Monastery is in Tirisfal Glades, opens at level 20, and has four wings: Graveyard, Library, Armory and Cathedral."] },
	{ category = "places", text = L["Varimathras in the Undercity sends Horde heroes into Scarlet Monastery after High Inquisitor Whitemane."] },
	{ category = "places", text = L["Nalpak, a Disciple of Naralex, asks you to bring him Deviate Hides from Wailing Caverns."] },
	{ category = "places", text = L["Ebru, another Disciple of Naralex, wants the deviate creatures of Wailing Caverns thinned out."] },
	{ category = "places", text = L["Nara Wildmane in Thunder Bluff sends Horde heroes after the Leaders of the Fang in Wailing Caverns."] },
	{ category = "places", text = L["Scout Riell in Westfall wants Red Silk Bandanas taken from the Defias in the Deadmines."] },
	{ category = "places", text = L["The last step of the Defias Brotherhood chain sends Alliance heroes into the Deadmines."] },
	{ category = "places", text = L["Master Apothecary Faranell in the Undercity wants Hearts of Zeal from Scarlet Monastery."] },
	{ category = "places", text = L["Lotwil Veriatus in the Badlands sends Horde heroes after the golems of Blackrock Depths in The Rise of the Machines."] },
	{ category = "places", text = L["Blackfathom Deeps opens to you at level 15, and its entrance is in Ashenvale."] },
	{ category = "places", text = L["Ragefire Chasm is entered from inside Orgrimmar, from level 10."] },
	{ category = "places", text = L["Shadowfang Keep's entrance is in Silverpine Forest."] },
	{ category = "places", text = L["The Stockade sits inside Stormwind City, and you can enter it from level 15."] },
	{ category = "places", text = L["Gnomeregan's entrance is in Dun Morogh."] },
	{ category = "places", text = L["Razorfen Kraul and Razorfen Downs both have their entrances in The Barrens."] },
	{ category = "places", text = L["Uldaman is in the Badlands, and the game lets you in from level 30."] },
	{ category = "places", text = L["Zul'Farrak's entrance is in Tanaris."] },
	{ category = "places", text = L["Maraudon's entrance is in Desolace."] },
	{ category = "places", text = L["The Sunken Temple's entrance is in the Swamp of Sorrows."] },
	{ category = "places", text = L["The Ring of Law is counted among the bosses of Blackrock Depths, next to Lord Roccor and Bael'Gar."] },
	{ category = "places", text = L["Blackrock Spire allows up to 10 players, and the group finder lists it as Lower and Upper Blackrock Spire."] },
	{ category = "places", text = L["Dire Maul in Feralas has three wings: East, West and North."] },
	{ category = "places", text = L["Scholomance is a 5-player dungeon in Western Plaguelands."] },
	{ category = "places", text = L["Stratholme in Eastern Plaguelands has two ways in: the Main Gate and the Service Gate."] },
	{ category = "places", text = L["Molten Core is a 40-player raid, and the game says you must be at least level 50 to enter."] },
	{ category = "places", text = L["Molten Core holds ten bosses, among them Magmadar, Baron Geddon, Majordomo Executus and Ragnaros."] },
	{ category = "places", text = L["Onyxia's Lair is a 40-player raid whose entrance is in Dustwallow Marsh."] },
	{ category = "places", text = L["The Drakefire Amulet only has to be in your bags to enter Onyxia's Lair. You need not wear it."] },
	{ category = "places", text = L["Zul'Gurub is a 20-player raid in Stranglethorn Vale. Hakkar and Jin'do the Hexxer wait inside."] },
	{ category = "places", text = L["Both Ahn'Qiraj raids are in Silithus: the Ruins take 20 players and the Temple takes 40."] },
	{ category = "places", text = L["The Twin Emperors and C'Thun are among the bosses of the Temple of Ahn'Qiraj."] },
	{ category = "places", text = L["Blackwing Lair is a 40-player raid with its entrance in the Burning Steppes."] },

	-- The world and its people (thott.bot NPC, quest and faction entries;
	-- the Onyxia chain from Blizzard's Forever raid news, 2026-12-09).
	{ category = "lore", text = L["Gryan Stoutmantle of the People's Militia starts the Defias Brotherhood quests in Westfall."] },
	{ category = "lore", text = L["Hogger is a level 11 elite in southern Elwynn Forest. Bring proof of the kill to Marshal Dughan."] },
	{ category = "lore", text = L["Ma Stonefield in Elwynn Forest wants a pig named Princess gone, in the quest Princess Must Die!"] },
	{ category = "lore", text = L["Stitches, the Gift from the Embalmer, is a level 35 elite that walks the roads of Duskwood."] },
	{ category = "lore", text = L["Mor'Ladim is a level 35 elite ghost in western Duskwood. His story begins with a weathered grave."] },
	{ category = "lore", text = L["Sirra Von'Indi, the Historian of Darkshire, tells you the story of Morgan Ladimore."] },
	{ category = "lore", text = L["Commander Althea Ebonlocke leads the Night Watch in Duskwood and sends you after Mor'Ladim."] },
	{ category = "lore", text = L["Mankrik in The Barrens asks you to find his lost wife in the quest Lost in Battle."] },
	{ category = "lore", text = L["For Consumed by Hatred, Mankrik wants 60 Bristleback Quilboar Tusks."] },
	{ category = "places", text = L["Riggle Bassbait, the Fishmaster, waits in southern Stranglethorn Vale for anglers with a Speckled Tastyfish."] },
	{ category = "lore", text = L["Short John Mithril stands by the Stranglethorn arena. Bring him the Arena Master item from the arena chest."] },
	{ category = "places", text = L["Booty Bay belongs to the Steamwheedle Cartel and is run by Baron Revilgaz of the Blackwater Raiders."] },
	{ category = "lore", text = L["Booty Bay is the sworn enemy of the Bloodsail Buccaneers."] },
	{ category = "lore", text = L["Cairne Bloodhoof, High Chieftain of the tauren, leads his people from Thunder Bluff."] },
	{ category = "lore", text = L["In Mulgore, an Ancestral Spirit sends young tauren to meet Cairne in Thunder Bluff."] },
	{ category = "lore", text = L["In Orgrimmar, an Orcish Orphan dreams of getting Cairne Bloodhoof's hoofprint."] },
	{ category = "lore", text = L["A Human Orphan in Stormwind wants Lady Jaina Proudmoore's autograph from Theramore."] },
	{ category = "lore", text = L["King Magni Bronzebeard, Lord of Ironforge, holds court in Ironforge."] },
	{ category = "lore", text = L["Princess Moira Bronzebeard, Princess of Ironforge, is found deep in Blackrock Depths."] },
	{ category = "lore", text = L["Horde heroes who free Princess Moira report back to Thrall in Orgrimmar."] },
	{ category = "lore", text = L["Thrall, Warchief of the Horde, stands in Orgrimmar."] },
	{ category = "lore", text = L["Tyrande Whisperwind, High Priestess of Elune, rules Darnassus on the island of Teldrassil."] },
	{ category = "lore", text = L["Lady Sylvanas Windrunner, the Banshee Queen, rules the Undercity under the Ruins of Lordaeron."] },
	{ category = "lore", text = L["Nathanos Blightcaller, Champion of the Banshee Queen, waits in Eastern Plaguelands."] },
	{ category = "lore", text = L["Highlord Bolvar Fordragon leads Stormwind and sends you on The Dragon's Eye toward Onyxia."] },
	{ category = "lore", text = L["Lady Jaina Proudmoore, Ruler of Theramore, lives in Dustwallow Marsh."] },
	{ category = "lore", text = L["The Missing Diplomat is a 17-part Alliance chain that ends with Lady Jaina Proudmoore."] },
	{ category = "lore", text = L["Onyxia is the younger sister of Nefarian, and both belong to the Black Dragonflight."] },
	{ category = "lore", text = L["The ancient drake Emberstrife hides in Dustwallow Marsh."] },
	{ category = "lore", text = L["Emberstrife tests Onyxia hopefuls with the skulls of four dragons: Scryer, Somnus, Chronalis and Axtroz."] },
	{ category = "lore", text = L["Myranda the Hag lives in Western Plaguelands and deals in dragon illusions."] },
	{ category = "lore", text = L["Alliance players start the Onyxia attunement with Helendis Riverhorn in the Burning Steppes."] },
	{ category = "lore", text = L["Horde players start the Onyxia attunement with Blood and Thunder, from Warlord Goretooth in Kargath."] },
	{ category = "lore", text = L["In Blackrock Depths, Anvilrage dwarves can drop A Crumpled Up Note, a step on the Alliance road to Onyxia."] },
	{ category = "places", text = L["Rexxar wanders the roads of Desolace and has a part in the Horde attunement to Onyxia's Lair."] },
	{ category = "places", text = L["Morgan's Vigil in the Burning Steppes is home to Marshal Maxwell."] },
	{ category = "places", text = L["Kargath in the Badlands is the Horde outpost of Warlord Goretooth."] },
	{ category = "lore", text = L["Duke Hydraxis of the Hydraxian Waterlords waits in Azshara and sends heroes into Molten Core."] },
	{ category = "places", text = L["Steamwheedle Port lies in Tanaris. Friz Frazzlespark in the Riverglades ships goods there."] },
	{ category = "places", text = L["The Bronzebeard Encampment is an area in Silithus."] },

	-- Professions (thott.bot recipe, item and skill entries; the Forever
	-- profession book for the slots).
	{ category = "professions", text = L["You can learn two primary professions. Cooking, Fishing and First Aid sit beside them as secondary skills."] },
	{ category = "professions", text = L["Transmute: Arcanite turns a Thorium Bar and an Arcane Crystal into an Arcanite Bar. It needs a Philosopher's Stone."] },
	{ category = "professions", text = L["The Arcanite transmute has a long cooldown, shared with the other transmutes in its group."] },
	{ category = "professions", text = L["Recipe: Transmute Arcanite needs Alchemy 275. Alchemist Pestlezugg in Tanaris sells it."] },
	{ category = "professions", text = L["Arcanite Bars go into 58 Blacksmithing recipes."] },
	{ category = "professions", text = L["Tailors purify 2 Felcloth into 1 Mooncloth at a moonwell, on a long cooldown."] },
	{ category = "professions", text = L["Pattern: Mooncloth needs Tailoring 230."] },
	{ category = "professions", text = L["Dark Iron Bars take 8 Dark Iron Ore each and can only be smelted at the Black Forge."] },
	{ category = "professions", text = L["Miners learn Smelt Dark Iron from The Spectral Chalice quest in Blackrock Depths, which needs Mining 230."] },
	{ category = "professions", text = L["Dark Iron Ore comes from Dark Iron Deposits, some of them in the Burning Steppes."] },
	{ category = "professions", text = L["Black Lotus grows in Silithus, the Burning Steppes and Winterspring, and it goes into the classic major flasks."] },
	{ category = "professions", text = L["Devilsaur Leather is skinned from the devilsaurs that roam Un'Goro Crater. Mind the elites."] },
	{ category = "professions", text = L["Devilsaur Gauntlets need Leatherworking 265. Nergal sells the pattern."] },
	{ category = "professions", text = L["Lava Core drops in Molten Core from Garr, Golemagg and the lava elementals, and sells to vendors for 20s."] },
	{ category = "professions", text = L["Lava Core is a reagent in both Blacksmithing and Leatherworking recipes, such as Black Dragonscale Boots."] },
	{ category = "professions", text = L["First Aid past Expert comes from the Triage quest, which needs First Aid 225 and level 35 to start."] },
	{ category = "professions", text = L["In Triage, save 15 soldiers before 6 die. Bandage the Critically Injured first, then the Badly Injured."] },
	{ category = "professions", text = L["Skinning needs a Skinning Knife in your bags."] },
	{ category = "professions", text = L["Mining needs a Mining Pick. Mining Supplies vendors sell picks along with flux and coal."] },
	{ category = "professions", text = L["Trade Supplies vendors sell a 4-slot Apprentice's Mining Pack that only holds mining goods."] },
	{ category = "professions", text = L["Find Minerals shows nearby veins on the minimap. You can only track one type of thing at a time."] },
	{ category = "professions", text = L["Savory Deviate Delight needs Cooking 85 and takes a Deviate Fish and Mild Spices. Barrens mobs drop the recipe."] },
	{ category = "professions", text = L["Engineers can make a Gnomish Cloaking Device at 200. Mekgineer Thermaplugg in Gnomeregan drops the schematic."] },

	-- Gameplay tips (thott.bot items, auras, riding, the Options and key
	-- binding pages, chat commands, Blizzard's Forever starter guide).
	{ category = "tips", text = L["Your Hearthstone has a 1 hour cooldown. Speak to an innkeeper to make their inn your new home."] },
	{ category = "tips", text = L["Innkeepers sell food and drink. Carry some to recover between fights."] },
	{ category = "tips", text = L["Apprentice Riding lets you ride basic mounts (skill 75). Journeyman Riding unlocks swift mounts (skill 150)."] },
	{ category = "tips", text = L["Each race's Learning to Ride quest opens at level 40 with its riding instructor."] },
	{ category = "tips", text = L["Your mounts are listed on the Mounts tab of the Collections window."] },
	{ category = "tips", text = L["Resurrection Sickness cuts your attributes, damage, armor and resistances by 75% for a while."] },
	{ category = "tips", text = L["Resurrecting at the spirit healer hurts gear durability and can bring sickness. Running back to your corpse avoids both."] },
	{ category = "tips", text = L["After you die, follow the corpse marker on the minimap or press M to find your body."] },
	{ category = "tips", text = L["Press P to open your Spellbook and drag abilities onto your action bars."] },
	{ category = "tips", text = L["Change any key binding in the Game Menu under Options, then Keybindings."] },
	{ category = "tips", text = L["Visit every flight master you pass to learn the flight path and save long runs later."] },
	{ category = "tips", text = L["Press X to sit. Jump is on Spacebar or Num Pad 0."] },
	{ category = "tips", text = L["Hold the middle mouse button to move forward and steer with the mouse."] },
	{ category = "tips", text = L["A and D strafe by default, while Q and E turn your character."] },
	{ category = "tips", text = L["Alt-Z hides the whole interface, handy for screenshots. Press it again to bring it back."] },
	{ category = "tips", text = L["Ctrl-M toggles music and Ctrl-S toggles all sound."] },
	{ category = "tips", text = L["Ctrl-= and Ctrl-- raise and lower the master volume without opening Options."] },
	{ category = "tips", text = L["Num Pad + and Num Pad - zoom the minimap in and out."] },
	{ category = "tips", text = L["Raid target markers such as Skull and Cross can be given keys under Keybindings, Target Markers."] },
	{ category = "tips", text = L["Type /wave, /cheer, /dance or /thank to emote, or /emote followed by your own text."] },
	{ category = "tips", text = L["/cancelaura removes a buff by name, and /cancelform drops you out of a shapeshift form."] },
	{ category = "tips", text = L["/assist, or just /a, targets whatever your current target is attacking."] },
	{ category = "tips", text = L["/chatlist, also /chatwho, lists who is in a chat channel."] },
	{ category = "tips", text = L["/combatlog writes your combat log to a text file. Advanced Combat Logging is under Options, System, Network."] },
	{ category = "tips", text = L["Dungeon groups are five players: a tank to hold enemies, a healer, and damage dealers."] },
	{ category = "tips", text = L["Use your Hearthstone and the flight paths you have learned to cross the world quickly."] },
	{ category = "tips", text = L["The Head of Onyxia starts a quest, with one version for the Alliance and one for the Horde."] },

	-- What Forever adds (thott.bot entries flagged new in Forever, the
	-- dungeon topic, achievements, Blizzard's Forever news).
	{ category = "forever", text = L["Super Hogger, Bane of Elwynn, is new in Forever and can turn into Ultra, Giga or even Cosmic Hogger."] },
	{ category = "forever", text = L["Super Hogger has been seen in Elwynn Forest, Durotar and Teldrassil."] },
	{ category = "forever", text = L["Forever added junk coins named for heroes, such as Sylvanas Windrunner's Gold Coin."] },
	{ category = "forever", text = L["The Mooncloth Bag holds 18 slots in Forever, up from 16 in Classic."] },
	{ category = "forever", text = L["Triage Tea is a Forever cooking recipe at Cooking 180: Sweet Nectar and 2 Fadeleaf, for mana and healing power."] },
	{ category = "forever", text = L["Using a scroll triggers the global cooldown in Forever."] },
	{ category = "forever", text = L["Defeating Onyxia earns the achievement Conqueror of the Lair, worth 1 Legacy Point."] },
	{ category = "forever", text = L["Forever's group finder doesn't queue you. You list a group or browse other players' listings."] },
	{ category = "forever", text = L["Forever's game files hold 28 dungeons and 9 raids."] },
	{ category = "forever", text = L["Hyjal Summit is a 20-player raid that is new in Forever and not in Classic Era."] },
	{ category = "forever", text = L["The Barrow Deeps is a new 10-player raid that is only in Forever."] },
	{ category = "forever", text = L["Alcaz Prison is a 5-player dungeon that is new in Forever."] },
	{ category = "forever", text = L["Blackmaw Hold is a 5-player dungeon added in Forever."] },
	{ category = "forever", text = L["The City of Dalaran is a new 5-player Forever dungeon, best around levels 28 to 33."] },
	{ category = "forever", text = L["Excavation Site: Wetlands is a new 5-player Forever dungeon, best around levels 24 to 29."] },
	{ category = "forever", text = L["Krol'dok Stronghold is a 5-player Forever dungeon in the Riverglades, for levels 40 to 45."] },
	{ category = "forever", text = L["Ruins of Lordaeron is a new 5-player Forever dungeon, best around levels 15 to 20."] },
	{ category = "forever", text = L["The Drowned City is a new 5-player Forever dungeon, best around levels 35 to 40."] },
	{ category = "forever", text = L["The Hall of Thanes is a new 5-player Forever dungeon, best around levels 13 to 18."] },
	{ category = "forever", text = L["The Shaper's Terrace is a 5-player dungeon that is new in Forever."] },
	{ category = "forever", text = L["The Riverglades is a Forever zone with quests for both factions, for levels 36 to 44."] },
	{ category = "forever", text = L["Characters in Forever carry a surname as well as a first name."] },

	-- Class tips. Only tips that could be checked are listed; the weighting
	-- works the same for however many there are.
	{ category = "class", class = { "WARRIOR", "PALADIN" }, text = L["Lorekeeper Lydros in Dire Maul starts The Forging of Quel'Serrar, a level 60 quest for warriors and paladins."] },
	{ category = "class", class = "SHAMAN", text = L["Forever gives shamans a totem bar with one slot for each element: earth, fire, water and air."] },
	{ category = "class", class = "HUNTER", text = L["Hover your pet's happiness icon to see its mood, how much damage it is doing and which foods it eats."] },
}

-- ---------------------------------------------------------------------------
-- Formatting
-- ---------------------------------------------------------------------------

local function Number(value)
	return type(value) == "number" and not IsSecret(value)
end

local function Text(value)
	return type(value) == "string" and not IsSecret(value) and value ~= ""
end

-- "2h 5m" or "12m".
function Facts.FormatDuration(seconds)
	seconds = floor(seconds)
	local hours = floor(seconds / 3600)
	local minutes = floor(seconds % 3600 / 60)
	if hours > 0 then
		return format(L["%dh %dm"], hours, minutes)
	end
	return format(L["%dm"], minutes)
end

function Facts.FormatZone(name, low, high, level)
	if not (Text(name) and Number(low) and Number(high)) or low <= 0 or high <= 0 then
		return nil
	end
	local text
	if low == high then
		text = format(L["%s is a level %d zone."], name, low)
	else
		text = format(L["%s is meant for levels %d to %d."], name, low, high)
	end
	if Number(level) then
		if level > high then
			text = text .. " " .. L["You have outgrown it."]
		elseif level < low then
			text = text .. " " .. L["Tread carefully here."]
		end
	end
	return text
end

function Facts.FormatSession(online, away)
	if not (Number(online) and online >= 60) then
		return nil
	end
	if Number(away) and away >= 60 then
		return format(L["You have been logged in for %s this session, %s of it away."], Facts.FormatDuration(online), Facts.FormatDuration(away))
	end
	return format(L["You have been logged in for %s this session."], Facts.FormatDuration(online))
end

function Facts.FormatLevelProgress(level, current, maximum, maxLevel)
	if not (Number(level) and Number(current) and Number(maximum) and Number(maxLevel)) or maximum <= 0 or level >= maxLevel then
		return nil
	end
	local percent = floor(current / maximum * 100)
	local text = format(L["You are %d%% of the way through level %d, %s experience to go."], percent, level, K.ShortValue(maximum - current))
	local levels = maxLevel - level
	if levels > 1 then
		text = text .. " " .. format(L["%d levels left until %d."], levels, maxLevel)
	end
	return text
end

function Facts.FormatRested(rested, maximum)
	if not (Number(rested) and Number(maximum)) or rested <= 0 or maximum <= 0 then
		return nil
	end
	local percent = floor(rested / maximum * 100 + 0.5)
	if percent < 1 then
		return nil
	end
	return format(L["Your rested bonus covers %d%% of this level."], percent)
end

function Facts.FormatProfession(name, rank, maxRank)
	if not (Text(name) and Number(rank) and Number(maxRank)) or maxRank <= 0 then
		return nil
	end
	if rank >= maxRank then
		return format(L["Your %s skill has reached %d, the top of its current rank."], name, rank)
	end
	return format(L["Your %s skill is %d of %d, %d points from the top of this rank."], name, rank, maxRank, maxRank - rank)
end

function Facts.FormatMoney(money, moneyText)
	if not (Number(money) and money > 0 and Text(moneyText)) then
		return nil
	end
	return format(L["You are carrying %s."], moneyText)
end

-- ---------------------------------------------------------------------------
-- Facts about the player
-- ---------------------------------------------------------------------------

-- ctx comes from the AFK screen: online and away are this session's seconds.
local function ZoneFact()
	local C_Map = _G.C_Map
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapLevels and C_Map.GetMapInfo) then
		return nil
	end
	local mapID = C_Map.GetBestMapForUnit("player")
	if not Number(mapID) then
		return nil
	end
	local info = C_Map.GetMapInfo(mapID)
	local low, high = C_Map.GetMapLevels(mapID)
	return Facts.FormatZone(info and info.name, low, high, _G.UnitLevel("player"))
end

local function SessionFact(ctx)
	return ctx and Facts.FormatSession(ctx.online, ctx.away)
end

-- The XP bar's max level rule (ExpRep.lua) knows the effective cap, which a
-- GetMaxPlayerLevel check alone misses.
local function AtMaxLevel()
	return K.IsPlayerAtMaxLevel ~= nil and K.IsPlayerAtMaxLevel()
end

local function LevelFact()
	if (_G.IsXPUserDisabled and _G.IsXPUserDisabled()) or AtMaxLevel() then
		return nil
	end
	return Facts.FormatLevelProgress(_G.UnitLevel("player"), _G.UnitXP("player"), _G.UnitXPMax("player"), _G.GetMaxPlayerLevel())
end

local function RestedFact()
	if AtMaxLevel() or _G.UnitLevel("player") >= _G.GetMaxPlayerLevel() then
		return nil
	end
	return Facts.FormatRested(_G.GetXPExhaustion() or 0, _G.UnitXPMax("player"))
end

local function MoneyFact()
	local money = _G.GetMoney()
	return Facts.FormatMoney(money, Number(money) and K.CoinString(money))
end

-- One of the player's professions, a different one each time it comes up.
local function ProfessionFact()
	if not (_G.GetProfessions and _G.GetProfessionInfo) then
		return nil
	end
	local indexes, list = { _G.GetProfessions() }, {}
	for slot = 1, 7 do
		if indexes[slot] then
			list[#list + 1] = indexes[slot]
		end
	end
	if #list == 0 then
		return nil
	end
	local name, _, rank, maxRank = _G.GetProfessionInfo(list[Facts.random(#list)])
	return Facts.FormatProfession(name, rank, maxRank)
end

Facts.PLAYER = {
	{ category = "you", key = "zone", read = ZoneFact },
	{ category = "you", key = "session", read = SessionFact },
	{ category = "you", key = "level", read = LevelFact },
	{ category = "you", key = "rested", read = RestedFact },
	{ category = "you", key = "money", read = MoneyFact },
	{ category = "you", key = "profession", read = ProfessionFact },
}

-- ---------------------------------------------------------------------------
-- Picking
-- ---------------------------------------------------------------------------

local function ForClass(entry, class)
	local wanted = entry.class
	if type(wanted) == "table" then
		for _, file in ipairs(wanted) do
			if file == class then
				return true
			end
		end
		return false
	end
	return wanted == class
end
Facts.ForClass = ForClass

function Facts.Weight(entry, class)
	if entry.read then
		return Facts.PLAYER_WEIGHT
	end
	if entry.class and ForClass(entry, class) then
		return Facts.CLASS_WEIGHT
	end
	return 1
end

-- The heading over a fact: the class name for a tip meant for the player's
-- class, the category otherwise.
function Facts.Label(entry, class)
	if entry.category == "class" and ForClass(entry, class) then
		local names = _G.LOCALIZED_CLASS_NAMES_MALE
		local name = names and names[class]
		if name then
			return format(L["%s Tip"], name)
		end
	end
	return Facts.CATEGORIES[entry.category] or ""
end

-- Every fact once, in a weighted random order: each gets the key
-- random ^ (1 / weight) and the highest keys come first, so a heavier fact
-- tends to come sooner without ever coming twice.
function Facts.BuildDeck(class, last)
	local deck, keys = {}, {}
	local function Add(entry)
		deck[#deck + 1] = entry
		keys[entry] = Facts.random() ^ (1 / Facts.Weight(entry, class))
	end
	for _, entry in ipairs(Facts.LIST) do
		Add(entry)
	end
	for _, entry in ipairs(Facts.PLAYER) do
		Add(entry)
	end
	table.sort(deck, function(a, b)
		return keys[a] > keys[b]
	end)
	-- The fact that closed the last deck never opens the next one.
	if #deck > 1 and deck[1] == last then
		deck[1], deck[2] = deck[2], deck[1]
	end
	return deck
end

-- The next fact: entry and its text. A player fact with nothing to say is
-- passed over. nil only when no fact at all has text.
function Facts.Next(class, ctx)
	for _ = 1, 2 do
		if not Facts.deck or Facts.position > #Facts.deck then
			Facts.deck = Facts.BuildDeck(class, Facts.last)
			Facts.position = 1
		end
		while Facts.position <= #Facts.deck do
			local entry = Facts.deck[Facts.position]
			Facts.position = Facts.position + 1
			local text
			if entry.read then
				text = entry.read(ctx)
			else
				text = entry.text
			end
			if Text(text) then
				Facts.last = entry
				return entry, text
			end
		end
	end
	return nil
end

function Facts.Reset()
	Facts.deck, Facts.position, Facts.last = nil, 1, nil
end
Facts.Reset()
