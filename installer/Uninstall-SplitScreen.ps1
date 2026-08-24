# Restores the original projectpitt.pck saved before the split-screen mod was
# installed. This puts the game back exactly as it was.

$ErrorActionPreference = 'Stop'

$ModRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$Backup = Join-Path $ModRoot 'backup\projectpitt.pck.orig'
$WorkDir = Join-Path $ModRoot 'work'

function Fail($m) { Write-Host ''; Write-Host "ERROR: $m" -ForegroundColor Red; exit 1 }

Write-Host ''
Write-Host 'Project P.I.T.T - Split-Screen Uninstaller' -ForegroundColor White
Write-Host '------------------------------------------'

$GameDir = $null
foreach ($cand in @((Split-Path -Parent $ModRoot), $ModRoot)) {
    if ($cand -and (Test-Path (Join-Path $cand 'projectpitt.pck'))) { $GameDir = $cand; break }
}
if (-not $GameDir) { Fail 'Could not find projectpitt.pck next to this folder.' }

Get-Process -Name 'projectpitt' -ErrorAction SilentlyContinue | ForEach-Object {
    Fail 'Project P.I.T.T is running. Close the game and run this again.'
}

if (-not (Test-Path $Backup)) {
    Fail @"
No backup found, so there is nothing to restore.

If the game is misbehaving, use Steam's "Verify integrity of game files" to
get a clean copy.
"@
}

$LivePck = Join-Path $GameDir 'projectpitt.pck'
Write-Host ''
Write-Host "Restoring the original game data..."

Copy-Item $Backup $LivePck -Force
Remove-Item $Backup -Force
Remove-Item (Split-Path -Parent $Backup) -Force -ErrorAction SilentlyContinue
if (Test-Path $WorkDir) { Remove-Item $WorkDir -Recurse -Force }

Write-Host ''
Write-Host 'Split-screen removed. The game is back to normal.' -ForegroundColor Green
Write-Host ''
Write-Host '  You can delete the ProjectPITT-SplitScreen-Mod folder and the two'
Write-Host '  BAT files if you no longer want them.'
Write-Host ''
