import os
import sys
import math
from pathlib import Path

import numpy as np
import pandas as pd
import soundfile as sf
import matplotlib.pyplot as plt
from scipy import signal


DEFAULT_AUDIO_PATH = r"./samples/input.flac"


def dbfs(x: float) -> float:
    x = max(float(x), 1e-12)
    return 20.0 * math.log10(x)


def safe_db_power(x: float) -> float:
    x = max(float(x), 1e-20)
    return 10.0 * math.log10(x)


def load_audio(path: str):
    audio, sr = sf.read(path, always_2d=True)
    audio = audio.astype(np.float32)

    # 转单声道用于分析
    mono = audio.mean(axis=1)

    # 防止异常超出
    mono = np.nan_to_num(mono)
    return audio, mono, sr


def trim_silence(mono: np.ndarray, sr: int, threshold_db_below_peak: float = 45.0):
    frame = int(sr * 0.03)
    hop = int(sr * 0.01)

    if len(mono) < frame:
        return mono

    rms_list = []
    starts = []

    for start in range(0, len(mono) - frame, hop):
        chunk = mono[start:start + frame]
        rms = np.sqrt(np.mean(chunk ** 2) + 1e-12)
        rms_list.append(rms)
        starts.append(start)

    rms_arr = np.array(rms_list)
    if len(rms_arr) == 0:
        return mono

    peak_rms = np.max(rms_arr)
    threshold = peak_rms * (10 ** (-threshold_db_below_peak / 20.0))

    active = rms_arr > threshold
    if not np.any(active):
        return mono

    first = starts[np.argmax(active)]
    last_index = len(active) - 1 - np.argmax(active[::-1])
    last = starts[last_index] + frame

    first = max(0, first - int(sr * 0.1))
    last = min(len(mono), last + int(sr * 0.1))

    return mono[first:last]


