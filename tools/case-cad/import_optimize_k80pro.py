"""Import cadmpeg CADIR tessellations, clean them conservatively, and save Blender outputs."""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--blend-name", default="K80pro_case_optimized.blend")
    parser.add_argument("--weld-distance-mm", default=1.0e-5, type=float)
    blender_args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(blender_args)


def material(name: str, base_color: tuple[float, float, float, float], roughness: float, metallic: float = 0.0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = base_color
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = base_color
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    return mat


def collection(name: str, *, hide_viewport: bool = False, hide_render: bool = False):
    result = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(result)
    result.hide_viewport = hide_viewport
    result.hide_render = hide_render
    return result


def unlink_from_all(obj: bpy.types.Object) -> None:
    for owner in list(obj.users_collection):
        owner.objects.unlink(obj)


def mesh_stats(mesh: bpy.types.Mesh) -> dict[str, float | int]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.normal_update()
    boundary_edges = {edge for edge in bm.edges if edge.is_boundary}
    pending = set(boundary_edges)
    boundary_components: list[list[bmesh.types.BMEdge]] = []
    while pending:
        first = pending.pop()
        component = [first]
        stack = [first]
        while stack:
            current = stack.pop()
            for vertex in current.verts:
                for linked in vertex.link_edges:
                    if linked in pending and linked.is_boundary:
                        pending.remove(linked)
                        component.append(linked)
                        stack.append(linked)
        boundary_components.append(component)
    boundary_lengths = [sum(edge.calc_length() for edge in component) for component in boundary_components]

    result = {
        "vertices": len(bm.verts),
        "edges": len(bm.edges),
        "triangles": sum(max(0, len(face.verts) - 2) for face in bm.faces),
        "faces": len(bm.faces),
        "boundary_edges": len(boundary_edges),
        "boundary_components": len(boundary_components),
        "boundary_total_length_mm": sum(boundary_lengths),
        "boundary_longest_component_length_mm": max(boundary_lengths, default=0.0),
        "non_manifold_edges": sum(1 for edge in bm.edges if not edge.is_manifold),
        "loose_edges": sum(1 for edge in bm.edges if edge.is_wire),
        "signed_volume_mm3": bm.calc_volume(signed=True),
    }
    bm.free()
    return result


def clean_mesh(mesh: bpy.types.Mesh, weld_distance_mm: float, sharp_angle_degrees: float) -> dict[str, float | int]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    before_vertices = len(bm.verts)

    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=weld_distance_mm)
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=weld_distance_mm * 0.1)

    bm.verts.index_update()
    duplicate_faces = []
    face_keys: set[tuple[int, ...]] = set()
    for face in bm.faces:
        key = tuple(sorted(vertex.index for vertex in face.verts))
        if key in face_keys:
            duplicate_faces.append(face)
        else:
            face_keys.add(key)
    if duplicate_faces:
        bmesh.ops.delete(bm, geom=duplicate_faces, context="FACES_ONLY")

    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bm.normal_update()

    sharp_angle = math.radians(sharp_angle_degrees)
    sharp_edges = 0
    for edge in bm.edges:
        face_angle = edge.calc_face_angle(None) if edge.is_manifold else None
        is_sharp = face_angle is None or face_angle > sharp_angle
        edge.smooth = not is_sharp
        sharp_edges += int(is_sharp)
    for face in bm.faces:
        face.smooth = True

    bm.to_mesh(mesh)
    bm.free()
    mesh.update(calc_edges=True)
    mesh.validate(verbose=True, clean_customdata=True)

    result = mesh_stats(mesh)
    result.update(
        {
            "welded_vertices": before_vertices - int(result["vertices"]),
            "removed_duplicate_faces": len(duplicate_faces),
            "sharp_edges": sharp_edges,
            "weld_distance_mm": weld_distance_mm,
            "sharp_angle_degrees": sharp_angle_degrees,
        }
    )
    return result


def point_camera(camera: bpy.types.Object, target: Vector) -> None:
    camera.rotation_euler = (target - camera.location).to_track_quat("-Z", "Y").to_euler()


def add_area_light(name: str, location: tuple[float, float, float], energy: float, size: float, color: tuple[float, float, float]):
    data = bpy.data.lights.new(name=name, type="AREA")
    data.energy = energy
    data.shape = "DISK"
    data.size = size
    data.color = color
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = location
    point_camera(obj, Vector((0.0, 0.0, 0.0)))
    return obj


def setup_render(bounds_size: Vector, ground_z: float) -> bpy.types.Object:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x = 960
    scene.render.resolution_y = 1200
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = False
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"

    scene.world.use_nodes = True
    background = scene.world.node_tree.nodes.get("Background")
    background.inputs["Color"].default_value = (0.055, 0.070, 0.105, 1.0)
    background.inputs["Strength"].default_value = 0.75

    camera_data = bpy.data.cameras.new("Preview_Camera")
    camera = bpy.data.objects.new("Preview_Camera", camera_data)
    bpy.context.scene.collection.objects.link(camera)
    camera_data.type = "ORTHO"
    camera_data.ortho_scale = max(bounds_size.z * 1.28, bounds_size.x * 1.65)
    camera_data.lens = 55
    scene.camera = camera

    add_area_light("Key_Light", (120.0, -150.0, 130.0), 85000.0, 105.0, (0.72, 0.84, 1.0))
    add_area_light("Fill_Light", (-120.0, -80.0, 35.0), 52000.0, 90.0, (1.0, 0.72, 0.55))
    add_area_light("Rim_Light", (-40.0, 100.0, 150.0), 92000.0, 80.0, (0.40, 0.60, 1.0))

    bpy.ops.mesh.primitive_plane_add(size=max(bounds_size.x, bounds_size.z) * 3.3, location=(0.0, 0.0, ground_z))
    floor = bpy.context.object
    floor.name = "Preview_Ground"
    floor.data.materials.append(material("Ground_Material", (0.070, 0.085, 0.120, 1.0), 0.42))
    return camera


