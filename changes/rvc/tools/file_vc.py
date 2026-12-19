"""
离线音频文件变声模块（全句长窗无缝推理 + 动态自适应曲线 + 专业棚录混响版）
功能：
  1. 支持 wav / flac / mp3 / ogg / m4a / aac / wma / mp4 等常见音频输入
  2. 采用 14 秒长窗 + 1.5 秒余弦重叠相加无缝 RVC 推理，彻底消除短块 SOLA 相位抖动，唱歌长音极度顺滑
  3. 同步复用主界面的原声修音、唱歌混音（VerbSuite/BREVERB2+FatCat）、动态自适应曲线与音色/音调参数
  4. 自动将原声副本（<原名>_原声<原扩展名>）与带参数标注的变声 WAV 统一保存到输出目录并防覆盖
"""

import hashlib
import math
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path
from typing import Callable, Dict, Optional, Tuple

import librosa
import numpy as np
import scipy.signal as sig
import soundfile as sf
import torch
import torch.nn.functional as F
import torchaudio.transforms as tat
from pedalboard import Compressor, Gain, HighpassFilter, PeakFilter, Pedalboard

from configs.config import Config
from infer import rtrvc as rvc_for_realtime
from infer.hubert import extract_hubert_features
from tools.dynamic_curve import DynamicVocalCurve
from tools.realtime_postfx import RealtimePostFXChain, SoftNoiseGate
from tools.realtime_prefx import RealtimePreFXChain
from tools.realtime_singmix import RealtimeSingMixChain
from tools.speech_filter import SpeechFilter


PREFX_SHORT_TAGS: Dict[str, str] = {
    "clear_natural": "Clear修音",
    "rx11_low_latency": "RX11修音",
    "clear_deep_dry": "Clear干声",
    "dsp_only": "DSP修音",
    "sing_gentle": "唱歌保真",
}


def _sanitize_filename(name: str) -> str:
    cleaned = re.sub(r'[<>:"/\\|?*\x00-\x1f]+', "_", name).strip().strip(".")
    return cleaned or "audio"


def format_pitch_tag(pitch: float) -> str:
    val = float(pitch)
    if abs(val - round(val)) < 1e-3:
        iv = int(round(val))
        return f"+{iv}" if iv > 0 else str(iv)
    return f"+{val:g}" if val > 0 else f"{val:g}"


def _file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def _unique_path(directory: Path, stem: str, suffix: str) -> Path:
    candidate = directory / f"{stem}{suffix}"
    if not candidate.exists():
        return candidate
    idx = 2
    while True:
        candidate = directory / f"{stem}_{idx}{suffix}"
        if not candidate.exists():
            return candidate
        idx += 1


def build_converted_filename(
    input_path: str,
    voice_label: str,
    pitch: float,
    formant: float = 0.0,
    prefx_enabled: bool = True,
    prefx_preset: str = "clear_natural",
    sing_mix_enabled: bool = False,
    sing_mix_preset: str = "sing_studio_natural",
    dynamic_curve_enabled: bool = False,
    dynamic_curve_mode: str = "sing_silky",
) -> str:
    src = Path(input_path)
    stem = _sanitize_filename(src.stem)
    if stem.endswith("_原声"):
        stem = stem[:-3] or stem
    voice_tag = _sanitize_filename(voice_label or "RVC").replace(" ", "")
    prefx_tag = PREFX_SHORT_TAGS.get(prefx_preset, "修音") if prefx_enabled else "未修音"
    pitch_tag = format_pitch_tag(pitch)
    parts = [stem, voice_tag, prefx_tag]
    if sing_mix_enabled:
        parts.append(RealtimeSingMixChain.get_file_tag(sing_mix_preset))
    if dynamic_curve_enabled:
        parts.append(DynamicVocalCurve.get_file_tag(dynamic_curve_mode))
    if abs(float(formant)) >= 1e-3:
        parts.append(f"F{float(formant):+.2g}")
    parts.append(f"{pitch_tag}变声")
    return "_".join(parts) + ".wav"


