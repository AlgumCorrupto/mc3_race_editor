#!/usr/bin/env python3
"""Writes tests/fixtures/synthetic_city.pck: a tiny hand-built city container in the layout that
mc3_extract_models.extract_city_models() (and scripts/io/city_file.gd) read. One type (a quad strip: 4 vertices /
2 triangles, V1-32 scale header + V3-16 positions + V2-16 UVs) placed twice as an instance, with two baked-lighting sets:
the first placement uses set 0 (palette entry 7), the second set 1 (palette entry 9). No textures (no .ppf).

    python3 tests/make_city_fixture.py [out.pck]

Expected result (see tests/city_test.gd): 1 type, 2 placements, 8 vertices, 4 triangles, 0 textured, one surface.
"""
import struct, sys, os

BASE = 0x500000
N = 0x3000
d = bytearray(N)

def va(off): return BASE + off
def w32(o, v): struct.pack_into("<I", d, o, v & 0xFFFFFFFF)
def w16(o, v): struct.pack_into("<H", d, o, v)
def wf(o, v): struct.pack_into("<f", d, o, v)

# container header: virtual address of the body (= base + 0x80), kind 67 (city), version 1, body size
w32(0, va(0x80)); w32(4, 67); w32(8, 1); w32(12, N - 0x80)

R = 0x80
GROUPS, SARR, SHADER = 0x200, 0x220, 0x240
HOOD, INST, TYPE, NAME, MODEL = 0x300, 0x400, 0x600, 0x700, 0x800
IDX, CH, PKL, SETS = 0x900, 0x910, 0x920, 0x930
SET0, SET1, ARR0, ARR1, CV0, CV1 = 0x940, 0x950, 0x960, 0x970, 0x980, 0x990
VIF, PAL = 0xA00, 0x1400

# mcCity: shader groups (+8 count, +12 array), hoods (+20 count, +24 array), baked-lighting palette (+44)
w32(R + 0x08, 1); w32(R + 0x0C, va(GROUPS))
w32(R + 0x14, 1); w32(R + 0x18, va(HOOD))
w32(R + 0x2C, va(PAL))
for i in range(256):
    c = {7: (.25, .5, .75), 9: (.75, .25, .5)}.get(i, (.5, .5, .5))
    for k, v in enumerate(c + (1.0,)): wf(PAL + 16 * i + 4 * k, v)

# shader group 0: one shader without a texture
w32(GROUPS + 4, va(SARR)); w16(GROUPS + 8, 1)
w32(SARR, va(SHADER))

# hood: no blocks, two placed instances (96-byte records)
w32(HOOD + 0x04, 0); w32(HOOD + 0x08, 0)
w32(HOOD + 0x0C, 2); w32(HOOD + 0x10, va(INST))
for k, t in enumerate(((1000.0, 5.0, 2000.0), (-300.0, 0.0, 40.0))):
    e = INST + 96 * k
    d[e + 0x0A] = 0                                   # sector 0
    w32(e + 0x0C, va(TYPE))
    w16(e + 0x1C, k)                                  # lighting set
    rows = ((1, 0, 0), (0, 1, 0), (0, 0, 1), t)
    for j, r in enumerate(rows):
        for q in range(3): wf(e + 0x20 + 12 * j + 4 * q, r[q])

# type: name pointer, centre, radius, slot 0 (main) model
w32(TYPE + 8, va(NAME)); d[NAME:NAME + 11] = b"building_a\0"
wf(TYPE + 56, 100.0)
w32(TYPE + 60, va(MODEL))

# model: 1 chunk, 2 lighting sets, shader index 0, chunk -> packet list -> VIF packet
w16(MODEL + 8, 1); w16(MODEL + 10, 2)
w32(MODEL + 12, va(IDX)); w32(MODEL + 16, va(CH)); w32(MODEL + 20, va(SETS))
w16(IDX, 0)
w32(CH, va(PKL)); w16(CH + 4, 1)

def cmd(c, num, imm): return struct.pack("<I", (c << 24) | (num << 16) | imm)
vb = bytearray()
vb += cmd(0x60, 2, 0x4000) + struct.pack("<fI", 0.5, 4)          # V1-32: multiplier, vertex count
pos = ((0, 0, 0), (200, 0, 0), (0, 0, 200), (200, 0, 200))
vb += cmd(0x69, 4, 0x62) + b"".join(struct.pack("<3h", *p) for p in pos)   # V3-16
uv = ((0, 0), (4096, 0), (0, 4096), (4096, 4096))   # 0..1; bit 0 of u is the strip restart flag (kept 0)
vb += cmd(0x65, 4, 50) + b"".join(struct.pack("<2H", *p) for p in uv)       # V2-16
while len(vb) % 16: vb += cmd(0, 0, 0)
d[VIF:VIF + len(vb)] = vb
w32(PKL, va(VIF)); w16(PKL + 4, len(vb) // 16)

# lighting sets: SETS[i] -> table of (count, array) per chunk -> array of one pointer per packet -> 4 palette indices
w32(SETS, va(SET0)); w32(SETS + 4, va(SET1))
for S, A, C, pal in ((SET0, ARR0, CV0, 7), (SET1, ARR1, CV1, 9)):
    w32(S, 1); w32(S + 4, va(A))
    w32(A, va(C))
    d[C:C + 4] = bytes([pal] * 4)

out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "fixtures", "synthetic_city.pck")
open(out, "wb").write(d)
print("wrote", out, len(d), "bytes")
