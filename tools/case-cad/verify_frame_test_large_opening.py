"""Independently verify the large-opening K80 Pro frame-test outputs."""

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


OBJECT_NAME = "K80pro_Frame_Test_Large_Opening"
PLANE_Y_MM = -3.65


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--blend", required=True, type=Path)
    parser.add_argument("--print-stl", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def topology(mesh: bpy.types.Mesh) -> dict[str, object]:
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


def bounds(mesh: bpy.types.Mesh) -> tuple[list[float], list[float], list[float]]:
    mins = [min(vertex.co[index] for vertex in mesh.vertices) for index in range(3)]
    maxs = [max(vertex.co[index] for vertex in mesh.vertices) for index in range(3)]
    return mins, maxs, [maxs[index] - mins[index] for index in range(3)]


def rear_surface_checks(mesh: bpy.types.Mesh) -> dict[str, object]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    tree = BVHTree.FromBMesh(bm)

    def rear_hit(x: float, z: float):
        return tree.ray_cast(Vector((x, PLANE_Y_MM - 10.0, z)), Vector((0.0, 1.0, 0.0)), 30.0)[0]

    opening_failures = []
    opening_samples = 0
    for x in range(-24, 25, 6):
        for z in range(-53, 56, 6):
            opening_samples += 1
            hit = rear_hit(float(x), float(z))
            if hit is not None:
                opening_failures.append({"x": x, "z": z, "hit_y": hit.y})

    ring_failures = []
    ring_samples = [(-33.0, 0.0), (33.0, 0.0), (0.0, -73.0), (0.0, 73.0)]
    for x, z in ring_samples:
        hit = rear_hit(x, z)
        if hit is None or not math.isclose(hit.y, PLANE_Y_MM, abs_tol=0.04):
            ring_failures.append({"x": x, "z": z, "hit_y": None if hit is None else hit.y})

    camera_hit = rear_hit(flat.CAMERA_CENTER_XZ_MM[0], flat.CAMERA_CENTER_XZ_MM[1])
    bm.free()
    return {
        "opening_sample_count": opening_samples,
        "opening_failures": opening_failures,
        "retained_ring_failures": ring_failures,
        "camera_region_open_and_connected": camera_hit is None,
        "vertices_below_rear_plane": sum(1 for vertex in mesh.vertices if vertex.co.y < PLANE_Y_MM - 0.04),
    }


def import_stl(stl_path: Path) -> dict[str, object]:
    existing = set(bpy.data.objects)
    bpy.ops.wm.stl_import(filepath=str(stl_path))
    imported = [obj for obj in bpy.data.objects if obj not in existing and obj.type == "MESH"]
    if len(imported) != 1:
        raise RuntimeError(f"Expected one imported STL object, found {len(imported)}")
    obj = imported[0]
    mesh_topology = topology(obj.data)
    mins, maxs, dimensions = bounds(obj.data)
    result = {
        "path": str(stl_path),
        "bounds_min_mm": mins,
        "bounds_max_mm": maxs,
        "dimensions_mm": dimensions,
        **mesh_topology,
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

    blend_topology = topology(obj.data)
    mins, maxs, dimensions = bounds(obj.data)
    surface = rear_surface_checks(obj.data)
    stl = import_stl(args.print_stl)

    failures = []
    if blend_topology["boundary_edges"] or blend_topology["non_manifold_edges"]:
        failures.append("BLEND mesh is not watertight/manifold")
    if blend_topology["signed_volume_mm3"] <= 0.0:
        failures.append("BLEND mesh has non-positive volume")
    if surface["opening_failures"]:
        failures.append("Large rear opening contains residual geometry")
    if surface["retained_ring_failures"]:
        failures.append("Retained rear support ring is incomplete")
    if not surface["camera_region_open_and_connected"]:
        failures.append("Camera region is not connected to the large opening")
    if surface["vertices_below_rear_plane"]:
        failures.append("Geometry protrudes below the rear plane")
    if stl["boundary_edges"] or stl["non_manifold_edges"]:
        failures.append("Print-oriented STL is not watertight/manifold")
    expected_dimensions = (77.5, 162.8, 9.8)
    if any(abs(actual - expected) > 0.05 for actual, expected in zip(stl["dimensions_mm"], expected_dimensions)):
        failures.append("Print-oriented STL dimensions are unexpected")
    if abs(stl["bounds_min_mm"][2]) > 0.03:
        failures.append("Print-oriented STL rear face is not at Z=0")

    solid_back_volume_mm3 = 22519.889812962138
    report = {
        "status": "passed" if not failures else "failed",
        "blend": str(args.blend),
        "blend_mesh": {
            "bounds_min_mm": mins,
            "bounds_max_mm": maxs,
            "dimensions_mm": dimensions,
            **blend_topology,
        },
        "rear_surface": surface,
        "print_oriented_stl": stl,
        "estimated_geometry_volume_reduction_percent_vs_solid_back": round(
            (1.0 - blend_topology["signed_volume_mm3"] / solid_back_volume_mm3) * 100.0,
            2,
        ),
        "failures": failures,
    }
    report_path = args.output_dir / "frame_test_large_opening_verification_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print("K80PRO_FRAME_TEST_VERIFICATION=" + json.dumps(report, ensure_ascii=False))
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
