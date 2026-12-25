#!/usr/bin/env python3
"""mario2p helper: check your disk image, build the ACE input movie, print the button sequence,
regenerate the Lua scripts. Standard-library Python 3.8+ only.

  python3 tools/mario2p.py verify "Super Mario Brothers (Japan).fds"
  python3 tools/mario2p.py movie  [-v dual|flicker] [-o mario2p-dual.fm2]
  python3 tools/mario2p.py inputs [-v dual] [--all] [--csv]
  python3 tools/mario2p.py lua
  python3 tools/mario2p.py pack <variant> <ld65-output-prefix>     (used by scripts/build.*)

The movie is threecreepio's smb1j-ace-tc movie with our payload: his setup inputs (from
initial_setup.fm2) and his trampoline-building inputs, then our second stage and patch stream.
"""
import argparse, hashlib, json, os, re, sys, urllib.request

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
DIST = os.path.join(ROOT, "dist")
LUA = os.path.join(ROOT, "lua")

# The disk this was built and tested against (headerless .fds; a 16-byte fwNES header is ignored).
DISK_SHA1 = "383ad8e3890a95de9595f0a6087648f51177da13"

# smb1j-ace-tc by threecreepio: https://github.com/threecreepio/smb1j-ace-tc
ACE_TC_COMMIT = "e253ddbb5fb9e95303305aeeee2dda7a152c9f9e"
ACE_TC_DIR = os.path.join(ROOT, "third_party", "smb1j-ace-tc")
ACE_TC_RAW = "https://raw.githubusercontent.com/threecreepio/smb1j-ace-tc/" + ACE_TC_COMMIT + "/"

BUTTONS = "RLDUTSBA"            # fm2 column order; bit 0 = Right ... bit 7 = A
NAMES = ["Right", "Left", "Down", "Up", "Start", "Select", "B", "A"]


# ---------------------------------------------------------------- disk check
def disk_sides(data):
    return data[16:] if data[:4] == b"FDS\x1a" else data

def cmd_verify(a):
    data = open(a.disk, "rb").read()
    h = hashlib.sha1(disk_sides(data)).hexdigest()
    ok = h == DISK_SHA1
    print(f"{a.disk}: SHA-1 {h} {'(matches)' if ok else '(DIFFERENT: expected ' + DISK_SHA1 + ')'}")
    if data[:4] == b"FDS\x1a":
        print("  has a 16-byte fwNES header (ignored for the check)")
    if not ok:
        print("  The patch addresses are for Super Mario Brothers (Japan), FDS. Another revision or a")
        print("  modified disk will not work, and save states won't load on it.")
    return 0 if ok else 1


# ---------------------------------------------------------------- patch and stream
def load_patch(variant):
    return json.load(open(os.path.join(DIST, f"coop-{variant}.json")))

def records(patch):
    """the byte stream the second stage reads: touching sites merged, runs split at 255 bytes"""
    runs = []
    for addr, hx in sorted(patch):
        b = bytes.fromhex(hx)
        if runs and runs[-1][0] + len(runs[-1][1]) == addr:
            runs[-1][1] += b
        else:
            runs.append([addr, bytearray(b)])
    out = []
    for addr, b in runs:
        for o in range(0, len(b), 255):
            part = b[o:o + 255]
            out += [(addr + o) & 0xFF, (addr + o) >> 8, len(part), *part]
    return out + [0, 0]

def stage2():
    b = open(os.path.join(DIST, "loader.bin"), "rb").read()
    assert len(b) == 255
    return b

def payload_frames(variant):
    """everything after threecreepio's `jsr $5B` frame: our 255-byte stage (pad 1), one pad frame
    (his trampoline's index runs 0..255, so it reads a 256th byte, stored at $0400), then the stream
    at 2 bytes per frame"""
    frames = [(b, 0) for b in stage2()] + [(0, 0)]
    s = records(load_patch(variant))
    if len(s) & 1:
        s.append(0)
    frames += [(s[i], s[i + 1]) for i in range(0, len(s), 2)]
    return frames


# ---------------------------------------------------------------- threecreepio's front half
# The following follows smb1j-ace-tc's make_tas.js (threecreepio). After the trigger, the game
# executes the controller bytes of each frame as an instruction. These inputs clear a few bytes the
# setup leaves behind, then build his 20-byte trampoline at $5B a bit at a time
# (INC sets bit 0, ASL shifts), and finally JSR to it.
TRAMP_AT = 0x5B
TRAMPOLINE = bytes.fromhex("20b2e120ebe9a675a5f59d0103e675d0ef4c0103")   # his main.s, assembled
CLEAR = [(0x12, 0x01), (0x13, 0x01), (0x5B, 0xFF), (0x5C, 0xF4), (0x5D, 0x10), (0x6D, 0x01), (0x6E, 0x02)]

