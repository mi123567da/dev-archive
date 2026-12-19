"""Close every K80 Pro case cut-out except the camera aperture."""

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
import verify_camera_only_case as verify  # noqa: E402


OUTPUT_STEM = "K80pro_case_camera_only"
OBJECT_NAME = "K80pro_Camera_Only"
CAMERA_INNER_RADIUS_MM = verify.CAMERA_INNER_RADIUS_MM
CAMERA_OUTER_RADIUS_MM = verify.CAMERA_OUTER_RADIUS_MM


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-blend", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def rounded_outline(half_width: float, half_height: float, radius: float) -> list[tuple[float, float]]:
    result: list[tuple[float, float]] = []
    segments_per_corner = 24
    corners = (
        (half_width - radius, half_height - radius, 0.0),
        (-half_width + radius, half_height - radius, 90.0),
        (-half_width + radius, -half_height + radius, 180.0),
        (half_width - radius, -half_height + radius, 270.0),
    )
    for center_x, center_z, start_degrees in corners:
        for index in range(segments_per_corner):
            angle = math.radians(start_degrees + 90.0 * index / segments_per_corner)
            result.append(
                (
                    center_x + math.cos(angle) * radius,
                    center_z + math.sin(angle) * radius,
                )
            )
    return result


def create_perimeter_filler(collection: bpy.types.Collection) -> bpy.types.Object:
    # The source wall is nominally 1.0 mm thick (outer X/Z at 38.75/81.40,
    # inner X/Z at 37.75/80.40).  Match the outer surface exactly so closed
    # cut-outs are visually flush, and overlap by roughly 0.1 mm inside so the
    # exact Boolean has real volume to join without materially changing fit.
    outer = rounded_outline(38.75, 81.40, 9.50)
    inner = rounded_outline(37.62, 80.27, 8.37)
    y_back = -0.20
    y_front = 5.75
    count = len(outer)
    vertices = (
        [(x, y_back, z) for x, z in outer]
        + [(x, y_front, z) for x, z in outer]
        + [(x, y_back, z) for x, z in inner]
        + [(x, y_front, z) for x, z in inner]
    )
    faces: list[tuple[int, int, int, int]] = []
    for index in range(count):
        next_index = (index + 1) % count
        outer_back = index
        outer_front = count + index
        inner_back = count * 2 + index
        inner_front = count * 3 + index
        next_outer_back = next_index
        next_outer_front = count + next_index
        next_inner_back = count * 2 + next_index
        next_inner_front = count * 3 + next_index
        faces.extend(
            (
                (outer_back, next_outer_back, next_outer_front, outer_front),
                (inner_back, inner_front, next_inner_front, next_inner_back),
                (outer_back, inner_back, next_inner_back, next_outer_back),
                (outer_front, next_outer_front, next_inner_front, inner_front),
            )
        )

    mesh = bpy.data.meshes.new("K80pro_Perimeter_Filler_Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.validate(verbose=True)
    mesh.update(calc_edges=True)
    filler = bpy.data.objects.new("K80pro_Perimeter_Filler_TEMP", mesh)
    collection.objects.link(filler)
    return filler


def flatten_non_camera_protrusions(mesh: bpy.types.Mesh, back_plane_y: float) -> int:
    """Flatten rear features while retaining the measured camera boss."""
    cx, cz = verify.CAMERA_CENTER_XZ_MM
    moved = 0
    for vertex in mesh.vertices:
        radius = math.hypot(vertex.co.x - cx, vertex.co.z - cz)
        if vertex.co.y < back_plane_y and radius > CAMERA_OUTER_RADIUS_MM + 0.25:
            vertex.co.y = back_plane_y
            moved += 1
    mesh.update()
    return moved


def clean_mesh_preserving_frustum(mesh: bpy.types.Mesh) -> None:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=1.0e-5)
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=1.0e-6)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    mesh.validate(verbose=True, clean_customdata=True)
    mesh.update(calc_edges=True)


