# Changelog

## 0.5.3 (test build)

- **Horde and Alliance.** On the Characters page, each realm is split into Horde and Alliance, with the side you're
  playing first. Characters sit a step further in than the headings, so they stand out.

## 0.5.2 (test build)

- **Characters by realm.** The Characters page has a heading for each realm, with the one you're on first and open.
  Click another, such as Eitrigg or Shu'halo, to see its characters.
- **Shorter character details.** On the Characters page, what each character opens to is two to a line.
- **Warband bank first.** On the Items page, the warband bank is at the top. Guild banks stay at the bottom.
- **Items two to a line.** Listed by character, the Items page shows two items to a line, left to right in name
  order, each with its count and type. Point at either for its tooltip. Listed by item, each still has its own line.
- **Gathering is gone.** Use GatherMate2 for herbs, ore and other nodes: it shows places other players have
  found, and puts them on the minimap. The Gathering page, its map, Retinue's icons on the world map and the
  fishing log are removed, and what they recorded is cleared when you log in. The fishing key and louder splash
  stay, under Options.

## 0.5.1 (test build)

- **The Transmog page is gone.** Item tooltips still say whether you've collected an appearance.
- **One class on the Talents page.** The filter at the top of the Talents page can now show one class, such as your
  paladins, to compare them. Other pages and tooltips aren't affected.
- **Gear in two columns.** On the Gear page, each character opens to their gear laid out as on the character sheet,
  two pieces to a row. Empty slots say so. Point at either piece for its tooltip.
- **The warband bank is sorted by kind of item** on the Items page, such as Consumable or Tradeskill, with the sort of
  each, such as Potion or Herb, beside it. An item in several tabs is one row.
- **One map for all your places.** Clicking a zone on the Gathering page opens a map of the whole continent with
  every place on it, zoomed in on that zone. Scroll to zoom, drag to move, or use + and -. Zoomed in, the zone in
  the middle is drawn from its own sharper map.
- **One row per zone on the Gathering page.** Places in a smaller area with its own map, such as Atal'Aman in
  Zul'Aman, were listed apart from their zone. They're now kept under the zone, and the ones already recorded are
  moved there when you log in. They still show when the world map is zoomed in on the area. A delve or other map
  that still shares a name with a zone is marked as such.

## 0.5.0 (test build)

- **One fishing key.** Press it to cast, and again when it bites. Choose it under Options, Fishing key. It never fishes
  for you: every cast and every catch is your key press.
- **Louder splash.** Sound effects go up and music goes off while you fish. Your settings come back 8 seconds after the
  last cast, when combat starts, or when you log out.
- **Fishing log.** What each character has caught, by zone, under Gathering. Choose **Fish caught** at the top. Places you've
  fished show on the maps in blue.
- **Faster auto loot.** Takes everything at once and keeps the loot window out of sight. It needs the game's Auto Loot,
  and the window comes back if something can't be taken. It steps aside for Speedy AutoLoot.
- **Transmog page.** The looks this character could collect and hasn't: by raid, dungeon and boss with the difficulty, as
  sets with the nearest to complete first, or by other source. Cmd-click or Ctrl-click an item to try it on, or click
  to point the arrow at an entrance. It follows the class and filters set in the game's Appearances window.
- **How to raise each reputation.** Open a faction on the Reputations page for notes on how to raise it, world quests
  up now that count (click one for directions), and what has raised it for you so far. The notes were
  checked for patch 12.1.7.
- **Every missing recipe says where to get it.** If the game doesn't say, Retinue tells you so and shows where the recipe is listed.
  If it hasn't looked yet, it says which window to open. Missing recipes are now grouped by expansion.
- **Expansions a character hasn't learned** show under each profession, with where to find a trainer.
- **Look it up on Wowhead** under each recipe and faction gives you a link to copy.

## 0.3.0 (test build)

- **Reputation gained**: today, yesterday and over 7 days, for each character. Choose **Gained** at the top of the
  Reputations page. Days change at the daily reset, and account-wide reputations count once.
- **Gathering**: remembers where you pick herbs and mine ore, and shows those places on the world map. On the
  Gathering page, click a zone to see its map with your places on it, and click one to point the arrow at it.
