"""Measure the retained side-wall inner X boundary on an existing K80 case."""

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
samples = []
for z in (62.0, 65.0, 70.0):
    for y in (-1.6, -1.0, 0.0, 1.0, 3.0, 5.0, 6.0):
        right = tree.ray_cast(Vector((0.0, y, z)), Vector((1.0, 0.0, 0.0)), 60.0)[0]
        left = tree.ray_cast(Vector((0.0, y, z)), Vector((-1.0, 0.0, 0.0)), 60.0)[0]
        samples.append(
            {
                "y_mm": y,
                "z_mm": z,
                "left_inner_x_mm": None if left is None else left.x,
                "right_inner_x_mm": None if right is None else right.x,
            }
        )
bm.free()
print("K80PRO_SIDE_WALL_BOUNDS=" + json.dumps(samples))
