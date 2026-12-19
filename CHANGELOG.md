# Changelog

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
