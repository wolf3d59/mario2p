// mario2p patcher: the same steps as "tools/mario2p.py nes" and "tools/mario2p.py fds". Works in a browser
// and in Node. The page sets PATCHES = {nes: {hard: [[address, "hex"], ...], medium, easy}, pal: {...},
// fds: {...}}, CARTS and FDS_SHA1.
"use strict";
const TILES = [0xE5, 0xE6, 0xEB, 0xEC, 0xED, 0xEE, 0xB8, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD,
               0x7C, 0x7D, 0xD1, 0x8C, 0xD3, 0xD2, 0x89, 0x88, 0x8B, 0x8A, 0xD5, 0xD4, 0xE3, 0xE2, 0xD6, 0xD9];

function hexBytes(h) { const b = new Uint8Array(h.length / 2); for (let i = 0; i < b.length; i++) b[i] = parseInt(h.substr(2 * i, 2), 16); return b; }

const crcTable = (() => { const t = new Uint32Array(256); for (let i = 0; i < 256; i++) { let c = i; for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1; t[i] = c >>> 0; } return t; })();
function crc32(b, from, to) { let c = 0xFFFFFFFF; for (let i = from; i < to; i++) c = crcTable[(c ^ b[i]) & 255] ^ (c >>> 8); return (c ^ 0xFFFFFFFF) >>> 0; }
async function sha1(bytes) { return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-1", bytes))).map(b => b.toString(16).padStart(2, "0")).join(""); }

// Find the game in a dump by its contents. The header is not trusted: dumping tools fill it in differently, leave
// it out, or add a trainer or extra banks. carts = dist/cartridges.json (hashes only).
// Returns {error} or {build: "nes"|"pal", prg, chr, exact, blocks, name, ips, patched}.
async function findCart(data, carts) {
  if (data[0] === 0x50 && data[1] === 0x4B && data[2] === 3 && data[3] === 4) return { error: "This is a zip archive. Unpack it and choose the .nes file inside." };
  let best = null;
  for (const base of [16, 0, 528, 512]) for (let off = base; off + 0x8000 <= data.length; off += 0x2000) {
    if (data[off + 0x7FFA] !== 0x82 || data[off + 0x7FFB] !== 0x80 || data[off + 0x7FFC] !== 0 || data[off + 0x7FFD] !== 0x80) continue;   // NMI and reset vectors
    const sha = await sha1(data.slice(off, off + 0x8000));
    for (const c of carts.programs) if (c.sha1 === sha && (!best || best.n < 1000)) best = { n: 1000, off, c };
    for (const c of carts.programs) if (c.blocks) {
      let n = 0; for (let k = 0; k < 128; k++) if (crc32(data, off + k * 256, off + k * 256 + 256) === c.blocks[k]) n++;
      if (n >= 90 && (!best || n > best.n)) best = { n, off, c };
    }
  }
  if (!best) return { error: "Super Mario Bros. was not found in this file. It has to be the game on its own (Japan, USA, World or Europe), not a multi-game cartridge." };
  const { n, off, c } = best, exact = n === 1000, prg = data.slice(off, off + 0x8000);
  if (exact) for (const [addr, hx] of c.fix || []) prg.set(hexBytes(hx), addr - 0x8000);
  let tiles = null;                              // the tiles: the bank whose sprite half matches best
  for (let o = off % 0x2000; o + 0x2000 <= data.length; o += 0x2000) {
    if (o >= off && o < off + 0x8000) continue;
    let m = 0; for (let k = 0; k < 16; k++) if (crc32(data, o + k * 256, o + k * 256 + 256) === carts.tiles[k]) m++;
    if (m >= 8 && (!tiles || m > tiles.m)) tiles = { m, o };
  }
  if (!tiles) return { error: "The program is there, but the 8 KB of graphics is missing: this dump is incomplete." };
  return { build: c.build, prg, chr: data.slice(tiles.o, tiles.o + 0x2000), exact, blocks: n, name: c.name, ips: off === 16 && tiles.o === 16 + 0x8000 };
}

// Which co-op build a file already has, "old" for one made by an earlier version of this page, or null.
function patchedWith(data, patches) {
  if (data.length === 16 + 0xC000 && data[5] === 2 && data[6] === 0x31) return "old";
  for (const build of ["nes", "pal"]) for (const mode of ["easy", "medium", "hard"])
    if (data.length === 16 + 0xC000 && patches[build][mode].every(([a, hx]) => { const o = a >= 0x8000 ? 16 + a - 0x8000 : 16 + 0xA000 + a - 0x6000, b = hexBytes(hx); return b.every((v, i) => data[o + i] === v); })) return mode;
  return null;
}

// The co-op ROM: an MMC3 board (mapper 4) with 16 KB of tile ROM. The first half is the game's tiles with a few
// redrawn for Luigi's palette; the second starts with the new code, copied to the board's RAM at $6000 at reset.
function patchRom(cart, patch) {
  const out = new Uint8Array(16 + 0x8000 + 0x4000).fill(0xFF);
  // a clean header: 2 program banks, 2 tile banks, mapper 4, vertical mirroring, 8 KB of RAM; byte 9 = 1 for the European game
  out.set([0x4E, 0x45, 0x53, 0x1A, 2, 2, 0x41, 0, 1, cart.build === "pal" ? 1 : 0, 0, 0, 0, 0, 0, 0], 0);
  const prg = 16, chr0 = 16 + 0x8000, chr1 = 16 + 0xA000;
  out.set(cart.prg, prg); out.set(cart.chr, chr0);
  for (const [addr, hx] of patch) {
    const b = hexBytes(hx);
    if (addr >= 0x8000) out.set(b, prg + addr - 0x8000);
    else { if (addr < 0x6000 || addr + b.length > 0x7000) throw new Error("patch site outside $6000-$6FFF"); out.set(b, chr1 + addr - 0x6000); }
  }
  for (const t of TILES) {                       // colour 1 -> 3, 2 -> 1, 3 -> 2
    const o = chr0 + t * 16, p0 = out.slice(o, o + 8), p1 = out.slice(o + 8, o + 16);
    for (let i = 0; i < 8; i++) { out[o + i] = p0[i] ^ p1[i]; out[o + 8 + i] = p0[i]; }
  }
  return out;
}

// ---- Disk System image (.fds) ----
const FDS_FILES = [[0x2800, 224, 2], [0x0000, 8192, 1], [0x6000, 16384, 0], [0xA000, 16384, 0]];   // load address, size, kind
function fdsHeader(disk) { return disk[0] === 0x46 && disk[1] === 0x44 && disk[2] === 0x53 && disk[3] === 0x1A ? 16 : 0; }
function isFds(disk) {
  const h = fdsHeader(disk), tag = "*NINTENDO-HVC*";
  if (disk.length < h + 65500 || disk[h] !== 1) return false;
  for (let i = 0; i < tag.length; i++) if (disk[h + 1 + i] !== tag.charCodeAt(i)) return false;
  return true;
}
// sha1hex: SHA-1 of the first disk side (65,500 bytes after the optional 16-byte header).
function checkDisk(disk, sha1hex, expected) {
  if (!isFds(disk)) return "This is not a Disk System image (.fds).";
  if (sha1hex !== expected) return "This disk is not Super Mario Brothers (Japan), or it is already patched.";
  return null;
}
// The disk with the patch in its files, so the game starts in co-op. The code for $0160-$01DF is added as a
// fifth file with a stub at $0700; the reset vector points at the stub, which copies the code into place,
// puts the game's own reset address back and goes there.
function patchDisk(disk, patch) {
  const out = new Uint8Array(disk), h = fdsHeader(disk), files = []; let p = h + 58;
  for (const [addr, size, kind] of FDS_FILES) {
    if (out[p] !== 3 || (out[p + 11] | out[p + 12] << 8) !== addr || (out[p + 13] | out[p + 14] << 8) !== size || out[p + 15] !== kind || out[p + 16] !== 4) throw new Error("unexpected file layout");
    files.push([addr, size, p + 17]); p += 17 + size;
  }
  if (out[h + 57] !== 4) throw new Error("unexpected file count");
  const ram = new Uint8Array(0x80);
  for (const [addr, hx] of patch) {
    const b = hexBytes(hx);
    if (addr >= 0x6000) { const f = addr < 0xA000 ? files[2] : files[3]; if (addr + b.length > f[0] + f[1]) throw new Error("patch site crosses a file"); out.set(b, f[2] + addr - f[0]); }
    else { if (addr < 0x160 || addr + b.length > 0x1E0) throw new Error("patch site outside $0160-$01DF"); ram.set(b, addr - 0x160); }
  }
  for (const t of TILES) {                       // colour 1 -> 3, 2 -> 1, 3 -> 2
    const o = files[1][2] + t * 16, p0 = out.slice(o, o + 8), p1 = out.slice(o + 8, o + 16);
    for (let i = 0; i < 8; i++) { out[o + i] = p0[i] ^ p1[i]; out[o + 8 + i] = p0[i]; }
  }
  const vec = files[3][2] + 0xDFFC - 0xA000, lo = out[vec], hi = out[vec + 1], STUB = 0x0700;
  const stub = [0xA2, 0x7F, 0xBD, (STUB + 24) & 255, (STUB + 24) >> 8, 0x9D, 0x60, 0x01, 0xCA, 0x10, 0xF7,
                0xA9, lo, 0x8D, 0xFC, 0xDF, 0xA9, hi, 0x8D, 0xFD, 0xDF, 0x6C, 0xFC, 0xDF];
  const name = "MARIO2P ", head = [3, 4, 5];
  for (let i = 0; i < 8; i++) head.push(name.charCodeAt(i));
  head.push(STUB & 255, STUB >> 8, stub.length + ram.length, 0, 0, 4);
  out.set(head, p); out.set(stub, p + 17); out.set(ram, p + 17 + stub.length);
  out[vec] = STUB & 255; out[vec + 1] = STUB >> 8; out[h + 57] = 5;
  return out;
}

// An IPS patch that turns `old` into `neu` (neu may be longer).
function makeIps(old, neu) {
  const out = [0x50, 0x41, 0x54, 0x43, 0x48]; let i = 0;
  const differs = k => k >= old.length || old[k] !== neu[k];
  while (i < neu.length) {
    if (!differs(i)) { i++; continue; }
    let j = i;
    while (j < neu.length && j - i < 0xFFFF) {
      if (!differs(j)) { let any = false; for (let k = j; k < j + 6 && k < neu.length; k++) if (differs(k)) { any = true; break; } if (!any || j + 6 >= neu.length) break; }
      j++;
    }
    if (i === 0x454F46) throw new Error("record at the EOF marker offset");
    out.push(i >> 16 & 255, i >> 8 & 255, i & 255, (j - i) >> 8 & 255, (j - i) & 255);
    for (let k = i; k < j; k++) out.push(neu[k]);
    i = j;
  }
  out.push(0x45, 0x4F, 0x46);
  return new Uint8Array(out);
}

if (typeof module !== "undefined") module.exports = { findCart, patchedWith, patchRom, makeIps, TILES, isFds, fdsHeader, checkDisk, patchDisk };
