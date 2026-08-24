# Project P.I.T.T - Local Split-Screen Co-op installer
#
# Patches your own installed copy of the game. Nothing here contains game
# content: the mod is built on your machine from the files you already have.
#
# The original projectpitt.pck is backed up before anything is replaced, and
# UNINSTALL-SPLITSCREEN.bat restores it exactly.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$ModRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$ToolsDir = Join-Path $ModRoot 'tools'
$BackupDir = Join-Path $ModRoot 'backup'
$WorkDir = Join-Path $ModRoot 'work'
$Backup = Join-Path $BackupDir 'projectpitt.pck.orig'

function Say($m) { Write-Host $m }
function Step($m) { Write-Host ''; Write-Host "==> $m" -ForegroundColor Cyan }
function Ok($m) { Write-Host "    $m" -ForegroundColor Green }
function Fail($m) { Write-Host ''; Write-Host "ERROR: $m" -ForegroundColor Red; exit 1 }

function Count-Occurrences([string]$hay, [string]$needle) {
    $c = 0; $i = 0
    while (($i = $hay.IndexOf($needle, $i, [StringComparison]::Ordinal)) -ge 0) {
        $c++; $i += $needle.Length
    }
    return $c
}

Write-Host ''
Write-Host 'Project P.I.T.T - Local Split-Screen Co-op' -ForegroundColor White
Write-Host '------------------------------------------'

# ---------------------------------------------------------------- find things

$GameDir = $null
foreach ($cand in @((Split-Path -Parent $ModRoot), $ModRoot)) {
    if ($cand -and (Test-Path (Join-Path $cand 'projectpitt.pck'))) { $GameDir = $cand; break }
}
if (-not $GameDir) {
    Fail @"
Could not find projectpitt.pck.

Extract this ZIP directly into your Project P.I.T.T folder, so that
INSTALL-SPLITSCREEN.bat sits next to projectpitt.exe, then run it again.
"@
}

$LivePck = Join-Path $GameDir 'projectpitt.pck'
Say "Game folder: $GameDir"

Get-Process -Name 'projectpitt' -ErrorAction SilentlyContinue | ForEach-Object {
    Fail 'Project P.I.T.T is running. Close the game and run this again.'
}

$manifestPath = Join-Path $ModRoot 'patches.json'
if (-not (Test-Path $manifestPath)) { Fail "patches.json is missing from $ModRoot" }
$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json

# Re-installing patches the pristine backup, never an already-patched PCK.
if (Test-Path $Backup) {
    Ok 'Existing backup found; rebuilding from the original PCK.'
    $SourcePck = $Backup
} else {
    $SourcePck = $LivePck
}

# ------------------------------------------------------------------ get tools

$Gdre = Join-Path $ToolsDir 'GDRETools\gdre_tools.exe'

if (-not (Test-Path $Gdre)) {
    Step "Downloading GDRE Tools $($manifest.gdre_version) (first run only, ~42 MB)"
    New-Item -ItemType Directory -Force -Path $ToolsDir | Out-Null
    $zip = Join-Path $ToolsDir 'gdre.zip'
    try {
        Invoke-WebRequest -Uri $manifest.gdre_url -OutFile $zip
    } catch {
        Fail "Download failed: $($_.Exception.Message)`nCheck your internet connection and try again."
    }
    # Extract the whole distribution; the EXE needs the files beside it.
    Expand-Archive -Path $zip -DestinationPath (Join-Path $ToolsDir 'GDRETools') -Force
    Remove-Item $zip -Force
    if (-not (Test-Path $Gdre)) { Fail 'GDRE Tools did not extract as expected.' }
    Ok 'ready'
}

# GDRE returns a non-zero exit code even on success, and writes progress to
# stderr, so its exit code is not a usable signal. Every call below is checked
# by verifying the files it was supposed to produce instead.
function Invoke-Gdre([string[]]$GdreArgs) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = & $Gdre --headless @GdreArgs 2>&1 | Out-String
    $ErrorActionPreference = $prev
    return $out
}

function Show-Tail([string]$text, [int]$n = 15) {
    ($text -split "`n" | Where-Object { $_.Trim() } | Select-Object -Last $n) |
        ForEach-Object { Write-Host "  | $($_.TrimEnd())" }
}

# ------------------------------------------------------------------- rebuild

