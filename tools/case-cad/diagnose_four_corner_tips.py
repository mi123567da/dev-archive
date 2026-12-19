"""Print clip-tip boundary profiles for the four-corner case."""

from __future__ import annotations

import json
import sys

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


blend_path = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.open_mainfile(filepath=blend_path)
obj = bpy.data.objects["K80pro_Four_Corner_Case"]
bm = bmesh.new()
bm.from_mesh(obj.data)
tree = BVHTree.FromBMesh(bm)
profiles = {}
for x in (-38.0, 38.0):
    for direction_sign in (-1.0, 1.0):
        key = f"x={x:g},zsign={direction_sign:g}"
        samples = []
        for y in (-1.5, 0.0, 3.0, 4.5, 5.0, 5.4, 5.8, 6.0, 6.1):
            hit = tree.ray_cast(Vector((x, y, 0.0)), Vector((0.0, 0.0, direction_sign)), 80.0)[0]
            samples.append({"y": y, "hit_z": None if hit is None else round(hit.z, 4)})
        profiles[key] = samples
bm.free()
print("K80PRO_CLIP_TIP_PROFILES=" + json.dumps(profiles, ensure_ascii=False))
