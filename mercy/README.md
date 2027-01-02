# Mercy

A Palworld mod (UE4SS Lua) that makes the Ring of Mercy cover more, and lets you turn it off while you wear it. Only the host needs it. A player who joins needs it too to turn their own ring off and to see its state. See [Install](../README.md#install).

## Use

Wear a Ring of Mercy. The ring then also covers:

- your summoned Pals, without riding them
- burn and poison, after a hit by you or one of your Pals. They stop at the last health point.

Press F3, or click the "Mercy" button in the inventory, to turn the ring off and on. While it is off, the game's description of the ring can miss its effect. Each player has their own switch. It is on again each time the game starts.

The state shows on the left of the screen while you wear the ring:

- `Mercy: ON`: you and your Pals can't kill.
- `Mercy: OFF`: the ring does nothing.
- `Mercy: ON (not your Pals)`, `Mercy: can't turn off` or `Mercy: can't turn on`: the game did not accept the change. `UE4SS.log` has the details on lines starting with `[Mercy]`.

A Pal with its own "Mercy Hit" passive keeps it when the ring is off.

To change the key or move the text and the button, create `data\config.lua` in the installed mod's folder with the settings from `mod/Scripts/defaults.lua` that you want to change, for example `return { key = "F2", indicator = { y = 100 } }`. Updates never touch that file.
