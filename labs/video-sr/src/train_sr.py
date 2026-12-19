# -*- coding: utf-8 -*-
"""
超分辨率模型训练脚本（支持 CUDA / CPU 自动选择，支持 2x / 4x 多模型训练）。
训练特性：
  - 真实批处理（batch_size=32）+ 8 倍几何数据增强（翻转 + 90°/180°/270° 旋转）
  - Adam 优化器 + CosineAnnealingLR 余弦退火学习率调度（1e-3 -> 1e-5）
  - 统一在 Y 通道上进行训练，保存模型权重与各 epoch 训练 Loss 历史
"""
import argparse
import json
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import numpy as np
import torch
import torch.nn as nn
import torch.optim as optim

from common import area_downsample, imread_rgb, resize_rgb, rgb_to_ycbcr
from models import build_model

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TRAIN_DIR = os.path.join(BASE, "data", "train")
MODEL_DIR = os.path.join(BASE, "models")
METRICS_DIR = os.path.join(BASE, "results", "metrics")

SEED = 42


def set_seed(seed=SEED):
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)


def load_train_pairs(scale, pre_upsample):
    """读取训练图像并生成 (input_y, target_y) 归一化浮点数组列表。"""
    files = sorted(
        f for f in os.listdir(TRAIN_DIR)
        if f.lower().endswith((".jpg", ".jpeg", ".png", ".bmp"))
    )
    if not files:
        raise RuntimeError(f"训练目录为空: {TRAIN_DIR}")

    pairs = []
    for fname in files:
        hr_rgb = imread_rgb(os.path.join(TRAIN_DIR, fname))
        h, w = hr_rgb.shape[:2]
        h_a, w_a = h - (h % scale), w - (w % scale)
        hr_rgb = hr_rgb[:h_a, :w_a]
        lr_small = area_downsample(hr_rgb, scale)
        hr_y = rgb_to_ycbcr(hr_rgb)[:, :, 0] / 255.0
        if pre_upsample:
            lr_up = resize_rgb(lr_small, (w_a, h_a), method="bicubic")
            inp_y = rgb_to_ycbcr(lr_up)[:, :, 0] / 255.0
        else:
            inp_y = rgb_to_ycbcr(lr_small)[:, :, 0] / 255.0
        pairs.append((inp_y.astype(np.float32), hr_y.astype(np.float32)))
    return pairs


def sample_batch_gpu(inp_stack, hr_stack, batch_size, hr_patch_size, scale, pre_upsample):
    """在目标设备张量上直接高速向量化采样与 8 倍几何增强。"""
    n_imgs, _, hr_h, hr_w = hr_stack.shape
    device = hr_stack.device
    idx = torch.randint(0, n_imgs, (batch_size,), device=device)

    if pre_upsample:
        ys = torch.randint(0, hr_h - hr_patch_size + 1, (batch_size,), device=device)
        xs = torch.randint(0, hr_w - hr_patch_size + 1, (batch_size,), device=device)
        dy = torch.arange(hr_patch_size, device=device)
        dx = torch.arange(hr_patch_size, device=device)
        gy = ys[:, None, None] + dy[None, :, None]
        gx = xs[:, None, None] + dx[None, None, :]
        bi = idx[:, None, None]
        inp_b = inp_stack[bi, 0, gy, gx].unsqueeze(1)
        hr_b = hr_stack[bi, 0, gy, gx].unsqueeze(1)
    else:
        lr_patch_size = hr_patch_size // scale
        lr_h, lr_w = inp_stack.shape[2], inp_stack.shape[3]
        lys = torch.randint(0, lr_h - lr_patch_size + 1, (batch_size,), device=device)
        lxs = torch.randint(0, lr_w - lr_patch_size + 1, (batch_size,), device=device)
        ldy = torch.arange(lr_patch_size, device=device)
        ldx = torch.arange(lr_patch_size, device=device)
        lgy = lys[:, None, None] + ldy[None, :, None]
        lgx = lxs[:, None, None] + ldx[None, None, :]
        bi = idx[:, None, None]
        inp_b = inp_stack[bi, 0, lgy, lgx].unsqueeze(1)

        hys, hxs = lys * scale, lxs * scale
        hdy = torch.arange(hr_patch_size, device=device)
        hdx = torch.arange(hr_patch_size, device=device)
        hgy = hys[:, None, None] + hdy[None, :, None]
        hgx = hxs[:, None, None] + hdx[None, None, :]
        hr_b = hr_stack[bi, 0, hgy, hgx].unsqueeze(1)

    # 统一批次随机几何对称增强（翻转 + 90° 旋转）
    if random.random() < 0.5:
        inp_b = torch.flip(inp_b, dims=[3])
        hr_b = torch.flip(hr_b, dims=[3])
    if random.random() < 0.5:
        inp_b = torch.flip(inp_b, dims=[2])
        hr_b = torch.flip(hr_b, dims=[2])
    k = random.randint(0, 3)
    if k > 0:
        inp_b = torch.rot90(inp_b, k=k, dims=[2, 3])
        hr_b = torch.rot90(hr_b, k=k, dims=[2, 3])
    return inp_b, hr_b


