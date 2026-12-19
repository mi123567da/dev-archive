#!/usr/bin/env python3
"""Verify the sliced Bambu 3MF before sending it to a printer."""

from __future__ import annotations

import argparse
import json
import math
import re
import sys
import zipfile
from collections import Counter
from pathlib import Path


MOVE_RE = re.compile(r"^G[0123]\b")
AXIS_RE = re.compile(r"(?:^|\s)([XYZE])(-?(?:\d+(?:\.\d*)?|\.\d+))")
LAYER_Z_RE = re.compile(r"^; Z_HEIGHT:\s*([0-9.]+)")


def scalar(value):
    if isinstance(value, list):
        return value[0] if value else None
    return value


def number(value):
    value = scalar(value)
    if isinstance(value, str):
        value = value.strip().rstrip("%")
        if value.startswith("{") and value.endswith("}"):
            value = value[1:-1]
    return float(value)


def inspect_gcode(gcode: str) -> dict:
    current_x = None
    current_y = None
    pending_outer = False
    outer_starts: list[tuple[float, float]] = []
    extruded_xy: list[tuple[float, float]] = []
    layer_heights: list[float] = []
    layer_changes = 0
    current_feature = None

    for raw in gcode.splitlines():
        line = raw.strip()
        layer_match = LAYER_Z_RE.match(line)
        if layer_match:
            layer_heights.append(float(layer_match.group(1)))
        if line == "; CHANGE_LAYER":
            layer_changes += 1
        if line.startswith("; FEATURE:"):
            current_feature = line.split(":", 1)[1].strip()
            pending_outer = current_feature == "Outer wall"
            continue
        if not MOVE_RE.match(line):
            continue

        axes = {key: float(value) for key, value in AXIS_RE.findall(line)}
        prior_x, prior_y = current_x, current_y
        if "X" in axes:
            current_x = axes["X"]
        if "Y" in axes:
            current_y = axes["Y"]

        is_extrusion = "E" in axes and axes["E"] > 0
        if pending_outer and is_extrusion:
            start_x = prior_x if prior_x is not None else current_x
            start_y = prior_y if prior_y is not None else current_y
            if start_x is not None and start_y is not None:
                outer_starts.append((start_x, start_y))
            pending_outer = False

        # E-only unretraction commands can occur at the nozzle-wipe/timelapse
        # position while the preceding model feature is still selected.  Only
        # XY extrusion moves describe the printed footprint.
        if (
            current_feature
            and current_feature != "Custom"
            and is_extrusion
            and ("X" in axes or "Y" in axes)
            and current_x is not None
            and current_y is not None
        ):
            extruded_xy.append((current_x, current_y))

    if not outer_starts:
        raise ValueError("No outer-wall starts were found in the G-code")
    if not extruded_xy:
        raise ValueError("No model extrusion coordinates were found in the G-code")

    min_x = min(x for x, _ in extruded_xy)
    max_x = max(x for x, _ in extruded_xy)
    min_y = min(y for _, y in extruded_xy)
    max_y = max(y for _, y in extruded_xy)
    seam_min_x = min(x for x, _ in outer_starts)
    seam_max_x = max(x for x, _ in outer_starts)
    seam_min_y = min(y for _, y in outer_starts)
    seam_max_y = max(y for _, y in outer_starts)
    center_x = (seam_min_x + seam_max_x) / 2
    center_y = (seam_min_y + seam_max_y) / 2
    rounded = Counter((round(x * 2) / 2, round(y * 2) / 2) for x, y in outer_starts)
    half_counts = Counter("left" if x < center_x else "right" for x, _ in outer_starts)
    quadrant_counts = Counter(
        ("left" if x < center_x else "right")
        + "_"
        + ("bottom" if y < center_y else "top")
        for x, y in outer_starts
    )
    dominant_half = max(half_counts.values()) / len(outer_starts)
    dominant_quadrant = max(quadrant_counts.values()) / len(outer_starts)

    return {
        "gcode_bytes": len(gcode.encode("utf-8")),
        "layer_change_count": layer_changes,
        "layer_z_samples": len(layer_heights),
        "max_layer_z_mm": max(layer_heights) if layer_heights else None,
        "model_extrusion_bounds_mm": {
            "min_x": min_x,
            "max_x": max_x,
            "min_y": min_y,
            "max_y": max_y,
        },
        "outer_wall_start_count": len(outer_starts),
        "outer_wall_unique_0_5mm_bins": len(rounded),
        "outer_wall_half_counts": dict(sorted(half_counts.items())),
        "outer_wall_quadrant_counts": dict(sorted(quadrant_counts.items())),
        "dominant_half_fraction": dominant_half,
        "dominant_quadrant_fraction": dominant_quadrant,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("input_3mf", type=Path)
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()

    checks: list[dict] = []

    def check(name: str, passed: bool, actual, expected) -> None:
        checks.append({"name": name, "passed": bool(passed), "actual": actual, "expected": expected})

    with zipfile.ZipFile(args.input_3mf) as archive:
        settings = json.loads(archive.read("Metadata/project_settings.config"))
        gcode = archive.read("Metadata/plate_1.gcode").decode("utf-8", errors="replace")

    metrics = inspect_gcode(gcode)
    check("printer model", scalar(settings.get("printer_model")) == "Bambu Lab A1", scalar(settings.get("printer_model")), "Bambu Lab A1")
    check("nozzle diameter", math.isclose(number(settings.get("nozzle_diameter")), 0.4), number(settings.get("nozzle_diameter")), 0.4)
    check("filament type", scalar(settings.get("filament_type")) == "PETG", scalar(settings.get("filament_type")), "PETG")
    check("nozzle temperature", number(settings.get("nozzle_temperature")) == 255, number(settings.get("nozzle_temperature")), 255)
    check("textured plate temperature", number(settings.get("textured_plate_temp")) == 70, number(settings.get("textured_plate_temp")), 70)
    check("bed type", scalar(settings.get("curr_bed_type")) == "Textured PEI Plate", scalar(settings.get("curr_bed_type")), "Textured PEI Plate")
    check("layer height", math.isclose(number(settings.get("layer_height")), 0.2), number(settings.get("layer_height")), 0.2)
    check("wall loops", number(settings.get("wall_loops")) == 6, number(settings.get("wall_loops")), 6)
    check("infill density", number(settings.get("sparse_infill_density")) == 30, number(settings.get("sparse_infill_density")), "30%")
    check("infill pattern", scalar(settings.get("sparse_infill_pattern")) == "grid", scalar(settings.get("sparse_infill_pattern")), "grid")
    check("random seam", scalar(settings.get("seam_position")) == "random", scalar(settings.get("seam_position")), "random")
    check("outer-wall speed", number(settings.get("outer_wall_speed")) == 90, number(settings.get("outer_wall_speed")), 90)
    check("inner-wall speed", number(settings.get("inner_wall_speed")) == 150, number(settings.get("inner_wall_speed")), 150)
    check("outer-wall acceleration", number(settings.get("outer_wall_acceleration")) == 2500, number(settings.get("outer_wall_acceleration")), 2500)
    check("reduce crossing walls", str(scalar(settings.get("reduce_crossing_wall"))) == "1", scalar(settings.get("reduce_crossing_wall")), 1)
    check("brim type", scalar(settings.get("brim_type")) == "outer_and_inner", scalar(settings.get("brim_type")), "outer_and_inner")
    check("brim width", number(settings.get("brim_width")) == 5, number(settings.get("brim_width")), 5)
    check("support disabled", str(scalar(settings.get("enable_support"))) == "0", scalar(settings.get("enable_support")), 0)
    check("layer count", metrics["layer_change_count"] == 53, metrics["layer_change_count"], 53)
    check("maximum Z", metrics["max_layer_z_mm"] is not None and 10.4 <= metrics["max_layer_z_mm"] <= 10.7, metrics["max_layer_z_mm"], "10.4..10.7 mm")
    bounds = metrics["model_extrusion_bounds_mm"]
    in_bed = all(0 <= bounds[key] <= 256 for key in ("min_x", "max_x", "min_y", "max_y"))
    check("model extrusion remains on A1 bed", in_bed, bounds, "all XY within 0..256 mm")
    check("seams distributed across at least 12 positions", metrics["outer_wall_unique_0_5mm_bins"] >= 12, metrics["outer_wall_unique_0_5mm_bins"], ">=12")
    check("no side receives over 75% of seams", metrics["dominant_half_fraction"] <= 0.75, metrics["dominant_half_fraction"], "<=0.75")
    check("no quadrant receives over 55% of seams", metrics["dominant_quadrant_fraction"] <= 0.55, metrics["dominant_quadrant_fraction"], "<=0.55")

    report = {
        "input": str(args.input_3mf.resolve()),
        "passed": all(item["passed"] for item in checks),
        "checks": checks,
        "metrics": metrics,
    }
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
