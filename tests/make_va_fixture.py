#!/usr/bin/env python3
"""PROVISIONAL (docs/VA_PROVISIONAL.md): writes tests/fixtures/va_synthetic_traffic.pck, a tiny hand-made file in the
layout `mc3_traffic.py` (mc3-znx-tools) documents for <city>_traffic.pck, so tests/va_test.gd can run without game files.

It holds ONE vehicle, "va_test_a", with two pieces: the body (bone "vroot", id 0) and one wheel (bone "whl0", id 4,
anchor 1.0, 0.3, 1.5), each a single triangle in the PS2 VIF layout PropMeshFile reads. The same file can be checked
against the reference reader:  python3 tests/make_va_fixture.py --check /path/to/mc3-znx-tools/tools
"""
import os
import struct
import sys

BASE = 0x06800000  # the u32 at offset 0; a pointer is (offset - 0x80 + BASE)


def va(off):
    return off - 0x80 + BASE


def build():
    d = bytearray(0x1000)

    def u32(o, v):
        struct.pack_into("<I", d, o, v)

    def u16(o, v):
        struct.pack_into("<H", d, o, v)

    def f32(o, *v):
        struct.pack_into("<%df" % len(v), d, o, *v)

    u32(0, BASE)
    u32(0x0C, 0x1000 - 0x80)  # body size, as the reference Pck reads it
    # directory @0xB0: list ptr, u16 count, names ptr
    u32(0xB0, va(0x100))
    u16(0xB4, 1)
    u32(0xB8, va(0x110))
    u32(0x100, va(0x200))                      # vehicle object 0
    d[0x110 + 4:0x110 + 4 + 10] = b"va_test_a\0"  # name table, stride 104, name at +4
    u32(0x200 + 0x2A4, va(0x500))              # object -> root
    u32(0x500 + 0x10, va(0x580))               # root -> mesh group
    u32(0x500 + 0x68, va(0x5C0))               # root -> skeleton header
    u16(0x580 + 2, 2)                          # mesh group: 2 pieces
    u32(0x580 + 8, va(0x5A0))                  # -> array of piece pointers
    u32(0x5A0, va(0x800))
    u32(0x5A4, va(0x880))
    # skeleton header: u16 count, tag at +4, nodes at +8; nodes 68 bytes
    u16(0x5C0, 2)
    u32(0x5C0 + 4, 0x00010039)
    u32(0x5C0 + 8, va(0x600))
    d[0x700:0x706] = b"vroot\0"
    d[0x710:0x715] = b"whl0\0"
    f32(0x600, 0.0, 0.0, 0.0)
    u32(0x600 + 0x0C, va(0x700))
    u16(0x600 + 0x38, 0)
    f32(0x644, 1.0, 0.3, 1.5)
    u32(0x644 + 0x0C, va(0x710))
    u32(0x644 + 0x1C, va(0x600))               # parent = node 0
    u16(0x644 + 0x38, 4)
    # pieces: u16 id at +6, u32 group count at +8, material table at +0x0C, block table at +0x10
    for off, pid in ((0x800, 0), (0x880, 4)):
        u32(off, 0x007A1E18)                   # tag: (tag >> 16) == 0x007A
        u16(off + 6, pid)
        u32(off + 8, 1)
        u32(off + 0x0C, va(0xA00))
        u32(off + 0x10, va(0x900))
    # block table: one group -> list ptr + u16 count; list: block ptr + u16 qwords + u16 verts
    u32(0x900, va(0x920))
    u16(0x904, 1)
    u32(0x920, va(0x940))
    u16(0x924, 3)   # 48 bytes
    u16(0x926, 3)
    # VIF stream: S-32 header (scale 1/8192), V3-16 x3, MSCAL
    q = 0x940
    d[q:q + 4] = bytes([0, 0, 2, 0x60])
    f32(q + 4, 1.0 / 8192.0, 0.0)
    q += 12
    d[q:q + 4] = bytes([0, 0, 3, 0x69])
    struct.pack_into("<9h", d, q + 4, 0, 0, 0, 8192, 0, 0, 0, 0, 8192)
    q += 4 + 20
    d[q:q + 4] = bytes([0, 0, 0, 0x14])
    return bytes(d)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    out = os.path.join(here, "fixtures", "va_synthetic_traffic.pck")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "wb") as f:
        f.write(build())
    print("wrote", out)
    if len(sys.argv) > 2 and sys.argv[1] == "--check":
        sys.path.insert(0, sys.argv[2])
        import mc3_traffic
        t = mc3_traffic.TrafficPck(out)
        veh = t.vehicles()
        print("reference reader vehicles():", sorted(set(v[0] for v in veh.values())))
        print("pieces:", [(hex(o), v[0], v[3]) for o, v in sorted(veh.items())])
        print("skeletons:", [(n, [(x["name"], x["bone"], x["anchor"]) for x in nodes]) for n, nodes in t.skeletons()])


if __name__ == "__main__":
    main()
