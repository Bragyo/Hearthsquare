# Hearthsquare

Your guild's home in a painted WoW town: roster, chat, raids, fair loot, a loot atlas, crafting and more. For any guild on WoW: Forever. Open it in the game with `/hsq`.

This is the source of the add-on. Players get the ready-made add-on from CurseForge or from the Releases page here.

## Install

1. Download the newest zip from the Releases page.
2. Unpack it into the game's `_forever_\Interface\AddOns` folder. You get two folders: `Hearthsquare` and `Hearthsquare_LootData`.
3. Start the game and type `/hsq`.

## Found a bug or have an idea?

Open an issue on the Issues page. Say what you did, what you saw and what you expected. A screenshot helps a lot.

## What is in here

| Folder | What it holds |
|---|---|
| `addon/Hearthsquare` | The add-on. Lua 5.1, no libraries, every window built in Lua. |
| `addon/Hearthsquare_LootData` | The loot tables as a separate add-on with its own licence file and credits. |
| `lootaddon` | Hearthsquare Loot, the loot system as an add-on of its own: its window, and the script that builds it out of Hearthsquare's loot files. |
| `tools` | The scripts that build the release zips and publish them, and the scripts that build the loot tables. |
| `.github/workflows` | The automatic release: a version tag builds the zips and uploads them (`v2.0.4` for Hearthsquare, `loot-v1.0.0` for Hearthsquare Loot). |

Each release here is one commit: the source of the add-ons exactly as it was when that version was built.

## Building

You need Node.js and nothing else. From the repository's folder:

- `node tools/package.js release` writes the release zips into `dist`.
- `node tools/package.js loot` writes the zip of Hearthsquare Loot.
- `node tools/package.js verify` checks the zips against the list the build wrote.

The release build leaves out the file `Core/Sandbox.lua` and every block between `--@dev@` and `--@end-dev@`: they are helpers for development and never reach players.

The loot tables and the dungeon quests are written by `tools/build-lootdata.js`, `tools/build-questdata.js`, `tools/import-foreverdb` and `tools/import-everlook` from the sources named in `CREDITS.md`. Each script says at its top what it reads.

The tests and the other development tools are not part of this repository.

## Licence

Hearthsquare is free software under the **GNU General Public License v3** (full text in `LICENSE.md`). You may use it, read it, change it and pass it on, as long as what you pass on stays under the same licence and keeps these notices.

- **Code:** written for this project. It uses no third-party libraries.
- **Art** (window pieces, icons, town and dungeon paintings): made for this project and covered by the same licence.
- **The name "Hearthsquare"** is not part of the licence. A changed version must carry a different name, so players can tell them apart.
- **Loot tables** are in the separate Hearthsquare Loot Data add-on, which has its own licence file and credits.

Who made what and where the data comes from: `CREDITS.md`.

World of Warcraft and its names, art and data belong to Blizzard Entertainment. Hearthsquare is a fan-made add-on and is not affiliated with Blizzard.
