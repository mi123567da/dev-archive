# -*- coding: utf-8 -*-
"""
公共图像/视频处理与客观质量评估工具模块。
支持中文路径安全读写、BT.601 YCbCr 色彩空间转换、图像退化与插值、PSNR/SSIM/TCE 指标计算。
"""
import os
import shutil
import subprocess
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter


def _find_tool(name):
    """优先从系统 PATH 查找完整可执行文件路径，避免命中 Python 运行时目录下的精简版工具。"""
    found = shutil.which(name, path=os.environ.get("PATH", ""))
    return found if found else name

_RESAMPLING = getattr(Image, "Resampling", Image)
INTERP_MODES = {
    "nearest": _RESAMPLING.NEAREST,
    "bilinear": _RESAMPLING.BILINEAR,
    "bicubic": _RESAMPLING.BICUBIC,
    "box": _RESAMPLING.BOX,
}


def imread_rgb(path):
    """安全读取任意路径（含中文）图像，返回 uint8 RGB 数组 (H, W, 3)。"""
    with Image.open(path) as im:
        return np.array(im.convert("RGB"), dtype=np.uint8)


def imwrite_rgb(path, img_rgb):
    """安全保存 uint8 RGB 数组到任意路径（含中文）。"""
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    arr = np.clip(img_rgb, 0, 255).astype(np.uint8)
    Image.fromarray(arr, mode="RGB").save(path)


def rgb_to_ycbcr(img_rgb):
    """将 uint8 RGB (H, W, 3) 转换为 float32 YCbCr (H, W, 3)，范围 [0, 255]。"""
    rgb = img_rgb.astype(np.float32)
    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    y = 0.299 * r + 0.587 * g + 0.114 * b
    cb = -0.168736 * r - 0.331264 * g + 0.5 * b + 128.0
    cr = 0.5 * r - 0.418688 * g - 0.081312 * b + 128.0
    return np.stack([y, cb, cr], axis=-1)


def ycbcr_to_rgb(ycbcr):
    """将 float32 YCbCr (H, W, 3) 转换回 uint8 RGB (H, W, 3)。"""
    y = ycbcr[:, :, 0]
    cb = ycbcr[:, :, 1] - 128.0
    cr = ycbcr[:, :, 2] - 128.0
    r = y + 1.402 * cr
    g = y - 0.344136 * cb - 0.714136 * cr
    b = y + 1.772 * cb
    rgb = np.stack([r, g, b], axis=-1)
    return np.clip(np.round(rgb), 0, 255).astype(np.uint8)


def area_downsample(img_rgb, scale):
    """使用精确区域平均（Area）下采样构造低分辨率图像。"""
    h, w = img_rgb.shape[:2]
    h_crop = h - (h % scale)
    w_crop = w - (w % scale)
    cropped = img_rgb[:h_crop, :w_crop]
    nh, nw = h_crop // scale, w_crop // scale
    small = cropped.reshape(nh, scale, nw, scale, -1).mean(axis=(1, 3))
    return np.clip(np.round(small), 0, 255).astype(np.uint8)


def resize_rgb(img_rgb, size_wh, method="bicubic"):
    """使用指定插值算法将 RGB 图像缩放到目标尺寸 (width, height)。"""
    mode = INTERP_MODES[method]
    im = Image.fromarray(np.clip(img_rgb, 0, 255).astype(np.uint8), mode="RGB")
    return np.array(im.resize(size_wh, resample=mode), dtype=np.uint8)


def make_lr_pair(hr_rgb, scale, interp="bicubic"):
    """返回 (hr_aligned, lr_small, lr_upscaled)。"""
    h, w = hr_rgb.shape[:2]
    h_aligned = h - (h % scale)
    w_aligned = w - (w % scale)
    hr = hr_rgb[:h_aligned, :w_aligned]
    lr_small = area_downsample(hr, scale)
    lr_up = resize_rgb(lr_small, (w_aligned, h_aligned), method=interp)
    return hr, lr_small, lr_up


def calc_psnr(pred_y, gt_y, border=0):
    """计算单通道或灰度图像的峰值信噪比 PSNR (dB)。"""
    a = pred_y.astype(np.float64)
    b = gt_y.astype(np.float64)
    if border > 0:
        a = a[border:-border, border:-border]
        b = b[border:-border, border:-border]
    mse = np.mean((a - b) ** 2)
    if mse <= 1e-12:
        return 100.0
    return float(10.0 * np.log10((255.0 ** 2) / mse))


