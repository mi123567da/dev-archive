"""Build a K80 Pro material-saving case with four corner retainers and open sides."""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_flat_back as flat  # noqa: E402
import make_simple_solid_back as solid  # noqa: E402


OUTPUT_STEM = "K80pro_case_four_corner"
OBJECT_NAME = "K80pro_Four_Corner_Case"
CAMERA_CENTER_XZ_MM = flat.CAMERA_CENTER_XZ_MM
CAMERA_REFERENCE_RADIUS_MM = 19.35
CAMERA_CLEAR_RADIUS_MM = 19.65
CASE_HALF_WIDTH_MM = 38.75
CASE_HALF_HEIGHT_MM = 81.4
THREE_SIDE_FRAME_WIDTH_MM = CASE_HALF_HEIGHT_MM + CAMERA_CENTER_XZ_MM[1] - CAMERA_CLEAR_RADIUS_MM
COMBINED_OPENING_MIN_X_MM = -CASE_HALF_WIDTH_MM + THREE_SIDE_FRAME_WIDTH_MM
COMBINED_OPENING_MAX_X_MM = CAMERA_CENTER_XZ_MM[0] + CAMERA_CLEAR_RADIUS_MM
COMBINED_OPENING_MIN_Z_MM = CAMERA_CENTER_XZ_MM[1] - CAMERA_CLEAR_RADIUS_MM
COMBINED_OPENING_MAX_Z_MM = -COMBINED_OPENING_MIN_Z_MM
COMBINED_OPENING_CENTER_X_MM = (COMBINED_OPENING_MIN_X_MM + COMBINED_OPENING_MAX_X_MM) / 2.0
COMBINED_OPENING_CENTER_Z_MM = (COMBINED_OPENING_MIN_Z_MM + COMBINED_OPENING_MAX_Z_MM) / 2.0
COMBINED_OPENING_HALF_WIDTH_MM = (COMBINED_OPENING_MAX_X_MM - COMBINED_OPENING_MIN_X_MM) / 2.0
COMBINED_OPENING_HALF_HEIGHT_MM = (COMBINED_OPENING_MAX_Z_MM - COMBINED_OPENING_MIN_Z_MM) / 2.0
COMBINED_OPENING_CORNER_RADIUS_MM = CAMERA_CLEAR_RADIUS_MM
SIDE_OPENING_HALF_HEIGHT_MM = 59.0
SIDE_OPENING_INNER_X_MM = 33.0
SIDE_OPENING_OUTER_X_MM = 50.0
SIDE_WALL_INNER_FACE_X_MM = 37.75
SIDE_CUT_REAR_Y_MM = -1.70
SIDE_CUT_FRONT_Y_MM = 15.0
SIDE_WALL_TOP_Y_MM = 6.15
RETENTION_STRETCH_ANCHOR_Y_MM = -1.70
RETENTION_HEIGHT_RAISE_MM = 0.70
CLIP_TIP_ROUNDOVER_RADIUS_MM = 3.0
CLIP_TIP_ROUNDOVER_SEGMENTS = 8
ROUNDOVER_BOOLEAN_OVERLAP_MM = 0.08
ROUNDOVER_CUTTER_TOP_OVERSHOOT_MM = 0.50
CLIP_REAR_FILLET_RADIUS_MM = 3.0
CLIP_REAR_FILLET_SEGMENTS = 12
CLIP_REAR_FILLET_BOOLEAN_OVERLAP_MM = 0.08
BOTTOM_OPENING_HALF_WIDTH_MM = 31.0
BOTTOM_OPENING_MIN_Z_MM = -90.0
BOTTOM_OPENING_MAX_Z_MM = -74.0
BOTTOM_TIP_ROUNDOVER_RADIUS_MM = 3.0
BOTTOM_TIP_ROUNDOVER_SEGMENTS = 8
BOTTOM_ROUNDOVER_MIN_Z_MM = -85.0
BOTTOM_ROUNDOVER_MAX_Z_MM = -78.5


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-blend", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def rounded_outline(
    center_x: float,
    center_z: float,
    half_width: float,
    half_height: float,
    radius: float,
    segments_per_corner: int = 24,
) -> list[tuple[float, float]]:
    if radius <= 0.0 or radius > min(half_width, half_height):
        raise ValueError("Rounded rectangle radius is outside its valid range")
    corners = [
        (center_x + half_width - radius, center_z + half_height - radius, 0.0),
        (center_x - half_width + radius, center_z + half_height - radius, 90.0),
        (center_x - half_width + radius, center_z - half_height + radius, 180.0),
        (center_x + half_width - radius, center_z - half_height + radius, 270.0),
    ]
    outline: list[tuple[float, float]] = []
    for corner_x, corner_z, start_degrees in corners:
        for index in range(segments_per_corner + 1):
            angle = math.radians(start_degrees + 90.0 * index / segments_per_corner)
            outline.append((corner_x + math.cos(angle) * radius, corner_z + math.sin(angle) * radius))
    return outline


