"""Create a simplified K80 Pro test case with a continuous flat solid back."""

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


OUTPUT_STEM = "K80pro_case_simple_solid_back"
CAMERA_CENTER_XZ_MM = flat.CAMERA_CENTER_XZ_MM


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-blend", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def first_rear_hit(tree: BVHTree, x: float, z: float, plane_y: float):
    return tree.ray_cast(Vector((x, plane_y - 10.0, z)), Vector((0.0, 1.0, 0.0)), 30.0)[0]


def detect_camera_radius(mesh: bpy.types.Mesh, plane_y: float) -> float:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    tree = BVHTree.FromBMesh(bm)
    cx, cz = CAMERA_CENTER_XZ_MM
    radii = []
    for angle_degrees in range(0, 360, 5):
        angle = math.radians(angle_degrees)
        found = None
        radius = 8.0
        while radius <= 25.0:
            x = cx + math.cos(angle) * radius
            z = cz + math.sin(angle) * radius
            hit = first_rear_hit(tree, x, z, plane_y)
            if hit is not None and math.isclose(hit.y, plane_y, abs_tol=0.04):
                found = radius
                break
            radius += 0.1
        if found is not None:
            radii.append(found)
    bm.free()
    if len(radii) < 48:
        raise RuntimeError(f"Camera opening detection was incomplete: {len(radii)} angular samples")
    radii.sort()
    median = radii[len(radii) // 2]
    return round(median + 0.15, 2)


def create_rounded_plate(
    collection: bpy.types.Collection,
    plane_y: float,
    inner_y: float,
    half_width: float,
    half_height: float,
    corner_radius: float,
) -> bpy.types.Object:
    outline: list[tuple[float, float]] = []
    segments_per_corner = 20
    corners = [
        (half_width - corner_radius, half_height - corner_radius, 0.0),
        (-half_width + corner_radius, half_height - corner_radius, 90.0),
        (-half_width + corner_radius, -half_height + corner_radius, 180.0),
        (half_width - corner_radius, -half_height + corner_radius, 270.0),
    ]
    for center_x, center_z, start_degrees in corners:
        for index in range(segments_per_corner + 1):
            angle = math.radians(start_degrees + 90.0 * index / segments_per_corner)
            outline.append(
                (
                    center_x + math.cos(angle) * corner_radius,
                    center_z + math.sin(angle) * corner_radius,
                )
            )

    rear_y = plane_y - 0.02
    vertices = [(x, rear_y, z) for x, z in outline] + [(x, inner_y, z) for x, z in outline]
    ring_size = len(outline)
    faces: list[tuple[int, ...]] = [tuple(range(ring_size - 1, -1, -1)), tuple(range(ring_size, ring_size * 2))]
    for index in range(ring_size):
        next_index = (index + 1) % ring_size
        faces.append((index, next_index, ring_size + next_index, ring_size + index))

    mesh = bpy.data.meshes.new("K80pro_Simple_Back_Plate_Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.validate(verbose=True)
    mesh.update(calc_edges=True)
    plate = bpy.data.objects.new("K80pro_Simple_Back_Plate", mesh)
    collection.objects.link(plate)
    return plate


def apply_boolean(target: bpy.types.Object, cutter: bpy.types.Object, operation: str, name: str) -> None:
    modifier = target.modifiers.new(name=name, type="BOOLEAN")
    modifier.operation = operation
    modifier.solver = "EXACT"
    modifier.object = cutter
    flat.select_only(target)
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def clean_mesh(mesh: bpy.types.Mesh, plane_y: float) -> None:
    for vertex in mesh.vertices:
        if vertex.co.y < plane_y + 0.22:
            vertex.co.y = plane_y
    mesh.update()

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


def validate_surface(mesh: bpy.types.Mesh, plane_y: float, camera_radius: float) -> dict[str, object]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    tree = BVHTree.FromBMesh(bm)
    cx, cz = CAMERA_CENTER_XZ_MM
    camera_center_open = first_rear_hit(tree, cx, cz, plane_y) is None

    target_samples = []
    failed_samples = []
    for z in range(-72, 73, 6):
        for x in range(-30, 31, 6):
            if math.hypot(x - cx, z - cz) <= camera_radius + 1.0:
                continue
            hit = first_rear_hit(tree, float(x), float(z), plane_y)
            target_samples.append((x, z))
            if hit is None or not math.isclose(hit.y, plane_y, abs_tol=0.04):
                failed_samples.append(
                    {
                        "x": x,
                        "z": z,
                        "hit_y": None if hit is None else hit.y,
                    }
                )

    feature_samples = []
    for x in (-24.0, -16.0, 16.0, 24.0):
        for z in (-34.0, -26.0, -18.0, -10.0):
            hit = first_rear_hit(tree, x, z, plane_y)
            feature_samples.append(
                {
                    "x": x,
                    "z": z,
                    "hit_y": None if hit is None else hit.y,
                    "on_plane": hit is not None and math.isclose(hit.y, plane_y, abs_tol=0.04),
                }
            )
    bm.free()
    return {
        "camera_center_open": camera_center_open,
        "solid_back_sample_count": len(target_samples),
        "solid_back_failed_samples": failed_samples,
        "solid_back_passed": not failed_samples,
        "former_feature_region_samples": feature_samples,
        "former_feature_region_all_on_plane": all(item["on_plane"] for item in feature_samples),
    }


def export_outputs(obj: bpy.types.Object, output_dir: Path, plane_y: float) -> dict[str, str]:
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
    print_obj.name = "K80pro_Simple_Solid_Back_Print_TEMP"
    bpy.context.scene.collection.objects.link(print_obj)
    print_obj.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    print_obj.location = (0.0, 0.0, -plane_y)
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
    return {"stl_mm": str(stl_path), "print_oriented_stl_mm": str(print_stl_path), "glb": str(glb_path)}


def render_previews(obj: bpy.types.Object, output_dir: Path) -> dict[str, str]:
    scene = bpy.context.scene
    camera = flat.ensure_preview_stage()
    scene.camera = camera
    scene.render.resolution_x = 960
    scene.render.resolution_y = 1200
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"

    rear_path = output_dir / "K80pro_simple_solid_back_preview_rear.png"
    camera.data.ortho_scale = 188.0
    camera.location = (0.0, -250.0, 0.0)
    flat.point_at(camera, Vector((0.0, 0.0, 0.0)))
    scene.render.filepath = str(rear_path)
    bpy.ops.render.render(write_still=True)

    three_quarter_path = output_dir / "K80pro_simple_solid_back_preview_3q.png"
    camera.data.ortho_scale = 205.0
    camera.location = (125.0, -235.0, 72.0)
    flat.point_at(camera, Vector((0.0, 0.0, -3.0)))
    scene.render.filepath = str(three_quarter_path)
    bpy.ops.render.render(write_still=True)
    return {"preview_rear": str(rear_path), "preview_3q": str(three_quarter_path)}


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(args.input_blend))
    source = bpy.data.objects.get("K80pro_Flat_Back")
    if source is None:
        raise RuntimeError("Input BLEND does not contain K80pro_Flat_Back")

    plane_y = float(source.get("back_plane_y_mm", -3.65))
    camera_radius = detect_camera_radius(source.data, plane_y)
    collection = bpy.data.collections.new("SIMPLE_SOLID_BACK")
    bpy.context.scene.collection.children.link(collection)

    simple = source.copy()
    simple.data = source.data.copy()
    simple.name = "K80pro_Simple_Solid_Back"
    simple.data.name = "K80pro_Simple_Solid_Back_Mesh"
    collection.objects.link(simple)
    simple.data.materials.clear()
    simple.data.materials.append(flat.new_material())

    plate = create_rounded_plate(
        collection,
        plane_y=plane_y,
        inner_y=-1.95,
        half_width=36.9,
        half_height=79.55,
        corner_radius=8.8,
    )
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=128,
        radius=camera_radius,
        depth=12.0,
        location=(CAMERA_CENTER_XZ_MM[0], 0.0, CAMERA_CENTER_XZ_MM[1]),
        rotation=(math.radians(90.0), 0.0, 0.0),
    )
    camera_cutter = bpy.context.active_object
    camera_cutter.name = "K80pro_Camera_Cutter_TEMP"
    for target_collection in list(camera_cutter.users_collection):
        target_collection.objects.unlink(camera_cutter)
    collection.objects.link(camera_cutter)

    apply_boolean(plate, camera_cutter, "DIFFERENCE", "Cut_Camera_Opening")
    bpy.data.objects.remove(camera_cutter, do_unlink=True)
    apply_boolean(simple, plate, "UNION", "Union_Solid_Back_Plate")
    bpy.data.objects.remove(plate, do_unlink=True)
    clean_mesh(simple.data, plane_y)

    # The downloaded source contains open and overlapping shells.  A fine voxel
    # remesh turns the combined case and plate into one printable watertight body
    # while retaining the millimetre-scale side openings.
    flat.select_only(simple)
    simple.data.remesh_voxel_size = 0.18
    simple.data.remesh_voxel_adaptivity = 0.0
    simple.data.use_remesh_fix_poles = True
    simple.data.use_remesh_preserve_volume = True
    bpy.ops.object.voxel_remesh()
    clean_mesh(simple.data, plane_y)

    decimate = simple.modifiers.new(name="Reduce_Voxel_Mesh", type="DECIMATE")
    decimate.decimate_type = "COLLAPSE"
    decimate.ratio = 0.06
    flat.select_only(simple)
    bpy.ops.object.modifier_apply(modifier=decimate.name)
    clean_mesh(simple.data, plane_y)

    original_collection = bpy.data.collections.get("FLAT_BACK")
    if original_collection is not None:
        original_collection.hide_viewport = True
        original_collection.hide_render = True

    checks = validate_surface(simple.data, plane_y, camera_radius)
    if not checks["camera_center_open"]:
        raise RuntimeError("Camera opening was capped")
    if not checks["solid_back_passed"]:
        raise RuntimeError(f"Solid back validation failed: {checks['solid_back_failed_samples'][:12]}")
    if not checks["former_feature_region_all_on_plane"]:
        raise RuntimeError("One or more former rear-feature samples are not on the flat plane")

    simple["edit_description"] = "Simplified test case: solid flat back, no honeycomb openings, no rear stand features"
    simple["back_plane_y_mm"] = plane_y
    simple["camera_center_xz_mm"] = list(CAMERA_CENTER_XZ_MM)
    simple["camera_opening_radius_mm"] = camera_radius
    simple["honeycomb_removed"] = True
    simple["rear_features_removed"] = True

    outputs = export_outputs(simple, args.output_dir, plane_y)
    outputs.update(render_previews(simple, args.output_dir))
    blend_path = args.output_dir / f"{OUTPUT_STEM}.blend"
    outputs["blend"] = str(blend_path)

    report = {
        "status": "generated",
        "input_blend": str(args.input_blend),
        "operation": "Add a continuous flat solid rear plate; keep the primary border, side openings, and camera opening",
        "camera_opening_radius_mm": camera_radius,
        "mesh": flat.mesh_stats(simple.data),
        "surface_checks": checks,
        "outputs": outputs,
    }
    report_path = args.output_dir / "simple_solid_back_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    bpy.context.scene["simple_solid_back_report"] = str(report_path)
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    print("K80PRO_SIMPLE_SOLID_BACK_REPORT=" + json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
