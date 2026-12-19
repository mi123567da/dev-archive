"""Acceptance checks for the four-corner K80 Pro test case."""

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


OBJECT_NAME = "K80pro_Four_Corner_Case"
CAMERA_CENTER_XZ_MM = (12.75, -54.4)
CAMERA_CLEAR_RADIUS_MM = 19.65
CASE_HALF_WIDTH_MM = 38.75
CASE_HALF_HEIGHT_MM = 81.4
ORIGINAL_FRONT_Y_MM = 6.15
RETENTION_HEIGHT_RAISE_MM = 0.70
EXPECTED_FRONT_Y_MM = ORIGINAL_FRONT_Y_MM + RETENTION_HEIGHT_RAISE_MM
EXPECTED_PRINT_HEIGHT_MM = 10.50
BOTTOM_OPENING_HALF_WIDTH_MM = 31.0
THREE_SIDE_FRAME_WIDTH_MM = CASE_HALF_HEIGHT_MM + CAMERA_CENTER_XZ_MM[1] - CAMERA_CLEAR_RADIUS_MM
EXPECTED_BALANCED_OPENING_BOUNDS_XZ_MM = (
    -CASE_HALF_WIDTH_MM + THREE_SIDE_FRAME_WIDTH_MM,
    CAMERA_CENTER_XZ_MM[0] + CAMERA_CLEAR_RADIUS_MM,
    CAMERA_CENTER_XZ_MM[1] - CAMERA_CLEAR_RADIUS_MM,
    -(CAMERA_CENTER_XZ_MM[1] - CAMERA_CLEAR_RADIUS_MM),
)
BACK_PLANE_Y_MM = -3.65
SIDE_OPEN_Z_SAMPLES_MM = (-40.0, -20.0, 0.0, 20.0, 40.0)
CORNER_RETAIN_Z_SAMPLES_MM = (-70.0, 70.0)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--blend", required=True, type=Path)
    parser.add_argument("--print-stl", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def mesh_stats(mesh: bpy.types.Mesh) -> dict[str, object]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.normal_update()
    xs = [vertex.co.x for vertex in bm.verts]
    ys = [vertex.co.y for vertex in bm.verts]
    zs = [vertex.co.z for vertex in bm.verts]
    result = {
        "vertices": len(bm.verts),
        "triangles": sum(max(0, len(face.verts) - 2) for face in bm.faces),
        "boundary_edges": sum(1 for edge in bm.edges if edge.is_boundary),
        "non_manifold_edges": sum(1 for edge in bm.edges if not edge.is_manifold),
        "signed_volume_mm3": float(bm.calc_volume(signed=True)),
        "bounds_min_mm": [min(xs), min(ys), min(zs)],
        "bounds_max_mm": [max(xs), max(ys), max(zs)],
    }
    bm.free()
    return result


def geometry_checks(obj: bpy.types.Object) -> dict[str, object]:
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    tree = BVHTree.FromBMesh(bm)

    def rear_hit(x: float, z: float):
        return tree.ray_cast(Vector((x, BACK_PLANE_Y_MM - 8.0, z)), Vector((0.0, 1.0, 0.0)), 24.0)[0]

    def raised_side_hit(x: float, z: float):
        return tree.ray_cast(Vector((x, -1.60, z)), Vector((0.0, 1.0, 0.0)), 12.0)[0]

    failures: list[str] = []
    camera_radius = float(obj.get("camera_clear_radius_mm", 0.0))
    camera_reference_radius = float(obj.get("camera_reference_radius_mm", 0.0))
    large_corner_radius = float(obj.get("large_opening_corner_radius_mm", 0.0))
    combined_opening = bool(obj.get("camera_and_back_opening_combined", False))
    combined_bounds = list(obj.get("combined_opening_bounds_xz_mm", []))
    camera_corner_center = list(obj.get("combined_camera_corner_center_xz_mm", []))
    clip_tip_roundover_radius = float(obj.get("clip_tip_roundover_radius_mm", 0.0))
    clip_rear_fillet_radius = float(obj.get("clip_rear_fillet_radius_mm", 0.0))
    retention_height_raise = float(obj.get("retention_height_raise_mm", 0.0))
    bottom_center_open = bool(obj.get("bottom_center_open", False))
    bottom_opening_half_width = float(obj.get("bottom_opening_half_width_mm", 0.0))
    bottom_tip_roundover_radius = float(obj.get("bottom_tip_roundover_radius_mm", 0.0))
    corner_retainer_length = float(obj.get("corner_retainer_nominal_length_mm", 0.0))

    if not (19.45 <= camera_radius <= 19.85):
        failures.append(f"camera clear radius {camera_radius:.3f} mm is outside the 19.45..19.85 mm fit range")
    if not math.isclose(camera_reference_radius, 19.35, abs_tol=0.08):
        failures.append(f"camera reference radius {camera_reference_radius:.3f} mm does not match the first-fit version")
    if not math.isclose(large_corner_radius, camera_radius, abs_tol=0.08):
        failures.append("combined opening corner radius does not match the camera clear radius")
    if not combined_opening:
        failures.append("camera opening and back opening are still separate")
    if len(combined_bounds) != 4:
        failures.append("combined opening bounds are missing")
    elif not all(
        math.isclose(float(combined_bounds[index]), EXPECTED_BALANCED_OPENING_BOUNDS_XZ_MM[index], abs_tol=0.05)
        for index in range(4)
    ):
        failures.append(
            "combined opening is not the balanced camera-derived frame: "
            f"{combined_bounds} != {list(EXPECTED_BALANCED_OPENING_BOUNDS_XZ_MM)}"
        )
    if len(camera_corner_center) != 2 or not all(
        math.isclose(float(camera_corner_center[index]), CAMERA_CENTER_XZ_MM[index], abs_tol=0.05)
        for index in range(2)
    ):
        failures.append("combined opening's camera-derived corner is not centered on the first-fit camera position")
    if not math.isclose(clip_tip_roundover_radius, 3.0, abs_tol=0.08):
        failures.append(f"clip-tip roundover radius is {clip_tip_roundover_radius:.3f} mm instead of 3 mm")
    if not math.isclose(clip_rear_fillet_radius, 3.0, abs_tol=0.08):
        failures.append(
            f"clip rear-transition fillet radius is {clip_rear_fillet_radius:.3f} mm instead of 3 mm"
        )
    if not math.isclose(retention_height_raise, RETENTION_HEIGHT_RAISE_MM, abs_tol=0.03):
        failures.append(
            f"retention height raise is {retention_height_raise:.3f} mm instead of {RETENTION_HEIGHT_RAISE_MM:.2f} mm"
        )
    if not bottom_center_open:
        failures.append("bottom charging-port span is not marked as open")
    if not math.isclose(bottom_opening_half_width, BOTTOM_OPENING_HALF_WIDTH_MM, abs_tol=0.05):
        failures.append(
            f"bottom opening half-width is {bottom_opening_half_width:.3f} mm instead of {BOTTOM_OPENING_HALF_WIDTH_MM:.1f} mm"
        )
    if not math.isclose(bottom_tip_roundover_radius, 3.0, abs_tol=0.08):
        failures.append(
            f"bottom corner-tip roundover radius is {bottom_tip_roundover_radius:.3f} mm instead of 3 mm"
        )
    if not (21.0 <= corner_retainer_length <= 24.0):
        failures.append(f"corner retainers are not shortened to roughly 22 mm: {corner_retainer_length:.3f} mm")

    cx, cz = CAMERA_CENTER_XZ_MM
    if rear_hit(cx, cz) is not None:
        failures.append("camera center is capped")
    camera_outline_failures = []
    # The former camera circle is now the lower-right corner arc of one large
    # rounded rectangle.  Only that quarter arc should follow the camera radius.
    for angle_degrees in range(-90, 1, 10):
        angle = math.radians(angle_degrees)
        inside = rear_hit(cx + math.cos(angle) * (camera_radius - 0.35), cz + math.sin(angle) * (camera_radius - 0.35))
        outside = rear_hit(cx + math.cos(angle) * (camera_radius + 0.75), cz + math.sin(angle) * (camera_radius + 0.75))
        if inside is not None or outside is None:
            camera_outline_failures.append(angle_degrees)
    if camera_outline_failures:
        failures.append(f"camera outline clearance failed at angles {camera_outline_failures}")

    side_open_failures = []
    for x in (-38.0, 38.0):
        for z in SIDE_OPEN_Z_SAMPLES_MM:
            if raised_side_hit(x, z) is not None:
                side_open_failures.append((x, z))
    if side_open_failures:
        failures.append(f"raised side wall remains in the open middle spans: {side_open_failures}")

    retained_corner_failures = []
    for x in (-38.0, 38.0):
        for z in CORNER_RETAIN_Z_SAMPLES_MM:
            if raised_side_hit(x, z) is None:
                retained_corner_failures.append((x, z))
    if retained_corner_failures:
        failures.append(f"one or more four-corner retainers are missing: {retained_corner_failures}")

    rear_spine_failures = []
    for x in (-35.0, 35.0):
        for z in (-45.0, 0.0, 45.0):
            hit = rear_hit(x, z)
            if hit is None or not math.isclose(hit.y, BACK_PLANE_Y_MM, abs_tol=0.05):
                rear_spine_failures.append((x, z, None if hit is None else hit.y))
    if rear_spine_failures:
        failures.append(f"rear perimeter spine is incomplete: {rear_spine_failures}")

    opening_failures = []
    combined_opening_samples = [
        (0.0, -31.5),  # The old 7 mm bridge must be gone.
        (12.75, -54.4),
        (-10.0, -45.0),
        (-18.0, -20.0),
        (0.0, 0.0),
        (18.0, 20.0),
        (-18.0, 42.0),
        (0.0, 55.0),
        (18.0, 55.0),
    ]
    for x, z in combined_opening_samples:
        if rear_hit(x, z) is not None:
            opening_failures.append((x, z))
    if opening_failures:
        failures.append(f"large rounded rectangle contains residual material: {opening_failures}")

    clip_tip_sharp_edges = []
    for edge in bm.edges:
        if not edge.is_manifold:
            continue
        angle = edge.calc_face_angle(None)
        if angle is None or angle <= math.radians(52.0):
            continue
        midpoint = (edge.verts[0].co + edge.verts[1].co) * 0.5
        in_tip_zone = (
            abs(midpoint.x) >= 32.5
            and midpoint.y >= -1.85
            and 43.0 <= abs(midpoint.z) <= 54.5
        )
        borders_cut_face = any(abs(face.normal.z) >= 0.45 for face in edge.link_faces)
        if in_tip_zone and borders_cut_face:
            clip_tip_sharp_edges.append(
                {
                    "midpoint_mm": [round(midpoint.x, 3), round(midpoint.y, 3), round(midpoint.z, 3)],
                    "face_angle_degrees": round(math.degrees(angle), 2),
                }
            )
    clip_tip_profiles = []
    clip_tip_roundover_failures = []
    for x in (-38.0, 38.0):
        for direction_sign in (-1.0, 1.0):
            middle_hit = tree.ray_cast(
                Vector((x, 3.0, 0.0)), Vector((0.0, 0.0, direction_sign)), 80.0
            )[0]
            top_hit = tree.ray_cast(
                Vector((x, EXPECTED_FRONT_Y_MM - 0.10, 0.0)),
                Vector((0.0, 0.0, direction_sign)),
                80.0,
            )[0]
            middle_z = None if middle_hit is None else middle_hit.z
            top_z = None if top_hit is None else top_hit.z
            roundover_depth = None if middle_z is None or top_z is None else abs(top_z) - abs(middle_z)
            profile = {
                "x_mm": x,
                "z_direction": direction_sign,
                "middle_tip_z_mm": middle_z,
                "top_tip_z_mm": top_z,
                "roundover_depth_mm": roundover_depth,
            }
            clip_tip_profiles.append(profile)
            if roundover_depth is None or roundover_depth < 1.8:
                clip_tip_roundover_failures.append(profile)
    if clip_tip_roundover_failures:
        failures.append(f"four-corner clip tips are missing the specified top roundover: {clip_tip_roundover_failures}")

    clip_rear_fillet_profiles = []
    clip_rear_fillet_failures = []
    for x in (-38.0, 38.0):
        for z_direction in (-1.0, 1.0):
            fillet_sample_z = z_direction * 58.5
            clear_sample_z = z_direction * 55.5
            fillet_hit = raised_side_hit(x, fillet_sample_z)
            clear_hit = raised_side_hit(x, clear_sample_z)
            inner_clear_x = math.copysign(36.0, x)
            inner_clear_hit = raised_side_hit(inner_clear_x, fillet_sample_z)
            profile = {
                "x_mm": x,
                "z_direction": z_direction,
                "fillet_sample_z_mm": fillet_sample_z,
                "fillet_sample_is_solid": fillet_hit is not None,
                "clear_sample_z_mm": clear_sample_z,
                "clear_sample_is_open": clear_hit is None,
                "inner_clear_x_mm": inner_clear_x,
                "fillet_is_flush_with_side_wall": inner_clear_hit is None,
            }
            clip_rear_fillet_profiles.append(profile)
            if fillet_hit is None or clear_hit is not None or inner_clear_hit is not None:
                clip_rear_fillet_failures.append(profile)
    if clip_rear_fillet_failures:
        failures.append(
            "four-corner rear transitions are missing the specified fillet: "
            f"{clip_rear_fillet_failures}"
        )

    bottom_open_failures = []
    for x in (-20.0, 0.0, 20.0):
        if raised_side_hit(x, -80.0) is not None:
            bottom_open_failures.append((x, -80.0, "raised wall remains"))
    for x in (-33.5, 33.5):
        if raised_side_hit(x, -80.0) is None:
            bottom_open_failures.append((x, -80.0, "bottom corner retainer missing"))
    if rear_hit(0.0, -77.0) is None:
        bottom_open_failures.append((0.0, -77.0, "flat rear spine missing"))
    if bottom_open_failures:
        failures.append(f"bottom center opening geometry failed: {bottom_open_failures}")

    bottom_tip_profiles = []
    bottom_tip_roundover_failures = []
    for x_direction in (-1.0, 1.0):
        lower_hit = tree.ray_cast(
            Vector((0.0, 6.00, -80.0)), Vector((x_direction, 0.0, 0.0)), 40.0
        )[0]
        top_hit = tree.ray_cast(
            Vector((0.0, EXPECTED_FRONT_Y_MM - 0.10, -80.0)),
            Vector((x_direction, 0.0, 0.0)),
            40.0,
        )[0]
        lower_x = None if lower_hit is None else lower_hit.x
        top_x = None if top_hit is None else top_hit.x
        roundover_depth = None if lower_x is None or top_x is None else abs(top_x) - abs(lower_x)
        profile = {
            "x_direction": x_direction,
            "lower_tip_x_mm": lower_x,
            "top_tip_x_mm": top_x,
            "roundover_depth_mm": roundover_depth,
        }
        bottom_tip_profiles.append(profile)
        if (
            roundover_depth is None
            or roundover_depth < 0.60
            or not (32.4 <= abs(top_x) <= 34.5)
        ):
            bottom_tip_roundover_failures.append(profile)
    if bottom_tip_roundover_failures:
        failures.append(
            f"bottom corner tips are missing the specified 3 mm roundover: {bottom_tip_roundover_failures}"
        )

    bm.free()
    return {
        "camera_center_xz_mm": list(CAMERA_CENTER_XZ_MM),
        "camera_reference_radius_mm": camera_reference_radius,
        "camera_clear_radius_mm": camera_radius,
        "large_opening_corner_radius_mm": large_corner_radius,
        "camera_and_back_opening_combined": combined_opening,
        "combined_opening_bounds_xz_mm": combined_bounds,
        "combined_camera_corner_center_xz_mm": camera_corner_center,
        "clip_tip_roundover_radius_mm": clip_tip_roundover_radius,
        "clip_rear_fillet_radius_mm": clip_rear_fillet_radius,
        "retention_height_raise_mm": retention_height_raise,
        "bottom_center_open": bottom_center_open,
        "bottom_opening_half_width_mm": bottom_opening_half_width,
        "bottom_tip_roundover_radius_mm": bottom_tip_roundover_radius,
        "corner_retainer_nominal_length_mm": corner_retainer_length,
        "camera_outline_failures": camera_outline_failures,
        "side_open_failures": side_open_failures,
        "retained_corner_failures": retained_corner_failures,
        "rear_spine_failures": rear_spine_failures,
        "large_opening_failures": opening_failures,
        "clip_tip_sharp_edge_count": len(clip_tip_sharp_edges),
        "clip_tip_sharp_edges": clip_tip_sharp_edges[:24],
        "clip_tip_profiles": clip_tip_profiles,
        "clip_tip_roundover_failures": clip_tip_roundover_failures,
        "clip_rear_fillet_profiles": clip_rear_fillet_profiles,
        "clip_rear_fillet_failures": clip_rear_fillet_failures,
        "bottom_open_failures": bottom_open_failures,
        "bottom_tip_profiles": bottom_tip_profiles,
        "bottom_tip_roundover_failures": bottom_tip_roundover_failures,
        "vertices_below_back_plane": sum(1 for vertex in obj.data.vertices if vertex.co.y < BACK_PLANE_Y_MM - 0.04),
        "failures": failures,
    }


def main() -> None:
    args = parse_args()
    failures: list[str] = []
    if not args.blend.exists():
        failures.append(f"missing output blend: {args.blend}")
    if not args.print_stl.exists():
        failures.append(f"missing print STL: {args.print_stl}")
    if failures:
        print("K80PRO_FOUR_CORNER_VERIFICATION=" + json.dumps({"status": "failed", "failures": failures}, ensure_ascii=False))
        raise SystemExit(1)

    bpy.ops.wm.open_mainfile(filepath=str(args.blend))
    obj = bpy.data.objects.get(OBJECT_NAME)
    if obj is None or obj.type != "MESH":
        raise RuntimeError(f"{OBJECT_NAME} mesh is missing")
    stats = mesh_stats(obj.data)
    checks = geometry_checks(obj)
    if not (
        math.isclose(float(stats["bounds_min_mm"][0]), -CASE_HALF_WIDTH_MM, abs_tol=0.03)
        and math.isclose(float(stats["bounds_max_mm"][0]), CASE_HALF_WIDTH_MM, abs_tol=0.03)
    ):
        failures.append(
            "blend outer width changed from 77.5 mm: "
            f"{stats['bounds_min_mm'][0]}..{stats['bounds_max_mm'][0]}"
        )
    if not math.isclose(float(stats["bounds_max_mm"][1]), EXPECTED_FRONT_Y_MM, abs_tol=0.03):
        failures.append(
            f"blend retention height was not raised to {EXPECTED_FRONT_Y_MM:.2f} mm: {stats['bounds_max_mm'][1]}"
        )
    if stats["boundary_edges"] != 0 or stats["non_manifold_edges"] != 0:
        failures.append("blend mesh is not watertight/manifold")
    if stats["signed_volume_mm3"] <= 0.0:
        failures.append("blend mesh has non-positive volume")
    if checks["vertices_below_back_plane"] != 0:
        failures.append("geometry protrudes below the flat rear plane")
    failures.extend(checks["failures"])

    bpy.ops.wm.stl_import(filepath=str(args.print_stl))
    imported = bpy.context.active_object
    stl_stats = mesh_stats(imported.data)
    if not (
        math.isclose(float(stl_stats["bounds_min_mm"][0]), -CASE_HALF_WIDTH_MM, abs_tol=0.03)
        and math.isclose(float(stl_stats["bounds_max_mm"][0]), CASE_HALF_WIDTH_MM, abs_tol=0.03)
    ):
        failures.append(
            "print STL outer width changed from 77.5 mm: "
            f"{stl_stats['bounds_min_mm'][0]}..{stl_stats['bounds_max_mm'][0]}"
        )
    if abs(float(stl_stats["bounds_min_mm"][2])) > 0.02:
        failures.append(f"print STL does not sit on Z=0: {stl_stats['bounds_min_mm'][2]}")
    if not math.isclose(float(stl_stats["bounds_max_mm"][2]), EXPECTED_PRINT_HEIGHT_MM, abs_tol=0.03):
        failures.append(
            f"print STL height does not include the 0.70 mm retention clearance: {stl_stats['bounds_max_mm'][2]}"
        )
    if stl_stats["boundary_edges"] != 0 or stl_stats["non_manifold_edges"] != 0:
        failures.append("print STL is not watertight/manifold")

    report = {
        "status": "passed" if not failures else "failed",
        "blend": str(args.blend),
        "blend_mesh": stats,
        "geometry_checks": checks,
        "print_stl_mesh": stl_stats,
        "failures": failures,
    }
    args.output_dir.mkdir(parents=True, exist_ok=True)
    report_path = args.output_dir / "four_corner_case_verification_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print("K80PRO_FOUR_CORNER_VERIFICATION=" + json.dumps(report, ensure_ascii=False))
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
