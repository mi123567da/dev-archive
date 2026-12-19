"""
内置实时原声预处理（修音）链
基于对 DGM20 麦克风录音的声学诊断设计：
  - 解决 3.0-3.25 kHz 窄带沙哑尖刺、100-400 Hz 近讲闷声、1.0-2.25 kHz 中频凹陷与宿舍房间短混响尾音
  - 支持主界面一键开关与热切换 4 档预设（含 Supertone Clear / iZotope RX 11 / 纯 DSP 零依赖）
  - 所有滤波与包络跨音频块连续保持状态，无块边界爆音；VST3 异常时自动降级纯 DSP，绝不卡死音频回调
"""

import os
import threading
import time
from typing import Dict, List, Optional, Tuple

import numpy as np
import scipy.signal as sig


CLEAR_VST3 = os.path.join(os.environ["ProgramFiles"], r"Common Files\VST3\Clear.vst3")
RX11_VST3 = os.path.join(os.environ["ProgramFiles"], r"Common Files\VST3\iZotope\RX 11 Voice De-noise.vst3")
TDE_VST3 = os.path.join(os.environ["ProgramFiles"], r"Common Files\VST3\T-De-Esser 2.vst3")


PREFX_PRESETS: Dict[str, dict] = {
    "clear_natural": {
        "name": "03 · Clear 去尾音+去沙哑（推荐 · AI去混响）",
        "short": "Clear自然",
        "denoiser": "clear",
        "clear_ambience": -24.0,
        "clear_reverb": -22.0,
        "deharsh_lo": 2700.0,
        "deharsh_hi": 4800.0,
        "deharsh_thr": -35.0,
        "deharsh_max_cut": 4.0,
        "cut_3120": -5.2,
        "cut_low": -2.6,
        "boost_mid": 2.2,
        "air_db": 2.0,
        "comp_thr": -22.0,
        "comp_ratio": 2.0,
        "makeup_db": 0.5,
        "use_tde": True,
        "tde_proc": -20.0,
        "tde_mix": 65.0,
        "use_expander": False,
    },
    "rx11_low_latency": {
        "name": "02 · RX11 极低延迟+去沙哑（1.5ms）",
        "short": "RX11低延迟",
        "denoiser": "rx11",
        "rx11_reduction": 12.0,
        "rx11_threshold": -4.0,
        "deharsh_lo": 2700.0,
        "deharsh_hi": 4800.0,
        "deharsh_thr": -35.0,
        "deharsh_max_cut": 4.2,
        "cut_3120": -5.2,
        "cut_low": -2.8,
        "boost_mid": 2.3,
        "air_db": 1.8,
        "comp_thr": -22.0,
        "comp_ratio": 2.0,
        "makeup_db": 0.5,
        "use_tde": True,
        "tde_proc": -21.0,
        "tde_mix": 70.0,
        "use_expander": True,
        "exp_thr": -39.0,
        "exp_ratio": 2.1,
        "exp_floor": -16.0,
        "exp_release_ms": 95.0,
    },
    "clear_deep_dry": {
        "name": "04 · Clear 深度干声+柔润（棚录感）",
        "short": "Clear深度干声",
        "denoiser": "clear",
        "clear_ambience": -34.0,
        "clear_reverb": -32.0,
        "deharsh_lo": 2600.0,
        "deharsh_hi": 5200.0,
        "deharsh_thr": -36.0,
        "deharsh_max_cut": 5.2,
        "cut_3120": -6.0,
        "cut_low": -2.0,
        "boost_mid": 2.0,
        "air_db": 1.5,
        "comp_thr": -22.5,
        "comp_ratio": 2.1,
        "makeup_db": 0.8,
        "use_tde": True,
        "tde_proc": -22.0,
        "tde_mix": 75.0,
        "use_expander": False,
    },
    "dsp_only": {
        "name": "01 · 纯DSP去沙哑（零VST依赖）",
        "short": "纯DSP",
        "denoiser": "none",
        "deharsh_lo": 2600.0,
        "deharsh_hi": 5200.0,
        "deharsh_thr": -34.0,
        "deharsh_max_cut": 5.5,
        "cut_3120": -5.5,
        "cut_low": -3.0,
        "boost_mid": 2.2,
        "air_db": 1.2,
        "comp_thr": -22.0,
        "comp_ratio": 2.0,
        "makeup_db": 0.5,
        "use_tde": False,
        "use_expander": True,
        "exp_thr": -38.0,
        "exp_ratio": 2.3,
        "exp_floor": -17.0,
        "exp_release_ms": 95.0,
    },
    "sing_gentle": {
        "name": "05 · 唱歌保真修音（RX11轻降噪+去沙哑 · 不吃泛音）",
        "short": "唱歌保真",
        "denoiser": "rx11",
        "rx11_reduction": 8.0,
        "rx11_threshold": -6.0,
        "deharsh_lo": 2800.0,
        "deharsh_hi": 4600.0,
        "deharsh_thr": -30.0,
        "deharsh_max_cut": 3.0,
        "cut_3120": -4.0,
        "cut_low": -2.0,
        "boost_mid": 1.2,
        "air_db": 0.8,
        "comp_thr": -20.0,
        "comp_ratio": 1.6,
        "makeup_db": 0.0,
        "use_tde": False,
        "use_expander": False,
    },
}


