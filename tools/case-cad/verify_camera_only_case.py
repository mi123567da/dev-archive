"""Verify that the K80 Pro case keeps only its camera aperture.

The front phone cavity is intentionally excluded from the word "opening": it
must remain usable, while rear decoration and all perimeter cut-outs must be
closed.
"""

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


CAMERA_CENTER_XZ_MM = (12.75, -54.4)
BACK_PLANE_Y_MM = -3.65
EXPECTED_DIMENSIONS_MM = (77.5, 162.8, 12.3)
CAMERA_INNER_RADIUS_MM = 19.1
CAMERA_OUTER_RADIUS_MM = 22.2


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--blend", required=True, type=Path)
    parser.add_argument("--print-stl", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--object", default="K80pro_Camera_Only")
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def mesh_topology(mesh: bpy.types.Mesh) -> dict[str, object]:
    mesh.calc_loop_triangles()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.normal_update()
    result = {
        "vertices": len(bm.verts),
        "triangles": len(mesh.loop_triangles),
        "boundary_edges": sum(1 for edge in bm.edges if edge.is_boundary),
        "non_manifold_edges": sum(1 for edge in bm.edges if not edge.is_manifold),
        "signed_volume_mm3": float(bm.calc_volume(signed=True)),
    }
    bm.free()
    return result


def mesh_bounds(mesh: bpy.types.Mesh) -> tuple[list[float], list[float], list[float]]:
    mins = [min(vertex.co[index] for vertex in mesh.vertices) for index in range(3)]
    maxs = [max(vertex.co[index] for vertex in mesh.vertices) for index in range(3)]
    return mins, maxs, [maxs[index] - mins[index] for index in range(3)]


def make_tree(mesh: bpy.types.Mesh) -> tuple[bmesh.types.BMesh, BVHTree]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    return bm, BVHTree.FromBMesh(bm)


def rear_hit(tree: BVHTree, x: float, z: float):
    return tree.ray_cast(
        Vector((x, BACK_PLANE_Y_MM - 8.0, z)),
        Vector((0.0, 1.0, 0.0)),
        24.0,
    )[0]


def verify_rear_and_cavity(mesh: bpy.types.Mesh, camera_radius: float) -> dict[str, object]:
    bm, tree = make_tree(mesh)
    cx, cz = CAMERA_CENTER_XZ_MM

    camera_open_failures = []
    for angle_degrees in range(0, 360, 30):
        angle = math.radians(angle_degrees)
        for radius in (0.0, CAMERA_INNER_RADIUS_MM - 0.4):
            hit = rear_hit(tree, cx + math.cos(angle) * radius, cz + math.sin(angle) * radius)
            if hit is not None:
                camera_open_failures.append(
                    {"angle_degrees": angle_degrees, "radius_mm": radius, "hit_y_mm": hit.y}
                )

    camera_surround_failures = []
    for angle_degrees in range(0, 360, 30):
        angle = math.radians(angle_degrees)
        hit = rear_hit(
            tree,
            cx + math.cos(angle) * (CAMERA_OUTER_RADIUS_MM + 0.8),
            cz + math.sin(angle) * (CAMERA_OUTER_RADIUS_MM + 0.8),
        )
        if hit is None or not math.isclose(hit.y, BACK_PLANE_Y_MM, abs_tol=0.06):
            camera_surround_failures.append(
                {
                    "angle_degrees": angle_degrees,
                    "hit_y_mm": None if hit is None else hit.y,
                }
            )

    rear_grid_failures = []
    for z in range(-72, 73, 6):
        for x in range(-30, 31, 6):
            if math.hypot(x - cx, z - cz) <= CAMERA_OUTER_RADIUS_MM + 0.4:
                continue
            hit = rear_hit(tree, float(x), float(z))
            if hit is None or not math.isclose(hit.y, BACK_PLANE_Y_MM, abs_tol=0.06):
                rear_grid_failures.append(
                    {"x_mm": x, "z_mm": z, "hit_y_mm": None if hit is None else hit.y}
                )

    cavity_hit = tree.ray_cast(Vector((0.0, 12.0, 0.0)), Vector((0.0, -1.0, 0.0)), 30.0)[0]
    cavity_first_hit_y = None if cavity_hit is None else float(cavity_hit.y)
    bm.free()
    return {
        "camera_open_failures": camera_open_failures,
        "camera_surround_failures": camera_surround_failures,
        "rear_grid_failures": rear_grid_failures,
        "front_cavity_first_hit_y_mm": cavity_first_hit_y,
        "front_cavity_open": cavity_first_hit_y is not None and cavity_first_hit_y < -1.5,
    }


def verify_camera_frustum(mesh: bpy.types.Mesh) -> dict[str, object]:
    """Compare the retained camera boss against the measured source profile."""
    bm, tree = make_tree(mesh)
    cx, cz = CAMERA_CENTER_XZ_MM
    expected_profile = (
        (18.7, None, 0.0),
        (19.6, -6.15, 0.12),
        (20.5, -5.05, 0.25),
        (21.5, -4.25, 0.22),
        (22.2, -3.72, 0.16),
    )
    samples = []
    failures = []
    for angle_degrees in range(0, 360, 45):
        angle = math.radians(angle_degrees)
        for radius, expected_y, tolerance in expected_profile:
            hit = rear_hit(
                tree,
                cx + math.cos(angle) * radius,
                cz + math.sin(angle) * radius,
            )
            actual_y = None if hit is None else float(hit.y)
            sample = {
                "angle_degrees": angle_degrees,
                "radius_mm": radius,
                "expected_y_mm": expected_y,
                "actual_y_mm": actual_y,
                "tolerance_mm": tolerance,
            }
            samples.append(sample)
            if expected_y is None:
                if actual_y is not None:
                    failures.append(sample)
            elif actual_y is None or not math.isclose(actual_y, expected_y, abs_tol=tolerance):
                failures.append(sample)
    min_y = min(vertex.co.y for vertex in mesh.vertices)
    if not math.isclose(min_y, -6.15, abs_tol=0.08):
        failures.append(
            {
                "measurement": "camera_boss_min_y_mm",
                "expected_y_mm": -6.15,
                "actual_y_mm": min_y,
                "tolerance_mm": 0.08,
            }
        )
    bm.free()
    return {
        "source_inner_diameter_mm": CAMERA_INNER_RADIUS_MM * 2.0,
        "source_outer_diameter_mm": CAMERA_OUTER_RADIUS_MM * 2.0,
        "source_protrusion_depth_mm": 2.5,
        "samples": samples,
        "failures": failures,
    }


def verify_perimeter(mesh: bpy.types.Mesh) -> dict[str, object]:
    bm, tree = make_tree(mesh)
    failures = []
    y_samples = (1.0, 2.0, 3.0, 4.0, 5.0)

    for y in y_samples:
        for z in range(-64, 65, 4):
            right = tree.ray_cast(Vector((48.0, y, float(z))), Vector((-1.0, 0.0, 0.0)), 100.0)[0]
            left = tree.ray_cast(Vector((-48.0, y, float(z))), Vector((1.0, 0.0, 0.0)), 100.0)[0]
            if right is None or right.x < 38.72:
                failures.append(
                    {"side": "right", "y_mm": y, "z_mm": z, "hit_x_mm": None if right is None else right.x}
                )
            if left is None or left.x > -38.72:
                failures.append(
                    {"side": "left", "y_mm": y, "z_mm": z, "hit_x_mm": None if left is None else left.x}
                )

        for x in range(-28, 29, 4):
            top = tree.ray_cast(Vector((float(x), y, 90.0)), Vector((0.0, 0.0, -1.0)), 180.0)[0]
            bottom = tree.ray_cast(Vector((float(x), y, -90.0)), Vector((0.0, 0.0, 1.0)), 180.0)[0]
            if top is None or top.z < 81.37:
                failures.append(
                    {"side": "top", "x_mm": x, "y_mm": y, "hit_z_mm": None if top is None else top.z}
                )
            if bottom is None or bottom.z > -81.37:
                failures.append(
                    {"side": "bottom", "x_mm": x, "y_mm": y, "hit_z_mm": None if bottom is None else bottom.z}
                )

    bm.free()
    return {
        "sample_count": len(y_samples) * (33 * 2 + 15 * 2),
        "surface_requirement": "all perimeter samples hit the original outer envelope within 0.03 mm",
        "failures": failures,
    }


def import_print_stl(path: Path) -> dict[str, object]:
    before = set(bpy.data.objects)
    bpy.ops.wm.stl_import(filepath=str(path))
    imported = [obj for obj in bpy.data.objects if obj not in before and obj.type == "MESH"]
    if len(imported) != 1:
        raise RuntimeError(f"Expected one STL mesh, found {len(imported)}")
    obj = imported[0]
    mins, maxs, dimensions = mesh_bounds(obj.data)
    result = {
        "path": str(path),
        "bounds_min_mm": mins,
        "bounds_max_mm": maxs,
        "dimensions_mm": dimensions,
        **mesh_topology(obj.data),
    }
    bpy.data.objects.remove(obj, do_unlink=True)
    return result


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(args.blend))
    obj = bpy.data.objects.get(args.object)
    if obj is None or obj.type != "MESH":
        raise RuntimeError(f"Missing mesh object {args.object}")

    camera_radius = float(obj.get("camera_opening_radius_mm", 19.35))
    mins, maxs, dimensions = mesh_bounds(obj.data)
    topology = mesh_topology(obj.data)
    rear_and_cavity = verify_rear_and_cavity(obj.data, camera_radius)
    camera_frustum = verify_camera_frustum(obj.data)
    perimeter = verify_perimeter(obj.data)
    print_stl = import_print_stl(args.print_stl)

    failures = []
    if topology["boundary_edges"] or topology["non_manifold_edges"]:
        failures.append("BLEND mesh is not watertight/manifold")
    if topology["signed_volume_mm3"] <= 0.0:
        failures.append("BLEND mesh has non-positive signed volume")
    if rear_and_cavity["camera_open_failures"]:
        failures.append("Camera aperture is partly capped")
    if rear_and_cavity["camera_surround_failures"]:
        failures.append("Camera aperture has an incomplete material surround")
    if rear_and_cavity["rear_grid_failures"]:
        failures.append("Rear surface is not continuously flat outside the camera aperture")
    if not rear_and_cavity["front_cavity_open"]:
        failures.append("Front phone cavity is capped or missing")
    if camera_frustum["failures"]:
        failures.append("Original 44.4 mm outer / 38.2 mm inner camera frustum profile was not preserved")
    if perimeter["failures"]:
        failures.append("One or more non-camera perimeter cut-outs remain open")
    if print_stl["boundary_edges"] or print_stl["non_manifold_edges"]:
        failures.append("Print STL is not watertight/manifold")
    if print_stl["signed_volume_mm3"] <= 0.0:
        failures.append("Print STL has non-positive signed volume")
    if any(
        abs(actual - expected) > 0.08
        for actual, expected in zip(print_stl["dimensions_mm"], EXPECTED_DIMENSIONS_MM)
    ):
        failures.append("Print STL dimensions are unexpected")
    if abs(print_stl["bounds_min_mm"][2]) > 0.04:
        failures.append("Print STL rear face is not resting on Z=0")

    report = {
        "status": "passed" if not failures else "failed",
        "blend": str(args.blend),
        "object": args.object,
        "camera_opening_radius_mm": camera_radius,
        "blend_mesh": {
            "bounds_min_mm": mins,
            "bounds_max_mm": maxs,
            "dimensions_mm": dimensions,
            **topology,
        },
        "rear_and_cavity": rear_and_cavity,
        "camera_frustum": camera_frustum,
        "perimeter": perimeter,
        "print_oriented_stl": print_stl,
        "failures": failures,
    }
    report_path = args.output_dir / "camera_only_verification_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print("K80PRO_CAMERA_ONLY_VERIFICATION=" + json.dumps(report, ensure_ascii=False))
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
