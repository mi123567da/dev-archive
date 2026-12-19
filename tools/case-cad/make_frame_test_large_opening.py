"""Create a material-saving K80 Pro frame-fit test with one large rear opening."""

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
import make_simple_solid_back as solid  # noqa: E402


OUTPUT_STEM = "K80pro_case_frame_test_large_opening"
OBJECT_NAME = "K80pro_Frame_Test_Large_Opening"
HOLE_HALF_WIDTH_MM = 30.0
HOLE_HALF_HEIGHT_MM = 66.0
HOLE_CENTER_Z_MM = 1.0
HOLE_CORNER_RADIUS_MM = 8.0


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-blend", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def create_rounded_box_cutter(collection: bpy.types.Collection) -> bpy.types.Object:
    outline: list[tuple[float, float]] = []
    segments = 20
    corners = [
        (HOLE_HALF_WIDTH_MM - HOLE_CORNER_RADIUS_MM, HOLE_CENTER_Z_MM + HOLE_HALF_HEIGHT_MM - HOLE_CORNER_RADIUS_MM, 0.0),
        (-HOLE_HALF_WIDTH_MM + HOLE_CORNER_RADIUS_MM, HOLE_CENTER_Z_MM + HOLE_HALF_HEIGHT_MM - HOLE_CORNER_RADIUS_MM, 90.0),
        (-HOLE_HALF_WIDTH_MM + HOLE_CORNER_RADIUS_MM, HOLE_CENTER_Z_MM - HOLE_HALF_HEIGHT_MM + HOLE_CORNER_RADIUS_MM, 180.0),
        (HOLE_HALF_WIDTH_MM - HOLE_CORNER_RADIUS_MM, HOLE_CENTER_Z_MM - HOLE_HALF_HEIGHT_MM + HOLE_CORNER_RADIUS_MM, 270.0),
    ]
    for center_x, center_z, start_degrees in corners:
        for index in range(segments + 1):
            angle = math.radians(start_degrees + 90.0 * index / segments)
            outline.append(
                (
                    center_x + math.cos(angle) * HOLE_CORNER_RADIUS_MM,
                    center_z + math.sin(angle) * HOLE_CORNER_RADIUS_MM,
                )
            )

    rear_y = -15.0
    front_y = 15.0
    ring_size = len(outline)
    vertices = [(x, rear_y, z) for x, z in outline] + [(x, front_y, z) for x, z in outline]
    faces: list[tuple[int, ...]] = [tuple(range(ring_size - 1, -1, -1)), tuple(range(ring_size, ring_size * 2))]
    for index in range(ring_size):
        next_index = (index + 1) % ring_size
        faces.append((index, next_index, ring_size + next_index, ring_size + index))
    # Keep the cutter's normals outward.  The original winding produced a
    # negative signed volume, which makes Blender's Boolean classify the
    # cutter exterior as its interior and erase the whole target on DIFFERENCE.
    faces = [tuple(reversed(face)) for face in faces]

    mesh = bpy.data.meshes.new("K80pro_Large_Back_Opening_Cutter_Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.validate(verbose=True)
    mesh.update(calc_edges=True)
    cutter = bpy.data.objects.new("K80pro_Large_Back_Opening_Cutter_TEMP", mesh)
    collection.objects.link(cutter)
    return cutter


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
    print_obj.name = "K80pro_Frame_Test_Print_TEMP"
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
        ("3q", (125.0, -235.0, 72.0), 205.0, Vector((0.0, 0.0, -3.0))),
        ("inside", (125.0, 235.0, 72.0), 205.0, Vector((0.0, 0.0, -3.0))),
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


def verify_large_opening(mesh: bpy.types.Mesh, plane_y: float) -> dict[str, object]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    tree = BVHTree.FromBMesh(bm)

    def rear_hit(x: float, z: float):
        return tree.ray_cast(Vector((x, plane_y - 10.0, z)), Vector((0.0, 1.0, 0.0)), 30.0)[0]

    hole_failures = []
    hole_samples = 0
    sample_min_x = math.ceil(-HOLE_HALF_WIDTH_MM + 6.0)
    sample_max_x = math.floor(HOLE_HALF_WIDTH_MM - 6.0)
    sample_min_z = math.ceil(HOLE_CENTER_Z_MM - HOLE_HALF_HEIGHT_MM + HOLE_CORNER_RADIUS_MM)
    sample_max_z = math.floor(HOLE_CENTER_Z_MM + HOLE_HALF_HEIGHT_MM - HOLE_CORNER_RADIUS_MM)
    for x in range(sample_min_x, sample_max_x + 1, 6):
        for z in range(sample_min_z, sample_max_z + 1, 6):
            hole_samples += 1
            hit = rear_hit(float(x), float(z))
            if hit is not None:
                hole_failures.append({"x": x, "z": z, "hit_y": hit.y})

    ring_samples = [
        (-HOLE_HALF_WIDTH_MM - 3.0, HOLE_CENTER_Z_MM),
        (HOLE_HALF_WIDTH_MM + 3.0, HOLE_CENTER_Z_MM),
        (0.0, HOLE_CENTER_Z_MM - HOLE_HALF_HEIGHT_MM - 7.0),
        (0.0, HOLE_CENTER_Z_MM + HOLE_HALF_HEIGHT_MM + 7.0),
    ]
    ring_failures = []
    for x, z in ring_samples:
        hit = rear_hit(x, z)
        if hit is None or not math.isclose(hit.y, plane_y, abs_tol=0.04):
            ring_failures.append({"x": x, "z": z, "hit_y": None if hit is None else hit.y})

    bm.free()
    return {
        "large_opening_width_mm": HOLE_HALF_WIDTH_MM * 2.0,
        "large_opening_height_mm": HOLE_HALF_HEIGHT_MM * 2.0,
        "large_opening_center_z_mm": HOLE_CENTER_Z_MM,
        "large_opening_corner_radius_mm": HOLE_CORNER_RADIUS_MM,
        "large_opening_sample_count": hole_samples,
        "large_opening_failures": hole_failures,
        "retained_ring_sample_count": len(ring_samples),
        "retained_ring_failures": ring_failures,
        "vertices_below_rear_plane": sum(1 for vertex in mesh.vertices if vertex.co.y < plane_y - 0.04),
    }


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(args.input_blend))
    source = bpy.data.objects.get("K80pro_Simple_Solid_Back")
    if source is None:
        raise RuntimeError("Input BLEND does not contain K80pro_Simple_Solid_Back")
    plane_y = float(source.get("back_plane_y_mm", -3.65))

    collection = bpy.data.collections.new("FRAME_TEST_LARGE_OPENING")
    bpy.context.scene.collection.children.link(collection)
    frame = source.copy()
    frame.data = source.data.copy()
    frame.name = OBJECT_NAME
    frame.data.name = f"{OBJECT_NAME}_Mesh"
    collection.objects.link(frame)

    cutter = create_rounded_box_cutter(collection)
    print("FRAME_TEST_DIAGNOSTIC_SOURCE=" + json.dumps({
        "vertices": len(frame.data.vertices),
        "polygons": len(frame.data.polygons),
        "dimensions": list(frame.dimensions),
        "scale": list(frame.scale),
        "location": list(frame.location),
    }))
    print("FRAME_TEST_DIAGNOSTIC_CUTTER=" + json.dumps({
        "vertices": len(cutter.data.vertices),
        "polygons": len(cutter.data.polygons),
        "dimensions": list(cutter.dimensions),
        "scale": list(cutter.scale),
        "location": list(cutter.location),
        "mesh": flat.mesh_stats(cutter.data),
    }))
    modifier = frame.modifiers.new(name="Cut_Large_Back_Opening", type="BOOLEAN")
    modifier.operation = "DIFFERENCE"
    modifier.solver = "MANIFOLD"
    modifier.object = cutter
    flat.select_only(frame)
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    print("FRAME_TEST_DIAGNOSTIC_AFTER_BOOLEAN=" + json.dumps({
        "vertices": len(frame.data.vertices),
        "polygons": len(frame.data.polygons),
    }))
    bpy.data.objects.remove(cutter, do_unlink=True)
    solid.clean_mesh(frame.data, plane_y)
    frame.data.calc_loop_triangles()

    for candidate in bpy.data.objects:
        if candidate.type == "MESH" and candidate != frame and candidate.name != "PREVIEW_FLOOR":
            candidate.hide_viewport = True
            candidate.hide_render = True

    checks = verify_large_opening(frame.data, plane_y)
    stats = flat.mesh_stats(frame.data)
    if checks["large_opening_failures"]:
        raise RuntimeError(f"Large opening contains residual geometry: {checks['large_opening_failures'][:12]}")
    if checks["retained_ring_failures"]:
        raise RuntimeError(f"Retained rear ring is incomplete: {checks['retained_ring_failures']}")
    if checks["vertices_below_rear_plane"] != 0:
        raise RuntimeError("Geometry protrudes below the rear plane")
    if stats["boundary_edges"] != 0 or stats["non_manifold_edges"] != 0:
        raise RuntimeError(f"Boolean result is not watertight/manifold: {stats}")
    if stats["signed_volume_mm3"] <= 0.0:
        raise RuntimeError("Boolean result has non-positive volume")

    frame["edit_description"] = (
        f"Material-saving frame-fit test with one "
        f"{HOLE_HALF_WIDTH_MM * 2.0:g} x {HOLE_HALF_HEIGHT_MM * 2.0:g} mm rounded rear opening"
    )
    frame["back_plane_y_mm"] = plane_y
    frame["large_opening_width_mm"] = HOLE_HALF_WIDTH_MM * 2.0
    frame["large_opening_height_mm"] = HOLE_HALF_HEIGHT_MM * 2.0
    frame["large_opening_corner_radius_mm"] = HOLE_CORNER_RADIUS_MM

    outputs = export_outputs(frame, args.output_dir, plane_y)
    outputs.update(render_previews(frame, args.output_dir))
    blend_path = args.output_dir / f"{OUTPUT_STEM}.blend"
    outputs["blend"] = str(blend_path)

    report = {
        "status": "generated",
        "input_blend": str(args.input_blend),
        "operation": (
            f"Cut one {HOLE_HALF_WIDTH_MM * 2.0:g} x {HOLE_HALF_HEIGHT_MM * 2.0:g} mm rounded "
            "through-opening from the flat rear plate for a low-material fit test"
        ),
        "mesh": stats,
        "geometry_checks": checks,
        "outputs": outputs,
    }
    report_path = args.output_dir / f"{OUTPUT_STEM}_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    bpy.context.scene["frame_test_large_opening_report"] = str(report_path)
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    print("K80PRO_FRAME_TEST_REPORT=" + json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
