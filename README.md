# Retinue: all your World of Warcraft characters in one window

Retinue remembers what each of your characters has and is doing, so you can look it up without
logging in to them. It does the job Altoholic does, as a single small addon: seven Lua files, no
libraries, no network use. It's for Retail only.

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
- **Items.** Search everything you own: bags, banks, mail, auctions, worn gear, the Warband bank and
  guild banks. Grouped by type; each item opens to who has it and where.
- **Gear.** Each character's item level and lowest piece, opening to everything they're wearing.
- **Talents.** The build each character is using, with an import code to copy and use on any character
  of the same class.
- **Professions.** Each profession opens to the characters who have it, with skill, recipes known and
  concentration, then to their skill in each expansion. Also lists every recipe someone knows, and
  every recipe someone is missing.
- **Currencies and reputations.** Totals, the best standing, and who has it. Includes renown,
  friendships and paragon rewards.
- **Weekly.** Great Vault progress, keystone and rating. After the weekly reset, it shows who
  has a reward waiting.
- **Timers.** Mail, auctions, bids, raid lockouts, crafting cooldowns and concentration, soonest first.
- **Quests.** Who is on which quest, and who has finished it.
- **Tooltips.** Point at an item to see who has it and where, who knows a recipe, or who can craft it.
- **Login summary.** A line in chat if mail is about to expire, a vault is waiting or a crafting
  cooldown is ready.
- **Groups and filters.** Put characters in groups such as Bankers, hide ones you don't play, or show
  only this realm. The filter applies to tooltips as well.
- **More than one account.** Export your characters as text and import them on another account.

## Using it

Open the window with `/ret`, the minimap button, the addon menu by the minimap or a key you
set under **Options → Keybindings → AddOns**. Right-click a character to group, hide or forget it.

| Command | What it does |
|---|---|
| `/ret` | Opens or closes the window |
| `/ret <words>` | Searches your items |
| `/ret options` | Opens the options |
| `/ret alerts` | Repeats the login summary |
| `/ret export`, `/ret import` | Moves characters between accounts |
| `/ret report` | Shows an error report for a bug report |

The game only tells an addon about the character you're playing, and about some places only while
you're there. So **log in to each character once**, and open its bank, mailbox, guild bank, auction
list and profession windows to record those.

## How it's built

There is one idea: collectors write records, views read them, and nothing else passes between them.

```
game events → Collect.lua → RetinueDB → Query.lua → Views.lua → Window.lua
                                                  → Tooltip.lua
```

| File | Job |
|---|---|
| `Core.lua` | Database, events, and the queue that runs collectors |
| `Collect.lua` | Reads the game and writes the current character's record |
| `Query.lua` | Answers questions about the records: totals, timers, who knows what |
| `Share.lua` | Export, import, and the schema that documents every saved field |
| `Views.lua` | Describes each page as columns and rows |
| `Window.lua` | Draws, searches and sorts any page |
| `Tooltip.lua` | Adds lines to item tooltips |

- **To track something new**, add a collector to `Collect.lua`, its fields to the schema in
  `Share.lua`, and a page to `Views.lua`. Search, sorting, filters and export then work on it.
- **Collection is light.** Events only mark a collector as due. Each runs once, a moment later, and
  never in combat.
- **Pages stay readable.** A cell holds one thing, and anything longer goes in rows that open underneath.
- **Problems stay contained.** If a patch breaks one collector, the others carry on and `/ret report`
  names the broken one.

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
