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
- [ ] Snow falls in the options window, behind all text, checkboxes, the title and the close button, and melts away above the footer.
- [ ] It moves smoothly, is already falling when the window opens, and fills a window made wider or taller.
- [ ] Flakes move out of the way of the mouse, and a gust blows them sideways every half minute or so.
- [ ] Snow builds up along the top of both panels over a minute and a half, resting on the border line from corner to corner, with no seam where it repeats or where the ends join. It is still there after closing and opening the window.
- [ ] Clicking the snowman brings a blizzard for about nine seconds, the extra flakes fall away after it, and the frame rate holds.
- [ ] Falling Snow on the General page turns it off and on at once, with no reload. The panels look the same without it.
- [ ] Set the clock past January 1st (or wait): none of it shows.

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

## Combat Text (Modules/CombatText, 2026-12-17)
- `/dump C_CVar.GetCVarInfo("floatingCombatTextCombatHealing_v2")` (the CVar exists on this client).
- Turn Combat Text on: `/dump GetCVar("enableFloatingCombatText")` reads 0 and Blizzard's own text is gone. Turn it off: the old value is back.
- Solo fight: hits taken left, hits dealt right, alerts above. A crit punches in bigger. A heal shows green. A dodge or parry shows the word.
- Number check in a real fight (not a dummy): amounts show with thousands separators and no Lua error (secret amounts through `BreakUpLargeNumbers`).
- Target a friendly NPC or party member being hit: nothing in the Outgoing area. Heal them: a green number there.
- In a group: no outgoing text until Show in Groups is on.
- Holy and Shadow spells: right colours? (the school can come back swapped on this client).
- Spell icon on a hit right after a cast; a white swing shows none. Watch whether PLAYER_SWING or UNIT_COMBAT arrives first.
- Add a 30 s+ cooldown to Spells to Watch, cast it in combat, stay in combat: one "<Spell> Ready". `/dump C_Spell.GetSpellCooldown(<id>)` in combat: are isActive and isOnGCD there? Does SPELL_UPDATE_COOLDOWN fire on expiry?
- Below 35% health: "Low Health" stays up under the alerts, and goes once you are above it or dead. Test shows it for three seconds.
- With Combat Text on: `/eventtrace`, filter UNIT_COMBAT, hit something. The event still comes with the game's own text off.
- Take hits under a shield that absorbs all of it, then part of it: "Absorb", then "-120 Absorb". Never "-0".
- Several hits at once, and a hit right after a crit: every number can be read.
- A watched cooldown that ends while you stand still: "Ready" comes on time.
- Log out and in again with Combat Text on: no text of the game's own next to ours. Type `/reload` in combat as well.
- Untick Enable mid-fight, `/reload` before combat ends: Blizzard's text comes back after the reload.
- Move UI: three Combat Text movers while on, none while off. Each style (Arc, Straight, Static) at font size 12 and 32, and the Test button.

