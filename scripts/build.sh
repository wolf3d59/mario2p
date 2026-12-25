#!/bin/sh
# mario2p build for Linux and macOS.
#   scripts/build.sh [path/to/Super Mario Brothers (Japan).fds]
# 1. If cc65 (ca65/ld65) is installed, reassemble src/ into dist/. Otherwise use the prebuilt dist/.
# 2. Regenerate the Lua scripts and write the ACE input movies to out/.
# 3. If you give a disk path, check it is the expected disk.
# Needs Python 3. cc65: https://cc65.github.io (apt install cc65 / brew install cc65).
set -e
cd "$(dirname "$0")/.."
PY=$(command -v python3 || command -v python || true)
[ -n "$PY" ] || { echo "Python 3 is required: https://www.python.org/downloads/"; exit 1; }
AS=$(command -v ca65 || true); LD=$(command -v ld65 || true)
if [ -n "$CC65" ]; then AS=$CC65/ca65; LD=$CC65/ld65; fi
mkdir -p build out
if [ -n "$AS" ] && [ -n "$LD" ]; then
  echo "== assembling with $AS"
  # dual = hard (the default). medium and easy are the same build with another rule for a lost life.
  for V in dual flicker medium easy; do
    D=1; M=0; [ "$V" = flicker ] && D=0; [ "$V" = medium ] && M=1; [ "$V" = easy ] && M=2
    rm -f build/$V.*
    "$AS" -D DUALDRAW=$D -D MODE=$M -I src src/coop.s -o build/$V.o
    "$LD" -C src/coop.cfg build/$V.o -o build/$V -m build/$V.map
    "$PY" tools/mario2p.py pack $V build/$V
  done
  for V in hard medium easy; do          # the cartridge builds: Japan/USA (nes) and Europe (pal)
    M=0; [ "$V" = medium ] && M=1; [ "$V" = easy ] && M=2
    rm -f build/nes-$V.* build/pal-$V.*
    "$AS" -D DUALDRAW=1 -D MODE=$M -D NES=1 -I src src/coop.s -o build/nes-$V.o
    "$LD" -C src/coop-nes.cfg build/nes-$V.o -o build/nes-$V -m build/nes-$V.map
    "$PY" tools/mario2p.py pack nes-$V build/nes-$V
    "$AS" -D DUALDRAW=1 -D MODE=$M -D NES=1 -D PAL=1 -I src src/coop.s -o build/pal-$V.o
    "$LD" -C src/coop-pal.cfg build/pal-$V.o -o build/pal-$V -m build/pal-$V.map
    "$PY" tools/mario2p.py pack pal-$V build/pal-$V
  done
  "$AS" src/loader.s -o build/loader.o
  "$LD" -C src/loader.cfg build/loader.o -o dist/loader.bin
else
  echo "== cc65 not found: using the prebuilt dist/ (install cc65 to rebuild from source)"
fi
echo "== Lua scripts"
"$PY" tools/mario2p.py lua
"$PY" tools/mario2p.py web
echo "== input movies"
for V in dual flicker; do "$PY" tools/mario2p.py movie -v $V -o out/mario2p-$V.fm2; done
"$PY" tools/mario2p.py inputs -v dual > out/mario2p-dual-inputs.txt
echo "wrote out/mario2p-dual-inputs.txt (our part of the button sequence, one line per frame)"
if [ -n "$1" ]; then echo "== disk check"; "$PY" tools/mario2p.py verify "$1"; fi
