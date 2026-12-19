#!/usr/bin/env python3
"""Extract and alpha-cut the supplied Seedance clips into fixed-canvas game frames.

This tool only samples existing video pixels. It does not synthesize or redraw poses.
It uses border-color seeds plus OpenCV GrabCut because the source videos have a
near-uniform olive background. Requires OpenCV and Pillow, both already installed.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
from typing import Any

import cv2
import numpy as np
from PIL import Image


DEFAULT_SOURCE = Path(r"inputs/motion")
DEFAULT_OUTPUT = Path(r"assets/hero_seedance")
CANVAS = (512, 512)
TARGET_SUBJECT_HEIGHT = 410.0
CORE_ANCHOR = (256.0, 260.0)
RUNTIME_ORIGIN = (256, 480)
CLIPS: dict[str, dict[str, Any]] = {
    "idle": {"source": "站.mp4", "indices": list(range(0, 64, 4)), "loop": True, "period_frames": 64},
    "walk": {"source": "走 (3).mp4", "indices": list(range(0, 32, 2)), "loop": True, "period_frames": 32},
    "run": {"source": "跑.mp4", "indices": [round(k * 29 / 16) for k in range(16)], "loop": True, "period_frames": 29},
    # Frame 54 is the least blurred usable take-off transition; frame 57 has stronger motion blur.
    "jump": {"source": "跳.mp4", "indices": [36, 51, 53, 60, 64, 68, 72, 76, 80, 84, 88, 92, 96, 100, 104, 108], "loop": False},
}


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def segment(bgr: np.ndarray) -> tuple[np.ndarray, np.ndarray, tuple[int, int, int]]:
    """Return RGBA-ready RGB, feathered alpha, and sampled background RGB."""
    h, w = bgr.shape[:2]
    lab = cv2.cvtColor(bgr, cv2.COLOR_BGR2LAB).astype(np.float32)
    # The character is safely inside the frame. Take a thin perimeter sample and
    # reject black bars and bright corner marks before estimating the olive fill.
    t = max(4, min(w, h) // 60)
    border = np.concatenate((lab[:t].reshape(-1, 3), lab[-t:].reshape(-1, 3),
                             lab[:, :t].reshape(-1, 3), lab[:, -t:].reshape(-1, 3)))
    bg_samples = border[(border[:, 0] > 35) & (border[:, 0] < 210)]
    if len(bg_samples) < 100:
        raise RuntimeError("Could not estimate the source background from frame borders")
    bg_lab = np.median(bg_samples, axis=0)
    bg_bgr = cv2.cvtColor(np.uint8([[bg_lab.clip(0, 255)]]), cv2.COLOR_LAB2BGR)[0, 0]
    dist = np.linalg.norm(lab - bg_lab[None, None, :], axis=2)

    mask = np.full((h, w), cv2.GC_PR_BGD, np.uint8)
    mask[dist < 8.0] = cv2.GC_BGD
    mask[dist > 26.0] = cv2.GC_PR_FGD
    y0, y1, x0, x1 = int(.04 * h), int(.96 * h), int(.12 * w), int(.88 * w)
    roi = mask[y0:y1, x0:x1]
    roi[dist[y0:y1, x0:x1] > 44.0] = cv2.GC_FGD
    cv2.grabCut(bgr, mask, None, None, None, 5, cv2.GC_INIT_WITH_MASK)
    hard = ((mask == cv2.GC_FGD) | (mask == cv2.GC_PR_FGD)).astype(np.uint8)

    # Keep the main connected figure and immediately adjacent strands/ribbons;
    # this also drops disconnected text/watermark and the floor shadow.
    count, labels, stats, _ = cv2.connectedComponentsWithStats(hard, 8)
    if count <= 1:
        raise RuntimeError("GrabCut found no foreground")
    main = max(range(1, count), key=lambda i: int(stats[i, cv2.CC_STAT_AREA]))
    main_mask = (labels == main).astype(np.uint8)
    nearby = cv2.dilate(main_mask, np.ones((15, 15), np.uint8)) > 0
    hard[~nearby] = 0

    # One-pixel signed-distance feather gives clean antialiasing on resize.
    inside = cv2.distanceTransform(hard, cv2.DIST_L2, 3)
    outside = cv2.distanceTransform(1 - hard, cv2.DIST_L2, 3)
    signed = inside - outside
    alpha = np.clip(0.5 + signed, 0.0, 1.0).astype(np.float32)

    rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB).astype(np.float32)
    # Decontaminate partially transparent edge pixels against the sampled olive
    # background. Fully opaque interior colors remain untouched.
    bg_rgb = cv2.cvtColor(bg_bgr[None, None, :], cv2.COLOR_BGR2RGB)[0, 0].astype(np.float32)
    edge = (alpha > 0.02) & (alpha < 0.98)
    a = np.maximum(alpha[edge, None], 0.12)
    rgb[edge] = np.clip((rgb[edge] - bg_rgb[None, :] * (1.0 - a)) / a, 0, 255)
    return rgb.astype(np.uint8), alpha, tuple(int(v) for v in bg_rgb)


def subject_box(alpha: np.ndarray) -> tuple[int, int, int, int]:
    ys, xs = np.where(alpha > 0.5)
    if len(xs) < 1000:
        raise RuntimeError("Foreground mask is unexpectedly small")
    return int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1


def core_anchor(alpha: np.ndarray, box: tuple[int, int, int, int]) -> tuple[float, float]:
    x0, y0, x1, y1 = box
    height = y1 - y0
    ya, yb = int(y0 + .36 * height), int(y0 + .62 * height)
    ys, xs = np.where(alpha[ya:yb] > .5)
    if len(xs) == 0:
        return (float((x0 + x1) / 2), float(y0 + .49 * height))
    xs = xs.astype(np.float32) + x0 * 0 + 0  # x is already image-relative
    lo, hi = np.quantile(xs, [0.18, 0.82])
    core_x = float(xs[(xs >= lo) & (xs <= hi)].mean())
    return core_x, float(y0 + .49 * height)


def refine_existing_png(path: Path, bg_rgb: list[int]) -> int:
    """Conservatively unmix only color-contaminated visible edge pixels in-place."""
    rgba = np.asarray(Image.open(path).convert("RGBA"), dtype=np.float32)
    rgb = rgba[:, :, :3]
    old_alpha = rgba[:, :, 3] / 255.0
    hard = (old_alpha > 0.5).astype(np.uint8)
    inside = cv2.distanceTransform(hard, cv2.DIST_L2, 3)
    gx = cv2.Sobel(inside, cv2.CV_32F, 1, 0, ksize=3) / 8.0
    gy = cv2.Sobel(inside, cv2.CV_32F, 0, 1, ksize=3) / 8.0
    norm = np.sqrt(gx * gx + gy * gy)
    gx = np.divide(gx, norm, out=np.zeros_like(gx), where=norm > 1e-4)
    gy = np.divide(gy, norm, out=np.zeros_like(gy), where=norm > 1e-4)
    yy, xx = np.mgrid[0:rgba.shape[0], 0:rgba.shape[1]]
    nearest_inner = cv2.remap(rgb, (xx + gx * 1.8).astype(np.float32),
                              (yy + gy * 1.8).astype(np.float32), cv2.INTER_LINEAR,
                              borderMode=cv2.BORDER_REPLICATE)
    bg = np.asarray(bg_rgb, dtype=np.float32)
    delta_inner = nearest_inner - bg
    delta_pixel = rgb - bg
    denom = np.sum(delta_inner * delta_inner, axis=2)
    estimated_alpha = np.divide(np.sum(delta_pixel * delta_inner, axis=2), denom,
                                out=old_alpha.copy(), where=denom > 30.0)
    residual = np.sqrt(np.sum((delta_pixel - estimated_alpha[:, :, None] * delta_inner) ** 2, axis=2))
    valid = ((old_alpha > 0.12) & (old_alpha < 1.0) & (inside <= 2.6) & (norm > 0.1) &
             (estimated_alpha > 0.35) & (estimated_alpha < old_alpha - 0.025) & (residual < 18.0))
    if not np.any(valid):
        return 0
    alpha = old_alpha.copy()
    alpha[valid] = estimated_alpha[valid]
    rgb[valid] = np.clip((rgb[valid] - bg[None, :] * (1.0 - estimated_alpha[valid, None])) /
                         estimated_alpha[valid, None], 0, 255)
    rgb[alpha < 1e-3] = 0
    out = np.dstack((rgb, np.clip(alpha * 255.0, 0, 255)))
    Image.fromarray(out.astype(np.uint8), "RGBA").save(path, optimize=True)
    return int(np.count_nonzero(valid))


def process_clip(name: str, config: dict[str, Any], source_root: Path,
                 output_root: Path, canvas: tuple[int, int], target_height: float) -> dict[str, Any]:
    video = source_root / config["source"]
    if not video.is_file():
        raise FileNotFoundError(video)
    cap = cv2.VideoCapture(str(video))
    if not cap.isOpened():
        raise RuntimeError(f"Could not open {video}")
    count = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    fps = float(cap.get(cv2.CAP_PROP_FPS))
    width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
    height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    frames = []
    for index in config["indices"]:
        if index >= count:
            raise ValueError(f"{name}: frame index {index} exceeds {count} source frames")
        cap.set(cv2.CAP_PROP_POS_FRAMES, index)
        ok, bgr = cap.read()
        if not ok:
            raise RuntimeError(f"{name}: failed to read source frame {index}")
        rgb, alpha, bg_rgb = segment(bgr)
        box = subject_box(alpha)
        anchor = core_anchor(alpha, box)
        frames.append({"index": index, "rgb": rgb, "alpha": alpha, "box": box,
                       "anchor": anchor, "bg_rgb": bg_rgb})
    cap.release()

    heights = [f["box"][3] - f["box"][1] for f in frames]
    median_height = float(np.median(heights))
    W, H = canvas
    # Fit every pose with one clip-wide scale so a wide stride cannot pop smaller
    # for a single frame. Extents are measured from the same core anchor.
    extents = []
    for f in frames:
        x0, y0, x1, y1 = f["box"]
        ax, ay = f["anchor"]
        extents.append((ax - x0, x1 - ax, ay - y0, y1 - ay))
    max_left, max_right, max_top, max_bottom = np.max(np.asarray(extents), axis=0)
    scale = float(min(target_height / median_height,
                      (CORE_ANCHOR[0] - 8) / max(max_left, 1),
                      (W - 8 - CORE_ANCHOR[0]) / max(max_right, 1),
                      (CORE_ANCHOR[1] - 8) / max(max_top, 1),
                      (H - 8 - CORE_ANCHOR[1]) / max(max_bottom, 1)))
    out_dir = output_root / name
    out_dir.mkdir(parents=True, exist_ok=True)
    qc_frames = []
    for out_index, f in enumerate(frames):
        x0, y0, x1, y1 = f["box"]
        ax, ay = f["anchor"]
        x = f["rgb"][y0:y1, x0:x1]
        a = f["alpha"][y0:y1, x0:x1]
        sw, sh = max(1, round((x1 - x0) * scale)), max(1, round((y1 - y0) * scale))
        alpha = np.clip(a.astype(np.float32), 0.0, 1.0)
        premultiplied = cv2.resize(x.astype(np.float32) * alpha[:, :, None], (sw, sh), interpolation=cv2.INTER_LANCZOS4)
        alpha_resized = np.clip(cv2.resize(alpha, (sw, sh), interpolation=cv2.INTER_LANCZOS4), 0.0, 1.0)
        rgb_resized = np.zeros_like(premultiplied)
        visible = alpha_resized > 1e-4
        rgb_resized[visible] = premultiplied[visible] / alpha_resized[visible, None]
        resized = np.dstack((np.clip(rgb_resized, 0, 255).astype(np.uint8), (alpha_resized * 255).astype(np.uint8)))
        canvas_rgba = np.zeros((H, W, 4), np.uint8)
        left = round(CORE_ANCHOR[0] - (ax - x0) * scale)
        top = round(CORE_ANCHOR[1] - (ay - y0) * scale)
        if left < 4 or top < 4 or left + sw > W - 4 or top + sh > H - 4:
            raise RuntimeError(f"{name} frame {f['index']} exceeds the fixed canvas; shared scale calculation failed")
        # Convert a source-edge image into straight-alpha RGBA before placing it.
        # Pixels with zero alpha are explicitly clear.
        left = max(0, min(W - sw, left))
        top = max(0, min(H - sh, top))
        canvas_rgba[top:top + sh, left:left + sw] = resized
        canvas_rgba[:, :, 3][canvas_rgba[:, :, 3] < 2] = 0
        filename = f"frame_{out_index:02d}.png"
        Image.fromarray(canvas_rgba, "RGBA").save(out_dir / filename, optimize=True)
        nz = np.where(canvas_rgba[:, :, 3] > 8)
        box_out = [int(nz[1].min()), int(nz[0].min()), int(nz[1].max()) + 1, int(nz[0].max()) + 1]
        qc_frames.append({"file": f"{name}/{filename}", "source_frame": f["index"],
                          "source_time_s": round(f["index"] / fps, 6),
                          "output_bbox_xyxy": box_out,
                          "alpha_coverage": round(float((canvas_rgba[:, :, 3] > 8).mean()), 6),
                          "alpha_min_max": [int(canvas_rgba[:, :, 3].min()), int(canvas_rgba[:, :, 3].max())]})

    if name == "jump":
        phases = {"crouch": [0, 1], "launch_transition": [2, 2], "rise": [3, 5],
                  "airborne": [6, 10], "fall": [11, 12], "land": [13, 15]}
    else:
        phases = None
    timepoints = [round(i / fps, 6) for i in config["indices"]]
    phase_times = ({key: [timepoints[start], timepoints[end]] for key, (start, end) in phases.items()}
                   if phases else None)
    return {"source_path": str(video), "source_sha256": sha256(video),
            "source_video": {"width": width, "height": height, "fps": fps,
                             "frame_count": count, "duration_s": round(count / fps, 6)},
            "frames": qc_frames, "loop": bool(config["loop"]),
            "source_animation_duration_s": round(config.get("period_frames", config["indices"][-1] - config["indices"][0]) / fps, 6),
            "recommended_playback_fps_source_timing": round(len(frames) * fps / config.get("period_frames", config["indices"][-1] - config["indices"][0]), 4),
            "source_frame_indices": list(config["indices"]), "source_timepoints_s": timepoints,
            "phase_source_time_ranges_s": phase_times,
            "normalization": {"target_median_subject_height_px": target_height,
                              "source_median_subject_height_px": round(float(np.median(heights)), 3),
                              "uniform_scale_per_clip": round(scale, 8)},
            "qc": {"sampled_background_rgb": list(frames[0]["bg_rgb"]),
                   "method": "opencv-grabcut-color-seeded-v1",
                   "facts": ["main connected foreground retained with nearby strands/ribbons",
                             "border olive background seeded from frame perimeter Lab median",
                             "disconnected ground shadow and corner text/watermark excluded when separate",
                             "one-pixel signed-distance alpha feather; source pixels not redrawn"]},
            "phases": phases}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--target-height", type=float, default=TARGET_SUBJECT_HEIGHT)
    parser.add_argument("--clips", nargs="+", choices=CLIPS.keys(), default=list(CLIPS.keys()))
    parser.add_argument("--refine-existing-edges", action="store_true",
                        help="Conservatively decontaminate fitted background color on existing alpha edges; no video reprocessing.")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    manifest_path = args.output / "manifest.json"
    if (args.refine_existing_edges or set(args.clips) != set(CLIPS)) and manifest_path.exists():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    else:
        manifest = {"format_version": 1,
                    "source_policy": "Extracted directly from supplied MP4 frames; no generated or repainted character pixels.",
                    "canvas_size_px": list(CANVAS), "runtime_origin_px": list(RUNTIME_ORIGIN),
                    "core_stabilization_anchor_px": list(CORE_ANCHOR),
                    "anchor_strategy": "Per-frame trimmed foreground core center aligned to a fixed canvas point; original world translation is removed. Runtime origin is bottom-center.",
                    "facing": "left", "runtime_height_world_units_recommended": 72,
                    "alpha": "straight RGBA; transparent background; no source floor shadow retained when separated by segmentation",
                    "clips": {}}
    clips = manifest["clips"]
    if args.refine_existing_edges:
        if not manifest_path.is_file():
            raise FileNotFoundError(f"Cannot refine before extraction; manifest not found: {manifest_path}")
        if manifest.get("edge_refinement_applied"):
            raise RuntimeError("Edge refinement is already recorded in the manifest; refusing a second pass")
        for name in args.clips:
            clip = clips[name]
            frame_counts = []
            for frame in clip["frames"]:
                frame_counts.append(refine_existing_png(args.output / frame["file"], clip["qc"]["sampled_background_rgb"]))
            for frame, count in zip(clip["frames"], frame_counts):
                frame["edge_refinement_pixels"] = count
            clip["qc"]["edge_refinement"] = {
                "method": "local-color-matte-fit-v1",
                "corrected_pixel_count": int(sum(frame_counts)),
                "max_pixels_per_frame": int(max(frame_counts, default=0)),
                "facts": ["limited to visible edge pixels within 2.6 px of silhouette",
                          "only accepted when source color fits an olive-background mixture with residual <18 RGB levels",
                          "alpha silhouette is never eroded and interior pixels are unchanged"]}
            print(f"{name}: conservative edge refinement changed {sum(frame_counts)} visible-edge pixels")
        manifest["edge_refinement_applied"] = True
        manifest["edge_refinement_method"] = "local-color-matte-fit-v1; applies once to already-extracted RGBA PNGs"
        manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"manifest: {manifest_path}")
        return
    for name in args.clips:
        config = CLIPS[name]
        clips[name] = process_clip(name, config, args.source, args.output, CANVAS, args.target_height)
        print(f"{name}: {len(clips[name]['frames'])} frames, source median subject height "
              f"{clips[name]['normalization']['source_median_subject_height_px']} px")
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"manifest: {manifest_path}")


if __name__ == "__main__":
    main()