## Chat cleanup (2026-12-17)
Turn on Short Loot and XP Lines. Group Learned Spells and Coin Icons are on by default. `/reload` after each switch.
- Reputation: kill a mob that gives reputation, or turn in a quest that does. The line reads `+25 Stormwind`. A loss reads `-25 ...`. Not confirmed on thott.bot: `/dump FACTION_STANDING_INCREASED, FACTION_STANDING_INCREASED_GENERIC, FACTION_STANDING_INCREASED_BONUS, FACTION_STANDING_INCREASED_ACH_BONUS`. If the line stays long, compare it with those strings.
- Skill: mine a node or pick a herb until it goes up. The line reads `Mining 76`. Learn a new profession: `New skill: Mining`.
- Quests: accept a quest. The line reads `Quest: <name>`. Turn it in: `Completed: <name>`. Not confirmed on thott.bot: `/dump ERR_QUEST_ACCEPTED_S, ERR_QUEST_COMPLETE_S`. Also check that no other system line ending in "completed." gets turned into `Completed: ...` by mistake.
- AFK/DND: `/afk` gives `AFK: Away from Keyboard` (or `AFK`), and moving gives `No longer AFK`. `/dnd busy` gives `DND: busy`, and `/dnd` again gives `No longer DND`. Not confirmed on thott.bot: `/dump MARKED_AFK, MARKED_AFK_MESSAGE, CLEARED_AFK, MARKED_DND, CLEARED_DND`.
- Friends: a friend logs in. The line reads `[Name] online`, and clicking the name opens a whisper. Logging out reads `Name offline`.
- Exploration: enter a new subzone. The line reads `Discovered: Goldshire (+85 XP)`. At max level it reads `Discovered: Goldshire`.
- Trainer: learn three or more spells at once. A single `Learned: [a], [b], [c]` line appears about half a second later, in the system colour. The links show a tooltip on hover. With a second chat tab that shows system messages, that tab gets the same single line too, not two and not none. Learn a single spell: you get `Learned: [a]`. Turn the option off: the full lines come back.
- Coin icons: loot money from a mob. The line reads `Money: 12[g] 34[s] 56[c]` with Short Lines on, and `You loot 12[g] 34[s] 56[c]` with it off. Check money split in a group, and the quest reward money line (`Received ...`). The icons sit on the text line and are not blurry. A client in another language uses its own GOLD_AMOUNT text, so check one if you can.
- No Lua errors during any of the above, with BugSack open.

## Coin icons across the UI (2026-12-18)
The Coin Icons switch is now on the General page and covers more than chat. With it on, every place below shows the KkthnxUI gold, silver and copper art, never Blizzard's round coins. Turn it off and `/reload`: Blizzard's coins come back everywhere.
- Item tooltips: hover a grey or white item in your bags. The sell price line has our coins, sized to the line.
- Merchant: the price under each item, the buyback tab and your money at the bottom of the window. Repair cost in the Auto Repair chat line and the Sell Junk line.
- Bags: the money line at the bottom of the bag window, the Sell Junk button, the junk section header and the gold tooltip with each character's money. Bank tab cost tooltip. Delete Cheapest confirm text.
- New art (restart the game, not `/reload`): flat yellow, pale blue and orange coins, as tall as the numbers beside them.
- Flight cost on the flight map, and the repair cost on a worn item at a smith.
- Trade window, mail and a split money box: the coins inside the boxes you type in.
- Auction house: prices in the list, the sell and bid boxes, your money at the bottom. Check that coins come back right after sorting and scrolling.
- Mail: the C.O.D. and attached money on an open letter, the money field when you send, and the Waiting tooltip on the mail icon.
- Trainer: the cost of each spell, the Train All tooltip and its `Learned N for ...` line.
- AFK screen: the gold row and the money fact.
- Chat: loot, money split and quest money lines as before, plus a print from another addon that uses Blizzard's coin markup. To test the last one: `/run print(C_CurrencyInfo.GetCoinTextureString(123456))` shows our three coins.
- Colourblind mode (Options, Accessibility): Blizzard's money frames show `g s c` letters, unchanged by us.
- Taint: open a merchant, sell and buy in and out of combat, open mail and the trainer. Nothing in `Logs/taint.log` names KkthnxUI.

## Profession bars (Skins/Professions.lua, 2026-12-18)
Skin Profession Bars is on by default (Skins page). `/reload` after turning it off or on, or after picking another bar texture.
- Open the profession book page. Each rank bar ("Skinning 94/150") uses the bar texture picked under Unit Frames, with a thin border and a trough in a dark shade of the bar's colour. No teal or brown art strip shows under or around it.
- Each profession has its own colour: Skinning teal, Leatherworking tan, Herbalism green, Mining stone, and so on. A profession at 1/75 still shows its colour in the trough, not black.
- The rank text sits on top of the bar and reads clearly. On a trial account at the cap, the red cap note still shows.
- Open a crafting profession. The rank bar at the top of the crafting page has the same look and colour.
- Skill up once (craft or gather). The bar moves to the new value and keeps its colour. No sparkle at the bar's edge.
- Click the Unlearn button (cancel the popup) and the spell buttons on the book page in and out of combat. Nothing in `Logs/taint.log` names KkthnxUI.
- `/dump C_TradeSkillUI.GetProfessionInfoBySkillLineID(393).profession` gives 11 on Forever. If it gives nil, the colour still comes from the skill line.
- Turn the option off and `/reload`: Blizzard's own bars come back.

