"""Per-frame drawing scale by registering the upper-body silhouette (head, torso, static arms).

For each cell the upper 55 % of the solid silhouette is matched against reference
cell R1 by brute-force scale search plus FFT cross-correlation for translation.
Left cells are mirrored first, so the left/right scale ratio is measured on the
same body side. Output: 运行记录/1218/P02/量测/上身配准.json
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(r".")
GAME = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "副本"
OUT = ROOT / "运行记录" / "1218" / "P02" / "量测" / "上身配准.json"
FACTOR = {"right": 410 / 395, "left": 410 / 408}


def upper_mask(rgba: np.ndarray, k: int, mirror: bool) -> np.ndarray:
    x0, y0 = int(math.floor((k % 4) * 443.5)), (443 if k >= 4 else 0)
    alpha = rgba[y0:y0 + 443, x0:x0 + 443, 3] >= 128
    rows = np.where(alpha.sum(1) >= 3)[0]
    top, sole = rows.min(), rows.max()
    cut = int(top + 0.55 * (sole - top))
    m = alpha.copy()
    m[cut:] = False
    if mirror:
        m = m[:, ::-1]
    return m.astype(np.float32)


def best_overlap(a: np.ndarray, b: np.ndarray) -> float:
    shape = (a.shape[0] + b.shape[0], a.shape[1] + b.shape[1])
    fa = np.fft.rfft2(a, shape)
    fb = np.fft.rfft2(b[::-1, ::-1], shape)
    corr = np.fft.irfft2(fa * fb, shape)
    return float(corr.max())


def register(ref: np.ndarray, mov: np.ndarray) -> dict:
    ref_area = ref.sum()
    best = {"scale": None, "iou": -1.0}
    for s in np.arange(0.90, 1.1001, 0.004):
        h, w = mov.shape
        img = Image.fromarray((mov * 255).astype(np.uint8)).resize((max(1, round(w * s)), max(1, round(h * s))), Image.BILINEAR)
        m = (np.asarray(img) >= 128).astype(np.float32)
        overlap = best_overlap(ref, m)
        iou = overlap / (ref_area + m.sum() - overlap)
        if iou > best["iou"]:
            best = {"scale": round(float(s), 3), "iou": round(float(iou), 4)}
    return best


atlas = {w: np.array(Image.open(GAME / "assets/study09" / f"{w}.png").convert("RGBA")) for w in ("right", "left")}
ref = upper_mask(atlas["right"], 1, False)
result = {"reference": "right cell 1 upper 55%", "frames": {}}
for way in ("right", "left"):
    rows = []
    for k in range(8):
        fit = register(ref, upper_mask(atlas[way], k, way == "left"))
        fit["k"] = k
        fit["ingame_rel_scale"] = round(fit["scale"] * FACTOR[way] / FACTOR["right"], 4)
        rows.append(fit)
        print(way, k, fit)
    result["frames"][way] = rows
for way in ("right", "left"):
    vals = [r["ingame_rel_scale"] for r in result["frames"][way]]
    print(way, "in-game relative scale min/median/max", min(vals), float(np.median(vals)), max(vals))
OUT.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf8")
