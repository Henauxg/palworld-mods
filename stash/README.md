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
| F4 | `!restock` | Deposit, then refill |
| F6 | `!deposit` | Move everything except the keep list into the `[S]` chests |
| F7 | `!refill` | Top the inventory back up to the keep list from the `[S]` chests |
| F8 | `!keep` | Add the items you carry to your keep list. Items already in the list keep their numbers |
| | `!keep arrow 100 300` | Keep between 100 and 300 arrows. `100+` means no maximum, and `off` removes the item |
| | `!use exploring` | Switch to another keep list |
| | `!help` | Show the keys and chat commands |
| F10 | `!list` | Show the keep list, what is missing and what is extra. With an `[R]` chest open, show that chest's list instead |
| | `!mine` | Show your keep list, even with an `[R]` chest open |
| | `!chest` | Show the open `[R]` chest's list |
| F5 | `!request` | Make the open `[R]` chest request what it holds now |
| | `!add` | Add the items the open `[R]` chest holds to its list. Items already in the list keep their numbers |
| | `!stock` | Show what the `[S]` chests hold |
| | `!stockof 2` | The same for another base. Without a number, it lists the bases |
| | `!find wood` | Show which chests hold an item, and how many, in all your bases |
| | `!tidy` | Move items that are in an `[S]` chest to the `[S]` chest that suits them best |
| | `!feed berries 50` | Keep 50 berries in each feed box of the base. `off` removes it. Without an item, it shows the list |
| | `!auto` | Turn restocking when you get home on or off |
| | `!warn wood 200` | Send a message when the `[S]` chests hold less than 200 wood. `off` removes it |
| | `!storage` | Rename the open chest to `[S]` and what it holds |
| | `!input` | The same with `[IN]` |
| | `!requester` | The same with `[R]` |
| | `!storegold` | Move all your gold into your `[P]` chest |
| | `!takegold` | Take all the gold out of your `[P]` chest |
| | `!onlyitems` | Make the open chest accept only the items it holds now |
| | `!onlytypes` | Make the open chest accept only the types of items it holds now |
| | `!acceptall` | Make the open chest accept everything |
| F9 | `!check` | Report what a deposit would do, without moving anything |

`!list`, `!chest`, `!request` and `!add` also take part of an `[R]` chest's name, for example `!request ammo`. The filter and rename commands take part of any chest's name. Players without the mod need this form, because the host can't see which chest they have open.

Refill tops an item up to its minimum. Deposit stores what is above its maximum. Nothing moves in between.

"Keep list" opens a panel with each item's icon, what you carry, and its minimum and maximum. The amount you carry is orange when there is too little, yellow when there is too much, and green when it is fine. The panel saves one second after the last click, and each click goes to the next round number. "Add what I carry" adds new items. Click "Keep list" again or Close to close the panel.

The buttons at the top of the panel switch between keep lists. Every action uses the list you chose last. The extra lists are named in `keep_lists` in `data\config.lua`.

"Base stock" opens a panel with everything in the base's `[S]` chests: the total, the chests that hold it, and an amount to warn below. The host gets one message when an item drops below its amount, and another only after it recovered. The mod checks once a minute, for every base.

Type in the search field of Base stock or Feed boxes to only see the items with that text in their name.

With several bases, the buttons at the top of Base stock show the others. They take their names from the Travel mod. In the base you are in, the panel has two more buttons:

- **Tidy storage** moves items that are already in an `[S]` chest to the one that suits them best: first a chest set to exactly that item, then the one with the narrowest filter, then the one that holds the most of it.
- **Feed boxes** sets how much of each food every feed box in the base holds. The boxes are filled from the `[S]` chests every 10 seconds. Their own filter applies, and nothing is taken out of them.

"Restock when I get home", at the bottom of the keep list panel, runs Restock by itself when you arrive in one of your bases from another base, or after at least a minute outside. It is off until you turn it on, and each player has their own setting.

The Palbox has a search field. It only looks, and never moves a Pal:

- A name finds Pals by species or by the name you gave them: `anubis`.
- A job finds every Pal that can do it, best first: `mining`. A number after it is the lowest level: `mining 3`.
- `lv 40` finds Pals of level 40 and up.
- Conditions can be combined: `anubis mining 3 lv 40`.

"Show" opens the page the Pal is on and fades the other Pals on that page. Move the field with `palbox = { x = ..., y = ... }` in `data\config.lua`.

Every base is separate. The mod never moves items from one base to another.

"Chest setup" in the chest window opens a panel for the open chest:

- **Name** renames the chest to `[S]`, `[IN]` or `[R]` and what it holds. Up to three kinds of items give their names. More give their one or two most common types. An empty chest keeps its own text.
- **Filter** makes the chest accept only the items or types it holds now, or everything.
- For an `[R]` chest, the panel also shows its list with a minimum and maximum for each item.

Chat commands work for players who don't have the mod. Each player has their own keep list.

Answers start with the player's name and the action. A button puts the details in the window and one line in chat. Only that player sees them. Set `announce = true` in `data\config.lua` to also give the other players one short line when someone deposits, refills or saves a list. Chat lines have a single colour, so the coloured version is in the window, under the buttons.

The inventory and chest windows have buttons for these actions, with their keys. Long answers open beside the buttons. Click Close to close them. "Replace with what it holds" needs a second click within 5 seconds. Set `enabled = false` under `buttons` in `data\config.lua` to remove them.

A player who joins the host can install the mod too, and then gets the same buttons and panels. The host's mod does the work and keeps all the lists. The two mods talk directly, without chat.

Both need the same version, shown in the log as "loaded 1.3.0". When the versions differ, both players get a chat message when one joins. The player with the older version is also asked to update, the next time they open a chest or their inventory. "Update" opens a window that downloads that version from this repository's GitHub releases and installs both mods. Nothing is downloaded without that click. Lists and settings stay.

When the versions differ, or the host's mod doesn't answer in the first minute, the buttons send chat commands instead. Base stock then answers in chat, Chest setup has no `[R]` list, and that PC keeps its own copy of the keep lists. The log says "the host's mod answers without chat" when the direct way works. The host's own log says it too, because the host checks it with itself.

Chests are set up by their custom name:

- `[S]`: storage. Items go here, and its filter still applies.
- `[IN]`: input. It is emptied into the `[S]` chests of the same base every 10 seconds.
- `[R]`: requester. It is filled from the `[S]` chests up to the minimums in its own list, and what is above the maximums goes back to the `[S]` chests. Put the items and quantities you want in it, then press F5 while it is open. Change the numbers in Chest setup.
- `[P]`: personal. It holds one player's gold and needs their name, for example `[P] Alex`. Nothing else touches it.

An `[R]` chest without a saved list is left alone. So is one the host has open. The mod can't see which chests other players have open, so extra items stay at least 10 seconds before they leave. A player who changes a list from another PC has to save it within that time.

Deposit, refill and keep lists ignore gold. Set `ignore_gold = false` to include it.

Keep lists, request lists, stock amounts and feed box amounts are text files in the installed mod's `data` folder. Edits apply on the next key press.

All settings are listed in `mod/Scripts/defaults.lua`. To change some, create `data\config.lua` in the installed mod's folder with only those settings. Updates never touch that file. For example:

```lua
return {
    keys = { restock = "F3" },
    keep_lists = { "Exploring", "Raid" },
}
```

 Chest sizes only apply to chests built with the mod running.

## Test

`python tests/run.py` (needs `pip install lupa`).

Messages from the game are in `UE4SS.log`, on lines starting with `[Stash]`.
