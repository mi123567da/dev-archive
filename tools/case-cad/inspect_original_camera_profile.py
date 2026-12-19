#!/usr/bin/env python3
"""Measure radial surface bands around the original K80 Pro camera opening."""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree


CAMERA_CENTER_XZ_MM = (12.75, -54.4)
BACK_PLANE_Y_MM = -3.65


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-blend", required=True, type=Path)
    parser.add_argument("--object", default="K80pro_Optimized")
    parser.add_argument("--report", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def first_hit_y(tree: BVHTree, x: float, z: float, from_y: float, direction_y: float) -> float | None:
    hit = tree.ray_cast(Vector((x, from_y, z)), Vector((0.0, direction_y, 0.0)), 50.0)
    return None if hit[0] is None else float(hit[0].y)


def rear_state(y: float | None) -> str:
    if y is None:
        return "open"
    if y < BACK_PLANE_Y_MM - 0.08:
        return "rear_protrusion"
    if abs(y - BACK_PLANE_Y_MM) <= 0.08:
        return "rear_plane"
    return "rear_recess_or_side"


def compress(samples: list[dict]) -> list[dict]:
    bands: list[dict] = []
    for sample in samples:
        if not bands or bands[-1]["state"] != sample["state"]:
            bands.append(
                {
                    "state": sample["state"],
                    "radius_start_mm": sample["radius_mm"],
                    "radius_end_mm": sample["radius_mm"],
                    "rear_y_min_mm": sample["rear_y_mm"],
                    "rear_y_max_mm": sample["rear_y_mm"],
                    "interior_y_min_mm": sample["interior_y_mm"],
                    "interior_y_max_mm": sample["interior_y_mm"],
                }
            )
            continue
        band = bands[-1]
        band["radius_end_mm"] = sample["radius_mm"]
        for prefix, value in (("rear_y", sample["rear_y_mm"]), ("interior_y", sample["interior_y_mm"])):
            if value is None:
                continue
            min_key = prefix + "_min_mm"
            max_key = prefix + "_max_mm"
            band[min_key] = value if band[min_key] is None else min(band[min_key], value)
            band[max_key] = value if band[max_key] is None else max(band[max_key], value)
    return bands


def main() -> None:
    args = parse_args()
    bpy.ops.wm.open_mainfile(filepath=str(args.input_blend))
    obj = bpy.data.objects.get(args.object)
    if obj is None or obj.type != "MESH":
        raise RuntimeError(f"Mesh object not found: {args.object}")
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    tree = BVHTree.FromBMesh(bm)
    cx, cz = CAMERA_CENTER_XZ_MM
    profiles = []
    for angle_degrees in range(0, 360, 45):
        angle = math.radians(angle_degrees)
        samples = []
        for index in range(121):
            radius = 15.0 + index * 0.1
            x = cx + math.cos(angle) * radius
            z = cz + math.sin(angle) * radius
            rear_y = first_hit_y(tree, x, z, -20.0, 1.0)
            interior_y = first_hit_y(tree, x, z, 20.0, -1.0)
            samples.append(
                {
                    "radius_mm": round(radius, 3),
                    "state": rear_state(rear_y),
                    "rear_y_mm": None if rear_y is None else round(rear_y, 4),
                    "interior_y_mm": None if interior_y is None else round(interior_y, 4),
                }
            )
        profiles.append({"angle_degrees": angle_degrees, "bands": compress(samples)})

    report = {
        "input_blend": str(args.input_blend.resolve()),
        "object": obj.name,
        "camera_center_xz_mm": list(CAMERA_CENTER_XZ_MM),
        "back_plane_y_mm": BACK_PLANE_Y_MM,
        "profiles": profiles,
    }
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print("K80PRO_CAMERA_PROFILE=" + json.dumps(report, ensure_ascii=False))
    bm.free()


if __name__ == "__main__":
    main()
