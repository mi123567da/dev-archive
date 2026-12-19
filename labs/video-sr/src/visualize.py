# -*- coding: utf-8 -*-
"""
实验结果与系统原理可视化脚本（300 DPI 学术图表）：
  1) fig2_1_arch_compare.png    三种超分网络结构与上采样范式对比图
  2) fig3_1_pipeline.png        视频超分辨率重建系统总体流程图
  3) fig4_1_loss_curves.png     2x 与 4x 训练 MSE Loss 收敛曲线对比
  4) fig4_2_image_metrics.png   图像超分 2x/4x 平均 PSNR 与 SSIM 分组柱状图
  5) fig4_3_speed_accuracy.png  推理速度 (FPS) 与精度 (PSNR) 权衡气泡图
  6) fig4_4_video_frame_curve.png 视频 96 帧逐帧 PSNR/SSIM 时序稳定性曲线
"""
import json
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.patches as patches
import numpy as np

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
METRICS_DIR = os.path.join(BASE, "results", "metrics")
FIG_DIR = os.path.join(BASE, "results", "figures")

plt.rcParams["font.sans-serif"] = ["Microsoft YaHei", "SimHei", "DejaVu Sans"]
plt.rcParams["axes.unicode_minus"] = False

COLORS = {
    "nearest": "#a0aec0",
    "bilinear": "#718096",
    "bicubic": "#4a5568",
    "srcnn": "#2b6cb0",
    "espcn": "#2f855a",
    "res_srcnn": "#c53030",
}


def _draw_box(ax, x, y, w, h, text, fc="#ebf8ff", ec="#2b6cb0", tc="#1a202c", fs=8.8, bold=False):
    box = patches.FancyBboxPatch(
        (x, y), w, h,
        boxstyle="round,pad=0.02,rounding_size=0.06",
        facecolor=fc, edgecolor=ec, linewidth=1.4,
    )
    ax.add_patch(box)
    ax.text(x + w / 2, y + h / 2, text, ha="center", va="center",
            fontsize=fs, color=tc, fontweight="bold" if bold else "normal")


def _draw_arrow(ax, x1, y1, x2, y2, color="#4a5568"):
    ax.annotate("", xy=(x2, y2), xytext=(x1, y1),
                arrowprops=dict(arrowstyle="-|>", color=color, lw=1.4, shrinkA=2, shrinkB=2))


