# Downloads one release of Stash and Travel from GitHub and installs it over the current one.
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
    if ((Get-Content "$work\new\stash\mod\Scripts\version.lua" -Raw) -notmatch ('return "' + [regex]::Escape($Version) + '"')) {
        throw "The download is not version $Version."
    }
    $installed = "Stash", "Travel" | Where-Object { Test-Path "$mods\$_\Scripts" }
    foreach ($name in $installed) {
        $target, $source = "$mods\$name", "$work\new\$($name.ToLower())\mod"
        if (-not (Test-Path "$source\Scripts\main.lua")) { throw "The download has no $name." }
        Remove-Item "$target\Scripts.new", "$target\Scripts.old" -Recurse -Force -ErrorAction SilentlyContinue
        Copy-Item "$source\Scripts" "$target\Scripts.new" -Recurse
    }
    foreach ($name in $installed) {
        $target = "$mods\$name"
        Rename-Item "$target\Scripts" "Scripts.old"
        try { Rename-Item "$target\Scripts.new" "Scripts" } catch { Rename-Item "$target\Scripts.old" "Scripts"; throw }
        Remove-Item "$target\Scripts.old" -Recurse -Force
        Copy-Item "$work\new\$($name.ToLower())\mod\*" $target -Exclude "Scripts" -Force
        Write-Host "$name is updated."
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
