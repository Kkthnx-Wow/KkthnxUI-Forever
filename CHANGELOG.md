# KkthnxUI 1.1.25

## New

### Quest tracker

- KkthnxUI now has its own quest tracker. It groups the quests you track by zone, with the zone you are in first. Click a zone to fold it, and it shows how many of its quests are ready to turn in. Current Zone Only leaves out every other zone. A long list scrolls with the mouse wheel.
- An icon in front of each quest shows whether it is ready, failed or timed, what kind of quest it is, or what to do next.
- Background and Border puts the gradient and border of the UI's windows around it. Off by default.
- Finished quests say where to turn them in. Point at a quest to read what it asks for.
- Counts are colored by progress, an objective that makes progress flashes, and timed quests count down.
- A quest's usable item has a button beside it. While one is shown in combat, counts keep up, and new quests, scrolling and folding wait for the end of the fight.
- Click a quest to open it, Shift-click to stop tracking it, right-click for its menu. Click its icon to point the game's arrow at it, and again to clear the arrow.
- A quest's tooltip shows the experience and money it gives, how far away it is, and the progress of your group.
- Right-click the "Quests" header to sort and filter the list, fold or open all zones, track every quest of the zone you are in, or stop tracking finished ones.
- Three more options, off by default: Ready Quests First, Fold Other Zones and Show Distance.
- In dungeons and raids, and in battlegrounds, the tracker can fold or hide itself.
- Off by default. Turn it on under Quest Tracker. It stays off while Questie's own tracker or the Gamepad UI is on.

### Buffs

- Aura Watch Spells, under Aura Watch on the Unitframes page, sets which buffs light a dot on party and raid frames. Each has its own place and color, and counts from you or from anyone. Changes show at once, and each class keeps its own list.
- Hidden Buffs, on the Auras page, keeps buffs off the display by the minimap.
- Both lists, and Buffs to Cancel, have a button to pick from the buffs you have. In the first two, one rank stands for all of them.

- Each unit frame's page has a choice of which auras it shows. Target and focus have separate ones for friends and enemies, such as only your own debuffs on enemies or only the buffs you can cast on friends. The player, boss and arena frames have shorter lists. Pet, party and raid frames can differ from Group Dispel Debuffs Only, after a reload.

### Nameplate health text

- The health text can be a percent, a number or both, and can stay on at full health.

### Reputation and profiles

- Follow Reputation Gains, for the experience bar, watches the faction you just gained reputation with. Off by default.
- The Profiles page can give each talent group its own profile. A change of talents then offers the reload it needs.

### Gold star on new quests

- Quests that original Classic did not have get a gold star in front of their title, in the quest tracker, an NPC's quest list and the quest text. On by default, turn it off with Star New Quests under Quest Extras.
- Some of them are in today's Classic Era too, which got them after original Classic.

### Quests on the map

