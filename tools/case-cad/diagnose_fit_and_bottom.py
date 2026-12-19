"""Report Y-direction solid intervals near K80 case lips and the bottom wall."""

from __future__ import annotations

import json
import sys

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


blend_path = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.open_mainfile(filepath=blend_path)
obj = bpy.data.objects.get("K80pro_Four_Corner_Case")
if obj is None:
    raise RuntimeError("K80pro_Four_Corner_Case is missing")

bm = bmesh.new()
bm.from_mesh(obj.data)
tree = BVHTree.FromBMesh(bm)


def y_hits(x: float, z: float) -> list[float]:
    hits: list[float] = []
    origin_y = -10.0
    for _ in range(12):
        hit, _normal, _index, _distance = tree.ray_cast(
            Vector((x, origin_y, z)), Vector((0.0, 1.0, 0.0)), 30.0
        )
        if hit is None:
            break
        hits.append(round(hit.y, 4))
        origin_y = hit.y + 0.002
    return hits


def x_hits(y: float, z: float, direction: float) -> list[float]:
    hits: list[float] = []
    origin_x = 0.0
    for _ in range(12):
        hit, _normal, _index, _distance = tree.ray_cast(
            Vector((origin_x, y, z)), Vector((direction, 0.0, 0.0)), 60.0
        )
        if hit is None:
            break
        hits.append(round(hit.x, 4))
        origin_x = hit.x + direction * 0.002
    return hits


report = {
    "side_lip_profiles": [
        {"x_mm": x, "z_mm": z, "y_hits_mm": y_hits(x, z)}
        for z in (58.0, 62.0, 70.0)
        for x in (35.0, 36.0, 36.5, 37.0, 37.5, 38.0)
    ],
    "top_bottom_lip_profiles": [
        {"x_mm": x, "z_mm": z, "y_hits_mm": y_hits(x, z)}
        for z in (-80.0, -79.0, -77.0, 77.0, 79.0, 80.0)
        for x in (-30.0, -20.0, -10.0, 0.0, 10.0, 20.0, 30.0)
    ],
    "bottom_x_profiles": [
        {
            "y_mm": y,
            "z_mm": z,
            "right_x_hits_mm": x_hits(y, z, 1.0),
            "left_x_hits_mm": x_hits(y, z, -1.0),
        }
        for z in (-81.0, -80.5, -80.0, -79.5)
        for y in (-1.5, 0.0, 2.0, 3.0, 4.0, 5.0, 5.9, 6.05, 6.60, 6.70, 6.75, 6.80)
    ],
}
bm.free()
print("K80PRO_FIT_BOTTOM=" + json.dumps(report))
