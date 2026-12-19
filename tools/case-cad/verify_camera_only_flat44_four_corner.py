"""Verify the flat-44 K80 Pro case after reducing its rim to four corner clips."""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import verify_camera_only_case as base  # noqa: E402
import verify_camera_only_flat44_case as flat44  # noqa: E402


OBJECT_NAME = "K80pro_Flat44_Four_Corner_10mm"
EXPECTED_PRINT_DIMENSIONS_MM = (77.5, 162.8, 9.8)
CASE_HALF_WIDTH_MM = 38.75
CASE_HALF_HEIGHT_MM = 81.4
NOMINAL_CORNER_ARM_MM = 10.0
ROUNDOVER_RADIUS_MM = 4.0


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--blend", required=True, type=Path)
    parser.add_argument("--print-stl", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--object", default=OBJECT_NAME)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def side_hit(tree, side: float, y: float, z: float):
    return tree.ray_cast(
        Vector((side * 48.0, y, z)), Vector((-side, 0.0, 0.0)), 100.0
    )[0]


def horizontal_hit(tree, side: float, x: float, y: float):
    return tree.ray_cast(
        Vector((x, y, side * 90.0)), Vector((0.0, 0.0, -side)), 180.0
    )[0]


def raised_rim_hit(tree, x: float, z: float):
    """Probe the upright rim from just above the flat backplate."""
    return tree.ray_cast(Vector((x, -1.60, z)), Vector((0.0, 1.0, 0.0)), 12.0)[0]


def is_near_side(hit, side: float) -> bool:
    return hit is not None and side * hit.x >= 38.60


def is_near_horizontal(hit, side: float) -> bool:
    return hit is not None and side * hit.z >= 81.20


def verify_four_corner_rim(obj: bpy.types.Object) -> dict[str, object]:
    bm, tree = base.make_tree(obj.data)
    central_open_failures = []
    corner_retention_failures = []
    roundover_failures = []

    # No straight upright wall may remain between the four approximately 10 mm clips.
    for y in (0.0, 2.0, 4.0, 5.5):
        for z in range(-66, 67, 6):
            for side in (-1.0, 1.0):
                hit = side_hit(tree, side, y, float(z))
                if is_near_side(hit, side):
                    central_open_failures.append(
                        {"edge": "left" if side < 0 else "right", "y_mm": y, "z_mm": z}
                    )
        for x in range(-24, 25, 6):
            for side in (-1.0, 1.0):
                hit = horizontal_hit(tree, side, float(x), y)
                if is_near_horizontal(hit, side):
                    central_open_failures.append(
                        {"edge": "bottom" if side < 0 else "top", "x_mm": x, "y_mm": y}
                    )

    # Each corner must retain both adjacent arms, measured about 5 mm in from the corner.
    for y in (0.0, 2.0, 4.0):
        for x_side in (-1.0, 1.0):
            for z_side in (-1.0, 1.0):
                # The source case's outer phone corners are rounded in plan, so
                # probe through the retained wall itself rather than requiring
                # the surface to reach the rectangular bounding-box envelope.
                # z=74 mm stays on the source case's straight side before its
                # pre-existing plan-view corner radius begins.
                side_arm_hit = raised_rim_hit(tree, x_side * 38.0, z_side * 74.0)
                top_arm_hit = raised_rim_hit(tree, x_side * (CASE_HALF_WIDTH_MM - 5.0), z_side * 80.0)
                if side_arm_hit is None:
                    corner_retention_failures.append(
                        {"corner": [x_side, z_side], "arm": "vertical", "y_mm": y}
                    )
                if top_arm_hit is None:
                    corner_retention_failures.append(
                        {"corner": [x_side, z_side], "arm": "horizontal", "y_mm": y}
                    )

    # A square-cut tip is present at both heights. A 4 mm quarter-circle relief is
    # present near the rear but disappears at the lip, which proves the large roundover.
    side_tip_offset = CASE_HALF_HEIGHT_MM - NOMINAL_CORNER_ARM_MM + 0.8
    horizontal_tip_offset = CASE_HALF_WIDTH_MM - NOMINAL_CORNER_ARM_MM + 0.8
    for side in (-1.0, 1.0):
        for tip in (-1.0, 1.0):
            low = side_hit(tree, side, 0.0, tip * side_tip_offset)
            high = side_hit(tree, side, 5.5, tip * side_tip_offset)
            if not is_near_side(low, side) or is_near_side(high, side):
                roundover_failures.append(
                    {"edge": "vertical", "side": side, "tip": tip, "low_present": is_near_side(low, side), "high_present": is_near_side(high, side)}
                )
            low = horizontal_hit(tree, tip, side * horizontal_tip_offset, 0.0)
            high = horizontal_hit(tree, tip, side * horizontal_tip_offset, 5.5)
            if not is_near_horizontal(low, tip) or is_near_horizontal(high, tip):
                roundover_failures.append(
                    {"edge": "horizontal", "side": side, "tip": tip, "low_present": is_near_horizontal(low, tip), "high_present": is_near_horizontal(high, tip)}
                )

    nominal_arm = obj.get("corner_arm_nominal_length_mm")
    roundover_radius = obj.get("clip_tip_roundover_radius_mm")
    property_failures = []
    if nominal_arm is None or not math.isclose(float(nominal_arm), NOMINAL_CORNER_ARM_MM, abs_tol=0.05):
        property_failures.append({"corner_arm_nominal_length_mm": nominal_arm})
    if roundover_radius is None or not math.isclose(float(roundover_radius), ROUNDOVER_RADIUS_MM, abs_tol=0.05):
        property_failures.append({"clip_tip_roundover_radius_mm": roundover_radius})

    bm.free()
    return {
        "nominal_corner_arm_mm": NOMINAL_CORNER_ARM_MM,
        "roundover_radius_mm": ROUNDOVER_RADIUS_MM,
        "central_open_failures": central_open_failures,
        "corner_retention_failures": corner_retention_failures,
        "roundover_failures": roundover_failures,
        "property_failures": property_failures,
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
    flat_geometry = flat44.verify_flat_44(obj.data)
    four_corner = verify_four_corner_rim(obj)
    print_stl = base.import_print_stl(args.print_stl)
    failures = []
    if topology["boundary_edges"] or topology["non_manifold_edges"] or topology["signed_volume_mm3"] <= 0.0:
        failures.append("BLEND mesh is not a positive watertight manifold")
    if not flat_geometry["diameter_passed"] or flat_geometry["opening_failures"] or flat_geometry["surround_failures"]:
        failures.append("The straight 44.0 mm camera hole changed")
    if flat_geometry["rear_grid_failures"] or flat_geometry["vertices_below_flat_rear_plane"]:
        failures.append("The flat rear face changed or protrudes")
    if not flat_geometry["front_cavity_open"]:
        failures.append("The phone cavity is capped")
    if four_corner["central_open_failures"]:
        failures.append("Straight upright perimeter wall remains between corner clips")
    if four_corner["corner_retention_failures"]:
        failures.append("One or more 10 mm corner-clip arms are missing")
    if four_corner["roundover_failures"]:
        failures.append("One or more clip tips lacks the specified large roundover")
    if four_corner["property_failures"]:
        failures.append("Corner length or roundover metadata is incorrect")
    if print_stl["boundary_edges"] or print_stl["non_manifold_edges"]:
        failures.append("Print STL is not watertight/manifold")
    if any(abs(actual - expected) > 0.08 for actual, expected in zip(print_stl["dimensions_mm"], EXPECTED_PRINT_DIMENSIONS_MM)):
        failures.append("Print STL dimensions are unexpected")
    if abs(print_stl["bounds_min_mm"][2]) > 0.04:
        failures.append("Print STL does not rest on Z=0")

    report = {
        "status": "passed" if not failures else "failed",
        "blend": str(args.blend),
        "object": args.object,
        "blend_mesh": {"bounds_min_mm": mins, "bounds_max_mm": maxs, "dimensions_mm": dimensions, **topology},
        "flat_44_geometry": flat_geometry,
        "four_corner_rim": four_corner,
        "print_oriented_stl": print_stl,
        "failures": failures,
    }
    report_path = args.output_dir / "flat44_four_corner_verification_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print("K80PRO_FLAT44_FOUR_CORNER_VERIFICATION=" + json.dumps(report, ensure_ascii=False))
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