def calc_ssim(pred_y, gt_y, border=0):
    """基于 11x11 高斯滑窗（sigma=1.5）计算单通道结构相似性 SSIM。"""
    img1 = pred_y.astype(np.float64)
    img2 = gt_y.astype(np.float64)
    if border > 0:
        img1 = img1[border:-border, border:-border]
        img2 = img2[border:-border, border:-border]
    c1 = (0.01 * 255.0) ** 2
    c2 = (0.03 * 255.0) ** 2
    mu1 = gaussian_filter(img1, sigma=1.5, truncate=3.5)
    mu2 = gaussian_filter(img2, sigma=1.5, truncate=3.5)
    mu1_sq = mu1 * mu1
    mu2_sq = mu2 * mu2
    mu1_mu2 = mu1 * mu2
    sigma1_sq = np.maximum(gaussian_filter(img1 * img1, sigma=1.5, truncate=3.5) - mu1_sq, 0.0)
    sigma2_sq = np.maximum(gaussian_filter(img2 * img2, sigma=1.5, truncate=3.5) - mu2_sq, 0.0)
    sigma12 = gaussian_filter(img1 * img2, sigma=1.5, truncate=3.5) - mu1_mu2
    num = (2.0 * mu1_mu2 + c1) * (2.0 * sigma12 + c2)
    den = (mu1_sq + mu2_sq + c1) * (sigma1_sq + sigma2_sq + c2)
    return float(np.mean(num / den))


def count_parameters(model):
    """统计模型可训练参数量。"""
    return int(sum(p.numel() for p in model.parameters() if p.requires_grad))


def encode_mp4_ffmpeg(frames_rgb, out_path, fps=24):
    """调用 ffmpeg 将 RGB 帧序列编码为 H.264 (yuv420p) MP4 视频。"""
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    h, w = frames_rgb[0].shape[:2]
    ffmpeg_exe = _find_tool("ffmpeg")
    cmd = [
        ffmpeg_exe, "-y",
        "-f", "rawvideo",
        "-vcodec", "rawvideo",
        "-pix_fmt", "rgb24",
        "-s", f"{w}x{h}",
        "-r", str(fps),
        "-i", "-",
        "-c:v", "libx264",
        "-pix_fmt", "yuv420p",
        "-crf", "16",
        "-preset", "medium",
        "-movflags", "+faststart",
        out_path,
    ]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    raw = b"".join(np.clip(f, 0, 255).astype(np.uint8).tobytes() for f in frames_rgb)
    _, err = proc.communicate(input=raw)
    if proc.returncode != 0:
        raise RuntimeError(f"ffmpeg 编码失败 ({out_path}): {err.decode('utf-8', errors='ignore')}")


def decode_mp4_ffmpeg(video_path):
    """调用 ffmpeg 读取 MP4 视频为 RGB 帧列表，同时返回 (frames, fps, width, height)。"""
    ffprobe_exe = _find_tool("ffprobe")
    ffmpeg_exe = _find_tool("ffmpeg")
    probe = subprocess.check_output([
        ffprobe_exe, "-v", "error",
        "-select_streams", "v:0",
        "-show_entries", "stream=width,height,r_frame_rate",
        "-of", "csv=p=0",
        video_path,
    ], text=True).strip()
    w_s, h_s, fps_s = probe.split(",")
    w, h = int(w_s), int(h_s)
    if "/" in fps_s:
        num, den = fps_s.split("/")
        fps = float(num) / max(float(den), 1.0)
    else:
        fps = float(fps_s)
    cmd = [
        ffmpeg_exe, "-v", "error",
        "-i", video_path,
        "-f", "rawvideo",
        "-pix_fmt", "rgb24",
        "-",
    ]
    raw = subprocess.check_output(cmd)
    frame_bytes = w * h * 3
    n_frames = len(raw) // frame_bytes
    frames = [
        np.frombuffer(raw[i * frame_bytes:(i + 1) * frame_bytes], dtype=np.uint8).reshape(h, w, 3).copy()
        for i in range(n_frames)
    ]
    return frames, fps, w, h
