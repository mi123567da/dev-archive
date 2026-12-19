# -*- coding: utf-8 -*-
"""
图像超分辨率实验与多模型性能基准评测脚本：
  - 对比 6 种方法：Nearest、Bilinear、Bicubic、SRCNN、Res-SRCNN、ESPCN
  - 评测 2x 与 4x 倍率下所有测试图像的 PSNR 与 SSIM
  - 在同一硬件上实测推理耗时（ms/帧）与帧率（FPS），导出全部结构化指标 JSON
  - 生成出版级局部放大细节对比图（含整图红框 ROI 定位与真实指标标签）
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.patches as patches
import numpy as np
import torch

from common import (
    calc_psnr,
    calc_ssim,
    count_parameters,
    imread_rgb,
    make_lr_pair,
    resize_rgb,
    rgb_to_ycbcr,
    ycbcr_to_rgb,
)
from models import build_model

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEST_DIR = os.path.join(BASE, "data", "test")
MODEL_DIR = os.path.join(BASE, "models")
OUT_IMG_DIR = os.path.join(BASE, "results", "images")
METRICS_DIR = os.path.join(BASE, "results", "metrics")

plt.rcParams["font.sans-serif"] = ["Microsoft YaHei", "SimHei", "DejaVu Sans"]
plt.rcParams["axes.unicode_minus"] = False


def load_trained_models(device):
    """加载 2x 与 4x 全部训练好的神经网络模型。"""
    loaded = {}
    for scale in (2, 4):
        for name in ("srcnn", "res_srcnn", "espcn"):
            ckpt = os.path.join(MODEL_DIR, f"{name}_{scale}x.pth")
            model = build_model(name, scale=scale).to(device)
            model.load_state_dict(torch.load(ckpt, map_location=device))
            model.eval()
            loaded[(name, scale)] = model
    return loaded


def infer_sr_rgb(model, name, lr_small_rgb, lr_bicubic_rgb, device):
    """对输入图像执行深度学习超分，并返回完整重建 RGB 图像。"""
    bic_ycbcr = rgb_to_ycbcr(lr_bicubic_rgb)
    if name == "espcn":
        inp_y = rgb_to_ycbcr(lr_small_rgb)[:, :, 0] / 255.0
    else:
        inp_y = bic_ycbcr[:, :, 0] / 255.0

    inp_t = torch.from_numpy(inp_y.astype(np.float32)).unsqueeze(0).unsqueeze(0).to(device)
    with torch.no_grad():
        out_t = model(inp_t)
    out_y = np.clip(out_t.squeeze().detach().cpu().numpy() * 255.0, 0.0, 255.0)
    merged = bic_ycbcr.copy()
    merged[:, :, 0] = out_y
    return ycbcr_to_rgb(merged)


def select_roi(hr_rgb, box_ratio=0.34):
    """自动选择纹理梯度最丰富的局部区域作为放大对比 ROI。"""
    gray = rgb_to_ycbcr(hr_rgb)[:, :, 0]
    gx = np.abs(np.diff(gray, axis=1, prepend=gray[:, :1]))
    gy = np.abs(np.diff(gray, axis=0, prepend=gray[:1, :]))
    grad = gx + gy
    h, w = gray.shape
    bw, bh = int(w * box_ratio), int(h * box_ratio)
    best_score, best_xy = -1.0, (w // 4, h // 4)
    step = max(8, min(bw, bh) // 8)
    for y in range(16, h - bh - 16, step):
        for x in range(16, w - bw - 16, step):
            score = float(grad[y:y + bh, x:x + bw].mean())
            if score > best_score:
                best_score = score
                best_xy = (x, y)
    return best_xy[0], best_xy[1], bw, bh


def save_compare_figure(fname, scale, hr_rgb, candidates, out_path):
    """
    绘制出版级对比图：左列为整图真值 + 红框 ROI，右侧为 6 格局部高倍放大对比。
    candidates: list of (label, img_rgb, psnr, ssim)
    """
    x, y, bw, bh = select_roi(hr_rgb)
    fig = plt.figure(figsize=(13.5, 5.4), dpi=220)
    gs = fig.add_gridspec(2, 4, width_ratios=[1.25, 1, 1, 1], hspace=0.26, wspace=0.12)

    ax_full = fig.add_subplot(gs[:, 0])
    ax_full.imshow(hr_rgb)
    rect = patches.Rectangle((x, y), bw, bh, linewidth=2.2, edgecolor="#e53e3e", facecolor="none")
    ax_full.add_patch(rect)
    ax_full.set_title(f"{fname} 原图真值 ({scale}x 实验)", fontsize=10.5, fontweight="bold", pad=6)
    ax_full.axis("off")

    positions = [(0, 1), (0, 2), (0, 3), (1, 1), (1, 2), (1, 3)]
    for (r, c), (label, img_rgb, psnr, ssim) in zip(positions, candidates):
        ax = fig.add_subplot(gs[r, c])
        crop = img_rgb[y:y + bh, x:x + bw]
        ax.imshow(crop, interpolation="nearest")
        if psnr is None:
            title = f"{label}"
        else:
            title = f"{label}\nPSNR {psnr:.2f} dB | SSIM {ssim:.4f}"
        color = "#1a365d" if "SR" in label or "ESPCN" in label else "#2d3748"
        ax.set_title(title, fontsize=9.0, color=color, fontweight="bold" if "Res-SRCNN" in label else "normal", pad=4)
        for spine in ax.spines.values():
            spine.set_edgecolor("#e53e3e" if "Res-SRCNN" in label else "#cbd5e0")
            spine.set_linewidth(1.6 if "Res-SRCNN" in label else 0.8)
        ax.set_xticks([])
        ax.set_yticks([])

    fig.subplots_adjust(left=0.02, right=0.99, top=0.91, bottom=0.03)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    fig.savefig(out_path, dpi=220)
    plt.close(fig)


def benchmark_models(models, device):
    """在统一输入尺寸 (512x320 输出分辨率) 下测试各模型参数量与推理 FPS。"""
    bench = []
    h_out, w_out = 320, 512
    for scale in (2, 4):
        for name, disp in [("srcnn", "SRCNN"), ("res_srcnn", "Res-SRCNN"), ("espcn", "ESPCN")]:
            model = models[(name, scale)]
            params = count_parameters(model)
            if name == "espcn":
                inp = torch.randn(1, 1, h_out // scale, w_out // scale, device=device)
            else:
                inp = torch.randn(1, 1, h_out, w_out, device=device)

            with torch.no_grad():
                for _ in range(20):
                    _ = model(inp)
                if device.type == "cuda":
                    torch.cuda.synchronize()
                n_runs = 100
                t0 = time.perf_counter()
                for _ in range(n_runs):
                    _ = model(inp)
                if device.type == "cuda":
                    torch.cuda.synchronize()
                elapsed = (time.perf_counter() - t0) / n_runs
            ms = elapsed * 1000.0
            fps = 1.0 / max(elapsed, 1e-9)
            bench.append({
                "model": name,
                "display_name": disp,
                "scale": scale,
                "params": params,
                "latency_ms": round(ms, 3),
                "fps": round(fps, 1),
                "device": torch.cuda.get_device_name(0) if device.type == "cuda" else "CPU",
            })
    return bench


def main():
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"图像超分评测设备: {device}")
    models = load_trained_models(device)

    os.makedirs(OUT_IMG_DIR, exist_ok=True)
    os.makedirs(METRICS_DIR, exist_ok=True)

    test_files = sorted(
        f for f in os.listdir(TEST_DIR)
        if f.lower().endswith((".jpg", ".jpeg", ".png"))
    )

    all_records = []
    methods_order = ["nearest", "bilinear", "bicubic", "srcnn", "res_srcnn", "espcn"]
    disp_names = {
        "nearest": "Nearest (低清基线)",
        "bilinear": "Bilinear",
        "bicubic": "Bicubic",
        "srcnn": "SRCNN",
        "res_srcnn": "Res-SRCNN",
        "espcn": "ESPCN",
    }

    for fname in test_files:
        hr_orig = imread_rgb(os.path.join(TEST_DIR, fname))
        stem = os.path.splitext(fname)[0]
        rec = {"file": fname, "scales": {}}

        for scale in (2, 4):
            hr, lr_small, lr_bic = make_lr_pair(hr_orig, scale=scale, interp="bicubic")
            h, w = hr.shape[:2]
            gt_y = rgb_to_ycbcr(hr)[:, :, 0]

            lr_near = resize_rgb(lr_small, (w, h), method="nearest")
            lr_bil = resize_rgb(lr_small, (w, h), method="bilinear")
            sr_srcnn = infer_sr_rgb(models[("srcnn", scale)], "srcnn", lr_small, lr_bic, device)
            sr_res = infer_sr_rgb(models[("res_srcnn", scale)], "res_srcnn", lr_small, lr_bic, device)
            sr_espcn = infer_sr_rgb(models[("espcn", scale)], "espcn", lr_small, lr_bic, device)

            imgs = {
                "nearest": lr_near,
                "bilinear": lr_bil,
                "bicubic": lr_bic,
                "srcnn": sr_srcnn,
                "res_srcnn": sr_res,
                "espcn": sr_espcn,
            }

            scale_metrics = {}
            candidates = [("HR 原图真值", hr, None, None)]
            for m in methods_order:
                pred_y = rgb_to_ycbcr(imgs[m])[:, :, 0]
                psnr = round(calc_psnr(pred_y, gt_y, border=scale), 4)
                ssim = round(calc_ssim(pred_y, gt_y, border=scale), 5)
                scale_metrics[m] = {"psnr": psnr, "ssim": ssim}
                if m != "bilinear":
                    candidates.append((disp_names[m], imgs[m], psnr, ssim))

            rec["scales"][f"{scale}x"] = scale_metrics
            out_cmp = os.path.join(OUT_IMG_DIR, f"{stem}_compare{scale}x.png")
            save_compare_figure(fname, scale, hr, candidates, out_cmp)

            print(
                f"[{fname} | {scale}x] "
                f"Bicubic={scale_metrics['bicubic']['psnr']:.2f}dB/{scale_metrics['bicubic']['ssim']:.4f} | "
                f"SRCNN={scale_metrics['srcnn']['psnr']:.2f}dB/{scale_metrics['srcnn']['ssim']:.4f} | "
                f"ESPCN={scale_metrics['espcn']['psnr']:.2f}dB/{scale_metrics['espcn']['ssim']:.4f} | "
                f"Res-SRCNN={scale_metrics['res_srcnn']['psnr']:.2f}dB/{scale_metrics['res_srcnn']['ssim']:.4f}"
            )
        all_records.append(rec)

    avg_summary = {}
    for scale in (2, 4):
        sk = f"{scale}x"
        avg_summary[sk] = {}
        for m in methods_order:
            psnrs = [r["scales"][sk][m]["psnr"] for r in all_records]
            ssims = [r["scales"][sk][m]["ssim"] for r in all_records]
            avg_summary[sk][m] = {
                "psnr": round(float(np.mean(psnrs)), 4),
                "ssim": round(float(np.mean(ssims)), 5),
            }

    bench = benchmark_models(models, device)

    with open(os.path.join(METRICS_DIR, "image_metrics.json"), "w", encoding="utf-8") as f:
        json.dump(all_records, f, ensure_ascii=False, indent=2)
    with open(os.path.join(METRICS_DIR, "image_metrics_avg.json"), "w", encoding="utf-8") as f:
        json.dump(avg_summary, f, ensure_ascii=False, indent=2)
    with open(os.path.join(METRICS_DIR, "model_benchmark.json"), "w", encoding="utf-8") as f:
        json.dump(bench, f, ensure_ascii=False, indent=2)

    print("\n=== 图像超分平均指标 ===")
    for sk in ("2x", "4x"):
        print(f"--- {sk} ---")
        for m in methods_order:
            v = avg_summary[sk][m]
            print(f"  {m:10s}: PSNR={v['psnr']:.2f} dB, SSIM={v['ssim']:.4f}")


if __name__ == "__main__":
    main()
