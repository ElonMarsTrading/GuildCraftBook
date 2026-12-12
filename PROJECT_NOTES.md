# Guild Craft Book - project notes (pick up here)

**Status (2026-12-12):** 0.4.0 built (Orders tab, prices, Help/tickets) and installed for testing - NOT tagged yet.
CurseForge project is NOT approved yet: it has no files (moderators review only after the first file). Changelog lives in CHANGELOG.md
(packager uses it; CurseForge wants a changelog on every file).
**Earlier (2026-12-09):** v0.3.0-beta released. GitHub release done; CurseForge project 1862681 waiting for moderator approval
(description, avatar, categories Professions/Guild/Mail, MIT license all filled in). Not yet tested between two players.

## Where things are
- Source: this folder (git, branch `main`) -> https://github.com/ElonMarsTrading/GuildCraftBook
- Test copy: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\GuildCraftBook` (copy the 4 files there after edits)
- Files: `GuildCraftBook.toc`, `Core.lua` (scan + sharing), `Orders.lua` (mats, meetup/mail, trade check, trust), `UI.lua` (window)
- Logo: `media/logo_400.png`, `media/logo_1024.png`

## Releasing
1. Edit, syntax-check, copy to the AddOns test folder, user tests in game.
2. Ask the user for an OK, then `git tag -a vX.Y.Z[-beta]` and `git push origin <tag>`.
3. GitHub Action (BigWigs packager v2.7.0, `permissions: contents: write`) builds the zip and uploads to CurseForge
   as a WoW Forever 1.60.1 file. The token is an ENVIRONMENT secret (environment "CF_API_KEY", secret CF_API_KEY), so the job has `environment: CF_API_KEY` (never handle the token).
- 2026-12-12: v0.3.0-beta never reached CurseForge (secret was empty: environment secret, workflow had no environment). Fixed in aa05bac; CurseForge still has 0 files.
- Logs of failed runs: open the run in the Chrome on THIS PC (signed in to GitHub).

## Design rules
- Free; fees/tips are in-game gold only. No in-game ads, pop-ups or chat spam; Discord link only in About tab and on the CurseForge page.
- Every send/mail/trade action starts from the player's click. Public listing is off by default.
- Guild first, then friends, then public crafters. Ratings only after an order with that person.

## Next ideas / to do
- Two-player test: meetup whisper, trade check (both sides), rating popup, Offline Mail auto-attach (riskiest).
- Check whether Forever gives the materials list for recipes you don't know (GetRecipeSchematic) or only via crafters.
- DONE 0.4: Orders tab ([GCB] mails -> Take mats / Return / Send back; no COD - mail stays free/tip by design).
- DONE 0.4: prices (per-recipe meetup fee, default fee, guildmate discount; message F|def|disc|id:copper,...).
- DONE 0.4: Help tab tickets: K|id|kind|text to GUILD, officers' add-ons store + ack k|id; copy text for Discord/GitHub.
- Test 0.4 in game, then tag v0.4.0-beta (ask the user first).
- Release a normal v0.3.0 (non-beta) once tested.