class StreamingDynamicDeharsh:
    """跨块连续状态的动态去沙哑滤波器（压制 2.6k-5.2kHz 声带摩擦毛刺）。"""

    def __init__(
        self,
        sr: int,
        lo: float = 2700.0,
        hi: float = 4800.0,
        thr_db: float = -35.0,
        max_cut_db: float = 4.0,
    ) -> None:
        self.sr = max(8000, int(sr))
        nyq = self.sr * 0.49
        hi_clamped = min(hi, nyq)
        lo_clamped = min(lo, hi_clamped * 0.8)
        self._sos = sig.butter(3, [lo_clamped, hi_clamped], btype="bandpass", fs=self.sr, output="sos")
        self._zi = np.zeros((self._sos.shape[0], 2), dtype=np.float64)

        self._a_env = float(np.exp(-1.0 / max(1.0, self.sr * 0.008)))
        self._env_zi = np.zeros(1, dtype=np.float64)

        self._a_sm = float(np.exp(-1.0 / max(1.0, self.sr * 0.025)))
        self._sm_zi = np.array([self._a_sm], dtype=np.float64)  # 初始稳态增益=1.0

        self.thr_db = float(thr_db)
        self.max_cut_db = float(max_cut_db)

    def process(self, mono: np.ndarray) -> np.ndarray:
        if mono.size == 0:
            return mono
        x64 = mono.astype(np.float64, copy=False)
        band, self._zi = sig.sosfilt(self._sos, x64, zi=self._zi)
        power, self._env_zi = sig.lfilter(
            [1.0 - self._a_env], [1.0, -self._a_env], band * band, zi=self._env_zi
        )
        env_db = 10.0 * np.log10(np.maximum(power, 0.0) + 1e-12)
        excess = np.maximum(0.0, env_db - self.thr_db)
        cut_db = np.minimum(self.max_cut_db, excess * 0.65)
        gain_band = np.power(10.0, -cut_db / 20.0)
        sm, self._sm_zi = sig.lfilter(
            [1.0 - self._a_sm], [1.0, -self._a_sm], gain_band, zi=self._sm_zi
        )
        return (x64 - band * (1.0 - sm)).astype(np.float32)


