# Backs up the Palworld saves, then copies every mod into the installed UE4SS.
param([string]$Palworld)
$ErrorActionPreference = "Stop"

if (Get-Process -Name "Palworld*" -ErrorAction SilentlyContinue) { throw "Close Palworld first." }

if (-not $Palworld) {
    $steam = (Get-ItemProperty "HKCU:\Software\Valve\Steam").SteamPath
    $libraries = Select-String -Path "$steam\steamapps\libraryfolders.vdf" -Pattern '"path"\s+"(.+)"' |
        ForEach-Object { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' }
    $Palworld = $libraries | ForEach-Object { "$_\steamapps\common\Palworld" } | Where-Object { Test-Path $_ } |
        Select-Object -First 1
    if (-not $Palworld) { throw "Palworld was not found. Add its folder with -Palworld." }
}

$mods = @("$Palworld\Mods\NativeMods\UE4SS\Mods", "$Palworld\Pal\Binaries\Win64\ue4ss\Mods") |
    Where-Object { Test-Path $_ }
if (@($mods).Count -eq 0) { throw "UE4SS is not installed in $Palworld." }
if (@($mods).Count -gt 1) { throw "UE4SS is installed twice: $($mods -join ', '). Keep only one." }

$root = Split-Path $PSScriptRoot
$saves = "$env:LOCALAPPDATA\Pal\Saved\SaveGames"
if (Test-Path $saves) {
    $backup = "$root\backups\$(Get-Date -Format 'yyyy-MM-dd_HHmmss')"
    New-Item -ItemType Directory -Force $backup | Out-Null
    Copy-Item $saves $backup -Recurse
    Write-Host "Saves backed up to $backup"
} else {
    Write-Host "No saves on this PC, so there is nothing to back up."
}

# In this repository, shared code is in its own folder. In a release, each mod already has it.
foreach ($mod in Get-ChildItem $root -Directory | Where-Object { Test-Path "$($_.FullName)\mod\Scripts\main.lua" }) {
    $name = $mod.Name.Substring(0, 1).ToUpper() + $mod.Name.Substring(1)
    $target = "$(@($mods)[0])\$name"
    New-Item -ItemType Directory -Force "$target\Scripts", "$target\data" | Out-Null
    Remove-Item "$target\Scripts\*.lua"
    Copy-Item "$($mod.FullName)\mod\*" $target -Exclude "Scripts" -Force
    if (Test-Path "$root\shared") { Copy-Item "$root\shared\*.lua" "$target\Scripts" -Force }
    Copy-Item "$($mod.FullName)\mod\Scripts\*.lua" "$target\Scripts" -Force
    Write-Host "$name is installed."
}
