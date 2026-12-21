# Retinue: all your World of Warcraft characters in one window

Retinue remembers what each of your characters has and is doing, so you can look it up without
logging in to them. It does the job Altoholic does, and adds a few everyday conveniences so you need
fewer addons overall. It's one small addon: seventeen Lua files, no libraries, no network use. It's for
Retail only.

**This is an early test build.** It loads and records characters in the game, but most features have only
been tested in a simulation. See [TESTING.md](TESTING.md)
for how to install it and what to check.

![Layout sketch of the Professions page](docs/professions.png)

*A layout sketch drawn from the addon's own code with invented characters, not a screenshot.*

## Features

- **Lists that open.** Every page shows one line for each thing. Click a line or a heading to see more,
  or use **Expand all**.
- **Characters.** Level, item level, spec, gold, rested XP and when you last played each one, with totals.
  Opens to time played, bag space, location and more. Rested XP is estimated for characters who are
  logged out.
- **Items.** Search everything in your bags, banks, mail, auctions, the Warband bank and guild banks. Each
  character opens to their bags, bank, mail and auctions, and each of those to its items. The Warband bank opens to
  kinds of item, such as Tradeskill or Consumable. Choose **By item**
  at the top for totals across everyone.
- **Gear.** Each character's item level and lowest piece, opening to everything they're wearing in two columns, as on
  the character sheet.
- **Talents.** The build each character is using. Click one to see its whole talent tree, with ranks, choices and
  the game's own descriptions, and an import code to use on any character of the same class.
- **Professions.** Each profession opens to the characters who have it, with skill, recipes known, concentration and
  knowledge to spend. A character opens to each expansion, then the game's own categories, then recipes. A
  recipe opens to its materials, with how many you own everywhere.
- **Recipes.** Choose a list at the top of the Professions page: **Known recipes**, **Missing recipes** and where to
  get them, what you **can make now** with everything you own, and what's **worth making** for a first craft or skill.
- **Shopping list.** Open a recipe and click **Add to shopping list**. Retinue adds up the materials, shows who has
  them and how many are still to get, and takes recipes off as you craft them.
- **Currencies.** The ones you can transfer between your characters, with totals and who has them.
- **Gathering.** What you've caught fishing, and every place you've fished, picked herbs or mined ore, on the game's world map, and on a map of each zone in Retinue.
- **Reputations.** How to raise each one, with world quests that count today. Also the best standing, who has it, and what each character gained today, yesterday and over
  7 days. Includes renown, friendships and paragon rewards.
- **Weekly.** Great Vault progress, keystone and rating. After the weekly reset, it shows who
  has a reward waiting.
- **Timers.** Mail, auctions, bids, raid lockouts, crafting cooldowns and concentration, soonest first.
- **Tooltips.** Point at an item to see who has it and where, who knows a recipe, who can craft it, and whether
  you've collected its appearance.
- **Login summary.** A line in chat if mail is about to expire, a vault is waiting, a crafting
  cooldown is ready, or a character has profession knowledge to spend.
- **Groups and filters.** Put characters in groups such as Bankers, hide ones you don't play, or show
  only this realm. The filter applies to tooltips as well. On the Talents page, it can also show one class,
  such as your paladins, to compare them. That choice stays on the Talents page.
- **More than one account.** Export your characters as text and import them on another account.

### Helpers

Each has its own switch under **Options**, and you can use any of them without the others.

