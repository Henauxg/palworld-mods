# Stash

A Palworld mod (UE4SS Lua) that sorts your inventory into base chests. It runs on the host's PC.

## Install

1. Subscribe to [UE4SS](https://steamcommunity.com/sharedfiles/filedetails/?id=3625223587) on the Steam Workshop.
2. In Palworld, open Options > Mod Management, enable UE4SS, then close the game.
3. Double-click `install.cmd`. It runs `tools\deploy.ps1`, which backs up your saves to `backups\` and copies the mod.

Run step 3 again after every change to the mod.

## Use

| Key | Chat | Action |
|---|---|---|
| F6 | `!deposit` | Move everything except the keep list into the `[S]` chests |
| F7 | `!refill` | Top the inventory back up to the keep list from the `[S]` chests |
| F8 | `!keep` | Add the items you carry to your keep list. Items already in the list keep their numbers |
| | `!keep arrow 100 300` | Keep between 100 and 300 arrows. `100+` means no maximum, and `off` removes the item |
| | `!help` | Show the keys and chat commands |
| F10 | `!list` | Show the keep list, what is missing and what is extra. With an `[R]` chest open, show that chest's list instead |
| | `!mine` | Show your keep list, even with an `[R]` chest open |
| | `!chest` | Show the open `[R]` chest's list |
| F5 | `!request` | Make the open `[R]` chest request what it holds now |
| | `!storegold` | Move all your gold into your `[P]` chest |
| | `!takegold` | Take all the gold out of your `[P]` chest |
| | `!onlyitems` | Make the open chest accept only the items it holds now |
| | `!onlytypes` | Make the open chest accept only the types of items it holds now |
| | `!acceptall` | Make the open chest accept everything |
| F9 | `!check` | Report what a deposit would do, without moving anything |

`!list`, `!chest` and `!request` also take part of an `[R]` chest's name, for example `!request ammo`. The three filter commands take part of any chest's name. Players without the mod need this form, because the host can't see which chest they have open.

Refill tops an item up to its minimum. Deposit stores what is above its maximum. Nothing moves in between.

"Keep list" opens a panel with each item's icon, what you carry, and its minimum and maximum. The amount you carry is orange when there is too little, yellow when there is too much, and green when it is fine. The panel saves one second after the last click, and each click goes to the next round number. "Add what I carry" adds new items. Click "Keep list" again or Close to close the panel.

Chat commands work for players who don't have the mod. Each player has their own keep list.

Answers start with the player's name and the action. A button puts the details in the window and one line in chat. Only that player sees them. Set `announce = true` in the config to also give the other players one short line when someone deposits, refills or saves a list. Chat lines have a single colour, so the coloured version is in the window, under the buttons.

The inventory and chest windows have buttons for these actions, with their keys. When the open chest is an `[R]` chest, the chest window also shows buttons for its list. Long answers open beside the buttons. Click Close to close them. "Update [R] list" needs a second click within 5 seconds. Set `enabled = false` under `buttons` in the config to remove them.

A player who joins the host can install the mod too. Their keys and buttons then send the chat commands for them. Their PC keeps its own copy of their keep list for the panel. Changes they type in chat don't reach that copy, so they should use the panel or the chat command, and not both.

Chests are set up by their custom name:

- `[S]`: storage. Items go here, and its filter still applies.
- `[IN]`: input. It is emptied into the `[S]` chests of the same base every 10 seconds.
- `[R]`: requester. It is filled from the `[S]` chests up to its own list, and anything extra goes to the `[S]` chests. Put the items and quantities you want in it, then press F5 while it is open.
- `[P]`: personal. It holds one player's gold and needs their name, for example `[P] Alex`. Nothing else touches it.

An `[R]` chest without a saved list is left alone. So is one the host has open. The mod can't see which chests other players have open, so extra items stay at least 10 seconds before they leave. A player who changes a list from another PC has to save it within that time.

Deposit, refill and keep lists ignore gold. Set `ignore_gold = false` to include it.

Keep lists and request lists are text files in the installed mod's `data` folder. Edits apply on the next key press.

Keys, tags, button position, chest sizes and `ignore_gold` are in `mod/Scripts/config.lua`. Chest sizes only apply to chests built with the mod running.

## Test

`python tests/run.py` (needs `pip install lupa`).

Messages from the game are in `UE4SS.log`, on lines starting with `[Stash]`.