def train_one(model_name, scale, epochs, batch_size, steps_per_epoch, lr, device):
    set_seed(SEED + scale * 10 + (0 if model_name == "srcnn" else 1 if model_name == "res_srcnn" else 2))
    pre_upsample = model_name in ("srcnn", "res_srcnn")
    hr_patch = 48 if scale == 2 else 64
    pairs = load_train_pairs(scale, pre_upsample=pre_upsample)
    inp_stack = torch.from_numpy(np.stack([p[0] for p in pairs], axis=0)).unsqueeze(1).to(device)
    hr_stack = torch.from_numpy(np.stack([p[1] for p in pairs], axis=0)).unsqueeze(1).to(device)

    model = build_model(model_name, scale=scale).to(device)
    criterion = nn.MSELoss()
    optimizer = optim.Adam(model.parameters(), lr=lr)
    scheduler = optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=epochs, eta_min=1e-5)

    epoch_losses = []
    t0 = time.perf_counter()
    for epoch in range(1, epochs + 1):
        model.train()
        total_loss = torch.zeros(1, device=device)
        for _ in range(steps_per_epoch):
            inp_t, hr_t = sample_batch_gpu(inp_stack, hr_stack, batch_size, hr_patch, scale, pre_upsample)

            optimizer.zero_grad(set_to_none=True)
            pred = model(inp_t)
            loss = criterion(pred, hr_t)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), max_norm=1.0)
            optimizer.step()
            total_loss += loss.detach()

        scheduler.step()
        avg_loss = float(total_loss.item()) / steps_per_epoch
        epoch_losses.append(avg_loss)
        if epoch == 1 or epoch % 40 == 0 or epoch == epochs:
            print(f"[{model_name:9s} | {scale}x] Epoch {epoch:3d}/{epochs}  MSE={avg_loss:.6f}", flush=True)

    elapsed = time.perf_counter() - t0
    os.makedirs(MODEL_DIR, exist_ok=True)
    ckpt_path = os.path.join(MODEL_DIR, f"{model_name}_{scale}x.pth")
    with open(ckpt_path, "wb") as f:
        torch.save(model.state_dict(), f)
    print(f"  -> 保存权重: {ckpt_path} ({elapsed:.1f}s)", flush=True)
    return {
        "model": model_name,
        "scale": scale,
        "epochs": epochs,
        "batch_size": batch_size,
        "steps_per_epoch": steps_per_epoch,
        "train_seconds": round(elapsed, 2),
        "final_loss": round(epoch_losses[-1], 7),
        "epoch_losses": epoch_losses,
    }


def main():
    parser = argparse.ArgumentParser(description="训练图像/视频超分辨率模型")
    parser.add_argument("--models", nargs="+", default=["srcnn", "res_srcnn", "espcn"])
    parser.add_argument("--scales", nargs="+", type=int, default=[2, 4])
    parser.add_argument("--epochs", type=int, default=160)
    parser.add_argument("--batch-size", type=int, default=64)
    parser.add_argument("--steps-per-epoch", type=int, default=80)
    parser.add_argument("--lr", type=float, default=1e-3)
    args = parser.parse_args()

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    if device.type == "cuda":
        torch.backends.cudnn.benchmark = True
    print(f"训练设备: {device}" + (f" ({torch.cuda.get_device_name(0)})" if device.type == "cuda" else ""))

    os.makedirs(METRICS_DIR, exist_ok=True)
    out_json = os.path.join(METRICS_DIR, "loss_history.json")
    if os.path.exists(out_json):
        with open(out_json, "r", encoding="utf-8") as f:
            history = json.load(f)
    else:
        history = {}

    for scale in args.scales:
        for m in args.models:
            key = f"{m}_{scale}x"
            history[key] = train_one(
                model_name=m,
                scale=scale,
                epochs=args.epochs,
                batch_size=args.batch_size,
                steps_per_epoch=args.steps_per_epoch,
                lr=args.lr,
                device=device,
            )
            with open(out_json, "w", encoding="utf-8") as f:
                json.dump(history, f, ensure_ascii=False, indent=2)

    print(f"训练完成，Loss 曲线记录已写入: {out_json}")


if __name__ == "__main__":
    main()
