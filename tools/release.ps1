# Builds dist\PalworldMods.zip from the last commit. With -Publish, also puts it on GitHub as a release.
param([switch]$Publish)
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot)
if (git status --porcelain) { throw "Commit your changes first." }
if ((Get-Content stash\mod\Scripts\version.lua -Raw) -notmatch 'return "(\d+\.\d+\.\d+)"') { throw "version.lua has no version." }
$tag = "v$($Matches[1])"
New-Item -ItemType Directory -Force dist | Out-Null
git archive -o dist/PalworldMods.zip HEAD README.md install.cmd stash/README.md stash/install.cmd stash/mod stash/tools travel/README.md travel/install.cmd travel/mod travel/tools
if ($LASTEXITCODE) { throw "Could not build the zip." }
Write-Host "Built dist\PalworldMods.zip for $tag"
if ($Publish) {
    git push
    if ($LASTEXITCODE) { throw "Could not push." }
    gh release create $tag dist/PalworldMods.zip --title $tag --target (git rev-parse HEAD) --generate-notes
    if ($LASTEXITCODE) { throw "Could not publish $tag." }
}
