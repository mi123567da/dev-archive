"""Fresh-process verification for the flat-back Blender and exchange files."""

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


EXPECTED_MM = [77.5, 9.800000190734863, 162.8000030517578]
CAMERA_CENTER_XZ_MM = (12.75, -54.4)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--blend", required=True, type=Path)
    parser.add_argument("--glb", required=True, type=Path)
    parser.add_argument("--stl", required=True, type=Path)
    parser.add_argument("--print-stl", required=True, type=Path)
    parser.add_argument("--report", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def world_bounds(objects: list[bpy.types.Object]) -> tuple[list[float], list[float]]:
    points = [obj.matrix_world @ vertex.co for obj in objects if obj.type == "MESH" for vertex in obj.data.vertices]
    if not points:
        raise AssertionError("No mesh vertices found")
    mins = [min(point[axis] for point in points) for axis in range(3)]
    maxs = [max(point[axis] for point in points) for axis in range(3)]
    return mins, maxs


def dimensions(bounds: tuple[list[float], list[float]]) -> list[float]:
    mins, maxs = bounds
    return [maximum - minimum for minimum, maximum in zip(mins, maxs, strict=True)]


def assert_dimensions(actual: list[float], expected: list[float], tolerance: float, label: str) -> None:
    for got, wanted in zip(sorted(actual), sorted(expected), strict=True):
        if not math.isclose(got, wanted, rel_tol=0.0, abs_tol=tolerance):
            raise AssertionError(f"{label} dimensions mismatch: {actual} vs {expected}")


def topology_and_camera_check(mesh: bpy.types.Mesh, back_plane_y: float) -> dict[str, object]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.normal_update()
    plane_tolerance = 1.0e-5
    min_y = min(vertex.co.y for vertex in bm.verts)
    vertices_below_plane = sum(1 for vertex in bm.verts if vertex.co.y < back_plane_y - plane_tolerance)
    plane_vertices = sum(1 for vertex in bm.verts if abs(vertex.co.y - back_plane_y) <= plane_tolerance)
    plane_faces = sum(1 for face in bm.faces if all(abs(vertex.co.y - back_plane_y) <= plane_tolerance for vertex in face.verts))

    tree = BVHTree.FromBMesh(bm)
    camera_x, camera_z = CAMERA_CENTER_XZ_MM
    direction = Vector((0.0, 1.0, 0.0))
    center_hit = tree.ray_cast(Vector((camera_x, back_plane_y - 5.0, camera_z)), direction, 20.0)
    surround_hits = []
    for angle_degrees in range(0, 360, 45):
        angle = math.radians(angle_degrees)
        origin = Vector((camera_x + math.cos(angle) * 25.0, back_plane_y - 5.0, camera_z + math.sin(angle) * 25.0))
        hit = tree.ray_cast(origin, direction, 20.0)
        surround_hits.append(hit[0].y if hit[0] is not None else None)

    result = {
        "vertices": len(bm.verts),
        "triangles": sum(max(0, len(face.verts) - 2) for face in bm.faces),
        "boundary_edges": sum(1 for edge in bm.edges if edge.is_boundary),
        "non_manifold_edges": sum(1 for edge in bm.edges if not edge.is_manifold),
        "min_y_mm": min_y,
        "vertices_below_back_plane": vertices_below_plane,
        "vertices_on_back_plane": plane_vertices,
        "faces_on_back_plane": plane_faces,
        "camera_center_open": center_hit[0] is None,
        "surround_hit_y_mm": surround_hits,
        "surround_hit_count": sum(1 for value in surround_hits if value is not None),
    }
    bm.free()
    return result


def main() -> None:
    args = parse_args()
    for path in (args.blend, args.glb, args.stl, args.print_stl):
        if not path.is_file() or path.stat().st_size == 0:
            raise AssertionError(f"Missing or empty output: {path}")

    bpy.ops.wm.open_mainfile(filepath=str(args.blend))
    flat = bpy.data.objects.get("K80pro_Flat_Back")
    original = bpy.data.objects.get("K80pro_Optimized")
    if flat is None or original is None:
        raise AssertionError("BLEND is missing flat-back or preserved original object")
    original_collection = bpy.data.collections.get("OPTIMIZED")
    if original_collection is None or not original_collection.hide_render or not original_collection.hide_viewport:
        raise AssertionError("Preserved original is not hidden in the flat-back deliverable")

    back_plane_y = float(flat["back_plane_y_mm"])
    blend_dimensions = list(flat.dimensions)
    assert_dimensions(blend_dimensions, EXPECTED_MM, 0.001, "BLEND")
    topology = topology_and_camera_check(flat.data, back_plane_y)
    if topology["vertices_below_back_plane"] != 0:
        raise AssertionError("Rear protrusions remain below the back plane")
    if not topology["camera_center_open"]:
        raise AssertionError("Camera center opening is blocked")
    if int(topology["surround_hit_count"]) < 4:
        raise AssertionError("Camera opening lacks surrounding rear material")
    if int(topology["faces_on_back_plane"]) < 100:
        raise AssertionError("Insufficient planar rear surface remains")

    blend_result = {
        "dimensions_mm": blend_dimensions,
        "back_plane_y_mm": back_plane_y,
        "removed_protrusion_depth_mm": -3.65 - (-6.150000095367432),
        "topology": topology,
    }

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(args.glb))
    glb_meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    glb_bounds = world_bounds(glb_meshes)
    glb_dimensions = dimensions(glb_bounds)
    assert_dimensions(glb_dimensions, [value * 0.001 for value in EXPECTED_MM], 2.0e-6, "GLB")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.stl_import(filepath=str(args.stl))
    stl_meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    stl_bounds = world_bounds(stl_meshes)
    stl_dimensions = dimensions(stl_bounds)
    assert_dimensions(stl_dimensions, EXPECTED_MM, 0.001, "STL")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.stl_import(filepath=str(args.print_stl))
    print_meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    print_bounds = world_bounds(print_meshes)
    print_dimensions = dimensions(print_bounds)
    assert_dimensions(print_dimensions, EXPECTED_MM, 0.001, "Print-oriented STL")
    if not math.isclose(print_bounds[0][2], 0.0, rel_tol=0.0, abs_tol=0.001):
        raise AssertionError(f"Print-oriented STL rear plane is not Z=0: {print_bounds[0]}")
    if not math.isclose(print_dimensions[2], EXPECTED_MM[1], rel_tol=0.0, abs_tol=0.001):
        raise AssertionError(f"Print-oriented STL thickness is not on Z: {print_dimensions}")

    result = {
        "status": "passed",
        "blend": blend_result,
        "glb": {"dimensions_m": glb_dimensions},
        "stl": {"dimensions_numeric_mm": stl_dimensions},
        "print_oriented_stl": {
            "bounds_min_mm": print_bounds[0],
            "bounds_max_mm": print_bounds[1],
            "dimensions_mm": print_dimensions,
            "rear_plane_z_mm": print_bounds[0][2],
        },
    }
    args.report.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    print("K80PRO_FLAT_BACK_VERIFICATION=" + json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
