"""Reduce the flat-44 K80 Pro case rim to four 10 mm rounded corner clips."""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_flat_back as flat  # noqa: E402
import make_four_corner_case as four  # noqa: E402
import make_simple_solid_back as solid  # noqa: E402
import verify_camera_only_case as base_verify  # noqa: E402
import verify_camera_only_flat44_case as flat44_verify  # noqa: E402
import verify_camera_only_flat44_four_corner as verify  # noqa: E402


OUTPUT_STEM = "K80pro_case_flat44_four_corner_10mm"
OBJECT_NAME = verify.OBJECT_NAME
SOURCE_OBJECT_NAME = flat44_verify.OBJECT_NAME
CASE_HALF_WIDTH_MM = verify.CASE_HALF_WIDTH_MM
CASE_HALF_HEIGHT_MM = verify.CASE_HALF_HEIGHT_MM
CORNER_ARM_MM = verify.NOMINAL_CORNER_ARM_MM
SIDE_OPENING_HALF_HEIGHT_MM = CASE_HALF_HEIGHT_MM - CORNER_ARM_MM
TOP_BOTTOM_OPENING_HALF_WIDTH_MM = CASE_HALF_WIDTH_MM - CORNER_ARM_MM
SIDE_CUT_REAR_Y_MM = -1.70
SIDE_CUT_FRONT_Y_MM = 15.0
SIDE_WALL_TOP_Y_MM = 6.15
ROUNDOVER_RADIUS_MM = verify.ROUNDOVER_RADIUS_MM
ROUNDOVER_SEGMENTS = 16
ROUNDOVER_OVERLAP_MM = 0.08
ROUNDOVER_TOP_OVERSHOOT_MM = 0.50
SIDE_CUT_INNER_X_MM = 33.0
SIDE_CUT_OUTER_X_MM = 50.0
TOP_BOTTOM_CUT_INNER_Z_MM = 74.0
TOP_BOTTOM_CUT_OUTER_Z_MM = 90.0


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-blend", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def rectangular_outline(min_x: float, max_x: float, min_z: float, max_z: float) -> list[tuple[float, float]]:
    return [(max_x, max_z), (min_x, max_z), (min_x, min_z), (max_x, min_z)]


def vertical_tip_profile(z_direction: float) -> list[tuple[float, float]]:
    """Quarter-circle cutter in YZ that rounds one vertical-arm tip."""
    base_y = SIDE_WALL_TOP_Y_MM - ROUNDOVER_RADIUS_MM
    base_z = z_direction * (SIDE_OPENING_HALF_HEIGHT_MM - ROUNDOVER_OVERLAP_MM)
    profile = [(base_y, base_z)]
    for index in range(1, ROUNDOVER_SEGMENTS + 1):
        angle = math.radians(90.0 * index / ROUNDOVER_SEGMENTS)
        profile.append(
            (
                base_y + math.sin(angle) * ROUNDOVER_RADIUS_MM,
                base_z + z_direction * (1.0 - math.cos(angle)) * ROUNDOVER_RADIUS_MM,
            )
        )
    profile.append((SIDE_WALL_TOP_Y_MM + ROUNDOVER_TOP_OVERSHOOT_MM, base_z + z_direction * ROUNDOVER_RADIUS_MM))
    profile.append((SIDE_WALL_TOP_Y_MM + ROUNDOVER_TOP_OVERSHOOT_MM, base_z))
    return profile


def horizontal_tip_profile(x_direction: float) -> list[tuple[float, float]]:
    """Quarter-circle cutter in XY that rounds one horizontal-arm tip."""
    base_y = SIDE_WALL_TOP_Y_MM - ROUNDOVER_RADIUS_MM
    base_x = x_direction * (TOP_BOTTOM_OPENING_HALF_WIDTH_MM - ROUNDOVER_OVERLAP_MM)
    profile = [(base_x, base_y)]
    for index in range(1, ROUNDOVER_SEGMENTS + 1):
        angle = math.radians(90.0 * index / ROUNDOVER_SEGMENTS)
        profile.append(
            (
                base_x + x_direction * (1.0 - math.cos(angle)) * ROUNDOVER_RADIUS_MM,
                base_y + math.sin(angle) * ROUNDOVER_RADIUS_MM,
            )
        )
    profile.append((base_x + x_direction * ROUNDOVER_RADIUS_MM, SIDE_WALL_TOP_Y_MM + ROUNDOVER_TOP_OVERSHOOT_MM))
    profile.append((base_x, SIDE_WALL_TOP_Y_MM + ROUNDOVER_TOP_OVERSHOOT_MM))
    return profile