def create_prism_cutter(
    collection: bpy.types.Collection,
    name: str,
    outline: list[tuple[float, float]],
    rear_y: float,
    front_y: float,
) -> bpy.types.Object:
    ring_size = len(outline)
    vertices = [(x, rear_y, z) for x, z in outline] + [(x, front_y, z) for x, z in outline]
    faces: list[tuple[int, ...]] = [
        tuple(range(ring_size - 1, -1, -1)),
        tuple(range(ring_size, ring_size * 2)),
    ]
    for index in range(ring_size):
        next_index = (index + 1) % ring_size
        faces.append((index, next_index, ring_size + next_index, ring_size + index))
    # This winding is intentionally reversed to produce a positive-volume cutter.
    faces = [tuple(reversed(face)) for face in faces]
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.validate(verbose=True)
    mesh.update(calc_edges=True)
    cutter = bpy.data.objects.new(name, mesh)
    collection.objects.link(cutter)
    return cutter


def apply_difference(target: bpy.types.Object, cutter: bpy.types.Object, name: str) -> None:
    modifier = target.modifiers.new(name=name, type="BOOLEAN")
    modifier.operation = "DIFFERENCE"
    modifier.solver = "MANIFOLD"
    modifier.object = cutter
    flat.select_only(target)
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    bpy.data.objects.remove(cutter, do_unlink=True)


def apply_union(target: bpy.types.Object, addition: bpy.types.Object, name: str) -> None:
    modifier = target.modifiers.new(name=name, type="BOOLEAN")
    modifier.operation = "UNION"
    modifier.solver = "MANIFOLD"
    modifier.object = addition
    flat.select_only(target)
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    bpy.data.objects.remove(addition, do_unlink=True)


