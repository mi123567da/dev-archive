"""Measure the two 09 run atlases against the anchors hard-coded in stride_study.gd.

Read-only on the game copy. Writes JSON and overlay sheets under 运行记录/1218/P02/量测.
"""
import json
import math
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

ROOT = Path(r".")
GAME = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "副本"
OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "运行记录" / "1218" / "P02" / "量测"
OUT.mkdir(parents=True, exist_ok=True)

WORLD = 72.0 / 410.0
CELL = 443
SOLID = 128


def parse_study(path: Path) -> dict:
    src = path.read_text(encoding="utf8")
    anchors = {}
    for name, key in (("LEFT", "left"), ("RIGHT", "right")):
        found = re.search(r"const %s\s*:=\s*(\[\[.*?\]\])" % name, src)
        anchors[key] = json.loads(found.group(1)) if found else None
    factor = re.search(r"410\.0\s*/\s*\((\d+(?:\.\d+)?)\s*if way>0 else (\d+(?:\.\d+)?)\)", src)
    heights = {"right": float(factor.group(1)), "left": float(factor.group(2))} if factor else None
    return {"anchors": anchors, "heights": heights}


def cell_origin(k: int) -> tuple:
    return int(math.floor((k % 4) * 443.5)), (443 if k >= 4 else 0)


def skin_mask(rgb: np.ndarray, alpha: np.ndarray) -> np.ndarray:
    r, g, b = (rgb[..., i].astype(int) for i in range(3))
    return (alpha >= 200) & (r > 165) & (g > 105) & (b > 60) & (r > g + 12) & (g > b + 4) & (r - b > 40) & (r - b < 140)


def figure_metrics(rgba: np.ndarray, x0: int, y0: int) -> dict:
    alpha = rgba[..., 3].astype(int)
    solid = alpha >= SOLID
    rows = np.where(solid.sum(1) >= 3)[0]
    cols = np.where(solid.any(0))[0]
    top, sole = int(rows.min()), int(rows.max())
    left, right = int(cols.min()), int(cols.max())
    height = sole - top + 1
    band = solid[max(0, sole - 3):sole + 1]
    band_x = np.where(band.any(0))[0]
    torso_rows = solid[top + int(0.35 * height):top + int(0.55 * height)]
    ty, tx = np.nonzero(torso_rows)
    lower0 = sole - int(0.30 * height)
    labels, count = ndimage.label(solid[lower0:sole + 1])
    feet = []
    for idx in range(1, count + 1):
        yy, xx = np.nonzero(labels == idx)
        if yy.size < 400:
            continue
        low = int(yy.max()) + lower0
        low_x = xx[yy >= yy.max() - 3]
        feet.append({"x0": int(xx.min()) + x0, "x1": int(xx.max()) + x0, "low_y": low + y0,
                     "low_cx": round(float(low_x.mean()) + x0, 1), "area": int(yy.size)})
    feet.sort(key=lambda f: f["low_cx"])
    face_zone = skin_mask(rgba[..., :3], alpha)
    face_zone[top + int(0.36 * height):] = False
    flabels, fcount = ndimage.label(face_zone)
    face = None
    if fcount:
        sizes = ndimage.sum(face_zone, flabels, range(1, fcount + 1))
        best = int(np.argmax(sizes)) + 1
        fy, fx = np.nonzero(flabels == best)
        face = {"cx": round(float(fx.mean()) + x0, 1), "cy": round(float(fy.mean()) + y0, 1),
                "h": int(fy.max() - fy.min() + 1), "w": int(fx.max() - fx.min() + 1), "area": int(fy.size)}
    edge = alpha >= 16
    touches = {"left": bool(edge[:, 0].any()), "right": bool(edge[:, -1].any()),
               "top": bool(edge[0, :].any()), "bottom": bool(edge[-1, :].any())}
    interior = solid.copy()
    for _ in range(6):
        interior = interior & np.roll(interior, 1, 0) & np.roll(interior, -1, 0) & np.roll(interior, 1, 1) & np.roll(interior, -1, 1)
    rim = (alpha > 8) & (alpha < 200)
    lum = rgba[..., :3].astype(int).mean(2)
    return {
        "bbox": [left + x0, top + y0, right + x0, sole + y0],
        "height_px": height,
        "sole_y": sole + y0,
        "contact_x": [int(band_x.min()) + x0, int(band_x.max()) + x0],
        "contact_cx": round(float(band_x.mean()) + x0, 1),
        "torso_cx": round(float(np.median(tx)) + x0, 1) if tx.size else None,
        "feet": feet,
        "face": face,
        "touches_cell_edge": touches,
        "interior_alpha_lt128": int((interior & (alpha < 128)).sum()),
        "interior_px": int(interior.sum()),
        "bright_rim_px": int((rim & (lum > 215)).sum()),
        "rim_px": int(rim.sum()),
    }


