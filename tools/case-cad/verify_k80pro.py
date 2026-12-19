"""Fresh-process verification for the generated BLEND, GLB, and STL files."""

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
    parser.add_argument("--blend", required=True, type=Path)
    parser.add_argument("--glb", required=True, type=Path)
    parser.add_argument("--stl", required=True, type=Path)
    parser.add_argument("--report", required=True, type=Path)
    blender_args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(blender_args)


def tri_count(mesh: bpy.types.Mesh) -> int:
    return sum(max(0, len(poly.vertices) - 2) for poly in mesh.polygons)


def world_dimensions(objects: list[bpy.types.Object]) -> list[float]:
    points = [obj.matrix_world @ vertex.co for obj in objects if obj.type == "MESH" for vertex in obj.data.vertices]
    if not points:
        raise AssertionError("No mesh vertices were imported")
    mins = Vector(tuple(min(point[axis] for point in points) for axis in range(3)))
    maxs = Vector(tuple(max(point[axis] for point in points) for axis in range(3)))
    return list(maxs - mins)


def assert_dimensions(actual: list[float], expected: list[float], tolerance: float, label: str) -> None:
    for got, wanted in zip(sorted(actual), sorted(expected), strict=True):
        if not math.isclose(got, wanted, rel_tol=0.0, abs_tol=tolerance):
            raise AssertionError(f"{label} dimensions mismatch: {actual} vs {expected}")


def boundary_components(mesh: bpy.types.Mesh) -> list[dict[str, object]]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    pending = {edge for edge in bm.edges if edge.is_boundary}
    components = []
    while pending:
        first = pending.pop()
        component_edges = [first]
        stack = [first]
        while stack:
            current = stack.pop()
            for vertex in current.verts:
                for linked in vertex.link_edges:
                    if linked in pending and linked.is_boundary:
                        pending.remove(linked)
                        component_edges.append(linked)
                        stack.append(linked)
        component_vertices = {vertex for edge in component_edges for vertex in edge.verts}
        mins = [min(vertex.co[axis] for vertex in component_vertices) for axis in range(3)]
        maxs = [max(vertex.co[axis] for vertex in component_vertices) for axis in range(3)]
        degree = {
            vertex: sum(1 for edge in vertex.link_edges if edge in component_edges)
            for vertex in component_vertices
        }
        components.append(
            {
                "edges": len(component_edges),
                "length_mm": sum(edge.calc_length() for edge in component_edges),
                "closed_loop": all(value == 2 for value in degree.values()),
                "bounds_min_mm": mins,
                "bounds_max_mm": maxs,
            }
        )
    bm.free()
    return sorted(components, key=lambda item: float(item["length_mm"]), reverse=True)


def main() -> None:
    args = parse_args()
    for required in (args.blend, args.glb, args.stl):
        if not required.is_file() or required.stat().st_size == 0:
            raise AssertionError(f"Missing or empty output: {required}")

    bpy.ops.wm.open_mainfile(filepath=str(args.blend))
    source = bpy.data.objects.get("K80pro_CAD_Source")
    optimized = bpy.data.objects.get("K80pro_Optimized")
    if source is None or optimized is None:
        raise AssertionError("BLEND is missing source or optimized object")
    source_collection = bpy.data.collections.get("SOURCE_CAD")
    if source_collection is None or not source_collection.hide_render or not source_collection.hide_viewport:
        raise AssertionError("Source reference collection is not safely hidden")

    expected_mm = [77.5, 12.300000190734863, 162.8000030517578]
    blend_dimensions = list(optimized.dimensions)
    assert_dimensions(blend_dimensions, expected_mm, 0.001, "BLEND")
    source_triangles = tri_count(source.data)
    optimized_triangles = tri_count(optimized.data)
    if source_triangles != 20068 or optimized_triangles != 20068:
        raise AssertionError(f"Unexpected triangle count: {source_triangles}, {optimized_triangles}")
    if len(optimized.data.vertices) >= len(source.data.vertices):
        raise AssertionError("Optimized mesh did not reduce duplicate vertices")
    boundaries = boundary_components(optimized.data)

    blend_check = {
        "dimensions_mm": blend_dimensions,
        "source_vertices": len(source.data.vertices),
        "optimized_vertices": len(optimized.data.vertices),
        "source_triangles": source_triangles,
        "optimized_triangles": optimized_triangles,
        "boundary_edges": sum(int(component["edges"]) for component in boundaries),
        "boundary_components": len(boundaries),
        "boundary_component_details": boundaries,
        "scene_scale_length": bpy.context.scene.unit_settings.scale_length,
        "scene_length_unit": bpy.context.scene.unit_settings.length_unit,
    }

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(args.glb))
    glb_meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    glb_dimensions = world_dimensions(glb_meshes)
    assert_dimensions(glb_dimensions, [0.0775, 0.0123000002, 0.162800003], 2e-6, "GLB")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.stl_import(filepath=str(args.stl))
    stl_meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    stl_dimensions = world_dimensions(stl_meshes)
    assert_dimensions(stl_dimensions, expected_mm, 0.001, "STL")

    result = {
        "status": "passed",
        "blend": blend_check,
        "glb": {"mesh_objects": len(glb_meshes), "dimensions_m": glb_dimensions},
        "stl": {"mesh_objects": len(stl_meshes), "dimensions_numeric_mm": stl_dimensions},
    }
    args.report.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    print("K80PRO_VERIFICATION=" + json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
