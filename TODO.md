# To do

All of this goes in 1.4.0, the next release. Players run its `install.cmd` once, because the updater they have only knows Stash and Travel.

## Share code between the mods

Stash and Travel each have their own copy of the same code: finding the player, reading ids, loading settings, and drawing text and buttons in the game's style.

- Keep one copy in a `shared/` folder of this repo, and copy it into each mod's `Scripts` folder when installing and when building a release.
- Move the search fields there too, with the part that turns the game's menu keys off while typing.

## Move the updater to its own mod

It is part of Stash for now: `update.ps1`, `update.lua`, the version check between two players and the "Update to X?" panel.

- Install every mod in the release, as `install.cmd` does. New mods then need no extra step.
- Keep one version number for all the mods.
- When an older Stash asks for the version, tell that player to run `install.cmd`.

## Move the Palbox search to its own mod

It is part of Stash for now: `palbox.lua`, `pals.lua`, and parts of `ui.lua` and `game.lua`.

- No release has had the search yet, so its settings can move without a warning to players.
- Add the new mod to `install.cmd`, `tools/release.ps1` and the README.