def copy_original_to_output(input_path: str, output_dir: str) -> Tuple[Path, bool]:
    """将输入原声复制到输出目录并标注 _原声；若已有完全相同文件则复用不重复复制。"""
    src = Path(input_path).resolve()
    out_dir = Path(output_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    stem = _sanitize_filename(src.stem)
    base_stem = stem if stem.endswith("_原声") else f"{stem}_原声"
    ext = src.suffix or ".wav"
    target = out_dir / f"{base_stem}{ext}"

    if target.exists():
        try:
            if os.path.samefile(src, target):
                return target, False
        except OSError:
            pass
        if target.stat().st_size == src.stat().st_size and _file_sha256(target) == _file_sha256(src):
            return target, False
        target = _unique_path(out_dir, base_stem, ext)

    shutil.copy2(src, target)
    return target, True


def load_audio_mono(input_path: str, target_sr: int = 48000) -> np.ndarray:
    """读取常见音频文件并统一重采样到 target_sr 单声道 float32。"""
    try:
        audio, sr = sf.read(input_path, dtype="float32", always_2d=False)
        if audio.ndim > 1:
            audio = audio.mean(axis=1)
        audio = np.asarray(audio, dtype=np.float32)
        if sr != target_sr:
            g = math.gcd(int(sr), int(target_sr))
            audio = sig.resample_poly(audio, target_sr // g, sr // g).astype(np.float32)
        return audio
    except Exception as sf_exc:
        ffmpeg = shutil.which("ffmpeg")
        if not ffmpeg:
            raise RuntimeError(f"无法读取音频文件（soundfile 失败且未找到 ffmpeg）：{sf_exc}") from sf_exc
        flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        proc = subprocess.run(
            [
                ffmpeg,
                "-v",
                "error",
                "-i",
                str(input_path),
                "-ac",
                "1",
                "-ar",
                str(target_sr),
                "-f",
                "f32le",
                "-",
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            creationflags=flags,
            check=False,
        )
        if proc.returncode != 0 or not proc.stdout:
            err = proc.stderr.decode("utf-8", errors="ignore").strip()
            raise RuntimeError(f"ffmpeg 解码失败：{err or sf_exc}") from sf_exc
        return np.frombuffer(proc.stdout, dtype=np.float32).copy()


def convert_audio_file(
    input_path: str,
    output_dir: str,
    params: dict,
    config_dir: str,
    progress_cb: Optional[Callable[[int, str], None]] = None,
) -> dict:
    """执行全句长窗无缝离线音频变声，自动同步当前 GUI 全部参数。"""
    t0 = time.perf_counter()

    def report(pct: int, msg: str) -> None:
        if progress_cb is not None:
            progress_cb(pct, msg)

    report(2, "准备输出目录与原声副本...")
    orig_copy, copied = copy_original_to_output(input_path, output_dir)

    voice_label = params.get("voice_label", "RVC")
    pitch = float(params.get("pitch", 12.0))
    formant = float(params.get("formant", 0.0))
    prefx_enabled = bool(params.get("prefx_enabled", True))
    prefx_preset = str(params.get("prefx_preset", "clear_natural"))
    sing_mix_enabled = bool(params.get("sing_mix_enabled", False))
    sing_mix_preset = str(params.get("sing_mix_preset", "sing_studio_natural"))
    dynamic_curve_enabled = bool(params.get("dynamic_curve_enabled", True))
    dynamic_curve_mode = str(params.get("dynamic_curve_mode", "sing_silky"))

    out_name = build_converted_filename(
        input_path=input_path,
        voice_label=voice_label,
        pitch=pitch,
        formant=formant,
        prefx_enabled=prefx_enabled,
        prefx_preset=prefx_preset,
        sing_mix_enabled=sing_mix_enabled,
        sing_mix_preset=sing_mix_preset,
        dynamic_curve_enabled=dynamic_curve_enabled,
        dynamic_curve_mode=dynamic_curve_mode,
    )
    out_path = _unique_path(Path(output_dir).resolve(), Path(out_name).stem, ".wav")

    sr = 48000
    block_frame = 5760
    report(6, "读取输入音频...")
    mono = load_audio_mono(input_path, target_sr=sr)
    if mono.size == 0:
        raise ValueError("输入音频为空，无法转换。")
    orig_len = mono.shape[0]
    dur_sec = orig_len / float(sr)

    rms_mix_rate = float(params.get("rms_mix_rate", 0.35))
    threhold = float(params.get("threhold", -49.0))
    f0method = str(params.get("f0method", "rmvpe"))
    voice_only = bool(params.get("voice_only", True))
    postfx_enabled = bool(params.get("postfx_enabled", True))
    postfx_preset = str(params.get("postfx_preset", "voice_voice3"))

    # 1) 原声预处理（唱歌模式自动使用不吃泛音的轻量保真前级）
    report(12, "执行原声修音..." if prefx_enabled else "执行原版输入预处理...")
    if prefx_enabled:
        eff_prefx = "sing_gentle" if (sing_mix_enabled and prefx_preset in ("clear_natural", "clear_deep_dry")) else prefx_preset
        prefx = RealtimePreFXChain()
        prefx.configure(eff_prefx, sr, enabled=True)
        lat_samples = int(round(prefx.reported_latency_ms * sr / 1000.0))
        padded = np.pad(mono, (0, lat_samples + block_frame))
        pre_chunks = []
        for off in range(0, len(padded), block_frame):
            seg = padded[off : off + block_frame]
            if len(seg) < block_frame:
                seg = np.pad(seg, (0, block_frame - len(seg)))
            pre_chunks.append(prefx.process(seg))
        pre_all = np.concatenate(pre_chunks)
        work = pre_all[lat_samples : lat_samples + orig_len].astype(np.float32, copy=False)
    else:
        in_board = Pedalboard([
            HighpassFilter(cutoff_frequency_hz=62),
            PeakFilter(cutoff_frequency_hz=305, gain_db=-1.6, q=0.9),
            PeakFilter(cutoff_frequency_hz=1850, gain_db=1.3, q=0.85),
            Compressor(threshold_db=-21, ratio=1.8, attack_ms=12, release_ms=110),
            Gain(gain_db=4.0),
        ])
        work = in_board.process(mono.reshape(1, -1), sample_rate=float(sr), reset=True).reshape(-1).astype(np.float32)

    if voice_only and not sing_mix_enabled:
        report(18, "人声检测过滤...")
        sf_vad = SpeechFilter(sr)
        vad_chunks = []
        for off in range(0, len(work), block_frame):
            vad_chunks.append(sf_vad.process(work[off : off + block_frame]))
        work = np.concatenate(vad_chunks)[:orig_len].astype(np.float32, copy=False)

    # 唱歌模式使用长保持柔顺气口/点击门，说话模式使用设定阈值软门
    if sing_mix_enabled:
        gate = SoftNoiseGate(sr, threshold_db=-43.0, floor_gain=0.02, attack_ms=8.0, hold_ms=220.0, release_ms=260.0)
        work = gate.process(work)
    elif threhold > -60:
        gate = SoftNoiseGate(sr, threshold_db=threhold, hold_ms=85, release_ms=150, floor_gain=0.10)
        work = gate.process(work)

    # 2) 全句长窗无缝 RVC 推理（14s 窗 + 1.5s 余弦淡化，消除短块 SOLA 相位抖动）
    report(24, f"加载 {voice_label} 模型...")
    _argv = sys.argv
    sys.argv = [_argv[0]]
    try:
        cfg = Config()
    finally:
        sys.argv = _argv

    rvc = None
    try:
        rvc = rvc_for_realtime.RVC(
            key=pitch,
            formant=formant,
            pth_path=params["pth_path"],
            index_path=params.get("index_path", ""),
            index_rate=float(params.get("index_rate", 0.0)),
            config=cfg,
            last_rvc=None,
        )
        res_in = tat.Resample(orig_freq=sr, new_freq=16000, dtype=torch.float32).to(cfg.device)
        res_out = (
            tat.Resample(orig_freq=rvc.tgt_sr, new_freq=sr, dtype=torch.float32).to(cfg.device)
            if rvc.tgt_sr != sr
            else None
        )

        win = int(14.0 * sr)
        ov = int(1.5 * sr)
        step = win - ov
        n = len(work)
        acc = np.zeros(n + sr, dtype=np.float64)
        wsum = np.zeros(n + sr, dtype=np.float64)
        factor = pow(2.0, formant / 12.0)
        total_wins = max(1, math.ceil(max(0, n - ov) / float(step)))

        report(30, f"全句无缝变声 ({voice_label} {format_pitch_tag(pitch)})...")
        pos = 0
        w_idx = 0
        while pos < n:
            end = min(n, pos + win)
            seg = work[pos:end]
            seg_len = len(seg)
            pad_n = (480 - (seg_len % 480)) % 480
            if pad_n:
                seg = np.pad(seg, (0, pad_n))

            with torch.no_grad():
                wav_t = torch.from_numpy(seg).to(cfg.device)
                wav16 = res_in(wav_t)
                feats = (wav16.half() if cfg.is_half else wav16.float()).view(1, -1)
                pmask = torch.BoolTensor(feats.shape).to(cfg.device).fill_(False)
                feats = extract_hubert_features(rvc.model, feats, rvc.version, padding_mask=pmask)
                feats = torch.cat((feats, feats[:, -1:, :]), 1)
                if hasattr(rvc, "index") and rvc.index_rate != 0:
                    npy = feats[0].cpu().numpy().astype("float32")
                    score, ix = rvc.index.search(npy, k=8)
                    vm = (ix >= 0).all(axis=1)
                    if vm.any():
                        vs = np.maximum(score[vm], 1e-6)
                        wt = np.square(1.0 / vs)
                        wt /= wt.sum(axis=1, keepdims=True)
                        bl = np.sum(rvc.big_npy[ix[vm]] * np.expand_dims(wt, axis=2), axis=1)
                        out_npy = npy.copy()
                        out_npy[vm] = bl * rvc.index_rate + (1.0 - rvc.index_rate) * npy[vm]
                        if cfg.is_half:
                            out_npy = out_npy.astype("float16")
                        feats[0] = torch.from_numpy(out_npy).to(cfg.device)

                p_len = wav16.shape[0] // 160
                feats = F.interpolate(feats.permute(0, 2, 1), scale_factor=2).permute(0, 2, 1)[:, :p_len, :]
                p_c, p_f = rvc.get_f0(wav16, pitch - formant, f0method)

                def _fit(x, dt):
                    x = x[:p_len]
                    if x.shape[0] < p_len:
                        fill = x[-1] if x.numel() else 0
                        x = torch.cat([x, torch.full((p_len - x.shape[0],), fill, dtype=dt, device=x.device)])
                    return x

                p_c = _fit(p_c, torch.long)[None].to(cfg.device).long()
                p_f = (_fit(p_f, torch.float32) * factor)[None].to(cfg.device).float()
                sid = torch.LongTensor([0]).to(cfg.device)
                pl_t = torch.LongTensor([p_len]).to(cfg.device)
                inf = rvc.net_g.infer(feats, pl_t, p_c, p_f, sid)[0].squeeze().float()
                if res_out is not None:
                    inf = res_out(inf)
                inf = inf[:seg_len]

                if rms_mix_rate < 1.0:
                    zc = sr // 100
                    r1 = librosa.feature.rms(y=seg[: len(inf)], frame_length=4 * zc, hop_length=zc)
                    r1 = F.interpolate(
                        torch.from_numpy(r1).to(cfg.device).unsqueeze(0),
                        size=len(inf) + 1,
                        mode="linear",
                        align_corners=True,
                    )[0, 0, :-1]
                    r2 = librosa.feature.rms(y=inf.cpu().numpy(), frame_length=4 * zc, hop_length=zc)
                    r2 = F.interpolate(
                        torch.from_numpy(r2).to(cfg.device).unsqueeze(0),
                        size=len(inf) + 1,
                        mode="linear",
                        align_corners=True,
                    )[0, 0, :-1]
                    r2 = torch.max(r2, torch.zeros_like(r2) + 5e-3)
                    inf = inf * torch.pow(torch.clamp(r1 / r2, 0.0, 3.0), 1.0 - rms_mix_rate)
                out_seg = inf.cpu().numpy().astype(np.float64)

            w = np.ones(len(out_seg), dtype=np.float64)
            fade = min(ov, len(out_seg) // 2)
            if pos > 0 and fade > 0:
                w[:fade] = 0.5 * (1.0 - np.cos(np.pi * np.linspace(0.0, 1.0, fade)))
            if end < n and fade > 0:
                w[-fade:] = 0.5 * (1.0 + np.cos(np.pi * np.linspace(0.0, 1.0, fade)))
            acc[pos : pos + len(out_seg)] += out_seg * w
            wsum[pos : pos + len(out_seg)] += w

            w_idx += 1
            pct = 30 + int(52 * min(1.0, w_idx / float(total_wins)))
            report(pct, f"全句无缝变声 {min(99, int(100 * w_idx / total_wins))}%...")
            if end >= n:
                break
            pos += step

        sig_out = (acc[:n] / np.maximum(wsum[:n], 1e-8)).astype(np.float32)

        # 3) 动态自适应曲线（在混响前抚平尖刺/浑浊/齿音，让混响尾音也更纯净）
        if dynamic_curve_enabled:
            report(85, "应用动态自适应人声曲线...")
            dc = DynamicVocalCurve()
            dc.configure(dynamic_curve_mode, sr, enabled=True)
            dc_chunks = []
            for off in range(0, len(sig_out), block_frame):
                dc_chunks.append(dc.process(sig_out[off : off + block_frame]))
            sig_out = np.concatenate(dc_chunks)[: len(sig_out)].astype(np.float32, copy=False)

        # 4) 单级后处理或专业唱歌混音（VerbSuite/BREVERB2 + FatCat + T-De-Esser 2）
        if sing_mix_enabled:
            report(91, "应用专业唱歌混音...")
            sing_mix = RealtimeSingMixChain()
            sing_mix.configure(sing_mix_preset, sr, enabled=True)
            extra_tail = int(sr * 1.1)
            padded_out = np.pad(sig_out, (0, extra_tail))
            mix_chunks = []
            for off in range(0, len(padded_out), block_frame):
                seg = padded_out[off : off + block_frame]
                if len(seg) < block_frame:
                    seg = np.pad(seg, (0, block_frame - len(seg)))
                mix_chunks.append(sing_mix.process(seg))
            sig_out = np.concatenate(mix_chunks)[: len(sig_out) + extra_tail]
        elif postfx_enabled:
            report(91, "应用语音后处理...")
            postfx = RealtimePostFXChain(config_dir)
            postfx.configure(postfx_preset, sr, enabled=True)
            pf_chunks = []
            for off in range(0, len(sig_out), block_frame):
                pf_chunks.append(postfx.process(sig_out[off : off + block_frame]))
            sig_out = np.concatenate(pf_chunks)[: len(sig_out)]

        report(96, "保存变声成品...")
        peak = float(np.max(np.abs(sig_out))) if sig_out.size else 0.0
        if peak > 0.94:
            sig_out = sig_out * (0.94 / peak)
        sf.write(str(out_path), np.clip(sig_out, -0.95, 0.95), sr, subtype="PCM_16")
    finally:
        if rvc is not None:
            del rvc
        if torch.cuda.is_available():
            torch.cuda.empty_cache()

    elapsed = time.perf_counter() - t0
    report(100, f"转换完成 ({elapsed:.1f}s)")
    return {
        "original_path": str(orig_copy),
        "original_copied": copied,
        "converted_path": str(out_path),
        "duration_sec": round(dur_sec, 2),
        "elapsed_sec": round(elapsed, 2),
    }