def plot_arch_compare():
    fig, ax = plt.subplots(figsize=(11.5, 4.6), dpi=300)
    ax.set_xlim(0, 12.2)
    ax.set_ylim(0, 5.2)
    ax.axis("off")

    # Row 1: SRCNN
    ax.text(0.15, 4.35, "SRCNN\n(预上采样)", fontsize=9.5, fontweight="bold", va="center", color="#2b6cb0")
    _draw_box(ax, 1.4, 3.95, 1.5, 0.8, "LR 输入\n(Y 通道)", fc="#edf2f7", ec="#718096")
    _draw_arrow(ax, 2.95, 4.35, 3.35, 4.35)
    _draw_box(ax, 3.4, 3.95, 1.6, 0.8, "Bicubic\n预上采样", fc="#e2e8f0", ec="#4a5568")
    _draw_arrow(ax, 5.05, 4.35, 5.45, 4.35)
    _draw_box(ax, 5.5, 3.95, 1.7, 0.8, "Conv1 9×9\n64ch + ReLU", fc="#ebf8ff", ec="#2b6cb0")
    _draw_arrow(ax, 7.25, 4.35, 7.65, 4.35)
    _draw_box(ax, 7.7, 3.95, 1.7, 0.8, "Conv2 1×1\n32ch + ReLU", fc="#ebf8ff", ec="#2b6cb0")
    _draw_arrow(ax, 9.45, 4.35, 9.85, 4.35)
    _draw_box(ax, 9.9, 3.95, 1.9, 0.8, "Conv3 5×5 → HR\n(1ch 重建)", fc="#bee3f8", ec="#2b6cb0", bold=True)

    # Row 2: Res-SRCNN
    ax.text(0.15, 2.6, "Res-SRCNN\n(残差改进)", fontsize=9.5, fontweight="bold", va="center", color="#c53030")
    _draw_box(ax, 1.4, 2.2, 1.5, 0.8, "LR 输入\n+ Bicubic", fc="#edf2f7", ec="#718096")
    _draw_arrow(ax, 2.95, 2.6, 3.35, 2.6)
    _draw_box(ax, 3.4, 2.2, 1.6, 0.8, "Head 3×3\n64ch + ReLU", fc="#fff5f5", ec="#c53030")
    _draw_arrow(ax, 5.05, 2.6, 5.45, 2.6)
    _draw_box(ax, 5.5, 2.2, 2.1, 0.8, "2× ResBlock\n(3×3 Conv + Skip)", fc="#fed7d7", ec="#c53030")
    _draw_arrow(ax, 7.65, 2.6, 8.05, 2.6)
    _draw_box(ax, 8.1, 2.2, 1.6, 0.8, "Tail 1×1→5×5\n高频残差", fc="#fff5f5", ec="#c53030")
    _draw_arrow(ax, 9.75, 2.6, 10.15, 2.6)
    _draw_box(ax, 10.2, 2.2, 1.6, 0.8, "逐像素相加\n→ HR 输出", fc="#feb2b2", ec="#c53030", bold=True)
    # Global skip line
    ax.plot([2.15, 2.15, 11.0, 11.0], [3.02, 3.35, 3.35, 3.04], color="#c53030", ls="--", lw=1.2)
    ax.text(6.6, 3.42, "全局恒等跳跃连接 (Global Residual Skip)", fontsize=8, color="#c53030", ha="center")

    # Row 3: ESPCN
    ax.text(0.15, 0.85, "ESPCN\n(后上采样)", fontsize=9.5, fontweight="bold", va="center", color="#2f855a")
    _draw_box(ax, 1.4, 0.45, 1.6, 0.8, "原始低清 LR\n(低维空间)", fc="#edf2f7", ec="#718096")
    _draw_arrow(ax, 3.05, 0.85, 3.45, 0.85)
    _draw_box(ax, 3.5, 0.45, 1.8, 0.8, "Conv 5×5 (64ch)\n+ Conv 3×3 (32ch)", fc="#f0fff4", ec="#2f855a")
    _draw_arrow(ax, 5.35, 0.85, 5.75, 0.85)
    _draw_box(ax, 5.8, 0.45, 1.8, 0.8, "Conv 3×3\n输出 r² 通道特征", fc="#f0fff4", ec="#2f855a")
    _draw_arrow(ax, 7.65, 0.85, 8.05, 0.85)
    _draw_box(ax, 8.1, 0.45, 1.8, 0.8, "PixelShuffle (r×)\n亚像素重排", fc="#c6f6d5", ec="#2f855a", bold=True)
    _draw_arrow(ax, 9.95, 0.85, 10.35, 0.85)
    _draw_box(ax, 10.4, 0.45, 1.4, 0.8, "+ Bicubic\n→ HR 输出", fc="#9ae6b4", ec="#2f855a", bold=True)

    ax.set_title("三种深度学习超分辨率网络结构与上采样范式对比", fontsize=12, fontweight="bold", pad=8)
    fig.tight_layout()
    fig.savefig(os.path.join(FIG_DIR, "fig2_1_arch_compare.png"), dpi=300)
    plt.close(fig)