- The world map shows the quests you can pick up, just above whoever gives them. Quests original Classic did not have glow gold. Givers close together share a pin with a number, and pointing at it lists their quests. Click one to set a waypoint.
- Quests for another side, race, class or profession, above your level or later in a chain are left out. Where the data is not sure, the tooltip says a quest may need an earlier one first.
- New Quests Only and Low-Level Quests are under Travel Pins and in the map's filter menu, both off by default.
- About half of the open quests are known so far. With QuestieDB installed the map shows more. While Questie shows available quests itself, these pins stay away.
- Trainers, innkeepers, campfires and spirit healers now use the same open data as the quests. It lacks a spot for about 270 trainers, most of them Alliance, 13 innkeepers and over half of the graveyards. With QuestieDB installed nearly all of them show anyway. Without it, most are added for all your characters when you talk to a trainer or innkeeper, or when a spirit healer brings you back to life.
- Quest and service data from [Efficient Games](https://efficient.games), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) and shortened for this addon.

## Changed

- Dividers in the options, bags, Game Menu, info panel, AFK screen and chat tabs are thicker, with round ends.
- The arrows, locks, gears and other small icons are redrawn, thicker and rounder.
- The target arrows on nameplates are redrawn with rounder ends, in all seven styles.
- Gaps between windows, buttons and labels are the same size across the UI. Bars, unit frames and the minimap you never moved sit a little further from the edge of the screen.
- Move UI names the anchor points, the action bars, the minimap and the target of target in your language, and its panel has more room.
- The AFK screen also closes for a loot roll, a role check, a shared quest and a guild invite.
- After `/kk chat` you are asked to reload, which finishes setting up the new chat tabs.
- The dots of Aura Watch are drawn by the game, which is meant to keep them lit during a fight. Weakened Soul is the exception and can still go out. Paladins get a dot for Oath of Light.
- Only My Debuffs on unit frames cuts down enemies only. You and friendly targets show every debuff.
- Nameplate health text is a percent in fights too, and blank at full health.
- Caster and Melee Colors leave neutral mobs yellow.
- Shared Debuffs on nameplates also cover Scorpid Sting, Insect Swarm and Vindication.
- With several upgrades among the rewards, or two that sell for the same, Auto Quest leaves the choice to you. The same goes for a weapon your class can still learn to use.
- `/pull` posts every tenth second and the last five, and stops when the fight starts early.
- Escape closes an open list first, then the side panel of the options, then the window.
- Buttons on the channel bar are translated, and Wsp, Inst and Roll say what they do when you point at them.
- The page for custom nameplate colors shows names and has an Add Target button.
- Items Marked as Junk lists your junk marks in the options, where you can add and remove them.
- The battleground window that asks you to enter wears the UI's look.
- Outside a fight, Shift-click a quest item in the tracker to link it in an open chat box.

## Fixed

- With Quest Levels at NPCs on, a long quest title in an NPC's list could run into the quest below it.
- Translations name options and buttons the way the options window does, in all six languages.
- A hunter's aspect bar hides while you control another creature, so it no longer lies over the possess buttons.
- The quest count on the map's quest log sits in the middle of its box.
- Going away while a group invite was on your screen turned the invite down. The AFK screen now waits until you have answered. The same goes for an open trade and the countdown of `/quit`.
- A stranger's guild invite was not declined while the AFK screen was up.
- With Max Buttons below 12, the key of a hidden slot could still cast what was in it, and so could the keys of a bar you turned off. They do nothing now.
- Learning two ranks of a spell at once could overwrite a low rank you keep on your bars.
- Target, focus, party and nameplate cast bars are green for channels, as your own is.
- After turning the nameplates off, enemy plates stayed hidden if Enemy Plates in Combat Only had been on.
- The reagent and keyring windows come back after you hide the interface.
- Only real Battle.net friends count as friends for automatic invites and blocked invites.
- Quest Announce no longer sends old progress when you turn Objective Progress back on.
- A player's class no longer goes missing from tooltips when the game hides who it is.
- "10 Goldthorn" in chat no longer gets a coin.
- Sell Outgrown Gear keeps gear with a use effect.
- A macro with `[btn:1]` also works from its key.
- A new spell rank is put on your bars even when its text loads late.
- The stance bar hides while you control another creature.
- A faded pet bar shows while you drag a pet spell.
- Mobs no longer show a pet's owner as their title.
- A warlock who sacrificed a demon is not asked to summon one, unless Demonic Pact is known. Hunters with Trueshot Aura are reminded of it, and more elixirs and foods count.
- A long winner's name on a loot roll no longer covers the item's name, and the buttons stay big enough on a low bar.
- Minimap buttons made with LibDBIcon are collected too when the addon has a word like Pin in its name.
- Colors picked in the setup window can be undone in the options.
- Bag search, Blocked Words, chat keywords, names in chat and `/find` ignore case for letters such as И, É, Ä and Œ too. A search for "меч" now finds "Меч".
- A friend's second invite is accepted automatically again after they withdrew the first.
- The combo points on a nameplate appear when your target turns hostile, as in a duel, and go when it ends.
- Meeting a pack of enemies for the first time should stutter less. Their buff and debuff rows are built one per frame, debuffs first.
- Languages you do not play in are no longer built at login.
- Show Debuffs for the party is grayed out while Raid-Style Frames is on, since the raid's own setting counts there.

# KkthnxUI 1.1.24

Restart the game after this update. A `/reload` does not load the new files.

## New

### Bags and bank

- A storage window shows the bags, bank, worn gear and mail of each of your characters, wherever you are, with one search across all four. Open it from the button on the bags or with `/kk bank`. A character shows up once you have logged in with it, and its bank and mail once you have opened them.
- Item tooltips list your other characters on the realm that hold the item. Count on Other Characters, on the Tooltip page, turns it off.
- Right-click a bag section to move everything in it to the bank, the bags, a trade or a mail, or to sell it after a question. New items can be marked as seen there.

### Unit frames

- Frames show a level only when it differs from yours. Elites, rares and bosses always show theirs.
- Hide Level at Max takes the level off your own frame at the highest level. Off by default.

### Chat

- While you are scrolled up, a button counts the new messages and takes you down to them.
- Names of your group's members are colored by class inside messages.
- The same away or Do Not Disturb reply from a player shows once every five minutes.
- `/gr` and a message goes to your party, raid or instance group, whichever you are in.

### Setup and commands

- The setup window has new pages to choose the parts of the interface and what gets automated. Quick Setup does the usual steps at once, and a reload is only asked for when a choice needs one.
- `/kk help` lists the commands.

### Auto Quest

- Escorts, timed events, choices you cannot undo, quests that cost reputation and mount picks are left to you. Leave Risky Quests to Me turns this off.

## Changed

- Most Quality of Life, Automation, Chat, Tooltip and Group Finder options work at once, without a reload.
- Options that depend on another one are grey and say what to turn on first.
- The button that scrolls the chat to the newest line sits at the bottom of the window and has a new arrow.
- Blocked Words comes with common seller phrases. A list you made yourself stays as it is.
- `/kk resetpos` asks before it moves every frame back.
- The setup window hides during a fight and comes back on the same page.
- Test nameplates open beside the options window with more room between them.
- Map coordinates and names of targeted units are easier to read.
- Large pulls cost less at once, because nameplates build their aura rows one after the other.

## Fixed

- The highlight for debuffs you can dispel works during combat on your own, party and raid frames.
- A party member's cast bar no longer stays over their name when they get out of sight in the middle of a cast.
- As a tank, mobs held by the other tank are blue in dungeons and raids too.
- Selling from the bag menus leaves out quest items and items you can still return for a refund.
- Blizzard's Sell All Junk button hides when it would sell something KkthnxUI keeps.
- Train All counts only what the trainer really taught you.
- Blizzard's tooltip no longer stays up after a reload.
- Alerts start clear of the Group Tools button.
- The ammo count fits its slot, and grey and white gear no longer gets a missing enchant mark.

# KkthnxUI 1.1.23

Restart the game after this update. A `/reload` is not enough when you come from 1.1.21 or older.

## Fixed

- Your buffs no longer go missing, with a "disallows tainted access" error, after you log in or reload during a fight. This came with the aura fix in 1.1.22 and could affect other aura rows too.

# KkthnxUI 1.1.22

Restart the game after this update. A `/reload` does not load the new files.

## New

### Unit frames

- The player, target and focus frames show a crown on a group leader. Your own frame also shows your answer to a ready check and, in a raid, the number of your group. Show Group Icons turns this off for each frame.
- The time until your PvP flag drops counts down under the badge on your frame.
- Your own frame and your pet's light up for a debuff you can dispel, the way party frames do.
- Focus can show buffs and the PvP icon. Both are off until you turn them on.
- Show Main Tanks lists the raid's main tanks and main assists with their targets. Show Pets adds the raid's pets. Both are off by default, on the Raid page, and have their own movers.
- Show Big Defensives puts an icon on party and raid members while a strong defensive cooldown is on them. The game decides which spells count. Off by default.

### Nameplates

- A cast aimed at you has a red glow around its castbar. A cast the game marks as important has a purple one. Each has its own option.

### Action bars

- Pointing at a spell in the spellbook, the professions book or the talents lights every button that holds it.
- A newly learned spell glows for a moment on the button it lands on.

### Skins

- Confirmation popups, ready checks, role checks, group invites that ask for a role and quest timers match the game menu. Popups, on the Skins page, turns it off.
- A new border style, ShestakUI with Shadow: the thin ShestakUI line with a soft shadow around it.

## Changed

- Deleting a bag category or clearing your assigned items asks first, and a bag group name you already use is refused with a message.
- Greyed buttons in Group Tools say why you cannot use them, and Convert to Raid is greyed once the group is a raid.
- Clicking the text beside a checkbox works in setup, keybind mode, Move UI, the bug report and the world map.
- Block Invites writes one line per player and minute, so someone who keeps asking cannot fill your chat.
- With shared quests blocked, an escort quest started by a stranger waits for your answer.
- The bind on pickup question that Fast Loot answers for you no longer shows for a frame.
- The Show in Groups tooltip for combat text says that nothing shows on your target in a group while it is off.

## Fixed

### Auras

- Buffs and debuffs past the tenth no longer leave empty gaps when they first appear in combat, most often in 40 player raids and Alterac Valley. This covers your buffs, the target's rows and the nameplates.

### Unit frames and nameplates

- The range fade of the target and focus frames works for warriors and for druids in bear form, and follows a party member you have targeted.

### Action bars and windows

- Keybind mode saves your changes when a fight interrupts it.
- The Statistics tab of the character window can be dragged and scaled like the others.
- Turning Auto UI Scale off keeps the interface at its current size.
- The options side panel opens above other windows and no longer lets clicks through.

### Bags and automation

- Junk selling checks each item again right before it sells it. An item you star, put in an equipment set or take the junk mark off in the meantime is kept.
- The poison and weapon reminder offers one your level can use.
- Empty bag slots keep the game's slot art when its support for old addons is off.

### Chat, map and the rest

- Keywords of a single letter no longer break the color of a chat line.
- The repeat filter no longer mixes up two different chat lines.
- A death the game kept no recap for no longer offers the Death Log of an earlier one.
- The away screen stays up for a group invite that is declined for you.
- The spirit healers in Thunder Bluff and Darnassus no longer have a second pin.

# KkthnxUI 1.1.21

## New

### Unit frames without reloads

- Most unit frame settings now change the frames as you move them: width and height, spacing, aura rows, health and power text, name length, castbars, class resources, smooth bars and range fade.
- Some changes still need a reload, such as turning a frame, portrait or power bar on or off. Those keep their reload mark.
- A change made in combat applies when the fight ends. The `/kk test` frames follow your changes too.

### Borders

- Three new styles under Border Style: Blizzard, Filigree and Steel. Blizzard has a silver line and round corners like the game's own tooltips, Filigree has a small ornament in each corner, and Steel is a flat grey band with cut corners.
- The KkthnxUI and Beveled borders are redrawn on the pixel grid, so their lines have the same thickness on all four sides.
- Class Colored Border, on the General page, gives every border the class color of the character you are playing.
- The minimap button collector has a corner piece cut from each border style.

### World map

- Trainers join the travel pins. You see the trainers of your faction for your class and the professions you know, with the ranks they teach. Trainers standing together share one pin.
- The Cozy Sleeping Bag pin has a new icon.

### Flight masters

- Talking to a flight master opens the flight map right away. Hold Shift to keep the conversation open. Flight masters with a quest for you are left alone.
- Open Flight Map under Quality of Life turns it off.

## Changed

- Bags grow into a second column when they would run off the screen. The bottom of the window is shorter when you track no currency, and searching opens folded sections.
- The reagent bag opens beside the bags when there is no room above them.
- A starred item counts as kept everywhere. It is never sold as junk, sorted with the junk or offered by the cheapest item delete button. Greys in an equipment set are safe from junk selling too.
- The game's own Sell All Junk button hides while it would sell a grey you starred or put in an equipment set.
- Dropping an item on a bag in the bag strip puts it in that bag.
- Pet bar buttons show when an ability is out of range, in the same colors as the other bars. Stance buttons show their keys.
- A bar that fades out of combat shows while you drag a spell.
- Setup asks before it replaces your chat tabs, and your own channels move to General. It stays open through loading screens and cinematics, and starts over when you open it again.
- Fonts and bar textures from addons that load after KkthnxUI show up in the lists.
- Windows you drag land on whole pixels, so their lines stay sharp.
- The options window has its footer in line with the panels, larger small text and room for longer labels in other languages.
- Move Blizzard Windows can drag seven more tabs: Skills, the PvP rank, the PvP and Guild tabs of the inspect window, and the three Looking For Group tabs.
- The red requirement tint waits until an item has loaded, so items are no longer tinted by a guess.

## Fixed

### Windows and map

- Shift and right click on a dragged window puts it back in the game's place, also after several drags. A window the game has moved since then stays where it is.
- A resized window keeps its corner, and its scale holds when another window opens or closes.
- A drag ends when the tab you are holding closes.
- Smaller World Map leaves the place of the windowed map to the game.

### Action bars

- Keys for aspects and the quest item follow Cast Actions On. Mouse clicks always act on release.
- The button to leave a vehicle or land early shows with Extra Buttons turned off.
- The possess bar's cancel button works again after an early landing.
- Pet abilities on autocast are no longer marked as in use, and key text does not stay red on an emptied slot.
- Proc glows follow the size of their button.

### Unit frames and nameplates

- Party pet frames update when a pet is called or dismissed.
- A cast after an interrupted channel is no longer drawn as a channel.
- Role icons refresh when the group changes.
- Target of target frames keep up when their unit changes in dungeons, and their portraits ignore other units.
- Nameplates keep their click area after a settings change. One that turns from a name into a bar shows a cast that is already running.
- A neutral unit that changes sides gets the right name color.

### Tooltips

- The gap between the tooltips of compared items no longer goes missing.
- The tooltip of a chat link has a close button in our style and drops the last item's border color.
- Holding or releasing a modifier key over a unit no longer leaves its tooltip behind.
- Tooltips for settings in a side panel open beside that panel.
- Looking at players no longer takes over the game's inspect window while it waits for an answer.

### Chat

- The Trade tab finds the public channels in every language.
- Timestamps and class colors you chose in the game's own settings are kept.
- Whisper windows get the chat font, the sent message history and their system lines.
- Keyword highlights leave raid icons and the names in emotes alone, and the mention badge shows on every tab.

### Automation

- Auto summon accepts only while the popup is open and you can be summoned. Auto resurrect waits while your group fights a boss.
- Group invites that ask for a role stay open for you to pick it. Block Stranger Invites closes them too.
- Declining duels covers duels to the death.
- The best quest reward is only taken when one choice is a clear upgrade. Trinkets and gear you are too low to wear yet are left to you.
- Skip Cinematics no longer throws you out of a vehicle.
- Automatic combat logging tries again when the game refuses, and stops a log it started if you turn the option off.
- Fast Loot counts the room in your stacks and special bags, and leaves behind only what does not fit.

### Other

- The gold ledger counts automatic repairs, and your own share when the guild bank does not cover a bill.
- The GCD bar skips Auto Shot and shows the right icon for spells cast back to back.
- The death log no longer stores the last death twice.
- Loot rolls keep two copies of the same drop apart, and the loot window plays the game's sounds.
- Neck and held off hand items count as missing an enchant, since Forever has enchants for them.
- Reminders know the Incubus.
- Player notes, whisper invites and map searches treat capitals in accented and Cyrillic letters as the same letter. Your notes are kept.
- The quest tracker arrows turn when the game opens the tracker itself.
- Addons that put buttons on the minimap are told whether it is square or round.
- Calendar reminders show in the chat again.
- Importing a damaged profile no longer stops the unit frames or bags from loading.

# KkthnxUI 1.1.20

## New

### Options window

- The pages are sorted again. Alerts and Reminders, Questing and Cursor Trail have pages of their own, and the Misc page is gone. Your settings are kept.
  - Auto Quest and the quest announcements are together on Questing.
  - Mail, movable windows, the AFK screen and the death log are under Quality of Life.
  - Blocking strangers, player notes and trade partner info are under Group and Social.
  - Buff Cleanup is on the Buffs and Debuffs page, and Status Bar Texture is on General, since it changes every bar.
- Undo, next to Reset Page, takes back your changes one at a time. A page reset goes back in one press. Pages without settings, such as About and Profiles, show neither button.
- `/kk` and a few words opens the options on a page or a search, such as `/kk nameplates` or `/kk castbar height`.
- Search results show what each setting is at now.
- The page list says Off beside a page whose main switch is off.
- The window opens on the page you left. After its Reload UI button, it opens again by itself.
- More settings explain themselves when you point at them, and unit frame settings grey out while the unit frames are off.

### World map

- Campfires join the travel pins, with art of their own. Each starting zone has one, where you can sit for Boosted Rest and pick up the camping quests at level 4. You see those of your faction and the one on Zephras Isle.

### Character window

- The durability tab is back, rebuilt for Forever. It hangs under the character window in the game's own tab style and shows the durability of your most worn piece. Point at it for a list of what is damaged or broken, worst first, with the repair cost. The slots of those pieces light up while you look.
- Durability Tab under Skins turns it off.

### Spellbook

- Spellbook icons have the KkthnxUI border, with hover and press effects to match. A spell that is not on your action bars pulses gold, and one you can train pulses green.
- Spells that open a flyout use the same arrow as the action bars, and the buttons in the flyout match them too.
- Skin Spellbook Icons under Skins turns this off.

### No more reloads

- 76 settings now change as you move them, with no reload. They cover nameplate sizes, colors, castbars and highlights, the minimap and its texts, buff rows and sorting, the GCD bar, the micro menu and bag bar, the loot window and roll bars, and the chat's size, font and fading.
- Changes to protected frames made in combat apply when the fight ends.

## Changed

- The Restock button has its own art and sits at the top of the merchant window. It hides on the Buyback tab.
- New gold sparks on the cast bars, swing timers, experience bar, loot rolls, totems and power bar. There are three sizes, and each bar gets the one that fits its height.
- The target arrows on nameplates have smoother edges and a thinner shadow, and four new styles: Spearheads, Winged, Daggers and Framed. Target Arrow Color, on the Nameplates page, makes them gold, white, your class color or the target's reaction color. It replaces Class Colored Target Arrows, and your choice is kept.
- Scroll bars match the sliders in the options window.
- The friends list on the social button shows the faction of each friend in WoW Forever.
- The K on the About page wears a santa hat in December.
- The arrows, locks, grips and other small icons have soft shading, like the panels of the options window.
- Nameplates read quest progress once after a burst of quest updates, instead of on every one.
- The low durability warning, the AFK screen and the character button now work out durability the same way.
- Files nothing used are gone, so the addon is about 0.8 MB smaller. The old button art and its `/kk buttons` preview went with them.
- Aura Watch on group frames skips buffs and debuffs it does not watch, which saves a lot of work in a raid.
- The known item tint paints a page of auctions or merchant goods once its items have loaded, instead of once per item.

## Fixed

- Nameplates no longer list Winter's Chill, Improved Scorch, Improved Shadow Bolt and Shadow Weaving as shared debuffs. On Forever they only help the player who cast them.
- Rogue reminders know Occult Poison I and II.
- Reminders no longer look for the Blessings of Light, Salvation and Sanctuary or Sanctity Aura, which paladins do not have in Forever. Fire Nova Totem and Tranquil Air Totem are gone from the game, so the totem badges leave them out too.
- Heavy Thorium Veins in Mount Hyjal show the Mining skill they need.
- The AFK screen gives Blizzard's level ranges for six of the new dungeons, and 36 to 44 for the Riverglades.
- The health bar of a unit tooltip no longer keeps the last unit's color when the game hides the new one's details.
- Reset Page leaves the scale alone while Auto UI Scale picks it.
- The GCD bar shows for spells with a cast time. It only opened when a spell went off, and by then the cooldown was over.
- Master looters can hand out items again. Once a group uses master loot, the game's own loot window opens until you leave that group, since its assign menu does not work from ours.
- Collect Gold leaves mail from a Game Master alone, like the game's own Open All.
- The marker on the best selling quest reward counts the whole stack.
- Every bar in a tooltip is skinned, not only the first.
- The Regen Tick Spark no longer sweeps when there is no tick. Forever refills mana and energy smoothly, so the spark stays hidden there.
- The Five Second Rule spark ignores free casts, such as the one Clearcasting gives you, and hides at full mana.
- Druids in cat and bear form see the Five Second Rule countdown on the small mana strip.
- Warriors and rogues no longer get the Five Second Rule countdown, which is about mana.
- Selling junk takes an item that was locked at its turn once it is free, counts no item twice after a second click, and names epic items in its chat line. Stack merging waits until the sale is over.
- Restock keeps going when you already own a unique item on the list, and buys an item it had to skip the next time you press it.
- Reset Page resets the page you clicked it on, even if you switch pages before you confirm.
- Searching the options ignores capitals in accented and Cyrillic letters too.
- Sliders, dropdowns and text boxes in the options show their tooltip wherever you point at them, and so do greyed settings.
- A hidden whisper from a gold seller, or one with a blocked word, no longer makes a sound or a new message mark.
- Nameplates turn from orange to red as soon as a neutral mob fights you.
- Quest rewards that auto quest left for you are looked at again after you change its settings.
- The ammo count on the character window fits its slot. From three digits on, the first one was cut off.
- Only the group leader can press Disband in the group tools. An assistant could before, and nothing happened.
- The pull countdown says so when the game is holding back chat, instead of counting where nobody sees it.
- The weapon enchant icons include the ranged slot.
- Buttons in the bags, the installer and the bag manager fit their text in every language.

# KkthnxUI 1.1.19

## New

### Chat

- `/tt` and a message whispers your target. `/tt` on its own opens the chat box on a whisper to them.
- Web addresses without `www.` or `https://` are links now, such as `wowhead.com` and `discord.gg/abc`.
- Watch Your Name (on by default) decides whether your own name counts as a keyword. Turn it off if your name is a common word.
- Hold Ctrl and turn the mouse wheel over the chat to move a page at a time.
- Guild chat from a linked Discord channel gets the short channel tag, links, emojis and keywords.

### Button panels

- Guild button: the number of guild members online sits on the button. Hover it for the message of the day and a list with class, level, zone and rank. Your own zone is green and comes first. Click a heading to sort, a name to whisper, or right-click to invite. Point at a row to read its note.
- Social button (by the chat window): hover it for the friends who are online, split into WoW Forever, other games and the Battle.net app, with their character, level and zone.
- Character button: hover it for item level, durability, bag space and experience, what you earned and spent this session and where, a chart of the last seven days, and the gold of your characters.
- Each has its own switch under Micro Menu.

### Looks

- Snow falls in the options window in December, along with the lights and the snowman. It stays behind the text, swirls away from your mouse and piles up on the panels while you browse. Click the snowman. Falling Snow on the General page turns it off.
- New gold, silver and copper coins.
- Coin Icons (General page) now reaches every price in a tooltip, the auction house, crafting orders, and the boxes you type gold into for mail, trade and popups. Those still showed the game's coins.
- The loss of control alert in the middle of the screen (stunned, silenced, feared) has the KkthnxUI look. Test Loss of Control under Skins shows it for a few seconds.
- Masque support for the action, pet and stance bars. With the Masque addon installed, each gets its own entry in its options, so you can skin them separately. They are skinned from the start; switch one off there to keep the KkthnxUI look.
- New Border Style: ShestakUI, a thin muted line between two black ones with square corners, after the look of that UI.
- Target Arrows: a pair of arrows points at the health bar of your target. Pick Chevrons, Barbed, Arrowheads or Off, set their size, and color them gold or in your class color.
- Class Icon Crayon is a new Portrait Style. Players show their class, NPCs keep their face.
- The character and inspect windows have a new painted background for each of the nine classes. They are cropped to fit, so a wider or taller window no longer stretches them.
- Buff and debuff timers by the minimap sit on the bottom border and grow with the icon. Stack counts moved to the top right corner.
- Class Colored Timer Letters (on by default) colors the m, h and d after each of those timers.

### Reminders

Both are part of the reminder row, which is off until you turn on Enable Reminders.

- Gathering Tracking: with Herbalism or Mining, an icon while nothing is tracked on the minimap. Click it to cast Find Herbs or Find Minerals. It stays away in cities, inns and instances.
- Low Ammo: for hunters, an icon with the count while you have less than one stack of your equipped ammo.

## Changed

- The active aspect on the aspect bar is marked in your class color, so it no longer looks like an active pet ability on the bar below it.
- Spell flyouts list only the highest rank you know, and leave out Call Pet slots with no pet in them.

## Fixed

- Combat Text: the Low Health warning works. The game hides your health from addons, so it never showed. It now stays up for as long as you are below the percentage.
- Combat Text: hits that are fully absorbed, blocked or resisted show the word instead of a zero. Partly absorbed ones show both.
- Combat Text: hits close together sit side by side, and a hit no longer runs through the crit above it.
- Combat Text: Cooldown Ready no longer announces a cooldown that ended while it was off, or one spell twice when two ranks are listed.
- Combat Text: the game's own floating text gets its settings back when you log out, so other accounts on the computer keep theirs.
- Party and raid frames switch correctly when a group forms or becomes a raid during combat.
- Action buttons follow changes to your pet and its abilities.
- The pet bar shows the corners on abilities that can autocast again.
- Class Colored Names covers numbered channels such as General and Trade, emotes and communities. Turning it off takes the colors away again.
- The raid Power Bar settings Mana Only and Healers Only work again. Since 1.1.18 they showed every bar.
- Turning off Hide Friendly Plates in Combat during a fight no longer leaves friendly NPC plates hidden. NPC plates you switched off in the game's options stay off after a fight.
- The buff row lines up with your weapon enchants when one drops and comes back during combat.
- Flight times are right when you land while the UI is hidden, on the AFK screen or with Alt-Z. A route saved too long corrects itself the next time you fly it.
- Take All on a mail asks for its gold once, and Collect Gold stops when you cancel the question about gold from a stranger.
- The warlock demon reminder offers the Imp when you have no Soul Shard for the others.
- The loot window checks for a target without reading its name, which the game can hide in dungeons.
- Map pins for both Ahn'Qiraj raids, Hyjal Summit and The Barrow Deeps show their level.
- The Health Bar Value tooltip says what the option shows: current and maximum health.
