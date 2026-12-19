# -*- coding: utf-8 -*-
"""离线音频变声：输入音频 → RVC 变声 + 内置机架后处理 → 输出 wav（可拖进度条听）"""
import argparse
import json
import os
import sys
import time

NOW = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, NOW)
os.chdir(NOW)

import numpy as np
import soundfile as sf
import torch
import torch.nn.functional as F
import librosa

from configs.config import Config
from infer import rtrvc as rvc_for_realtime
from infer.hubert import extract_hubert_features
from tools.realtime_postfx import RealtimePostFXChain

PRESET_CHOICES = ["natural_chat", "gaming_ultra_low_latency", "broadcast_clear", "bypass"]


def load_model_presets():
    p = os.path.join(NOW, "configs", "model_presets.json")
    if os.path.exists(p):
        return json.load(open(p, encoding="utf-8")).get("presets", {})
    return {}


def resolve_model(name_or_path, presets):
    if name_or_path.lower().endswith(".pth") and os.path.exists(name_or_path):
        return name_or_path, "", 0.3
    meta = presets.get(name_or_path)
    if meta is None:
        for k, v in presets.items():
            if name_or_path.lower() in k.lower():
                meta = v
                break
    if meta is None:
        raise SystemExit("未知模型: %s 可选: %s" % (name_or_path, list(presets)))
    return meta["pth_path"], meta.get("index_path", ""), float(meta.get("index_rate", 0.0))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("input", help="输入音频文件 (wav/mp3/flac/m4a)")
    ap.add_argument("--model", default="voice2", help="模型预设名或.pth路径")
    ap.add_argument("--pitch", type=float, default=None)
    ap.add_argument("--formant", type=float, default=0.0)
    ap.add_argument("--index-rate", type=float, default=None)
    ap.add_argument("--f0method", default="fcpe", choices=["fcpe", "rmvpe", "pm"])
    ap.add_argument("--postfx", default="natural_chat", choices=PRESET_CHOICES)
    ap.add_argument("--out", default=None)
    args = ap.parse_args()

    presets = load_model_presets()
    pth, idx, idx_rate = resolve_model(args.model, presets)
    if args.pitch is None:
        args.pitch = float(presets.get(args.model, {}).get("pitch", 12.0))
    if args.index_rate is not None:
        idx_rate = args.index_rate
    if not idx:
        idx_rate = 0.0
    out = args.out or os.path.splitext(args.input)[0] + "_变声.wav"

    t0 = time.time()
    print("[1/5] 加载模型 %s (pitch=%g, f0=%s)" % (os.path.basename(pth), args.pitch, args.f0method))
    # 官方 Config.__init__ 会 parse_args() 抢命令行参数，调用时临时清空
    _argv = sys.argv
    sys.argv = [_argv[0]]
    try:
        cfg = Config()
    finally:
        sys.argv = _argv
    rvc = rvc_for_realtime.RVC(int(args.pitch), float(args.formant), pth, idx, idx_rate, cfg, None)
    sr = rvc.tgt_sr
    print("[2/5] 读入音频 %s" % args.input)
    audio, _ = librosa.load(args.input, sr=sr, mono=True)
    audio = audio.astype(np.float32)
    dur = len(audio) / sr
    print("      %.1f 秒 @ %d Hz" % (dur, sr))
    audio_t = torch.from_numpy(audio).to(cfg.device)
    if sr != 16000:
        from torchaudio.transforms import Resample
        audio16 = Resample(sr, 16000, dtype=torch.float32).to(cfg.device)(audio_t)
    else:
        audio16 = audio_t

    print("[3/5] 特征提取 + 音高 + 索引检索")
    with torch.no_grad():
        feats = (audio16.half() if cfg.is_half else audio16.float()).view(1, -1)
        padding_mask = torch.BoolTensor(feats.shape).to(cfg.device).fill_(False)
        feats = extract_hubert_features(rvc.model, feats, rvc.version, padding_mask=padding_mask)
        feats = torch.cat((feats, feats[:, -1:, :]), 1)
        if hasattr(rvc, "index") and rvc.index_rate != 0:
            npy = feats[0].cpu().numpy().astype("float32")
            score, ix = rvc.index.search(npy, k=8)
            if (ix >= 0).all():
                weight = np.square(1 / score)
                weight /= weight.sum(axis=1, keepdims=True)
                npy = np.sum(rvc.big_npy[ix] * np.expand_dims(weight, axis=2), axis=1)
                if cfg.is_half:
                    npy = npy.astype("float16")
                feats[0] = torch.from_numpy(npy).unsqueeze(0).to(cfg.device) * rvc.index_rate + (1 - rvc.index_rate) * feats[0]
            else:
                print("      索引无效，跳过检索")
        p_len = audio16.shape[0] // 160
        feats = F.interpolate(feats.permute(0, 2, 1), scale_factor=2).permute(0, 2, 1)[:, :p_len, :]
        pitch, pitchf = rvc.get_f0(audio16, int(args.pitch), args.f0method)
        def _fit(x, dtype):
            x = x[:p_len]
            if x.shape[0] < p_len:
                pad = torch.full((p_len - x.shape[0],), x[-1] if x.numel() else 0, dtype=dtype)
                x = torch.cat([x, pad])
            return x
        pitch = _fit(pitch, torch.long)
        pitchf = _fit(pitchf, torch.float32)
        pitch = pitch[None].to(cfg.device).long()
        pitchf = pitchf[None].to(cfg.device).float()
        sid = torch.LongTensor([0]).to(cfg.device)
        p_len_t = torch.LongTensor([p_len]).to(cfg.device)
        print("[4/5] 模型合成")
        infered = rvc.net_g.infer(feats, p_len_t, pitch, pitchf, sid)[0].squeeze()
        infered = infered.float().cpu().numpy()

    print("[5/5] 机架后处理 + 写出")
    if args.postfx != "bypass":
        fx = RealtimePostFXChain(os.path.join(NOW, "configs"))
        fx.configure(args.postfx, sr, True)
        infered = fx.process(infered)
        print("      机架: %s (额外延迟 %.2fms)" % (fx.last_status.encode('ascii','replace').decode(), fx.reported_latency_ms))
    peak = float(np.max(np.abs(infered))) if infered.size else 0.0
    if peak > 0.98:
        infered = infered * (0.98 / peak)
    sf.write(out, infered, sr, subtype="PCM_16")
    print("完成: %s (%.1fs, 峰值 %.1f dBFS, 总耗时 %.1fs)" % (out, dur, 20 * np.log10(max(peak, 1e-9)), time.time() - t0))


if __name__ == "__main__":
    main()
