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
- **Dropped**: shows after you die, with the open travel point or own base closest to your bag. It disappears when the bag does.
- **Go back**: shows after you travel to a base from outside your bases. It goes to the open travel point closest to where you were, and disappears once you use a travel point.
- **Players**: the other players, each with the open travel point or own base closest to them. Click to travel there. It doesn't show players in a dungeon, or players who are closest to where you already are. Positions are from when you opened the map.
- **Favourites**: travel points you marked with the star beside their name. Click the star again to remove one.
- **Recent**: the last travel points you used, from the map or from this list. It starts empty.

The mod refuses to travel while you ride, fight, are down, or are in a dungeon.

To rename the base you are in, type `!base Ore mine` in chat. You can also edit `data\bases.txt` in the installed mod's folder. Names are only kept on your own PC.

To also show the list in the inventory, set `enabled = true` under `inventory` in `data\config.lua`.

All settings are listed in `mod/Scripts/defaults.lua`. To change some, create `data\config.lua` in the installed mod's folder with only those settings, for example `return { recent_points = 20 }`. Updates never touch that file.

## Test

`python tests/run.py` (needs `pip install lupa`).

Messages from the game are in `UE4SS.log`, on lines starting with `[Travel]`.
