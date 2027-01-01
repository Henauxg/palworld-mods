# Palbox

A Palworld mod (UE4SS Lua) that adds a search field to the Palbox. It only looks, and never moves a Pal. Each player who wants it installs it on their own PC. See [Install](../README.md#install).

## Use

Open the Palbox and type in the field above it:

- A name finds Pals by species or by the name you gave them: `anubis`.
- A job finds every Pal that can do it, best first: `mining`. A number after it is the lowest level: `mining 3`.
- `lv 40` finds Pals of level 40 and up.
- Conditions can be combined: `anubis mining 3 lv 40`.

"Show" opens the page the Pal is on and fades the other Pals on that page. "Results" opens the list again.

To move the field, create `data\config.lua` in the installed mod's folder with the settings from `mod/Scripts/defaults.lua` that you want to change, for example `return { field = { x = -320, y = -498 } }`. Updates never touch that file.
