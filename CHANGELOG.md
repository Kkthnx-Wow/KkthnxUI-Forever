# KkthnxUI 1.1.20

## New

### Options window

- The pages are sorted again. Alerts and Reminders, Questing and Cursor Trail have pages of their own, and the Misc page is gone. Your settings are kept.
  - Auto Quest and the quest announcements are together on Questing.
  - Mail, movable windows, the AFK screen and the death log are under Quality of Life.
  - Blocking strangers, player notes and trade partner info are under Group and Social.
  - Buff Cleanup is on the Buffs and Debuffs page, and Status Bar Texture is on General, since it changes every bar.
- Undo, next to Reset Page, takes back your changes one at a time. A page reset goes back in one press.
- `/kk` and a few words opens the options on a page or a search, such as `/kk nameplates` or `/kk castbar height`.
- Search results show what each setting is at now.
- The page list says Off beside a page whose main switch is off.
- The window opens on the page you left. After its Reload UI button, it opens again by itself.
- More settings explain themselves when you point at them, and unit frame settings grey out while the unit frames are off.

### World map

- Campfires join the travel pins, with art of their own. Each starting zone has one, where you can sit for Boosted Rest and pick up the camping quests at level 4. You see those of your faction and the one on Zephras Isle.

### No more reloads

- 76 settings now change as you move them, with no reload. They cover nameplate sizes, colors, castbars and highlights, the minimap and its texts, buff rows and sorting, the GCD bar, the micro menu and bag bar, the loot window and roll bars, and the chat's size, font and fading.
- Changes to protected frames made in combat apply when the fight ends.

## Changed

- Nameplates read quest progress once after a burst of quest updates, instead of on every one.
- The low durability warning, the AFK screen and the character button now work out durability the same way.
- Files nothing used are gone, so the addon takes over a megabyte less space. The old button art and its `/kk buttons` preview went with them.
- Aura Watch on group frames skips buffs and debuffs it does not watch, which saves a lot of work in a raid.
- The known item tint paints a page of auctions or merchant goods once its items have loaded, instead of once per item.

## Fixed

- Nameplates no longer list Winter's Chill, Improved Scorch, Improved Shadow Bolt and Shadow Weaving as shared debuffs. On Forever they only help the player who cast them.
- Rogue reminders know Occult Poison I and II.
- Reminders no longer look for the Blessings of Light, Salvation and Sanctuary or Sanctity Aura, which Forever removed. Fire Nova Totem and Tranquil Air Totem are gone from the totem badges for the same reason.
- Heavy Thorium Veins in Mount Hyjal show the Mining skill they need.
- The AFK screen gives Blizzard's level ranges for the new dungeons, and 36 to 44 for the Riverglades.
- The GCD bar shows for spells with a cast time. It only opened when a spell went off, and by then the cooldown was over.
- Master looters can hand out items again. Once a group uses master loot, the game's own loot window opens until you leave that group, since its assign menu does not work from ours.
- Collect Gold leaves mail from a Game Master alone, like the game's own Open All.
- The marker on the best selling quest reward counts the whole stack.
- Every bar in a tooltip is skinned, not only the first.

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
