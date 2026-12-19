# -*- coding: utf-8 -*-
"""
连续视频超分辨率重建与时序一致性优化脚本：
  1) 从高清训练图像生成 96 帧 (24fps, 4.0秒, 512x320) 连续推拉摇移 Ken Burns 真值视频 gt_high.mp4
     及 2x 退化低分辨率输入视频 input_low.mp4 (256x160)。
  2) 对比 4 种视频超分方案：
       - Bicubic 2x
       - SRCNN 2x (逐帧超分)
       - ESPCN 2x (亚像素实时逐帧超分)
       - Res-SRCNN 2x + 运动自适应时序融合 (Motion-Adaptive Temporal Fusion)
  3) 计算 96 帧逐帧 PSNR、SSIM 与帧间时序一致性误差 TCE，输出 H.264 MP4 视频与关键帧对比图。
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from PIL import Image
import torch

from common import (
    area_downsample,
    calc_psnr,
    calc_ssim,
    decode_mp4_ffmpeg,
    encode_mp4_ffmpeg,
    imread_rgb,
    resize_rgb,
    rgb_to_ycbcr,
    ycbcr_to_rgb,
)
from models import build_model

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TRAIN_DIR = os.path.join(BASE, "data", "train")
DATA_VIDEO_DIR = os.path.join(BASE, "data", "video")
MODEL_DIR = os.path.join(BASE, "models")
OUT_VIDEO_DIR = os.path.join(BASE, "results", "video")
FRAME_DIR = os.path.join(OUT_VIDEO_DIR, "frames")
METRICS_DIR = os.path.join(BASE, "results", "metrics")

plt.rcParams["font.sans-serif"] = ["Microsoft YaHei", "SimHei", "DejaVu Sans"]
plt.rcParams["axes.unicode_minus"] = False


def build_ken_burns_video(out_gt_path, out_lr_path, fps=24, out_w=512, out_h=320):
    """利用高清自然图像生成连续平滑运动的高清真值视频与 2x 低清输入视频。"""
    src_names = ["img3_city.jpg", "img1_cat.jpg", "img7_mountain.jpg"]
    imgs = [Image.open(os.path.join(TRAIN_DIR, fn)).convert("RGB") for fn in src_names]

    frames_per_clip = 32
    fade_frames = 4
    clips = []
    for ci, im in enumerate(imgs):
        iw, ih = im.size
        clip = []
        for fi in range(frames_per_clip):
            t = fi / max(frames_per_clip - 1, 1)
            if ci == 0:
                crop_w = 420 - 60 * t
                crop_h = crop_w * out_h / out_w
                x0 = 20 + 60 * t
                y0 = 40 + 35 * t
            elif ci == 1:
                crop_w = 380 + 50 * t
                crop_h = crop_w * out_h / out_w
                x0 = 90 - 50 * t
                y0 = 30 + 45 * t
            else:
                crop_w = 400 - 40 * t
                crop_h = crop_w * out_h / out_w
                x0 = 15 + 75 * t
                y0 = 80 - 30 * t
            box = (x0, y0, min(iw, x0 + crop_w), min(ih, y0 + crop_h))
            resample = getattr(Image, "Resampling", Image).BICUBIC
            patch = im.crop(box).resize((out_w, out_h), resample=resample)
            clip.append(np.array(patch, dtype=np.uint8))
        clips.append(clip)

    gt_frames = []
    for ci, clip in enumerate(clips):
        for fi, fr in enumerate(clip):
            if ci > 0 and fi < fade_frames:
                alpha = (fi + 1) / (fade_frames + 1)
                prev_fr = clips[ci - 1][-1]
                blended = np.clip(np.round((1 - alpha) * prev_fr + alpha * fr), 0, 255).astype(np.uint8)
                gt_frames.append(blended)
            else:
                gt_frames.append(fr)

    lr_frames = [area_downsample(fr, 2) for fr in gt_frames]
    encode_mp4_ffmpeg(gt_frames, out_gt_path, fps=fps)
    encode_mp4_ffmpeg(lr_frames, out_lr_path, fps=fps)
    print(f"已生成连续运动演示视频: {out_gt_path} ({len(gt_frames)}帧 {out_w}x{out_h} @ {fps}fps)")
    return gt_frames, lr_frames


def infer_frame(model, name, lr_frame_rgb, bic_frame_rgb, device):
    """对单帧执行超分，返回 float32 预测 Y 通道 (0~255) 及完整 RGB。"""
    bic_ycbcr = rgb_to_ycbcr(bic_frame_rgb)
    if name == "espcn":
        inp_y = rgb_to_ycbcr(lr_frame_rgb)[:, :, 0] / 255.0
    else:
        inp_y = bic_ycbcr[:, :, 0] / 255.0
    inp_t = torch.from_numpy(inp_y.astype(np.float32)).unsqueeze(0).unsqueeze(0).to(device)
    with torch.no_grad():
        out_t = model(inp_t)
    pred_y = np.clip(out_t.squeeze().detach().cpu().numpy() * 255.0, 0.0, 255.0).astype(np.float32)
    merged = bic_ycbcr.copy()
    merged[:, :, 0] = pred_y
    return pred_y, ycbcr_to_rgb(merged)


def calc_tce(pred_ys, gt_ys, border=2):
    """计算时序一致性误差 TCE = mean(|(pred_t - pred_{t-1}) - (gt_t - gt_{t-1})|)。"""
    errs = []
    for t in range(1, len(pred_ys)):
        p_diff = pred_ys[t][border:-border, border:-border] - pred_ys[t - 1][border:-border, border:-border]
        g_diff = gt_ys[t][border:-border, border:-border] - gt_ys[t - 1][border:-border, border:-border]
        errs.append(float(np.mean(np.abs(p_diff - g_diff))))
    return float(np.mean(errs))


def save_video_frame_compare(idx, gt_rgb, bic_rgb, srcnn_rgb, res_tf_rgb, out_path):
    """保存单帧局部放大对比图（左：整帧布局示意；右：4 种结果同区放大）。"""
    h, w = gt_rgb.shape[:2]
    bw, bh = int(w * 0.34), int(h * 0.42)
    x0, y0 = (w - bw) // 2, (h - bh) // 2

    fig, axes = plt.subplots(1, 4, figsize=(13.0, 3.6), dpi=200)
    items = [
        ("真值参考 (GT)", gt_rgb),
        ("Bicubic 2x", bic_rgb),
        ("SRCNN 2x", srcnn_rgb),
        ("Res-SRCNN + 时序融合", res_tf_rgb),
    ]
    for ax, (title, img) in zip(axes, items):
        crop = img[y0:y0 + bh, x0:x0 + bw]
        ax.imshow(crop, interpolation="nearest")
        ax.set_title(title, fontsize=10, fontweight="bold" if "Res-SRCNN" in title else "normal", pad=5)
        ax.set_xticks([])
        ax.set_yticks([])
        for sp in ax.spines.values():
            sp.set_edgecolor("#e53e3e" if "Res-SRCNN" in title else "#cbd5e0")
            sp.set_linewidth(1.5 if "Res-SRCNN" in title else 0.8)

    fig.suptitle(f"视频第 {idx:03d} 帧超分细节对比", fontsize=11, fontweight="bold", y=0.98)
    fig.subplots_adjust(left=0.02, right=0.98, top=0.82, bottom=0.04, wspace=0.08)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    fig.savefig(out_path, dpi=200)
    plt.close(fig)


def make_side_by_side_frames(bic_frames, res_frames):
    """生成左 Bicubic / 右 Res-SRCNN 时序融合并排对比视频帧（带底部标识条）。"""
    from PIL import ImageDraw, ImageFont
    combined = []
    for b_fr, r_fr in zip(bic_frames, res_frames):
        h, w = b_fr.shape[:2]
        canvas = np.zeros((h + 32, w * 2 + 4, 3), dtype=np.uint8)
        canvas[32:, :w] = b_fr
        canvas[32:, w + 4:] = r_fr
        canvas[32:, w:w + 4] = 255
        im = Image.fromarray(canvas, mode="RGB")
        draw = ImageDraw.Draw(im)
        draw.text((12, 8), "Bicubic 2x", fill=(220, 220, 220))
        draw.text((w + 16, 8), "Res-SRCNN 2x + Temporal Fusion", fill=(110, 231, 183))
        combined.append(np.array(im, dtype=np.uint8))
    return combined


def main():
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"视频超分设备: {device}")

    os.makedirs(DATA_VIDEO_DIR, exist_ok=True)
    os.makedirs(OUT_VIDEO_DIR, exist_ok=True)
    os.makedirs(FRAME_DIR, exist_ok=True)
    os.makedirs(METRICS_DIR, exist_ok=True)

    gt_path = os.path.join(DATA_VIDEO_DIR, "gt_high.mp4")
    lr_path = os.path.join(DATA_VIDEO_DIR, "input_low.mp4")
    build_ken_burns_video(gt_path, lr_path, fps=24, out_w=512, out_h=320)

    # 通过编码再解码的真实 MP4 评测，确保反映真实压缩视频链路
    gt_frames, fps, out_w, out_h = decode_mp4_ffmpeg(gt_path)
    lr_frames, _, _, _ = decode_mp4_ffmpeg(lr_path)
    n_frames = min(len(gt_frames), len(lr_frames))
    gt_frames = gt_frames[:n_frames]
    lr_frames = lr_frames[:n_frames]
    gt_ys = [rgb_to_ycbcr(f)[:, :, 0].astype(np.float32) for f in gt_frames]

    models = {}
    for name in ("srcnn", "res_srcnn", "espcn"):
        m = build_model(name, scale=2).to(device)
        m.load_state_dict(torch.load(os.path.join(MODEL_DIR, f"{name}_2x.pth"), map_location=device))
        m.eval()
        models[name] = m

    # 1) Bicubic 2x
    t0 = time.perf_counter()
    bic_frames = [resize_rgb(lr, (out_w, out_h), method="bicubic") for lr in lr_frames]
    bic_time = time.perf_counter() - t0
    bic_ys = [rgb_to_ycbcr(f)[:, :, 0].astype(np.float32) for f in bic_frames]

    # 2) SRCNN 2x
    t0 = time.perf_counter()
    srcnn_ys, srcnn_frames = [], []
    for lr, bic in zip(lr_frames, bic_frames):
        py, fr = infer_frame(models["srcnn"], "srcnn", lr, bic, device)
        srcnn_ys.append(py)
        srcnn_frames.append(fr)
    if device.type == "cuda":
        torch.cuda.synchronize()
    srcnn_time = time.perf_counter() - t0

    # 3) ESPCN 2x
    t0 = time.perf_counter()
    espcn_ys, espcn_frames = [], []
    for lr, bic in zip(lr_frames, bic_frames):
        py, fr = infer_frame(models["espcn"], "espcn", lr, bic, device)
        espcn_ys.append(py)
        espcn_frames.append(fr)
    if device.type == "cuda":
        torch.cuda.synchronize()
    espcn_time = time.perf_counter() - t0

    # 4) Res-SRCNN 2x + 运动自适应时序融合
    t0 = time.perf_counter()
    res_raw_ys, res_raw_frames = [], []
    for lr, bic in zip(lr_frames, bic_frames):
        py, fr = infer_frame(models["res_srcnn"], "res_srcnn", lr, bic, device)
        res_raw_ys.append(py)
        res_raw_frames.append(fr)
    res_tf_ys, res_tf_frames = [], []
    alpha_max = 0.25
    tau = 8.0
    for t in range(n_frames):
        if t == 0:
            fused_y = res_raw_ys[t]
        else:
            diff = np.abs(res_raw_ys[t] - res_tf_ys[t - 1])
            alpha = alpha_max * np.exp(-diff / tau)
            fused_y = (1.0 - alpha) * res_raw_ys[t] + alpha * res_tf_ys[t - 1]
        res_tf_ys.append(fused_y)
        ycbcr = rgb_to_ycbcr(bic_frames[t])
        ycbcr[:, :, 0] = fused_y
        res_tf_frames.append(ycbcr_to_rgb(ycbcr))
    if device.type == "cuda":
        torch.cuda.synchronize()
    res_tf_time = time.perf_counter() - t0

    # 统计逐帧与汇总指标
    methods = {
        "bicubic": (bic_ys, bic_time),
        "srcnn": (srcnn_ys, srcnn_time),
        "espcn": (espcn_ys, espcn_time),
        "res_srcnn_raw": (res_raw_ys, res_tf_time),
        "res_srcnn_temporal": (res_tf_ys, res_tf_time),
    }

    per_frame_psnr = {k: [] for k in methods}
    per_frame_ssim = {k: [] for k in methods}
    summary = {}

    for k, (ys, elapsed) in methods.items():
        for py, gy in zip(ys, gt_ys):
            per_frame_psnr[k].append(round(calc_psnr(py, gy, border=2), 4))
            per_frame_ssim[k].append(round(calc_ssim(py, gy, border=2), 5))
        tce = round(calc_tce(ys, gt_ys, border=2), 4)
        summary[k] = {
            "avg_psnr": round(float(np.mean(per_frame_psnr[k])), 4),
            "avg_ssim": round(float(np.mean(per_frame_ssim[k])), 5),
            "tce": tce,
            "fps": round(n_frames / max(elapsed, 1e-6), 1),
        }
        print(
            f"[视频 2x | {k:18s}] PSNR={summary[k]['avg_psnr']:.2f}dB  "
            f"SSIM={summary[k]['avg_ssim']:.4f}  TCE={tce:.3f}  FPS={summary[k]['fps']:.1f}"
        )

    # 导出视频与精选关键帧对比图
    out_high = os.path.join(OUT_VIDEO_DIR, "output_high.mp4")
    out_sbs = os.path.join(OUT_VIDEO_DIR, "compare_side_by_side.mp4")
    encode_mp4_ffmpeg(res_tf_frames, out_high, fps=fps)
    encode_mp4_ffmpeg(make_side_by_side_frames(bic_frames, res_tf_frames), out_sbs, fps=fps)

    key_indices = [8, 40, 72, 88]
    for idx in key_indices:
        save_video_frame_compare(
            idx=idx,
            gt_rgb=gt_frames[idx],
            bic_rgb=bic_frames[idx],
            srcnn_rgb=srcnn_frames[idx],
            res_tf_rgb=res_tf_frames[idx],
            out_path=os.path.join(FRAME_DIR, f"frame_{idx:04d}_compare.png"),
        )

    out_json = os.path.join(METRICS_DIR, "video_metrics.json")
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(
            {
                "video_info": {
                    "frames": n_frames,
                    "fps": fps,
                    "lr_resolution": f"{out_w // 2}x{out_h // 2}",
                    "hr_resolution": f"{out_w}x{out_h}",
                },
                "summary": summary,
                "per_frame_psnr": per_frame_psnr,
                "per_frame_ssim": per_frame_ssim,
            },
            f,
            ensure_ascii=False,
            indent=2,
        )
    print(f"视频超分及评测全部完成 -> {out_json}")


if __name__ == "__main__":
    main()
