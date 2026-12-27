# How co-op works

The FDS game runs from RAM: the BIOS loads two 16 KB program files into `$6000-$DFFF`, and the
game never reloads them during play. That RAM is writable, so the game can be patched while it
runs, which ROM cartridges don't allow. Both delivery routes rely on this.

## One player object, two players

SMB1 has exactly one player object. Its state is spread over about 40 variables: position, speed,
state, size, power-up, collision bits and timers. The patch gives the game a second player by
keeping a **shadow copy** of all of them and running the player code twice per frame:

1. **Pass 1:** the game's own `GameRoutines` for the live player, then the large-lift collision
   check for that player (`Pass1` / `PlatLoop` in `src/coop.s`).
2. **Swap:** exchange live and shadow variables (`Exchange`, 41 values, shadow at
   `$013A-$0162`), swap the two pads, toggle `Live` (`$0163`).
3. **Pass 2:** `GameRoutines` for the other player, then the rest of `GameEngine` (enemies,
   items, lifts, scrolling) as normal. The enemy code sees whoever is live after the swap. That
   alternates every frame, so both players get hit, stomp, collect and ride.

Special engine states (`GameEngineSubroutine`):

- **Below 8** (level entrance, pipes, vines, flagpole, losing a life): no swap. The shadow
  becomes a copy of the live player (except size and fire), so both arrive together.
- **9, 10, 12** (grow, shrink, fire flower): only the player who touched the item runs. The
  original game freezes everything else during these too.
- **11** (death): both play it, and both lose the life.

The camera can't scroll while the other player is within 24 px of the left edge. During the
flagpole slide it catches up instead (`ScrollCheck`). Luigi uses sprite palette 1 (`PlayerAttr`).

### Cartridge build (NES)

`-D NES=1` assembles the same source against `smb_nes.inc` and `coop-nes.cfg`: every site is the
same label and offset as in the disk game, at the cartridge's address. Three things differ.
- The program is ROM and has no room for the new code. The patched ROM is MMC3 (mapper 4) with 8 KB of
  RAM at `$6000`. The code is stored in the second 8 KB of CHR; `Boot` (called from `Start`) maps it,
  reads it through `$2007` into that RAM and maps the game's tiles again. With 4 KB to spare, the swap,
  the sprite clearing and a few of the game's busiest routines are unrolled there.
- The status bar split comes from MMC3's scanline interrupt (`Nmi`, `Irq`), where the disk version uses
  the disk timer. The game's own code waits for sprite 0, about 2,100 idle cycles in every long frame.
- `Live`, `Dead` and the shadow's size and power are the only variables at `$0160`.

A first cartridge build (until 2026-12-26) was CNROM, with the game's own sprite 0 wait. It was late on
7.7% of all frames in a full run and on almost half of them at the lifts of 1-2: the game skipped a beat
each time, so jumps came out uneven.

The first cartridge build was checked by replaying a full co-op run made on the disk version and comparing
RAM after every logic frame with the disk-version simulator (RAM that holds ROM addresses excepted).

### Difficulty (MODE)

`-D MODE=1` (medium) and `-D MODE=2` (easy) change what a lost life costs. `PlayerHole` ends every
death: a fall, or the death jump, takes the player off the bottom of the screen, and when the tune
has ended it sets `GameEngineSubroutine` to 6. That store now jumps to `Died`. If the other brother
is still in, `Died` sets `Dead`, brings his variables in (`Exchange`, `OtherLive`) and returns to
normal play. While `Dead` is set, `TwoPass` runs no second pass and copies the live player to the
shadow each frame, as the game's own sequences do. During the death jump (state `$0B`) only the
dying brother moves; the other waits. `Dead` is cleared by a scripted sequence (easy: any state
below 8; medium: state 5, the walk to the castle, and the end of a castle), and when the last
brother dies, which loses the life as before.

### Status bar on long frames

Two passes of player code sometimes take longer than one frame. NMI is off while the game logic
runs, so the next picture used to start with the playfield's scroll still set and the status bar
was drawn shifted for that frame. On the disk version the FDS timer now runs in repeat mode and gives a second
interrupt 91 cycles into the vertical blank. If the logic is still running then, it resets the
scroll for the status bar; the timer then gives the split again. Its handler sits where the last
two lines of the ending were ("PUSH BUTTON B" / "TO SELECT A WORLD"): they are no longer shown,
and world select itself still works. One long frame is covered, not two in a row.

