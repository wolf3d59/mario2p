# mario2p build for Windows (PowerShell 5+).
#   powershell -ExecutionPolicy Bypass -File scripts\build.ps1 [-Disk "C:\path\Super Mario Brothers (Japan).fds"]
# 1. If cc65 (ca65/ld65) is on PATH or in $env:CC65, reassemble src\ into dist\. Otherwise use the prebuilt dist\.
# 2. Regenerate the Lua scripts and write the ACE input movies to out\.
# 3. If you give -Disk, check it is the expected disk.
# Needs Python 3 (https://www.python.org/downloads/ or: winget install Python.Python.3.12).
# cc65 for Windows: https://cc65.github.io
param([string]$Disk = "")
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

$py = $null
foreach ($c in @("py", "python3", "python")) {
  if (Get-Command $c -ErrorAction SilentlyContinue) { $py = $c; break }
}
if (-not $py) { Write-Error "Python 3 is required: https://www.python.org/downloads/"; exit 1 }
$pyArgs = @(); if ($py -eq "py") { $pyArgs = @("-3") }
function Py { & $py @pyArgs @args; if ($LASTEXITCODE) { throw "python failed: $args" } }

$as = $null; $ld = $null
if ($env:CC65) { $as = Join-Path $env:CC65 "ca65.exe"; $ld = Join-Path $env:CC65 "ld65.exe" }
elseif (Get-Command ca65 -ErrorAction SilentlyContinue) { $as = "ca65"; $ld = "ld65" }

New-Item -ItemType Directory -Force build, out | Out-Null
if ($as) {
  Write-Host "== assembling with $as"
  # dual = hard (the default). medium and easy are the same build with another rule for a lost life.
  foreach ($v in @("dual", "flicker", "medium", "easy")) {
    $d = if ($v -eq "flicker") { 0 } else { 1 }
    $m = if ($v -eq "medium") { 1 } elseif ($v -eq "easy") { 2 } else { 0 }
    Remove-Item "build\$v.*" -ErrorAction SilentlyContinue
    & $as -D "DUALDRAW=$d" -D "MODE=$m" -I src src\coop.s -o "build\$v.o"; if ($LASTEXITCODE) { throw "ca65 failed" }
    & $ld -C src\coop.cfg "build\$v.o" -o "build\$v" -m "build\$v.map"; if ($LASTEXITCODE) { throw "ld65 failed" }
    Py tools\mario2p.py pack $v "build\$v"
  }
  foreach ($v in @("hard", "medium", "easy")) {      # the cartridge builds
    $m = if ($v -eq "medium") { 1 } elseif ($v -eq "easy") { 2 } else { 0 }
    Remove-Item "build\nes-$v.*" -ErrorAction SilentlyContinue
    & $as -D "DUALDRAW=1" -D "MODE=$m" -D "NES=1" -I src src\coop.s -o "build\nes-$v.o"; if ($LASTEXITCODE) { throw "ca65 failed" }
    & $ld -C src\coop-nes.cfg "build\nes-$v.o" -o "build\nes-$v" -m "build\nes-$v.map"; if ($LASTEXITCODE) { throw "ld65 failed" }
    Py tools\mario2p.py pack "nes-$v" "build\nes-$v"
    Remove-Item "build\pal-$v.*" -ErrorAction SilentlyContinue
    & $as -D "DUALDRAW=1" -D "MODE=$m" -D "NES=1" -D "PAL=1" -I src src\coop.s -o "build\pal-$v.o"; if ($LASTEXITCODE) { throw "ca65 failed" }
    & $ld -C src\coop-pal.cfg "build\pal-$v.o" -o "build\pal-$v" -m "build\pal-$v.map"; if ($LASTEXITCODE) { throw "ld65 failed" }
    Py tools\mario2p.py pack "pal-$v" "build\pal-$v"
  }
  & $as src\loader.s -o build\loader.o; if ($LASTEXITCODE) { throw "ca65 failed" }
  & $ld -C src\loader.cfg build\loader.o -o dist\loader.bin; if ($LASTEXITCODE) { throw "ld65 failed" }
} else {
  Write-Host "== cc65 not found: using the prebuilt dist\ (install cc65 to rebuild from source)"
}
Write-Host "== Lua scripts"
Py tools\mario2p.py lua
Py tools\mario2p.py web
Write-Host "== input movies"
foreach ($v in @("dual", "flicker")) { Py tools\mario2p.py movie -v $v -o "out\mario2p-$v.fm2" }
& $py @pyArgs tools\mario2p.py inputs -v dual | Out-File -Encoding utf8 out\mario2p-dual-inputs.txt
Write-Host "wrote out\mario2p-dual-inputs.txt (our part of the button sequence, one line per frame)"
if ($Disk) { Write-Host "== disk check"; & $py @pyArgs tools\mario2p.py verify $Disk }