def create_x_prism_cutter(
    collection: bpy.types.Collection,
    name: str,
    profile_yz: list[tuple[float, float]],
    min_x: float,
    max_x: float,
) -> bpy.types.Object:
    """Create a positive-volume cutter by extruding a YZ profile along X."""
    ring_size = len(profile_yz)
    vertices = [(min_x, y, z) for y, z in profile_yz] + [(max_x, y, z) for y, z in profile_yz]
    faces: list[tuple[int, ...]] = [
        tuple(range(ring_size - 1, -1, -1)),
        tuple(range(ring_size, ring_size * 2)),
    ]
    for index in range(ring_size):
        next_index = (index + 1) % ring_size
        faces.append((index, next_index, ring_size + next_index, ring_size + index))
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.validate(verbose=True)
    mesh.update(calc_edges=True)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.normal_update()
    if bm.calc_volume(signed=True) < 0.0:
        bmesh.ops.reverse_faces(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    mesh.update(calc_edges=True)
    cutter = bpy.data.objects.new(name, mesh)
    collection.objects.link(cutter)
    return cutter


def create_z_prism_cutter(
    collection: bpy.types.Collection,
    name: str,
    profile_xy: list[tuple[float, float]],
    min_z: float,
    max_z: float,
) -> bpy.types.Object:
    """Create a positive-volume cutter by extruding an XY profile along Z."""
    ring_size = len(profile_xy)
    vertices = [(x, y, min_z) for x, y in profile_xy] + [(x, y, max_z) for x, y in profile_xy]
    faces: list[tuple[int, ...]] = [
        tuple(range(ring_size - 1, -1, -1)),
        tuple(range(ring_size, ring_size * 2)),
    ]
    for index in range(ring_size):
        next_index = (index + 1) % ring_size
        faces.append((index, next_index, ring_size + next_index, ring_size + index))
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.validate(verbose=True)
    mesh.update(calc_edges=True)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.normal_update()
    if bm.calc_volume(signed=True) < 0.0:
        bmesh.ops.reverse_faces(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    mesh.update(calc_edges=True)
    cutter = bpy.data.objects.new(name, mesh)
    collection.objects.link(cutter)
    return cutter


def clip_tip_roundover_profile(z_direction: float) -> list[tuple[float, float]]:
    """Quarter-circle relief that rounds the exposed top edge of a corner clip."""
    radius = CLIP_TIP_ROUNDOVER_RADIUS_MM
    base_y = SIDE_WALL_TOP_Y_MM - radius
    # Slight overlap with the main side cutter avoids coplanar Boolean faces.
    base_z = z_direction * (SIDE_OPENING_HALF_HEIGHT_MM - ROUNDOVER_BOOLEAN_OVERLAP_MM)
    profile = [(base_y, base_z)]
    for index in range(1, CLIP_TIP_ROUNDOVER_SEGMENTS + 1):
        angle = math.radians(90.0 * index / CLIP_TIP_ROUNDOVER_SEGMENTS)
        y = base_y + math.sin(angle) * radius
        z = base_z + z_direction * (1.0 - math.cos(angle)) * radius
        profile.append((y, z))
    # Carry the cutter beyond the wall's top face. Ending exactly at
    # SIDE_WALL_TOP_Y_MM creates coplanar Boolean faces and tiny open seams at
    # the four clip tips, while this overshoot preserves the visible 3 mm arc.
    cutter_top_y = SIDE_WALL_TOP_Y_MM + ROUNDOVER_CUTTER_TOP_OVERSHOOT_MM
    profile.append((cutter_top_y, base_z + z_direction * radius))
    profile.append((cutter_top_y, base_z))
    return profile


def clip_rear_fillet_profile(z_direction: float) -> list[tuple[float, float]]:
    """3 mm concave fillet between the flat back spine and each corner clip."""
    radius = CLIP_REAR_FILLET_RADIUS_MM
    overlap = CLIP_REAR_FILLET_BOOLEAN_OVERLAP_MM
    tip_z = z_direction * SIDE_OPENING_HALF_HEIGHT_MM
    center_y = SIDE_CUT_REAR_Y_MM + radius
    center_z = tip_z - z_direction * radius
    profile = [
        (SIDE_CUT_REAR_Y_MM - overlap, tip_z + z_direction * overlap),
        (SIDE_CUT_REAR_Y_MM - overlap, center_z),
    ]
    for index in range(CLIP_REAR_FILLET_SEGMENTS + 1):
        angle = math.radians(180.0 - z_direction * 90.0 * index / CLIP_REAR_FILLET_SEGMENTS)
        profile.append(
            (
                center_y + math.cos(angle) * radius,
                center_z + math.sin(angle) * radius,
            )
        )
    profile.append((center_y, tip_z + z_direction * overlap))
    return profile


def bottom_tip_roundover_profile(x_direction: float) -> list[tuple[float, float]]:
    """Quarter-circle relief that rounds each exposed bottom corner tip."""
    radius = BOTTOM_TIP_ROUNDOVER_RADIUS_MM
    base_y = SIDE_WALL_TOP_Y_MM - radius
    base_x = x_direction * (BOTTOM_OPENING_HALF_WIDTH_MM - ROUNDOVER_BOOLEAN_OVERLAP_MM)
    profile = [(base_x, base_y)]
    for index in range(1, BOTTOM_TIP_ROUNDOVER_SEGMENTS + 1):
        angle = math.radians(90.0 * index / BOTTOM_TIP_ROUNDOVER_SEGMENTS)
        x = base_x + x_direction * (1.0 - math.cos(angle)) * radius
        y = base_y + math.sin(angle) * radius
        profile.append((x, y))
    cutter_top_y = SIDE_WALL_TOP_Y_MM + ROUNDOVER_CUTTER_TOP_OVERSHOOT_MM
    profile.append((base_x + x_direction * radius, cutter_top_y))
    profile.append((base_x, cutter_top_y))
    return profile


def raise_retention_height(mesh: bpy.types.Mesh) -> None:
    """Add fit clearance by stretching only the wall/lip above the rear spine."""
    anchor = RETENTION_STRETCH_ANCHOR_Y_MM
    old_front = SIDE_WALL_TOP_Y_MM
    new_front = old_front + RETENTION_HEIGHT_RAISE_MM
    scale = (new_front - anchor) / (old_front - anchor)
    for vertex in mesh.vertices:
        if vertex.co.y > anchor:
            vertex.co.y = anchor + (vertex.co.y - anchor) * scale
    mesh.update()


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
    print_obj.name = "K80pro_Four_Corner_Print_TEMP"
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
        "stl_mm": str(stl_path),
        "print_oriented_stl_mm": str(print_stl_path),
        "glb": str(glb_path),
    }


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
        ("bottom_inside", (95.0, 205.0, -35.0), 88.0, Vector((0.0, 0.0, -72.0))),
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
    source = bpy.data.objects.get("K80pro_Simple_Solid_Back")
    if source is None:
        raise RuntimeError("Input BLEND does not contain K80pro_Simple_Solid_Back")
    back_plane_y = float(source.get("back_plane_y_mm", -3.65))

    collection = bpy.data.collections.new("FOUR_CORNER_CASE")
    bpy.context.scene.collection.children.link(collection)
    result = source.copy()
    result.data = source.data.copy()
    result.name = OBJECT_NAME
    result.data.name = f"{OBJECT_NAME}_Mesh"
    collection.objects.link(result)

    combined_outline = rounded_outline(
        center_x=COMBINED_OPENING_CENTER_X_MM,
        center_z=COMBINED_OPENING_CENTER_Z_MM,
        half_width=COMBINED_OPENING_HALF_WIDTH_MM,
        half_height=COMBINED_OPENING_HALF_HEIGHT_MM,
        radius=COMBINED_OPENING_CORNER_RADIUS_MM,
    )
    combined_cutter = create_prism_cutter(
        collection,
        "K80pro_Combined_Camera_Back_Opening_TEMP",
        combined_outline,
        -15.0,
        15.0,
    )
    apply_difference(result, combined_cutter, "Cut_Combined_Camera_Back_Opening")

    side_half_width = (SIDE_OPENING_OUTER_X_MM - SIDE_OPENING_INNER_X_MM) / 2.0
    for side_name, min_x, max_x in (
        ("Left", -SIDE_OPENING_OUTER_X_MM, -SIDE_OPENING_INNER_X_MM),
        ("Right", SIDE_OPENING_INNER_X_MM, SIDE_OPENING_OUTER_X_MM),
    ):
        center_x = (min_x + max_x) / 2.0
        side_outline = [
            (center_x + side_half_width, SIDE_OPENING_HALF_HEIGHT_MM),
            (center_x - side_half_width, SIDE_OPENING_HALF_HEIGHT_MM),
            (center_x - side_half_width, -SIDE_OPENING_HALF_HEIGHT_MM),
            (center_x + side_half_width, -SIDE_OPENING_HALF_HEIGHT_MM),
        ]
        side_cutter = create_prism_cutter(
            collection,
            f"K80pro_{side_name}_Open_Side_TEMP",
            side_outline,
            SIDE_CUT_REAR_Y_MM,
            SIDE_CUT_FRONT_Y_MM,
        )
        apply_difference(result, side_cutter, f"Open_{side_name}_Side")

        for z_direction, tip_name in ((-1.0, "Lower"), (1.0, "Upper")):
            roundover_cutter = create_x_prism_cutter(
                collection,
                f"K80pro_{side_name}_{tip_name}_3mm_Roundover_TEMP",
                clip_tip_roundover_profile(z_direction),
                min_x,
                max_x,
            )
            apply_difference(result, roundover_cutter, f"Round_{side_name}_{tip_name}_Clip_Tip")

            rear_fillet = create_x_prism_cutter(
                collection,
                f"K80pro_{side_name}_{tip_name}_3mm_Rear_Fillet_TEMP",
                clip_rear_fillet_profile(z_direction),
                -CASE_HALF_WIDTH_MM if max_x < 0.0 else SIDE_WALL_INNER_FACE_X_MM,
                -SIDE_WALL_INNER_FACE_X_MM if max_x < 0.0 else CASE_HALF_WIDTH_MM,
            )
            apply_union(result, rear_fillet, f"Fillet_{side_name}_{tip_name}_Rear_Transition")

    bottom_outline = [
        (BOTTOM_OPENING_HALF_WIDTH_MM, BOTTOM_OPENING_MAX_Z_MM),
        (-BOTTOM_OPENING_HALF_WIDTH_MM, BOTTOM_OPENING_MAX_Z_MM),
        (-BOTTOM_OPENING_HALF_WIDTH_MM, BOTTOM_OPENING_MIN_Z_MM),
        (BOTTOM_OPENING_HALF_WIDTH_MM, BOTTOM_OPENING_MIN_Z_MM),
    ]
    bottom_cutter = create_prism_cutter(
        collection,
        "K80pro_Bottom_Center_Opening_TEMP",
        bottom_outline,
        SIDE_CUT_REAR_Y_MM,
        SIDE_CUT_FRONT_Y_MM,
    )
    apply_difference(result, bottom_cutter, "Open_Bottom_Charging_Span")

    for x_direction, side_name in ((-1.0, "Left"), (1.0, "Right")):
        bottom_roundover = create_z_prism_cutter(
            collection,
            f"K80pro_Bottom_{side_name}_3mm_Roundover_TEMP",
            bottom_tip_roundover_profile(x_direction),
            BOTTOM_ROUNDOVER_MIN_Z_MM,
            BOTTOM_ROUNDOVER_MAX_Z_MM,
        )
        apply_difference(result, bottom_roundover, f"Round_Bottom_{side_name}_Corner_Tip")

    raise_retention_height(result.data)

    solid.clean_mesh(result.data, back_plane_y)
    result.data.calc_loop_triangles()
    result["edit_description"] = (
        "Four-corner partial-wrap case with a three-side-balanced camera-derived opening, shortened corner "
        "retainers, no button bridges, 3 mm clip-tip roundovers, 3 mm rear transition fillets, "
        "an open charging span, and 0.7 mm extra internal retention height"
    )
    result["back_plane_y_mm"] = back_plane_y
    result["camera_center_xz_mm"] = list(CAMERA_CENTER_XZ_MM)
    result["camera_reference_radius_mm"] = CAMERA_REFERENCE_RADIUS_MM
    result["camera_clear_radius_mm"] = CAMERA_CLEAR_RADIUS_MM
    result["camera_and_back_opening_combined"] = True
    result["combined_opening_bounds_xz_mm"] = [
        COMBINED_OPENING_MIN_X_MM,
        COMBINED_OPENING_MAX_X_MM,
        COMBINED_OPENING_MIN_Z_MM,
        COMBINED_OPENING_MAX_Z_MM,
    ]
    result["combined_camera_corner_center_xz_mm"] = list(CAMERA_CENTER_XZ_MM)
    result["large_opening_width_mm"] = COMBINED_OPENING_HALF_WIDTH_MM * 2.0
    result["large_opening_height_mm"] = COMBINED_OPENING_HALF_HEIGHT_MM * 2.0
    result["large_opening_corner_radius_mm"] = COMBINED_OPENING_CORNER_RADIUS_MM
    result["side_opening_length_mm"] = SIDE_OPENING_HALF_HEIGHT_MM * 2.0
    result["corner_retainer_nominal_length_mm"] = CASE_HALF_HEIGHT_MM - SIDE_OPENING_HALF_HEIGHT_MM
    result["clip_tip_roundover_radius_mm"] = CLIP_TIP_ROUNDOVER_RADIUS_MM
    result["clip_tip_roundover_segments"] = CLIP_TIP_ROUNDOVER_SEGMENTS
    result["clip_rear_fillet_radius_mm"] = CLIP_REAR_FILLET_RADIUS_MM
    result["clip_rear_fillet_segments"] = CLIP_REAR_FILLET_SEGMENTS
    result["retention_height_raise_mm"] = RETENTION_HEIGHT_RAISE_MM
    result["bottom_center_open"] = True
    result["bottom_opening_half_width_mm"] = BOTTOM_OPENING_HALF_WIDTH_MM
    result["bottom_tip_roundover_radius_mm"] = BOTTOM_TIP_ROUNDOVER_RADIUS_MM
    result["bottom_tip_roundover_segments"] = BOTTOM_TIP_ROUNDOVER_SEGMENTS
    result["three_side_frame_width_mm"] = THREE_SIDE_FRAME_WIDTH_MM
    result["side_wall_inner_face_x_mm"] = SIDE_WALL_INNER_FACE_X_MM

    for candidate in bpy.data.objects:
        if candidate.type == "MESH" and candidate != result and candidate.name not in {"Flat_Preview_Ground", "PREVIEW_FLOOR"}:
            candidate.hide_viewport = True
            candidate.hide_render = True

    outputs = export_outputs(result, args.output_dir, back_plane_y)
    outputs.update(render_previews(result, args.output_dir))
    blend_path = args.output_dir / f"{OUTPUT_STEM}.blend"
    outputs["blend"] = str(blend_path)
    report = {
        "status": "generated",
        "input_blend": str(args.input_blend),
        "operation": "Add 0.7 mm fit height, open the bottom charging span, and retain rounded two-corner supports",
        "camera_reference_radius_mm": CAMERA_REFERENCE_RADIUS_MM,
        "camera_clear_radius_mm": CAMERA_CLEAR_RADIUS_MM,
        "combined_opening_bounds_xz_mm": [
            COMBINED_OPENING_MIN_X_MM,
            COMBINED_OPENING_MAX_X_MM,
            COMBINED_OPENING_MIN_Z_MM,
            COMBINED_OPENING_MAX_Z_MM,
        ],
        "combined_camera_corner_center_xz_mm": list(CAMERA_CENTER_XZ_MM),
        "large_opening_corner_radius_mm": COMBINED_OPENING_CORNER_RADIUS_MM,
        "side_opening_length_mm": SIDE_OPENING_HALF_HEIGHT_MM * 2.0,
        "corner_retainer_nominal_length_mm": CASE_HALF_HEIGHT_MM - SIDE_OPENING_HALF_HEIGHT_MM,
        "clip_tip_roundover_radius_mm": CLIP_TIP_ROUNDOVER_RADIUS_MM,
        "clip_tip_roundover_segments": CLIP_TIP_ROUNDOVER_SEGMENTS,
        "clip_rear_fillet_radius_mm": CLIP_REAR_FILLET_RADIUS_MM,
        "clip_rear_fillet_segments": CLIP_REAR_FILLET_SEGMENTS,
        "retention_height_raise_mm": RETENTION_HEIGHT_RAISE_MM,
        "bottom_center_open": True,
        "bottom_opening_half_width_mm": BOTTOM_OPENING_HALF_WIDTH_MM,
        "bottom_tip_roundover_radius_mm": BOTTOM_TIP_ROUNDOVER_RADIUS_MM,
        "bottom_tip_roundover_segments": BOTTOM_TIP_ROUNDOVER_SEGMENTS,
        "three_side_frame_width_mm": THREE_SIDE_FRAME_WIDTH_MM,
        "side_wall_inner_face_x_mm": SIDE_WALL_INNER_FACE_X_MM,
        "mesh": flat.mesh_stats(result.data),
        "outputs": outputs,
    }
    report_path = args.output_dir / "four_corner_case_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    bpy.context.scene["four_corner_case_report"] = str(report_path)
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    print("K80PRO_FOUR_CORNER_REPORT=" + json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
