# Builds dist\PalworldMods.zip from the last commit. With -Publish, also puts it on GitHub as a release.
param([switch]$Publish)
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot)
if (git status --porcelain) { throw "Commit your changes first." }
if ((Get-Content shared\version.lua -Raw) -notmatch 'return "(\d+\.\d+\.\d+)"') { throw "version.lua has no version." }
$tag = "v$($Matches[1])"
$dist, $build = "$PWD\dist", "$PWD\dist\build"
Remove-Item $build -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $build | Out-Null
git archive -o "$dist\commit.zip" HEAD
if ($LASTEXITCODE) { throw "Could not read the last commit." }
Expand-Archive "$dist\commit.zip" $build
Remove-Item "$dist\commit.zip"

# Each mod gets its own copy of the shared code. Updaters before 1.4.0 need that too.
foreach ($mod in Get-ChildItem $build -Directory | Where-Object { Test-Path "$($_.FullName)\mod\Scripts\main.lua" }) {
    Copy-Item "$build\shared\*.lua" "$($mod.FullName)\mod\Scripts"
    Remove-Item "$($mod.FullName)\tests" -Recurse
}
Remove-Item "$build\shared", "$build\tests", "$build\TODO.md", "$build\.git*", "$build\tools\release.ps1" -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item "$dist\PalworldMods.zip" -ErrorAction SilentlyContinue
& "$env:SystemRoot\System32\tar.exe" -a -c -f "$dist\PalworldMods.zip" -C $build *
if ($LASTEXITCODE) { throw "Could not build the zip." }
Remove-Item $build -Recurse -Force
Write-Host "Built dist\PalworldMods.zip for $tag"
if ($Publish) {
    git push
    if ($LASTEXITCODE) { throw "Could not push." }
    gh release create $tag dist/PalworldMods.zip --title $tag --target (git rev-parse HEAD) --generate-notes
    if ($LASTEXITCODE) { throw "Could not publish $tag." }
}
