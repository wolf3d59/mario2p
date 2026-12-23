# How the ACE delivery works

## The front half: threecreepio's smb1j-ace-tc

See [his repository](https://github.com/threecreepio/smb1j-ace-tc) for the real explanation. In
short:

- **The trigger.** In the FDS game a known glitch sequence writes `08` over `$9C9D`, inside
  `PowerUpObjHandler`. That turns `LDA PowerUpType` into `PHP`, which unbalances the stack the
  next time a moving power-up is processed. From that state (with `$07FC` = `01`, as his setup
  requires), the game ends up executing the bytes it reads from the controllers.
  - His movies start **after** this point: you set `$9C9D` = `08` and `$07FC` = `01` yourself
    (`lua/bizhawk-ace-pokes.lua`).
  - His `initial_setup.fm2` then plays to the moment a mushroom is moving.
- **Building the trampoline.** His inputs are pairs of (instruction, operand) bytes on the two pads,
  one pair per frame. They first clear a few leftover bytes. Then they build a 20-byte trampoline
  at `$5B` one bit at a time (`INC` sets bit 0, `ASL` shifts) and `JSR` to it:

  ```
  loop: jsr VINTWAIT        ; BIOS: wait for the next frame
        jsr READPADS        ; BIOS: read both pads into $F5/$F6
        ldx $75 / lda $F5 / sta $0301,x / inc $75
        bne loop
        jmp $0301
  ```

That's 1153 setup frames plus 226 trampoline-building frames.

## The back half: ours

**1. Second stage, 255 frames.** The trampoline copies pad 1, one byte per frame, into
`$0301-$03FF`. That's our `src/loader.s` (82 bytes of code, then `NOP` padding).

**2. One pad frame.** The trampoline's index starts at 0 and loops until it wraps to 0, so it
reads **256** bytes, not 255. The extra byte lands at `$0400` and is ignored. His volleyball
payload pads this frame too.

**3. The patch stream, 537 frames for `dual`.** The second stage then reads two bytes per frame,
pad 1 then pad 2, as records:

```
addr_lo, addr_hi, len, <len bytes>     (repeated)
00 00                                   end
```

`tools/mario2p.py` merges patch sites that touch. The stream is 1,073 bytes. The screen is off while it runs.

**4. Restart.** The second stage writes `A5` back to `$9C9D`, which repairs the trigger byte, clears
`$07FC` ("game beaten": left set, it would start the hard second quest), and jumps through `$FFFC`. The BIOS reset sees the warm-boot flag, skips loading the disk, and
enters the game's reset at `$6000`. The patch survives:
- `$6000-$DFFF` is RAM the reset doesn't reload;
- the game's `InitializeMemory` never clears `$0160-$01FF`;
- the second stage reset the stack pointer to `$FF`, so nothing it pushed landed in
  `$0160-$01DF`.

The title comes back with co-op installed.

## Input format details

- Pads are written in fm2 order `RLDUTSBA`: bit 0 = Right … bit 7 = A, as the FDS BIOS reads
  them.
- Many frames press Left+Right or Up+Down together. Real D-pads can't do that, and some emulators
  filter it out:
  - BizHawk passes them.
  - Mesen's keyboard and gamepad path drops them, but its Lua `setInput` doesn't.
  - Mesen's libretro core drops them.
- Pad 2 uses Start and Select. The original Famicom's second controller has neither, so on real
  hardware this would need an expansion-port pad.