def trampoline_frames():
    out = []
    for tgt, v in CLEAR:
        if v & 0xFC:
            v = 4
            out.append((0x8F, tgt))
        while v:
            out.append((0x6F, tgt)); v >>= 1
    for n, c in enumerate(TRAMPOLINE):
        if not c:
            continue
        tgt, seq, b = TRAMP_AT + n, [], 0
        while c:
            if b: seq.insert(0, (0x0E, tgt))
            if c & 1: seq.insert(0, (0xEE, tgt))
            c >>= 1; b += 1
        out += seq
    out.append((0x20, TRAMP_AT))
    i = 1                       # Start/Select bits in two different operands in a row: put a blank between
    while i < len(out):
        p, c = out[i - 1][1], out[i][1]
        if (p & 0x30) and (c & 0x30) and p != c:
            out.insert(i, (0x0C, 0)); i += 1
        i += 1
    return out

def setup_movie(path=None):
    """threecreepio's initial_setup.fm2: from --setup, the third_party/smb1j-ace-tc submodule, or
    downloaded at the pinned commit when the submodule isn't checked out"""
    for p in [path, os.path.join(ACE_TC_DIR, "initial_setup.fm2")]:
        if p and os.path.exists(p):
            return open(p, encoding="utf-8").read()
    url = ACE_TC_RAW + "initial_setup.fm2"
    print(f"fetching {url}", file=sys.stderr)
    return urllib.request.urlopen(url, timeout=30).read().decode("utf-8")


# ---------------------------------------------------------------- formats
def fm2_pad(b):
    return "".join(c if b & (1 << i) else "." for i, c in enumerate(BUTTONS))

def fm2_line(p1, p2):
    return f"|0|{fm2_pad(p1)}|{fm2_pad(p2)}||"

def parse_fm2(text):
    pads = []
    for line in text.splitlines():
        if line.startswith("|"):
            f = line.split("|")
            pads.append(tuple(sum(1 << i for i, c in enumerate(BUTTONS) if c in col) for col in (f[2], f[3])))
    return pads

def human(b):
    return "+".join(n for i, n in enumerate(NAMES) if b & (1 << i)) or "-"

def full_movie(variant, setup=None):
    text = setup_movie(setup).rstrip()
    n_setup = len(parse_fm2(text))
    tramp = trampoline_frames()
    pay = payload_frames(variant)
    lines = [fm2_line(*f) for f in tramp + pay]
    return text + "\n" + "\n".join(lines) + "\n", (n_setup, len(tramp), len(pay))

def cmd_movie(a):
    text, (ns, nt, npay) = full_movie(a.variant, a.setup)
    out = a.output or f"mario2p-{a.variant}.fm2"
    open(out, "w", encoding="utf-8", newline="\n").write(text)
    print(f"{out}: {ns + nt + npay} frames = setup {ns} + trampoline {nt} + our stage and stream {npay}")
    print("Play it with $9C9D = 08 and $07FC = 01 set (see lua/bizhawk-ace-pokes.lua).")

def cmd_inputs(a):
    if a.all:
        text, (ns, nt, npay) = full_movie(a.variant, a.setup)
        frames = parse_fm2(text); first = 0
    else:
        frames = payload_frames(a.variant); first = None
    if a.csv:
        print("frame,pad1_hex,pad2_hex,pad1,pad2")
    for i, (p1, p2) in enumerate(frames):
        label = i if first is not None else f"+{i}"
        if a.csv:
            print(f"{label},{p1:02X},{p2:02X},{human(p1)},{human(p2)}")
        else:
            print(f"{label:>6}  {fm2_pad(p1)} {fm2_pad(p2)}   {p1:02X} {p2:02X}   {human(p1):30s} {human(p2)}")
    if not a.all:
        print(f"# {len(frames)} frames, counted from the frame after threecreepio's `jsr $5B` frame", file=sys.stderr)

# ---------------------------------------------------------------- Lua
LUA_HEAD = """-- Generated by tools/mario2p.py lua. Do not edit; edit the generator.
local MESEN2 = emu.memType.nesMemory ~= nil
local M = emu.memType.nesMemory or emu.memType.cpu
local function hexbytes(s)
  local t = {}
  for i = 1, #s, 2 do t[#t + 1] = tonumber(s:sub(i, i + 1), 16) end
  return t
end
"""

