"""
实时动态自适应人声曲线插件（DynamicVocalCurve · 迷你版 Gullfoss + Soothe2）
特点：
  1. 音量无关（Level-Independent）：以宽带人声实时包络为参考，按各频段相对频谱占比做动态均衡，
     轻声气音、正常说话、放声高唱都能自动维持同一套顺耳的录音棚目标曲线
  2. 5 频段精准分工（全状态跨块连续滤波，无前瞻缓冲）：
     - 低频浑浊 (110-300 Hz)：低音/近讲轰鸣时动态压制，唱高音不误切
     - 鼻音闷声 (320-750 Hz)：盒子感/捂嘴鼻音动态收紧
     - 中频核心 (1000-2200 Hz)：轻声/高音发虚时动态温柔托底
     - 沙哑尖刺 (2600-4800 Hz)：仿 Soothe2，沙哑与 RVC 金属尖峰一冒头即毫秒级抚平
     - 齿音毛刺 (5500-9200 Hz) + 空气感 (10-15 kHz)：动态压齿音、元音纯净时轻透空气感
  3. 内置实时 5 组增益变化读数（format_meter），可在 RVC 主界面实时看到曲线动态工作状态
"""

import threading
import time
from typing import Dict, List, Optional, Tuple

import numpy as np
import scipy.signal as sig


DYNAMIC_CURVE_MODES: Dict[str, dict] = {
    "sing_silky": {
        "name": "01 · 唱歌丝滑自适应（防刺/防浑/补润 · 推荐）",
        "short": "唱歌丝滑",
        "file_tag": "动态丝滑",
        # (lo_hz, hi_hz, target_rel_db, max_cut_db, max_boost_db, ratio)
        # target_rel_db 为该频段相对宽带人声 RMS 的理想上限/下限参考(dB)
        "bands": [
            ("低", 110.0, 300.0, -3.5, 4.5, 0.0, 0.55),   # 低频超过 -3.5dB 时压浑浊
            ("闷", 320.0, 750.0, -4.5, 3.2, 0.0, 0.45),   # 鼻音/盒子感压闷
            ("中", 1000.0, 2200.0, -13.0, 0.0, 2.2, 0.40), # 中频低于 -13dB 时轻托底
            ("刺", 2600.0, 4800.0, -14.5, 5.2, 0.0, 0.65), # 沙哑与金属尖峰动态抚平
            ("齿", 5500.0, 9200.0, -18.5, 5.0, 0.0, 0.65), # 高频齿音与电音嘶声动态压制
        ],
        "air_boost_db": 1.6,
    },
    "balanced": {
        "name": "02 · 通用均衡自适应（唱歌+说话两用）",
        "short": "通用均衡",
        "file_tag": "动态均衡",
        "bands": [
            ("低", 110.0, 300.0, -3.0, 4.0, 0.0, 0.50),
            ("闷", 320.0, 750.0, -4.0, 2.8, 0.0, 0.40),
            ("中", 1000.0, 2200.0, -13.5, 0.0, 2.0, 0.35),
            ("刺", 2600.0, 4800.0, -14.0, 4.5, 0.0, 0.60),
            ("齿", 5500.0, 9200.0, -18.0, 4.2, 0.0, 0.60),
        ],
        "air_boost_db": 1.2,
    },
    "voice3_natural": {
        "name": "04 · Voice3 自然人声（对白 / 清唱）",
        "short": "自然人声", "file_tag": "自然人声",
    },
    "talk_clear": {
        "name": "03 · 说话通透自适应（去闷/提清/压刺）",
        "short": "说话通透",
        "file_tag": "动态通透",
        "bands": [
            ("低", 110.0, 300.0, -4.0, 5.0, 0.0, 0.60),
            ("闷", 320.0, 750.0, -5.0, 3.8, 0.0, 0.50),
            ("中", 1000.0, 2200.0, -12.0, 0.0, 2.6, 0.45),
            ("刺", 2600.0, 4800.0, -14.5, 5.0, 0.0, 0.65),
            ("齿", 5500.0, 9200.0, -18.5, 4.5, 0.0, 0.60),
        ],
        "air_boost_db": 1.4,
    },
}


