"""
内置实时唱歌混音 / 演唱修声链（专业录音棚混响升级版）
优先调用本机已实测零延迟可用的专业 VST3 混响与电子管润色：
  - 混响引擎优先级：Slate Digital VerbSuite Classics (LiquidSonics IR, 0ms) → Overloud BREVERB 2 (0ms) → Pedalboard FreeVerb 兜底
  - 模拟润色：Vox Samples Fat Cat Vocal Saturation (0ms, 轻量模拟温暖厚度)
  - 齿音控制：T-De-Esser 2 (+1.5ms)
  - 采用 Abbey Road 并行滤波混响发送（高通 280-300Hz + 低通 4.5-5.2kHz），完全杜绝混响发浑发刺
  - 锁外构建预热 + 原子替换，支持边唱边零中断开关/切换，末端 ±0.95 安全防削波护栏
"""

import os
import threading
import time
from typing import Dict, List, Optional, Tuple

import numpy as np


TDE_VST3 = os.path.join(os.environ["ProgramFiles"], r"Common Files\VST3\T-De-Esser 2.vst3")
VERBSUITE_VST3 = os.path.join(os.environ["ProgramFiles"], r"Common Files\VST3\Slate Digital\VerbSuite Classics.vst3")
BREVERB2_VST3 = os.path.join(os.environ["ProgramFiles"], r"Common Files\VST3\Overloud\BREVERB 2-64.vst3")
FATCAT_VST3 = os.path.join(os.environ["ProgramFiles"], r"Common Files\VST3\Vox Samples\Fat Cat Vocal Saturation.vst3")


SINGMIX_PRESETS: Dict[str, dict] = {
    "sing_studio_natural": {
        "name": "01 · 自然棚录润色（VerbSuite轻混响+暖润 · 推荐）",
        "short": "棚录润色",
        "file_tag": "棚录混音",
        "hpf_hz": 88.0,
        "eq": [
            (250.0, -2.0, 1.1),
            (2200.0, 1.0, 0.9),
            (5800.0, -1.6, 1.5),
        ],
        "air_hz": 10500.0,
        "air_db": 1.6,
        "fatcat_input": 3.5,
        "fatcat_mix": 0.13,
        "comp_thr": -20.0,
        "comp_ratio": 2.2,
        "comp_att": 14.0,
        "comp_rel": 110.0,
        "tde_proc": -20.0,
        "tde_mix": 60.0,
        "reverb": {
            "hpf": 300.0,
            "lpf": 5000.0,
            "predelay_ms": 24.0,
            "decay": 68.0,
            "chorus": 12.0,
            "room_size": 0.50,
            "damping": 0.65,
            "send_db": -14.2,
        },
        "delay": None,
        "out_trim_db": -2.4,
    },
    "sing_ballad_warm": {
        "name": "02 · 抒情柔润混响（情歌/清唱 · 温暖包裹）",
        "short": "抒情混响",
        "file_tag": "抒情混响",
        "hpf_hz": 82.0,
        "eq": [
            (220.0, -1.2, 1.0),
            (2100.0, 0.9, 0.9),
            (5600.0, -1.8, 1.5),
        ],
        "air_hz": 11000.0,
        "air_db": 1.5,
        "fatcat_input": 4.2,
        "fatcat_mix": 0.15,
        "comp_thr": -20.5,
        "comp_ratio": 2.1,
        "comp_att": 14.0,
        "comp_rel": 115.0,
        "tde_proc": -20.5,
        "tde_mix": 65.0,
        "reverb": {
            "hpf": 280.0,
            "lpf": 4600.0,
            "predelay_ms": 28.0,
            "decay": 84.0,
            "chorus": 16.0,
            "room_size": 0.62,
            "damping": 0.60,
            "send_db": -12.5,
        },
        "delay": {
            "hpf": 380.0,
            "lpf": 3400.0,
            "delay_s": 0.21,
            "feedback": 0.14,
            "send_db": -21.5,
        },
        "out_trim_db": -2.6,
    },
    "sing_ktv_live": {
        "name": "03 · 轻量 KTV / 直播演唱（明亮清晰+轻回声）",
        "short": "轻量KTV",
        "file_tag": "KTV混音",
        "hpf_hz": 90.0,
        "eq": [
            (260.0, -2.2, 1.2),
            (2600.0, 1.4, 1.0),
            (6000.0, -1.4, 1.5),
        ],
        "air_hz": 10000.0,
        "air_db": 1.8,
        "fatcat_input": 4.0,
        "fatcat_mix": 0.14,
        "comp_thr": -19.5,
        "comp_ratio": 2.5,
        "comp_att": 10.0,
        "comp_rel": 95.0,
        "tde_proc": -19.5,
        "tde_mix": 65.0,
        "reverb": {
            "hpf": 300.0,
            "lpf": 5400.0,
            "predelay_ms": 20.0,
            "decay": 74.0,
            "chorus": 10.0,
            "room_size": 0.54,
            "damping": 0.55,
            "send_db": -13.0,
        },
        "delay": {
            "hpf": 400.0,
            "lpf": 3600.0,
            "delay_s": 0.175,
            "feedback": 0.14,
            "send_db": -19.0,
        },
        "out_trim_db": -2.6,
    },
    "sing_polish_dry": {
        "name": "04 · 仅演唱修声（无混响 · 暖润+压限+去齿音）",
        "short": "演唱修声",
        "file_tag": "演唱修声",
        "hpf_hz": 88.0,
        "eq": [
            (250.0, -2.0, 1.1),
            (2300.0, 1.1, 0.9),
            (5800.0, -1.5, 1.5),
        ],
        "air_hz": 10500.0,
        "air_db": 1.6,
        "fatcat_input": 3.5,
        "fatcat_mix": 0.12,
        "comp_thr": -20.0,
        "comp_ratio": 2.3,
        "comp_att": 12.0,
        "comp_rel": 105.0,
        "tde_proc": -20.0,
        "tde_mix": 65.0,
        "reverb": None,
        "delay": None,
        "out_trim_db": -2.0,
    },
}