def lua_install(variant, patch, rule=None):
    rows = "\n".join(f'  {{0x{a:04X}, "{h}"}},' for a, h in patch)
    rule = f"-- {rule}\n" if rule else ""
    return f"""-- mario2p: Super Mario Brothers (Japan), FDS: 2-player co-op ("{variant}" build), no ACE needed.
{rule}-- Mesen 0.9.x or Mesen 2: open the disk, then Debug > Script Window > open this file > Run.
-- The patch is written once the title screen is up, then press Start. Pad 1 is Mario, pad 2 is Luigi.
-- It stays in RAM until power-off or reloading the disk. To change to another build or difficulty,
-- reload the disk first (Power Cycle), then run the other script.
{LUA_HEAD}
local patch = {{
{rows}
}}
-- Luigi uses the green enemies' palette, which now holds his colours in another order. Redraw the tiles of the
-- objects that use only that palette: Piranha Plant, Lakitu, Hammer Brother, Fire Flower (colour 1 becomes 3, 2 becomes 1, 3 becomes 2) so they look as before.
-- The second stage does the same on the ACE route. Once per disk load: a second pass would undo it.
local P = emu.memType.nesPpuMemory or emu.memType.ppu
local TILES = {{0xE5, 0xE6, 0xEB, 0xEC, 0xED, 0xEE,  0xB8, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD,
               0x7C, 0x7D, 0xD1, 0x8C, 0xD3, 0xD2, 0x89, 0x88, 0x8B, 0x8A, 0xD5, 0xD4, 0xE3, 0xE2,  0xD6, 0xD9}}
local function retile()
  if not P then emu.log("mario2p: no access to tile memory here; Piranha Plants, Lakitu, Hammer Brothers and Fire Flowers keep Luigi's colours") return end
  for _, t in ipairs(TILES) do
    local a, p0, p1 = t * 16, {{}}, {{}}
    for i = 0, 7 do p0[i] = emu.read(a + i, P); p1[i] = emu.read(a + 8 + i, P) end
    for i = 0, 7 do emu.write(a + i, p0[i] ~ p1[i], P); emu.write(a + 8 + i, p0[i], P) end
  end
end
local done = false
emu.addEventCallback(function()
  if done then return end
  -- the game is loaded ($9C9D is the byte the ACE trigger changes) and the title is idle
  if emu.read(0x9C9D, M) == 0xA5 and emu.read(0x0770, M) == 0 and emu.read(0x0772, M) == 3 then
    local fresh = emu.read(0x6CE6, M) ~= 0x30      -- Luigi's colours not yet in the palette table: first install since the disk was loaded
    for _, p in ipairs(patch) do
      local bytes = hexbytes(p[2])
      for i = 1, #bytes do emu.write(p[1] + i - 1, bytes[i], M) end
    end
    if fresh then retile() end
    done = true
    emu.displayMessage("mario2p", "Luigi is in: press Start")
    emu.log("mario2p: co-op patch installed ({len(patch)} sites)")
  end
end, emu.eventType.endFrame)
"""

def lua_standin(variant):
    frames = payload_frames(variant)
    hx = "".join(f"{a:02x}{b:02x}" for a, b in frames)
    chunks = "\n".join(f'  "{hx[i:i + 120]}",' for i in range(0, len(hx), 120))
    return f"""-- mario2p: ACE stand-in for Mesen ("{variant}" build).
-- threecreepio's trigger needs BizHawk's exact timing and does not fire in Mesen. This script stands
-- in for the trigger and his trampoline-building inputs, then feeds the real second stage and patch
-- stream through the controllers, exactly as the movie does. It is a way to check the delivery in
-- Mesen; to just play, use coop-install-{variant}.lua.
--
-- Use: open the disk, start a normal 1-player game, then Run this script (Debug > Script Window).
-- When you are in a level it:
--   1. sets $9C9D = 08 and $07FC = 01, the state the real trigger leaves,
--   2. writes threecreepio's 20-byte trampoline to $5B and points the game's NMI vector
--      ($DFFA, in RAM) at it for one frame,
--   3. presses the movie's buttons: 255 frames of the second stage, a pad frame, then the patch
--      (2 bytes per frame on both pads). That's {len(frames)} frames, about {len(frames) / 60:.0f} s.
-- Then the second stage resets the game to the title with co-op installed.
-- Don't touch the controllers while it runs.
{LUA_HEAD}
local TRAMPOLINE = hexbytes("{TRAMPOLINE.hex()}")
local FRAMES = hexbytes(table.concat({{
{chunks}
}}))
local N = #FRAMES // 2
local BTN = {{"right", "left", "down", "up", "start", "select", "b", "a"}}

local frame, hook, wait, vec, done = 0, nil, 0, nil, false

local function pad(b)
  local t = {{}}
  for i = 1, 8 do t[BTN[i]] = (b >> (i - 1)) & 1 == 1 end
  return t
end

local function setInput(port, t)
  if MESEN2 then emu.setInput(t, port, 0) else emu.setInput(port, t) end
end

emu.addEventCallback(function()
  frame = frame + 1
  if done then return end
  if hook == nil then
    -- wait for a level in progress (OperMode 1, task 3) for a second
    if emu.read(0x0770, M) == 1 and emu.read(0x0772, M) == 3 then wait = wait + 1 else wait = 0 end
    if wait < 60 then return end
    emu.write(0x9C9D, 0x08, M); emu.write(0x07FC, 0x01, M)
    for i = 1, #TRAMPOLINE do emu.write(0x5B + i - 1, TRAMPOLINE[i], M) end
    emu.write(0x75, 0, M)                                   -- trampoline index
    vec = {{emu.read(0xDFFA, M), emu.read(0xDFFB, M)}}
    emu.write(0xDFFA, 0x5B, M); emu.write(0xDFFB, 0x00, M)  -- next NMI runs the trampoline
    hook = frame
    emu.displayMessage("mario2p", "stand-in trigger: streaming the patch")
  elseif frame == hook + 1 then
    emu.write(0xDFFA, vec[1], M); emu.write(0xDFFB, vec[2], M)
  elseif frame > hook + N + 1 then
    done = true
    emu.log("mario2p: stream sent; the game should be back on the title with co-op installed")
  end
end, emu.eventType.endFrame)

emu.addEventCallback(function()
  if hook == nil or done then return end
  local i = frame - hook - 1               -- 0 on the first frame after the hooked NMI
  local p1, p2 = 0, 0
  if i >= 0 and i < N then p1, p2 = FRAMES[2 * i + 1], FRAMES[2 * i + 2] end
  setInput(0, pad(p1)); setInput(1, pad(p2))
end, emu.eventType.inputPolled)
"""

