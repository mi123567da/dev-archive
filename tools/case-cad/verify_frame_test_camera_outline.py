"""Verify the final camera-outline-preserving material-saving test case."""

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

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_flat_back as flat  # noqa: E402


OBJECT_NAME = "K80pro_Frame_Test_Camera_Outline"
PLANE_Y_MM = -3.65
OPENING_MIN_Z_MM = -28.0
OPENING_MAX_Z_MM = 70.0


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--blend", required=True, type=Path)
    parser.add_argument("--print-stl", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def mesh_info(mesh: bpy.types.Mesh) -> dict[str, object]:
    mesh.calc_loop_triangles()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.normal_update()
    result = {
        "vertices": len(mesh.vertices),
        "triangles": len(mesh.loop_triangles),
        "boundary_edges": sum(1 for edge in bm.edges if len(edge.link_faces) == 1),
        "non_manifold_edges": sum(1 for edge in bm.edges if not edge.is_manifold),
        "signed_volume_mm3": float(bm.calc_volume(signed=True)),
    }
    bm.free()
    return result


def mesh_bounds(mesh: bpy.types.Mesh) -> tuple[list[float], list[float], list[float]]:
    mins = [min(vertex.co[index] for vertex in mesh.vertices) for index in range(3)]
    maxs = [max(vertex.co[index] for vertex in mesh.vertices) for index in range(3)]
    return mins, maxs, [maxs[index] - mins[index] for index in range(3)]


def surface_checks(mesh: bpy.types.Mesh) -> dict[str, object]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    tree = BVHTree.FromBMesh(bm)

    def hit(x: float, z: float):
        return tree.ray_cast(Vector((x, PLANE_Y_MM - 10.0, z)), Vector((0.0, 1.0, 0.0)), 30.0)[0]

    opening_failures = []
    opening_samples = 0
    for x in range(-24, 25, 6):
        for z in range(-20, 63, 6):
            opening_samples += 1
            location = hit(float(x), float(z))
            if location is not None:
                opening_failures.append({"x": x, "z": z, "hit_y": location.y})

    bridge_failures = []
    for x in (-24.0, -12.0, 0.0, 12.0, 24.0):
        location = hit(x, -31.5)
        if location is None or not math.isclose(location.y, PLANE_Y_MM, abs_tol=0.04):
            bridge_failures.append({"x": x, "z": -31.5, "hit_y": None if location is None else location.y})

    cx, cz = flat.CAMERA_CENTER_XZ_MM
    camera_center_open = hit(cx, cz) is None
    camera_outline_failures = []
    for degrees in range(0, 360, 30):
        angle = math.radians(degrees)
        x = cx + math.cos(angle) * 22.0
        z = cz + math.sin(angle) * 22.0
        location = hit(x, z)
        if location is None or not math.isclose(location.y, PLANE_Y_MM, abs_tol=0.04):
            camera_outline_failures.append(
                {"degrees": degrees, "x": x, "z": z, "hit_y": None if location is None else location.y}
            )

    bm.free()
    return {
        "opening_bounds_z_mm": [OPENING_MIN_Z_MM, OPENING_MAX_Z_MM],
        "large_opening_sample_count": opening_samples,
        "large_opening_failures": opening_failures,
        "bridge_width_mm_approx": 7.0,
        "bridge_failures": bridge_failures,
        "camera_center_open": camera_center_open,
        "camera_outline_sample_count": 12,
        "camera_outline_failures": camera_outline_failures,
        "vertices_below_rear_plane": sum(1 for vertex in mesh.vertices if vertex.co.y < PLANE_Y_MM - 0.04),
    }


def import_print_stl(path: Path) -> dict[str, object]:
    before = set(bpy.data.objects)
    bpy.ops.wm.stl_import(filepath=str(path))
    imported = [obj for obj in bpy.data.objects if obj not in before and obj.type == "MESH"]
    if len(imported) != 1:
        raise RuntimeError(f"Expected one imported STL object, found {len(imported)}")
    obj = imported[0]
    mins, maxs, dimensions = mesh_bounds(obj.data)
    result = {
        "path": str(path),
        "bounds_min_mm": mins,
        "bounds_max_mm": maxs,
        "dimensions_mm": dimensions,
        **mesh_info(obj.data),
    }
    bpy.data.objects.remove(obj, do_unlink=True)
    return result


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(args.blend))
    obj = bpy.data.objects.get(OBJECT_NAME)
    if obj is None or obj.type != "MESH":
        raise RuntimeError(f"Missing mesh object {OBJECT_NAME}")

    info = mesh_info(obj.data)
    mins, maxs, dimensions = mesh_bounds(obj.data)
    surfaces = surface_checks(obj.data)
    stl = import_print_stl(args.print_stl)
    failures = []
    if info["boundary_edges"] or info["non_manifold_edges"] or info["signed_volume_mm3"] <= 0.0:
        failures.append("BLEND mesh is not a positive watertight manifold")
    if surfaces["large_opening_failures"]:
        failures.append("Large opening contains residual geometry")
    if surfaces["bridge_failures"]:
        failures.append("Camera-to-opening support bridge is incomplete")
    if not surfaces["camera_center_open"]:
        failures.append("Camera opening is capped")
    if surfaces["camera_outline_failures"]:
        failures.append("Camera/flash outline region is incomplete")
    if surfaces["vertices_below_rear_plane"]:
        failures.append("Geometry protrudes below the rear plane")
    if stl["boundary_edges"] or stl["non_manifold_edges"] or stl["signed_volume_mm3"] <= 0.0:
        failures.append("Print STL is not a positive watertight manifold")
    if any(abs(actual - expected) > 0.05 for actual, expected in zip(stl["dimensions_mm"], (77.5, 162.8, 9.8))):
        failures.append("Print STL dimensions are unexpected")
    if abs(stl["bounds_min_mm"][2]) > 0.03:
        failures.append("Print STL is not placed rear-face-down at Z=0")

    report = {
        "status": "passed" if not failures else "failed",
        "blend": str(args.blend),
        "blend_mesh": {"bounds_min_mm": mins, "bounds_max_mm": maxs, "dimensions_mm": dimensions, **info},
        "surface_checks": surfaces,
        "print_oriented_stl": stl,
        "estimated_geometry_volume_reduction_percent_vs_solid_back": round(
            (1.0 - info["signed_volume_mm3"] / 22519.889812962138) * 100.0,
            2,
        ),
        "failures": failures,
    }
    report_path = args.output_dir / "frame_test_camera_outline_verification_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print("K80PRO_CAMERA_OUTLINE_VERIFICATION=" + json.dumps(report, ensure_ascii=False))
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
