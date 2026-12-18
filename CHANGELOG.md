# KkthnxUI 1.1.18

## New

### Scrolling combat text

Off until you turn it on under Combat Text. While it is on, the game's own floating combat text is off, and turning ours off puts your old setting back.

- Damage and heals you take rise left of centre, your hits and heals on your target rise on the right, and alerts sit above. Move UI moves all three areas.
- Spell icons beside your hits, colours by spell school, and optional gold crits. A crit is drawn larger, stays up longer and lands with a short punch.
- Short Numbers shows 12.3K in place of 12,345.
- Misses and Dodges shows a word when an attack misses or is dodged, parried, blocked, resisted, absorbed, evaded, deflected or reflected, and when it meets an immunity.
- Your hits are hidden in a group unless Show in Groups is on, because the game does not say whose hit it was.
- Alerts for +Combat and -Combat, Low Health and Cooldown Ready on spells you pick. +Combat and -Combat show only when the Quality of Life Combat Alert is off, and -Combat is skipped when you die. Low Health warns once and again after you recover.
- Each area can arc, rise straight or stack in place. Test Combat Text shows sample lines in every area.

### Chat

- Short System Lines (the old loot option, renamed, off by default) also shortens reputation, skill-ups, quests accepted and completed, AFK and DND, friends coming online and going offline, and new zones discovered.
- Group Learned Spells (on by default): when a trainer teaches you several spells at once, you get one "Learned:" line listing them all.
- Copy Chat and `/find` turn coin icons back into "5 Gold" text, so copied lines keep their amounts and `/find gold` still finds money lines.

### Coin icons

- Coin Icons (on by default, General page) puts new gold, silver and copper icons on money across the UI: chat, the bag window and its gold tooltip, the Sell Junk button and junk shelf, the bank tab cost, item sell prices in tooltips, the merchant, mail and trainer windows, the AFK screen, the Delete Cheapest Junk prompt and KkthnxUI's own messages.
- Coin images in chat lines from the game and other addons are swapped for the new icons too.

### Looks

- Four new bar textures: KkthnxUI Blizzard, KkthnxUI Metallic, KkthnxUI Minimal and Neal.
- The Test border style is now called Rounded, with redrawn, thinner art. A profile that used Test moves to Rounded by itself.
- Skin Profession Bars (on by default, Skins page): the skill bars in the professions window use your bar texture, with a colour for each profession.
- New icons in the options window for the dropdown arrows, slider handles, padlocks, reload and changed-from-default marks, the list gear buttons, the resize corner and the Move UI arrows. Each has a soft dark outline so it stays readable on any background.
- Class Icons for Players Only (on by default): with a class icon portrait style, players show their class icon and NPCs show their portrait.
- The class icons are repainted, and the style is now called Class Icon v2.

### Languages

- Korean, Simplified Chinese and Traditional Chinese translations.
- Missing strings are filled in across all six languages, among them the profile messages, aura and mover labels, and the loot roll test messages.

## Changed

- The "KkthnxUI" bar texture is now called KkthnxUI Blizzard. A profile that used it switches to the new name by itself.
- KkthnxUI Forever, the default bar, is redrawn at a higher resolution so it stays sharp on wide bars.
- These options now take effect without a reload: Show IDs, Enable Cooldown Text (a change made in combat waits for the fight to end), the Low Durability Warn Below slider, and the aspect bar's mana tint.
- Use Forever Gold and Border Color now ask for a reload, since a few buttons kept the old colour until one.
- The pet, target of target and focus target frames have their portrait on the same outer side as their parent frame's, and their bars start at the parent portrait's inner edge. Saved positions are kept; only the default spot moved.
- Nameplate switches you change with the game's own keys or options (enemy plates with Ctrl-V, friendly NPC plates, show all, enemy minions) now stay as you set them through loading screens. KkthnxUI sets them only at login or a reload. Enemy Combat Only still hides enemy plates outside combat.
- The Toggle Bag Bar button folds the bag slot strip and the bank tab bar together, and a click in either window updates both.
- Selling search matches at a vendor no longer sells equipment set pieces or items you starred as favourites.
- The Focus frame's labels read "Focus Frame", with their own translation apart from the hunter's Focus resource.
- The setup wizard no longer offers the floating combat text tweak while KkthnxUI Combat Text is on.
- The Skip Gossip tooltip now says it never acts in dungeons as well as raids.
- Death log numbers use your language's thousands separator.
- World map cursor coordinates go blank when the mouse is over the map window but off the map itself.

