# In-game checks for the 1.1.13 features

The headless tests check the logic against a fake client and that the addon boots. These are the things only the live client can answer.
Run `/console scriptErrors 1` and `/console taintLog 1` first; check `Logs/taint.log` for KkthnxUI after.

## Quick `/dump` answers (settle several unknowns at once)
- `/run local a,b=UnitInRange("party1") print(issecretvalue(a),issecretvalue(b),a,b)` (in a party)
- `/dump LOOT_ROLL_NEED, LOOT_ROLL_GREED, LOOT_ROLL_PASSED, LOOT_ROLL_WON, LOOT_ROLL_ROLLED_NEED` (do these strings exist?)
- `/dump C_Spell.GetSpellName(25898), C_Spell.GetSpellName(25890), C_Spell.GetSpellName(25899)` (Greater Blessing IDs)
- `/dump C_Map.GetMapLevels(C_Map.GetBestMapForUnit("player"))` (AFK zone-level fact)
- `/dump select(2, UnitCreatureType("target"))` on a totem (expect 11)

## Bags
- Search: `ilvl>=50`, `boe & ring`, `junk | quest`, `done`, `!quest`. Plain text still works.
- Spell targeting: hold a sharpening stone / Disenchant cursor at a merchant and click Sell twice. Nothing may be sold or targeted.
- Timed moves: Move 12+ matches into bank, mail and trade. Watch for "Interface action failed" (then it falls back to one item per click).
- Walk away / Escape mid-run at bank, mail, trade, merchant: no item may be used or equipped.
- Combine Stacks button and Stack on Open; not during trade/mail/AH.
- Quest sweep: with the quest log open on quest A, loot a quest item; A stays selected. Open Abandon on quest B, loot a quest item; popup still names B (click No).

## Nameplates (Range Fade defaults off)
- Turn Range Fade on, stand ~35 yd from a pack: plates fade; your target goes full at once (also a target picked behind the camera).
- Shaman totems: round badges, element-coloured rings. A plate reused after a totem dies gets its health bar back.
- Power bar on caster / warrior / beast plates.

## Reminders
- In a party: group buff icon shows "N of M lack it" (not "1 of 1"), click casts.
- Dungeon/raid: Well Fed icon; flask icon only when that option is on.
- Keep in Combat on: row stays and clicks work in a fight; no "Interface action failed".

## Loot rolls (group)
- Counts on buttons, names + rolls in the hover tooltip, winner on the bar, bar clears ~5 s after.
- Repeat during a boss fight (chat lines may be secret there).

## Move Blizzard Windows
- Drag talents, character, collections; Ctrl+wheel resizes; plain wheel still zooms the camera over them.
- Calendar and merchant wheel paging still work and do not resize.
- In combat: open/close spellbook, talents, character by keybind; Escape. Then check taint.log.
- A dragged window goes back to Blizzard's spot when another panel opens or closes (no position is kept).

## Chat
- Stranger whispers `cheap gold www.goldshop.com`: hidden. Friend / guild / group sending the same: shown.
- Add a blocked word; a stranger saying it in /say is hidden.
- `/w Firstname Surname hi` works; note what `/w Firstname hi` does (Forever names are two words).

## Tooltip
- Hover a +crit item with Shift for compare tooltips: Equip line shortened in all three; money line aligned.

## Death log
- Die in the open world: `/kkdeath`, `/kk deaths`, and the button while dead.
- Die in an instance fight: does the "some details were hidden" note appear, and clear after combat?
- Get a party invite while a ghost: the button stays put.

## AFK screen
- `/kk afktest`: facts rotate every 18 s, click the card for the next one.
- Press Right (bound to turn): the screen closes. D-pad right if unbound: next fact.
- Real `/afk` while levelling: "Rested Gained" row; receive mail: a message line.