class _BandState:
    def __init__(
        self,
        label: str,
        sr: int,
        lo: float,
        hi: float,
        target_rel_db: float,
        max_cut_db: float,
        max_boost_db: float,
        ratio: float,
    ) -> None:
        self.label = label
        nyq = sr * 0.49
        hi_c = min(hi, nyq)
        lo_c = min(lo, hi_c * 0.8)
        self.sos = sig.butter(2, [lo_c, hi_c], btype="bandpass", fs=sr, output="sos")
        self.zi = np.zeros((self.sos.shape[0], 2), dtype=np.float64)

        self.a_env = float(np.exp(-1.0 / max(1.0, sr * 0.012)))
        self.env_zi = np.zeros(1, dtype=np.float64)

        self.a_sm = float(np.exp(-1.0 / max(1.0, sr * 0.030)))
        self.sm_zi = np.array([self.a_sm], dtype=np.float64)  # 初始稳态增益 = 1.0

        self.target_rel_db = float(target_rel_db)
        self.max_cut_db = float(max_cut_db)
        self.max_boost_db = float(max_boost_db)
        self.ratio = float(ratio)
        self.last_db = 0.0


class _DynamicCore:
    def __init__(self, mode_id: str, sr: int) -> None:
        self.mode_id = mode_id
        self.sr = max(8000, int(sr))
        meta = DYNAMIC_CURVE_MODES.get(mode_id, DYNAMIC_CURVE_MODES["sing_silky"])
        self.bands: List[_BandState] = [
            _BandState(label, self.sr, lo, hi, tgt, mcut, mboost, ratio)
            for (label, lo, hi, tgt, mcut, mboost, ratio) in meta["bands"]
        ]
        # 宽带人声参考包络（排除极低频噪声，90Hz-8kHz）
        nyq = self.sr * 0.49
        self.ref_sos = sig.butter(2, [90.0, min(8000.0, nyq)], btype="bandpass", fs=self.sr, output="sos")
        self.ref_zi = np.zeros((self.ref_sos.shape[0], 2), dtype=np.float64)
        self.a_ref = float(np.exp(-1.0 / max(1.0, self.sr * 0.025)))
        self.ref_env_zi = np.zeros(1, dtype=np.float64)

        # 丝滑空气感频段 (10kHz 高通，仅在人声纯净、齿音未触发时轻提)
        air_lo = min(10000.0, nyq * 0.85)
        self.air_sos = sig.butter(2, air_lo, btype="highpass", fs=self.sr, output="sos")
        self.air_zi = np.zeros((self.air_sos.shape[0], 2), dtype=np.float64)
        self.air_boost_lin = float(10.0 ** (float(meta.get("air_boost_db", 1.2)) / 20.0) - 1.0)

    def process(self, mono: np.ndarray) -> Tuple[np.ndarray, List[Tuple[str, float]]]:
        x64 = mono.astype(np.float64, copy=False)
        ref_sig, self.ref_zi = sig.sosfilt(self.ref_sos, x64, zi=self.ref_zi)
        ref_pow, self.ref_env_zi = sig.lfilter(
            [1.0 - self.a_ref], [1.0, -self.a_ref], ref_sig * ref_sig, zi=self.ref_env_zi
        )
        ref_db = 10.0 * np.log10(np.maximum(ref_pow, 0.0) + 1e-12)
        # 静音门控权重（底噪 < -50 dB 时不做无意义动态推拉）
        active = np.clip((ref_db + 52.0) / 10.0, 0.0, 1.0)

        delta_total = np.zeros_like(x64)
        meter: List[Tuple[str, float]] = []
        sib_cut_mean = 0.0

        for b in self.bands:
            band, b.zi = sig.sosfilt(b.sos, x64, zi=b.zi)
            b_pow, b.env_zi = sig.lfilter(
                [1.0 - b.a_env], [1.0, -b.a_env], band * band, zi=b.env_zi
            )
            b_db = 10.0 * np.log10(np.maximum(b_pow, 0.0) + 1e-12)
            rel_db = b_db - ref_db

            gain_db = np.zeros_like(rel_db)
            if b.max_cut_db > 0.0:
                excess = np.maximum(0.0, rel_db - b.target_rel_db)
                gain_db -= np.minimum(b.max_cut_db, excess * b.ratio)
            if b.max_boost_db > 0.0:
                deficit = np.maximum(0.0, b.target_rel_db - rel_db)
                gain_db += np.minimum(b.max_boost_db, deficit * b.ratio)

            gain_db *= active
            target_lin = np.power(10.0, gain_db / 20.0)
            sm_lin, b.sm_zi = sig.lfilter(
                [1.0 - b.a_sm], [1.0, -b.a_sm], target_lin, zi=b.sm_zi
            )
            delta_total += band * (sm_lin - 1.0)

            mean_db = float(20.0 * np.log10(max(float(np.mean(sm_lin)), 1e-4)))
            b.last_db = mean_db
            meter.append((b.label, mean_db))
            if b.label == "齿":
                sib_cut_mean = mean_db

        # 动态空气感：当齿音未被压制且有人声时，轻提 10kHz+ 丝滑光泽
        if self.air_boost_lin > 1e-4:
            air_band, self.air_zi = sig.sosfilt(self.air_sos, x64, zi=self.air_zi)
            sib_relax = float(np.clip(1.0 + sib_cut_mean / 2.5, 0.0, 1.0))
            delta_total += air_band * (self.air_boost_lin * sib_relax) * active

        out = np.clip(x64 + delta_total, -0.95, 0.95).astype(np.float32)
        return out, meter


