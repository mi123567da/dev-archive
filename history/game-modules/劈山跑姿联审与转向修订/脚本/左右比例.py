"""Phase-matched left/right drawing scale.

Each right cell k is the reference; the left cell k is mirrored and registered to it
(scale search + FFT translation) over several hair-free torso bands. The in-game size
ratio of left to right is (F_left / F_right) / s, where s is the shrink applied to the
left mask. A ratio of 1.0 means no size jump when the hero turns around.
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(r".")
GAME = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "副本"
OUT = ROOT / "运行记录" / "1218" / "P02" / "量测" / "左右比例.json"
HEIGHTS = {"right": 395.0, "left": 408.0}
if len(sys.argv) > 2:
    HEIGHTS = json.loads(sys.argv[2])
F = {w: 410.0 / h for w, h in HEIGHTS.items()}
BANDS = [(0.18, 0.55), (0.25, 0.60), (0.30, 0.66)]


def band_mask(rgba, k, lo, hi, mirror):
    x0, y0 = int(math.floor((k % 4) * 443.5)), (443 if k >= 4 else 0)
    alpha = rgba[y0:y0 + 443, x0:x0 + 443, 3] >= 128
    rows = np.where(alpha.sum(1) >= 3)[0]
    top, sole = rows.min(), rows.max()
    h = sole - top
    m = np.zeros_like(alpha)
    a, b = int(top + lo * h), int(top + hi * h)
    m[a:b] = alpha[a:b]
    if mirror:
        m = m[:, ::-1]
    return m.astype(np.float32)


def overlap(a, b):
    shape = (a.shape[0] + b.shape[0], a.shape[1] + b.shape[1])
    return float(np.fft.irfft2(np.fft.rfft2(a, shape) * np.fft.rfft2(b[::-1, ::-1], shape), shape).max())


def register(ref, mov):
    best = (None, -1.0)
    area = ref.sum()
    h, w = mov.shape
    for s in np.arange(0.84, 1.1601, 0.004):
        img = Image.fromarray((mov * 255).astype(np.uint8)).resize((round(w * s), round(h * s)), Image.BILINEAR)
        m = (np.asarray(img) >= 128).astype(np.float32)
        ov = overlap(ref, m)
        iou = ov / (area + m.sum() - ov)
        if iou > best[1]:
            best = (float(s), float(iou))
    return best


atlas = {w: np.array(Image.open(GAME / "assets/study09" / f"{w}.png").convert("RGBA")) for w in ("right", "left")}
rows = []
for k in range(8):
    entry = {"k": k, "bands": []}
    for lo, hi in BANDS:
        s, iou = register(band_mask(atlas["right"], k, lo, hi, False), band_mask(atlas["left"], k, lo, hi, True))
        entry["bands"].append({"band": [lo, hi], "shrink": round(s, 3), "iou": round(iou, 3),
                               "ingame_left_over_right": round((F["left"] / F["right"]) / s, 4)})
    entry["median_ratio"] = float(np.median([b["ingame_left_over_right"] for b in entry["bands"]]))
    rows.append(entry)
    print(k, [(b["shrink"], b["iou"], b["ingame_left_over_right"]) for b in entry["bands"]], "median", round(entry["median_ratio"], 4))
overall = float(np.median([r["median_ratio"] for r in rows]))
print("heights", HEIGHTS, "overall in-game left/right size ratio (median of 8 phase pairs):", round(overall, 4))
OUT.write_text(json.dumps({"heights": HEIGHTS, "pairs": rows, "overall_ratio": overall}, ensure_ascii=False, indent=1), encoding="utf8")