## Chat gaps and class backgrounds (2026-12-18)
- Say `discord.gg/abc`, `wowhead.com` and `wp.gg`. The first two are links that open the copy box, the last is plain text.
- Turn Class Colored Names off and `/reload`: names lose their class color in say, party and numbered channels. Turn it on and `/reload`: they get it back, General and Trade included.
- `/tt hello` with a player targeted whispers them. `/tt` alone opens the chat box on a whisper to them. With no player targeted it prints one line.
- Ctrl and the mouse wheel over the chat moves a page, Shift jumps to the top or bottom.
- Turn Watch Your Name off: your own name is no longer colored in chat, your other keywords are.
- Linked guild Discord, if you have one: links, emojis and keywords work, and the channel tag reads [D].
- Open the character window, then inspect players of other classes. Each shows its own painted background, not stretched, with the details pane open and closed. Check the gear slots still read well over it.

## Minimap buff and debuff timers (2026-12-18)
- `/kk auras` fills both blocks. Each timer sits centered on the bottom border, over it and not behind it, and the second row does not touch the timers above.
- Debuff timers are larger than buff timers. Change Buff Size, `/reload`, and the timer follows.
- The m, h and d are in your class color, the number is white. Under a minute shows a bare number. Turn Class Colored Timer Letters off and `/reload`: the letters go white.
- A real buff and debuff match the preview, in and out of combat. A stacking one shows its count top right, a magic or poison debuff its badge top left.
- Use a sharpening stone, oil or poison: its timer matches the buffs beside it and stays on the border as it counts down.
- Target, party and nameplate icons look the same as before.

## Combat review fixes (2026-12-18)
- In a raid, set the raid Power Bar to Mana Only and `/reload`: warriors and rogues have no power bar and their health fills the frame. Healers Only does the same for everyone without the healer role.
- With Friendly NPC Names and Hide Friendly Plates in Combat on, open the options, start a fight and turn the hide off. NPC names come back when the fight ends.
- `/dump KkthnxUI[1]:GetModule("Auras").Buffs:IsProtected()` in combat. If it says true, the buff row waits for combat to end before it moves for a weapon enchant. If false, it moves at once.

## Reminders, mail and flights (2026-12-18)
- Turn on Enable Reminders. With Herbalism or Mining and nothing tracked, out in the world, the icon shows and a click starts tracking. It goes away on its own. Turn on Track Beasts instead: no icon. Walk into an inn: no icon.
- As a hunter, drop under 200 arrows or bullets: the ammo icon shows with the count. Take the ammo off: the icon still shows.
- As a warlock with no Soul Shard and no demon, the icon offers the Imp.
- With Flight Times on, go AFK in the air and come back after landing. `/kk flights` shows the real flight time.
- With Enhanced Mail on, press Take All on a mail with gold from a stranger and cancel the question. It does not come back. Accepting it takes the gold.
- In a dungeon, loot a mob while an NPC is targeted. The loot window lists its items.

## Target arrows (2026-12-18)
- Target a mob: gold chevrons with a soft dark shadow point at its bar from both sides. Switch targets and they follow at once, none stay behind.
- Both arrows stand equally far from the bar, also while the mob moves. Their shadow is soft and thinner than the plate's gold glow at sizes 14, 20 and 28, with no black outline, and does not darken the gold. The edges are smooth, not stepped.
- Target an elite and a quest mob: the arrows sit outside the elite icon and the quest count, not on them.
- Let the target cast: the spell icon under the left arrow is not covered. Sheep it: the crowd control icon is drawn over the arrow.
- Pick Spearheads, Winged, Daggers and Framed in turn: each shows its own shape with nothing of the next one beside it, points at the bar from both sides and stops as far from it as Chevrons do.
- Target Arrow Color set to Reaction: red on a hostile mob, yellow on a neutral one, and the neutral one turns red when it attacks you. White and Class Color change at once.
- Change the style, size and color with a target up. Each shows without a reload. Off hides them.
- Target a friendly name-only player and a totem badge: no arrows, only their own glow.