class StreamingSoftExpander:
    """跨块连续状态的平滑下行扩展器（收干房间句尾与轻气声尾音）。"""

    def __init__(
        self,
        sr: int,
        thr_db: float = -39.0,
        ratio: float = 2.1,
        floor_db: float = -16.0,
        attack_ms: float = 6.0,
        release_ms: float = 95.0,
    ) -> None:
        self.sr = max(8000, int(sr))
        self.thr_db = float(thr_db)
        self.ratio = max(1.0, float(ratio))
        self.floor_db = float(floor_db)
        self.hop = max(64, self.sr // 200)  # 5 ms 子块平滑
        self.a_att = float(np.exp(-self.hop / max(1.0, self.sr * attack_ms / 1000.0)))
        self.a_rel = float(np.exp(-self.hop / max(1.0, self.sr * release_ms / 1000.0)))
        self._gain = 1.0

    def process(self, mono: np.ndarray) -> np.ndarray:
        if mono.size == 0:
            return mono
        out = mono.astype(np.float32, copy=True)
        n = out.shape[0]
        idx = 0
        slope = 1.0 - 1.0 / self.ratio
        max_atten = -self.floor_db
        while idx < n:
            end = min(n, idx + self.hop)
            seg = out[idx:end]
            rms = float(np.sqrt(np.mean(seg * seg) + 1e-12))
            env_db = 20.0 * np.log10(rms + 1e-12)
            over = max(0.0, self.thr_db - env_db)
            atten_db = -min(max_atten, over * slope)
            target = float(10.0 ** (atten_db / 20.0))

            start_g = self._gain
            coeff = self.a_att if target > start_g else self.a_rel
            end_g = coeff * start_g + (1.0 - coeff) * target
            if abs(end_g - start_g) > 1e-5:
                seg *= np.linspace(start_g, end_g, end - idx, dtype=np.float32)
            elif abs(end_g - 1.0) > 1e-5:
                seg *= end_g
            self._gain = end_g
            idx = end
        return out


class _BuiltPreFX:
    """不可变快照：构建并预热完毕后原子替换，避免音频回调卡顿。"""

    def __init__(
        self,
        preset_id: str,
        sample_rate: int,
        pre_board,
        deharsh: Optional[StreamingDynamicDeharsh],
        post_board,
        expander: Optional[StreamingSoftExpander],
        reported_latency_ms: float,
        status: str,
    ) -> None:
        self.preset_id = preset_id
        self.sample_rate = sample_rate
        self.pre_board = pre_board
        self.deharsh = deharsh
        self.post_board = post_board
        self.expander = expander
        self.reported_latency_ms = reported_latency_ms
        self.status = status


class RealtimePreFXChain:
    """线程安全的实时原声预处理链，支持热切换预设、即时开关与异常降级。"""

    def __init__(self) -> None:
        self._lock = threading.RLock()
        self.enabled: bool = True
        self.active_preset_id: str = "clear_natural"
        self.sample_rate: int = 48000
        self._chain: Optional[_BuiltPreFX] = None
        self.last_status: str = "未初始化"
        self.last_error: Optional[str] = None
        self.last_process_ms: float = 0.0
        self.reported_latency_ms: float = 0.0

    @staticmethod
    def get_preset_choices() -> List[Tuple[str, str]]:
        return [(pid, meta["name"]) for pid, meta in PREFX_PRESETS.items()]

    @staticmethod
    def get_display_name(preset_id: str) -> str:
        return PREFX_PRESETS.get(preset_id, PREFX_PRESETS["clear_natural"])["name"]

    @staticmethod
    def get_preset_id_by_name(display_name: str) -> str:
        for pid, meta in PREFX_PRESETS.items():
            if meta["name"] == display_name or pid == display_name:
                return pid
        return "clear_natural"

    def _build_chain(self, preset_id: str, sample_rate: int, allow_vst: bool = True) -> _BuiltPreFX:
        import pedalboard as pb

        meta = PREFX_PRESETS.get(preset_id, PREFX_PRESETS["clear_natural"])
        sr = max(8000, int(sample_rate))
        total_lat_samples = 0
        fallback_note = ""

        # 第一段：温和输入电平校准(+4.5dB + 安全防削顶限幅) + 可选 AI 降噪/去尾音 VST3
        pre_plugins = [
            pb.Gain(gain_db=4.5),
            pb.Limiter(threshold_db=-2.0, release_ms=50.0),
        ]
        denoiser = meta.get("denoiser", "none") if allow_vst else "none"
        if denoiser == "clear" and os.path.exists(CLEAR_VST3):
            try:
                clear = pb.load_plugin(CLEAR_VST3)
                clear.ecomode = True
                clear.ambience_gain = float(meta.get("clear_ambience", -24.0))
                clear.voice_reverb_gain = float(meta.get("clear_reverb", -22.0))
                clear.voice_gain = 0.0
                _ = clear.process(np.zeros((1, 1024), dtype=np.float32), sample_rate=float(sr), reset=True)
                total_lat_samples += int(getattr(clear, "reported_latency_samples", 0) or 0)
                pre_plugins.append(clear)
            except Exception as exc:
                self.last_error = f"Clear.vst3 加载失败已降级纯DSP: {exc}"
                fallback_note = " (纯DSP兜底)"
        elif denoiser == "rx11" and os.path.exists(RX11_VST3):
            try:
                rx11 = pb.load_plugin(RX11_VST3)
                rx11.adaptive_mode = True
                rx11.reduction = float(meta.get("rx11_reduction", 12.0))
                rx11.master_threshold = float(meta.get("rx11_threshold", -4.0))
                _ = rx11.process(np.zeros((1, 1024), dtype=np.float32), sample_rate=float(sr), reset=True)
                total_lat_samples += int(getattr(rx11, "reported_latency_samples", 0) or 0)
                pre_plugins.append(rx11)
            except Exception as exc:
                self.last_error = f"RX11 加载失败已降级纯DSP: {exc}"
                fallback_note = " (纯DSP兜底)"
        elif denoiser != "none":
            fallback_note = " (纯DSP兜底)"

        pre_board = pb.Pedalboard(pre_plugins)

        # 第二段：跨块无点击动态去沙哑
        deharsh = StreamingDynamicDeharsh(
            sr=sr,
            lo=float(meta.get("deharsh_lo", 2700.0)),
            hi=float(meta.get("deharsh_hi", 4800.0)),
            thr_db=float(meta.get("deharsh_thr", -35.0)),
            max_cut_db=float(meta.get("deharsh_max_cut", 4.0)),
        )

        # 第三段：精准去沙哑 EQ + 压缩 + 电平对齐 + 可选 T-De-Esser 2 + 安全限幅
        post_plugins = [
            pb.HighpassFilter(cutoff_frequency_hz=76.0),
            pb.PeakFilter(cutoff_frequency_hz=112.0, gain_db=float(meta.get("cut_low", -2.6)), q=1.3),
            pb.PeakFilter(cutoff_frequency_hz=210.0, gain_db=-2.5, q=1.2),
            pb.PeakFilter(cutoff_frequency_hz=360.0, gain_db=-2.2, q=1.4),
            pb.PeakFilter(cutoff_frequency_hz=1350.0, gain_db=float(meta.get("boost_mid", 2.2)), q=0.85),
            pb.PeakFilter(cutoff_frequency_hz=3120.0, gain_db=float(meta.get("cut_3120", -5.2)), q=2.5),
            pb.PeakFilter(cutoff_frequency_hz=3900.0, gain_db=-1.8, q=1.7),
            pb.HighShelfFilter(cutoff_frequency_hz=9200.0, gain_db=float(meta.get("air_db", 2.0)), q=0.7),
            pb.Compressor(
                threshold_db=float(meta.get("comp_thr", -24.0)),
                ratio=float(meta.get("comp_ratio", 2.4)),
                attack_ms=12.0,
                release_ms=110.0,
            ),
            pb.Gain(gain_db=float(meta.get("makeup_db", 2.5))),
        ]

        if allow_vst and meta.get("use_tde", False) and os.path.exists(TDE_VST3):
            try:
                tde = pb.load_plugin(TDE_VST3)
                tde.processing_db = float(meta.get("tde_proc", -20.0))
                tde.mix = float(meta.get("tde_mix", 65.0))
                _ = tde.process(np.zeros((1, 512), dtype=np.float32), sample_rate=float(sr), reset=True)
                total_lat_samples += int(getattr(tde, "reported_latency_samples", 0) or 0)
                post_plugins.append(tde)
            except Exception as exc:
                self.last_error = f"T-De-Esser 2 加载失败已跳过: {exc}"

        post_plugins.append(pb.Limiter(threshold_db=-1.8, release_ms=60.0))
        post_board = pb.Pedalboard(post_plugins)

        expander = None
        if meta.get("use_expander", False) or fallback_note:
            expander = StreamingSoftExpander(
                sr=sr,
                thr_db=float(meta.get("exp_thr", -39.0)),
                ratio=float(meta.get("exp_ratio", 2.1)),
                floor_db=float(meta.get("exp_floor", -16.0)),
                release_ms=float(meta.get("exp_release_ms", 95.0)),
            )

        # 整链预热 1 块，避免首块抖动
        warm = np.zeros((1, 5760), dtype=np.float32)
        w1 = pre_board.process(warm, sample_rate=float(sr), reset=False).reshape(-1)
        w2 = deharsh.process(w1)
        _ = post_board.process(w2.reshape(1, -1), sample_rate=float(sr), reset=False)

        lat_ms = round(total_lat_samples * 1000.0 / float(sr), 1)
        status = f"{meta['short']} · +{lat_ms:.1f}ms{fallback_note}"
        return _BuiltPreFX(
            preset_id=preset_id,
            sample_rate=sr,
            pre_board=pre_board,
            deharsh=deharsh,
            post_board=post_board,
            expander=expander,
            reported_latency_ms=lat_ms,
            status=status,
        )

    def configure(self, preset_id: str, sample_rate: int, enabled: bool = True) -> None:
        if preset_id not in PREFX_PRESETS:
            preset_id = "clear_natural"
        sr = max(8000, int(sample_rate))
        if not enabled:
            with self._lock:
                self.enabled = False
                self.active_preset_id = preset_id
                self.sample_rate = sr
                self.reported_latency_ms = 0.0
                self.last_status = "已关闭（原版预处理）"
                self.last_process_ms = 0.0
            return

        # 在锁外构建并预热新链，保证热切换时不卡死音频回调
        built = self._build_chain(preset_id, sr, allow_vst=True)
        with self._lock:
            self.enabled = True
            self.active_preset_id = preset_id
            self.sample_rate = sr
            self._chain = built
            self.reported_latency_ms = built.reported_latency_ms
            self.last_status = built.status

    def set_enabled(self, enabled: bool) -> None:
        enabled = bool(enabled)
        if not enabled:
            with self._lock:
                self.enabled = False
                self.reported_latency_ms = 0.0
                self.last_status = "已关闭（原版预处理）"
                self.last_process_ms = 0.0
            return
        with self._lock:
            has_matching = (
                self._chain is not None
                and self._chain.preset_id == self.active_preset_id
                and self._chain.sample_rate == self.sample_rate
            )
            if has_matching:
                self.enabled = True
                self.reported_latency_ms = self._chain.reported_latency_ms
                self.last_status = self._chain.status
                return
            pid = self.active_preset_id
            sr = self.sample_rate
        self.configure(pid, sr, enabled=True)

    def process(self, mono: np.ndarray) -> np.ndarray:
        """在音频回调线程调用：接收 1D float32 单声道数组，返回修音后的 1D float32。"""
        if not self.enabled or mono.size == 0:
            self.last_process_ms = 0.0
            return mono

        t0 = time.perf_counter()
        with self._lock:
            chain = self._chain
            if not self.enabled or chain is None:
                self.last_process_ms = 0.0
                return mono
            try:
                sr = float(chain.sample_rate)
                buf = np.ascontiguousarray(mono, dtype=np.float32).reshape(1, -1)
                x = chain.pre_board.process(buf, sample_rate=sr, reset=False).reshape(-1)
                if chain.deharsh is not None:
                    x = chain.deharsh.process(x)
                x = chain.post_board.process(
                    np.ascontiguousarray(x, dtype=np.float32).reshape(1, -1),
                    sample_rate=sr,
                    reset=False,
                ).reshape(-1)
                if chain.expander is not None:
                    x = chain.expander.process(x)
                if not np.all(np.isfinite(x)):
                    raise ValueError("PreFX output contains NaN/Inf")
                self.last_process_ms = (time.perf_counter() - t0) * 1000.0
                return x.astype(np.float32, copy=False)
            except Exception as exc:
                self.last_error = f"PreFX运行异常已降级直通: {exc}"
                self.last_status = "运行异常已自动旁通"
                self.enabled = False
                self.reported_latency_ms = 0.0
                self.last_process_ms = 0.0
                return mono
