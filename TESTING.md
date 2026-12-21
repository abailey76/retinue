# Testing Retinue

Thanks for trying Retinue. It loads and records characters in the game, but most features have
only been tested in a simulated client, so expect rough edges. Your reports are what make it better.

## Install

1. Close World of Warcraft.
2. Download `Retinue-….zip` from [Releases](https://github.com/abailey76/retinue/releases) and
   unzip it.
3. Move the `Retinue` folder into `_retail_/Interface/AddOns` inside your World of Warcraft folder.
   You should end up with
   `Interface/AddOns/Retinue/Retinue.toc`.
4. Start the game and check that Retinue is ticked under **AddOns** on the character screen.

Retinue is for Retail only. It's safe to run alongside Altoholic, Pawn and RareScanner. They don't share any data.

To see errors from any addon, type `/ret errors`. If Retinue won't open, type `/console scriptErrors 1` instead.

## New in 0.5.1

**Transmog page removed.** Check that the Transmog page is gone, and that item tooltips still say whether you've collected an appearance.

**One class.** On **Talents**, open the menu beside the search box and choose a class. Are only those characters
listed? Go to another page. Is everyone still there, with no classes in its menu? Come back. Is the class still chosen?

**Gear in two columns.** Open **Gear**, then a character. Are the slots where they are on the character sheet?
Do long item names fit? Point at each side of a row. Does each show its own item? Shift-click one. Does it link?

**Warband bank by kind.** Open **Items**, then the warband bank. Is everything under a kind such as Tradeskill,
with the sort beside it? Is an item kept in two tabs one row with the total?

**One map.** Open **Gathering** and click a zone.

1. Does the map open on that zone, with places in the zones around it too?
2. Scroll over the map. Does it zoom around the pointer, and does the zone turn sharp when you're close?
   Does the sharp picture line up with the blurry one around it?
3. Drag the map. Does it move, and stop at the edges? Do **+** and **-** work?
4. Click a place. Does the arrow point to it?
5. Open a zone on another continent, and a delve if you have one. Do they open on the right map?

**Gathering by zone.** Log in, then open **Gathering**.

1. Is Atal'Aman listed only once, or not at all, with its places counted under Zul'Aman?
2. Open Zul'Aman. Are the Atal'Aman places in the right spots? Open the world map on Atal'Aman. Do they show there too?
3. Under **Fish caught**, is what you caught in Atal'Aman now under Zul'Aman?
4. Gather something in Atal'Aman. Does it go under Zul'Aman?

## New in 0.5.0

**Fishing.** Choose a key under **Options**, **Fishing key**. Turn off Better Fishing and any other fishing addon.

1. Press the key. Do you cast? Press it when the bobber splashes. Do you reel in and get the fish?
2. Try a few casts in a row, at different angles. Does it ever miss the bobber?
3. Is the splash louder and the music off? Wait 10 seconds after the last cast. Is your sound back as it was?
4. Get attacked while fishing. Does the key stop, with no "blocked" message?
5. Open **Gathering** and choose **Fish caught**. Is the count right? Is there a blue-edged icon on the map?
6. Use the key near a player, pet or mailbox. Does it reel in, or pick them instead?

**Faster auto loot.** Turn on Auto Loot in the game's settings, and turn off Speedy AutoLoot and any other addon that loots.

1. Loot some enemies. Is it quick, with no loot window?
2. Loot a large pile, such as after pulling a whole room. Is everything taken, with no disconnect?
3. Fill your bags and loot something. Does the window come back?
4. Hold the key that skips Auto Loot. Does the window work as usual?
5. Gather a herb. Does it still show on the Gathering page?

**The rest**

1. **Reputations.** Open a few Midnight factions. Are the notes right? Do **World quests now** match the game's map?
   Click one: does the arrow point there? Is there a pause when you open the first one?
2. Turn in a quest that gives reputation. Does it show under **Raised so far by**?
3. **Professions, Missing recipes.** Does every recipe say something? Open each profession's window, and check the rest fill in.
4. **Professions, Skills.** Open a character's profession. Are the expansions they haven't learned right?

## New in 0.3.0

**Recipe categories.** Open a profession's window once, then open an expansion on the **Professions** page. Do the
categories match the game's, in the same order?

**Recipes.** Open each profession's window once, then choose a list at the top of the **Professions** page.

1. **Missing recipes.** Do the sources match what the game says for a few of them?
2. **Can make now.** Pick one your character can make with what's in their own bags. Does the count match the game's?
3. **Worth making.** Do the first crafts match the game's markers? Make one, with the window open. Does it go?
4. **Knowledge to spend.** Is the number right? Spend a point. Does it drop?
5. **Shopping list.** Add two recipes that share a material. Is it added up? Make one. Does it come off the list?
6. **Open in the profession window.** Does it open the right recipe? Are there any errors in `/ret errors` after?
7. Does the profession window still open without a noticeable pause?

**Talent trees.** Open **Talents** and click your character.

1. Does the tree match the game's talent window: the layout, which talents are lit, ranks and choices?
2. Point at a few talents, taken and not. Are the name and description right?
3. Click the import code, copy it and import it in the talent window. Is it the same build?
4. Change a talent or switch spec. Does the page follow?
5. Log in to a character of another class, then open the first one's tree. Do its icons and descriptions still show?

**Items**

1. Open **Items**. Is there a heading for each character, with yours first and the banks last?
2. Open one, then its bags and bank. Do the items and counts match?
3. Search for something several characters have. Does each of them open to show it?

**Gathering**

1. Pick a herb and mine some ore. Is each listed under **Gathering**, with the right name?
2. Open the world map. Is there an icon where you gathered? Zoom in and out: does it stay in place?
3. Click the zone on the **Gathering** page. Does its map look right, with each icon in the same spot as on the
   world map? Click an icon: does the arrow point there?
4. Can you still click, zoom and drag the map normally, and click quests under an icon?
5. Gather the same node again later. Does the count go up, instead of a second icon appearing?
6. Open a treasure chest and skin something. Neither should be added.
7. Open the map during combat. Are there any errors in `/ret errors`?

**Reputation gained**

1. Log in once, then earn some reputation. Open **Reputations** and choose **Gained** at the top.
2. Does Today match what chat said you gained?
3. After the next daily reset, has it moved to Yesterday?

## New in 0.2.3

**Error log.** Turn off BugSack and BugGrabber first, then:

1. Type `/run error("Retinue test")`. Within a few seconds, does chat mention an error, and does the minimap
   button get a red dot?
2. Type `/ret errors`. Is it listed? Click it. Can you copy the text?
3. Type `/reload`. Is it now under **Earlier sessions**?
4. Click **Clear the log**. Is the page empty?

**Recipes.** Open a profession's window on a character, then the **Professions** page in Retinue. Open the
profession, the character and an expansion.

1. Are the recipes under the right expansion, and does the number match?
2. Open a few recipes. Do the materials and amounts match the game's own window?
3. Does "owned" include your bank, Warband bank and other characters?
4. Does the profession window still open without a noticeable pause?

## New in 0.2.2

**Appearances.** Point at gear you have and haven't collected, in your bags, at a merchant and in the auction
house. Does the line match your Appearances collection? Try an item your class can't wear, and the same item at
two difficulties. The tooltip should never say it twice.

## New in 0.2.1

1. **Player tooltips.** Disable all four TipTac addons, then point at players in a city. Are the name, class, border and
   health bar in their class color? Does the item level appear after a moment, and match inspecting them?
2. **Target.** Watch someone change target. Does the line keep up?
3. **Creatures.** Point at friendly and hostile ones, then an enemy while fighting it.
4. **Dungeons.** This matters most: the game hides names in some fights. Point at enemies and group members
   during a boss. You should see the normal tooltip with health, and no errors in `/ret report`.
5. **Moving between tooltips.** After a player, point at an item. Is its border back to normal?
6. **Currencies.** Does the page match the transferable ones in the game's own currency window?

## New in 0.2

These six are new. Selling junk, repairing and waypoints have worked in the game for one player; known
items, the mail menu and tooltip position still need checking. Turn off any other addon that does the
same job first (see [Using fewer addons](README.md#using-fewer-addons)), then open **Options** with
`/ret options`.

1. **Sell junk.** Turn it on and visit a merchant with a few grey items. Are only the grey ones sold? You
   can get recent sales back from the Buyback tab.
2. **Repair.** Set it to **Own gold** and visit a merchant who repairs. Does the amount in chat match? If
   your guild pays for repairs, try **Guild first** as well. Then hold Shift while opening the merchant:
   nothing should be sold or repaired.
3. **Known items.** Visit a merchant who sells recipes, mounts or toys. Are the ones you have green, and
   only those? Check another page of the list, then search the auction house and scroll.
4. **Mail.** Click the arrow in the To box. Is every character you've logged in to listed? Pick one on
   your realm and one on another realm. Does the game accept both names?
5. **Tooltip position.** Try **Mouse, world** and **Mouse, all**. Point at people, creatures, items and
   spells, in and out of combat. This one matters most: patch 12.0 limits what addons may do with
   tooltips in combat. If you see errors, set it back to **Game's choice** and report them.
6. **Waypoints.** Open the map, pick a spot north of you and type its coordinates with `/way`.
   - Does the arrow point north, and stay on target as you turn and walk? Is the distance about right?
   - Does the map pin appear on the same spot?
   - Does it clear when you arrive?
   - Place a pin on the map by hand. Does the arrow switch to it?
   - Try a zone name, `/way paste` with a few lines, dragging the arrow, and its right-click menu.
   - Go into a dungeon and back out, then `/reload`. Is the waypoint still there?

## What to try

These cover the rest of Retinue. Even one item is useful. The first five matter most, because only the real
game can confirm them.

1. **It opens.** Type `/ret`. Does the window appear, and does each page on the left open?
2. **Your character.** On Characters, are the level, item level, gold, rested XP and played time right?
3. **Banks.** Visit your bank and Warband bank, close them, then search Items for something you keep in
   each. Is it all still there after `/reload`?
4. **Tooltips.** Point at an item several characters have. Are the counts right? Try it in combat too.
5. **The error report.** Type `/ret report`. Every line should say "ok" or "not run since
   login". Bank, mail and auction lines only run once you visit those places.
6. **Mail.** Open a mailbox with something in it, then look at Timers. Send an item to another of your
   characters. Does it show up for them straight away?
7. **Professions.** Open each profession window once, then look at Known recipes and Missing recipes.
8. **Lists.** Click a few lines and headings. Do they open and close, and does the list stay where it was?
9. **Talents.** Is the build in use right for each character? See **Talent trees** above.
10. **Auctions.** Open your own auctions at the auction house, then look at Timers.
11. **Weekly.** Do the Great Vault, keystone and lockouts match the game?
12. **Guild bank.** Open it once. Do all the tabs you can see turn up in Items?
13. **Two accounts.** Export on one account and import on the other.

## Reporting a problem

Open the repository's **Issues** tab, click **New issue** and choose **Bug report**. Type
`/ret report` in the game and paste the text into the form.

To start over, close the game and delete `WTF/Account/<your account>/SavedVariables/Retinue.lua`.
