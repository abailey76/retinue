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

Retinue is for Retail only. It's safe to run alongside Altoholic. They don't share any data.

To see errors as they happen, type `/console scriptErrors 1` once.

## What to try

Even one item is useful. The first five matter most, because only the real game can confirm them.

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
8. **Talents.** Is the build in use right for each character? Click it, copy the code and import it in
   the talent window. Is it the same build? Switch spec and check that the page follows.
9. **Auctions.** Open your own auctions at the auction house, then look at Timers.
10. **Weekly.** Do the Great Vault, keystone and lockouts match the game?
11. **Guild bank.** Open it once. Do all the tabs you can see turn up in Items?
12. **Two accounts.** Export on one account and import on the other.

## Reporting a problem

Open the repository's **Issues** tab, click **New issue** and choose **Bug report**. Type
`/ret report` in the game and paste the text into the form.

To start over, close the game and delete `WTF/Account/<your account>/SavedVariables/Retinue.lua`.