RULES = {"hard": "Hard: when either brother loses a life, both start the level again.",
         "medium": "Medium: a brother who dies sits out, and the other plays on alone. Both are back when the level is\n"
                   "-- cleared. If the one left dies too, the life is lost and both start again.",
         "easy": "Easy: a brother who dies sits out, and the other plays on alone. Both are back after the next pipe,\n"
                 "-- vine, flagpole or castle. If the one left dies too, the life is lost and both start again."}

def cmd_lua(a):
    out = []
    for v in ("dual", "flicker"):
        out += [(f"coop-install-{v}.lua", lua_install(v, load_patch(v))), (f"mesen-ace-standin-{v}.lua", lua_standin(v))]
    # the three difficulties: hard is the dual build under another name
    for name, v in (("hard", "dual"), ("medium", "medium"), ("easy", "easy")):
        out.append((f"coop-install-{name}.lua", lua_install(name, load_patch(v), RULES[name])))
    for name, text in out:
        open(os.path.join(LUA, name), "w", encoding="utf-8", newline="\n").write(text)
        print("wrote lua/" + name)


# ---------------------------------------------------------------- cartridge (NES) version
NES_PRG_SHA1 = "fefa1097449a3a11ebf8c6199e905996c5dc8fbd"      # Super Mario Bros. (Japan, USA) / (World): the 32 KB program
NES_TILES = [0xE5, 0xE6, 0xEB, 0xEC, 0xED, 0xEE,  0xB8, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD,
             0x7C, 0x7D, 0xD1, 0x8C, 0xD3, 0xD2, 0x89, 0x88, 0x8B, 0x8A, 0xD5, 0xD4, 0xE3, 0xE2,  0xD6, 0xD9]

def nes_patch(rom, variant):
    """the cartridge ROM with the co-op patch. The result is a CNROM image (mapper 3) with two CHR banks:
    bank 0 is the game's tiles (a few redrawn for Luigi's palette), bank 1 starts with the 128 bytes that
    Boot copies to $0160 at reset."""
    import hashlib
    if rom[:4] != b"NES\x1a" or rom[4] != 2 or rom[5] != 1 or (rom[6] >> 4) | (rom[7] & 0xF0):
        raise SystemExit("not the expected cartridge image: iNES, 32 KB program, 8 KB tiles, mapper 0")
    hdr, prg, chr0 = bytearray(rom[:16]), bytearray(rom[16:16 + 0x8000]), bytearray(rom[16 + 0x8000:16 + 0xA000])
    if hashlib.sha1(prg).hexdigest() != NES_PRG_SHA1:
        raise SystemExit("the program in this ROM is not Super Mario Bros. (Japan, USA): SHA-1 of the 32 KB after the header differs")
    ram = bytearray([0xFF]) * 0x2000
    for addr, hx in load_patch("nes-" + variant):
        b = bytes.fromhex(hx)
        if addr >= 0x8000: prg[addr - 0x8000:addr - 0x8000 + len(b)] = b
        else:
            assert 0x160 <= addr and addr + len(b) <= 0x1E0
            ram[addr - 0x160:addr - 0x160 + len(b)] = b
    for t in NES_TILES:                          # colour 1 -> 3, 2 -> 1, 3 -> 2 (see docs/how-it-works.md)
        p0, p1 = chr0[t * 16:t * 16 + 8], chr0[t * 16 + 8:t * 16 + 16]
        chr0[t * 16:t * 16 + 8] = bytes(x ^ y for x, y in zip(p0, p1)); chr0[t * 16 + 8:t * 16 + 16] = p0
    hdr[5] = 2; hdr[6] = (hdr[6] & 0x0F) | 0x30
    return bytes(hdr + prg + chr0 + ram)