- **Items are listed under each character**, split into bags, bank, mail and auctions. The current character
  is first and shared banks are last. Worn gear is now only on the Gear page. Choose **By item** at
  the top of the page for totals across everyone.
- **Recipes are split by category** inside each expansion, such as Bags or Garments, in the game's own order. The
  list of known recipes is split by expansion. Open each profession's window once to fill in the categories.
- **More for recipes**, on the Professions page. Open each profession's window once to fill these in.
  - **Missing recipes** says where to get each one, in the game's own words.
  - **Can make now** lists every recipe you own the materials for, how many times, and who can make it.
  - **Worth making** lists first crafts not done yet, and recipes that can still raise someone's skill.
  - **Shopping list** adds up the materials for the recipes you choose and shows what's still to get. Item tooltips
    show it too, and crafting something takes it off.
  - Profession knowledge waiting to be spent shows beside each character and in the login summary.
  - Click **Open in the profession window** under a recipe your character knows to go straight to it.
- **Talent trees.** Click a character on the Talents page to see their class, hero and spec trees, with ranks and
  choices. Point at a talent to read it. The import code is below the tree, ready to copy. Log in to each character
  once to record theirs.
- Fixed an error after every boss, which could leave raid lockouts out of date until you next logged in.

## 0.2.3 (test build)

- **Error log**: a page of errors from any addon, kept between sessions, with the full text to copy. Retinue
  says in chat when an addon has its first error, and marks the minimap button. It can replace BugSack and
  BugGrabber.
- **Recipes on the Professions page**: open a character, then an expansion, to see its recipes. Open a recipe for
  its materials, how many you own, and how many times you could make it. Open each profession's window once to
  fill these in.
- Quests are no longer tracked. The Quests page is gone, and quests already recorded are removed the next time
  you log in.
- `/ret report` includes Retinue's own errors that nothing else caught.
- Rare alerts are no longer planned. Use RareScanner for that.

## 0.2.2 (test build)

- **Appearances** in item tooltips: collected, collected from another item, or not collected. Where the game
  already says so, Retinue doesn't repeat it. Switch it off under Options.

## 0.2.1 (test build)

- **Player and creature tooltips**: class colors, guild and rank, item level, Mythic+ rating, mount, target,
  who's targeting them, speed and health in numbers. Switch them off under Options. They step aside if TipTac
  is on.
- **Currencies** now covers only the ones you can transfer between your characters. Others, and those your
  whole account already shares, are no longer recorded, and existing records of them are removed the next
  time you log in.

## 0.2.0 (test build)

The first step towards replacing several small addons with one. Selling junk, repairing and waypoints have
been tried in the game; the other new features have mostly been tested in a simulated client.

- **Sell junk** when you open a merchant. Off until you turn it on.
- **Repair** at merchants, with your own gold or the guild bank's first. Off until you turn it on.
- Hold Shift while opening a merchant to skip both.
- **Known items** are tinted green at merchants and in auction house search results: recipes, mounts,
  pets and toys.
- **A menu of your characters** beside the To box when you send mail.
- **Tooltip position**: at the mouse, for things in the world or for everything.
- **Waypoints**: `/way`, pasted lists, and an arrow with the distance. The current one is also the game's
  own map pin, and the arrow follows pins you place on the map.
- Options are grouped under headings, and each new feature has its own switch.
- `/ret report` includes any errors from the new features.
- The README now covers which addons Retinue can replace, what's planned, and what isn't. Gear upgrade
  advice isn't planned; use Pawn for that.

## 0.1.0 (test build)

First version. It loads and records characters in the game on patch 12.1.7; most features have only
been tested in a simulated client so far.

- Eleven views: Characters, Items, Gear, Talents, Professions, Currencies, Reputations, Weekly,
  Timers, Quests and Options, all searchable and sortable.
- Lines and headings open to show more, so each page starts short.
- Tooltips show who has an item and where, who knows a recipe, and who can craft an item.
- The talent build each character is using, with an import code to copy.
- Warband bank, guild bank, mail (including mail you send to your own characters) and auctions.
- Login summary of expiring mail, waiting Great Vaults and finished crafting cooldowns.
- Groups, hidden characters and a realm filter.
- Export and import between accounts by copy and paste.
- Retail only.