class _BuiltSingMix:
    def __init__(
        self,
        preset_id: str,
        sample_rate: int,
        dry_board,
        send_pre,
        reverb_plugin,
        reverb_stereo: bool,
        reverb_gain_lin: float,
        delay_board,
        delay_gain_lin: float,
        final_board,
        latency_ms: float,
        status: str,
    ) -> None:
        self.preset_id = preset_id
        self.sample_rate = sample_rate
        self.dry_board = dry_board
        self.send_pre = send_pre
        self.reverb_plugin = reverb_plugin
        self.reverb_stereo = reverb_stereo
        self.reverb_gain_lin = reverb_gain_lin
        self.delay_board = delay_board
        self.delay_gain_lin = delay_gain_lin
        self.final_board = final_board
        self.reported_latency_ms = latency_ms
        self.status = status

    def run_block(self, mono: np.ndarray) -> np.ndarray:
        sr = float(self.sample_rate)
        buf1 = np.ascontiguousarray(mono, dtype=np.float32).reshape(1, -1)
        dry = self.dry_board.process(buf1, sample_rate=sr, reset=False).reshape(-1)

        mix = dry
        if self.reverb_plugin is not None or self.delay_board is not None:
            send_in = self.send_pre.process(dry.reshape(1, -1), sample_rate=sr, reset=False).reshape(-1)
            if self.reverb_plugin is not None:
                if self.reverb_stereo:
                    st = np.vstack([send_in, send_in])
                    wet = self.reverb_plugin.process(st, sample_rate=sr, reset=False).mean(axis=0)
                else:
                    wet = self.reverb_plugin.process(send_in.reshape(1, -1), sample_rate=sr, reset=False).reshape(-1)
                mix = mix + wet * self.reverb_gain_lin
            if self.delay_board is not None:
                d_out = self.delay_board.process(send_in.reshape(1, -1), sample_rate=sr, reset=False).reshape(-1)
                mix = mix + d_out * self.delay_gain_lin

        out = self.final_board.process(
            np.ascontiguousarray(mix, dtype=np.float32).reshape(1, -1),
            sample_rate=sr,
            reset=False,
        ).reshape(-1)
        return np.clip(out, -0.95, 0.95).astype(np.float32, copy=False)


