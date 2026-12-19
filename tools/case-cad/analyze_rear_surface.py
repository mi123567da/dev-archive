"""Sample the exterior rear surface of the flattened K80 Pro case."""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-blend", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def main() -> None:
    args = parse_args()
    bpy.ops.wm.open_mainfile(filepath=str(args.input_blend))
    obj = bpy.data.objects.get("K80pro_Flat_Back")
    if obj is None:
        raise RuntimeError("K80pro_Flat_Back not found")

    plane_y = float(obj.get("back_plane_y_mm", -3.65))
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    tree = BVHTree.FromBMesh(bm)

    step = 1.0
    x_min, x_max = -38.0, 38.0
    z_min, z_max = -80.0, 80.0
    width = int(round((x_max - x_min) / step)) + 1
    height = int(round((z_max - z_min) / step)) + 1

    counts = {"plane": 0, "recessed": 0, "open": 0, "protruding": 0}
    recessed_samples: list[dict[str, float]] = []
    pixels = [0.0] * (width * height * 4)

    for row in range(height):
        z = z_min + row * step
        for col in range(width):
            x = x_min + col * step
            hit = tree.ray_cast(Vector((x, plane_y - 20.0, z)), Vector((0.0, 1.0, 0.0)), 50.0)
            location = hit[0]
            idx = ((height - 1 - row) * width + col) * 4
            if location is None:
                category = "open"
                rgba = (0.02, 0.02, 0.02, 1.0)
            else:
                delta = location.y - plane_y
                if math.isclose(delta, 0.0, abs_tol=0.02):
                    category = "plane"
                    rgba = (0.08, 0.70, 0.18, 1.0)
                elif delta > 0.02:
                    category = "recessed"
                    normalized = min(delta / 6.0, 1.0)
                    rgba = (0.10, 0.25 + 0.55 * normalized, 1.0, 1.0)
                    if -65.0 <= z <= 5.0:
                        recessed_samples.append({"x": x, "z": z, "surface_y": location.y, "depth": delta})
                else:
                    category = "protruding"
                    rgba = (1.0, 0.10, 0.05, 1.0)
            counts[category] += 1
            pixels[idx : idx + 4] = rgba

    image = bpy.data.images.new("RearSurfaceAnalysis", width=width, height=height)
    image.pixels = pixels
    image.file_format = "PNG"
    image.filepath_raw = str(args.output.with_suffix(".png"))
    image.save()

    lower_recessed = [item for item in recessed_samples if -50.0 <= item["z"] <= -5.0]
    report = {
        "input_blend": str(args.input_blend),
        "back_plane_y_mm": plane_y,
        "grid": {"step_mm": step, "width": width, "height": height},
        "counts": counts,
        "lower_feature_region": {
            "sample_count": len(lower_recessed),
            "x_min": min((item["x"] for item in lower_recessed), default=None),
            "x_max": max((item["x"] for item in lower_recessed), default=None),
            "z_min": min((item["z"] for item in lower_recessed), default=None),
            "z_max": max((item["z"] for item in lower_recessed), default=None),
            "max_recess_depth_mm": max((item["depth"] for item in lower_recessed), default=0.0),
        },
        "heatmap_png": str(args.output.with_suffix(".png")),
    }
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    bm.free()
    print("REAR_SURFACE_REPORT=" + json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
