"""Create a flat-back Blender variant while preserving the camera opening."""

from __future__ import annotations

import argparse
import collections
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


CAMERA_CENTER_XZ_MM = (12.75, -54.4)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-blend", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def point_at(obj: bpy.types.Object, target: Vector) -> None:
    obj.rotation_euler = (target - obj.location).to_track_quat("-Z", "Y").to_euler()


def stage_material(name: str, color: tuple[float, float, float, float], roughness: float) -> bpy.types.Material:
    material = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    material.diffuse_color = color
    material.use_nodes = True
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = color
    shader.inputs["Roughness"].default_value = roughness
    return material


def ensure_preview_stage() -> bpy.types.Object:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.world.use_nodes = True
    background = scene.world.node_tree.nodes.get("Background")
    background.inputs["Color"].default_value = (0.055, 0.070, 0.105, 1.0)
    background.inputs["Strength"].default_value = 0.75

    stage = bpy.data.collections.get("PREVIEW_STAGE")
    if stage is None:
        stage = bpy.data.collections.new("PREVIEW_STAGE")
        scene.collection.children.link(stage)

    camera = bpy.data.objects.get("Preview_Camera")
    if camera is None:
        camera_data = bpy.data.cameras.new("Preview_Camera")
        camera = bpy.data.objects.new("Preview_Camera", camera_data)
        stage.objects.link(camera)
        camera_data.type = "ORTHO"
        camera_data.ortho_scale = 210.0

    def area_light(name: str, location: tuple[float, float, float], energy: float, size: float, color: tuple[float, float, float]):
        existing = bpy.data.objects.get(name)
        if existing is not None:
            return existing
        data = bpy.data.lights.new(name=name, type="AREA")
        data.energy = energy
        data.shape = "DISK"
        data.size = size
        data.color = color
        light = bpy.data.objects.new(name, data)
        stage.objects.link(light)
        light.location = location
        point_at(light, Vector((0.0, 0.0, 0.0)))
        return light

    area_light("Flat_Key_Light", (120.0, -150.0, 130.0), 85000.0, 105.0, (0.72, 0.84, 1.0))
    area_light("Flat_Fill_Light", (-120.0, -80.0, 35.0), 52000.0, 90.0, (1.0, 0.72, 0.55))
    area_light("Flat_Rim_Light", (-40.0, 100.0, 150.0), 92000.0, 80.0, (0.40, 0.60, 1.0))

    ground = bpy.data.objects.get("Flat_Preview_Ground")
    if ground is None:
        mesh = bpy.data.meshes.new("Flat_Preview_Ground_Mesh")
        z = -82.2
        mesh.from_pydata([(-300.0, -300.0, z), (300.0, -300.0, z), (300.0, 300.0, z), (-300.0, 300.0, z)], [], [(0, 1, 2, 3)])
        ground = bpy.data.objects.new("Flat_Preview_Ground", mesh)
        stage.objects.link(ground)
        ground.data.materials.append(stage_material("Flat_Ground_Material", (0.070, 0.085, 0.120, 1.0), 0.42))
    return camera


def mesh_stats(mesh: bpy.types.Mesh) -> dict[str, float | int | list[float]]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.normal_update()
    xs = [vertex.co.x for vertex in bm.verts]
    ys = [vertex.co.y for vertex in bm.verts]
    zs = [vertex.co.z for vertex in bm.verts]
    result = {
        "vertices": len(bm.verts),
        "edges": len(bm.edges),
        "triangles": sum(max(0, len(face.verts) - 2) for face in bm.faces),
        "faces": len(bm.faces),
        "boundary_edges": sum(1 for edge in bm.edges if edge.is_boundary),
        "non_manifold_edges": sum(1 for edge in bm.edges if not edge.is_manifold),
        "signed_volume_mm3": bm.calc_volume(signed=True),
        "bounds_min_mm": [min(xs), min(ys), min(zs)],
        "bounds_max_mm": [max(xs), max(ys), max(zs)],
    }
    bm.free()
    return result


def detect_back_plane(mesh: bpy.types.Mesh) -> float:
    levels = collections.Counter(round(vertex.co.y, 4) for vertex in mesh.vertices)
    peak = max(levels.values())
    prominent = [level for level, count in levels.items() if count >= peak * 0.75]
    if len(prominent) < 2:
        raise RuntimeError(f"Could not confidently detect the two main back-sheet planes: {levels.most_common(8)}")
    plane = min(prominent)
    if not math.isclose(plane, -3.65, abs_tol=0.01):
        raise RuntimeError(f"Unexpected back plane {plane}; refusing to flatten an unverified region")
    return plane


