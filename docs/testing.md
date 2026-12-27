# Testing

All testing was done in emulators, driven from Python with a headless harness (not included here)
around the Mesen libretro core and a desktop build of Mesen 0.9.9. Two bots play the pads. On a
death, they rewind a couple of seconds and try again.

## Gameplay (`dual`, with spot checks of `flicker`)

| Area | Result |
|---|---|
| Movement, scroll lock, shared death, game over | works |
| Pipes, side pipes, 1-2 intro, vines into coin heaven | both players arrive together |
| Castles: firebars, Bowser, axe, victory, next world | bots played 1-4 → 2-1 |
| Mushroom, fire flower | only the player who touched it changes |
| Fireballs | 12 of 12 for each player (original game: 12 of 12) |
| Water (2-2) | both swim and progress |
| Lifts: 1-3 vertical, 3-3 horizontal, 4-3 balance, 4-2 up, 7-4 drop | both ride; jumps 10/10, 16/16, 8/10, 8/9 + 7/7 (original: 10/10, 12/12, –, 9/9) |
| **The whole game** | two simulated players finish all 32 levels in one run, controller input only, no deaths: 77,049 frames, Luigi about 28 px behind Mario; confirmed frame by frame in Mesen |
| Late frames, 71,000 frames replayed from a full run | disk 2.4% before, 0.2% now; cartridge 7.8% before, 0.1% now (original: 0%) |
| Cartridge in Mesen at the lifts of 1-2; 4-3 and 6-3 | late 42% and 38% before, 0.6% and 0.1% now |
| Cartridge in FCEUX 2.6.5, random play in 1-2, 2-1, 3-2, 4-3, 5-4, 6-3 | no late frame, status bar steady |
| Sideways lifts, both standing still on 15 of them | carried exactly (before: slid up to 62 px) |
| Fire bars, random play in the castles | cartridge: 795 of 795 hits on the brother touching the bar (before: 211 of 950); disk: 681 of 681 (before: 164 of 728) |
| Cartridge, Mesen against the simulator: every level, random play with pauses | in step for 48,000 frames each: easy, hard, and easy on the European game |
| Not tested | warp zones; small castle elevators (`$2B`/`$2C`) |

## Delivery

| Check | Result |
|---|---|
| `tools/mario2p.py movie` against threecreepio's `make_tas.js` with the same payload | byte-identical `.fm2` |
| `scripts/build.sh` from source against the prebuilt `dist/` | identical |
| Libretro Mesen (an earlier build): the stand-in trigger, then the movie's last 793 frames through the pads | all sites correct after the warm reset, `$9C9D` = `A5`, title clean, bots play 1-1 → 1-2 |
| Desktop Mesen 0.9.9: `lua/mesen-ace-standin-dual.lua` | game reset to the title with the patch in place, then a co-op game started |
| Desktop Mesen 0.9.9: `lua/coop-install-dual.lua` | patch written on the title, then a normal game |
| BizHawk 2.11.1: `movies/mario2p-ace.bk2` from power-on, inputs only | patch in memory at the end (one byte differs, `$6350`, an operand the patch rewrites every frame), then Start: Mario on pad 1, Luigi on pad 2 |
| The full movie with the real trigger, in Mesen | **not reproduced** (it fires, but the trampoline is never built); use BizHawk 2.11.1 |
| Mesen 2 | scripts written for its API (`nesMemory`, `setInput(input, port)`) but not run there |

The libretro Mesen core filters opposing directions with no option to turn that off. The tests
used a local one-line change that sets Mesen's `AllowInvalidInput` flag.
