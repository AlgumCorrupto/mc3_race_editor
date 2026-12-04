#!/usr/bin/env python3
"""Writes tests/fixtures/sd_test_clear_props.pck, a tiny hand-made city props pack (layout of split_props_pck.py /
scripts/io/prop_pack_splitter.gd) so tests/prop_split_test.gd can run without game files.

It holds two prop types back to back: `s_prop_test_a` (one triangle) and `s_prop_test_b` (a strip of 4 vertices = two
triangles), each with the model -> group table -> block list -> VIF block chain. Run it, then (optional) check it with
the reference tool:  python3 split_props_pck.py tests/fixtures/sd_test_clear_props.pck /tmp/out --verify
"""
import os
import struct

BASE = 0x06800000


def va(off):
    return off - 0x80 + BASE


def vif_block(points, scale=1.0 / 4096):
    b = bytearray()
    b += bytes([0, 0, 2, 0x60]) + struct.pack('<f', scale) + b'\0\0\0\0'      # S-32 x2: scale header
    n = len(points)
    data = b''.join(struct.pack('<3h', *p) for p in points)
    data += b'\0' * (((len(data) + 3) // 4) * 4 - len(data))
    b += bytes([0, 0, n, 0x69]) + data                                          # V3-16: positions
    b += bytes([0, 0, 0, 0x14])                                                 # MSCAL
    b += b'\0' * (-len(b) % 16)
    return bytes(b)


def build():
    d = bytearray(0x800)
    struct.pack_into('<I', d, 0, BASE)

    def put_type(t, name, points):
        d[t + 0x180:t + 0x180 + len(name) + 1] = name.encode() + b'\0'
        model, table, lst, blk = t + 0x1A0, t + 0x1C0, t + 0x1D0, t + 0x1E0
        struct.pack_into('<I', d, t + 180, va(model))
        struct.pack_into('<I', d, model + 8, 1)             # one group
        struct.pack_into('<I', d, model + 16, va(table))
        struct.pack_into('<IH', d, table, va(lst), 1)       # list ptr, one block
        v = vif_block(points)
        struct.pack_into('<IHH', d, lst, va(blk), len(v) // 16, len(points))
        d[blk:blk + len(v)] = v
        return blk + len(v)

    put_type(0x90, 's_prop_test_a', [(4096, 0, 0), (0, 4096, 0), (0, 0, 4096)])
    put_type(0x400, 's_prop_test_b', [(0, 0, 0), (8192, 0, 0), (0, 8192, 0), (8192, 8192, 0)])
    return bytes(d)


if __name__ == '__main__':
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'fixtures', 'sd_test_clear_props.pck')
    open(out, 'wb').write(build())
    print('wrote', out)
