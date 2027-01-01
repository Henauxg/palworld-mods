# Palworld mods

Two Palworld mods (UE4SS Lua). Each folder has its own README, installer and tests.

- [stash](stash/README.md): sorts your inventory into base chests, with keep lists and chest automation.
- [travel](travel/README.md): lists your bases and travel points on the map. One click travels there.

`install.cmd` installs both. Close Palworld first.

## Release a new version

1. Raise the number in `stash/mod/Scripts/version.lua`, and commit.
2. Run `powershell -ExecutionPolicy Bypass -File tools\release.ps1 -Publish`. Without `-Publish` it only builds `dist\PalworldMods.zip`.

When two players have different versions, the mod asks the one with the older version to update to the other's release.

## First install for another player

They subscribe to UE4SS on the Steam Workshop, enable it in Options > Mod Management, close the game, extract `PalworldMods.zip` and double-click `install.cmd`.
