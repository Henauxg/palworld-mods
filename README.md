# Palworld mods

Palworld mods made with UE4SS Lua.

- [stash](stash/README.md): sorts your inventory into base chests, with keep lists and chest automation.
- [travel](travel/README.md): lists your bases and travel points on the map. One click travels there.
- [palbox](palbox/README.md): finds Pals in your Palbox by name, job or level.
- [mercy](mercy/README.md): makes the Ring of Mercy cover burn and summoned Pals, with a key to turn it off.
- [updater](updater/README.md): offers the newer version when you play with someone who has it.

## Install

1. Subscribe to [UE4SS](https://steamcommunity.com/sharedfiles/filedetails/?id=3625223587) on the Steam Workshop.
2. In Palworld, open Options > Mod Management, enable UE4SS, then close the game.
3. Download `PalworldMods.zip` from the [latest release](https://github.com/Henauxg/palworld-mods/releases/latest) and extract it.
4. Double-click `install.cmd`. It backs up your saves to `backups\` and installs every mod. Your settings and lists stay.

To remove a mod, delete its folder in `Palworld\Mods\NativeMods\UE4SS\Mods`. The next install or update adds it again. To only turn it off, delete `enabled.txt` in that folder, which also comes back.

If you have version 1.3.0 or older, run `install.cmd` once. The updater in those versions only knows Stash and Travel.

## Change the mods

- `shared/` has the code that every mod uses. Installing and releasing copy it into each mod's `Scripts` folder, so an installed mod is complete on its own.
- `install.cmd` also works from this repository. Close Palworld first.
- `python tests/run.py` runs all the tests, and `python tests/run.py stash` only those of one folder. It needs `pip install lupa`.
- Messages from the game are in `UE4SS.log`, on lines starting with the mod's name, like `[Stash]`.

## Release a new version

1. Raise the number in `shared/version.lua`, and commit. All mods have the same version.
2. Run `powershell -ExecutionPolicy Bypass -File tools\release.ps1 -Publish`. Without `-Publish` it only builds `dist\PalworldMods.zip`.
