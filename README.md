# Retinue: all your World of Warcraft characters in one window

Retinue remembers what each of your characters has and is doing, so you can look it up without
logging in to them. It does the job Altoholic does, as a single small addon: seven Lua files, no
libraries, no network use. It runs on Retail, WoW Forever and the Classic versions.

**This is an early test build that hasn't been tried in the game yet.** See [TESTING.md](TESTING.md)
for how to install it and what to check.

![Layout sketch of the Characters page](docs/characters.png)

*A layout sketch drawn from the addon's own code with invented characters, not a screenshot.*

## Features

- **Characters.** Level, item level, spec, gold, rested XP, time played, bag space and when you last
  played each one, with totals. Rested XP is estimated for characters who are logged out.
- **Items.** Search everything you own: bags, banks, mail, auctions, worn gear, the Warband bank and
  guild banks. Each item shows who has how many.
- **Gear.** Every character's item level in every slot.
- **Professions.** Skill levels, concentration, every recipe someone knows, and every recipe someone
  is missing.
- **Currencies and reputations.** Totals, the best standing, and who has it. Includes renown,
  friendships and paragon rewards.
- **Weekly (Retail).** Great Vault progress, keystone and rating. After the weekly reset, it shows who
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

Open the window with `/ret`, the minimap button, the addon menu by the minimap (Retail) or a key you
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
- **Problems stay contained.** If a patch breaks one collector, the others carry on and `/ret report`
  names the broken one.
- **One version for every game.** There are two families of game API, and collectors test for the
  function they need instead of checking the game version.

## Tests

```
pip install pytest lupa
python -m pytest tests
```

The tests run the real addon in a simulated client, once for each of five game versions. The
simulation only offers functions that exist in that version, according to `tests/api.json`, which
comes from Blizzard's published interface code. After a game patch, `tests/update_api.py` rebuilds
that list and prints what changed availability.

That catches missing functions and logic errors. It can't prove that the real game behaves the way
the simulation assumes, which is what [TESTING.md](TESTING.md) is for.

`python tests/preview.py <folder>` (needs Pillow) draws the window to image files.

## Known limitations

- **Not tested in the game yet.**
- **Compared with Altoholic, it leaves out** talents beyond the spec name or point split,
  achievements, mounts and pets, the guild member list, the calendar, and automatic syncing between
  accounts.
- **English only.** Names that come from the game appear in your language; Retinue's own text doesn't.
- **Missing recipes on Classic** only covers recipes another of your characters knows. The Classic
  versions don't give addons the full list.
- **Classic auction times are upper limits.** The game only says "Short" to "Very Long" there.
- **Rested XP is an estimate** based on the normal rates, so it's off for anything that changes them.
- **Titan Reforged** is listed as supported because it uses the Classic API, but it isn't one of the
  five versions the tests simulate.

## Publish a test build

1. Set the version in `Retinue/Retinue.toc` and add it to `CHANGELOG.md`.
2. Commit and push, then tag: `git tag v0.1.0 && git push origin v0.1.0`
3. The workflow tests it, builds the zip and publishes a pre-release. The tag must match the version.

Each release includes a `release.json`, so addon managers that read it, such as
[Satchel](https://github.com/abailey76/satchel), can tell which game versions it supports. Satchel
skips pre-releases, so it will only offer Retinue once there's a full release.

## License

[MIT](LICENSE). Retinue isn't affiliated with Altoholic or Blizzard Entertainment, and shares no code
with Altoholic.
