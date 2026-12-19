"""Create the explicitly requested flat K80 case with one Ø44 mm hole."""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_camera_only_case as camera  # noqa: E402
import make_flat_back as flat  # noqa: E402
import make_simple_solid_back as solid  # noqa: E402
import verify_camera_only_case as base_verify  # noqa: E402
import verify_camera_only_flat44_case as verify  # noqa: E402


OUTPUT_STEM = "K80pro_case_camera_only_flat44"
OBJECT_NAME = verify.OBJECT_NAME
RADIUS_MM = 22.0


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-blend", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def export_outputs(obj: bpy.types.Object, output_dir: Path, back_plane_y: float) -> dict[str, str]:
    stl_path = output_dir / f"{OUTPUT_STEM}_mm.stl"
    print_stl_path = output_dir / f"{OUTPUT_STEM}_print_oriented_mm.stl"
    glb_path = output_dir / f"{OUTPUT_STEM}.glb"

    flat.select_only(obj)
    bpy.ops.wm.stl_export(
        filepath=str(stl_path),
        export_selected_objects=True,
        apply_modifiers=True,
        use_scene_unit=False,
        global_scale=1.0,
        ascii_format=False,
    )

    print_obj = obj.copy()
    print_obj.data = obj.data.copy()
    print_obj.name = "K80pro_Camera_Only_Flat44_Print_TEMP"
    bpy.context.scene.collection.objects.link(print_obj)
    print_obj.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    print_obj.location = (0.0, 0.0, -back_plane_y)
    flat.select_only(print_obj)
    bpy.ops.wm.stl_export(
        filepath=str(print_stl_path),
        export_selected_objects=True,
        apply_modifiers=True,
        use_scene_unit=False,
        global_scale=1.0,
        ascii_format=False,
    )
    bpy.data.objects.remove(print_obj, do_unlink=True)

    flat.select_only(obj)
    original_scale = obj.scale.copy()
    obj.scale = (0.001, 0.001, 0.001)
    bpy.ops.export_scene.gltf(
        filepath=str(glb_path),
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_animations=False,
        export_cameras=False,
        export_lights=False,
        export_extras=True,
    )
    obj.scale = original_scale
    return {
        "blend": str(output_dir / f"{OUTPUT_STEM}.blend"),
        "stl_mm": str(stl_path),
        "print_oriented_stl_mm": str(print_stl_path),
        "glb": str(glb_path),
    }


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(args.input_blend))
    source = bpy.data.objects.get("K80pro_Camera_Only")
    if source is None or source.type != "MESH":
        raise RuntimeError("Input BLEND does not contain the flat camera-only base object")

    back_plane_y = float(source.get("back_plane_y_mm", base_verify.BACK_PLANE_Y_MM))
    collection = bpy.data.collections.new("CAMERA_ONLY_FLAT44")
    bpy.context.scene.collection.children.link(collection)
    result = source.copy()
    result.data = source.data.copy()
    result.name = OBJECT_NAME
    result.data.name = f"{OBJECT_NAME}_Mesh"
    collection.objects.link(result)

    bpy.ops.mesh.primitive_cylinder_add(
        vertices=256,
        radius=RADIUS_MM,
        depth=30.0,
        location=(base_verify.CAMERA_CENTER_XZ_MM[0], 0.0, base_verify.CAMERA_CENTER_XZ_MM[1]),
        rotation=(math.radians(90.0), 0.0, 0.0),
    )
    cutter = bpy.context.active_object
    cutter.name = "K80pro_Flat44_Cutter_TEMP"
    for target_collection in list(cutter.users_collection):
        target_collection.objects.unlink(cutter)
    collection.objects.link(cutter)
    solid.apply_boolean(result, cutter, "DIFFERENCE", "Cut_Straight_44mm_Camera_Hole")
    bpy.data.objects.remove(cutter, do_unlink=True)
    solid.clean_mesh(result.data, back_plane_y)

    geometry = verify.verify_flat_44(result.data)
    topology = base_verify.mesh_topology(result.data)
    perimeter = base_verify.verify_perimeter(result.data)
    if not geometry["diameter_passed"] or geometry["opening_failures"] or geometry["surround_failures"]:
        raise RuntimeError(f"Ø44 mm hole check failed: {geometry}")
    if geometry["vertices_below_flat_rear_plane"] or geometry["rear_grid_failures"]:
        raise RuntimeError("Rear face or hole border is not completely flat")
    if topology["boundary_edges"] or topology["non_manifold_edges"] or topology["signed_volume_mm3"] <= 0.0:
        raise RuntimeError(f"Invalid output topology: {topology}")
    if perimeter["failures"]:
        raise RuntimeError(f"A perimeter opening remains: {perimeter['failures'][:8]}")

    old_collection = bpy.data.collections.get("CAMERA_ONLY")
    if old_collection is not None:
        old_collection.hide_viewport = True
        old_collection.hide_render = True

    result["edit_description"] = "Flat rear and flat border with one straight 44.0 mm circular through-hole"
    result["back_plane_y_mm"] = back_plane_y
    result["camera_center_xz_mm"] = list(base_verify.CAMERA_CENTER_XZ_MM)
    result["camera_opening_radius_mm"] = RADIUS_MM
    result["camera_opening_diameter_mm"] = RADIUS_MM * 2.0
    result["camera_profile"] = "straight_cylindrical_through_hole_no_protrusion"
    result["all_non_camera_cutouts_filled"] = True

    outputs = export_outputs(result, args.output_dir, back_plane_y)
    outputs.update(camera.render_previews(result, args.output_dir))
    blend_path = Path(outputs["blend"])
    report = {
        "status": "generated",
        "input_blend": str(args.input_blend),
        "operation": "Cut one straight 44.0 mm hole into the already-flat, sealed case; retain no camera boss",
        "camera_center_xz_mm": list(base_verify.CAMERA_CENTER_XZ_MM),
        "camera_diameter_mm": 44.0,
        "flat_44_geometry": geometry,
        "perimeter": perimeter,
        "mesh": {**topology, "bounds": base_verify.mesh_bounds(result.data)},
        "outputs": outputs,
    }
    report_path = args.output_dir / "camera_only_flat44_build_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    bpy.context.scene["camera_only_flat44_build_report"] = str(report_path)
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    print("K80PRO_CAMERA_ONLY_FLAT44_BUILD=" + json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
