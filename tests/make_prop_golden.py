#!/usr/bin/env python3
"""Writes tests/fixtures/prop_golden.json: per prop type of the given packs, [shader, vertices, triangles] of every
chunk, computed by the REFERENCE decoder (MC3_Extract_City's mc3_extract_models.py), so tests/prop_model_test.gd can
check PropModelParser against it. Triangles are counted after dropping degenerate and duplicate faces, as the
parser does (the reference itself only drops duplicates).

  python3 tests/make_prop_golden.py <path to MC3_Extract_City> <props.pck> [single_prop.pck ...]
"""
import json, os, struct, sys


def main():
    tool, packs = sys.argv[1], sys.argv[2:]
    sys.path.insert(0, tool)
    import mc3_extract_models as M
    out = {}
    for path in packs:
        d = open(path, 'rb').read()
        n = len(d)
        pk = sorted(M.collect_packets(d))
        starts = [t for t, _ in pk]
        models = {}
        if os.path.basename(path).endswith('_props.pck'):
            counts = struct.unpack_from('<29I', d, 0x90)
            arrays = struct.unpack_from('<29I', d, 0x80 + 132)
            for cat in range(29):
                for k in range(counts[cat]):
                    rp = struct.unpack_from('<I', d, M.fo(arrays[cat]) + 4 * k)[0]
                    tp = struct.unpack_from('<I', d, M.fo(rp) + 0xC)[0] if M.ok(rp, n) else 0
                    if not M.ok(tp, n):
                        continue
                    t = M.fo(tp)
                    np_, mp = struct.unpack_from('<I', d, t + 8)[0], struct.unpack_from('<I', d, t + 180)[0]
                    if M.ok(np_, n) and M.ok(mp, n):
                        models[d[M.fo(np_):M.fo(np_) + 48].split(b'\0')[0].decode()] = M.fo(mp)
        else:
            t = 0x90
            name = d[M.fo(struct.unpack_from('<I', d, t + 8)[0]):][:48].split(b'\0')[0].decode() \
                if M.ok(struct.unpack_from('<I', d, t + 8)[0], n) else os.path.basename(path)
            models[name] = M.fo(struct.unpack_from('<I', d, t + 180)[0])
        for name, m in models.items():
            chunks = M.read_model_geom(d, m, pk, starts)
            rows = []
            for si, v, uv, faces in chunks or []:
                seen, tris = set(), 0
                for a, b, c in faces:
                    pts = [tuple(round(float(x), 4) for x in v[i]) for i in (a, b, c)]
                    if len(set(pts)) < 3 or tuple(sorted(pts)) in seen:
                        continue
                    seen.add(tuple(sorted(pts)))
                    tris += 1
                rows.append([int(si), len(v), tris])
            out[name] = rows
    dest = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'fixtures', 'prop_golden.json')
    json.dump(out, open(dest, 'w'), indent=0, sort_keys=True)
    print('wrote', dest, len(out), 'types')


main()
