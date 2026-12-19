"""Create a confirmation-only 2D CAD proposal for the K80 Pro back cutouts.

This script intentionally does not modify a BLEND file or produce a printable STL.
"""

from __future__ import annotations

import hashlib
import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, box
from shapely.ops import unary_union


CASE_WIDTH = 77.5
CASE_HEIGHT = 162.8
CASE_CORNER_RADIUS = 7.5
PERIMETER_RIM = 5.0
WINDOW_RADIUS = 22.0
X_BRACE_WIDTH = 6.5
CAMERA_CENTER = (12.75, -54.4)
CAMERA_HOLE_RADIUS = 22.0
CAMERA_SAFE_RADIUS = 26.0


def rounded_rectangle(width: float, height: float, radius: float, resolution: int = 32):
    core = box(
        -width / 2.0 + radius,
        -height / 2.0 + radius,
        width / 2.0 - radius,
        height / 2.0 - radius,
    )
    return core.buffer(radius, quad_segs=resolution)


def polygons(geometry):
    if isinstance(geometry, Polygon):
        return [geometry]
    if isinstance(geometry, MultiPolygon):
        return list(geometry.geoms)
    return [item for item in geometry.geoms if isinstance(item, Polygon)]


def dxf_polyline(lines: list[str], layer: str, coordinates) -> None:
    pts = list(coordinates)
    if len(pts) > 1 and pts[0] == pts[-1]:
        pts = pts[:-1]
    lines.extend(["0", "LWPOLYLINE", "8", layer, "90", str(len(pts)), "70", "1"])
    for x, y in pts:
        lines.extend(["10", f"{x:.5f}", "20", f"{y:.5f}"])


def dxf_line(lines: list[str], layer: str, start, end) -> None:
    lines.extend(
        ["0", "LINE", "8", layer, "10", f"{start[0]:.5f}", "20", f"{start[1]:.5f}",
         "11", f"{end[0]:.5f}", "21", f"{end[1]:.5f}"]
    )


def write_dxf(path: Path, case, window, cutouts, camera_hole) -> None:
    layers = [
        ("CASE_OUTLINE", 7),
        ("CUTOUT_BOUNDARY", 1),
        ("CAMERA_HOLE_D44", 3),
        ("CAMERA_SAFE_D52_NO_CUT", 4),
        ("X_BRACE_6P5", 5),
        ("CONSTRUCTION_R22", 6),
    ]
    lines = ["0", "SECTION", "2", "HEADER", "9", "$INSUNITS", "70", "4", "0", "ENDSEC",
             "0", "SECTION", "2", "TABLES", "0", "TABLE", "2", "LAYER", "70", str(len(layers))]
    for name, color in layers:
        lines.extend(["0", "LAYER", "2", name, "70", "0", "62", str(color), "6", "CONTINUOUS"])
    lines.extend(["0", "ENDTAB", "0", "ENDSEC", "0", "SECTION", "2", "ENTITIES"])
    dxf_polyline(lines, "CASE_OUTLINE", case.exterior.coords)
    dxf_polyline(lines, "CONSTRUCTION_R22", window.exterior.coords)
    for polygon in polygons(cutouts):
        dxf_polyline(lines, "CUTOUT_BOUNDARY", polygon.exterior.coords)
        for ring in polygon.interiors:
            dxf_polyline(lines, "CUTOUT_BOUNDARY", ring.coords)
    lines.extend(
        ["0", "CIRCLE", "8", "CAMERA_HOLE_D44", "10", f"{CAMERA_CENTER[0]:.5f}",
         "20", f"{CAMERA_CENTER[1]:.5f}", "40", f"{CAMERA_HOLE_RADIUS:.5f}",
         "0", "CIRCLE", "8", "CAMERA_SAFE_D52_NO_CUT", "10", f"{CAMERA_CENTER[0]:.5f}",
         "20", f"{CAMERA_CENTER[1]:.5f}", "40", f"{CAMERA_SAFE_RADIUS:.5f}"]
    )
    dxf_line(lines, "X_BRACE_6P5", (-29.0, 69.0), (29.0, -69.0))
    dxf_line(lines, "X_BRACE_6P5", (29.0, 69.0), (-29.0, -69.0))
    lines.extend(["0", "ENDSEC", "0", "EOF"])
    path.write_text("\n".join(lines) + "\n", encoding="ascii")


def svg_path(geometry) -> str:
    parts = []
    for polygon in polygons(geometry):
        for ring in [polygon.exterior, *polygon.interiors]:
            coords = list(ring.coords)
            parts.append("M " + " L ".join(f"{x:.4f},{y:.4f}" for x, y in coords) + " Z")
    return " ".join(parts)