def render_view(camera: bpy.types.Object, location: tuple[float, float, float], target: tuple[float, float, float], filepath: Path) -> None:
    camera.location = location
    point_camera(camera, Vector(target))
    bpy.context.scene.render.filepath = str(filepath)
    bpy.ops.render.render(write_still=True)


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    cadir = json.loads(args.input.read_text(encoding="utf-8"))
    tessellations = cadir["model"]["tessellations"]
    if not tessellations:
        raise RuntimeError("CADIR contains no tessellations")

    vertices: list[tuple[float, float, float]] = []
    triangles: list[tuple[int, int, int]] = []
    for tessellation in tessellations:
        offset = len(vertices)
        vertices.extend((v["x"], v["y"], v["z"]) for v in tessellation["vertices"])
        triangles.extend(tuple(offset + index for index in tri) for tri in tessellation["triangles"])

    mins = Vector(tuple(min(vertex[axis] for vertex in vertices) for axis in range(3)))
    maxs = Vector(tuple(max(vertex[axis] for vertex in vertices) for axis in range(3)))
    center = (mins + maxs) * 0.5
    centered_vertices = [tuple(Vector(vertex) - center) for vertex in vertices]
    dimensions = maxs - mins

    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for datablock in bpy.data.collections:
        if datablock.name != "Collection" and datablock.users == 0:
            bpy.data.collections.remove(datablock)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.length_unit = "MILLIMETERS"
    scene.unit_settings.scale_length = 0.001
    scene["source_sldprt"] = str(cadir.get("source", {}).get("path", "K80pro手机壳_20250131V2.SLDPRT"))
    scene["source_cadir"] = str(args.input)
    scene["model_dimensions_mm"] = list(dimensions)
    scene["original_origin_offset_mm"] = list(center)

    source_collection = collection("SOURCE_CAD", hide_viewport=True, hide_render=True)
    optimized_collection = collection("OPTIMIZED")

    source_mesh = bpy.data.meshes.new("K80pro_CAD_Source_Mesh")
    source_mesh.from_pydata(centered_vertices, [], triangles)
    source_mesh.update(calc_edges=True)
    source_mesh.validate(verbose=True, clean_customdata=True)
    source_obj = bpy.data.objects.new("K80pro_CAD_Source", source_mesh)
    source_collection.objects.link(source_obj)
    source_obj["note"] = "Unmodified CAD display tessellation retained as a hidden reference"
    source_obj["source_tessellation_count"] = len(tessellations)
    source_stats = mesh_stats(source_mesh)

    optimized_mesh = source_mesh.copy()
    optimized_mesh.name = "K80pro_Optimized_Mesh"
    optimized_obj = bpy.data.objects.new("K80pro_Optimized", optimized_mesh)
    optimized_collection.objects.link(optimized_obj)
    optimized_obj.data.materials.append(material("TPU_Blue", (0.035, 0.23, 0.78, 1.0), 0.24, 0.05))

    weld_distance_mm = args.weld_distance_mm
    sharp_angle_degrees = 38.0
    optimized_stats = clean_mesh(optimized_mesh, weld_distance_mm, sharp_angle_degrees)
    optimized_obj["optimization"] = "Exact-coordinate weld, degenerate/duplicate cleanup, outward normals, smooth-by-angle"
    optimized_obj["dimensions_mm"] = list(dimensions)
    optimized_obj["source_triangles"] = int(source_stats["triangles"])
    optimized_obj["optimized_triangles"] = int(optimized_stats["triangles"])
    optimized_obj["welded_vertices"] = int(optimized_stats["welded_vertices"])

    bpy.context.view_layer.objects.active = optimized_obj
    optimized_obj.select_set(True)

    glb_path = args.output_dir / "K80pro_case_optimized.glb"
    stl_path = args.output_dir / "K80pro_case_optimized_mm.stl"
    original_scale = optimized_obj.scale.copy()
    optimized_obj.scale = (0.001, 0.001, 0.001)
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
    optimized_obj.scale = original_scale
    bpy.ops.wm.stl_export(
        filepath=str(stl_path),
        export_selected_objects=True,
        apply_modifiers=True,
        use_scene_unit=False,
        global_scale=1.0,
        ascii_format=False,
    )

    camera = setup_render(dimensions, -dimensions.z * 0.5 - 0.8)
    optimized_obj.select_set(False)
    render_view(camera, (135.0, -230.0, 78.0), (0.0, 0.0, -4.0), args.output_dir / "K80pro_preview_3q.png")
    render_view(camera, (-120.0, 225.0, 62.0), (0.0, 0.0, -4.0), args.output_dir / "K80pro_preview_back.png")

    report = {
        "input": str(args.input),
        "units": "millimeter",
        "cadir_tessellations": len(tessellations),
        "original_bounds_mm": {"min": list(mins), "max": list(maxs)},
        "dimensions_mm": list(dimensions),
        "center_offset_applied_mm": list(center),
        "source": source_stats,
        "optimized": optimized_stats,
        "outputs": {
            "blend": str(args.output_dir / args.blend_name),
            "glb": str(glb_path),
            "stl_mm": str(stl_path),
        },
    }
    report_path = args.output_dir / "optimization_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")

    scene["optimization_report"] = str(report_path)
    scene["source_stats_json"] = json.dumps(source_stats)
    scene["optimized_stats_json"] = json.dumps(optimized_stats)
    bpy.ops.wm.save_as_mainfile(filepath=str(args.output_dir / args.blend_name))
    print("K80PRO_OPTIMIZATION_REPORT=" + json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