def flatten_back(mesh: bpy.types.Mesh, back_plane_y: float) -> dict[str, float | int | list[float]]:
    moved_vertices = 0
    original_min_y = min(vertex.co.y for vertex in mesh.vertices)
    for vertex in mesh.vertices:
        if vertex.co.y < back_plane_y - 1.0e-6:
            vertex.co.y = back_plane_y
            moved_vertices += 1
    mesh.update()

    bm = bmesh.new()
    bm.from_mesh(mesh)
    before_cleanup_vertices = len(bm.verts)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=1.0e-5)
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=1.0e-6)

    bm.verts.index_update()
    seen_faces: set[tuple[int, ...]] = set()
    duplicate_faces = []
    for face in bm.faces:
        key = tuple(sorted(vertex.index for vertex in face.verts))
        if key in seen_faces:
            duplicate_faces.append(face)
        else:
            seen_faces.add(key)
    if duplicate_faces:
        bmesh.ops.delete(bm, geom=duplicate_faces, context="FACES_ONLY")

    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bm.normal_update()

    sharp_angle = math.radians(38.0)
    for edge in bm.edges:
        angle = edge.calc_face_angle(None) if edge.is_manifold else None
        edge.smooth = angle is not None and angle <= sharp_angle
    for face in bm.faces:
        face.smooth = True

    bm.to_mesh(mesh)
    bm.free()
    mesh.update(calc_edges=True)
    mesh.validate(verbose=True, clean_customdata=True)

    result = mesh_stats(mesh)
    result.update(
        {
            "back_plane_y_mm": back_plane_y,
            "removed_protrusion_depth_mm": back_plane_y - original_min_y,
            "vertices_moved_to_plane": moved_vertices,
            "cleanup_merged_vertices": before_cleanup_vertices - int(result["vertices"]),
            "removed_duplicate_faces": len(duplicate_faces),
        }
    )
    return result


def ray_checks(mesh: bpy.types.Mesh, back_plane_y: float) -> dict[str, object]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    tree = BVHTree.FromBMesh(bm)
    direction = Vector((0.0, 1.0, 0.0))
    camera_x, camera_z = CAMERA_CENTER_XZ_MM

    center_hit = tree.ray_cast(Vector((camera_x, back_plane_y - 5.0, camera_z)), direction, 20.0)
    surround_hits = []
    for angle_degrees in range(0, 360, 45):
        angle = math.radians(angle_degrees)
        sample_x = camera_x + math.cos(angle) * 25.0
        sample_z = camera_z + math.sin(angle) * 25.0
        hit = tree.ray_cast(Vector((sample_x, back_plane_y - 5.0, sample_z)), direction, 20.0)
        surround_hits.append(
            {
                "angle_degrees": angle_degrees,
                "hit": hit[0] is not None,
                "hit_y_mm": hit[0].y if hit[0] is not None else None,
            }
        )
    bm.free()
    return {
        "camera_center_xz_mm": list(CAMERA_CENTER_XZ_MM),
        "camera_center_open": center_hit[0] is None,
        "surround_hits": surround_hits,
        "surround_hit_count": sum(1 for item in surround_hits if item["hit"]),
    }


def new_material() -> bpy.types.Material:
    material = bpy.data.materials.get("Flat_Back_Orange") or bpy.data.materials.new("Flat_Back_Orange")
    material.diffuse_color = (0.72, 0.10, 0.025, 1.0)
    material.use_nodes = True
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (0.72, 0.10, 0.025, 1.0)
    shader.inputs["Roughness"].default_value = 0.26
    shader.inputs["Metallic"].default_value = 0.04
    return material


def select_only(obj: bpy.types.Object) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.hide_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def export_outputs(obj: bpy.types.Object, output_dir: Path, back_plane_y: float) -> dict[str, str]:
    glb_path = output_dir / "K80pro_case_flat_back.glb"
    stl_path = output_dir / "K80pro_case_flat_back_mm.stl"
    print_stl_path = output_dir / "K80pro_case_flat_back_print_oriented_mm.stl"

    select_only(obj)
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

    select_only(obj)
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
    print_obj.name = "K80pro_Flat_Back_Print_Oriented_TEMP"
    bpy.context.scene.collection.objects.link(print_obj)
    print_obj.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    print_obj.location = (0.0, 0.0, -back_plane_y)
    select_only(print_obj)
    bpy.ops.wm.stl_export(
        filepath=str(print_stl_path),
        export_selected_objects=True,
        apply_modifiers=True,
        use_scene_unit=False,
        global_scale=1.0,
        ascii_format=False,
    )
    bpy.data.objects.remove(print_obj, do_unlink=True)
    select_only(obj)
    return {"glb": str(glb_path), "stl_mm": str(stl_path), "print_oriented_stl_mm": str(print_stl_path)}