class _NaturalCore:
    """用于日常说话与清唱。逐样本更新包络，所有状态跨块保留。"""
    # 中心频率，Q，起调点(dB)，最大增益(dB)，比率，检测/平滑时间(ms)
    bands = (
        ("低", 196, 0.95, -3.0, -2.2, .48, 22, 40),
        ("闷", 495, 1.20, -5.5, -1.9, .42, 18, 35),
        ("中", 1690, .92, -15.5, 1.9, .35, 19, 30),
        ("刺", 3460, 1.35, -11.0, -2.4, .47, 6, 12),
        ("齿", 7030, 1.35, -15.0, -3.6, .52, 3, 5),
        ("气", 11200, 1.65, -19.0, -3.2, .48, 4, 8),
    )

    def __init__(self, mode_id, sr):
        self.sr, self.mode_id = sr, mode_id
        self.state = {}
        self.filters = []
        for label, hz, q, threshold, limit, ratio, detect, smooth in self.bands:
            if hz > .46 * sr:
                continue
            # Constant-peak bandpass has unity response and zero phase at its centre.
            w = 2 * np.pi * hz / sr
            a = np.sin(w) / (2 * q)
            self.filters.append((label, [a, 0., -a], [1.+a, -2*np.cos(w), 1.-a],
                                 threshold, limit, ratio, detect, smooth))

    def _filter(self, key, x, num, den):
        zi = self.state.get(key)
        if zi is None:
            zi = np.zeros(max(len(num), len(den))-1)
        y, self.state[key] = sig.lfilter(num, den, x, zi=zi)
        return y

    def _smooth(self, key, x, ms):
        a = np.exp(-1000. / (self.sr * ms))
        return self._filter(key, x, [1.-a], [1., -a])

    def process(self, mono):
        x = mono.astype(np.float64, copy=False)
        ref = self._smooth("power", x*x, 18.)
        ref_db = 10.*np.log10(ref+1e-12)
        active = np.clip((ref_db+56.)/16., 0., 1.)
        # Preserve weak syllables. Leave room for the compressor on loud, sustained notes.
        trim = -.6 - np.clip((ref_db+23.)*.23, 0., 2.7)
        trim = self._smooth("trim", trim, 22.)
        out = x.copy()
        meter = []
        for label, num, den, threshold, limit, ratio, detect, smooth in self.filters:
            band = self._filter(label, x, num, den)
            power = self._smooth(label+"p", band*band, detect)
            rel = 10.*np.log10(power+1e-12)-ref_db
            excess = threshold-rel if limit > 0 else rel-threshold
            # Smooth 4 dB knee. No make-up gain for breaths or empty midrange.
            knee = np.clip(excess+2., 0., 4.)
            change = np.maximum(excess-2., 0.) + knee*knee/8.
            db = np.sign(limit)*np.minimum(abs(limit), change*ratio)*active
            if limit > 0:
                db *= np.clip((rel+36.)/12., 0., 1.)
            db = self._smooth(label+"g", db, smooth)
            out += np.expm1(db*(np.log(10.)/20.))*band
            if label == "气" and meter:
                meter[-1] = ("齿", min(meter[-1][1], float(db.mean())))
            else:
                meter.append((label,float(db.mean())))
        out *= np.exp(trim*(np.log(10.)/20.))
        # Continuous soft knee for isolated transients, linear below 0.78.
        excess = np.maximum(np.abs(out)-.78, 0.)
        out += np.sign(out)*(.16*np.tanh(excess/.16)-excess)
        return out.astype(np.float32), meter