def stft_analysis(mono: np.ndarray, sr: int):
    nperseg = 4096
    noverlap = 3072

    if len(mono) < nperseg:
        nperseg = 2048
        noverlap = 1536

    freqs, times, zxx = signal.stft(
        mono,
        fs=sr,
        window="hann",
        nperseg=nperseg,
        noverlap=noverlap,
        boundary=None,
        padded=False,
    )

    mag = np.abs(zxx) + 1e-12
    power = mag ** 2

    mean_mag = np.mean(mag, axis=1)
    mean_power = np.mean(power, axis=1)

    # 相对频谱，最大点为 0 dB
    spectrum_db = 20 * np.log10(mean_mag / np.max(mean_mag))

    # 平滑一下，方便找峰
    win = 21 if len(spectrum_db) >= 21 else max(5, len(spectrum_db) // 2 * 2 + 1)
    if win % 2 == 0:
        win += 1

    if len(spectrum_db) >= win:
        smooth_db = signal.savgol_filter(spectrum_db, window_length=win, polyorder=3)
    else:
        smooth_db = spectrum_db.copy()

    return freqs, times, mag, power, mean_power, spectrum_db, smooth_db


def band_energy(freqs: np.ndarray, mean_power: np.ndarray):
    bands = [
        ("20-80 低频轰鸣/震动", 20, 80),
        ("80-150 低频厚度/近讲", 80, 150),
        ("150-250 厚度/胸腔", 150, 250),
        ("250-400 闷/压喉/含糊", 250, 400),
        ("400-800 盒子感/鼻音下部", 400, 800),
        ("800-1500 鼻音/塑料感", 800, 1500),
        ("1500-3000 咬字/存在感", 1500, 3000),
        ("3000-6000 清晰度/刺耳", 3000, 6000),
        ("6000-9000 齿音/金属感", 6000, 9000),
        ("9000-14000 空气感/底噪", 9000, 14000),
        ("14000-20000 超高频/噪声", 14000, 20000),
    ]

    valid = (freqs >= 20) & (freqs <= 20000)
    total_power = np.sum(mean_power[valid]) + 1e-20

    rows = []
    for name, lo, hi in bands:
        mask = (freqs >= lo) & (freqs < hi)
        p = np.sum(mean_power[mask]) + 1e-20
        rows.append({
            "band": name,
            "low_hz": lo,
            "high_hz": hi,
            "energy_percent": p / total_power * 100,
            "energy_db_relative_total": safe_db_power(p / total_power),
        })

    return pd.DataFrame(rows)


def find_spectrum_peaks(freqs: np.ndarray, smooth_db: np.ndarray):
    mask = (freqs >= 60) & (freqs <= 10000)
    f = freqs[mask]
    y = smooth_db[mask]

    if len(f) < 10:
        return pd.DataFrame(columns=["freq_hz", "relative_db", "prominence_db"])

    # 找相对突出的峰
    peaks, props = signal.find_peaks(y, prominence=2.0, distance=8)

    rows = []
    for i, peak_idx in enumerate(peaks):
        rows.append({
            "freq_hz": float(f[peak_idx]),
            "relative_db": float(y[peak_idx]),
            "prominence_db": float(props["prominences"][i]),
        })

    df = pd.DataFrame(rows)
    if df.empty:
        return df

    # 优先看突兀程度和高度
    df = df.sort_values(["prominence_db", "relative_db"], ascending=False).head(12)
    return df.reset_index(drop=True)


def make_recommendations(band_df: pd.DataFrame, peak_df: pd.DataFrame):
    recs = []

    def band_percent(name_contains):
        row = band_df[band_df["band"].str.contains(name_contains, regex=False)]
        if row.empty:
            return 0.0
        return float(row.iloc[0]["energy_percent"])

    low_20_80 = band_percent("20-80")
    low_80_150 = band_percent("80-150")
    mud_250_400 = band_percent("250-400")
    box_400_800 = band_percent("400-800")
    nasal_800_1500 = band_percent("800-1500")
    clarity_3_6 = band_percent("3000-6000")
    sibilance_6_9 = band_percent("6000-9000")

    if low_20_80 > 3.0:
        recs.append("Low Cut 建议：100 Hz，12 dB/oct；如果仍轰，推到 110 Hz；如果变薄，退到 90 Hz。")

    if low_80_150 > 6.0:
        recs.append("80-150 Hz 偏厚：可以在 120 Hz 附近动态削 -2 到 -4 dB，Q 3。")

    if mud_250_400 > 10.0:
        recs.append("250-400 Hz 偏重：这是闷、压喉、含糊的主要来源。建议 280 Hz，-4 到 -6 dB，Q 2.0。")

    if box_400_800 > 14.0:
        recs.append("400-800 Hz 偏重：建议 550 Hz，-1.5 到 -3 dB，Q 2.0，减盒子感。")

    if nasal_800_1500 > 12.0:
        recs.append("800-1500 Hz 偏重：建议 800 Hz 或 1 kHz 附近 -1.5 到 -3 dB，Q 2.5，减鼻音/塑料感。")

    if clarity_3_6 < 10.0:
        recs.append("3-6 kHz 清晰度可能偏少：可以 3.2 kHz +0.5 到 +1 dB，Q 1.0。不要加太多。")

    if sibilance_6_9 > 8.0:
        recs.append("6-9 kHz 齿音/金属感可能偏多：建议 6.5-7 kHz 动态压 -2 到 -4 dB，Q 4。")

    # 根据峰值补充建议
    if not peak_df.empty:
        for _, row in peak_df.head(6).iterrows():
            hz = float(row["freq_hz"])
            prom = float(row["prominence_db"])

            if prom < 3:
                continue

            if 200 <= hz <= 400:
                recs.append(f"检测到 {hz:.0f} Hz 附近有明显峰：优先削这里，建议 -3 到 -6 dB，Q 2-3。")
            elif 500 <= hz <= 900:
                recs.append(f"检测到 {hz:.0f} Hz 附近有峰：可能是盒子感/鼻音，建议 -1.5 到 -3 dB，Q 2-3。")
            elif 900 <= hz <= 1800:
                recs.append(f"检测到 {hz:.0f} Hz 附近有峰：可能是塑料感/顶喉，建议小削 -1 到 -2 dB。")
            elif 5000 <= hz <= 8000:
                recs.append(f"检测到 {hz:.0f} Hz 附近有峰：可能是齿音/金属感，建议动态压 -2 到 -4 dB。")

    if not recs:
        recs.append("频谱没有特别夸张的问题。建议先确认监听路径和插件是否真正生效，再做 EQ。")

    # 去重，保持顺序
    unique = []
    for r in recs:
        if r not in unique:
            unique.append(r)

    return unique


def plot_outputs(out_dir, mono, sr, freqs, times, mag, spectrum_db, smooth_db, band_df):
    out_dir = Path(out_dir)

    # 1. 波形
    t = np.arange(len(mono)) / sr
    plt.figure(figsize=(14, 4))
    plt.plot(t, mono, linewidth=0.8)
    plt.title("Waveform")
    plt.xlabel("Time (s)")
    plt.ylabel("Amplitude")
    plt.tight_layout()
    plt.savefig(out_dir / "01_waveform.png", dpi=160)
    plt.close()

    # 2. 平均频谱
    plt.figure(figsize=(14, 6))
    plt.semilogx(freqs, spectrum_db, linewidth=1.0, label="Average spectrum")
    plt.semilogx(freqs, smooth_db, linewidth=1.5, label="Smoothed")
    plt.xlim(20, min(20000, sr / 2))
    plt.ylim(-80, 3)
    plt.grid(True, which="both", linestyle="--", linewidth=0.5)
    plt.title("Average Spectrum, max = 0 dB")
    plt.xlabel("Frequency (Hz)")
    plt.ylabel("Relative level (dB)")
    plt.legend()
    plt.tight_layout()
    plt.savefig(out_dir / "02_average_spectrum.png", dpi=160)
    plt.close()

    # 3. 频谱图
    spec_db = 20 * np.log10(mag / np.max(mag))
    plt.figure(figsize=(14, 6))
    plt.pcolormesh(times, freqs, spec_db, shading="gouraud", vmin=-80, vmax=0)
    plt.yscale("log")
    plt.ylim(50, min(16000, sr / 2))
    plt.title("Spectrogram")
    plt.xlabel("Time (s)")
    plt.ylabel("Frequency (Hz)")
    plt.colorbar(label="dB")
    plt.tight_layout()
    plt.savefig(out_dir / "03_spectrogram.png", dpi=160)
    plt.close()

    # 4. 频段能量柱状图
    plt.figure(figsize=(14, 5))
    labels = band_df["band"].tolist()
    values = band_df["energy_percent"].tolist()
    plt.bar(range(len(values)), values)
    plt.xticks(range(len(values)), labels, rotation=45, ha="right")
    plt.title("Band Energy Percentage")
    plt.ylabel("Energy Percent (%)")
    plt.tight_layout()
    plt.savefig(out_dir / "04_band_energy.png", dpi=160)
    plt.close()


def analyze_audio(path: str):
    path = Path(path)
    if not path.exists():
        raise FileNotFoundError(f"找不到音频文件：{path}")

    out_dir = path.parent / f"{path.stem}_analysis"
    out_dir.mkdir(parents=True, exist_ok=True)

    audio, mono, sr = load_audio(str(path))
    duration = len(mono) / sr
    channels = audio.shape[1]

    mono_trimmed = trim_silence(mono, sr)

    peak = float(np.max(np.abs(mono_trimmed)) + 1e-12)
    rms = float(np.sqrt(np.mean(mono_trimmed ** 2) + 1e-12))
    crest = dbfs(peak / rms)
    clipped = int(np.sum(np.abs(mono_trimmed) >= 0.999))

    freqs, times, mag, power, mean_power, spectrum_db, smooth_db = stft_analysis(mono_trimmed, sr)
    band_df = band_energy(freqs, mean_power)
    peak_df = find_spectrum_peaks(freqs, smooth_db)
    recs = make_recommendations(band_df, peak_df)

    band_csv = out_dir / "band_energy.csv"
    peak_csv = out_dir / "spectrum_peaks.csv"
    report_txt = out_dir / "report.txt"

    band_df.to_csv(band_csv, index=False, encoding="utf-8-sig")
    peak_df.to_csv(peak_csv, index=False, encoding="utf-8-sig")

    plot_outputs(out_dir, mono_trimmed, sr, freqs, times, mag, spectrum_db, smooth_db, band_df)

    with open(report_txt, "w", encoding="utf-8") as f:
        f.write("RVC 音频分析报告\n")
        f.write("=" * 60 + "\n\n")

        f.write(f"文件路径：{path}\n")
        f.write(f"采样率：{sr} Hz\n")
        f.write(f"声道数：{channels}\n")
        f.write(f"总时长：{duration:.2f} 秒\n")
        f.write(f"分析有效时长：{len(mono_trimmed) / sr:.2f} 秒\n\n")

        f.write("音量信息\n")
        f.write("-" * 60 + "\n")
        f.write(f"Peak：{dbfs(peak):.2f} dBFS\n")
        f.write(f"RMS：{dbfs(rms):.2f} dBFS\n")
        f.write(f"Crest Factor：{crest:.2f} dB\n")
        f.write(f"疑似削波采样点：{clipped}\n\n")

        if dbfs(peak) > -1:
            f.write("提示：峰值接近 0 dBFS，后续插件可能更容易爆。建议总线留 3-6 dB 余量。\n\n")
        elif dbfs(peak) < -12:
            f.write("提示：整体峰值偏低，可能需要提高轨道音量或导出音量，但不要归一化后再分析 EQ。\n\n")

        f.write("频段能量\n")
        f.write("-" * 60 + "\n")
        f.write(band_df.to_string(index=False))
        f.write("\n\n")

        f.write("主要频谱峰值\n")
        f.write("-" * 60 + "\n")
        if peak_df.empty:
            f.write("没有检测到特别明显的局部峰值。\n")
        else:
            f.write(peak_df.to_string(index=False))
        f.write("\n\n")

        f.write("建议调法\n")
        f.write("-" * 60 + "\n")
        for i, rec in enumerate(recs, 1):
            f.write(f"{i}. {rec}\n")

        f.write("\n建议验证方法\n")
        f.write("-" * 60 + "\n")
        f.write("1. 先把 Pro-Q 输出 Gain 拉到 -24 dB，确认你听到的确实是 Pro-Q 后的声音。\n")
        f.write("2. 再对比无 EQ / 有 EQ 两个导出文件。\n")
        f.write("3. 如果频谱变化明显但听感没变化，优先检查监听路径是否还有 RVC 直出。\n")

    print("\n分析完成。输出目录：")
    print(out_dir)
    print("\n主要文件：")
    print(report_txt)
    print(band_csv)
    print(peak_csv)
    print(out_dir / "01_waveform.png")
    print(out_dir / "02_average_spectrum.png")
    print(out_dir / "03_spectrogram.png")
    print(out_dir / "04_band_energy.png")


def resolve_audio_path():
    # 1. 如果命令行手动传了路径，就优先用手动路径
    if len(sys.argv) >= 2:
        p = Path(sys.argv[1].strip('"'))
        if p.exists():
            return str(p)
        raise FileNotFoundError(f"你传入的音频路径不存在：{p}")

    # 2. 没传路径，就在脚本所在目录和当前目录自动找音频
    audio_exts = {".flac", ".wav", ".mp3", ".m4a", ".ogg", ".aiff", ".aif"}
    search_dirs = [Path.cwd(), Path(__file__).parent]

    candidates = []
    for folder in search_dirs:
        if folder.exists():
            for p in folder.iterdir():
                if p.is_file() and p.suffix.lower() in audio_exts:
                    candidates.append(p)

    # 去重
    candidates = list({p.resolve(): p for p in candidates}.values())

    if not candidates:
        print("当前目录没有找到音频文件。")
        print("当前目录是：", Path.cwd())
        print("当前目录文件列表：")
        for p in Path.cwd().iterdir():
            print(" -", repr(p.name))
        raise FileNotFoundError("没有找到 .flac / .wav / .mp3 / .m4a / .ogg 音频文件")

    # 优先选名字里带“变声”的文件，否则选最新的音频文件
    named = [p for p in candidates if "变声" in p.stem]
    if named:
        candidates = named

    selected = max(candidates, key=lambda p: p.stat().st_mtime)

    print("自动选择音频文件：")
    print(selected)
    print()
    print("同目录找到的音频候选：")
    for p in sorted(candidates, key=lambda x: x.stat().st_mtime, reverse=True):
        print(" -", p)

    return str(selected)


if __name__ == "__main__":
    audio_path = resolve_audio_path()
    analyze_audio(audio_path)