## Fixed

- No more "secret value" errors from the aspect bar in combat. A sweep of the whole UI fixed the same kind of check in about 240 other places, among them the swing timer, `/pull` in dungeons, raid frame range, buff tooltips, aura cooldowns, the GCD bar and whisper invites.
- Selling junk is safer. Starting a sharpening stone, poison or enchant mid-sale stops the sale instead of feeding the next item to the spell. The same guard covers Delete Cheapest Junk, bag transfers and stacking.
- The Sell Junk amount, the junk shelf value and the bag Bind on Equip labels count items the game had not loaded yet, so the amount on the button matches what a click sells.
- Chat lines that KkthnxUI shortens no longer taint the chat window, the same kind of taint that once broke the battleground summary.
- Shortened chat lines no longer error on translations with extra placeholders, and reputation lines with a decimal bonus are shortened too.
- The chat input's character counter no longer counts the hidden colour code inside linked items.
- Your own buff tooltips show spell IDs, icon cropping and mount sources.
- Tooltip icon cropping leaves sprite-sheet icons such as raid markers and role icons alone, so they show the right picture.
- The "Blank" font is gone. Picking it made all KkthnxUI text invisible, the options window included.
- The rare alert no longer goes off after combat for a rare you already killed.
- Gem and enchant icons on the character sheet no longer show as a cut-off piece after you change a socket.
- The inspect window's class art follows a new player inspected in the same window, and the window resizes in combat.
- The smaller world map keeps cursor coordinates and Alt+click waypoints working.
- The AFK screen no longer shows levelling facts at the level cap.
- Keybind mode opens when Bar 1 is turned off, as long as another KkthnxUI bar is on.
- With the aura preview on, weapon enchant buttons keep their stand-ins.
- Aura watch indicators stop reading a unit's auras when the game won't let them, instead of trying all 40 on every change.
- Group Tools no longer keeps an empty row for battle-res charges.
- Borders tile correctly down the left and right edges of tall frames, and very small frames no longer turn their border inside out.
- Fonts on the pet and stance buttons are fixed.
- In the options window, a spell or item list closes when the setting it needs is turned off, NEW labels inside list pages clear, and deleting the profile picked for the next reload clears its notice.

## Faster

- Font sliders no longer rebind every action bar key on each step, and the options window does less while you drag a slider.
- Setting a focus redraws only the two nameplates involved.
- Bag search runs once per frame from cached item info. Closed bags no longer lay themselves out on quest changes, and the Sell Junk value is worked out only while the bags are open.
- Party and raid range fading follows the game's range updates instead of checking five times a second.
- The raid buff reminder caches more of its work.
- Hovering a unit no longer asks the mount journal about every buff; mount lookups are kept for the session.
- The mana tick spark listens for power updates only while it is shown.
- The fishing bar ignores bag changes while no fishing pole is equipped.
- The world map works out unexplored areas once per map, and the navigation arrow idles when no marker is shown.
- Loot roll chat parsing, the minimap button drawer and the inspect window's class art do less work.

## Removed

- The `/kkroll` debugging commands `hit`, `width`, `blend` and `cut`. `/kkroll test` and `/kkroll clear` remain.
- Unused art: the old Test border files, the Blank font and an unused glow texture.