class DynamicVocalCurve:
    """线程安全的实时动态自适应人声曲线处理器，支持零中断热开关与 4 档切换。"""

    def __init__(self) -> None:
        self._lock = threading.RLock()
        self.enabled: bool = True
        self.active_mode_id: str = "sing_silky"
        self.sample_rate: int = 48000
        self._core: Optional[_DynamicCore | _NaturalCore] = None
        self.last_meter: List[Tuple[str, float]] = []
        self.last_process_ms: float = 0.0
        self.last_status: str = "已开启（待启动）"

    @staticmethod
    def get_mode_choices() -> List[Tuple[str, str]]:
        return sorted(((mid, meta["name"]) for mid, meta in DYNAMIC_CURVE_MODES.items()), key=lambda it: it[1])

    @staticmethod
    def get_display_name(mode_id: str) -> str:
        return DYNAMIC_CURVE_MODES.get(mode_id, DYNAMIC_CURVE_MODES["sing_silky"])["name"]

    @staticmethod
    def get_mode_id_by_name(display_name: str) -> str:
        for mid, meta in DYNAMIC_CURVE_MODES.items():
            if meta["name"] == display_name or mid == display_name:
                return mid
        return "sing_silky"

    @staticmethod
    def get_file_tag(mode_id: str) -> str:
        return DYNAMIC_CURVE_MODES.get(mode_id, DYNAMIC_CURVE_MODES["sing_silky"])["file_tag"]

    def configure(self, mode_id: str, sample_rate: int, enabled: bool = True) -> None:
        if mode_id not in DYNAMIC_CURVE_MODES:
            mode_id = "sing_silky"
        sr = max(8000, int(sample_rate))
        if not enabled:
            with self._lock:
                self.enabled = False
                self.active_mode_id = mode_id
                self.sample_rate = sr
                self.last_meter = []
                self.last_process_ms = 0.0
                self.last_status = "已关闭（静态曲线）"
            return

        core = (_NaturalCore if mode_id == "voice3_natural" else _DynamicCore)(mode_id, sr)
        with self._lock:
            self.enabled = True
            self.active_mode_id = mode_id
            self.sample_rate = sr
            self._core = core
            self.last_status = f"{DYNAMIC_CURVE_MODES[mode_id]['short']} · 0ms"

    def set_enabled(self, enabled: bool) -> None:
        enabled = bool(enabled)
        if not enabled:
            with self._lock:
                self.enabled = False
                self.last_meter = []
                self.last_process_ms = 0.0
                self.last_status = "已关闭（静态曲线）"
            return
        with self._lock:
            has_match = (
                self._core is not None
                and self._core.mode_id == self.active_mode_id
                and self._core.sr == self.sample_rate
            )
            if has_match:
                self.enabled = True
                self.last_status = f"{DYNAMIC_CURVE_MODES[self.active_mode_id]['short']} · 0ms"
                return
            mid = self.active_mode_id
            sr = self.sample_rate
        self.configure(mid, sr, enabled=True)

    def format_meter(self) -> str:
        with self._lock:
            if not self.enabled:
                return "已关闭（静态曲线）"
            if not self.last_meter:
                return self.last_status
            return " ".join(f"{lbl}{val:+.1f}" for lbl, val in self.last_meter) + " dB"

    def process(self, mono: np.ndarray) -> np.ndarray:
        if not self.enabled or mono.size == 0:
            self.last_process_ms = 0.0
            return mono
        t0 = time.perf_counter()
        with self._lock:
            core = self._core
            if not self.enabled or core is None:
                self.last_process_ms = 0.0
                return mono
            try:
                out, meter = core.process(mono)
                if not np.all(np.isfinite(out)):
                    raise ValueError("DynamicVocalCurve NaN/Inf")
                self.last_meter = meter
                self.last_process_ms = (time.perf_counter() - t0) * 1000.0
                return out
            except Exception:
                self.enabled = False
                self.last_status = "运行异常已旁通"
                self.last_process_ms = 0.0
                return mono
