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