def write_svg(path: Path, case, material, window) -> None:
    case_path = svg_path(case)
    material_path = svg_path(material)
    cx, cy = CAMERA_CENTER
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1100" height="1100" viewBox="-52 -92 132 184">
<rect x="-52" y="-92" width="132" height="184" fill="#222830"/>
<g transform="scale(1,-1)">
  <path d="{case_path}" fill="#38414b" stroke="#b9c0c8" stroke-width="0.45" fill-rule="evenodd"/>
  <path d="{material_path}" fill="#a45b49" stroke="#e7a28d" stroke-width="0.42" fill-rule="evenodd"/>
  <path d="{svg_path(window)}" fill="none" stroke="#ff4d4d" stroke-width="0.45" stroke-dasharray="1.4 1.1"/>
  <circle cx="{cx}" cy="{cy}" r="{CAMERA_SAFE_RADIUS}" fill="none" stroke="#42c7ff" stroke-width="0.55" stroke-dasharray="1.6 1.0"/>
  <circle cx="{cx}" cy="{cy}" r="{CAMERA_HOLE_RADIUS}" fill="#222830" stroke="#42c7ff" stroke-width="0.55"/>
</g>
<g font-family="Arial, sans-serif" fill="#edf1f5">
  <text x="43" y="-70" font-size="3.2">K80 Pro back cutout CAD V1</text>
  <text x="43" y="-63" font-size="2.7" fill="#e7a28d">KEEP: case material / X brace</text>
  <text x="43" y="-58" font-size="2.7" fill="#b9c0c8">CUT: dark open regions</text>
  <text x="43" y="-53" font-size="2.7" fill="#42c7ff">CAMERA: D44 hole, D52 no-cut</text>
  <text x="43" y="-45" font-size="2.7">Outer: 77.5 x 162.8 mm</text>
  <text x="43" y="-40" font-size="2.7">Perimeter rim: 5.0 mm</text>
  <text x="43" y="-35" font-size="2.7">Window corner: R22.0</text>
  <text x="43" y="-30" font-size="2.7">X brace: 6.5 mm</text>
  <text x="43" y="-22" font-size="2.4" fill="#ff7777">Confirmation drawing only</text>
  <text x="43" y="-18" font-size="2.4" fill="#ff7777">No 3D model or STL changed</text>
</g>
<g stroke="#f0f3f5" stroke-width="0.28" fill="none">
  <line x1="-38.75" y1="86" x2="38.75" y2="86"/><line x1="-38.75" y1="84.5" x2="-38.75" y2="87.5"/><line x1="38.75" y1="84.5" x2="38.75" y2="87.5"/>
  <line x1="-44" y1="-81.4" x2="-44" y2="81.4"/><line x1="-45.5" y1="-81.4" x2="-42.5" y2="-81.4"/><line x1="-45.5" y1="81.4" x2="-42.5" y2="81.4"/>
