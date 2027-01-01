# Downloads one release from GitHub and installs every mod in it over the current ones.
# The data folders, with the keep lists and your own config.lua, are never touched.
param(
    [Parameter(Mandatory)][ValidatePattern('^\d{1,3}\.\d{1,3}\.\d{1,3}$')][string]$Version,
    [string]$Releases = "https://github.com/Henauxg/palworld-mods/releases/download",
    [switch]$NoPause
)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$mods = Split-Path $PSScriptRoot
$work = Join-Path ([IO.Path]::GetTempPath()) ("palworld-mods-" + [guid]::NewGuid().ToString("N"))
$failed = $false
try {
    $url = "$Releases/v$Version/PalworldMods.zip"
    Write-Host "Downloading $url"
    New-Item -ItemType Directory $work | Out-Null
    Invoke-WebRequest $url -OutFile "$work\mods.zip" -UseBasicParsing
    Expand-Archive "$work\mods.zip" "$work\new"
    if ((Get-Content "$work\new\updater\mod\Scripts\version.lua" -Raw) -notmatch ('return "' + [regex]::Escape($Version) + '"')) {
        throw "The download is not version $Version."
    }
    $new = Get-ChildItem "$work\new" -Directory | Where-Object { Test-Path "$($_.FullName)\mod\Scripts\main.lua" } | ForEach-Object {
        $name = $_.Name.Substring(0, 1).ToUpper() + $_.Name.Substring(1)
        @{ Name = $name; Source = "$($_.FullName)\mod"; Target = "$mods\$name" }
    }
    foreach ($mod in $new) {
        $target = $mod.Target
        New-Item -ItemType Directory -Force $target, "$target\data" | Out-Null
        if ((Test-Path "$target\Scripts.old") -and -not (Test-Path "$target\Scripts")) { Rename-Item "$target\Scripts.old" "Scripts" }
        Remove-Item "$target\Scripts.new", "$target\Scripts.old" -Recurse -Force -ErrorAction SilentlyContinue
        Copy-Item "$($mod.Source)\Scripts" "$target\Scripts.new" -Recurse
    }
    foreach ($mod in $new) {
        $target = $mod.Target
        if (Test-Path "$target\Scripts") { Rename-Item "$target\Scripts" "Scripts.old" }
        try { Rename-Item "$target\Scripts.new" "Scripts" }
        catch {
            if (Test-Path "$target\Scripts.old") { Rename-Item "$target\Scripts.old" "Scripts" }
            throw
        }
        Remove-Item "$target\Scripts.old" -Recurse -Force -ErrorAction SilentlyContinue
        Copy-Item "$($mod.Source)\*" $target -Exclude "Scripts" -Force
        Write-Host "$($mod.Name) is installed."
    }
    Write-Host "`nVersion $Version is installed. Restart Palworld to use it." -ForegroundColor Green
} catch {
    $failed = $true
    Write-Host "`nThe update failed: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "You can keep playing with the version you have."
} finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
if (-not $NoPause) { Read-Host "Press Enter to close this window" }
exit [int]$failed