## Improvement pass (2026-12-21)
- Keybind mode, on a character with its own keys (back up the `bindings-cache.wtf` files under `WTF` first): `/kk bind`, bind a key, untick "This character only", pull a mob. The character's keys and the new one are still there.
- Warrior, or a druid in bear form: target an enemy far away. The target frame dims, and is at full strength in melee.
- In a party, run the `UnitInRange` line above. If it prints true, target that member and let them walk away and back: the target frame fades and returns. With a 3D portrait on, watch it for flicker.
- Open the character window, pick Statistics, then drag it, Ctrl and wheel it, Shift and right click it. It answers like the Skills tab.
- At 1440p turn Auto UI Scale off and reload: the size stays the same.
- Rogue with a poison above your level and one you can use: the reminder offers the one you can use.

### Holes in the aura rows
- `/reload` in the middle of a fight, and log in inside a battleground: your buffs, your debuffs and the target's rows all show, with no "disallows tainted access" error.
- Alterac Valley or a 40 player raid, more than ten buffs on you and more than ten debuffs on the target: no gaps in your buffs, the target's rows or the nameplate debuffs, in the fight and after it. Tanking a boss with a full debuff bar is the hardest case.
- Same fight: a click on a nameplate's debuff icon still picks the mob, and out of combat a right click on one of your own buffs removes it.

### Unit frames
- Lead a party, start a ready check, then make it a raid: crown on the portrait, the answer over your health bar, "Group 1" in the bar's lower right corner. Target and focus another leader: they have the crown too.
- Flag for PvP in a friendly town, then turn it off: the time counts down under the badge from 5:00 and goes away with the flag.
- Priest, paladin, mage, shaman or druid with a debuff you can remove: your own frame and your pet's light up as party frames do.
- Focus with buffs and the PvP icon on: buffs sit above the frame and clear the castbar.
- Raid with Show Main Tanks and Show Pets on: set a main tank and a main assist, also in combat. Both show, each with its target level beside it. `/kk test raid` shows and hides both blocks.
- Show Big Defensives on, someone uses Shield Wall, Divine Shield or Ice Block: note which of them the game counts.

### Nameplates and bars
- A caster aims at you, then at someone else: red glow around the cast only when it is you. Note whether any spell gets the purple one.
- Point at spells in the spellbook, professions and talents: every button with that spell pulses gold, also after a page change. Learn a spell with a free slot: its button glows once the icon has landed.

### Windows
- Die twice, the second time from a fall: no Death Log button that opens the first death.
- Group Tools as a member, an assistant and the leader: greyed buttons say why.
- Delete a bag category, name a group like one you have: the first asks, the second says why not.
- Point at a herb and an ore node: the needed skill is in the line, in color.
- Death popup, party invite, ready check, role check and a timed quest: the addon's look, buttons work, no "Interface action failed" line.

## ShestakUI with Shadow border style (2026-12-19)
- Restart the game first, the art is new. Pick ShestakUI with Shadow under Border Style and reload: the same thin line as ShestakUI, with a soft black shadow around the outside of windows, bars and buttons.
- Look at action buttons and bag slots next to each other, then at a window over bright ground such as snow or sand: no hard end to the shadow, and no dark smear over the line of the next button.

## ShestakUI border style (2026-12-18)
- Pick ShestakUI under Border Style and reload: every frame has one thin grey line with a black line on both sides, the same thickness on all four sides.
- An uncommon or better item in the bags has its quality color at full strength. Forever Gold and a Border Color of your own replace the grey.
- Hover and press an action button, and turn on a stance: the glow follows the line.

