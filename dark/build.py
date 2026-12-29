"""dark-luigi.nes from your own cartridge ROM: build.py <rom> <out.nes>. Needs cc65 (CC65=.../bin) and dark/route.npz."""
import json, os, subprocess, sys
import numpy as np
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(H); sys.path.insert(0, R + '/tools'); CC = os.environ.get('CC65') or os.path.dirname(__import__('shutil').which('ca65') or ''); B = R + '/build'; os.makedirs(B, exist_ok=True)
import mario2p
TE = int(os.environ.get('EYES', '0x75'), 16); FIRST = 3          # first bank of the route
z = np.load(H + '/route.npz'); rows, off = [], 0; BIAS = 512
for (w, l, a), x0, n in zip(z['keys'], z['x0'], z['lens']):
    x0 = int(x0) + BIAS; rows.append((int(w), int(l), int(a), x0, x0 + 2 * int(n) - 1, FIRST + off // 2048, off % 2048 * 4)); off += int(n)
rows.sort(key=lambda t: t[:4]); 
with open(B + '/routes.inc', 'w') as f:
    f.write('Routes:\n' + ''.join(f' .byte {w},{l},{a}\n .word {x0},{x1}\n .byte {k}\n .word {p}\n' for w, l, a, x0, x1, k, p in rows) + ' .byte $FF\n')
# scenery sets: which background tiles have a fading version, as (first of 8 tile numbers, {column parity: tile}); 0x24 = sky
BASE = (0xD0, 0xD8, 0xE0, 0xF0, 0xF8); GROUND = [(0xB4, 0xB5), (0xB6, 0xB7), (0x47, 0x47), (0x26, 0x26)]
SETS = [(3, GROUND), (0, GROUND), (0, [(0x5D, 0x5D), (0x5E, 0x5E), (0x2A, 0x2A), (0x40, 0x40)]), (3, [(0xA4, 0xEA), (0xE9, 0xEB)])]      # day, night, castle, water; the colour of the dark
kinds = np.zeros((4, 256), np.uint8)
for s, (_, ks) in enumerate(SETS):
    kinds[s, [0x24, 0xA5, 0xA6, 0xA7, 0xA8]] = BASE[0]                      # (coins count as sky: he may have taken them)
    for base, k in zip(BASE[1:], ks): kinds[s, list(k)] = base
    if ks is GROUND: kinds[s, 0x45] = BASE[3]                                # a brick's top row too
kinds.tofile(B + '/kinds.bin')
tab = mario2p.nes_find(open(sys.argv[1], 'rb').read())['prg'][0x7F00:0x7F66]; per = {i: tab[i] * 256 + tab[i + 1] for i in range(0, 102, 2) if tab[i + 1]}
low = sorted((i for i in per if 0x1C <= per[i] <= 0x400), key=lambda i: -per[i])      # low to high
open(B + '/scale.inc', 'w').write(f'NOTES = {len(low)}\nScale: .byte ' + ','.join(map(str, low)) + '\n')
for x in ('p_core', 'p_title', 'p_shcol', 'p_mus1', 'p_mus2', 'p_must', 'p_lives', 'tramp', 'code'):
    if os.path.exists(f'{B}/dark.{x}'): os.remove(f'{B}/dark.{x}')
subprocess.run([CC + '/ca65', '-g', '-D', f'TILE_EYES={TE}', '-I', R + '/src', '-I', B, '--bin-include-dir', B, H + '/dark.s', '-o', B + '/dark.o'], check=True)
subprocess.run([CC + '/ld65', '-C', H + '/dark.cfg', B + '/dark.o', '-o', B + '/dark', '-m', B + '/dark.map', '-Ln', B + '/dark.lbl'], check=True)
g = mario2p.nes_find(open(sys.argv[1], 'rb').read()); prg, chr0 = bytearray(g['prg']), bytearray(g['chr'])
# from the co-op patch only the board, the frame routine and the faster helpers; nothing that is about a second player
cfg = open(R + '/src/coop-nes.cfg').read(); import re
site = {int(a, 16): n for n, a in re.findall(r'(\w+):\s*start = \$([0-9A-Fa-f]+)', cfg)}
DROP = 'P_CORE P_SCROLL P_SPRING P_PEC P_PHC P_FBALL P_XMP P_RPL P_FBAR P_ATTR P_VDRAW LOOPBACK P_DN1 P_HOLE'.split(); ram = bytearray(b'\xff' * 0x2000)
for a, h in json.load(open(R + '/dist/coop-nes-hard.json')):
    b = bytes.fromhex(h)
    if site[a] in DROP: continue
    if a >= 0x8000: prg[a - 0x8000:a - 0x8000 + len(b)] = b
    else: ram[a - 0x6000:a - 0x6000 + len(b)] = b
t = open(B + '/dark.tramp', 'rb').read(); assert set(ram[0xE00:0xF00]) == {255}; ram[0xE00:0xE00 + len(t)] = t
p = open(B + '/dark.p_core', 'rb').read(); prg[0x2EEA:0x2EEA + 12] = p; assert prg[0x6FF:0x702] == bytes.fromhex('ad7007') and prg[0x945:0x948] == bytes.fromhex('c8c8c8')
for n, a in (('p_title', 0x6FF), ('p_shcol', 0x945), ('p_mus1', 30697), ('p_mus2', 30602), ('p_must', 30782), ('p_lives', 0x106A)): v = open(f'{B}/dark.{n}', 'rb').read(); prg[a:a + len(v)] = v
for t in mario2p.NES_TILES:
    p0, p1 = chr0[t * 16:t * 16 + 8], chr0[t * 16 + 8:t * 16 + 16]; chr0[t * 16:t * 16 + 8] = bytes(x ^ y for x, y in zip(p0, p1)); chr0[t * 16 + 8:t * 16 + 16] = p0
def tile(n, rows, c1='1', c2='2'): chr0[n * 16:n * 16 + 16] = bytes(int(''.join('1' if c in '13' else '0' for c in r), 2) for r in rows) + bytes(int(''.join('1' if c in '23' else '0' for c in r), 2) for r in rows)
tile(TE, ['00000000', '01000010', '01100110', '01200120', '01100110', '00000000', '00000000', '00000000'])
route = z['data'].tobytes(); code = open(B + '/dark.code', 'rb').read(); body = bytes(prg[:0x4000]) + code + route; body += b'\xff' * (0x80000 - 0x4000 - len(body)) + bytes(prg[0x4000:])

# the fade: 32 copies of the last 1 KB of background tiles for each scenery, one for every 2 px of a 64 px cycle
FADE, GRACE = 44, 16; M = np.array([[0]]);
for _ in range(3): M = np.block([[4 * M, 4 * M + 2], [4 * M + 3, 4 * M + 1]])
TH = (M + .5) / 64; dec = lambda t: np.unpackbits(np.frombuffer(bytes(chr0[(256 + t) * 16:(256 + t) * 16 + 8]), np.uint8)).reshape(8, 8) + 2 * np.unpackbits(np.frombuffer(bytes(chr0[(256 + t) * 16 + 8:(256 + t) * 16 + 16]), np.uint8)).reshape(8, 8)
enc = lambda a: np.packbits(a & 1, axis=1).tobytes() + np.packbits(a >> 1, axis=1).tobytes(); extra = bytearray()
for dark, ks in SETS:
    for step in range(32):
        bank = bytearray(chr0[0x1C00:0x2000])
        for base, k in zip(BASE, [(0x24, 0x24)] + ks):
            for c in range(8):
                d = (8 * c - 2 * step + GRACE) % 64 - GRACE + np.arange(8); a = np.where(TH < 1 - d / FADE, dark, dec(k[c & 1])).astype(np.uint8); o = (base + c - 0xC0) * 16; bank[o:o + 16] = enc(a)
        extra += bank
allchr = bytes(chr0) + bytes(ram); assert len(allchr) == 0x4000; allchr += bytes(extra); allchr += b'\xff' * (0x40000 - len(allchr))
hdr = b'NES\x1a' + bytes([32, 32, 0x41, 0, 1, 0]) + bytes(6); out = hdr + body + allchr; assert len(body) == 0x80000; open(sys.argv[2], 'wb').write(out); print(sys.argv[2], len(out), 'bytes, route', len(route) // 1024, 'KB, code', len(code.rstrip(b'\0')))
if '--dist' in sys.argv:                    # what the web page needs, none of it from the game: our code, the route, places
    import zlib, base64; lb = open(B + '/dark.lbl').read(); at = int(re.search(r'al (\w+) \.Scale\b', lb)[1], 16) - 0xA000
    c = bytearray(code.rstrip(b'\0')); c[at:at + len(low)] = bytes(len(low))      # (the page works the scale out from the cartridge)
    sites = [[a, h] for a, h in json.load(open(R + '/dist/coop-nes-hard.json')) if site[a] not in DROP]
    sites += [[a, open(f'{B}/dark.{n}', 'rb').read().hex()] for n, a in (('tramp', 0x6E00), ('p_core', 0xAEEA), ('p_title', 0x86FF), ('p_shcol', 0x8945), ('p_mus1', 0xF7E9), ('p_mus2', 0xF78A), ('p_must', 0xF83E), ('p_lives', 0x906A))]
    d = np.diff(z['data'].astype(np.int16), axis=0, prepend=0).astype(np.uint8).T.tobytes(); b64 = lambda b: base64.b64encode(zlib.compress(b, 9)).decode()
    json.dump(dict(sites=sites, code=b64(bytes(c)), scale=[at, len(low)], route=b64(d), records=len(z['data'])), open(R + '/dist/dark-nes.json', 'w'), separators=(',', ':')); print('dist/dark-nes.json', os.path.getsize(R + '/dist/dark-nes.json'))
