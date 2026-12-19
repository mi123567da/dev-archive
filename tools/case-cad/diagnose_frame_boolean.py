"""Compare Boolean behavior on the simplified case without saving changes."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_flat_back as flat  # noqa: E402
import make_frame_test_large_opening as frame_script  # noqa: E402


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-blend", required=True, type=Path)
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return parser.parse_args(args)


def move_to_collection(obj: bpy.types.Object, collection: bpy.types.Collection) -> None:
    for current in list(obj.users_collection):
        current.objects.unlink(obj)
    collection.objects.link(obj)


def apply_test(source: bpy.types.Object, cutter: bpy.types.Object, operation: str, solver: str) -> dict[str, object]:
    target = source.copy()
    target.data = source.data.copy()
    bpy.context.scene.collection.objects.link(target)
    modifier = target.modifiers.new(name="Diagnostic_Boolean", type="BOOLEAN")
    modifier.operation = operation
    modifier.solver = solver
    modifier.object = cutter
    flat.select_only(target)
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    result = {
        "operation": operation,
        "solver": solver,
        "vertices": len(target.data.vertices),
        "polygons": len(target.data.polygons),
    }
    if target.data.vertices:
        result["mesh"] = flat.mesh_stats(target.data)
    bpy.data.objects.remove(target, do_unlink=True)
    return result


def main() -> None:
    args = parse_args()
    bpy.ops.wm.open_mainfile(filepath=str(args.input_blend))
    source = bpy.data.objects["K80pro_Simple_Solid_Back"]
    collection = bpy.data.collections.new("BOOLEAN_DIAGNOSTIC")
    bpy.context.scene.collection.children.link(collection)

    bpy.ops.mesh.primitive_cube_add(location=(0.0, 0.0, 1.0), scale=(30.0, 15.0, 66.0))
    cube = bpy.context.active_object
    move_to_collection(cube, collection)

    bpy.ops.mesh.primitive_cylinder_add(vertices=96, radius=25.0, depth=30.0, location=(0.0, 0.0, 1.0), rotation=(1.5707963267948966, 0.0, 0.0))
    cylinder = bpy.context.active_object
    move_to_collection(cylinder, collection)

    rounded = frame_script.create_rounded_box_cutter(collection)
    cutters = {"cube": cube, "cylinder": cylinder, "rounded": rounded}
    report = {"source": flat.mesh_stats(source.data), "tests": {}}
    for name, cutter in cutters.items():
        cutter.data.calc_loop_triangles()
        report["tests"][name] = {
            "cutter": flat.mesh_stats(cutter.data),
            "results": [
                apply_test(source, cutter, operation, solver)
                for operation in ("DIFFERENCE", "INTERSECT")
                for solver in ("EXACT", "MANIFOLD")
            ],
        }
    print("FRAME_BOOLEAN_DIAGNOSTIC=" + json.dumps(report))


if __name__ == "__main__":
    main()
