// mario2p cartridge patcher: the same steps as "tools/mario2p.py nes". Works in a browser and in Node.
// PATCHES = {hard: [[address, "hex"], ...], medium: ..., easy: ...} and PRG_SHA1 are set by the page.
"use strict";
const TILES = [0xE5, 0xE6, 0xEB, 0xEC, 0xED, 0xEE, 0xB8, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD,
               0x7C, 0x7D, 0xD1, 0x8C, 0xD3, 0xD2, 0x89, 0x88, 0x8B, 0x8A, 0xD5, 0xD4, 0xE3, 0xE2, 0xD6, 0xD9];

function hexBytes(h) { const b = new Uint8Array(h.length / 2); for (let i = 0; i < b.length; i++) b[i] = parseInt(h.substr(2 * i, 2), 16); return b; }

// Why a ROM cannot be used, or null. sha1hex: SHA-1 of the 32 KB program (bytes 16..32783), lower-case hex.
function checkRom(rom, sha1hex, expected) {
  if (rom.length < 16 + 0xA000 || rom[0] !== 0x4E || rom[1] !== 0x45 || rom[2] !== 0x53 || rom[3] !== 0x1A)
    return "This is not an iNES file (.nes).";
  if (rom[4] !== 2 || rom[5] !== 1 || (rom[6] >> 4) || (rom[7] & 0xF0))
    return "This is not the expected cartridge image: 32 KB program, 8 KB tiles, mapper 0.";
  if (sha1hex !== expected)
    return "The program in this ROM is not Super Mario Bros. (Japan, USA) / (World). It may be another revision, or already patched.";
  return null;
}

// The co-op ROM: mapper 3 with two tile banks. Bank 0 is the game's tiles with a few redrawn for Luigi's
// palette; bank 1 starts with the 128 bytes that the patch copies to $0160 at reset.
function patchRom(rom, patch) {
  const out = new Uint8Array(16 + 0x8000 + 0x4000).fill(0xFF);
  out.set(rom.subarray(0, 16 + 0xA000), 0);
  const prg = 16, chr0 = 16 + 0x8000, chr1 = 16 + 0xA000;
  for (const [addr, hx] of patch) {
    const b = hexBytes(hx);
    if (addr >= 0x8000) out.set(b, prg + addr - 0x8000);
    else { if (addr < 0x160 || addr + b.length > 0x1E0) throw new Error("patch site outside $0160-$01DF"); out.set(b, chr1 + addr - 0x160); }
  }
  for (const t of TILES) {                       // colour 1 -> 3, 2 -> 1, 3 -> 2
    const o = chr0 + t * 16, p0 = out.slice(o, o + 8), p1 = out.slice(o + 8, o + 16);
    for (let i = 0; i < 8; i++) { out[o + i] = p0[i] ^ p1[i]; out[o + 8 + i] = p0[i]; }
  }
  out[5] = 2; out[6] = (out[6] & 0x0F) | 0x30;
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

if (typeof module !== "undefined") module.exports = { checkRom, patchRom, makeIps, TILES };