Enemies drawn from Bowser's tiles: with two passes the game can queue a background column and
its attribute bytes in the same frame. Together they run past `VRAM_Buffer2` into
`BowserGfxFlag`. Each pass now starts with the flag clear.

### Luigi's colours

The game has one palette for the player, and Mario has it. Luigi is drawn with sprite palette 1,
the green enemies' palette. The four area palette tables are patched so that palette holds
Luigi's colours from the original game (`$30` white, `$27` skin, `$19` green), and he looks the
same in every area type.

Those are the green enemies' three colours in a different order, so:
- Piranha Plants, Lakitu, Hammer Brothers and Fire Flowers have their tiles redrawn to match (colour 1 becomes
  3, 2 becomes 1, 3 becomes 2). The Disk System keeps tiles in RAM. The second stage does this on
  the ACE route and the Lua installer does it in an emulator.
- Green Koopas, green Paratroopas and grey Cheep-Cheeps share tiles with their red kinds, so they
  can't be redrawn. They are given the red palette instead (`EnemyAttributeData`) and look like
  the red kinds. Fire Flowers are redrawn like the Piranha Plant.
- Bowser sets his own palette when he appears. It is left alone, so Luigi shows Bowser's colours
  while Bowser is on screen.

### Sprites

In `flicker`, the second player is drawn on alternate frames. In `dual`, sprite slots `$28-$47`
are reserved for the second player, and the game's sprite shuffler is retuned to match (`P_SHUF`,
`P_SHUFAMT`, `P_SPROFS`). The three shuffle amounts must add up to the pool size, `$B8`.

## Making it fast enough

Two players cost about 6,000 extra CPU cycles a frame, and the original game already peaks near
27,900 of the 29,780 available. At first, co-op dropped up to 20% of frames in busy levels. Four
changes won most of it back:

- **The status bar.** The original spins until sprite 0 is drawn, then changes the scroll below
  the status bar: about 1,600 idle cycles in a busy frame. The Famicom Disk System has a timer
  interrupt, so `Nmi` starts it and gets on with the game; `Irq` does the split when it's due.
- **The swap.** One tight loop per run of neighbouring variables: ~1,300 cycles instead of 2,100.
- **`BlockBufferCollision`** (what tile is here?), called about 18 times a frame with two players,
  is ~30 cycles shorter per call.
- **Clearing the sprites** takes half as long.

A second round (2026-12-26) added **`GetOffScreenBitsSet`** (which edges of the screen is this object
past?): a table lookup in place of its loops, for every object, both brothers included. Replayed from 1,782
points of a full run, late frames went from 2.4% to 0.2% on the disk version and from 7.8% to 0.1% on the
cartridge. The worst levels are now 5-4 (disk 2.1%, cartridge 1.5%) and 6-4 (1.6%, 1.2%).

These change timing only: in a simulator, the versions before and after give identical memory from all 1,400
of those points that have no lift or fire bar on the screen (both had bugs, fixed in the same version).

## Where it hooks in

