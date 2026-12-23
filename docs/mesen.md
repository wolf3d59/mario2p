# Mesen

Works with Mesen 2.x and Mesen 0.9.9. The scripts detect which one they are in.

## Setup

1. Put the FDS BIOS where Mesen asks for it the first time you open a `.fds`.
2. Open *Super Mario Brothers (Japan).fds*. Check it first with
   `python3 tools/mario2p.py verify <file>`.
3. Input settings: connect a standard controller on port 1 and port 2. Map them to two gamepads,
   or to two sets of keys.

## Play co-op (no ACE)

1. Debug → Script Window → Open → `lua/coop-install-dual.lua` → Run (the ▶ button).
2. Wait for "Luigi is in: press Start" on the title.
3. Press Start. Pad 1 is Mario and pad 2 is Luigi; only pad 1's Start pauses.

The patch lives in RAM, so it survives Reset but not power-off or reloading the disk. Run the
script again in that case. Save states made after installing keep it.
`coop-install-flicker.lua` is the smaller build, with the players drawn on alternate frames.

## Watch the ACE delivery in Mesen

threecreepio's trigger depends on BizHawk's exact timing and does not fire in Mesen. So
`lua/mesen-ace-standin-dual.lua` stands in for the trigger and then sends the real second stage
and patch through the controllers, frame for frame as the movie does:

1. Open the disk and start a normal 1-player game.
2. Run the script. About a second into the level, it:
   - sets the trigger state (`$9C9D` = `08`, `$07FC` = `01`);
   - writes threecreepio's 20-byte trampoline to `$5B`;
   - sends one NMI into the trampoline (the game's NMI vector `$DFFA` is in RAM).
3. Don't touch the controllers. You'll see a frozen screen for about 4 s while the second stage
   loads, then a black screen for about 9 s while the patch streams in, then the title.
4. Press Start: co-op.

The script presses its buttons with `emu.setInput`, which isn't affected by Mesen's filter on
opposing directions. If your keyboard or gamepad interferes, enable "allow invalid input"
(opposite directions) in Mesen's input options, or just don't press anything while it runs.

## Notes

- Mesen 0.9.9 save states (`.mst`) can't be loaded by Mesen 2, and vice versa.
- Headless testing of the desktop core needs the FDS auto-insert option and standard controllers
  set. The GUI sets both for you.