def export_outputs(obj: bpy.types.Object, output_dir: Path, back_plane_y: float) -> dict[str, str]:
    stl_path = output_dir / f"{OUTPUT_STEM}_mm.stl"
    print_stl_path = output_dir / f"{OUTPUT_STEM}_print_oriented_mm.stl"
    glb_path = output_dir / f"{OUTPUT_STEM}.glb"

    flat.select_only(obj)
    bpy.ops.wm.stl_export(
        filepath=str(stl_path), export_selected_objects=True, apply_modifiers=True,
        use_scene_unit=False, global_scale=1.0, ascii_format=False,
    )

    print_obj = obj.copy()
    print_obj.data = obj.data.copy()
    print_obj.name = "K80pro_Flat44_Four_Corner_Print_TEMP"
    bpy.context.scene.collection.objects.link(print_obj)
    print_obj.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    print_obj.location = (0.0, 0.0, -back_plane_y)
    flat.select_only(print_obj)
    bpy.ops.wm.stl_export(
        filepath=str(print_stl_path), export_selected_objects=True, apply_modifiers=True,
        use_scene_unit=False, global_scale=1.0, ascii_format=False,
    )
    bpy.data.objects.remove(print_obj, do_unlink=True)

    flat.select_only(obj)
    original_scale = obj.scale.copy()
    obj.scale = (0.001, 0.001, 0.001)
    bpy.ops.export_scene.gltf(
        filepath=str(glb_path), export_format="GLB", use_selection=True,
        export_apply=True, export_animations=False, export_cameras=False,
        export_lights=False, export_extras=True,
    )
    obj.scale = original_scale
    return {"stl_mm": str(stl_path), "print_oriented_stl_mm": str(print_stl_path), "glb": str(glb_path)}