def plot_pipeline():
    fig, ax = plt.subplots(figsize=(11.5, 3.5), dpi=300)
    ax.set_xlim(0, 12.2)
    ax.set_ylim(0, 3.6)
    ax.axis("off")

    _draw_box(ax, 0.25, 1.3, 2.0, 1.2, "① 数据与退化构建\nArea 下采样 (2×/4×)\n8× 几何增强裁剪", fc="#edf2f7", ec="#4a5568", bold=True)
    _draw_arrow(ax, 2.3, 1.9, 2.75, 1.9)
    _draw_box(ax, 2.8, 1.3, 2.1, 1.2, "② 多模型 GPU 训练\nSRCNN / Res-SRCNN\nESPCN (MSE + 余弦退火)", fc="#ebf8ff", ec="#2b6cb0", bold=True)
    _draw_arrow(ax, 4.95, 1.9, 5.4, 1.9)
    _draw_box(ax, 5.45, 1.3, 2.2, 1.2, "③ 色彩空间分离重建\nRGB / YCbCr 互转\nY 通道网络超分 + 色度插值", fc="#fff5f5", ec="#c53030", bold=True)
    _draw_arrow(ax, 7.7, 1.9, 8.15, 1.9)
    _draw_box(ax, 8.2, 1.3, 2.2, 1.2, "④ 视频时序融合与封装\n运动自适应滤波防闪烁\nFFmpeg H.264 合成", fc="#f0fff4", ec="#2f855a", bold=True)
    _draw_arrow(ax, 10.45, 1.9, 10.8, 1.9)
    _draw_box(ax, 10.85, 1.3, 1.15, 1.2, "客观评测\nPSNR/SSIM\nTCE / FPS", fc="#fefcbf", ec="#b7791f", bold=True)

    ax.text(6.1, 0.45, "端到端链路统一兼容静态图像超分（2×/4×）与连续视频流超分辨率增强",
            ha="center", va="center", fontsize=9.5, color="#4a5568")
    ax.set_title("基于深度学习的视频超分辨率重建系统总体工作流程", fontsize=12, fontweight="bold", pad=6)
    fig.tight_layout()
    fig.savefig(os.path.join(FIG_DIR, "fig3_1_pipeline.png"), dpi=300)
    plt.close(fig)


def plot_loss_curves():
    with open(os.path.join(METRICS_DIR, "loss_history.json"), encoding="utf-8") as f:
        hist = json.load(f)

    fig, axes = plt.subplots(1, 2, figsize=(11.2, 4.3), dpi=300)
    for ax, scale in zip(axes, (2, 4)):
        for m, label in [("srcnn", "SRCNN"), ("espcn", "ESPCN"), ("res_srcnn", "Res-SRCNN")]:
            losses = hist[f"{m}_{scale}x"]["epoch_losses"]
            epochs = np.arange(1, len(losses) + 1)
            ax.plot(epochs, losses, label=f"{label} (末轮 {losses[-1]:.5f})",
                    color=COLORS[m], linewidth=1.8)
        ax.set_yscale("log")
        ax.set_xlabel("训练轮次 (Epoch)", fontsize=10)
        ax.set_ylabel("MSE Loss (对数坐标)", fontsize=10)
        ax.set_title(f"{scale}× 超分辨率训练收敛曲线", fontsize=11, fontweight="bold")
        ax.grid(True, which="both", linestyle="--", alpha=0.35)
        ax.legend(fontsize=8.5, loc="upper right")

    fig.suptitle("不同超分辨率网络在 2× 与 4× 任务下的训练收敛对比", fontsize=12, fontweight="bold", y=0.99)
    fig.tight_layout()
    fig.savefig(os.path.join(FIG_DIR, "fig4_1_loss_curves.png"), dpi=300)
    plt.close(fig)


