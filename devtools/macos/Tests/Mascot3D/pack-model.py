#!/usr/bin/env python3
"""pack-model.py BUILT.json robot.mesh : packs the 3D Builds export (`--built`) into one small file for Live.swift.

Layout, little endian: UInt32 length of a JSON list, the list ({id, color, matrix, points, corners} per part), then for each
part its positions (Float32 x3, mm), normals (Float32 x3) and corner indices (UInt32)."""
import base64, json, struct, sys

design = json.load(open(sys.argv[1]))
parts, blob = [], b""
for body in design["bodies"]:
    shape = design["shapes"][body["shape"]]
    p, n, i = (base64.b64decode(shape[k]) for k in ("positions", "normals", "indices"))
    parts.append({"id": body["id"].split("#")[1], "color": body["color"], "matrix": body["matrix"], "points": len(p) // 12, "corners": len(i) // 4})
    blob += p + n + i
head = json.dumps(parts).encode()
head += b" " * (-len(head) % 4)
open(sys.argv[2], "wb").write(struct.pack("<I", len(head)) + head + blob)
print(len(parts), "parts,", sum(p["corners"] for p in parts) // 3, "triangles")
