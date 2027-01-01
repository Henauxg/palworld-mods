# Palworld mods

Two Palworld mods (UE4SS Lua). Each folder has its own README, installer and tests.

- [stash](stash/README.md): sorts your inventory into base chests, with keep lists and chest automation.
- [travel](travel/README.md): lists your bases and travel points on the map. One click travels there.

`install.cmd` installs both. Close Palworld first.

## Send the mods to another player

Run this in the repository after committing, then send `dist\PalworldMods.zip`:

```
mkdir dist
git archive -o dist/PalworldMods.zip HEAD README.md install.cmd stash/README.md stash/install.cmd stash/mod stash/tools travel/README.md travel/install.cmd travel/mod travel/tools
```

The other player subscribes to UE4SS on the Steam Workshop, enables it in Options > Mod Management, closes the game, extracts the zip and double-clicks `install.cmd`.