def plot_image_metrics():
    with open(os.path.join(METRICS_DIR, "image_metrics_avg.json"), encoding="utf-8") as f:
        avg = json.load(f)

    methods = ["nearest", "bilinear", "bicubic", "srcnn", "espcn", "res_srcnn"]
    labels = ["Nearest", "Bilinear", "Bicubic", "SRCNN", "ESPCN", "Res-SRCNN"]
    x = np.arange(len(methods))
    w = 0.36

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(11.8, 4.6), dpi=300)

    p2 = [avg["2x"][m]["psnr"] for m in methods]
    p4 = [avg["4x"][m]["psnr"] for m in methods]
    b1 = ax1.bar(x - w / 2, p2, w, label="2× 超分", color="#2b6cb0", edgecolor="#1a365d", linewidth=0.6)
    b2 = ax1.bar(x + w / 2, p4, w, label="4× 超分", color="#ed8936", edgecolor="#7b341e", linewidth=0.6)
    for bar in list(b1) + list(b2):
        h = bar.get_height()
        ax1.text(bar.get_x() + bar.get_width() / 2, h + 0.25, f"{h:.2f}",
                 ha="center", va="bottom", fontsize=7.6)
    ax1.set_xticks(x)
    ax1.set_xticklabels(labels, rotation=15, fontsize=9)
    ax1.set_ylabel("平均 PSNR (dB)", fontsize=10)
    ax1.set_title("2× / 4× 平均 PSNR 对比", fontsize=11, fontweight="bold")
    ax1.set_ylim(20, max(p2) + 3.2)
    ax1.grid(axis="y", linestyle="--", alpha=0.35)
    ax1.legend(fontsize=9)

    s2 = [avg["2x"][m]["ssim"] for m in methods]
    s4 = [avg["4x"][m]["ssim"] for m in methods]
    b3 = ax2.bar(x - w / 2, s2, w, label="2× 超分", color="#2f855a", edgecolor="#1c4532", linewidth=0.6)
    b4 = ax2.bar(x + w / 2, s4, w, label="4× 超分", color="#319795", edgecolor="#234e52", linewidth=0.6)
    for bar in list(b3) + list(b4):
        h = bar.get_height()
        ax2.text(bar.get_x() + bar.get_width() / 2, h + 0.006, f"{h:.4f}",
                 ha="center", va="bottom", fontsize=7.2)
    ax2.set_xticks(x)
    ax2.set_xticklabels(labels, rotation=15, fontsize=9)
    ax2.set_ylabel("平均 SSIM", fontsize=10)
    ax2.set_title("2× / 4× 平均 SSIM 对比", fontsize=11, fontweight="bold")
    ax2.set_ylim(min(s4) - 0.05, 1.01)
    ax2.grid(axis="y", linestyle="--", alpha=0.35)
    ax2.legend(fontsize=9)

    fig.suptitle("图像超分辨率测试集客观评价指标对比（传统插值 vs 深度学习方法）", fontsize=12, fontweight="bold", y=0.99)
    fig.tight_layout()
    fig.savefig(os.path.join(FIG_DIR, "fig4_2_image_metrics.png"), dpi=300)
    plt.close(fig)


def plot_speed_accuracy():
    with open(os.path.join(METRICS_DIR, "model_benchmark.json"), encoding="utf-8") as f:
        bench = json.load(f)
    with open(os.path.join(METRICS_DIR, "image_metrics_avg.json"), encoding="utf-8") as f:
        avg = json.load(f)

    fig, axes = plt.subplots(1, 2, figsize=(11.2, 4.4), dpi=300)
    for ax, scale in zip(axes, (2, 4)):
        sub = [b for b in bench if b["scale"] == scale]
        for b in sub:
            m = b["model"]
            psnr = avg[f"{scale}x"][m]["psnr"]
            fps = b["fps"]
            params_k = b["params"] / 1000.0
            size = max(120, params_k * 8.0)
            ax.scatter(fps, psnr, s=size, color=COLORS[m], alpha=0.85, edgecolors="black", linewidths=1.0)
            offset_y = -0.18 if m == "srcnn" else 0.12
            ax.annotate(
                f"{b['display_name']}\n({params_k:.1f}K 参数, {fps:.0f} FPS)",
                xy=(fps, psnr),
                xytext=(0, 14 if m != "srcnn" else -26),
                textcoords="offset points",
                ha="center",
                fontsize=8.2,
                fontweight="bold",
                color=COLORS[m],
            )
        ax.axhline(avg[f"{scale}x"]["bicubic"]["psnr"], color="#718096", ls="--", lw=1.2, label="Bicubic 基线")
        ax.set_xlabel("GPU 推理吞吐帧率 (FPS，512×320 输出)", fontsize=9.5)
        ax.set_ylabel("平均 PSNR (dB)", fontsize=9.5)
        ax.set_title(f"{scale}× 模型速度-精度-参数量权衡", fontsize=11, fontweight="bold")
        ax.grid(True, linestyle="--", alpha=0.35)
        ax.margins(x=0.22, y=0.25)
        ax.legend(loc="lower right", fontsize=8.5)

    fig.suptitle("不同超分辨率模型的推理效率与重建精度权衡分析（气泡面积映射参数量）", fontsize=12, fontweight="bold", y=0.99)
    fig.tight_layout()
    fig.savefig(os.path.join(FIG_DIR, "fig4_3_speed_accuracy.png"), dpi=300)
    plt.close(fig)