## Masque on the bars (2026-12-18)
- Without Masque: the bars look as before.
- With Masque: /msq lists KkthnxUI with Action Bars, Pet Bar and Stance Bar. Each skin shows on all three, with one border and no second slot or hover glow of ours.
- Hover, press and toggle a button, start an attack, equip an item that is on a bar, and cast something with a cooldown and with charges.
- Key, count and macro text stays readable and inside the button. Change a bar's button size: the skin follows.
- A round skin: icons, cooldown and empty slots are round. Note how the proc glow, the pet autocast ring and the swing sweep look on it.
- Switch one group off in Masque: one question to reload, and after it that bar has our look back. Switch to a Masque profile where a group is off: the same question.
- Gloss and Backdrop on in Masque: an empty action slot and an empty pet slot look empty, and a filled pet button looks like a filled action button.
- A round skin: cast from the bar. Do the cast fill and its flash spill past the circle?
- Pet bar in combat with Show Grid on, and a stance change in combat: no errors, empty pet slots have the skin's border.

## Button panels
- Guild button: the number matches the guild window. Is it readable over the tabard, at small button sizes too?
- `/run print(issecretvalue((GetGuildRosterInfo(1))), GetNumGuildMembers())` in a city, then during a boss fight.
- The message of the day shows after a login, and is still there after `/reload`.
- Move the mouse from the button onto the panel: it stays. Wheel scrolls, headings sort, a click whispers, right-click invites. After a whisper from the panel, check `Logs/taint.log`.
- Social button: a friend in WoW Forever, one in another game, one in the app. The game's own tooltip returns while the button announces a group.
- Character button: sell, repair, buy, send and take mail, train, fly, trade, turn in a quest. Each lands under its own name. Bank deposits are not counted.
- Session survives `/reload` and starts at zero after a login.

## Loss of control
- Options, Skins, Test Loss of Control: the text does not touch the icon, the lines fade out at both ends, the number counts down.
- The real one (a duel with a rogue, a fearing mob): same look and same place as the test, the border returns once the icon has landed, no Lua error.

# 1.1.21

## Unit frames without a reload
- With `/kk test` up, drag Width, Health Height, Frame Spacing and the aura sizes for party and raid. The frames follow at once and no icon is left at the old size.
- Change a health text format and a castbar height. Turn the latency zone, channel ticks and cast icon off and on, then cast and channel.
- Change a width in combat: nothing moves until the fight ends, then it does, with no "Interface action failed" line.
- Set Power Height to 0: the setting asks for a reload. Set it back: the mark goes away.

## Blizzard border style (2026-12-19)
- Pick Blizzard under Border Style and reload: every frame has a thin silver line, brighter along the top, with round corners and a soft shadow. All four sides are equally thick.
- Action buttons and bag slots: no icon corner sticks out past the round corners.
- Hover a button, light a proc, and look at a rare or epic item: glow and quality color follow the line.
- Forever Gold, Class Colored Border and a Border Color of your own all show. The corner on the minimap lies on the line.

## Filigree border style (2026-12-19)
- Pick Filigree under Border Style and reload, with Border Color white: a thin green-grey line with a dark outline, and gold and blue ornaments in the corners.
- Small icons (auras, bag slots) and thin bars: the corners look right and cover nothing you need to read.
- An uncommon or better item, Class Colored Border and Forever Gold: the whole border takes the one color, corners too, with no leftover gold or blue. Set back to white, its own colors return.
- Two action buttons side by side at the smallest spacing you use: the borders do not run into each other.

## Steel border style (2026-12-19)
- Pick Steel under Border Style and reload: a flat warm grey band two pixels wide with corners cut at an angle, equally thick on all sides and along the cuts, with a soft shadow outside and a longer one inside.
- Action buttons and bag slots: no icon corner sticks out past the cut corners, and the bag slots keep a gap between their borders.
- Quality colors, Class Colored Border, Forever Gold and a Border Color of your own replace the grey.

## Move Blizzard Windows, reset and tabs (2026-12-19)
- Drag a window twice, then Shift + right click it: it goes back to where the game had it, also after Ctrl + wheel sizing.
- Drag the character window from its skills and honor tabs, the inspect window from its honor and guild tabs, and the group finder from each tab.
- With Smaller World Map on, switch the map between large and small: the small one stays where the game puts it.