| Site | Address | Change |
|---|---|---|
| NMI routine | `$6087` | rewritten in place, same steps, timer IRQ for the split |
| IRQ vector | `$DFFE` | `Irq` |
| `MoveAllSpritesOffscreen` | `$6226` | faster version |
| title menu | `$624B` | rewritten without the attract demo and the 1P/2P choice |
| `DrawMushroomIcon` call | `$6749` | nothing to choose, so no cursor |
| `AutoPlayer` (victory walk) | `$63A4` | `VictoryDraw`: the partner walks behind (`dual`) |
| `GameCoreRoutine` | `$8EF2` | swap pads if Luigi is live, `jsr TwoPass` |
| `ScrollHandler` | `$8FA5` | `jsr ScrollCheck` |
| `RenderPlayerSub` | `$CFD5` | `jsr PlayerAttr` |
| `TransposePlayers` | `$728C` | `sec; rts`, its 1-player result; frees `$728E-$72B8` |
| `jsr DoNothing1` | `$70C9` | retargeted to `DoNothing2`; frees 5 more bytes |
| `CheckPlayerName` | `$6865` | `rts`; frees `$6866-$6886` |
| `ExecGameLoopback` | `$A094` | a wrong turn in a maze castle sends both players back |
| `XMovingPlatform`, `RightPlatform` | `$B617`, `$B64A` | `jsr HCarry`: a sideways lift also carries the other brother |
| `FirebarCollision` | `$AE4F` | the player's own X, not that of the sprite drawn last |
| `GetOffScreenBitsSet` | `$D1C4` | faster, same results |
| `PlayerEnemyCollision` | `$B85A` | drop the every-other-frame check |
| `PlayerHammerCollision` | `$B7CB` | same |
| `ProcFireball_Bubble` | `$9632` | a player without fire skips only the throw, not fireball movement |
| `JumpspringHandler` | `$98F3` | springboards: "A is down" instead of "A was just pressed" |
| `BlockBufferCollision` | `$C3F5` | faster, same results |
| `dual` only | `$61CF`, `$70AB`, `$6FC2` | sprite shuffler for the reserved slots |

## Where the new code lives

The game has no free space, so the code goes where co-op makes the original's code pointless, plus
a stretch of the stack page the game never reaches.

| Area | Bytes | Was |
|---|---|---|
| `$0160-$01DF` | 128 | stack page; play never goes below `$01E3`, and `InitializeMemory` never clears it |
| `$624B-$6390` | 326 | the title menu, its 1P/2P choice and the attract demo |
| `$6229-$6236` | 14 | the old sprite-clearing loop |
| `$728E-$72B8` | 43 | `TransposePlayers`, `DoNothing1` |
| `$6866-$6886` | 33 | `CheckPlayerName` |
| `$6D6E-$6D81` | 20 | "THANK YOU LUIGI!" text |
| `$679E-$67A5` | 8 | "MARIO" prefix of the 2-player TIME UP text |
| `$C397-$C3A0` | 10 | code the original never calls |
| `$D1C4-$D285` | 194 | the original `GetOffScreenBitsSet` and its helpers; the faster one is shorter, so `HCarry` fits too |

## Bugs worth knowing about (all fixed)

- **Mario was immune to everything.** `PlayerEnemyCollision` and `PlayerHammerCollision` return
  on odd frames, and the two players alternate in step with the frame counter. So Mario's turn
  always fell on the skipped frame. The parity checks are gone.
- **Jumps were cut short.** `GameEngine` only updates `PreviousA_B_Buttons` for the pass-2
  player. After pass 1 the patch copies the **A** bit only (`SavePrevA`). Copying B too would lose
  fireballs, because B's press is only checked in `GameEngine`.
- **Flagpole hang.** A partner holding the camera back left the leader grabbing the pole at the
  right screen edge, and the edge clamp pushed them back onto it every frame. Now the camera
  catches up during the slide.
- **Fireballs at half speed** when the `GameEngine` player had no fire.
- **Lifts:**
  - Horizontal lifts carried each player at half speed. Doubling the step was not enough: these lifts move on
    some frames and not on others, so one brother could get every step and the other none, and they slid up to
    60 px. Now the lift moves both on the same frame (`HCarry`).
  - On descending lifts, the pass-1 player was "falling" every other frame and lost jumps. Fixed
    by running the game's own lift check for that player, with the enemy position slot and the
    lift's box refreshed first.
  - The player is placed 2 px into the lift, because their position is one lift-step old on
    alternate checks.
- **Fire bars hit the wrong brother.** The hit test reads the player's X from the sprite table, which still
  held the brother drawn last. A bar touching one brother could kill the other, far away, with the first
  one next. In a test with both near the bars, 4 of 5 of its hits were on a brother who wasn't touching it.
- **Springboards** only gave the high bounce if A was pressed on one of the player's own frames, so
  it failed half the time.
- **Wrong turns in the maze castles** sent back only one of the two, a thousand pixels apart.
- **Scrolling** used the other player's last screen position.
- **The victory walk** left Luigi frozen in mid-air. Now he walks to Toad or the princess too.
