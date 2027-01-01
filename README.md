# Travel

A Palworld mod (UE4SS Lua) that lists your bases and recently used travel points on the map. One click travels there. The list shows when you open the map inside one of your bases or from a travel point.

Each player who wants the list installs the mod on their own PC.

## Install

1. Subscribe to [UE4SS](https://steamcommunity.com/sharedfiles/filedetails/?id=3625223587) on the Steam Workshop.
2. In Palworld, open Options > Mod Management, enable UE4SS, then close the game.
3. Double-click `install.cmd`. It backs up your saves to `backups\` and copies the mod.

## Use

Open the map in one of your bases, or use a travel point. The list is on the right side.

- **Bases**: your guild's other bases.
- **Recent**: the last travel points you used, from the map or from this list. It starts empty.

The mod refuses to travel while you ride, fight, are down, or are in a dungeon.

To rename a base in the list, edit `data\bases.txt` in the installed mod's folder.

To also show the list in the inventory, set `enabled = true` under `inventory` in the config.

The position, size and number of recent points are in `mod/Scripts/config.lua`.

## Test

`python tests/run.py` (needs `pip install lupa`).

Messages from the game are in `UE4SS.log`, on lines starting with `[Travel]`.