def plot_video_frame_curve():
    with open(os.path.join(METRICS_DIR, "video_metrics.json"), encoding="utf-8") as f:
        vd = json.load(f)

    n = vd["video_info"]["frames"]
    frames = np.arange(n)
    p_map = vd["per_frame_psnr"]
    s_map = vd["per_frame_ssim"]
    summ = vd["summary"]

    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(11.2, 6.4), dpi=300, sharex=True)
    series = [
        ("bicubic", "Bicubic 2x", "#4a5568", "--"),
        ("srcnn", "SRCNN 2x", "#2b6cb0", "-"),
        ("espcn", "ESPCN 2x", "#2f855a", "-."),
        ("res_srcnn_temporal", "Res-SRCNN 2x + 时序融合", "#c53030", "-"),
    ]
    for k, label, col, ls in series:
        ax1.plot(frames, p_map[k], label=f"{label} (均值 {summ[k]['avg_psnr']:.2f} dB)", color=col, linestyle=ls, lw=1.6)
        ax2.plot(frames, s_map[k], label=f"{label} (均值 {summ[k]['avg_ssim']:.4f})", color=col, linestyle=ls, lw=1.6)

    for ax in (ax1, ax2):
        ax.axvline(32, color="#a0aec0", ls=":", lw=1.2)
        ax.axvline(64, color="#a0aec0", ls=":", lw=1.2)
        ax.grid(True, linestyle="--", alpha=0.35)
        ax.legend(loc="lower right", fontsize=8.2, ncol=2)

    ax1.set_ylabel("帧 PSNR (dB)", fontsize=10)
    ax1.set_title("96 帧连续演示视频逐帧客观质量变化曲线", fontsize=11.5, fontweight="bold")
    ax1.text(15, ax1.get_ylim()[1] - 0.8, "片段1：城市建筑推近", ha="center", fontsize=8.5, color="#4a5568")
    ax1.text(48, ax1.get_ylim()[1] - 0.8, "片段2：自然细节平移", ha="center", fontsize=8.5, color="#4a5568")
    ax1.text(80, ax1.get_ylim()[1] - 0.8, "片段3：山景纵深拉近", ha="center", fontsize=8.5, color="#4a5568")

    ax2.set_ylabel("帧 SSIM", fontsize=10)
    ax2.set_xlabel("视频帧序号 (Frame Index, 24 fps)", fontsize=10)

    fig.tight_layout()
    fig.savefig(os.path.join(FIG_DIR, "fig4_4_video_frame_curve.png"), dpi=300)
    plt.close(fig)


def main():
    os.makedirs(FIG_DIR, exist_ok=True)
    plot_arch_compare()
    plot_pipeline()
    plot_loss_curves()
    plot_image_metrics()
    plot_speed_accuracy()
    plot_video_frame_curve()
    print(f"全部可视化图表已生成至: {FIG_DIR}")


if __name__ == "__main__":
    main()