| Helper | What it does | At first |
|---|---|---|
| **Sell junk** | Sells your grey items when you open a merchant | Off |
| **Repair** | Repairs your gear at a merchant, with your own gold or the guild bank's first. If the guild bank can't pay, you do | Off |
| **Tint known items** | Colors recipes, mounts, pets and toys you already have green, at merchants and in auction house search results | On |
| **Faster auto loot** | Takes everything at once with no loot window. Needs the game's Auto Loot on | On |
| **Fishing key** | One key that casts, then reels in. You still press it each time. It can't be used in combat | Not set |
| **Louder splash** | Sound effects up and music off while you fish, then back to your own settings | On |
| **Mail to my characters** | Adds a menu of your characters beside the To box. It fills in the name; you still send the mail | On |
| **Tooltip position** | Shows tooltips at the mouse, for things in the world or for everything | Game's choice |
| **Player and creature tooltips** | Class colors and extra details. See [below](#player-and-creature-tooltips) | On |
| **Waypoints** | `/way` adds a place to go, and an arrow shows the direction and distance | On |

Hold **Shift** while opening a merchant to skip selling and repairing that time.

### Player and creature tooltips

Retinue recolors the game's own tooltip and adds to it:

- **Class colors** on a player's name, class, health bar and border, and on names in the lines below.
- **For players:** guild and rank, your guild's notes, average item level, Mythic+ rating, mount and whether
  you have it, away or offline, and where group members are if they're in another zone.
- **For everyone:** health in numbers, their target, who in your group is targeting them, and speed. These
  update while you watch.
- **For enemies:** the level is colored by difficulty.

Item level has to come from the server, so it appears a moment later, and only for players close enough to
inspect. In some fights the game hides who units are. You then get the game's normal tooltip, plus health.

TipTac comes as four addons: TipTac, TipTacItemRef, TipTacOptions and TipTacTalents. Turn off all four, because
some run without the others. If TipTac is on, Retinue leaves these tooltips to it, and if TipTacTalents is on,
Retinue leaves out the item level.

### Waypoints

Type `/way 45.2 63.1` for the zone you're in, or add a zone and a title: `/way Elwynn Forest 45.2 63.1 Old
mine`. `#1234` works as a zone too, if you know the map's number.

- **The arrow** turns towards the waypoint and goes from red to green as you face it. Drag it to move it.
  Right-click it to switch waypoint, remove one, or paste a list.
- **Arriving** within 10 yards removes the waypoint, and the arrow moves on to the nearest one left.
- **The game's own map pin** follows the current waypoint. It works the other way too: place a pin on the
  map, or let another addon place one, and the arrow points to it.
- **Each character has its own list**, and it's kept between sessions.

If a zone name is shared, such as Nagrand, Retinue picks the one you're in, or the newest. Check the zone's
coordinates on the map, or use its `#` number to be sure.

### Gathering nodes

Gather a herb or mine some ore, and Retinue remembers the place. The places show as small icons on the game's
world map, with a green edge for herbs and orange for ore. To see them in Retinue, open **Gathering** and click a
zone. That opens one map of the whole continent with every place on it, zoomed in on that zone. Scroll to zoom,
drag to move, or use **+** and **-**. Zoomed in, the zone in the middle is drawn from its own sharper map. Point at an icon for details, or click it to point the arrow at it. All your characters share the
same places. Places in a smaller area with its own map, such as Atal'Aman, are kept under its zone.

It starts empty and holds only what you've gathered yourself. Choose herbs, ore, both or neither under
**Options → Gathering on the map**. To clear a zone, open it under **Gathering** and click **Forget this zone**.

### Error log

The **Errors** page lists errors from any addon, not just Retinue, and which addon caused each one. Click an
error to read and copy all of it. The last 50 are kept between sessions.

The first time an addon has an error, Retinue says so in chat and puts a red dot on its minimap button. You can
switch both off under **Options → Error notices**; errors are still logged.

Retinue reads the list the game already keeps, so it also has errors from before it loaded. If Retinue itself
is too broken to open, type `/console scriptErrors 1` to see errors in the game's own window.

## Using fewer addons

Retinue aims to replace several small addons with one. Turn the old addon off, check that you don't miss
anything, and only then delete it. Don't run two addons that do the same job: both would try to sell,
repair or move the tooltip.

**Ready to try**

| Addon | What Retinue covers | What you'd give up |
|---|---|---|
| **Altoholic** | Characters, items, professions and the rest of the list above | Quests. See also [Known limitations](#known-limitations) |
| **Leatrix Plus** | Selling junk, repairing and faster auto loot | Everything else it does |
| **Better Fishing** | One key to cast and reel in, and louder sound | Casting with a double-click |
| **Speedy AutoLoot** | Taking everything at once with no loot window | Its other settings |
| **TipTac** | Class colors, nearly all of its default information, and tooltips at the mouse | Buff and debuff icons, raid marker and role icons, its extra details on items and links, fonts and other styling |
| **Postal** | Picking your own characters as recipients. The game's own **Open All Mail** button does the rest | Its other mail tools |
| **AlreadyKnown** | Tinting known items | Choosing the color |
| **TomTom** | `/way`, pasted lists, the arrow and one map pin | Icons for every waypoint at once, arrival time, the coordinates display, and other addons that send waypoints straight to TomTom |
| **SexyReputation** | Reputation gained today, yesterday and over 7 days, for each character | Its older history |
| **GatherMate2** | Places you've gathered herbs and ore, on the world map | Icons on the minimap, downloaded data, fishing pools, treasures and other kinds of node |
| **BugSack and BugGrabber** | A log of errors from every addon, with notices. Turn off both, because BugGrabber takes errors before Retinue sees them | Sounds, and sending errors to other players |

**Planned, not built yet**

| Version | Feature | Could replace |
|---|---|---|
| Undecided | Selected small features | Plumber |
| Undecided | Auction prices in tooltips | Part of Auctionator |

Plans can change, and later versions depend on what the game allows addons to do.

**Not planned.** Some addons are worth keeping, because their value is in data that someone keeps up to date.
These two are meant to run beside Retinue:

- **Gear upgrade advice:** use [Pawn](https://www.curseforge.com/wow/addons/pawn). Retinue shows item levels but
  doesn't score gear, mark upgrades or use stat weights.
- **Rares and treasures:** use [RareScanner](https://www.curseforge.com/wow/addons/rarescanner).

## Using it

Open the window with `/ret`, the minimap button, the addon menu by the minimap or a key you
set under **Options → Keybindings → AddOns**. Right-click a character to group, hide or forget it.

| Command | What it does |
|---|---|
| `/ret` | Opens or closes the window |
| `/ret <words>` | Searches your items |
| `/ret options` | Opens the options |
| `/ret errors` | Opens the error log |
| `/ret alerts` | Repeats the login summary |
| `/ret export`, `/ret import` | Moves characters between accounts |
| `/way 45 63` | Adds a waypoint. Also `/way paste`, `/way list` and `/way clear` |
| `/ret way 45 63` | The same, for when TomTom is installed and has `/way` |
| `/ret report` | Shows how Retinue itself is doing, to paste into a bug report |

The game only tells an addon about the character you're playing, and about some places only while
you're there. So **log in to each character once**, and open its bank, mailbox, guild bank, auction
list and profession windows to record those.

## How it's built

There is one idea: collectors write records, views read them, and nothing else passes between them.
The helpers stand apart. They act on the game, and never write to the records. Waypoints and
gathering places keep their own lists.

```
game events → Collect.lua → RetinueDB → Query.lua → Views.lua → Window.lua
                                                  → Tooltip.lua

game windows, map, units → Helpers.lua, Waypoints.lua, Nodes.lua, Units.lua

errors from any addon → Errors.lua → Views.lua
```

| File | Job |
|---|---|
| `Core.lua` | Database, events, and the queue that runs collectors |
| `Collect.lua` | Reads the game and writes the current character's record |
| `Query.lua` | Answers questions about the records: totals, timers, who knows what |
| `Share.lua` | Export, import, and the schema that documents every saved field |
| `Views.lua` | Describes each page as columns and rows |
| `Window.lua` | Draws, searches and sorts any page |
| `Trees.lua` | Draws a talent tree inside the window |
| `Loot.lua` | Faster auto loot |
| `Fishing.lua` | The fishing key, the louder splash and the log |
| `Guide.lua` | Notes on raising each reputation. Needs checking after each patch |
| `Tooltip.lua` | Adds lines to item tooltips |
| `Helpers.lua` | Merchants, mail recipients, known items and tooltip position |
| `Waypoints.lua` | `/way`, the list of waypoints and the arrow |
| `Nodes.lua` | Places you've gathered, and their icons on the map |
| `Units.lua` | Player and creature tooltips |
| `Errors.lua` | The log of errors from any addon |

- **To track something new**, add a collector to `Collect.lua`, its fields to the schema in
  `Share.lua`, and a page to `Views.lua`. Search, sorting, filters and export then work on it.
- **To add a helper**, put it in `Helpers.lua` inside `ns.Guard`, give it a setting in `Core.lua` and a row
  under Options in `Views.lua`. If it spends, sells or moves something, it starts switched off.
- **Collection is light.** Events only mark a collector as due. Each runs once, a moment later, and
  never in combat.
- **Pages stay readable.** A cell holds one thing, and anything longer goes in rows that open underneath.
- **Problems stay contained.** If a patch breaks one collector, the others carry on and `/ret report`
  names the broken one. Helpers work the same way.

## Tests

```
pip install pytest lupa
python -m pytest tests
```

The tests run the real addon in a simulated client. The simulation only offers functions the game has,
according to `tests/api.json`, which comes from Blizzard's published interface code for patch 12.1.7.
After a game patch, `tests/update_api.py` rebuilds that list and prints anything that has gone.

That catches missing functions and logic errors. It can't prove that the real game behaves the way
the simulation assumes, which is what [TESTING.md](TESTING.md) is for.

`python tests/preview.py <folder>` (needs Pillow) draws the window to image files.

## Known limitations

- **Mostly untested in the game.** See [TESTING.md](TESTING.md).
- **Compared with Altoholic, it leaves out** achievements, mounts and pets, the guild member list, the
  calendar, and automatic syncing between accounts.
- **Some known items aren't tinted.** Gear isn't, even if you've collected its look. The check is for the
  character you're playing.
- **A pet counts as known once you have one**, though you can keep up to three of most.
- **The arrow needs open ground.** The game doesn't tell addons where you are in dungeons and raids, so it
  can't point the way there, or to another continent.
- **Materials are the required ones.** Optional and finishing materials aren't listed. All qualities of a
  material count together. Materials show only for recipes someone knows.
- **Reputation gains start when you install this version.** They count the change since Retinue last looked, by
  the daily reset. The first points into a new paragon track may be missed.
- **A gathering place is where you stood**, so it can be a few yards off.
- **English only.** Names that come from the game appear in your language; Retinue's own text doesn't.
- **Bid times are upper limits.** The game only gives a range for auctions you've bid on.
- **Rested XP is an estimate** based on the normal rates, so it's off for anything that changes them.

## Publish a test build

1. Raise the version in `Retinue/Retinue.toc` and add a section for it to `CHANGELOG.md`.
2. Push to `main`. If the tests pass, the release waits for approval.
3. On the Actions tab, open the waiting run, choose **Review deployments** and approve it. GitHub creates
   the tag and publishes a pre-release.

Approval needs an environment named `release` with a required reviewer, under **Settings → Environments**.
If that's missing, nothing is published.

Each release includes a `release.json`, so addon managers that read it, such as
[Satchel](https://github.com/abailey76/satchel), can tell it's for Retail. Satchel
skips pre-releases, so it will only offer Retinue once there's a full release.

## License

[MIT](LICENSE). Retinue isn't affiliated with Altoholic or Blizzard Entertainment, and shares no code
with Altoholic.
