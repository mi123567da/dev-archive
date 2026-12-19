"""Verify a flat K80 Pro case with one straight Ø44 mm camera hole."""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
import verify_camera_only_case as base  # noqa: E402


OBJECT_NAME = "K80pro_Camera_Only_Flat44"
TARGET_RADIUS_MM = 22.0
EXPECTED_PRINT_DIMENSIONS_MM = (77.5, 162.8, 9.8)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--blend", required=True, type=Path)
    parser.add_argument("--print-stl", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--object", default=OBJECT_NAME)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def verify_flat_44(mesh: bpy.types.Mesh) -> dict[str, object]:
    bm, tree = base.make_tree(mesh)
    cx, cz = base.CAMERA_CENTER_XZ_MM
    opening_failures = []
    surround_failures = []
    measured_diameters = []

    for angle_degrees in range(0, 360, 15):
        angle = math.radians(angle_degrees)
        for radius in (0.0, 10.0, 20.0, 21.75):
            hit = base.rear_hit(
                tree,
                cx + math.cos(angle) * radius,
                cz + math.sin(angle) * radius,
            )
            if hit is not None:
                opening_failures.append(
                    {"angle_degrees": angle_degrees, "radius_mm": radius, "hit_y_mm": hit.y}
                )
        for radius in (22.25, 22.5):
            hit = base.rear_hit(
                tree,
                cx + math.cos(angle) * radius,
                cz + math.sin(angle) * radius,
            )
            if hit is None or not math.isclose(hit.y, base.BACK_PLANE_Y_MM, abs_tol=0.05):
                surround_failures.append(
                    {
                        "angle_degrees": angle_degrees,
                        "radius_mm": radius,
                        "hit_y_mm": None if hit is None else hit.y,
                    }
                )

        first_solid_radius = None
        for index in range(201):
            radius = 20.0 + index * 0.02
            hit = base.rear_hit(
                tree,
                cx + math.cos(angle) * radius,
                cz + math.sin(angle) * radius,
            )
            if hit is not None:
                first_solid_radius = radius
                break
        measured_diameters.append(
            {"angle_degrees": angle_degrees, "diameter_mm": None if first_solid_radius is None else first_solid_radius * 2.0}
        )

    rear_grid_failures = []
    for z in range(-72, 73, 6):
        for x in range(-30, 31, 6):
            if math.hypot(x - cx, z - cz) <= TARGET_RADIUS_MM + 0.25:
                continue
            hit = base.rear_hit(tree, float(x), float(z))
            if hit is None or not math.isclose(hit.y, base.BACK_PLANE_Y_MM, abs_tol=0.05):
                rear_grid_failures.append(
                    {"x_mm": x, "z_mm": z, "hit_y_mm": None if hit is None else hit.y}
                )

    cavity_hit = tree.ray_cast(
        base.Vector((0.0, 12.0, 0.0)),
        base.Vector((0.0, -1.0, 0.0)),
        30.0,
    )[0]
    cavity_y = None if cavity_hit is None else float(cavity_hit.y)
    protruding_vertices = sum(1 for vertex in mesh.vertices if vertex.co.y < base.BACK_PLANE_Y_MM - 0.04)
    diameters = [item["diameter_mm"] for item in measured_diameters if item["diameter_mm"] is not None]
    diameter_min = None if not diameters else min(diameters)
    diameter_max = None if not diameters else max(diameters)
    diameter_mean = None if not diameters else sum(diameters) / len(diameters)
    diameter_passed = (
        len(diameters) == 24
        and 43.96 <= diameter_mean <= 44.08
        and diameter_max - diameter_min <= 0.08
    )
    bm.free()
    return {
        "target_diameter_mm": 44.0,
        "measured_diameters": measured_diameters,
        "diameter_min_mm": diameter_min,
        "diameter_max_mm": diameter_max,
        "diameter_mean_mm": diameter_mean,
        "diameter_passed": diameter_passed,
        "opening_failures": opening_failures,
        "surround_failures": surround_failures,
        "rear_grid_failures": rear_grid_failures,
        "vertices_below_flat_rear_plane": protruding_vertices,
        "front_cavity_first_hit_y_mm": cavity_y,
        "front_cavity_open": cavity_y is not None and cavity_y < -1.5,
    }


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(args.blend))
    obj = bpy.data.objects.get(args.object)
    if obj is None or obj.type != "MESH":
        raise RuntimeError(f"Missing mesh object {args.object}")

    mins, maxs, dimensions = base.mesh_bounds(obj.data)
    topology = base.mesh_topology(obj.data)
    geometry = verify_flat_44(obj.data)
    perimeter = base.verify_perimeter(obj.data)
    print_stl = base.import_print_stl(args.print_stl)
    failures = []
    if topology["boundary_edges"] or topology["non_manifold_edges"]:
        failures.append("BLEND mesh is not watertight/manifold")
    if topology["signed_volume_mm3"] <= 0.0:
        failures.append("BLEND mesh has non-positive signed volume")
    if not geometry["diameter_passed"]:
        failures.append("Camera hole is not a uniform 44.0 mm diameter")
    if geometry["opening_failures"] or geometry["surround_failures"]:
        failures.append("Camera hole boundary is incomplete or misplaced")
    if geometry["rear_grid_failures"]:
        failures.append("Rear face or camera border is not flat")
    if geometry["vertices_below_flat_rear_plane"]:
        failures.append("Rear face contains a protrusion")
    if not geometry["front_cavity_open"]:
        failures.append("Front phone cavity is capped")
    if perimeter["failures"]:
        failures.append("A non-camera perimeter cut-out remains")
    if print_stl["boundary_edges"] or print_stl["non_manifold_edges"]:
        failures.append("Print STL is not watertight/manifold")
    if any(
        abs(actual - expected) > 0.08
        for actual, expected in zip(print_stl["dimensions_mm"], EXPECTED_PRINT_DIMENSIONS_MM)
    ):
        failures.append("Print STL dimensions are unexpected")
    if abs(print_stl["bounds_min_mm"][2]) > 0.04:
        failures.append("Print STL does not rest on Z=0")

    report = {
        "status": "passed" if not failures else "failed",
        "blend": str(args.blend),
        "object": args.object,
        "blend_mesh": {"bounds_min_mm": mins, "bounds_max_mm": maxs, "dimensions_mm": dimensions, **topology},
        "flat_44_geometry": geometry,
        "perimeter": perimeter,
        "print_oriented_stl": print_stl,
        "failures": failures,
    }
    report_path = args.output_dir / "camera_only_flat44_verification_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print("K80PRO_CAMERA_ONLY_FLAT44_VERIFICATION=" + json.dumps(report, ensure_ascii=False))
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