def original_metrics(game: Path) -> dict:
    portrait = json.loads((game / "assets/hero_actions_v2/portrait_manifest.json").read_text(encoding="utf8"))
    out = {}
    for clip in ("idle", "walk", "run"):
        rows = []
        for frame in portrait[clip]:
            rgba = np.array(Image.open(game / "assets/hero_actions_v2" / frame["file"]).convert("RGBA"))
            m = figure_metrics(rgba, 0, 0)
            m["bottom"] = frame["bottom"]
            m["hands"] = frame["hands"]
            rows.append(m)
        out[clip] = rows
    return out


def main() -> None:
    study = parse_study(GAME / "character/visual_v2/stride_study.gd")
    result = {"study": study, "world_per_px": {}, "cells": {}, "original": {}}
    sheets = {}
    for way in ("right", "left"):
        img = Image.open(GAME / "assets/study09" / f"{way}.png").convert("RGBA")
        rgba = np.array(img)
        h_ref = study["heights"][way] if study["heights"] else None
        s = WORLD * (410.0 / h_ref) if h_ref else None
        result["world_per_px"][way] = s
        cells = []
        sheet = Image.new("RGBA", img.size, (78, 84, 92, 255))
        sheet.alpha_composite(img)
        draw = ImageDraw.Draw(sheet)
        for k in range(8):
            x0, y0 = cell_origin(k)
            m = figure_metrics(rgba[y0:y0 + CELL, x0:x0 + CELL], x0, y0)
            anchor = study["anchors"][way][k] if study["anchors"][way] else None
            if anchor:
                ax, ay, lift = anchor
                m["anchor"] = anchor
                m["clearance_px"] = ay + lift - m["sole_y"]
                m["clearance_world"] = round((ay + lift - m["sole_y"]) * s, 2)
                m["contact_rel_px"] = round(m["contact_cx"] - ax, 1)
                m["torso_rel_px"] = round(m["torso_cx"] - ax, 1) if m["torso_cx"] is not None else None
                m["height_world"] = round(m["height_px"] * s, 2)
                if m["face"]:
                    m["face_h_world"] = round(m["face"]["h"] * s, 2)
                    m["face_rel_world"] = [round((m["face"]["cx"] - ax) * s, 2), round((m["face"]["cy"] - ay - lift) * s, 2)]
                draw.line([(ax - 14, ay), (ax + 14, ay)], fill=(255, 0, 255, 255), width=2)
                draw.line([(ax, ay - 14), (ax, ay + 14)], fill=(255, 0, 255, 255), width=2)
            draw.rectangle([x0, y0, x0 + CELL - 1, y0 + CELL - 1], outline=(255, 255, 255, 90))
            draw.line([(x0, m["sole_y"]), (x0 + CELL - 1, m["sole_y"])], fill=(0, 255, 255, 200))
            c0, c1 = m["contact_x"]
            draw.line([(c0, m["sole_y"] + 3), (c1, m["sole_y"] + 3)], fill=(255, 220, 0, 255), width=4)
            if m["torso_cx"] is not None:
                draw.line([(m["torso_cx"], m["bbox"][1]), (m["torso_cx"], m["sole_y"])], fill=(120, 255, 120, 120))
            draw.text((x0 + 6, y0 + 6), f"{way[0].upper()}{k} clr={m.get('clearance_px')} c={m.get('contact_rel_px')}", fill=(255, 255, 0, 255))
            cells.append(m)
        result["cells"][way] = cells
        sheets[way] = sheet
    result["original"] = original_metrics(GAME)
    (OUT / "图集量测.json").write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf8")
    for way, sheet in sheets.items():
        sheet.convert("RGB").save(OUT / f"锚点叠图-{way}.png")
    print(json.dumps({"out": str(OUT), "world_per_px": result["world_per_px"]}, ensure_ascii=False))


if __name__ == "__main__":
    main()
