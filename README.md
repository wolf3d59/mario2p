# mario2p: simultaneous 2-player co-op for Super Mario Bros. (Famicom Disk System)

Mario and Luigi on screen at the same time, in the original *Super Mario Brothers* (Japan) FDS
release. Each player has a controller and their own size and fire power. Neither can scroll the
other off the screen, and if either dies, both lose the life.

The patch is 1,052 bytes of 6502 code and data at 40 places in the game's RAM. It can go in two
ways:

- **With arbitrary code execution (ACE), using only controller input.** This builds on
  **[threecreepio/smb1j-ace-tc](https://github.com/threecreepio/smb1j-ace-tc)**, which turns the
  SMB1 FDS ACE into "controller input in, code out". threecreepio did the hard part. This
  project adds a second stage for his loader that streams our patch in through the controllers,
  then restarts the game at the title with co-op installed.
- **Without ACE:** a Lua script writes the same patch in Mesen, for when you just want to play.

This repository has no game images, BIOS files or emulators. You need your own copy of
*Super Mario Brothers (Japan).fds* (SHA-1 `383ad8e3890a95de9595f0a6087648f51177da13`, headerless)
and the FDS BIOS.

## Quick start: play co-op in Mesen

1. Install [Mesen](https://www.mesen.ca/) (2.x, or 0.9.9). Set the FDS BIOS and open your `.fds`.
2. Give Player 1 and Player 2 a controller each in the input settings.
3. Open `lua/coop-install-dual.lua`: Debug → Script Window → Open → Run.

### A disk image that starts in co-op

```
python3 tools/mario2p.py fds "Super Mario Brothers (Japan).fds" -v hard -o mario2p-hard.fds
```

writes a patched copy of your own disk image: the patch is in the disk's files, so the game starts in
co-op in any emulator with Disk System support (you still need the BIOS), with no script and no ACE.
`-v` is `hard`, `medium`, `easy` or `flicker`; `--ips out.ips` also writes an IPS patch. The image is
checked by SHA-1. The code for `$0160-$01DF` is added as a fifth file with a short stub at `$0700`;
the reset vector points at the stub, which copies the code into place, puts the game's own reset
address back and starts the game.

### Cartridge version (NES)

The patch also builds for the cartridge game: *Super Mario Bros. (Japan, USA)* / *(World)*, and
*(Europe)*. There is no script for it: the tool writes a patched copy of your own ROM, which runs in any emulator, on
handhelds and on flash carts.

```
python3 tools/mario2p.py nes "Super Mario Bros. (World).nes" -v hard -o mario2p-hard.nes
```

The same thing in a browser, with nothing to install, for the cartridge ROM and for the disk image:
open `web/index.html` (also at https://wolf3d59.github.io/mario2p/, served from the `gh-pages` branch),
choose your file and download the patched one or an IPS patch. The file is read in the browser and not uploaded.

`-v` is `hard`, `medium` or `easy` (see Difficulty). `--ips out.ips` also writes an IPS patch from
your ROM to the patched one. The tool finds the
game in the file by its contents, so a missing or odd header, a trainer, doubled banks or bytes at the end do
not matter. It knows the two official programs and one modified copy that circulates (world select), whose
changes it undoes; any other modified copy is patched with a warning if at least 90 of its 128 blocks match.

Differences from the disk version:
- The patched ROM is mapper 3 (CNROM) with a second 8 KB graphics bank, in place of mapper 0. The
  cartridge's program is ROM, so the 128 bytes of code the disk version keeps in RAM at `$0160` are
  stored at the start of that bank and copied to RAM at reset.
- The game's own frame routine and sprite 0 split stay (the cartridge has no timer interrupt). On a
  frame where the game logic runs long, the status bar is drawn shifted for that frame.
- No ACE route. Luigi's colours, the three difficulties and world select (hard) are the same.
- The European game has the same code at every place the patch touches, some of it at other addresses. Its
  builds use `smb_pal.inc` and `coop-pal.cfg`; the patched header says PAL, and it runs at 50 frames a second.

The browser page also plays a cartridge ROM in place, two players: drop the file and press Play. The player
(`web/player.js`) loads the Mesen emulator from https://fireflyk64.github.io/fsub/nes/; no emulator is in this
repository.

### Difficulty

Three scripts differ only in what a lost life costs. Use one per session; to change, reload the disk first.

| script | when a brother dies |
|---|---|
| `lua/coop-install-hard.lua` | both start the level again (the same patch as `coop-install-dual.lua`, and the one the ACE route delivers) |
| `lua/coop-install-medium.lua` | he sits out and the other plays on alone; both are back when the level is cleared |
| `lua/coop-install-easy.lua` | the same, and he is also back after the next pipe or vine |

In medium and easy, the life is lost only when the brother left alone dies too. These two builds
have no world select on the title screen (B, after the game has been beaten): its room holds the new code.
4. When "Luigi is in" shows on the title, press Start. Pad 1 is Mario and pad 2 is Luigi.

More, including the ACE route in Mesen: [docs/mesen.md](docs/mesen.md).

## The ACE route (BizHawk)

threecreepio's movies start **after** the ACE trigger. As his README says, you set `$9C9D` = `08`
and `$07FC` = `01` yourself; the trigger's setup isn't part of his repo. With that state in place,
these inputs install co-op:

```sh
scripts/build.sh            # Linux / macOS (Windows: scripts\build.ps1)
# -> out/mario2p-dual.fm2: his setup inputs + his trampoline-building inputs + our stage and stream
```

1. In BizHawk (threecreepio used 2.11.1), load your disk and open `lua/bizhawk-ace-pokes.lua` in
   the Lua Console. It sets the two bytes as soon as the game is loaded.
2. Play or import `out/mario2p-dual.fm2`.
3. After the trigger you'll see a frozen, garbled screen for about 4 s while his trampoline loads
   our 255-byte second stage. Then a black screen for about 9 s while the patch streams in. Then
   the title comes back. Press Start for co-op.

The whole movie is 2172 frames (about 36 s). Our part is the last 793 frames: run
`python3 tools/mario2p.py inputs` for a frame-by-frame list.

The whole game has been finished by two (simulated) players in one run, with controller input only:
all 32 levels, no deaths, both with the princess at the end. See [docs/testing.md](docs/testing.md).

Status of the delivery: the second stage, stream and restart are verified in Mesen 0.9.9 and in a libretro build
of Mesen, with the controllers driving them. The trigger itself fires only with BizHawk's timing,
so the complete movie still needs a run in BizHawk. See [docs/testing.md](docs/testing.md).

## What's here

| Path | What |
|---|---|
| `src/coop.s`, `src/coop.cfg` | the co-op patch (ca65). `DUALDRAW=1` builds `dual` (both players drawn every frame), `0` builds `flicker` (smaller; players drawn on alternate frames) |
| `src/smb_fds.inc` | RAM names and FDS code addresses (names from the community SMB1 disassembly, matched against the FDS build) |
| `src/loader.s`, `src/loader.cfg` | the second stage (82 of the 255 bytes threecreepio's trampoline copies to `$0301`) |
| `dist/` | prebuilt outputs: `coop-<variant>.json` patch lists (`[address, hex]`), `loader.bin` |
| `lua/coop-install-*.lua` | install the patch without ACE (Mesen 0.9 / 2) |
| `lua/mesen-ace-standin-*.lua` | stand in for the trigger in Mesen, then deliver through the controllers like the movie |
| `lua/bizhawk-ace-pokes.lua` | the `$9C9D`/`$07FC` setup threecreepio's movies expect, for BizHawk |
| `tools/mario2p.py` | check your disk, write the `.fm2`, print the button sequence, regenerate the Lua (Python 3, standard library only) |
| `scripts/build.sh`, `scripts/build.ps1` | build everything on Linux/macOS or Windows. They use cc65 when installed, else the prebuilt `dist/` |
| `third_party/smb1j-ace-tc` | submodule: [threecreepio/smb1j-ace-tc](https://github.com/threecreepio/smb1j-ace-tc) at `e253ddb` |
| `docs/` | [how co-op works](docs/how-it-works.md), [how the ACE delivery works](docs/ace-delivery.md), [Mesen](docs/mesen.md), [testing](docs/testing.md) |

### Tools

```sh
python3 tools/mario2p.py verify "Super Mario Brothers (Japan).fds"  # right disk?
python3 tools/mario2p.py movie -v dual -o mario2p-dual.fm2           # full input movie
python3 tools/mario2p.py inputs              # our 793 frames: buttons per pad, hex, names
python3 tools/mario2p.py inputs --all --csv  # the whole movie as CSV
python3 tools/mario2p.py lua                 # regenerate lua/ from dist/
```

threecreepio's repository is a git submodule at `third_party/smb1j-ace-tc`, pinned to the commit
this was tested with (`e253ddb`). Clone with it:

```sh
git clone --recursive https://github.com/wolf3d59/mario2p
# or, in an existing clone:
git submodule update --init
```

`movie` reads his `initial_setup.fm2` from the submodule. Without the submodule, it downloads that
file from his repository at the same commit.

## Known limitations

- Star power and the flashing invincibility after a hit are shared by both players.
- Fire power recolours Mario's palette, so fire Luigi doesn't change colour, and Mario does when
  Luigi gets the flower.
- Only the player who was hit plays the death animation.
- The title's 1P/2P choice and the attract demo are gone (co-op is always on). Their space holds
  the new code.
- A high bounce on a springboard is slightly easier than in the original: holding A through the
  landing works too.
- The maze castles (4-4, 7-4) check only one player's position at each fork. If you split up, it
  may send both of you back.
- A few very busy moments still slow down: about 1% of frames, up to 4% in 6-4 (the original: none).
- Small castle elevators and warp zones haven't been tested.
- Doing the ACE by hand is still unsolved. threecreepio's trampoline-building inputs change every
  frame, so they need a TAS.

## Credits

- **threecreepio**, [smb1j-ace-tc](https://github.com/threecreepio/smb1j-ace-tc): the ACE setup,
  the controller-driven trampoline and the payload loader this builds on. `tools/mario2p.py`
  rebuilds his trampoline-building inputs following his `make_tas.js`. His repository is included as
  a submodule, and nothing of his is copied into this one.
- The SMB1 ACE discovery and TAS work it comes from (TASVideos submission 7167M and the people
  behind it).
- The community SMB1 disassembly (doppelganger and others), for names and structure.
