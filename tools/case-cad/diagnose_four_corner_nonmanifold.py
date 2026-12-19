"""Locate residual non-manifold edges in the four-corner case."""

from __future__ import annotations

import json
import sys

import bmesh
import bpy


blend_path = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.open_mainfile(filepath=blend_path)
obj = bpy.data.objects["K80pro_Four_Corner_Case"]
bm = bmesh.new()
bm.from_mesh(obj.data)
bm.normal_update()
items = []
for edge in bm.edges:
    if edge.is_manifold:
        continue
    midpoint = (edge.verts[0].co + edge.verts[1].co) * 0.5
    items.append(
        {
            "midpoint_mm": [round(midpoint.x, 5), round(midpoint.y, 5), round(midpoint.z, 5)],
            "boundary": edge.is_boundary,
            "linked_faces": len(edge.link_faces),
            "length_mm": round(edge.calc_length(), 6),
        }
    )
bm.free()
print("K80PRO_NONMANIFOLD=" + json.dumps(items, ensure_ascii=False))