def render_previews(obj: bpy.types.Object, output_dir: Path) -> dict[str, str]:
    scene = bpy.context.scene
    camera = ensure_preview_stage()
    scene.camera = camera
    scene.render.resolution_x = 960
    scene.render.resolution_y = 1200
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"

    three_quarter = output_dir / "K80pro_flat_back_preview_3q.png"
    camera.location = (135.0, -230.0, 78.0)
    point_at(camera, Vector((0.0, 0.0, -4.0)))
    scene.render.filepath = str(three_quarter)
    bpy.ops.render.render(write_still=True)

    side = output_dir / "K80pro_flat_back_preview_side.png"
    camera.location = (245.0, -18.0, 18.0)
    point_at(camera, Vector((0.0, 0.0, -4.0)))
    camera.data.ortho_scale = 190.0
    scene.render.filepath = str(side)
    bpy.ops.render.render(write_still=True)
    return {"preview_3q": str(three_quarter), "preview_side": str(side)}


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(args.input_blend))

    original = bpy.data.objects.get("K80pro_Optimized")
    if original is None:
        raise RuntimeError("Input BLEND does not contain K80pro_Optimized")
    back_plane_y = detect_back_plane(original.data)

    existing = bpy.data.objects.get("K80pro_Flat_Back")
    if existing is not None:
        bpy.data.objects.remove(existing, do_unlink=True)
    existing_collection = bpy.data.collections.get("FLAT_BACK")
    if existing_collection is not None:
        bpy.data.collections.remove(existing_collection)

    flat_collection = bpy.data.collections.new("FLAT_BACK")
    bpy.context.scene.collection.children.link(flat_collection)
    flat_mesh = original.data.copy()
    flat_mesh.name = "K80pro_Flat_Back_Mesh"
    flat_obj = bpy.data.objects.new("K80pro_Flat_Back", flat_mesh)
    flat_collection.objects.link(flat_obj)
    flat_obj.data.materials.clear()
    flat_obj.data.materials.append(new_material())

    before = mesh_stats(original.data)
    after = flatten_back(flat_mesh, back_plane_y)
    checks = ray_checks(flat_mesh, back_plane_y)
    if not checks["camera_center_open"]:
        raise RuntimeError("Camera opening was capped; refusing to save")
    if int(checks["surround_hit_count"]) < 4:
        raise RuntimeError("Too little material remains around the camera opening")
    if not math.isclose(float(after["bounds_min_mm"][1]), back_plane_y, abs_tol=1.0e-5):
        raise RuntimeError("Back protrusions remain beyond the target plane")

    flat_obj["edit_description"] = "Camera and rear protrusions flattened to the original rear base plane"
    flat_obj["back_plane_y_mm"] = back_plane_y
    flat_obj["camera_center_xz_mm"] = list(CAMERA_CENTER_XZ_MM)
    flat_obj["camera_opening_preserved"] = True
    original_collection = bpy.data.collections.get("OPTIMIZED")
    if original_collection is not None:
        original_collection.hide_viewport = True
        original_collection.hide_render = True

    outputs = export_outputs(flat_obj, args.output_dir, back_plane_y)
    previews = render_previews(flat_obj, args.output_dir)
    outputs.update(previews)
    output_blend = args.output_dir / "K80pro_case_flat_back.blend"
    outputs["blend"] = str(output_blend)

    report = {
        "status": "generated",
        "input_blend": str(args.input_blend),
        "operation": "Clamp all rear protrusions to the detected original rear plane",
        "before": before,
        "after": after,
        "camera_opening_checks": checks,
        "outputs": outputs,
    }
    report_path = args.output_dir / "flat_back_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    bpy.context.scene["flat_back_report"] = str(report_path)
    bpy.context.scene["flat_back_status_json"] = json.dumps(report, ensure_ascii=False)
    bpy.ops.wm.save_as_mainfile(filepath=str(output_blend))
    print("K80PRO_FLAT_BACK_REPORT=" + json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