## Open Flight Map (2026-12-19)
- Talk to a flight master: the flight map opens at once. Hold Shift while talking: the conversation stays.
- A flight master who offers or takes a quest keeps the conversation.
- Turn the option off, no reload: the conversation shows again, also with Skip Gossip on.

## Sleeping bag pin (2026-12-19)
- Restart the game fully first, the icon is a new file.
- The next hiding place shows the round bag icon with the gold mark, sharp and about as big as the other pins.

## Trainer pins (2026-12-19)
- On the map of your faction's capital, the pins are your class's trainers with the class icon, plus one round badge for each profession you know. Nobody else's.
- Both kinds of pin are sharp, the badge is centred on its glyph, and neither is much larger than the innkeeper's.
- Stand next to three of them: the pin sits on the trainer. Note any that is off, or an NPC of the wrong faction.
- Hover: a class trainer says "Hunter Trainer" and the like, a profession trainer adds its ranks, and a pin shared by several lists each on its own line.
- Learn or drop a profession with the map open. Its pins appear or go within a second.
- Trainers in the map's filter menu and in the options hides them at once.

# 1.1.20

## Options window
- Every page opens, and the three new pages (Alerts, Questing, Cursor Trail) show their own icon, not a green square.
- Change a slider, a checkbox, a color and a list, then press Undo four times. Each goes back, and the window jumps to it.
- Reset Page, then Undo: everything returns in one press. Both buttons are grey when there is nothing to do.
- `/kk nameplates` opens the page, `/kk castbar` searches, `/kk asdf` prints one line and opens nothing. `/kk` still toggles the window.
- Reload UI from the window: it opens again on the same page. A plain `/reload` does not open it.
- Turn off Enable Minimap: Off shows beside Minimap in the list.
- Change a slider, pick a color, then press Undo with the color picker still open. Only the color goes back.
- Nameplate test plates: take damage while they show. The sample percentages stay.
- Fold the stats pane, `/reload`, open the character window: the durability tab is at the bottom right at once.

## Aura watch (druid, priest, paladin, warlock, in a group)
- Cast, refresh and dispel a watched buff on a member in combat. The corner icon appears, restarts and goes away.
- Move members between raid groups: no corner keeps the old member's buff.

## Settings that apply live
- Restart the game fully first. Nameplates gained new files, and a /reload does not load those.
- Nameplates, near enemies with Test Plates on: drag Width, Height, Name Size, Castbar Height, Debuff Spacing and Max Debuffs. Real and test plates follow, with nothing drawn twice.
- Drag Minimap Size: picture, border, strips and mover follow, and the picture is not a stale one. Switch each minimap text off and on.
- `/kk auras`, then change Per Row and Spacing. With the preview off, change Sort Order with real buffs up.
- `/kkroll test`, then change the roll bar size. With a loot window open, change Row Height.
- Chat size, font and opacity, then zone: the size holds.
- In a fight, change minimap size, aura spacing, micro and bag button size and nameplate width. Nothing moves and no blocked message shows until the fight ends.
- Quest mobs: kill one and the count on its neighbours updates within half a second.

## Review fixes
- Delete Cheapest Junk: confirm one grey item. It is gone. If the game blocks it, the item goes back to the bag and chat says so.
- Open a color swatch and close it: Undo stays off. Pick a color, wait, press Cancel, then Undo: the color from before does not change.
- Unit frames off, nameplates on: First Name Only can be changed and the plates follow.
- Blackmaw Hold in Azshara: is the dungeon door at our pin (34.9, 23.6) or at 38.6, 33.2?
- GCD bar on: a spell with a cast time opens the bar as the cast starts. Cancel the cast and the bar goes away.
- Master loot in a group: the game's loot window opens and an item can be assigned. Turn master loot on with our window open: ours closes, and the corpse opens in the game's window. Leave the group: ours is back.

## Campfire pins
- Restart the game fully first, the icon is a new file.
- Horde: a fire at Durotar 52.1, 47.4, Mulgore 46.1, 67.4 and Tirisfal 57.3, 55.5. Alliance: Elwynn 44.9, 63.2, Dun Morogh 46.7, 53.8 and Teldrassil 57.6, 56.6. Both: Zephras Isle 41.7, 44.8. Each pin sits on the fire.
- The pin is sharp and about as big as the innkeeper's. Its tooltip names the camper, and a click sets a waypoint.
- Campfires in the map's filter menu and in the options hides them at once.