def export_outputs(obj: bpy.types.Object, output_dir: Path) -> dict[str, str]:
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
    print_obj.name = "K80pro_Camera_Only_Print_TEMP"
    bpy.context.scene.collection.objects.link(print_obj)
    print_obj.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    min_y = min(vertex.co.y for vertex in obj.data.vertices)
    print_obj.location = (0.0, 0.0, -min_y)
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

    views = {
        "preview_rear": (
            output_dir / "K80pro_camera_only_preview_rear.png",
            (0.0, -250.0, 0.0),
            (0.0, 0.0, 0.0),
            188.0,
        ),
        "preview_3q": (
            output_dir / "K80pro_camera_only_preview_3q.png",
            (125.0, -235.0, 72.0),
            (0.0, 0.0, -3.0),
            205.0,
        ),
        "preview_inside": (
            output_dir / "K80pro_camera_only_preview_inside.png",
            (125.0, 235.0, 72.0),
            (0.0, 0.0, -3.0),
            205.0,
        ),
    }
    outputs = {}
    for name, (path, location, target, scale) in views.items():
        camera.data.ortho_scale = scale
        camera.location = location
        flat.point_at(camera, Vector(target))
        scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)
        outputs[name] = str(path)
    return outputs


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(args.input_blend))
    source = bpy.data.objects.get("K80pro_Optimized")
    if source is None or source.type != "MESH":
        raise RuntimeError("Input BLEND does not contain K80pro_Optimized")

    back_plane_y = flat.detect_back_plane(source.data)
    camera_radius = CAMERA_INNER_RADIUS_MM
    collection = bpy.data.collections.new("CAMERA_ONLY")
    bpy.context.scene.collection.children.link(collection)

    result = source.copy()
    result.data = source.data.copy()
    result.name = OBJECT_NAME
    result.data.name = f"{OBJECT_NAME}_Mesh"
    collection.objects.link(result)
    result.data.materials.clear()
    result.data.materials.append(flat.new_material())

    flattened_vertices = flatten_non_camera_protrusions(result.data, back_plane_y)
    clean_mesh_preserving_frustum(result.data)

    plate = solid.create_rounded_plate(
        collection,
        plane_y=back_plane_y,
        inner_y=-1.95,
        half_width=36.9,
        half_height=79.55,
        corner_radius=8.8,
    )
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=192,
        radius=CAMERA_INNER_RADIUS_MM,
        depth=12.0,
        location=(verify.CAMERA_CENTER_XZ_MM[0], 0.0, verify.CAMERA_CENTER_XZ_MM[1]),
        rotation=(math.radians(90.0), 0.0, 0.0),
    )
    camera_cutter = bpy.context.active_object
    camera_cutter.name = "K80pro_Camera_Inner_Cutter_TEMP"
    for target_collection in list(camera_cutter.users_collection):
        target_collection.objects.unlink(camera_cutter)
    collection.objects.link(camera_cutter)
    solid.apply_boolean(plate, camera_cutter, "DIFFERENCE", "Cut_Original_Camera_Inner_Opening")
    bpy.data.objects.remove(camera_cutter, do_unlink=True)
    solid.apply_boolean(result, plate, "UNION", "Fill_Back_Outside_Original_Camera_Boss")
    bpy.data.objects.remove(plate, do_unlink=True)

    filler = create_perimeter_filler(collection)
    solid.apply_boolean(result, filler, "UNION", "Fill_All_Perimeter_Cutouts")
    bpy.data.objects.remove(filler, do_unlink=True)
    clean_mesh_preserving_frustum(result.data)

    # The downloaded tessellation contains overlapping open shells.  A fine
    # voxel remesh unifies the retained source boss, flat rear plate, and wall
    # fillers into one printable body without replacing the boss by a cylinder.
    flat.select_only(result)
    result.data.remesh_voxel_size = 0.12
    result.data.remesh_voxel_adaptivity = 0.0
    result.data.use_remesh_fix_poles = True
    result.data.use_remesh_preserve_volume = True
    bpy.ops.object.voxel_remesh()
    clean_mesh_preserving_frustum(result.data)

    decimate = result.modifiers.new(name="Reduce_Camera_Only_Voxel_Mesh", type="DECIMATE")
    decimate.decimate_type = "COLLAPSE"
    decimate.ratio = 0.04
    flat.select_only(result)
    bpy.ops.object.modifier_apply(modifier=decimate.name)
    clean_mesh_preserving_frustum(result.data)

    topology = verify.mesh_topology(result.data)
    perimeter = verify.verify_perimeter(result.data)
    rear_and_cavity = verify.verify_rear_and_cavity(result.data, camera_radius)
    camera_frustum = verify.verify_camera_frustum(result.data)
    if topology["boundary_edges"] or topology["non_manifold_edges"] or topology["signed_volume_mm3"] <= 0.0:
        raise RuntimeError(f"Camera-only Boolean produced invalid topology: {topology}")
    if perimeter["failures"]:
        raise RuntimeError(f"Perimeter cut-outs remain: {perimeter['failures'][:12]}")
    if rear_and_cavity["camera_open_failures"]:
        raise RuntimeError("Camera aperture was capped")
    if camera_frustum["failures"]:
        raise RuntimeError(f"Original camera frustum was not preserved: {camera_frustum['failures'][:8]}")
    if not rear_and_cavity["front_cavity_open"]:
        raise RuntimeError("Front phone cavity was capped")

    for name in ("OPTIMIZED", "SOURCE_CAD"):
        old_collection = bpy.data.collections.get(name)
        if old_collection is not None:
            old_collection.hide_viewport = True
            old_collection.hide_render = True

    result["edit_description"] = (
        "Continuous flat rear and sealed perimeter; only camera aperture and front phone cavity remain open"
    )
    result["back_plane_y_mm"] = back_plane_y
    result["camera_center_xz_mm"] = list(verify.CAMERA_CENTER_XZ_MM)
    result["camera_opening_radius_mm"] = camera_radius
    result["camera_outer_radius_mm"] = CAMERA_OUTER_RADIUS_MM
    result["camera_boss_protrusion_depth_mm"] = 2.5
    result["camera_profile_preserved_from_source"] = True
    result["all_non_camera_cutouts_filled"] = True
    result["front_phone_cavity_preserved"] = True
    result["perimeter_filler_y_range_mm"] = [-0.20, 5.75]

    outputs = export_outputs(result, args.output_dir)
    outputs.update(render_previews(result, args.output_dir))
    blend_path = args.output_dir / f"{OUTPUT_STEM}.blend"
    outputs["blend"] = str(blend_path)

    report = {
        "status": "generated",
        "input_blend": str(args.input_blend),
        "operation": (
            "Fill all rear decoration and perimeter cut-outs; preserve the camera aperture and front phone cavity"
        ),
        "camera_opening_radius_mm": camera_radius,
        "camera_outer_radius_mm": CAMERA_OUTER_RADIUS_MM,
        "flattened_non_camera_vertices": flattened_vertices,
        "mesh": {**verify.mesh_topology(result.data), "bounds": verify.mesh_bounds(result.data)},
        "rear_and_cavity_checks": rear_and_cavity,
        "camera_frustum_checks": camera_frustum,
        "perimeter_checks": perimeter,
        "outputs": outputs,
    }
    report_path = args.output_dir / "camera_only_build_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    bpy.context.scene["camera_only_build_report"] = str(report_path)
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    print("K80PRO_CAMERA_ONLY_BUILD=" + json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