def render_previews(obj: bpy.types.Object, output_dir: Path) -> dict[str, str]:
    scene = bpy.context.scene
    camera = flat.ensure_preview_stage()
    scene.camera = camera
    scene.render.resolution_x = 960
    scene.render.resolution_y = 1200
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    views = [
        ("rear", (0.0, -250.0, 0.0), 188.0, Vector((0.0, 0.0, 0.0))),
        ("inside", (125.0, 235.0, 72.0), 205.0, Vector((0.0, 0.0, -3.0))),
        ("open_side", (220.0, -95.0, 35.0), 190.0, Vector((0.0, 0.0, 0.0))),
        ("corner_close", (78.0, 105.0, 108.0), 46.0, Vector((34.0, 1.0, 76.0))),
    ]
    outputs: dict[str, str] = {}
    for name, location, ortho_scale, target in views:
        path = output_dir / f"{OUTPUT_STEM}_preview_{name}.png"
        camera.location = location
        camera.data.ortho_scale = ortho_scale
        flat.point_at(camera, target)
        scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)
        outputs[f"preview_{name}"] = str(path)
    return outputs


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(args.input_blend))
    source = bpy.data.objects.get(SOURCE_OBJECT_NAME)
    if source is None or source.type != "MESH":
        raise RuntimeError(f"Input BLEND does not contain {SOURCE_OBJECT_NAME}")
    back_plane_y = float(source.get("back_plane_y_mm", base_verify.BACK_PLANE_Y_MM))

    collection = bpy.data.collections.new("FLAT44_FOUR_CORNER_10MM")
    bpy.context.scene.collection.children.link(collection)
    result = source.copy()
    result.data = source.data.copy()
    result.name = OBJECT_NAME
    result.data.name = f"{OBJECT_NAME}_Mesh"
    collection.objects.link(result)

    # Remove both long side-wall spans while leaving the flat backplate untouched.
    for side_name, min_x, max_x in (
        ("Left", -SIDE_CUT_OUTER_X_MM, -SIDE_CUT_INNER_X_MM),
        ("Right", SIDE_CUT_INNER_X_MM, SIDE_CUT_OUTER_X_MM),
    ):
        cutter = four.create_prism_cutter(
            collection, f"{side_name}_Side_Center_TEMP",
            rectangular_outline(min_x, max_x, -SIDE_OPENING_HALF_HEIGHT_MM, SIDE_OPENING_HALF_HEIGHT_MM),
            SIDE_CUT_REAR_Y_MM, SIDE_CUT_FRONT_Y_MM,
        )
        four.apply_difference(result, cutter, f"Remove_{side_name}_Straight_Rim")
        for z_direction, tip_name in ((-1.0, "Lower"), (1.0, "Upper")):
            cutter = four.create_x_prism_cutter(
                collection, f"{side_name}_{tip_name}_R4_Roundover_TEMP",
                vertical_tip_profile(z_direction), min_x, max_x,
            )
            four.apply_difference(result, cutter, f"Round_{side_name}_{tip_name}_Rim_Tip_R4")

    # Remove top and bottom center spans; each corner now has a 10 mm L-shaped clip.
    for edge_name, min_z, max_z in (
        ("Bottom", -TOP_BOTTOM_CUT_OUTER_Z_MM, -TOP_BOTTOM_CUT_INNER_Z_MM),
        ("Top", TOP_BOTTOM_CUT_INNER_Z_MM, TOP_BOTTOM_CUT_OUTER_Z_MM),
    ):
        cutter = four.create_prism_cutter(
            collection, f"{edge_name}_Center_TEMP",
            rectangular_outline(-TOP_BOTTOM_OPENING_HALF_WIDTH_MM, TOP_BOTTOM_OPENING_HALF_WIDTH_MM, min_z, max_z),
            SIDE_CUT_REAR_Y_MM, SIDE_CUT_FRONT_Y_MM,
        )
        four.apply_difference(result, cutter, f"Remove_{edge_name}_Straight_Rim")
        for x_direction, tip_name in ((-1.0, "Left"), (1.0, "Right")):
            cutter = four.create_z_prism_cutter(
                collection, f"{edge_name}_{tip_name}_R4_Roundover_TEMP",
                horizontal_tip_profile(x_direction), min_z, max_z,
            )
            four.apply_difference(result, cutter, f"Round_{edge_name}_{tip_name}_Rim_Tip_R4")

    solid.clean_mesh(result.data, back_plane_y)
    result.data.calc_loop_triangles()
    result["edit_description"] = "Flat rear with unchanged straight 44 mm camera hole and four isolated 10 mm rounded corner clips"
    result["back_plane_y_mm"] = back_plane_y
    result["camera_center_xz_mm"] = list(base_verify.CAMERA_CENTER_XZ_MM)
    result["camera_opening_radius_mm"] = 22.0
    result["camera_opening_diameter_mm"] = 44.0
    result["camera_profile"] = "straight_cylindrical_through_hole_no_protrusion"
    result["all_non_camera_cutouts_filled"] = True
    result["straight_perimeter_walls_removed"] = True
    result["corner_arm_nominal_length_mm"] = CORNER_ARM_MM
    result["clip_tip_roundover_radius_mm"] = ROUNDOVER_RADIUS_MM
    result["clip_tip_roundover_segments"] = ROUNDOVER_SEGMENTS

    for candidate in bpy.data.objects:
        if candidate.type == "MESH" and candidate != result and candidate.name not in {"Flat_Preview_Ground", "PREVIEW_FLOOR"}:
            candidate.hide_viewport = True
            candidate.hide_render = True

    flat_geometry = flat44_verify.verify_flat_44(result.data)
    topology = base_verify.mesh_topology(result.data)
    rim_geometry = verify.verify_four_corner_rim(result)
    if not flat_geometry["diameter_passed"] or flat_geometry["opening_failures"] or flat_geometry["surround_failures"]:
        raise RuntimeError("The 44 mm camera hole changed during the rim edit")
    if flat_geometry["rear_grid_failures"] or flat_geometry["vertices_below_flat_rear_plane"]:
        raise RuntimeError("The flat rear face changed during the rim edit")
    if topology["boundary_edges"] or topology["non_manifold_edges"] or topology["signed_volume_mm3"] <= 0.0:
        raise RuntimeError(f"Invalid output topology: {topology}")
    if any(rim_geometry[key] for key in ("central_open_failures", "corner_retention_failures", "roundover_failures", "property_failures")):
        raise RuntimeError(f"Four-corner rim acceptance failed: {rim_geometry}")

    outputs = export_outputs(result, args.output_dir, back_plane_y)
    outputs.update(render_previews(result, args.output_dir))
    blend_path = args.output_dir / f"{OUTPUT_STEM}.blend"
    outputs["blend"] = str(blend_path)
    report = {
        "status": "generated",
        "input_blend": str(args.input_blend),
        "operation": "Remove all straight upright rim spans, retain four 10 mm corner clips, and apply R4 mm tip roundovers",
        "corner_arm_nominal_length_mm": CORNER_ARM_MM,
        "clip_tip_roundover_radius_mm": ROUNDOVER_RADIUS_MM,
        "flat_44_geometry": flat_geometry,
        "four_corner_rim": rim_geometry,
        "mesh": {**topology, "bounds": base_verify.mesh_bounds(result.data)},
        "outputs": outputs,
    }
    report_path = args.output_dir / "flat44_four_corner_build_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    bpy.context.scene["flat44_four_corner_build_report"] = str(report_path)
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    print("K80PRO_FLAT44_FOUR_CORNER_BUILD=" + json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