class RealtimeSingMixChain:
    """线程安全的实时唱歌混音/修声链，支持即时热开关与 4 档热切换。"""

    def __init__(self) -> None:
        self._lock = threading.RLock()
        self.enabled: bool = False
        self.active_preset_id: str = "sing_studio_natural"
        self.sample_rate: int = 48000
        self._chain: Optional[_BuiltSingMix] = None
        self.last_status: str = "已关闭（常规说话）"
        self.last_error: Optional[str] = None
        self.last_process_ms: float = 0.0
        self.reported_latency_ms: float = 0.0

    @staticmethod
    def get_preset_choices() -> List[Tuple[str, str]]:
        return [(pid, meta["name"]) for pid, meta in SINGMIX_PRESETS.items()]

    @staticmethod
    def get_display_name(preset_id: str) -> str:
        return SINGMIX_PRESETS.get(preset_id, SINGMIX_PRESETS["sing_studio_natural"])["name"]

    @staticmethod
    def get_preset_id_by_name(display_name: str) -> str:
        for pid, meta in SINGMIX_PRESETS.items():
            if meta["name"] == display_name or pid == display_name:
                return pid
        return "sing_studio_natural"

    @staticmethod
    def get_file_tag(preset_id: str) -> str:
        return SINGMIX_PRESETS.get(preset_id, SINGMIX_PRESETS["sing_studio_natural"])["file_tag"]

    def _load_studio_reverb(self, rev: dict, sr: int, pb):
        # 优先 Slate Digital VerbSuite Classics（0ms 延迟，LiquidSonics 硬件采样混响）
        if os.path.exists(VERBSUITE_VST3):
            try:
                vs = pb.load_plugin(VERBSUITE_VST3)
                vs.dry_wet = 100.0
                vs.reverb_pre_delay_ms = float(rev.get("predelay_ms", 24.0))
                vs.reverb_decay = float(rev.get("decay", 68.0))
                vs.chorus_level = float(rev.get("chorus", 12.0))
                vs.low_eq_gain_db = -3.0
                vs.high_eq_gain_db = -2.0
                _ = vs.process(np.zeros((2, 1024), dtype=np.float32), sample_rate=float(sr), reset=True)
                return vs, True, "VerbSuite"
            except Exception as exc:
                self.last_error = f"VerbSuite 加载回退: {exc}"

        # 次选 Overloud BREVERB 2（0ms 延迟，经典 Lexicon 风格混响）
        if os.path.exists(BREVERB2_VST3):
            try:
                br = pb.load_plugin(BREVERB2_VST3)
                br.master_dry_level = "-oo"
                br.master_wet_level = "0.0 dB"
                br.hall_damping = 4400.0
                _ = br.process(np.zeros((1, 1024), dtype=np.float32), sample_rate=float(sr), reset=True)
                return br, False, "BREVERB2"
            except Exception as exc:
                self.last_error = f"BREVERB2 加载回退: {exc}"

        # 保底内置 Pedalboard Reverb
        rv = pb.Reverb(
            room_size=float(rev.get("room_size", 0.50)),
            damping=float(rev.get("damping", 0.65)),
            wet_level=1.0,
            dry_level=0.0,
            width=0.85,
        )
        return rv, False, "DSP"

    def _build_chain(self, preset_id: str, sample_rate: int) -> _BuiltSingMix:
        import pedalboard as pb

        meta = SINGMIX_PRESETS.get(preset_id, SINGMIX_PRESETS["sing_studio_natural"])
        sr = max(8000, int(sample_rate))
        total_lat = 0

        dry_steps = [pb.HighpassFilter(cutoff_frequency_hz=float(meta["hpf_hz"]))]
        for freq, gain_db, q in meta["eq"]:
            dry_steps.append(pb.PeakFilter(cutoff_frequency_hz=float(freq), gain_db=float(gain_db), q=float(q)))
        dry_steps.append(
            pb.HighShelfFilter(cutoff_frequency_hz=float(meta["air_hz"]), gain_db=float(meta["air_db"]), q=0.7)
        )

        # 轻量模拟温暖饱和（Vox Samples Fat Cat, 0ms 延迟）
        if os.path.exists(FATCAT_VST3) and float(meta.get("fatcat_mix", 0.0)) > 0.0:
            try:
                fc = pb.load_plugin(FATCAT_VST3)
                fc.input = float(meta.get("fatcat_input", 3.5))
                fc.mix = float(meta.get("fatcat_mix", 0.13))
                fc.output = -0.8
                _ = fc.process(np.zeros((1, 512), dtype=np.float32), sample_rate=float(sr), reset=True)
                dry_steps.append(fc)
            except Exception as exc:
                self.last_error = f"FatCat 加载跳过: {exc}"

        dry_steps.append(
            pb.Compressor(
                threshold_db=float(meta["comp_thr"]),
                ratio=float(meta["comp_ratio"]),
                attack_ms=float(meta["comp_att"]),
                release_ms=float(meta["comp_rel"]),
            )
        )

        if os.path.exists(TDE_VST3):
            try:
                tde = pb.load_plugin(TDE_VST3)
                tde.processing_db = float(meta["tde_proc"])
                tde.mix = float(meta["tde_mix"])
                _ = tde.process(np.zeros((1, 512), dtype=np.float32), sample_rate=float(sr), reset=True)
                total_lat += int(getattr(tde, "reported_latency_samples", 0) or 0)
                dry_steps.append(tde)
            except Exception as exc:
                self.last_error = f"唱歌去齿音插件加载跳过: {exc}"

        dry_board = pb.Pedalboard(dry_steps)

        rev = meta.get("reverb")
        dly = meta.get("delay")
        send_pre = None
        rev_plug = None
        rev_stereo = False
        rev_gain = 0.0
        rev_tag = ""
        dly_board = None
        dly_gain = 0.0

        if rev or dly:
            hpf_s = float((rev or dly)["hpf"])
            lpf_s = float((rev or dly)["lpf"])
            send_pre = pb.Pedalboard([
                pb.HighpassFilter(cutoff_frequency_hz=hpf_s),
                pb.LowpassFilter(cutoff_frequency_hz=lpf_s),
            ])
        if rev:
            rev_plug, rev_stereo, rev_tag = self._load_studio_reverb(rev, sr, pb)
            rev_gain = float(10.0 ** (float(rev["send_db"]) / 20.0))
        if dly:
            dly_board = pb.Pedalboard([
                pb.Delay(
                    delay_seconds=float(dly["delay_s"]),
                    feedback=float(dly["feedback"]),
                    mix=1.0,
                )
            ])
            dly_gain = float(10.0 ** (float(dly["send_db"]) / 20.0))

        final_board = pb.Pedalboard([
            pb.Gain(gain_db=float(meta.get("out_trim_db", -2.4))),
            pb.Limiter(threshold_db=-2.0, release_ms=70.0),
        ])

        lat_ms = round(total_lat * 1000.0 / float(sr), 1)
        eng_desc = f"({rev_tag})" if rev_tag else ""
        status = f"{meta['short']}{eng_desc} · +{lat_ms:.1f}ms"
        built = _BuiltSingMix(
            preset_id,
            sr,
            dry_board,
            send_pre,
            rev_plug,
            rev_stereo,
            rev_gain,
            dly_board,
            dly_gain,
            final_board,
            lat_ms,
            status,
        )
        # 整链预热 1 块
        _ = built.run_block(np.zeros(5760, dtype=np.float32))
        return built

    def configure(self, preset_id: str, sample_rate: int, enabled: bool = False) -> None:
        if preset_id not in SINGMIX_PRESETS:
            preset_id = "sing_studio_natural"
        sr = max(8000, int(sample_rate))
        if not enabled:
            with self._lock:
                self.enabled = False
                self.active_preset_id = preset_id
                self.sample_rate = sr
                self.reported_latency_ms = 0.0
                self.last_status = "已关闭（常规说话）"
                self.last_process_ms = 0.0
            return

        built = self._build_chain(preset_id, sr)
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
                self.last_status = "已关闭（常规说话）"
                self.last_process_ms = 0.0
            return
        with self._lock:
            has_match = (
                self._chain is not None
                and self._chain.preset_id == self.active_preset_id
                and self._chain.sample_rate == self.sample_rate
            )
            if has_match:
                self.enabled = True
                self.reported_latency_ms = self._chain.reported_latency_ms
                self.last_status = self._chain.status
                return
            pid = self.active_preset_id
            sr = self.sample_rate
        self.configure(pid, sr, enabled=True)

    def process(self, mono: np.ndarray) -> np.ndarray:
        """在音频回调或离线转换中调用：接收 1D float32 单声道数组，返回混音后的 1D float32。"""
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
                out = chain.run_block(mono)
                if not np.all(np.isfinite(out)):
                    raise ValueError("SingMix output contains NaN/Inf")
                self.last_process_ms = (time.perf_counter() - t0) * 1000.0
                return out
            except Exception as exc:
                self.last_error = f"唱歌混音运行异常已旁通: {exc}"
                self.last_status = "运行异常已自动旁通"
                self.enabled = False
                self.reported_latency_ms = 0.0
                self.last_process_ms = 0.0
                return mono