# ---------------------------------------------------------------- Disk System image (.fds)
FDS_SIDE_SHA1 = "383ad8e3890a95de9595f0a6087648f51177da13"      # Super Mario Brothers (Japan), the 65,500-byte disk side
FDS_FILES = [(0x2800, 224, 2), (0x0000, 8192, 1), (0x6000, 16384, 0), (0xA000, 16384, 0)]     # load address, size, kind

def fds_patch(disk, variant):
    """the disk image with the co-op patch in its files, so the game starts patched: no script, no ACE.
    Program sites go into the two program files and the redrawn tiles into the tile file. The code for
    $0160-$01DF is added as a fifth file, with a stub that copies it there when the disk starts."""
    import hashlib
    hdr = disk[:16] if disk[:4] == b"FDS\x1a" else b""
    side = bytearray(disk[len(hdr):len(hdr) + 65500])
    if len(side) != 65500 or hashlib.sha1(side).hexdigest() != FDS_SIDE_SHA1:
        raise SystemExit("this is not the expected disk image: Super Mario Brothers (Japan), one side of 65,500 bytes")
    files, p = [], 58                                     # file headers start after the disk header and the file count
    for addr, size, kind in FDS_FILES:
        assert side[p] == 3 and side[p + 11] | side[p + 12] << 8 == addr and side[p + 13] | side[p + 14] << 8 == size and side[p + 15] == kind and side[p + 16] == 4
        files.append((addr, size, p + 17)); p += 17 + size
    assert side[57] == 4 and not any(side[p:])
    ram = bytearray(0x80)
    for addr, hx in load_patch({"hard": "dual"}.get(variant, variant)):
        b = bytes.fromhex(hx)
        if addr >= 0x6000:
            fa, fs, fo = files[2] if addr < 0xA000 else files[3]
            assert addr + len(b) <= fa + fs
            side[fo + addr - fa:fo + addr - fa + len(b)] = b
        else:
            assert 0x160 <= addr and addr + len(b) <= 0x1E0
            ram[addr - 0x160:addr - 0x160 + len(b)] = b
    co = files[1][2]
    for t in NES_TILES:                          # colour 1 -> 3, 2 -> 1, 3 -> 2
        p0, p1 = side[co + t * 16:co + t * 16 + 8], side[co + t * 16 + 8:co + t * 16 + 16]
        side[co + t * 16:co + t * 16 + 8] = bytes(x ^ y for x, y in zip(p0, p1)); side[co + t * 16 + 8:co + t * 16 + 16] = p0
    # The fifth file (number 4, ID 5: loaded at start-up, as it is not above the disk's boot file code, 15) goes
    # to $0700: a stub, then the 128 bytes. The game's reset vector, $DFFC, points at the stub. The stub copies
    # the bytes to $0160, puts the game's own reset address back in the vector (the program is in RAM), and
    # goes there, so a later reset starts the game directly. The BIOS cannot load a file into $0160 itself.
    vec = files[3][2] + 0xDFFC - 0xA000; start = bytes(side[vec:vec + 2]); STUB = 0x0700
    stub = bytes([0xA2, 0x7F,                                           #       ldx #$7F
                  0xBD, (STUB + 24) & 255, (STUB + 24) >> 8,            # loop: lda block,x
                  0x9D, 0x60, 0x01,                                     #       sta $0160,x
                  0xCA, 0x10, 0xF7,                                     #       dex / bpl loop
                  0xA9, start[0], 0x8D, 0xFC, 0xDF,                     #       lda #<Start / sta $DFFC
                  0xA9, start[1], 0x8D, 0xFD, 0xDF,                     #       lda #>Start / sta $DFFD
                  0x6C, 0xFC, 0xDF])                                    #       jmp ($DFFC)
    assert len(stub) == 24
    body = stub + ram
    side[p:p + 17 + len(body)] = bytes([3, 4, 5]) + b"MARIO2P " + bytes([STUB & 255, STUB >> 8, len(body), 0, 0, 4]) + body
    side[vec:vec + 2] = bytes([STUB & 255, STUB >> 8])
    side[57] = 5
    return bytes(hdr + side + disk[len(hdr) + 65500:])

def cmd_fds(a):
    disk = open(a.disk, "rb").read(); new = fds_patch(disk, a.variant)
    out = a.output or f"mario2p-{a.variant}.fds"
    open(out, "wb").write(new); print(f"wrote {out} ({len(new)} bytes)")
    if a.ips:
        open(a.ips, "wb").write(ips(disk, new)); print(f"wrote {a.ips}")

def ips(old, new):
    out = bytearray(b"PATCH"); i = 0
    while i < len(new):
        if i < len(old) and old[i] == new[i]: i += 1; continue
        j = i
        while j < len(new) and j - i < 0xFFFF and (j >= len(old) or old[j] != new[j] or (j + 6 < len(new) and any(k >= len(old) or old[k] != new[k] for k in range(j, j + 6)))): j += 1
        assert i != 0x454F46
        out += i.to_bytes(3, "big") + (j - i).to_bytes(2, "big") + new[i:j]; i = j
    return bytes(out + b"EOF")

