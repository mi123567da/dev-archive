"""
内置实时人声后处理模块（替代 Studio One 7）
包含:
  1. SoftNoiseGate: 平滑包络软噪声门（替代硬切置零，保留自然气口与尾音）
  2. RealtimePostFXChain: 基于 Spotify pedalboard 的线程安全实时 DSP + VST3 混排链
     - 支持热切换预设 (natural_chat / gaming_ultra_low_latency / broadcast_clear / bypass)
     - 支持 VST3 异常自动熔断降级到纯 C++ DSP，绝不卡死音频回调
     - 支持调用 VST3 原生调参窗口 (show_editor) 与 raw_state 曲线持久化
"""

import json
import os
import threading
import time
from typing import Dict, List, Optional, Tuple

import numpy as np


def _sanitize_name(name: str) -> str:
    return "".join(c if c.isalnum() or c in ("-", "_") else "_" for c in name)


class SoftNoiseGate:
    """平滑软噪声门，使用块内 RMS 检测 + Attack/Hold/Release 包络平滑增益。"""

    def __init__(
        self,
        sample_rate: int,
        threshold_db: float = -60.0,
        floor_gain: float = 0.03,
        attack_ms: float = 5.0,
        hold_ms: float = 45.0,
        release_ms: float = 120.0,
    ) -> None:
        self.sample_rate = max(8000, int(sample_rate))
        self.threshold_db = float(threshold_db)
        self.floor_gain = float(np.clip(floor_gain, 0.0, 0.25))
        self.attack_samples = max(1, int(self.sample_rate * attack_ms / 1000.0))
        self.hold_samples = max(1, int(self.sample_rate * hold_ms / 1000.0))
        self.release_samples = max(1, int(self.sample_rate * release_ms / 1000.0))
        self._gain = 1.0
        self._hold_counter = 0

    def reset(self) -> None:
        self._gain = 1.0
        self._hold_counter = 0

    def set_threshold(self, threshold_db: float) -> None:
        self.threshold_db = float(threshold_db)

    def process(self, mono: np.ndarray) -> np.ndarray:
        if self.threshold_db <= -59.5 or mono.size == 0:
            self._gain = 1.0
            self._hold_counter = 0
            return mono

        # 使用 10ms 子块计算包络，避免逐采样点 Python 循环开销，同时平滑过渡不咔哒
        hop = max(64, self.sample_rate // 100)
        n = mono.shape[0]
        out = mono.astype(np.float32, copy=True)
        thresh_lin = 10.0 ** (self.threshold_db / 20.0)

        idx = 0
        while idx < n:
            end = min(n, idx + hop)
            seg = out[idx:end]
            rms = float(np.sqrt(np.mean(seg * seg) + 1e-12))
            if rms >= thresh_lin:
                self._hold_counter = self.hold_samples
                target = 1.0
                coeff = min(1.0, (end - idx) / float(self.attack_samples))
            elif self._hold_counter > 0:
                self._hold_counter = max(0, self._hold_counter - (end - idx))
                target = 1.0
                coeff = 1.0
            else:
                target = self.floor_gain
                coeff = min(1.0, (end - idx) / float(self.release_samples))

            start_gain = self._gain
            end_gain = start_gain + (target - start_gain) * coeff
            if abs(end_gain - start_gain) > 1e-5:
                ramp = np.linspace(start_gain, end_gain, end - idx, dtype=np.float32)
                seg *= ramp
            elif abs(end_gain - 1.0) > 1e-5:
                seg *= end_gain
            self._gain = end_gain
            idx = end
        return out


class RealtimePostFXChain:
    """线程安全的实时人声后处理链。"""

    def __init__(self, config_dir: str) -> None:
        self.config_dir = config_dir
        self.presets_path = os.path.join(config_dir, "postfx_presets.json")
        self.vst_state_dir = os.path.join(config_dir, "vst_states")
        os.makedirs(self.vst_state_dir, exist_ok=True)

        self._lock = threading.RLock()
        self.enabled: bool = True
        self.active_preset_id: str = "natural_chat"
        self.sample_rate: int = 48000
        self.board = None
        self.vst_entries: List[Tuple[str, object]] = []  # [(label, plugin_obj), ...]
        self.last_status: str = "未初始化"
        self.last_error: Optional[str] = None
        self.last_process_ms: float = 0.0
        self.reported_latency_ms: float = 0.0
        self._presets: Dict[str, dict] = {}

        self._load_presets_file()

    def _load_presets_file(self) -> None:
        if os.path.exists(self.presets_path):
            with open(self.presets_path, "r", encoding="utf-8") as f:
                data = json.load(f)
            self._presets = data.get("presets", {})
            default_id = data.get("default_preset")
            if default_id and default_id in self._presets:
                self.active_preset_id = default_id
        else:
            self._presets = {
                "bypass": {"name": "直通关闭 (A/B对比)", "steps": []},
                "gaming_ultra_low_latency": {
                    "name": "游戏极速零延迟 (纯DSP)",
                    "steps": [
                        {"type": "highpass", "cutoff_hz": 85.0},
                        {"type": "peak", "cutoff_hz": 280.0, "gain_db": -2.5, "q": 1.4},
                        {"type": "peak", "cutoff_hz": 3200.0, "gain_db": 1.6, "q": 1.2},
                        {"type": "peak", "cutoff_hz": 7400.0, "gain_db": -2.0, "q": 2.2},
                        {"type": "compressor", "threshold_db": -18.0, "ratio": 2.8, "attack_ms": 8.0, "release_ms": 90.0},
                        {"type": "gain", "gain_db": 1.5},
                        {"type": "limiter", "threshold_db": -1.2, "release_ms": 60.0},
                    ],
                },
            }

    def get_preset_choices(self) -> List[Tuple[str, str]]:
        """返回 [(preset_id, display_name), ...]。"""
        return [(pid, meta.get("name", pid)) for pid, meta in self._presets.items()]

    def get_preset_id_by_name(self, display_name: str) -> str:
        for pid, meta in self._presets.items():
            if meta.get("name", pid) == display_name or pid == display_name:
                return pid
        return "bypass"

    def get_display_name(self, preset_id: str) -> str:
        return self._presets.get(preset_id, {}).get("name", preset_id)

    def _build_builtin_step(self, step: dict, pb):
        stype = step.get("type", "")
        if stype == "highpass":
            return pb.HighpassFilter(cutoff_frequency_hz=float(step.get("cutoff_hz", 85.0)))
        if stype == "lowpass":
            return pb.LowpassFilter(cutoff_frequency_hz=float(step.get("cutoff_hz", 16000.0)))
        if stype == "lowshelf":
            return pb.LowShelfFilter(
                cutoff_frequency_hz=float(step.get("cutoff_hz", 180.0)),
                gain_db=float(step.get("gain_db", 0.0)),
                q=float(step.get("q", 0.707)),
            )
        if stype == "peak":
            return pb.PeakFilter(
                cutoff_frequency_hz=float(step.get("cutoff_hz", 1000.0)),
                gain_db=float(step.get("gain_db", 0.0)),
                q=float(step.get("q", 1.0)),
            )
        if stype == "highshelf":
            return pb.HighShelfFilter(
                cutoff_frequency_hz=float(step.get("cutoff_hz", 8000.0)),
                gain_db=float(step.get("gain_db", 0.0)),
                q=float(step.get("q", 0.707)),
            )
        if stype == "compressor":
            return pb.Compressor(
                threshold_db=float(step.get("threshold_db", -18.0)),
                ratio=float(step.get("ratio", 2.8)),
                attack_ms=float(step.get("attack_ms", 8.0)),
                release_ms=float(step.get("release_ms", 90.0)),
            )
        if stype == "gain":
            return pb.Gain(gain_db=float(step.get("gain_db", 0.0)))
        if stype == "limiter":
            return pb.Limiter(
                threshold_db=float(step.get("threshold_db", -1.2)),
                release_ms=float(step.get("release_ms", 60.0)),
            )
        return None

    def _vst_state_path(self, preset_id: str, label: str) -> str:
        return os.path.join(self.vst_state_dir, f"{_sanitize_name(preset_id)}__{_sanitize_name(label)}.bin")

    def configure(self, preset_id: str, sample_rate: int, enabled: bool = True) -> None:
        self._load_presets_file()
        with self._lock:
            self.enabled = bool(enabled)
            self.sample_rate = max(8000, int(sample_rate))
            if preset_id not in self._presets:
                preset_id = next(iter(self._presets.keys()), "bypass")
            self.active_preset_id = preset_id

            if not self.enabled or preset_id == "bypass":
                self.board = None
                self.vst_entries = []
                self.reported_latency_ms = 0.0
                self.last_status = "旁通直通"
                self.last_error = None
                return

            try:
                import pedalboard as pb
            except Exception as exc:
                self.board = None
                self.vst_entries = []
                self.last_status = "未安装 pedalboard，已自动旁通"
                self.last_error = str(exc)
                return

            preset = self._presets[preset_id]
            steps = preset.get("steps", [])
            built_plugins = []
            vst_entries = []
            total_lat_samples = 0
            fallback_triggered = False

            for step in steps:
                stype = step.get("type")
                if stype == "vst3":
                    path = step.get("path", "")
                    label = step.get("label", os.path.basename(path))
                    if not path or not os.path.exists(path):
                        fallback_triggered = True
                        continue
                    try:
                        plug = pb.load_plugin(path)
                        state_path = self._vst_state_path(preset_id, label)
                        if os.path.exists(state_path):
                            with open(state_path, "rb") as sf:
                                plug.raw_state = sf.read()
                        else:
                            for p_name, p_val in step.get("params", {}).items():
                                if hasattr(plug, p_name):
                                    setattr(plug, p_name, p_val)
                        # 预热 1 帧验证当前插件无异常
                        test_buf = np.zeros((1, 256), dtype=np.float32)
                        _ = plug.process(test_buf, sample_rate=float(self.sample_rate), reset=True)
                        lat = int(getattr(plug, "reported_latency_samples", 0) or 0)
                        total_lat_samples += lat
                        built_plugins.append(plug)
                        vst_entries.append((label, plug))
                    except Exception as exc:
                        fallback_triggered = True
                        self.last_error = f"VST3 {label} 加载失败已回退: {exc}"
                else:
                    obj = self._build_builtin_step(step, pb)
                    if obj is not None:
                        built_plugins.append(obj)

            # 如果关键 VST3 失败且配置了 fallback_steps，则追加或切换到保底纯 DSP 曲线
            if fallback_triggered and preset.get("fallback_steps"):
                built_plugins = []
                vst_entries = []
                total_lat_samples = 0
                for step in preset["fallback_steps"]:
                    obj = self._build_builtin_step(step, pb)
                    if obj is not None:
                        built_plugins.append(obj)
                self.last_status = f"{preset.get('name', preset_id)} (DSP兜底)"
            else:
                vst_desc = f"含{len(vst_entries)}个VST3" if vst_entries else "纯C++ DSP"
                self.last_status = f"{preset.get('name', preset_id)} ({vst_desc})"
                self.last_error = None

            self.board = pb.Pedalboard(built_plugins) if built_plugins else None
            self.vst_entries = vst_entries
            self.reported_latency_ms = round(total_lat_samples * 1000.0 / float(self.sample_rate), 2)

    def process(self, mono: np.ndarray) -> np.ndarray:
        """在音频线程调用：接收 1D float32 单声道数组，返回处理后的 1D float32。"""
        if not self.enabled or self.board is None or mono.size == 0:
            self.last_process_ms = 0.0
            return mono

        t0 = time.perf_counter()
        with self._lock:
            board = self.board
            sr = float(self.sample_rate)
            if board is None:
                return mono
            try:
                buf = np.ascontiguousarray(mono, dtype=np.float32).reshape(1, -1)
                out = board.process(buf, sample_rate=sr, reset=False)
                res = out.reshape(-1)
                if not np.all(np.isfinite(res)):
                    raise ValueError("PostFX output contains NaN/Inf")
                self.last_process_ms = (time.perf_counter() - t0) * 1000.0
                return res
            except Exception as exc:
                # 音频回调熔断保护：自动切旁通，不炸声卡线程
                self.last_error = f"实时处理异常已自动旁通: {exc}"
                self.board = None
                self.last_status = "异常旁通"
                self.last_process_ms = 0.0
                return mono

    def get_vst_labels(self) -> List[str]:
        with self._lock:
            return [label for label, _ in self.vst_entries]

    def open_vst_editor(self, label_or_index=0) -> Tuple[bool, str]:
        """弹出指定 VST3 插件原生界面让用户可视化调参（会阻塞该窗口直到关闭）。"""
        with self._lock:
            entries = list(self.vst_entries)
        if not entries:
            return False, "当前预设为纯 DSP 链，没有挂 VST3 插件。切换到含 VST3 的预设后即可打开原插件界面。"

        target = None
        if isinstance(label_or_index, int):
            if 0 <= label_or_index < len(entries):
                target = entries[label_or_index]
        else:
            for item in entries:
                if item[0] == label_or_index:
                    target = item
                    break
            if target is None:
                target = entries[0]

        label, plug = target
        try:
            plug.show_editor()
            ok, msg = self.save_vst_states()
            return True, f"已关闭 {label} 界面；{msg}"
        except Exception as exc:
            return False, f"打开 {label} 原生界面失败：{exc}"

    def save_vst_states(self) -> Tuple[bool, str]:
        with self._lock:
            preset_id = self.active_preset_id
            entries = list(self.vst_entries)
        if not entries:
            return False, "当前预设无 VST3 状态可保存"
        saved = []
        for label, plug in entries:
            try:
                state = bytes(plug.raw_state)
                path = self._vst_state_path(preset_id, label)
                with open(path, "wb") as f:
                    f.write(state)
                saved.append(f"{label}({len(state)}B)")
            except Exception as exc:
                return False, f"保存 {label} 失败: {exc}"
        return True, "已保存曲线预设: " + ", ".join(saved)
