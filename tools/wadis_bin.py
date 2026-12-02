"""Packs Shaqran's wadi lines (Shared/Maps/wadis.json, from OpenStreetMap) into a small binary for Muzn.

Format (little endian): b"WD1", u32 name count, names (u16 byte length + UTF-8), u32 way count,
then per way: u16 name index, u16 point count, points as (u16 lat, u16 lon) with
lat = (lat - 15) * 2000 and lon = (lon - 33) * 2000. Ways shorter than 4 km are skipped; points closer than 2.5 km to the previous kept point are dropped.
"""
import json, math, struct, sys

src, dst = sys.argv[1], sys.argv[2]
ways = json.load(open(src, encoding="utf-8"))["w"]
names, index, out = [], {}, []
for w in ways:
    name = (w.get("a") or w.get("n") or "").strip() or "وادٍ"
    c = w["c"]
    pts = [(c[i + 1], c[i]) for i in range(0, len(c) - 1, 2)]
    kept = [pts[0]]
    for la, lo in pts[1:]:
        pla, plo = kept[-1]
        if math.hypot((la - pla) * 110.6, (lo - plo) * 111.3 * math.cos(math.radians(la))) >= 2.5:
            kept.append((la, lo))
    if pts[-1] != kept[-1]:
        kept.append(pts[-1])
    kept = [(la, lo) for la, lo in kept if 15 <= la < 47 and 33 <= lo < 65]
    length = sum(math.hypot((a[0] - b[0]) * 110.6, (a[1] - b[1]) * 111.3 * math.cos(math.radians(a[0]))) for a, b in zip(pts, pts[1:]))
    if len(kept) < 2 or length < 4:
        continue
    if name not in index:
        index[name] = len(names); names.append(name)
    out.append((index[name], kept))
b = bytearray(b"WD1") + struct.pack("<I", len(names))
for n in names:
    e = n.encode("utf-8"); b += struct.pack("<H", len(e)) + e
b += struct.pack("<I", len(out))
for ni, pts in out:
    b += struct.pack("<HH", ni, len(pts))
    for la, lo in pts:
        b += struct.pack("<HH", round((la - 15) * 2000), round((lo - 33) * 2000))
open(dst, "wb").write(b)
print(len(names), "names", len(out), "ways", sum(len(p) for _, p in out), "points", len(b), "bytes")