def cmd_nes(a):
    rom = open(a.rom, "rb").read(); new = nes_patch(rom, a.variant)
    out = a.output or f"mario2p-{a.variant}.nes"
    open(out, "wb").write(new); print(f"wrote {out} ({len(new)} bytes, mapper 3)")
    if a.ips:
        open(a.ips, "wb").write(ips(rom, new)); print(f"wrote {a.ips}")

WEB_PAGE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>NES two-player patcher: co-op for Super Mario Bros. (cartridge and Disk System)</title>
<style>
  :root { color-scheme: light dark; --bg: #fbfaf7; --text: #1d1f22; --muted: #5b6370; --rule: #e4e1da; --card: #f2f0ea; --link: #2e6b1f; --ok: #2e6b1f; --bad: #b3261e; }
  @media (prefers-color-scheme: dark) { :root { --bg: #131518; --text: #e6e8ec; --muted: #9aa3ad; --rule: #2a2e35; --card: #1b1e23; --link: #9fd66e; --ok: #9fd66e; --bad: #ff8a80; } }
  body { margin: 0; background: var(--bg); color: var(--text); font: 17px/1.55 system-ui, -apple-system, "Segoe UI", sans-serif; }
  main { max-width: 680px; margin: 0 auto; padding: 32px 20px 64px; }
  h1 { font-size: 1.6rem; line-height: 1.25; margin: 0 0 8px; }
  p { margin: 12px 0; } .muted { color: var(--muted); font-size: 0.93rem; }
  a { color: var(--link); }
  .card { background: var(--card); border: 1px solid var(--rule); border-radius: 10px; padding: 16px 18px; margin: 20px 0; }
  .card h2 { font-size: 1.05rem; margin: 0 0 8px; }
  label.opt { display: block; padding: 6px 0; cursor: pointer; }
  label.opt b { font-weight: 600; }
  input[type=file] { font: inherit; max-width: 100%; }
  button { font: inherit; padding: 9px 16px; border-radius: 8px; border: 1px solid var(--rule); background: var(--bg); color: var(--text); cursor: pointer; margin: 4px 8px 4px 0; }
  button.primary { background: var(--link); color: var(--bg); border-color: var(--link); font-weight: 600; }
  button:disabled { opacity: 0.45; cursor: default; }
  #status { min-height: 1.5em; font-weight: 600; } #status.ok { color: var(--ok); } #status.bad { color: var(--bad); }
  code { font-size: 0.92em; }
  h2 { font-size: 1.25rem; margin: 40px 0 8px; }
  ol.steps { padding-left: 1.4em; } ol.steps > li { margin: 1em 0; } ol.steps ul { margin: 6px 0; }
  a.shot { display: block; margin: 10px 0 4px; } a.shot img { display: block; width: min(360px, 100%); height: auto; border: 1px solid var(--rule); border-radius: 6px; }
  .ways a { font-weight: 600; }
</style>
</head>
<body>
<main>
<h1>NES two-player patcher</h1>
<p class="muted">Co-op for Super Mario Bros., cartridge and Famicom Disk System versions</p>
<p>This page patches your own copy of the game so that Mario and Luigi play at the same time. Pad 1 is Mario, pad 2 is Luigi. It takes either version:</p>
<ul>
<li>the cartridge ROM, <i>Super Mario Bros. (Japan, USA)</i> / <i>(World)</i>, a <code>.nes</code> file;</li>
<li>the Disk System image, <i>Super Mario Brothers (Japan)</i>, a <code>.fds</code> file. The patched disk starts in co-op by itself, with no script.</li>
</ul>
<p class="ways">Two ways to play: <a href="#patch">patch your game here</a> (cartridge or disk), or <a href="#lua">run a script in Mesen</a> (disk, no patching).</p>
<p class="muted">Your file is read by this page in your browser. It is not uploaded anywhere, and this page contains no part of the game.</p>

<div class="card" id="patch">
<h2>1. Choose your ROM or disk image</h2>
<input type="file" id="rom" accept=".nes,.fds">
<p id="status" role="status"></p>
</div>

<div class="card">
<h2>2. Choose a difficulty</h2>
<label class="opt"><input type="radio" name="mode" value="easy" data-name="normal" checked> <b>Normal</b>: a brother who dies sits out and the other plays on alone. He is back after the next pipe or vine, or when the level is cleared.</label>
<label class="opt"><input type="radio" name="mode" value="medium" data-name="hard"> <b>Hard</b>: the same, but he is only back when the level is cleared.</label>
<label class="opt"><input type="radio" name="mode" value="hard" data-name="expert"> <b>Expert</b>: when either brother loses a life, both start the level again.</label>
<p class="muted">In normal and hard the life is lost only when the brother left alone dies too.</p>
</div>

<div class="card">
<h2>3. Download</h2>
<button class="primary" id="dl-rom" disabled>Patched game</button>
<button id="dl-ips" disabled>IPS patch (.ips)</button>
<p class="muted">The patched file runs as it is. The IPS patch turns the same original file into it, for emulators and handhelds that apply patches themselves: give it the same name as the original, with <code>.ips</code> in place of <code>.nes</code> or <code>.fds</code>.</p>
<p class="muted">Cartridge: the patched ROM is mapper 3 (CNROM) with a second graphics bank, in place of mapper 0, and the status bar can shift for a frame when the game is busy. Disk System: you still need the Disk System BIOS, as for the original disk. Details and source: <a href="https://github.com/wolf3d59/mario2p">github.com/wolf3d59/mario2p</a>.</p>
</div>

<h2 id="lua">Or: no patching, with a script in Mesen</h2>
<p>If you have the Disk System version, you can leave the disk image as it is. A short script writes the patch into the game's memory while the title screen is showing. These steps were tested with Mesen 2.1.1.</p>
<ol class="steps">
<li><b>Download Mesen.</b> Get Mesen 2 from <a href="https://www.mesen.ca/">mesen.ca</a>. The one page has the Windows, macOS and Linux builds.</li>
<li><b>Have your disk image ready.</b> You need your own copy of the Famicom Disk System release of Super Mario Bros. as a <code>.fds</code> file, and the Disk System BIOS (<code>disksys.rom</code>), which Mesen asks for the first time you open a disk.</li>
<li><b>Download the script</b> for the difficulty you want:
<ul>
<li><b>Normal</b>: <a href="https://github.com/wolf3d59/mario2p/raw/main/lua/coop-install-easy.lua">coop-install-easy.lua</a></li>
<li><b>Hard</b>: <a href="https://github.com/wolf3d59/mario2p/raw/main/lua/coop-install-medium.lua">coop-install-medium.lua</a></li>
<li><b>Expert</b>: <a href="https://github.com/wolf3d59/mario2p/raw/main/lua/coop-install-hard.lua">coop-install-hard.lua</a></li>
</ul>
The difficulties are the ones described above. To change difficulty, reload the disk first.</li>
<li><b>Plug in and configure two controllers.</b> In Mesen, open Settings, then Input, then NES. Set Port 1 and Port 2 to "NES Controller" and use Setup to map each one to a gamepad or to keys.
<a class="shot" href="try-controllers.png"><img src="try-controllers.png" width="620" height="290" alt="Mesen's NES input settings with Port 1 and Port 2 both set to NES Controller, each with a Setup button" loading="lazy"></a></li>
<li><b>Open the script window.</b> Load the disk, then choose Debug, then Script Window.
<a class="shot" href="try-debug-menu.png"><img src="try-debug-menu.png" width="512" height="410" alt="Mesen's Debug menu with Script Window highlighted" loading="lazy"></a></li>
<li><b>Load the script.</b> In the script window, click the open-folder button and pick the script you saved. The log at the bottom should say "co-op patch installed". If it doesn't, press the run button (the triangle).
<a class="shot" href="try-script-window.png"><img src="try-script-window.png" width="600" height="500" alt="Mesen's script window with the co-op script loaded; the open and run buttons are highlighted" loading="lazy"></a></li>
<li><b>Play.</b> Press Start on controller 1 at the title screen. Controller 1 is Mario and controller 2 is Luigi.</li>
</ol>
<p class="muted">The script's patch lives in memory. It survives a reset but not a power cycle or reloading the disk, so run the script again after either. How it all works: <a href="https://fireflyk64.github.io/makingmario2p/">NES Mario: How I met your brother</a>.</p>
</main>
<script>
const PRG_SHA1 = "@@SHA@@", FDS_SHA1 = "@@FDSSHA@@";
const PATCHES = @@PATCHES@@;
@@JS@@
(function () {
  const $ = id => document.getElementById(id), status = $("status");
  let rom = null, name = "smb", kind = "nes";
  function say(text, cls) { status.textContent = text; status.className = cls || ""; }
  function ready(ok) { $("dl-rom").disabled = !ok; $("dl-ips").disabled = !ok; }
  async function sha1(bytes) { return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-1", bytes))).map(b => b.toString(16).padStart(2, "0")).join(""); }
  $("rom").addEventListener("change", async e => {
    rom = null; ready(false);
    const f = e.target.files[0]; if (!f) { say(""); return; }
    try {
      const data = new Uint8Array(await f.arrayBuffer()); let why;
      if (isFds(data)) { const h = fdsHeader(data); kind = "fds"; why = checkDisk(data, await sha1(data.subarray(h, h + 65500)), FDS_SHA1); }
      else { kind = "nes"; why = checkRom(data, data.length >= 16 + 0x8000 ? await sha1(data.subarray(16, 16 + 0x8000)) : "", PRG_SHA1); }
      if (why) { say(why, "bad"); return; }
      rom = data; name = f.name.replace(/[.](nes|fds)$/i, "");
      say(kind === "fds" ? "This is the right disk image (Disk System)." : "This is the right ROM (cartridge).", "ok"); ready(true);
    } catch (err) { say("Could not read the file: " + err.message, "bad"); }
  });
  function save(bytes, fileName) {
    const a = document.createElement("a"); a.href = URL.createObjectURL(new Blob([bytes], { type: "application/octet-stream" }));
    a.download = fileName; document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 10000);
  }
  // the radio's value is the build (easy, medium, hard); data-name is what the page calls it (normal, hard, expert)
  function build() { const r = document.querySelector("input[name=mode]:checked"), mode = r.value; return [r.dataset.name, kind === "fds" ? patchDisk(rom, PATCHES.fds[mode]) : patchRom(rom, PATCHES.nes[mode])]; }
  $("dl-rom").addEventListener("click", () => { const [mode, out] = build(); save(out, name + " (co-op " + mode + ")." + kind); });
  $("dl-ips").addEventListener("click", () => { const [mode, out] = build(); save(makeIps(rom, out), name + " (co-op " + mode + ").ips"); });
})();
</script>
</body>
</html>
"""

def cmd_web(a):
    """web/index.html: the patcher for the cartridge ROM and the disk image as one self-contained page"""
    js = open(os.path.join(ROOT, "web", "patcher.js"), encoding="utf-8").read().replace('if (typeof module !== "undefined") module.exports', 'if (false) module.exports')
    patches = json.dumps({"nes": {v: load_patch("nes-" + v) for v in ("hard", "medium", "easy")},
                          "fds": {"hard": load_patch("dual"), "medium": load_patch("medium"), "easy": load_patch("easy")}}, separators=(",", ":"))
    page = WEB_PAGE.replace("@@SHA@@", NES_PRG_SHA1).replace("@@FDSSHA@@", FDS_SIDE_SHA1).replace("@@PATCHES@@", patches).replace("@@JS@@", js)
    path = os.path.join(ROOT, "web", "index.html")
    open(path, "w", encoding="utf-8", newline="\n").write(page); print("wrote web/index.html")

# ---------------------------------------------------------------- pack (build scripts)
def cmd_pack(a):
    """collect ld65's per-area output files (<prefix>.<area>) into dist/coop-<variant>.json"""
    cfg = open(os.path.join(ROOT, "src", "coop-nes.cfg" if a.variant.startswith("nes") else "coop.cfg")).read()
    out, total = [], 0
    for name, start in re.findall(r"(\w+):\s*start = \$([0-9A-Fa-f]+)", cfg):
        p = f"{a.prefix}.{name.lower()}"
        if os.path.exists(p) and os.path.getsize(p):
            b = open(p, "rb").read()
            out.append([int(start, 16), b.hex()]); total += len(b)
    path = os.path.join(DIST, f"coop-{a.variant}.json")
    json.dump(out, open(path, "w"))
    print(f"dist/coop-{a.variant}.json: {len(out)} sites, {total} bytes")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("verify", help="check your .fds is the expected disk"); p.add_argument("disk")
    for name, h in (("movie", "write the full .fm2 input movie"), ("inputs", "print the button sequence")):
        p = sub.add_parser(name, help=h)
        p.add_argument("-v", "--variant", default="dual", choices=["dual", "flicker"])
        p.add_argument("--setup", help="threecreepio's initial_setup.fm2 (default: submodule, else download)")
        if name == "movie":
            p.add_argument("-o", "--output")
        else:
            p.add_argument("--all", action="store_true", help="the whole movie, not just our part")
            p.add_argument("--csv", action="store_true")
    sub.add_parser("lua", help="regenerate lua/*.lua from dist/")
    p = sub.add_parser("fds", help="patch your own disk image (Super Mario Brothers, Disk System) so it starts in co-op")
    p.add_argument("disk"); p.add_argument("-v", "--variant", default="hard", choices=["hard", "medium", "easy", "flicker"])
    p.add_argument("-o", "--output"); p.add_argument("--ips", help="also write an IPS patch (your disk image -> the co-op one)")
    sub.add_parser("web", help="regenerate web/index.html, the cartridge patcher for browsers")
    p = sub.add_parser("nes", help="patch your own cartridge ROM (Super Mario Bros.) into a co-op ROM")
    p.add_argument("rom"); p.add_argument("-v", "--variant", default="hard", choices=["hard", "medium", "easy"])
    p.add_argument("-o", "--output"); p.add_argument("--ips", help="also write an IPS patch (your ROM -> the co-op ROM)")
    p = sub.add_parser("pack", help="dist/coop-<variant>.json from ld65 output"); p.add_argument("variant"); p.add_argument("prefix")
    a = ap.parse_args()
    return {"verify": cmd_verify, "movie": cmd_movie, "inputs": cmd_inputs, "lua": cmd_lua, "pack": cmd_pack, "nes": cmd_nes, "web": cmd_web, "fds": cmd_fds}[a.cmd](a) or 0

if __name__ == "__main__":
    sys.exit(main())
