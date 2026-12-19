# Privacy

Retinue sends nothing to anyone.

- **No network.** The game doesn't let addons use the internet, and Retinue doesn't use the one
  channel addons do have: it never sends addon messages or chat to other players. A test
  (`test_no_network_or_addon_messages`) fails if that changes.
- **Where your data is.** Everything is in one file the game writes on your computer:
  `WTF/Account/<your account>/SavedVariables/Retinue.lua`. Deleting it while the game is closed
  erases everything Retinue knows.
- **What it records.** For each character you log in to: name, realm, guild, class, level, gold, time
  played, location, items, gear, transferable currencies, reputations, professions, talent builds, lockouts, weekly
  progress, auctions, and mail (sender, subject, attachments and expiry, not the message text).
  `Retinue/Share.lua` lists every field. Waypoints you add, places you gather, what
  raised each reputation and your shopping list are kept in the same file.

## What it does on your behalf

Most of Retinue only looks. Two options act for you, and both are off until you turn them on: selling
junk, and repairing with your gold or the guild bank's. Faster auto loot starts on, but only speeds up
the game's own Auto Loot and does nothing when that's off. The fishing key casts and reels in only when you press it.
While you fish, Retinue changes three sound settings and, if you use the key, three interact settings, then puts them back. The mail menu only fills in a name. Retinue
never sends mail, buys anything or posts auctions.

Player tooltips ask the game for the item level of players you point at, the same request as inspecting them.
Nothing about other players is saved: it's forgotten when you log out or reload.

## Exporting

Export turns your characters into text for you to copy. It includes nearly everything above, so give
it only to people you trust. Characters you've hidden, characters you imported, guild banks, the
Warband bank, your waypoints, gathering places, shopping list and your group names are left out.

Imported text is treated as untrusted: only known fields of the expected type are kept, formatting
codes are removed, and it can never replace a character you've logged in to yourself.

## Error reports

`/ret report` shows a short text with the addon and game versions, the language, the number of
characters and any error messages. It contains no character, realm or guild names, and you decide
whether to post it.

The **Errors** page is different. It keeps the last 50 errors from any addon, in Retinue's saved data on your
computer. The full text of an error can include names, because that's what the addon was working on at the time.
Nothing is sent anywhere. Read an error before you share it.
