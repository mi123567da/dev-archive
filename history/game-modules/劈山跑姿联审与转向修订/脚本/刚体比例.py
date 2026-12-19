"""Scale check using rigid props (gold lantern, steel axe blade) per atlas cell.

A rigid prop keeps its painted size across poses, so sqrt(area) per cell is a
pose-independent proxy for drawing scale. Prints medians per row and direction
after the in-game factor (410/395 right, 410/408 left) is applied.
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(r".")
GAME = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "副本"
OUT = ROOT / "运行记录" / "1218" / "P02" / "量测" / "刚体比例.json"
FACTOR = {"right": 410 / 395, "left": 410 / 408}
WORLD = 72 / 410


def largest(mask: np.ndarray) -> dict:
    labels, count = ndimage.label(mask)
    if not count:
        return {"area": 0}
    sizes = ndimage.sum(mask, labels, range(1, count + 1))
    best = int(np.argmax(sizes)) + 1
    yy, xx = np.nonzero(labels == best)
    return {"area": int(yy.size), "h": int(yy.max() - yy.min() + 1), "w": int(xx.max() - xx.min() + 1),
            "cx": round(float(xx.mean()), 1), "cy": round(float(yy.mean()), 1)}


result = {}
for way in ("right", "left"):
    rgba = np.array(Image.open(GAME / "assets/study09" / f"{way}.png").convert("RGBA")).astype(int)
    rows = []
    for k in range(8):
        x0, y0 = int(math.floor((k % 4) * 443.5)), (443 if k >= 4 else 0)
        c = rgba[y0:y0 + 443, x0:x0 + 443]
        r, g, b, a = c[..., 0], c[..., 1], c[..., 2], c[..., 3]
        gold = (a >= 200) & (r > 200) & (g > 140) & (b < 140) & (r - b > 90)
        mx = np.maximum(np.maximum(r, g), b)
        mn = np.minimum(np.minimum(r, g), b)
        steel = (a >= 200) & (mx - mn < 28) & (mx > 150) & (mx < 245)
        lantern = largest(gold)
        blade = largest(steel)
        rows.append({"k": k, "lantern": lantern, "blade": blade,
                     "lantern_world": round(math.sqrt(lantern["area"]) * FACTOR[way] * WORLD, 3) if lantern["area"] else None,
                     "blade_world": round(math.sqrt(blade["area"]) * FACTOR[way] * WORLD, 3) if blade["area"] else None})
    result[way] = rows
OUT.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf8")
for way, rows in result.items():
    print(way)
    for row in rows:
        print("  k", row["k"], "lantern", row["lantern"], "-> w", row["lantern_world"], "| blade", row["blade"].get("area"), "-> w", row["blade_world"])
    for name in ("lantern_world", "blade_world"):
        top = [r[name] for r in rows[:4] if r[name]]
        bottom = [r[name] for r in rows[4:] if r[name]]
        print(f"  {name}: top median {np.median(top):.3f}  bottom median {np.median(bottom):.3f}  all median {np.median(top + bottom):.3f}")