## Mana and energy sparks (2026-12-18)
The addon side is tested with a fake clock. How the game refills power is taken from other authors' logs, so check it first.
- Below full and not casting, run this on a mana user, then on a rogue or a druid in cat form. Gaps near 0.1 mean smooth regen, gaps near 2 mean ticks:
  `/run local f,n,t=CreateFrame("Frame"),0,GetTime() f:RegisterUnitEvent("UNIT_POWER_FREQUENT","player") f:SetScript("OnEvent",function(_,_,_,p) n=n+1 if n<30 then print(p,format("%.2f",GetTime()-t)) end t=GetTime() end)`
- With smooth regen, no white spark shows on the power bar: not after login, not after a cast, not after a shapeshift.
- `/kkdebug powertick`, `/reload`, spend some power, then `/kkdebug dump powertick`. It says the power refills smoothly.
- Cast a paid spell: the gold spark and countdown run for five seconds, and mana starts to climb as they end. Cast again halfway: it starts over.
- Wand, Auto Shot, and a spell made free by Clearcasting do not start it.
- Channel a paid spell longer than five seconds (Blizzard, Tranquility, Hurricane). Note whether mana climbs after five seconds or only when the channel ends. The countdown assumes five seconds.
- Druid: shift to cat or bear. The gold spark runs along the small mana strip with the seconds above its left end, readable over the health bar. Shift back within five seconds: the countdown moves to the mana bar with the right time.
- Turn Show Additional Power off and `/reload`: no countdown in a form, and no error.

## New sparks (2026-12-18)
- Cast a spell, watch a target cast, swing a weapon, start a test roll with `/kkroll`, drop a totem, and look at the experience bar. Each has the new spark, centered on the edge of the fill.
- The spark is an even line from border to border, with nothing showing above or below the border. Only on the druid strip, which has no border, do its tips reach slightly past the bar.
- Change the height of a swing timer and of the experience bar: the spark follows, and gets thicker on taller bars.
- Totem sparks have the color of their element, with no gold in them.

## About page (2026-12-18)

- Restart the game first, the hat and the donation icons are new files.
- The santa hat sits on the K with no gap under its white band, and its top is not cut off with the page scrolled all the way up.
- Support KkthnxUI shows PayPal in blue, Buy Me a Coffee in yellow and Ko-fi as a white cup with a red heart. Copy selects each link, and each opens your own page in a browser.
- Undo and Reset Page are gone on About, What's New, Profiles and Move UI, and sit clear of the line on every other page.

## Durability tab (2026-12-18)

- Open the character window: the tab hangs centered under the stats pane with its top edge behind the window's border and no gap.
- Its text has the same size, fonts and colors as the stat rows above it, centered in the tab.
- Fold the details pane: the tab moves to the bottom right of the window. Unfold: it moves back. Open Reputation: it is gone there.
- Point at it with worn gear on: worst piece first, icons and quality colors right, repair cost close to what a vendor asks (bag items are not in it). The damaged slots glow, red for broken and orange for the rest.
- Repair with the window open: it changes at once. Take all armor and weapons off: it goes away.
- With a controller: the button hints under the window and the tab do not cover each other.

## Review fixes, second round (2026-12-18)

- Hunter with 200 or more ammo: every digit of the count shows inside the ammo slot.
- Social button: friends who play Forever have a Horde or Alliance crest, other friends none.
- `/kk test`: leave test mode, and every frame shows its own unit again.
- Warrior or rogue: no five second countdown. Pull a neutral mob: its plate turns red as it starts to fight.
- Options: point at the track of a slider, a dropdown and a greyed checkbox. Each shows its tooltip, and nothing glows on the greyed one.
- Sell Junk while moving a grey item: it is sold a moment later, and chat counts it once.
- German, French or Russian client: no cut or overlapping labels on the bag buttons and in the installer.