</g>
<text x="-5" y="90" font-family="Arial" font-size="2.7" fill="#edf1f5">77.5 mm</text>
<text x="-48" y="4" transform="rotate(-90 -48 4)" font-family="Arial" font-size="2.7" fill="#edf1f5">162.8 mm</text>
</svg>'''
    path.write_text(svg, encoding="utf-8")


def draw_polygon(draw: ImageDraw.ImageDraw, polygon: Polygon, transform, fill, outline=None, width=1):
    exterior = [transform(x, y) for x, y in polygon.exterior.coords]
    draw.polygon(exterior, fill=fill)
    if outline:
        draw.line(exterior, fill=outline, width=width, joint="curve")
    for ring in polygon.interiors:
        pts = [transform(x, y) for x, y in ring.coords]
        draw.polygon(pts, fill=(32, 38, 46))
        if outline:
            draw.line(pts, fill=outline, width=width, joint="curve")


def write_png(path: Path, case, material, window) -> None:
    image = Image.new("RGB", (1200, 1100), (32, 38, 46))
    draw = ImageDraw.Draw(image)
    scale = 5.65
    origin = (320.0, 550.0)
    transform = lambda x, y: (round(origin[0] + x * scale), round(origin[1] - y * scale))
    for polygon in polygons(case):
        draw_polygon(draw, polygon, transform, (56, 65, 75), (185, 193, 201), 2)
    for polygon in polygons(material):
        draw_polygon(draw, polygon, transform, (164, 91, 73), (231, 162, 141), 2)

    window_pts = [transform(x, y) for x, y in window.exterior.coords]
    draw.line(window_pts, fill=(255, 76, 76), width=3, joint="curve")
    cx, cy = transform(*CAMERA_CENTER)
    safe_r = round(CAMERA_SAFE_RADIUS * scale)
    hole_r = round(CAMERA_HOLE_RADIUS * scale)
    for start in range(0, 360, 18):
        draw.arc((cx-safe_r, cy-safe_r, cx+safe_r, cy+safe_r), start=start, end=start+10, fill=(66, 199, 255), width=4)
    draw.ellipse((cx-hole_r, cy-hole_r, cx+hole_r, cy+hole_r), outline=(66, 199, 255), width=4)
    draw.line((cx-10, cy, cx+10, cy), fill=(66, 199, 255), width=2)
    draw.line((cx, cy-10, cx, cy+10), fill=(66, 199, 255), width=2)

    font = ImageFont.load_default(size=22)
    small = ImageFont.load_default(size=18)
    x0 = 600
    draw.text((x0, 100), "K80 Pro BACK CUTOUT CAD V1", font=font, fill=(240, 243, 246))
    draw.text((x0, 155), "CORAL = KEEP MATERIAL / X BRACE", font=small, fill=(231, 162, 141))
    draw.text((x0, 195), "DARK = THROUGH-CUT OPENINGS", font=small, fill=(185, 193, 201))
    draw.text((x0, 235), "CYAN = CAMERA D44 + D52 NO-CUT", font=small, fill=(66, 199, 255))
    specs = [
        "Outer size: 77.5 x 162.8 mm",
        "Perimeter rim: 5.0 mm",
        "Main rounded window: R22.0",
        "Central X brace: 6.5 mm",
        "Camera hole: D44.0 mm",
        "Camera protected zone: D52.0 mm",
        "", "CONFIRMATION DRAWING ONLY", "No BLEND / STL was modified",
    ]
    for index, line in enumerate(specs):
        color = (255, 105, 105) if index >= 7 else (240, 243, 246)
        draw.text((x0, 315 + index * 40), line, font=small, fill=color)
    image.save(path)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> None:
    output_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("output/k80pro_back_cutout_cad_v1")
    output_dir.mkdir(parents=True, exist_ok=True)
    case = rounded_rectangle(CASE_WIDTH, CASE_HEIGHT, CASE_CORNER_RADIUS)
    window = rounded_rectangle(CASE_WIDTH - 2 * PERIMETER_RIM, CASE_HEIGHT - 2 * PERIMETER_RIM, WINDOW_RADIUS)
    brace_a = LineString([(-29.0, 69.0), (29.0, -69.0)]).buffer(X_BRACE_WIDTH / 2.0, cap_style="round", join_style="round")
    brace_b = LineString([(29.0, 69.0), (-29.0, -69.0)]).buffer(X_BRACE_WIDTH / 2.0, cap_style="round", join_style="round")
    braces = unary_union([brace_a, brace_b])
    camera_safe = Point(*CAMERA_CENTER).buffer(CAMERA_SAFE_RADIUS, quad_segs=96)
    camera_hole = Point(*CAMERA_CENTER).buffer(CAMERA_HOLE_RADIUS, quad_segs=128)
    structural_keep = unary_union([braces, camera_safe])
    cutouts = window.difference(structural_keep)
    openings = unary_union([cutouts, camera_hole])
    material = case.difference(openings)

    dxf_path = output_dir / "K80pro_back_cutout_concept_v1_mm.dxf"
    svg_path = output_dir / "K80pro_back_cutout_concept_v1.svg"
    png_path = output_dir / "K80pro_back_cutout_concept_v1_preview.png"
    write_dxf(dxf_path, case, window, cutouts, camera_hole)
    write_svg(svg_path, case, material, window)
    write_png(png_path, case, material, window)

    camera_forbidden_ring = camera_safe.difference(camera_hole)
    cut_camera_overlap = cutouts.intersection(camera_forbidden_ring).area
    component_count = len(polygons(material))
    report = {
        "status": "passed" if material.is_valid and cut_camera_overlap < 1e-6 and component_count == 1 else "failed",
        "purpose": "2D confirmation CAD only; no printable model generated",
        "dimensions_mm": {"case": [CASE_WIDTH, CASE_HEIGHT], "perimeter_rim": PERIMETER_RIM},
        "rounded_window_radius_mm": WINDOW_RADIUS,
        "x_brace_width_mm": X_BRACE_WIDTH,
        "camera": {"center_xz_mm": list(CAMERA_CENTER), "hole_diameter_mm": 44.0, "protected_diameter_mm": 52.0},
        "checks": {
            "material_valid": material.is_valid,
            "material_components": component_count,
            "cutout_overlap_with_camera_protected_ring_mm2": cut_camera_overlap,
            "material_area_mm2": material.area,
            "through_cut_area_mm2": openings.area,
        },
        "files": {},
    }
    for artifact in (dxf_path, svg_path, png_path):
        report["files"][artifact.name] = {"path": str(artifact.resolve()), "bytes": artifact.stat().st_size, "sha256": sha256(artifact)}
    report_path = output_dir / "cad_verification_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    if report["status"] != "passed":
        raise SystemExit(json.dumps(report, ensure_ascii=False))
    print(json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