if (Test-Path $WorkDir) { Remove-Item $WorkDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
$Recovered = Join-Path $WorkDir 'recovered'
$Patched = Join-Path $WorkDir 'patched'
New-Item -ItemType Directory -Force -Path $Patched | Out-Null

Step 'Reading your copy of the game (this takes a minute)'
$out = Invoke-Gdre @("--recover=$SourcePck", "--output=$Recovered")
if (-not (Test-Path (Join-Path $Recovered 'scripts\player_controller.gd'))) {
    Show-Tail $out
    Fail 'Could not read the game scripts. Is this the expected version of the game?'
}
Ok 'done'

Step 'Applying split-screen patches'
$compileList = @()

foreach ($file in $manifest.files) {
    $src = Join-Path $Recovered ($file.path -replace '/', '\')
    if (-not (Test-Path $src)) { Fail "Game file not found: $($file.path)" }

    $text = [IO.File]::ReadAllText($src) -replace "`r`n", "`n"

    foreach ($op in $file.ops) {
        if ($op.PSObject.Properties.Name -contains 'append') {
            $text = $text.TrimEnd("`n") + "`n" + $op.append
            continue
        }
        $found = Count-Occurrences $text $op.find
        if ($found -ne $op.count) {
            Fail @"
This game version does not match the mod.

  In $($file.path): expected $($op.count) match(es), found $found.

The game has probably been updated since this mod release. Check for a newer
version of the mod. Nothing has been changed.
"@
        }
        $text = $text.Replace($op.find, $op.replace)
    }

    $leaf = Split-Path -Leaf $file.path
    $dst = Join-Path $Patched $leaf
    [IO.File]::WriteAllText($dst, $text)
    $compileList += , @($dst, $file.dest)
    Ok $file.path
}

foreach ($s in $manifest.new_scripts) {
    $from = Join-Path $ModRoot ('mod\' + $s.src)
    if (-not (Test-Path $from)) { Fail "Mod file missing: $($s.src)" }
    $to = Join-Path $Patched $s.src
    Copy-Item $from $to -Force
    $compileList += , @($to, $s.dest)
    Ok "mod/$($s.src)"
}

Step 'Compiling'
$args = @()
foreach ($pair in $compileList) { $args += "--compile=$($pair[0])" }
$args += "--bytecode=$($manifest.bytecode)"
$args += "--output=$Patched"
$out = Invoke-Gdre $args
foreach ($pair in $compileList) {
    $gdc = [IO.Path]::ChangeExtension($pair[0], '.gdc')
    if (-not (Test-Path $gdc)) {
        Show-Tail $out
        Fail "Compile did not produce $(Split-Path -Leaf $gdc)."
    }
}
Ok 'ok'

# Remaps let load("res://.../foo.gd") resolve to the compiled foo.gdc.
$patchArgs = @("--pck-patch=$SourcePck")
foreach ($pair in $compileList) {
    $gdc = [IO.Path]::ChangeExtension($pair[0], '.gdc')
    $patchArgs += "--patch-file=$gdc=$($pair[1])"
}
foreach ($s in $manifest.new_scripts) {
    $rm = Join-Path $Patched ($s.src -replace '\.gd$', '.gd.remap')
    [IO.File]::WriteAllText($rm, "[remap]`n`npath=`"$($s.remap_target)`"`n")
    $patchArgs += "--patch-file=$rm=$($s.remap)"
}

Step 'Building the patched game data'
$NewPck = Join-Path $WorkDir 'projectpitt.pck'
$patchArgs += "--output=$NewPck"
$out = Invoke-Gdre $patchArgs
if (-not (Test-Path $NewPck)) {
    Show-Tail $out
    Fail 'Patched game data was not produced.'
}
$sz = (Get-Item $NewPck).Length
if ($sz -lt 1MB) { Fail 'Patched PCK looks too small; refusing to install it.' }
Ok ('{0:N0} MB' -f ($sz / 1MB))

# ------------------------------------------------------------------- install

Step 'Installing'
if (-not (Test-Path $Backup)) {
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
    Copy-Item $LivePck $Backup -Force
    Ok 'Original PCK backed up.'
}

Copy-Item $NewPck $LivePck -Force
Remove-Item $WorkDir -Recurse -Force
Ok 'Installed.'

Write-Host ''
Write-Host 'Split-screen installed.' -ForegroundColor Green
Write-Host ''
Write-Host '  Start the game normally. The screen splits when the level loads.'
Write-Host '  F8  toggle split-screen      F10  swap sides'
Write-Host ''
Write-Host '  Plug controllers in before starting a game.'
Write-Host '  Controls and known limitations: ProjectPITT-SplitScreen-Mod\README.txt'
Write-Host ''
Write-Host '  To revert, run UNINSTALL-SPLITSCREEN.bat'
Write-Host ''
