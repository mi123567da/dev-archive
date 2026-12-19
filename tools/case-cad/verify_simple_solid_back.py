"""Independently verify and render the simplified K80 Pro case outputs."""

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


OBJECT_NAME = "K80pro_Simple_Solid_Back"
PLANE_Y_MM = -3.65
CAMERA_CENTER_XZ_MM = flat.CAMERA_CENTER_XZ_MM


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--blend", required=True, type=Path)
    parser.add_argument("--print-stl", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def mesh_topology(mesh: bpy.types.Mesh) -> dict[str, object]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.normal_update()
    boundary = sum(1 for edge in bm.edges if len(edge.link_faces) == 1)
    non_manifold = sum(1 for edge in bm.edges if not edge.is_manifold)
    signed_volume = float(bm.calc_volume(signed=True))
    bm.free()
    return {
        "vertices": len(mesh.vertices),
        "triangles": len(mesh.loop_triangles),
        "boundary_edges": boundary,
        "non_manifold_edges": non_manifold,
        "signed_volume_mm3": signed_volume,
    }


def local_bounds(mesh: bpy.types.Mesh) -> tuple[list[float], list[float], list[float]]:
    mins = [min(vertex.co[index] for vertex in mesh.vertices) for index in range(3)]
    maxs = [max(vertex.co[index] for vertex in mesh.vertices) for index in range(3)]
    dimensions = [maxs[index] - mins[index] for index in range(3)]
    return mins, maxs, dimensions


def first_rear_hit(tree: BVHTree, x: float, z: float):
    return tree.ray_cast(Vector((x, PLANE_Y_MM - 10.0, z)), Vector((0.0, 1.0, 0.0)), 30.0)[0]


def verify_rear_surface(mesh: bpy.types.Mesh, camera_radius: float) -> dict[str, object]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    tree = BVHTree.FromBMesh(bm)
    cx, cz = CAMERA_CENTER_XZ_MM
    camera_center_open = first_rear_hit(tree, cx, cz) is None

    grid_failures = []
    grid_count = 0
    for z in range(-72, 73, 6):
        for x in range(-30, 31, 6):
            if math.hypot(x - cx, z - cz) <= camera_radius + 1.0:
                continue
            grid_count += 1
            hit = first_rear_hit(tree, float(x), float(z))
            if hit is None or not math.isclose(hit.y, PLANE_Y_MM, abs_tol=0.04):
                grid_failures.append({"x": x, "z": z, "hit_y": None if hit is None else hit.y})

    former_feature_failures = []
    for x in (-24.0, -16.0, 16.0, 24.0):
        for z in (-34.0, -26.0, -18.0, -10.0):
            hit = first_rear_hit(tree, x, z)
            if hit is None or not math.isclose(hit.y, PLANE_Y_MM, abs_tol=0.04):
                former_feature_failures.append({"x": x, "z": z, "hit_y": None if hit is None else hit.y})

    honeycomb_failures = []
    for x in (-24.0, -12.0, 0.0, 12.0, 24.0):
        for z in (0.0, 12.0, 24.0, 36.0, 48.0, 60.0):
            hit = first_rear_hit(tree, x, z)
            if hit is None or not math.isclose(hit.y, PLANE_Y_MM, abs_tol=0.04):
                honeycomb_failures.append({"x": x, "z": z, "hit_y": None if hit is None else hit.y})

    bm.free()
    rear_vertices_below_plane = sum(1 for vertex in mesh.vertices if vertex.co.y < PLANE_Y_MM - 0.04)
    return {
        "camera_center_open": camera_center_open,
        "flat_back_grid_samples": grid_count,
        "flat_back_grid_failures": grid_failures,
        "former_feature_failures": former_feature_failures,
        "honeycomb_region_failures": honeycomb_failures,
        "vertices_below_rear_plane": rear_vertices_below_plane,
    }


def render_inside(output_dir: Path) -> Path:
    scene = bpy.context.scene
    camera = flat.ensure_preview_stage()
    scene.camera = camera
    scene.render.resolution_x = 960
    scene.render.resolution_y = 1200
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    camera.data.ortho_scale = 205.0
    camera.location = (125.0, 235.0, 72.0)
    flat.point_at(camera, Vector((0.0, 0.0, -3.0)))
    path = output_dir / "K80pro_simple_solid_back_preview_inside.png"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    return path


def verify_print_stl(stl_path: Path) -> dict[str, object]:
    bpy.ops.object.select_all(action="DESELECT")
    existing_objects = set(bpy.data.objects)
    bpy.ops.wm.stl_import(filepath=str(stl_path))
    imported = [obj for obj in bpy.data.objects if obj not in existing_objects and obj.type == "MESH"]
    if len(imported) != 1:
        raise RuntimeError(f"Expected one imported STL object, found {len(imported)}")
    obj = imported[0]
    obj.data.calc_loop_triangles()
    topology = mesh_topology(obj.data)
    mins, maxs, dimensions = local_bounds(obj.data)
    result = {
        "path": str(stl_path),
        "bounds_min_mm": mins,
        "bounds_max_mm": maxs,
        "dimensions_mm": dimensions,
        **topology,
    }
    bpy.data.objects.remove(obj, do_unlink=True)
    return result


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(args.blend))
    obj = bpy.data.objects.get(OBJECT_NAME)
    if obj is None or obj.type != "MESH":
        raise RuntimeError(f"Missing mesh object {OBJECT_NAME}")
    obj.data.calc_loop_triangles()

    topology = mesh_topology(obj.data)
    mins, maxs, dimensions = local_bounds(obj.data)
    camera_radius = float(obj.get("camera_opening_radius_mm", 19.35))
    surface = verify_rear_surface(obj.data, camera_radius)
    inside_preview = render_inside(args.output_dir)
    print_stl = verify_print_stl(args.print_stl)

    failures = []
    if topology["boundary_edges"] != 0 or topology["non_manifold_edges"] != 0:
        failures.append("BLEND mesh is not watertight/manifold")
    if topology["signed_volume_mm3"] <= 0.0:
        failures.append("BLEND mesh has non-positive signed volume")
    if not surface["camera_center_open"]:
        failures.append("Camera opening is capped")
    if surface["flat_back_grid_failures"]:
        failures.append("Rear plane grid has missing or non-planar samples")
    if surface["former_feature_failures"]:
        failures.append("Former four-feature region is not flat")
    if surface["honeycomb_region_failures"]:
        failures.append("Former honeycomb region is not solid and flat")
    if surface["vertices_below_rear_plane"] != 0:
        failures.append("Geometry protrudes below the rear plane")
    if print_stl["boundary_edges"] != 0 or print_stl["non_manifold_edges"] != 0:
        failures.append("Print-oriented STL is not watertight/manifold")
    expected_print_dimensions = (77.5, 162.8, 9.8)
    if any(abs(actual - expected) > 0.05 for actual, expected in zip(print_stl["dimensions_mm"], expected_print_dimensions)):
        failures.append("Print-oriented STL dimensions are unexpected")
    if abs(print_stl["bounds_min_mm"][2]) > 0.03:
        failures.append("Print-oriented STL rear face is not at Z=0")

    report = {
        "status": "passed" if not failures else "failed",
        "blend": str(args.blend),
        "blend_mesh": {
            "bounds_min_mm": mins,
            "bounds_max_mm": maxs,
            "dimensions_mm": dimensions,
            **topology,
        },
        "rear_surface": surface,
        "print_oriented_stl": print_stl,
        "inside_preview": str(inside_preview),
        "failures": failures,
    }
    report_path = args.output_dir / "simple_solid_back_verification_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print("K80PRO_SIMPLE_SOLID_BACK_VERIFICATION=" + json.dumps(report, ensure_ascii=False))
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
