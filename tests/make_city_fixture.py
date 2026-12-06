#!/usr/bin/env python3
"""Writes tests/fixtures/synthetic_city.pck: a tiny hand-built city container in the layout that
mc3_city_importer.parse_city() (and scripts/io/city_file.gd) read. One mesh (a textured quad strip,
4 vertices / 2 triangles) placed twice, one 16x16 thumbnail texture, vertex palette index 7 on every vertex.

    python3 tests/make_city_fixture.py [out.pck]

Expected result (see tests/city_test.gd): 1 mesh, 2 placements, 8 vertices, 4 triangles, 4 textured.
"""
import struct, sys, os

BASE = 0x500000
N = 0x3000
d = bytearray(N)

def va(off): return BASE + off
def w32(o, v): struct.pack_into("<I", d, o, v & 0xFFFFFFFF)
def w16(o, v): struct.pack_into("<H", d, o, v)
def wf(o, v): struct.pack_into("<f", d, o, v)

# container header: virtual address of the body, kind 67 (city), version 1, body size
w32(0, va(0x80)); w32(4, 67); w32(8, 1); w32(12, N - 0x80)

R = 0x80
HOODS, COMPS, CD, MESH, GT, LST, MT = 0x2400, 0x2420, 0x2500, 0x2600, 0x2700, 0x2710, 0x2720
PB, SLOT, CVA, VVA, VIDX = 0x2730, 0x2740, 0x2750, 0x2760, 0x2770
SGROUPS, SARR, SHADER, TEXOBJ = 0x2780, 0x2790, 0x27A0, 0x27C0
THUMBPROXY, THUMBS, THUMBPAL = 0x2900, 0x2940, 0x29C0
VIF = 0x2B00
TAG = 0x640000

# MapRoot
w32(R + 0x08, 1); w32(R + 0x0C, va(SGROUPS))          # one shader (pass) group
w32(R + 0x14, 1); w32(R + 0x18, va(HOODS))            # one hood
w32(R + 0x228, va(THUMBPROXY))                        # texture thumbnail proxy
# palette (MapRoot+0x1290): 256 RGBA floats; entry 7 = (.25, .5, .75)
for i in range(256):
    c = (0.25, 0.5, 0.75, 1.0) if i == 7 else (0.5, 0.5, 0.5, 1.0)
    for k in range(4): wf(R + 0x1290 + 16 * i + 4 * k, c[k])

# hood: 0 plain components, 2 placed components
w32(HOODS + 0x04, 0); w32(HOODS + 0x08, 0)
w32(HOODS + 0x0C, 2); w32(HOODS + 0x10, va(COMPS))
for k, t in enumerate(((1000.0, 5.0, 2000.0), (-300.0, 0.0, 40.0))):
    c = COMPS + 96 * k
    d[c + 0x0A] = 0                                   # shader group 0
    w32(c + 0x0C, va(CD))
    rows = ((1, 0, 0), (0, 1, 0), (0, 0, 1), t)
    for j, r in enumerate(rows):
        for q in range(3): wf(c + 0x20 + 12 * j + 4 * q, r[q])
# component data: name + LOD slot 0 -> the mesh
d[CD + 0x70:CD + 0x70 + 11] = b"building_a\0"
w32(CD + 0x3C, va(MESH))

# mesh: tag, group count, vertex-index slots, material table, group table
w32(MESH, TAG); w16(MESH + 8, 1); w16(MESH + 10, 1)
w32(MESH + 0x0C, va(MT)); w32(MESH + 0x10, va(GT)); w32(MESH + 0x14, va(PB))
w32(GT, va(LST)); w16(GT + 4, 1)                      # group 0: one block
w16(MT, 0)                                            # group 0 uses material 0

# VIF block: position header, 4 positions (V3-16), 4 UVs (V2-16)
def cmd(c, num, imm): return struct.pack("<I", (c << 24) | (num << 16) | imm)
vb = bytearray()
base = 0
vb += cmd(0x60, 2, 0x4000 | base) + struct.pack("<fI", 0.5, 4)
pos = ((0, 0, 0), (200, 0, 0), (0, 0, 200), (200, 0, 200))
vb += cmd(0x69, 4, (base + 0x62) & 0x3FF) + b"".join(struct.pack("<3h", *p) for p in pos)
uv = ((0, 0), (4096, 0), (0, 4096), (4096, 4096))   # 0..1; bit 0 of u is the ADC flag (kept 0: draw)
vb += cmd(0x65, 4, (base + 50) & 0x3FF) + b"".join(struct.pack("<2H", *p) for p in uv)
while len(vb) % 16: vb += cmd(0, 0, 0)
d[VIF:VIF + len(vb)] = vb
w32(LST, va(VIF)); w16(LST + 4, len(vb) // 16); w16(LST + 6, 4)   # block: pointer, quadwords, vertex count

# per-vertex palette index: mesh+0x14 -> slot[0] -> {counts, vectors}
w32(PB, va(SLOT)); w32(SLOT, va(CVA)); w32(SLOT + 4, va(VVA))
w32(CVA, 1); w32(CVA + 4, 4); w32(VVA, va(VIDX)); d[VIDX:VIDX + 4] = bytes([7, 7, 7, 7])

# shader group -> shader -> texture object (TEX1 proxy id 1)
w32(SGROUPS + 4, va(SARR)); w16(SGROUPS + 8, 1)
w32(SARR, va(SHADER))
w32(SHADER + 4, (1 << 22) | (1 << 25))                # one texture parameter, in slot 0
w32(SHADER + 8, va(TEXOBJ))
d[TEXOBJ + 4] = 0
struct.pack_into("<Q", d, TEXOBJ + 0x88, 1 << 21)

# thumbnails: 2 textures of 16x16 4-bit pixels + 16-entry palettes (PS2 alpha 0..128)
w16(THUMBPROXY, 2); w32(THUMBPROXY + 4, va(THUMBS)); w32(THUMBPROXY + 8, va(THUMBPAL))
for t in range(2):
    for k in range(128): d[THUMBS + 128 * t + k] = 0x11 if t == 0 else 0x00   # every pixel = entry 1 / entry 0
    for e in range(16):
        d[THUMBPAL + 64 * t + 4 * e:THUMBPAL + 64 * t + 4 * e + 4] = bytes((200, 100, 50, 128)) if e == 1 else bytes((0, 0, 0, 128))

out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "fixtures", "synthetic_city.pck")
open(out, "wb").write(d)
print("wrote", out, len(d), "bytes")