## UI scale and pixel borders
- `/dump GetPhysicalScreenSize(), GetScreenHeight(), UIParent:GetScale(), KkthnxUI[1].Mult, GetCVar("uiScale"), GetCVar("useUiScale")`. Auto scale on at 1080p: scale 0.7111, Mult 1, GetScreenHeight 1080. At 1440p: 0.5333, Mult 1.
- Auto scale off, slider 0.71 at 1080p: unit frame borders are as thick as with auto scale on (12 px, not 11). Zoom a screenshot to count.
- Change the resolution in Options > Graphics (1080p to 1440p and back) without a reload: `UIParent:GetScale()` follows the new height right away (0.5333 / 0.7111), not the old one.
- Change resolution while in combat: nothing errors; the scale changes once combat ends. Then check taint.log for UIParent:SetScale.
- 4K (or Windows' 4K resolution on a smaller screen) with auto scale: scale 0.7111, Mult 0.5, everything the same size on screen as 1080p and sharp (each unit is 2 px). With Auto Scale off at 0.4, compare: edges may look soft (1.125 px per unit).
- Does Forever's Options > System > Graphics show a UI Scale slider or "Use UI Scale"? thott.bot's option list for build 1.60.1 shows neither; the local Blizzard copy has a 0.65-1.15 slider. If it shows, move it with KkthnxUI loaded: KkthnxUI puts its own scale back on UI_SCALE_CHANGED.

## Data checked against thott.bot / client data (2026-12-13)
- Raid entrances (2026-12-13), all checked in game: The Barrow Deeps from Mount Hyjal (Instance Portal 630537) and from Winterspring (the barrow tunnel at 49.7, 47.4), Hyjal Summit at Mount Hyjal 89.8, 32.7. Each shows a raid pin on its zone map and nowhere else; hovering it names the raid.
- Alterac Mountains map: a City of Dalaran dungeon pin at about 8.7, 59.4, the same spot as on Silverpine Forest.
- Rogue with a sharpening stone on and no poison: the poison icon shows. With both on: nothing. `/dump C_Item.GetWeaponEnchantInfo(0)` shows the poison as enchantType 3 (Imbue) and the stone as 2 (Temporary); if the poison reads 2, the reminder logic needs changing.
- Shaman with an oil and no imbue: the imbue icon shows. With Water Shield up: no Lightning Shield icon.
- Warlock with a Spellstone or Firestone in the bags and none on the weapon: the stone's icon shows and a click applies it to the main hand. An oil is asked for separately.
- Flask reminder on (raid): drinking one of Forever's new elixirs (Owl, Whale, Grizzly, Sages ...) or a Natural flask clears "No flask or elixir".
- Aura Watch: Riptide (shaman, top left), Wild Growth (druid, centre), Prayer of Mending (priest, centre), Light's Vigil (paladin, bottom right) light up on party frames. The centre dot must not cover the name text.
- Warlock Rain of Fire: count the channel ticks against the castbar marks (thott.bot flags its effect as changed on Forever).

## Cozy Sleeping Bag trail (2026-12-13)
- Map filter menu and config show "Cozy Sleeping Bag"; turning it off hides the pin at once.
- A character without the bag sees one bag icon: Alliance at the Westfall Burned-Out Remains (37.4, 50.6), Horde at the Barrens ones (46.4, 73.9). Seen for Alliance on the local server; hovering says "Take the quest here." and where to look.
- Take the quest: the pin moves to the other continent's remains and says "Hand in your quest here." Each later quest moves it on: Stonetalon camp (with a second pin where the path leaves the road), the mound below it, the Loch Modan dam, then Thoradin's Wall (Arathi, plus the bag and the cart on the Hillsbrad map).
- The cart pin (Hillsbrad 87.6, 47.8, Arathi 24.1, 20.3) is the spot to climb on, from .gps on it in game. Whole Alliance chain walked with GM quest commands: right spot at every step, nothing after the last.
- With the Cozy Sleeping Bag in your bags, or the last quest done, no pin shows.

## Spirit healer and innkeeper pins (2026-12-13)
- Map filter menu and config show "Spirit Healers" and "Innkeepers"; each switch hides its pins at once.
- Innkeepers: Goldshire (Elwynn 43.8, 65.8) shows for Alliance, Brill (Tirisfal 61.7, 52.0) for Horde, Booty Bay for both. Icons are small (18) and sharp.
- Spirit healers from the data: Elwynn 39.4, 60.5 and Durotar/Tirisfal/Eastern Plaguelands sample spots.
- Die anywhere else, take the spirit healer's resurrection: that graveyard gets a pin at once and stays after /reload (`/dump KkthnxUIDB.spiritHealers`).
- While dead, open the map: `/dump C_DeathInfo.GetGraveyardsForMap(C_Map.GetBestMapForUnit("player"))`. If it lists graveyards on Forever, they show as pins too; note the result either way.
- Check the factions marked N: Innkeeper Zizplink (Powderfuse Port, Riverglades) and Caitir Flinthew (Mount Hyjal 15.7, 50.5). If one only serves one side, fix the letter in Tools/service-npcs.csv and rerun `python Tools/service-pins.py 1.60.1.71346`.

## Use Font in Blizzard Windows (General, off by default)
- Pick a font other than Normal under General > Font, turn this on, reload. Quest log, mail, character sheet, tooltips and zone text change typeface; their text still fits (sizes unchanged).
- Action bar numbers, chat and floating combat text keep their own fonts.
- Open a load-on-demand window after login (Talents, Auction House, Macros): it uses the new font too.
- With Font on Normal, or this off: everything looks exactly as before. No taint lines (`/kk taint` if available) after a few combat rounds.

## Review fixes, 2026-12-13 (libs, action bars, range, chat, nameplates)
- Nameplates, dungeon in combat: the target border, focus colour, name-only hover glow and "quest text only on target" still work (they now compare plates, not UnitIsUnit).
- Nameplates as a tank: mobs you hold get no red/orange ring; one you are losing does.
- Range display vs a big boss or dragon in melee for 30 s: "in melee" stays (the melee spells were struck off before). `/dump LibStub("LibRangeKit-1.0").GetProbes("harm")` still lists the melee spells afterwards.
- Chat with the spam filter on: say the same line twice in Trade within 30 s, both show. Type your own name or keyword: no chime, no mention count.
- Chat history with chat restricted (instance lockdown): /reload twice, last session's lines are still saved.
- Right-click a replayed (previous chat) name: Report is not offered against some other line.
- Bar 1 set to 6 buttons: the key for slot 7 does nothing. Back to 12: it works again without a reload.
- Druid/rogue, first time in a form during a fight: after the fight the bar pages to that form.
- /kk rangecal still collects samples (now 20 a second).

## Totem bar right-click (2026-12-13)
- Shaman: right-click a totem slot with a totem down: the totem goes. Left-click still casts, drag still picks up, hover still shows the tooltip and the flyout arrow.
- With an element not learned yet: `/console taintLog 1`, log in, learn it, right-click its totem: works, and after `/reload` Logs\taint.log has no MultiCastActionButton lines.
- With "cast on key down" on and off (Options > Combat): right-click dismisses once, not twice.

## Backdrop colour and bags (2026-12-13)

- General > Backdrop Color: pick a red. Every window backdrop (config, bags, chat, tooltips, cast bars) turns red at once, still fading top to bottom, each at its usual opacity. Buttons and close buttons stay as they were. Right-click the swatch: back to the original blue.
- Bags in combat: open the bags, fight, drink your last potion. Its slot empties at once. Loot an item in combat: it shows at once, and right-clicking the free slot button does not use it.
- First bank open after login: stacks are merged and BoE tags show without moving anything.
- Bag strip right-click (nothing on the cursor): the game's bag options menu. Assign a bag to Consumables, tick Ignore Cleanup, and the sort leaves it alone. Tick Exclude from Sell Junk on a bag holding a grey item: auto-sell at a vendor skips it. The backpack has only the Ignore entries. With a bag on the cursor, a right click still swaps it.
- Quiver: under 200 arrows the count is red. A soul bag shows its shard count in purple.
- Light bag refresh: with bags and bank open, loot cloth onto an existing stack. Only that count changes and nothing in the grid moves. With Merge Stacks on, the merged total goes up by what you looted. Loot something new into an empty slot: the full relayout still puts it in its section (New, if shown). Shoot arrows: the quiver count in the strip drops as you shoot. Drink a potion down to its last one, then the last: the stack counts down, then the slot leaves.
- Search while a merchant is open: type a search, the Sell button counts the same items the grid lights up, merged stacks included.
- Speed: `/console scriptProfile 1`, `/reload`, loot 10 stackable items with bags and bank open, then compare the Bags module's CPU use with before this change.

## Social colours (2026-12-13)

- Friends list: online WoW friends show a class coloured name and a difficulty coloured level; a friend in your zone shows the zone in green. Scroll the list, wait for a friend to change zone or log on: the colours stay on every row, none fall back to Blizzard's yellow. A favourite's star sits right after the name.
- Battle.net friend in Forever: "Account (Character)" with the character in class colour. One on Retail or Classic keeps Blizzard's grey label.
- /who (group finder, Who tab): name and class column in our class colours, level by difficulty, and the zone, guild or race column green where it is your own. Scroll: rows reused further down lose the green.

## Skins review fixes (2026-12-13)

- Wide character window: in combat, press C. The window opens at its wide size straight away, not narrow until combat ends.
- Gems: inspect someone with gems you have never seen (fresh login). Each socket shows a placeholder, then the gem icon once it loads.

## Cursor trail (2026-12-13)

- Hide While Turning on: right-drag to turn, the trail hides; let go, it is back. Hold A or D and move the mouse: the trail stays. Left-drag the camera and release the button outside the game window (windowed mode) or alt-tab mid-drag: the trail is back as soon as you move the mouse in game, not hidden until a loading screen.
- Change the resolution or window size with the trail on: no stray trail pieces left at the old positions.

## Experience bar review fixes (2026-12-13)

- Fade on: hover the bar and leave it, it fades to the set opacity over a quarter second and back on hover. With `/console taintLog 1`, fade the bar while a chat tab fades, `/reload`: Logs/taint.log has no KkthnxUI line about FADEFRAMES.
- Rested plus quests ready: with rested XP and a quest ready to hand in, the gold quest layer starts at your XP and the purple rested layer starts where the gold ends. Hand the quest in: the gold goes, the purple moves back.
- At level 60 with no faction watched, tick "show honor as experience" in Blizzard's options: the bar appears at once.

## Minimap review fixes (2026-12-13)

- Square minimap: tick Rotate Minimap (Settings, then untick). The map stays square both ways and no round ring appears.
- Edit Mode: set the Minimap Size to 150 and leave Edit Mode. Our map stays the size of its mover, inside its border, with the coordinate and performance strips still lined up.
- Late buttons: more than 5 seconds after login, turn an addon's LibDBIcon minimap icon back on (or load a load-on-demand addon that has one). It joins the collected buttons within a second.
- Right-click the map: an AddOns entry lists every addon that registers with Blizzard's addon compartment (if any are installed); clicking one opens it, its hover tooltip shows.

## Auto quest review fixes (2026-12-13)

- `/console scriptErrors 1`, then talk to quest NPCs: no error about QuestIsDaily or QuestIsWeekly.
- Hold Shift as you right-click an NPC, let go, click a quest: its page opens and the quest is not accepted. Close it, talk again without Shift: it is accepted.
- Reward choice with Reward Mode on Take: plate and cloth choices on a warrior: nothing is taken, the best seller is marked, you pick. Talk to the NPC again: that quest is not selected for you, the others still are. Choices that are not gear (potions, bags): the best seller is taken.
- A quest that flags you for PvP: its page stays open for you, Blizzard's warning shows when you accept.
- Cloth donation (repeatable, never in your log) with Repeatable off: it is not handed in.
- A party member starts an escort: accepted if it passes the usual tests, and Blizzard's confirm popup closes.
- In a dungeon, an NPC with one gossip option (an event starter) is not clicked for you.

## Chat bubble review fixes (2026-12-13)

- A friendly NPC you have not targeted speaks: its name in the bubble is in the bubble's own text colour (NPC yellow), not blue. Target it: reaction colour.
- Two characters `/s hi` at the same moment: each bubble shows its own speaker.
- `/s` a 300-character word with no spaces: it wraps inside the bubble. A two-line bubble has no empty strip on the right.
- `/reload` or zone while a bubble is up: it comes back drawn, not invisible. Change UI scale with bubbles up: they resize and keep their speaker.
- Toggle Bubble Speaker Name: applies to the next bubble, no reload.

## Bubble speaker colour and the KkthnxUI Forever name (2026-12-13)

- Talk near Brakk (Durotar, nameplate showing, not targeted): his bubble reads a difficulty-coloured "12" then "Brakk:" in friendly green, the words in NPC yellow. No Lua error.
- Walk away so his plate goes, come back within a minute as he speaks: still green.
- An NPC never seen on a plate: its name in silver (#C5D5E8), not yellow, no level.
- A hostile mob that yells with its plate up: red name.
- The chat prefix, game menu button, key bindings header, setup window and options window all say KkthnxUI Forever. The options window title shows the logo, the two-tone name and the version tag on a faint blue wash; the logo is clean, not jagged.

## Beveled (AzeriteUI) border size (2026-12-13)

- Border Style Beveled, reload. Action buttons, bag slots, buffs: the bevel sits around the icon and no longer covers its edge with a dark ring. Panels and tooltips: the band is a little thinner than before, corners meet the edges with no step.
- Hover a bag slot and an action button: the glow lies on the band. Proc glow (Auto) still uses the game's alert.
- Switch back to KkthnxUI and Pixel: unchanged.

## Game menu button and alert anchors (2026-12-13)

- Esc menu: the KkthnxUI Forever button shows our logo before the name, KkthnxUI in blue and Forever in gold, the pair centred. Hover: the name turns to the light hover blue and the border lights; leave: the two colours come back. The logo is clean, not jagged.
- Train several Cooking recipes at a trainer at once (alert mover in the top half): the recipe popups stack below the mover and there is no "Cannot anchor to a region dependent on it" error. Move the mover to the bottom half and repeat: they stack upward.

## December decorations (Config/GUI/Holiday.lua)

- [ ] Options window in December: the light wire lies on the top border and stops just inside both corners, its ends fading out.
- [ ] No bulb hangs over the info button, the title and version tag, or the close button; no bulb is cut in half at either end.
- [ ] The bulbs twinkle out of step; none goes fully dark.
- [ ] Resize the window wider and narrower: bulbs fill the new width and stay off the title and buttons.
- [ ] The snowman stands on the top-left of the window in front of the lights; drag the window to the top of the screen and he stays on screen.
- [ ] Game menu (Esc) in December: the tauren and gnome scene sits on the top border, its icicles hanging over both ends, the "Game Menu" header still readable.
- [ ] Set the clock past January 1st (or wait): neither shows.

## Release 1.1.13 review follow-ups

- [ ] Restart the game (not /reload) so the new textures load.
- [ ] Nameplate > Focus Highlight on, /focus a mob with a visible plate: its plate takes the focus color, no Lua error.
- [ ] Bag strip: right-click a bag slot out of combat: the bag options menu opens, no error.
- [ ] Hold Shift, open an NPC, close it, then within 2 s open another NPC without Shift: its quests are accepted as normal.
- [ ] Turn Bubble Speaker Name off and on without a reload: NPC names in bubbles take their reaction color again.
- [ ] Train several recipes at once (and with alerts at TOP): no "Cannot anchor to a region dependent on it".
- [ ] Rogue with poisons, shaman with an imbue, anyone with an oil: the weapon reminder agrees (/dump C_Item.GetWeaponEnchantInfo(0)).
- [ ] Show IDs on, in an instance in combat: hover an enemy buff on the target frame, no error.
- [ ] Minimap tracking menu > AddOns: a right-click on an entry reaches that addon.
- [ ] /dump K.AbbreviateNumbers(3000) gives 3K, /dump K.AbbreviateNumbers(1234) gives 1.2K.
