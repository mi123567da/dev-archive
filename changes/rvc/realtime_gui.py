import os
import sys

now_dir = os.path.dirname(os.path.abspath(__file__))

from tools.file_io import read_text

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")

os.environ["OMP_NUM_THREADS"] = "4"
os.environ["RVC_SKIP_CLEAR"] = "1"  # Clear.bin crashes during realtime initialization

realtime_config_path = os.path.join(now_dir, "configs", "config.json")

flag_vc = False


def printt(strr, *args):
    if len(args) == 0:
        print(strr)
    else:
        print(strr % args)


if __name__ == "__main__":
    import json
    import threading
    import time
    import traceback

    import librosa
    from tools.torchgate import TorchGate
    import numpy as np
    import FreeSimpleGUI as sg
    import sounddevice as sd
    import torch
    import torch.nn.functional as F
    import torchaudio.transforms as tat

    from configs.config import Config
    from infer import rtrvc as rvc_for_realtime
    from i18n.i18n import I18nAuto
    from tools.cuda_graph import cuda_graph_enabled, run_cuda_graph
    from tools.realtime_postfx import RealtimePostFXChain, SoftNoiseGate
    from tools.realtime_prefx import RealtimePreFXChain
    from tools.realtime_singmix import RealtimeSingMixChain
    from tools.dynamic_curve import DynamicVocalCurve
    from tools.file_vc import build_converted_filename, convert_audio_file
    from tools.voice_capture import Monitor, Recording
    from tools.speech_filter import SpeechFilter, SpeechTail, SpeechClarity, SpeechOverlap
    from pedalboard import Pedalboard, HighpassFilter, PeakFilter, Compressor, Gain

    i18n = I18nAuto()

    def _read_model_config(path):
        # UTF-8 Chinese paths can also decode as GBK without raising an error.
        try:
            with open(path, encoding="utf-8-sig") as source:
                return json.load(source)
        except UnicodeDecodeError:
            return json.loads(read_text(path))

    def _check_model_paths(pth_path, index_path, index_rate):
        if not pth_path.strip():
            raise ValueError(i18n("请选择pth文件"))
        if not os.path.isfile(pth_path):
            raise ValueError("找不到 .pth 模型文件，请检查路径后重新选择。")
        if index_rate != 0:
            if not index_path.strip():
                raise ValueError(i18n("请选择index文件"))
            if not os.path.isfile(index_path):
                raise ValueError("找不到 .index 索引文件，请重新选择或将索引比例设为 0。")

    class GUIConfig:
        def __init__(self) :
            self.pth_path = ""
            self.index_path = ""
            self.pitch = 0
            self.formant=0.0
            self.sr_type = "sr_model"
            self.block_time = 0.25  # s
            self.threhold = -60
            self.crossfade_time = 0.05
            self.extra_time = 2.5
            self.I_noise_reduce = False
            self.O_noise_reduce = False
            self.rms_mix_rate = 0.0
            self.index_rate = 0.0
            self.f0method = "rmvpe"
            self.sg_hostapi = ""
            self.wasapi_exclusive = False
            self.sg_input_device = ""
            self.sg_output_device = ""
            self.postfx_enabled = True
            self.postfx_preset = "natural_chat"
            self.prefx_enabled = True
            self.prefx_preset = "clear_natural"
            self.sing_mix_enabled = False
            self.sing_mix_preset = "sing_studio_natural"
            self.dynamic_curve_enabled = True
            self.dynamic_curve_mode = "sing_silky"

    class GUI:
        def __init__(self) :
            self.gui_config = GUIConfig()
            self.config = Config()
            printt("RVC_CUDA_GRAPH=%s", os.environ.get("RVC_CUDA_GRAPH", "0"))
            self.function = "vc"
            self.delay_time = 0
            self.hostapis = None
            self.input_devices = None
            self.output_devices = None
            self.input_devices_indices = None
            self.output_devices_indices = None
            self.stream = None
            self.monitor = Monitor()
            self.recording = None
            self.infer_ms = 0
            self.soft_gate = None
            self.sing_gate = None
            self.speech_filter = None
            self.voice_only = True
            self.prefx = RealtimePreFXChain()
            self.prefx_enabled = True
            self.prefx_preset = "clear_natural"
            self.sing_prefx = RealtimePreFXChain()
            self.sing_mix = RealtimeSingMixChain()
            self.sing_mix_enabled = False
            self.sing_mix_preset = "sing_studio_natural"
            self.dynamic_curve = DynamicVocalCurve()
            self.dynamic_curve_enabled = True
            self.dynamic_curve_mode = "sing_silky"
            self.file_vc_input = ""
            self.file_vc_state = None
            self.postfx = RealtimePostFXChain(os.path.join(now_dir, "configs"))
            self.model_presets_data = self._load_model_presets()
            self.update_devices()
            self.launcher()

        def _load_model_presets(self):
            path = os.path.join(now_dir, "configs", "model_presets.json")
            if not os.path.exists(path):
                return {"default_preset": "", "presets": {}}
            try:
                return _read_model_config(path)
            except Exception:
                return {"default_preset": "", "presets": {}}

        def _get_model_preset_labels(self):
            presets = self.model_presets_data.get("presets", {})
            return [meta.get("label", pid) for pid, meta in presets.items()]

        def _find_model_preset_by_label(self, label):
            presets = self.model_presets_data.get("presets", {})
            for pid, meta in presets.items():
                if meta.get("label", pid) == label or pid == label:
                    return meta
            return None

        def _match_model_preset_label(self, pth_path):
            norm = os.path.normpath(pth_path or "").lower()
            presets = self.model_presets_data.get("presets", {})
            for pid, meta in presets.items():
                if norm and os.path.normpath(meta.get("pth_path", "")).lower() == norm:
                    return meta.get("label", pid)
            def_id = self.model_presets_data.get("default_preset", "")
            if def_id in presets:
                return presets[def_id].get("label", def_id)
            labels = self._get_model_preset_labels()
            return labels[0] if labels else ""

        def _preferred_vst_label(self, labels):
            if not labels:
                return "(纯DSP无VST3)"
            for name in labels:
                if "ProQ" in name or "FabFilter" in name:
                    return name
            return labels[0]

        def _refresh_postfx_widgets(self):
            if not hasattr(self, "window") or self.window is None:
                return
            labels = self.postfx.get_vst_labels()
            combo_vals = labels if labels else ["(纯DSP无VST3)"]
            self.window["postfx_vst_target"].Update(
                values=combo_vals,
                value=self._preferred_vst_label(labels),
            )
            self.window["postfx_status"].Update(self.postfx.last_status)

        def _save_realtime_config(self, values):
            settings = {
                "voice_pitches": self.voice_pitches,
                "voice_only": self.voice_only,
                "record_dir": self.record_dir,
                "monitor": self.window["monitor"].get(),
                "pth_path": values["pth_path"],
                "index_path": values["index_path"],
                "sg_hostapi": values["sg_hostapi"],
                "sg_wasapi_exclusive": values["sg_wasapi_exclusive"],
                "sg_input_device": values["sg_input_device"],
                "sg_output_device": values["sg_output_device"],
                "sr_type": ["sr_model", "sr_device"][
                    [values["sr_model"], values["sr_device"]].index(True)
                ],
                "threhold": values["threhold"],
                "pitch": values["pitch"],
                "formant": values["formant"],
                "rms_mix_rate": values["rms_mix_rate"],
                "index_rate": values["index_rate"],
                "block_time": values["block_time"],
                "crossfade_length": values["crossfade_length"],
                "extra_time": values["extra_time"],
                "I_noise_reduce": bool(values.get("I_noise_reduce", False)),
                "O_noise_reduce": bool(values.get("O_noise_reduce", False)),
                "f0method": ["pm", "rmvpe", "fcpe"][
                    [values["pm"], values["rmvpe"], values["fcpe"]].index(True)
                ],
                "postfx_enabled": bool(values.get("postfx_enabled", True)),
                "postfx_preset": self.postfx.get_preset_id_by_name(
                    values.get("postfx_preset", "natural_chat")
                ),
                "prefx_enabled": bool(values.get("prefx_enabled", self.prefx_enabled)),
                "prefx_preset": self.prefx.get_preset_id_by_name(
                    values.get("prefx_preset", self.prefx_preset)
                ),
                "sing_mix_enabled": bool(values.get("sing_mix_enabled", self.sing_mix_enabled)),
                "sing_mix_preset": self.sing_mix.get_preset_id_by_name(
                    values.get("sing_mix_preset", self.sing_mix_preset)
                ),
                "dynamic_curve_enabled": bool(values.get("dynamic_curve_enabled", self.dynamic_curve_enabled)),
                "dynamic_curve_mode": self.dynamic_curve.get_mode_id_by_name(
                    values.get("dynamic_curve_mode", self.dynamic_curve_mode)
                ),
            }
            with open(realtime_config_path, "w", encoding="utf8") as j:
                json.dump(settings, j, ensure_ascii=False, indent=2)

        def load(self):
            try:
                data = _read_model_config(realtime_config_path)
                data.setdefault("formant", 0.0)
                data.setdefault("I_noise_reduce", False)
                data.setdefault("O_noise_reduce", False)
                data.setdefault("postfx_enabled", True)
                data.setdefault("postfx_preset", self.postfx.active_preset_id)
                data.setdefault("prefx_enabled", True)
                data.setdefault("prefx_preset", "clear_natural")
                data.setdefault("sing_mix_enabled", False)
                data.setdefault("sing_mix_preset", "sing_studio_natural")
                data.setdefault("dynamic_curve_enabled", True)
                data.setdefault("dynamic_curve_mode", "sing_silky")
                data["sr_model"] = data["sr_type"] == "sr_model"
                data["sr_device"] = data["sr_type"] == "sr_device"
                if data.get("f0method") not in ("pm", "rmvpe", "fcpe"):
                    data["f0method"] = "rmvpe"
                data["pm"] = data["f0method"] == "pm"
                data["rmvpe"] = data["f0method"] == "rmvpe"
                data["fcpe"] = data["f0method"] == "fcpe"
                if data["sg_hostapi"] in self.hostapis:
                    self.update_devices(hostapi_name=data["sg_hostapi"])
                    if (
                        data["sg_input_device"] not in self.input_devices
                        or data["sg_output_device"] not in self.output_devices
                    ):
                        if data["sg_input_device"] not in self.input_devices:
                            data["sg_input_device"] = ""
                        if data["sg_output_device"] not in self.output_devices:
                            data["sg_output_device"] = ""
                else:
                    data["sg_hostapi"] = self.hostapis[0]
                    data["sg_input_device"] = self.input_devices[
                        self.input_devices_indices.index(sd.default.device[0])
                    ]
                    data["sg_output_device"] = self.output_devices[
                        self.output_devices_indices.index(sd.default.device[1])
                    ]
            except:
                with open(realtime_config_path, "w", encoding="utf8") as j:
                    data = {
                        "pth_path": "",
                        "index_path": "",
                        "sg_hostapi": self.hostapis[0],
                        "sg_wasapi_exclusive": False,
                        "sg_input_device": self.input_devices[
                            self.input_devices_indices.index(sd.default.device[0])
                        ],
                        "sg_output_device": self.output_devices[
                            self.output_devices_indices.index(sd.default.device[1])
                        ],
                        "sr_type": "sr_model",
                        "threhold": -45,
                        "pitch": 12.0,
                        "formant": 0.0,
                        "index_rate": 0.3,
                        "rms_mix_rate": 0.35,
                        "block_time": 0.12,
                        "crossfade_length": 0.04,
                        "extra_time": 1.5,
                        "I_noise_reduce": False,
                        "O_noise_reduce": False,
                        "f0method": "fcpe",
                        "postfx_enabled": True,
                        "postfx_preset": "natural_chat",
                        "prefx_enabled": True,
                        "prefx_preset": "clear_natural",
                        "sing_mix_enabled": False,
                        "sing_mix_preset": "sing_studio_natural",
                        "dynamic_curve_enabled": True,
                        "dynamic_curve_mode": "sing_silky",
                    }
                    json.dump(data, j, ensure_ascii=False, indent=2)
                    data["sr_model"] = data["sr_type"] == "sr_model"
                    data["sr_device"] = data["sr_type"] == "sr_device"
                    data["pm"] = data["f0method"] == "pm"
                    data["rmvpe"] = data["f0method"] == "rmvpe"
                    data["fcpe"] = data["f0method"] == "fcpe"
            return data

        def launcher(self):
            data = self.load()
            self.postfx.configure(
                data.get("postfx_preset", "natural_chat"),
                48000,
                enabled=data.get("postfx_enabled", True),
            )
            model_labels = self._get_model_preset_labels()
            matched_model_label = self._match_model_preset_label(data.get("pth_path", ""))
            postfx_names = [name for _, name in self.postfx.get_preset_choices()]
            vst_labels = self.postfx.get_vst_labels()
            vst_combo_vals = vst_labels if vst_labels else ["(纯DSP无VST3)"]
            default_vst_label = self._preferred_vst_label(vst_labels)
            sg.theme("LightGrey1")
            sg.theme_background_color("#f4f6f8")
            sg.theme_text_element_background_color("#f4f6f8")
            sg.theme_text_color("#1a3041")
            sg.theme_button_color(("#163e52", "#e1e9ef"))
            sg.set_options(font=("微软雅黑", 10), border_width=0, element_padding=(6, 5))
            self.pitch_demo = os.path.join(now_dir, "Voice3试听.html")
            self.demo = os.path.join(now_dir, "Voice1四版对比", "试听.html")
            self.groups_path = os.path.join(now_dir, "configs", "device_groups.json")
            self.groups = json.loads(read_text(self.groups_path))
            self.group_name = next((name for name, group in self.groups.items()
                                    if all(data.get(field) == value for field, value in group.items())), "")
            self.record_dir = data.get("record_dir", "")
            self.voice_pitches = data.get("voice_pitches", {})
            self.voice_only = data.get("voice_only", True)
            self.prefx_enabled = bool(data.get("prefx_enabled", True))
            self.prefx_preset = data.get("prefx_preset", "clear_natural")
            prefx_names = [name for _, name in self.prefx.get_preset_choices()]
            self.sing_mix_enabled = bool(data.get("sing_mix_enabled", False))
            self.sing_mix_preset = data.get("sing_mix_preset", "sing_studio_natural")
            sing_mix_names = [name for _, name in self.sing_mix.get_preset_choices()]
            self.dynamic_curve_enabled = bool(data.get("dynamic_curve_enabled", True))
            self.dynamic_curve_mode = data.get("dynamic_curve_mode", "sing_silky")
            dynamic_curve_names = [name for _, name in self.dynamic_curve.get_mode_choices()]
            self.voice_id = next((key for key, preset in self.model_presets_data["presets"].items()
                                  if preset["label"] == matched_model_label), "voice1")
            layout = [
                [
                    sg.Frame(
                        title=i18n("加载模型"),
                        layout=[
                            [
                                sg.Text("快捷模型预设"),
                                sg.Combo(
                                    model_labels,
                                    default_value=matched_model_label,
                                    key="model_preset",
                                    enable_events=True,
                                    readonly=True,
                                    size=(42, 1),
                                ),
                            ],
                            [
                                sg.Input(
                                    default_text=data.get("pth_path", ""),
                                    key="pth_path",
                                ),
                                sg.FileBrowse(
                                    i18n("选择.pth文件"),
                                    initial_folder=os.path.join(
                                        os.getcwd(), "assets/weights"
                                    ),
                                    file_types=((". pth"),),
                                ),
                            ],
                            [
                                sg.Input(
                                    default_text=data.get("index_path", ""),
                                    key="index_path",
                                ),
                                sg.FileBrowse(
                                    i18n("选择.index文件"),
                                    initial_folder=os.path.join(os.getcwd(), "logs"),
                                    file_types=((". index"),),
                                ),
                            ],
                        ],
                    )
                ],
                [
                    sg.Frame(
                        layout=[
                            [
                                sg.Text(i18n("设备类型")),
                                sg.Combo(
                                    self.hostapis,
                                    key="sg_hostapi",
                                    default_value=data.get("sg_hostapi", ""),
                                    enable_events=True,
                                    size=(20, 1),
                                ),
                                sg.Checkbox(
                                    i18n("独占 WASAPI 设备"),
                                    key="sg_wasapi_exclusive",
                                    default=data.get("sg_wasapi_exclusive", False),
                                    enable_events=True,
                                ),
                            ],
                            [
                                sg.Radio(
                                    i18n("使用模型采样率"),
                                    "sr_type",
                                    key="sr_model",
                                    default=data.get("sr_model", True),
                                    enable_events=True,
                                ),
                                sg.Radio(
                                    i18n("使用设备采样率"),
                                    "sr_type",
                                    key="sr_device",
                                    default=data.get("sr_device", False),
                                    enable_events=True,
                                ),
                                sg.Text(i18n("采样率:")),
                                sg.Text("", key="sr_stream"),
                            ],
                        ],
                        title=i18n("音频设备"),
                    )
                ],
                [
                    sg.Frame(
                        layout=[
                            [
                                sg.Text(i18n("响应阈值")),
                                sg.Slider(
                                    range=(-60, 0),
                                    key="threhold",
                                    resolution=1,
                                    orientation="h",
                                    default_value=data.get("threhold", -60),
                                    enable_events=True,
                                ),
                            ],
                            [
                                sg.Text(i18n("音调设置")),
                                sg.Slider(
                                    range=(-16, 16),
                                    key="pitch",
                                    resolution=1,
                                    orientation="h",
                                    default_value=data.get("pitch", 0),
                                    enable_events=True,
                                ),
                            ],
                            [
                                sg.Text(i18n("性别因子/声线粗细")),
                                sg.Slider(
                                    range=(-2, 2),
                                    key="formant",
                                    resolution=0.05,
                                    orientation="h",
                                    default_value=data.get("formant", 0.0),
                                    enable_events=True,
                                ),
                            ],
                            [
                                sg.Text(i18n("Index Rate")),
                                sg.Slider(
                                    range=(0.0, 1.0),
                                    key="index_rate",
                                    resolution=0.01,
                                    orientation="h",
                                    default_value=data.get("index_rate", 0),
                                    enable_events=True,
                                ),
                            ],
                            [
                                sg.Text(i18n("响度因子")),
                                sg.Slider(
                                    range=(0.0, 1.0),
                                    key="rms_mix_rate",
                                    resolution=0.01,
                                    orientation="h",
                                    default_value=data.get("rms_mix_rate", 0),
                                    enable_events=True,
                                ),
                            ],
                            [
                                sg.Text(i18n("音高算法")),
                                sg.Radio(
                                    "pm",
                                    "f0method",
                                    key="pm",
                                    default=data.get("pm", False),
                                    enable_events=True,
                                ),
                                sg.Radio(
                                    "rmvpe",
                                    "f0method",
                                    key="rmvpe",
                                    default=data.get("rmvpe", True),
                                    enable_events=True,
                                ),
                                sg.Radio(
                                    "fcpe",
                                    "f0method",
                                    key="fcpe",
                                    default=data.get("fcpe", False),
                                    enable_events=True,
                                ),
                            ],
                        ],
                        title=i18n("常规设置"),
                    ),
                    sg.Frame(
                        layout=[
                            [
                                sg.Text(i18n("采样长度")),
                                sg.Slider(
                                    range=(0.02, 1.5),
                                    key="block_time",
                                    resolution=0.01,
                                    orientation="h",
                                    default_value=data.get("block_time", 0.25),
                                    enable_events=True,
                                ),
                            ],
                            # [
                            #     sg.Text("设备延迟"),
                            #     sg.Slider(
                            #         range=(0, 1),
                            #         key="device_latency",
                            #         resolution=0.001,
                            #         orientation="h",
                            #         default_value=data.get("device_latency", 0.1),
                            #         enable_events=True,
                            #     ),
                            # ],
                            [
                                sg.Text(i18n("淡入淡出长度")),
                                sg.Slider(
                                    range=(0.01, 0.15),
                                    key="crossfade_length",
                                    resolution=0.01,
                                    orientation="h",
                                    default_value=data.get("crossfade_length", 0.05),
                                    enable_events=True,
                                ),
                            ],
                            [
                                sg.Text(i18n("额外推理时长")),
                                sg.Slider(
                                    range=(0.05, 5.00),
                                    key="extra_time",
                                    resolution=0.01,
                                    orientation="h",
                                    default_value=data.get("extra_time", 2.5),
                                    enable_events=True,
                                ),
                            ],
                            [
                                sg.Checkbox(
                                    i18n("输入降噪"),
                                    key="I_noise_reduce",
                                    default=data.get("I_noise_reduce", False),
                                    enable_events=True,
                                ),
                                sg.Checkbox(
                                    i18n("输出降噪"),
                                    key="O_noise_reduce",
                                    default=data.get("O_noise_reduce", False),
                                    enable_events=True,
                                ),
                            ],
                        ],
                        title=i18n("性能设置"),
                    ),
                ],
                [
                    sg.Frame(
                        title="内置轻量后处理（替代 Studio One 7）",
                        layout=[
                            [
                                sg.Checkbox(
                                    "启用后处理(降噪/去电音/EQ/压限)",
                                    key="postfx_enabled",
                                    default=data.get("postfx_enabled", True),
                                    enable_events=True,
                                ),
                                sg.Text("音效预设"),
                                sg.Combo(
                                    postfx_names,
                                    default_value=self.postfx.get_display_name(
                                        data.get("postfx_preset", "natural_chat")
                                    ),
                                    key="postfx_preset",
                                    enable_events=True,
                                    readonly=True,
                                    size=(28, 1),
                                ),
                            ],
                            [
                                sg.Text("调参插件"),
                                sg.Combo(
                                    vst_combo_vals,
                                    default_value=default_vst_label,
                                    key="postfx_vst_target",
                                    enable_events=True,
                                    readonly=True,
                                    size=(22, 1),
                                ),
                                sg.Button("打开VST3曲线界面", key="open_vst_editor"),
                                sg.Button("保存插件预设", key="save_vst_states"),
                                sg.Text("状态:"),
                                sg.Text(
                                    self.postfx.last_status,
                                    key="postfx_status",
                                    size=(24, 1),
                                ),
                                sg.Text("耗时(ms):"),
                                sg.Text("0.00", key="postfx_time", size=(6, 1)),
                            ],
                        ],
                    )
                ],
                [
                    sg.Radio(
                        i18n("输入监听"),
                        "function",
                        key="im",
                        default=False,
                        enable_events=True,
                    ),
                    sg.Radio(
                        i18n("输出变声"),
                        "function",
                        key="vc",
                        default=True,
                        enable_events=True,
                    ),
                ],
            ]
            self.voices = {"voice1": "Voice1", "voice2": "Voice2", "voice3": "Voice3",
                           "voice4": "Voice4", "voice5": "Voice5", "voice6": "Voice6",
                           "voice7": "Voice7"}
            voices = [sg.Button(label, key="voice_"+key, size=(11, 1), expand_x=True,
                                font=("微软雅黑", 10, "bold"), pad=(3, 8),
                                button_color=self.voice_color(key))
                      for key, label in self.voices.items()]
            advanced = sg.Column(layout, key="advanced", visible=False,
                                 scrollable=True, vertical_scroll_only=True, size=(940, 330))
            heading = ("微软雅黑", 11, "bold")
            accent = ("white", "#146657")
            layout = [
                [sg.Text("RVC  实时变声", font=("微软雅黑", 17, "bold"), pad=(5, 10)),
                 sg.Text(self.voices[self.voice_id], key="voice_status", size=(20, 1), text_color="#146657"),
                 sg.Push(), sg.Button("开始变声", key="start_vc", button_color=accent, size=(11, 1)),
                 sg.Button("停止变声", key="stop_vc", disabled=True, size=(11, 1))],
                [sg.HorizontalSeparator()],
                [sg.Text("设备组", font=heading),
                 sg.Combo(list(self.groups), default_value=self.group_name, key="group",
                          readonly=True, enable_events=True, size=(26, 1)),
                 sg.Button("存为新组", key="save_group", size=(10, 1)), sg.Button("更新组", key="update_group", size=(9, 1)),
                 sg.Button("重命名", key="rename_group", size=(9, 1)), sg.Push(),
                 sg.Button("刷新设备", key="reload_devices", size=(11, 1))],
                [sg.Text("输入"), sg.Combo(self.input_devices, key="sg_input_device", readonly=True,
                          default_value=data["sg_input_device"], size=(35, 1), expand_x=True, enable_events=True),
                 sg.Text("输出"), sg.Combo(self.output_devices, key="sg_output_device", readonly=True,
                          default_value=data["sg_output_device"], size=(35, 1), expand_x=True, enable_events=True)],
                [sg.Checkbox("系统默认监听" if data["sg_output_device"].startswith(("CABLE ", "Voicemeeter ")) else "耳机监听",
                             default=data.get("monitor", True), key="monitor", enable_events=True,
                             background_color="#f4f6f8"),
                 sg.Checkbox("只转换人声", default=self.voice_only, key="voice_only", enable_events=True,
                             background_color="#f4f6f8"),
                 sg.Text("", key="device_status", size=(36, 1), text_color="#50687c"),
                 sg.Push(), sg.Button("应用设备", key="apply_devices", size=(11, 1))],
                [sg.Checkbox("原声修音", default=self.prefx_enabled, key="prefx_enabled", enable_events=True,
                             background_color="#f4f6f8"),
                 sg.Combo(prefx_names,
                          default_value=self.prefx.get_display_name(self.prefx_preset),
                          key="prefx_preset", readonly=True, enable_events=True, size=(36, 1)),
                 sg.Text("已开启（待启动）" if self.prefx_enabled else "已关闭（原版预处理）",
                         key="prefx_status", size=(24, 1),
                         text_color="#146657" if self.prefx_enabled else "#50687c")],
                [sg.Checkbox("唱歌混音", default=self.sing_mix_enabled, key="sing_mix_enabled", enable_events=True,
                             background_color="#f4f6f8"),
                 sg.Combo(sing_mix_names,
                          default_value=self.sing_mix.get_display_name(self.sing_mix_preset),
                          key="sing_mix_preset", readonly=True, enable_events=True, size=(36, 1)),
                 sg.Text("已开启（待启动）" if self.sing_mix_enabled else "已关闭（常规说话）",
                         key="sing_mix_status", size=(28, 1),
                         text_color="#146657" if self.sing_mix_enabled else "#50687c")],
                [sg.Checkbox("动态曲线", default=self.dynamic_curve_enabled, key="dynamic_curve_enabled", enable_events=True,
                             background_color="#f4f6f8"),
                 sg.Combo(dynamic_curve_names,
                          default_value=self.dynamic_curve.get_display_name(self.dynamic_curve_mode),
                          key="dynamic_curve_mode", readonly=True, enable_events=True, size=(36, 1)),
                 sg.Text("已开启（待启动）" if self.dynamic_curve_enabled else "已关闭（静态曲线）",
                         key="dynamic_curve_status", size=(28, 1), font=("微软雅黑", 9),
                         text_color="#146657" if self.dynamic_curve_enabled else "#50687c")],
                [sg.HorizontalSeparator()],
                [sg.Text("音色", font=heading), sg.Text("点击切换 · 每个音色单独记忆音调", text_color="#50687c"),
                 sg.Push(), sg.Button("音调试听", key="pitch_demo", size=(11, 1), visible=os.path.isfile(self.pitch_demo)),
                 sg.Button("四版试听", key="demo", size=(11, 1), visible=os.path.isfile(self.demo))],
                voices,
                [sg.Text("音调  /  半音"),
                 sg.Slider(range=(-16, 16), resolution=1, orientation="h", size=(52, 16),
                           key="quick_pitch", enable_events=True, default_value=data["pitch"],
                           background_color="#f4f6f8", trough_color="#b8cfcd"),
                 sg.Push(), sg.Button("恢复音调", key="reset_pitch", size=(11, 1))],
                [sg.HorizontalSeparator()],
                [sg.Text("双轨录音", font=heading),
                 sg.Text("原声 + 变声 · 变声多录 2 秒（下方输出目录共用）", key="rec_status", size=(42, 1)),
                 sg.Push(), sg.Button("开始录音", key="record", disabled=True, size=(12, 1),
                                      button_color=("white", "#ac3044"))],
                [sg.Input(self.record_dir, key="folder", readonly=True, size=(52, 1), expand_x=True),
                 sg.Button("选择文件夹", key="choose_folder", size=(12, 1)), sg.Button("打开目录", key="open_folder", size=(11, 1),
                                                                     disabled=not self.record_dir)],
                [sg.HorizontalSeparator()],
                [sg.Text("音频变声", font=heading),
                 sg.Text("按上方音色/音调/修音转换 · 原声与变声均存入上方目录", key="file_vc_status", size=(46, 1), text_color="#50687c"),
                 sg.Push(), sg.Button("开始转换", key="convert_file", size=(12, 1), button_color=accent)],
                [sg.Input("", key="file_vc_input", readonly=True, size=(52, 1), expand_x=True),
                 sg.Button("选择音频", key="choose_audio", size=(12, 1)),
                 sg.Button("打开输出", key="open_file_vc_dir", size=(11, 1), disabled=not self.record_dir)],
                [sg.Text("输出命名：选择音频后自动标注原声与参数（例：原名_原声 + 原名_Voice3_Clear修音_+12变声.wav）",
                         key="file_vc_preview", text_color="#50687c", font=("微软雅黑", 9), size=(84, 1))],
                [sg.HorizontalSeparator()],
                [sg.Text("算法延迟"), sg.Text("0", key="delay_time", size=(4, 1)), sg.Text("ms     推理"),
                 sg.Text("0", key="infer_time", size=(4, 1)), sg.Text("ms"),
                 sg.Push(), sg.Button("高级设置", key="show_advanced", size=(11, 1))],
                [sg.pin(advanced)],
            ]
            self.window = sg.Window("RVC 实时变声", layout=layout, finalize=True, margins=(20, 12))
            try:
                self.event_handler()
            finally:
                self.stop_stream()

        def voice_color(self, key):
            return ("white", "#166458") if key == self.voice_id else ("#203949", "#dce8ed")

        def device_pair(self, values):
            return {field: values[field] for field in
                    ("sg_hostapi", "sg_input_device", "sg_output_device", "monitor")}

        def validate_pair(self, pair):
            devices = sd.query_devices()
            for field, channels in (("sg_input_device", "max_input_channels"),
                                    ("sg_output_device", "max_output_channels")):
                if not pair[field] or not any(
                    device["name"] == pair[field] and device[channels] > 0
                    and sd.query_hostapis(device["hostapi"])["name"] == pair["sg_hostapi"]
                    for device in devices
                ):
                    raise ValueError(f"未找到设备 {pair[field]}，请连接后刷新设备。")
            if pair["sg_input_device"].startswith("CABLE Output") and pair["sg_output_device"].startswith("CABLE Input"):
                raise ValueError("同一条虚拟线不能同时作为输入和输出，会产生回授。")

        def edit_group(self, event, values):
            previous = values["group"]
            if event != "save_group" and previous not in self.groups:
                raise ValueError("请先选择一个设备组")
            updated = self.groups.copy()
            name = previous
            if event == "update_group":
                if sg.popup_yes_no(f"用当前输入、输出和监听设置更新「{previous}」？") != "Yes":
                    return False
            else:
                name = sg.popup_get_text("设备组名称", title="重命名" if event == "rename_group" else "存为新组",
                                         default_text=previous if event == "rename_group" else "")
                if name is None:
                    return False
                name = name.strip()
                if not name or len(name) > 40:
                    raise ValueError("请输入 1 到 40 个字符的组名")
                if name in updated:
                    raise ValueError("组名已存在，请换一个名字")
            if event == "rename_group":
                updated[name] = updated.pop(previous)
            else:
                updated[name] = self.device_pair(values)
                self.validate_pair(updated[name])
            temporary = self.groups_path + ".tmp"
            with open(temporary, "w", encoding="utf8") as output:
                json.dump(updated, output, ensure_ascii=False, indent=2)
            os.replace(temporary, self.groups_path)
            self.groups = updated
            self.group_name = name
            self.window["group"].update(values=list(updated), value=name)
            self.window["device_status"].update("已保存  " + name)
            return event != "rename_group"

        def apply_pair(self, pair, values):
            self.validate_pair(pair)
            running = self.stream is not None
            self.stop_stream()
            if pair["sg_hostapi"] != values["sg_hostapi"]:
                self.update_devices(pair["sg_hostapi"])
                self.window["sg_input_device"].update(values=self.input_devices)
                self.window["sg_output_device"].update(values=self.output_devices)
            for field, value in pair.items():
                self.window[field].update(value)
            values.update(pair)
            settings = _read_model_config(realtime_config_path)
            settings.update(pair)
            with open(realtime_config_path, "w", encoding="utf8") as output:
                json.dump(settings, output, ensure_ascii=False, indent=2)
            self.window["device_status"].update("已应用设备")
            return running

        def lock_devices(self, locked):
            for field in ("sg_input_device", "sg_output_device", "group", "save_group", "update_group",
                          "rename_group", "apply_devices", "reload_devices", "sg_hostapi"):
                self.window[field].update(disabled=locked)

        def select_voice(self, key, values):
            preset = self.model_presets_data["presets"][key]
            self.stop_stream()
            self.voice_id = key
            self.function = "vc"
            for voice in self.voices:
                self.window["voice_"+voice].update(button_color=self.voice_color(voice))
            self.window["voice_status"].update("加载 " + self.voices[key])
            self.window.refresh()
            params = {field: preset[field] for field in ("pth_path", "index_path", "index_rate", "formant")}
            profile = preset.get("realtime", {})
            method = profile.get("f0method", "fcpe")
            fx = profile.get("postfx_preset", "voice_" + key)
            params.update(pitch=self.voice_pitches.get(key, preset["pitch"]),
                          threhold=profile.get("threhold", -49),
                          rms_mix_rate=preset["rms_mix_rate"] if profile else 0.42,
                          I_noise_reduce=False, O_noise_reduce=False, sr_device=True, sr_model=False,
                          pm=method == "pm", rmvpe=method == "rmvpe", fcpe=method == "fcpe",
                          postfx_enabled=True, postfx_preset=self.postfx.get_display_name(fx),
                          model_preset=preset["label"], im=False, vc=True)
            for field, value in params.items():
                self.window[field].update(value)
            values.update(params)
            self.window["quick_pitch"].update(params["pitch"])

        def save_preferences(self):
            settings = _read_model_config(realtime_config_path)
            settings.update(record_dir=self.record_dir, monitor=self.window["monitor"].get())
            settings["voice_pitches"] = self.voice_pitches
            settings["voice_only"] = self.voice_only
            settings["prefx_enabled"] = self.prefx_enabled
            settings["prefx_preset"] = self.prefx_preset
            settings["sing_mix_enabled"] = self.sing_mix_enabled
            settings["sing_mix_preset"] = self.sing_mix_preset
            settings["dynamic_curve_enabled"] = self.dynamic_curve_enabled
            settings["dynamic_curve_mode"] = self.dynamic_curve_mode
            if self.voice_id in self.voice_pitches:
                settings["pitch"] = self.voice_pitches[self.voice_id]
            with open(realtime_config_path, "w", encoding="utf8") as output:
                json.dump(settings, output, ensure_ascii=False, indent=2)

        def _refresh_prefx_status(self):
            if not hasattr(self, "window") or self.window is None:
                return
            if self.prefx_enabled:
                text = self.prefx.last_status if self.stream is not None else "已开启（待启动）"
                self.window["prefx_status"].update(text, text_color="#146657")
            else:
                self.window["prefx_status"].update("已关闭（原版预处理）", text_color="#50687c")

        def _refresh_sing_mix_status(self):
            if not hasattr(self, "window") or self.window is None:
                return
            if self.sing_mix_enabled:
                text = (self.sing_mix.last_status + " · 免切音") if self.stream is not None else "已开启（待启动）"
                self.window["sing_mix_status"].update(text, text_color="#146657")
            else:
                self.window["sing_mix_status"].update("已关闭（常规说话）", text_color="#50687c")

        def _refresh_dynamic_curve_status(self):
            if not hasattr(self, "window") or self.window is None:
                return
            if self.dynamic_curve_enabled:
                text = self.dynamic_curve.format_meter() if self.stream is not None else "已开启（待启动）"
                self.window["dynamic_curve_status"].update(text, text_color="#146657")
            else:
                self.window["dynamic_curve_status"].update("已关闭（静态曲线）", text_color="#50687c")

        def _update_delay_display(self, values=None):
            if self.stream is None or not hasattr(self, "window") or self.window is None:
                return
            block_t = values["block_time"] if values else self.gui_config.block_time
            cross_t = values["crossfade_length"] if values else self.gui_config.crossfade_time
            i_nr = values["I_noise_reduce"] if values else self.gui_config.I_noise_reduce
            delay = self.stream.latency[-1] + block_t + cross_t + 0.01
            if i_nr:
                delay += min(cross_t, 0.04)
            if self.prefx_enabled and self.prefx is not None:
                if self.sing_mix_enabled and self.prefx_preset in ("clear_natural", "clear_deep_dry"):
                    delay += self.sing_prefx.reported_latency_ms / 1000.0
                else:
                    delay += self.prefx.reported_latency_ms / 1000.0
            if self.sing_mix_enabled and self.sing_mix is not None:
                delay += self.sing_mix.reported_latency_ms / 1000.0
            self.delay_time = delay
            self.window["delay_time"].update(int(np.round(self.delay_time * 1000)))

        def choose_folder(self):
            folder = sg.popup_get_folder("选择原声和变声保存目录", no_window=True,
                                         initial_folder=self.record_dir or None)
            if not folder:
                return False
            self.record_dir = os.path.normpath(folder)
            self.window["folder"].update(self.record_dir)
            self.window["open_folder"].update(disabled=False)
            self.window["open_file_vc_dir"].update(disabled=False)
            self.save_preferences()
            return True

        def choose_audio_file(self, values=None):
            path = sg.popup_get_file(
                "选择要变声的音频文件",
                no_window=True,
                file_types=(
                    ("音频文件", "*.wav *.flac *.mp3 *.m4a *.ogg *.aac *.wma *.mp4"),
                    ("所有文件", "*.*"),
                ),
            )
            if not path:
                return False
            self.file_vc_input = os.path.normpath(path)
            self.window["file_vc_input"].update(self.file_vc_input)
            self._refresh_file_vc_preview(values)
            return True

        def _get_slider_value(self, key, values, fallback):
            if values is not None and key in values and values[key] is not None:
                return float(values[key])
            try:
                return float(self.window[key].Widget.get())
            except Exception:
                return float(fallback)

        def _refresh_file_vc_preview(self, values=None):
            if not hasattr(self, "window") or self.window is None:
                return
            voice_label = self.voices.get(self.voice_id, "RVC")
            pitch = self._get_slider_value("quick_pitch", values, self.gui_config.pitch)
            formant = self._get_slider_value("formant", values, self.gui_config.formant)
            sample_input = self.file_vc_input or "原名.wav"
            out_name = build_converted_filename(
                sample_input,
                voice_label=voice_label,
                pitch=pitch,
                formant=formant,
                prefx_enabled=self.prefx_enabled,
                prefx_preset=self.prefx_preset,
                sing_mix_enabled=self.sing_mix_enabled,
                sing_mix_preset=self.sing_mix_preset,
                dynamic_curve_enabled=self.dynamic_curve_enabled,
                dynamic_curve_mode=self.dynamic_curve_mode,
            )
            if self.file_vc_input:
                base = os.path.basename(self.file_vc_input)
                stem, ext = os.path.splitext(base)
                orig_name = base if stem.endswith("_原声") else f"{stem}_原声{ext}"
                text = f"输出命名：{orig_name}  +  {out_name}"
            else:
                text = f"输出命名示例：原名_原声.wav  +  {out_name}"
            self.window["file_vc_preview"].update(text)

        def _lock_for_file_vc(self, locked):
            for key in ("convert_file", "choose_audio", "start_vc", "stop_vc", "record", "choose_folder"):
                if key in self.window.AllKeysDict:
                    self.window[key].update(disabled=locked)
            for vkey in self.voices:
                self.window["voice_" + vkey].update(disabled=locked)

        def start_file_vc(self, values):
            if self.file_vc_state and self.file_vc_state.get("running"):
                return
            if self.recording is not None:
                sg.popup("请先停止双轨录音，保存后再进行音频变声。")
                return
            if (not self.file_vc_input or not os.path.isfile(self.file_vc_input)) and not self.choose_audio_file(values):
                return
            if not os.path.isdir(self.record_dir) and not self.choose_folder():
                return
            pth_path = values["pth_path"].strip()
            index_path = values["index_path"].strip()
            try:
                _check_model_paths(pth_path, index_path, values["index_rate"])
            except ValueError as exc:
                sg.popup(str(exc))
                return

            resume_vc = self.stream is not None
            if resume_vc:
                self.stop_stream()

            f0method = ["pm", "rmvpe", "fcpe"][[values["pm"], values["rmvpe"], values["fcpe"]].index(True)]
            params = {
                "voice_label": self.voices.get(self.voice_id, "RVC"),
                "pth_path": pth_path,
                "index_path": index_path,
                "index_rate": float(values["index_rate"]),
                "pitch": float(values["quick_pitch"]),
                "formant": float(values["formant"]),
                "f0method": f0method,
                "rms_mix_rate": float(values["rms_mix_rate"]),
                "threhold": float(values["threhold"]),
                "block_time": float(values["block_time"]),
                "crossfade_length": float(values["crossfade_length"]),
                "extra_time": float(values["extra_time"]),
                "voice_only": bool(self.voice_only),
                "prefx_enabled": bool(self.prefx_enabled),
                "prefx_preset": self.prefx_preset,
                "sing_mix_enabled": bool(self.sing_mix_enabled),
                "sing_mix_preset": self.sing_mix_preset,
                "dynamic_curve_enabled": bool(self.dynamic_curve_enabled),
                "dynamic_curve_mode": self.dynamic_curve_mode,
                "postfx_enabled": bool(values.get("postfx_enabled", True)),
                "postfx_preset": self.postfx.get_preset_id_by_name(
                    values.get("postfx_preset", "natural_chat")
                ),
            }
            state = {
                "running": True,
                "pct": 0,
                "msg": "准备转换...",
                "result": None,
                "error": None,
                "resume_vc": resume_vc,
            }
            self.file_vc_state = state
            self._lock_for_file_vc(True)
            self.window["convert_file"].update("转换中...")
            self.window["file_vc_status"].update("0% · 准备转换...", text_color="#146657")
            self.window.refresh()

            def _worker():
                try:
                    res = convert_audio_file(
                        input_path=self.file_vc_input,
                        output_dir=self.record_dir,
                        params=params,
                        config_dir=os.path.join(now_dir, "configs"),
                        progress_cb=lambda pct, msg: state.update(pct=pct, msg=msg),
                    )
                    state["result"] = res
                except Exception as exc:
                    state["error"] = str(exc)
                    traceback.print_exc()
                finally:
                    state["running"] = False

            threading.Thread(target=_worker, daemon=True).start()

        def _poll_file_vc(self):
            state = self.file_vc_state
            if state is None:
                return
            if state.get("running"):
                self.window["file_vc_status"].update(
                    f"{state['pct']}% · {state['msg']}", text_color="#146657"
                )
                return
            self.file_vc_state = None
            self._lock_for_file_vc(False)
            self.window["convert_file"].update("开始转换")
            self.window["stop_vc"].update(disabled=self.stream is None)
            self.window["record"].update(disabled=self.stream is None)
            if state.get("error"):
                self.window["file_vc_status"].update("转换失败", text_color="#ac3044")
                sg.popup_error(f"音频变声失败：{state['error']}")
            elif state.get("result"):
                res = state["result"]
                orig_name = os.path.basename(res["original_path"])
                conv_name = os.path.basename(res["converted_path"])
                self.window["file_vc_status"].update(
                    f"已完成 ({res['elapsed_sec']}s) · 已保存原声与变声", text_color="#146657"
                )
                self.window["file_vc_preview"].update(f"已保存：{orig_name}  +  {conv_name}")
            if state.get("resume_vc"):
                self.window.write_event_value("start_vc", True)

        def set_monitor(self, enabled):
            try:
                self.monitor.configure(enabled, self.gui_config, self.block_frame)
                label = "系统默认监听" if self.monitor.virtual else "耳机监听"
                self.window["monitor"].update(text=label)
                if self.monitor.stream is not None:
                    name = sd.query_devices(self.monitor.stream.device)["name"]
                    self.window["monitor"].set_tooltip(f"{name}\n切换系统默认输出后，点击刷新设备，再开始变声。")
                else:
                    self.window["monitor"].set_tooltip("将变声送到系统默认输出" if self.monitor.virtual else "直接监听所选输出")
            except Exception as exc:
                self.monitor.close()
                self.window["monitor"].update(False)
                sg.popup_error(f"无法开启耳机监听，录音和虚拟输出仍可用。{exc}")

        def finish_recording(self, closing=False):
            recording = self.recording
            if recording is None:
                return
            self.recording = None
            recording.finish()
            if recording.error:
                sg.popup_error(f"录音可能不完整，请检查目录。{recording.error}")
            if not closing:
                self.lock_devices(False)
                self.window["record"].update("开始录音", disabled=self.stream is None)
                self.window["choose_folder"].update(disabled=False)
                self.window["rec_status"].update("录音出错" if recording.error else "已保存原声和变声 · 2 个 WAV")

        def record_click(self):
            if self.recording is not None:
                self.recording.stop()
                self.window["record"].update("正在收尾", disabled=True)
            elif self.stream is not None and self.stream.active:
                if self.function != "vc":
                    sg.popup("请先选择「输出变声」再录音")
                    return
                if not os.path.isdir(self.record_dir) and not self.choose_folder():
                    return
                self.recording = Recording(self.record_dir, self.gui_config.samplerate)
                self.lock_devices(True)
                self.window["record"].update("停止并保存")
                self.window["choose_folder"].update(disabled=True)
                self.window["rec_status"].update("录制中  00:00  ·  原声 + 变声")

        def refresh_status(self):
            self._poll_file_vc()
            if self.stream is None:
                return
            self.window["infer_time"].update(self.infer_ms)
            self.window["postfx_time"].update(f"{self.postfx.last_process_ms:.2f}")
            if self.dynamic_curve_enabled and self.dynamic_curve is not None:
                self.window["dynamic_curve_status"].update(self.dynamic_curve.format_meter(), text_color="#146657")
            recording = self.recording
            if recording is None:
                return
            if recording.done or recording.error or not self.stream.active:
                self.finish_recording()
            elif recording.remaining is not None:
                self.window["rec_status"].update(f"变声收尾  {recording.remaining / recording.rate:.1f} 秒")
            else:
                minutes, seconds = divmod(recording.frames // recording.rate, 60)
                self.window["rec_status"].update(f"录制中  {minutes:02d}:{seconds:02d}  ·  原声 + 变声")

        def event_handler(self):
            global flag_vc
            while True:
                event, values = self.window.read(timeout=150)
                if event == sg.WINDOW_CLOSED:
                    return
                self.refresh_status()
                if event == sg.TIMEOUT_EVENT:
                    continue
                if event == "voice_only":
                    self.voice_only = values[event]
                    self.save_preferences()
                    continue
                if event == "prefx_enabled":
                    self.prefx_enabled = bool(values["prefx_enabled"])
                    self.gui_config.prefx_enabled = self.prefx_enabled
                    if self.stream is not None:
                        if self.prefx_enabled:
                            self.window["prefx_status"].update("加载修音中...", text_color="#50687c")
                            self.window.refresh()
                            self.prefx.active_preset_id = self.prefx_preset
                            self.prefx.sample_rate = self.gui_config.samplerate
                            self.prefx.set_enabled(True)
                        else:
                            self.prefx.set_enabled(False)
                    self._refresh_prefx_status()
                    self._update_delay_display(values)
                    self._refresh_file_vc_preview(values)
                    self.save_preferences()
                    continue
                if event == "prefx_preset":
                    self.prefx_preset = self.prefx.get_preset_id_by_name(values["prefx_preset"])
                    self.gui_config.prefx_preset = self.prefx_preset
                    if self.stream is not None and self.prefx_enabled:
                        self.window["prefx_status"].update("切换修音中...", text_color="#50687c")
                        self.window.refresh()
                        self.prefx.configure(
                            self.prefx_preset, self.gui_config.samplerate, enabled=True
                        )
                    else:
                        self.prefx.active_preset_id = self.prefx_preset
                    self._refresh_prefx_status()
                    self._update_delay_display(values)
                    self._refresh_file_vc_preview(values)
                    self.save_preferences()
                    continue
                if event == "sing_mix_enabled":
                    self.sing_mix_enabled = bool(values["sing_mix_enabled"])
                    self.gui_config.sing_mix_enabled = self.sing_mix_enabled
                    if self.stream is not None:
                        if self.sing_mix_enabled:
                            self.window["sing_mix_status"].update("加载混音中...", text_color="#50687c")
                            self.window.refresh()
                            self.sing_mix.active_preset_id = self.sing_mix_preset
                            self.sing_mix.sample_rate = self.gui_config.samplerate
                            self.sing_mix.set_enabled(True)
                        else:
                            self.sing_mix.set_enabled(False)
                    self._refresh_sing_mix_status()
                    self._update_delay_display(values)
                    self._refresh_file_vc_preview(values)
                    self.save_preferences()
                    continue
                if event == "sing_mix_preset":
                    self.sing_mix_preset = self.sing_mix.get_preset_id_by_name(values["sing_mix_preset"])
                    self.gui_config.sing_mix_preset = self.sing_mix_preset
                    if self.stream is not None and self.sing_mix_enabled:
                        self.window["sing_mix_status"].update("切换混音中...", text_color="#50687c")
                        self.window.refresh()
                        self.sing_mix.configure(
                            self.sing_mix_preset, self.gui_config.samplerate, enabled=True
                        )
                    else:
                        self.sing_mix.active_preset_id = self.sing_mix_preset
                    self._refresh_sing_mix_status()
                    self._update_delay_display(values)
                    self._refresh_file_vc_preview(values)
                    self.save_preferences()
                    continue
                if event == "dynamic_curve_enabled":
                    self.dynamic_curve_enabled = bool(values["dynamic_curve_enabled"])
                    self.gui_config.dynamic_curve_enabled = self.dynamic_curve_enabled
                    if self.stream is not None:
                        self.dynamic_curve.active_mode_id = self.dynamic_curve_mode
                        self.dynamic_curve.sample_rate = self.gui_config.samplerate
                        self.dynamic_curve.set_enabled(self.dynamic_curve_enabled)
                    self._refresh_dynamic_curve_status()
                    self._refresh_file_vc_preview(values)
                    self.save_preferences()
                    continue
                if event == "dynamic_curve_mode":
                    self.dynamic_curve_mode = self.dynamic_curve.get_mode_id_by_name(values["dynamic_curve_mode"])
                    self.gui_config.dynamic_curve_mode = self.dynamic_curve_mode
                    if self.stream is not None and self.dynamic_curve_enabled:
                        self.dynamic_curve.configure(
                            self.dynamic_curve_mode, self.gui_config.samplerate, enabled=True
                        )
                    else:
                        self.dynamic_curve.active_mode_id = self.dynamic_curve_mode
                    self._refresh_dynamic_curve_status()
                    self._refresh_file_vc_preview(values)
                    self.save_preferences()
                    continue
                if event == "choose_audio":
                    try:
                        self.choose_audio_file(values)
                    except Exception as exc:
                        traceback.print_exc()
                        sg.popup_error(f"选择音频失败：{exc}")
                    continue
                if event == "open_file_vc_dir":
                    try:
                        if os.path.isdir(self.record_dir):
                            os.startfile(self.record_dir)
                    except Exception as exc:
                        sg.popup_error(f"打开目录失败：{exc}")
                    continue
                if event == "convert_file":
                    try:
                        self.start_file_vc(values)
                    except Exception as exc:
                        traceback.print_exc()
                        sg.popup_error(f"启动音频变声失败：{exc}")
                    continue
                if event in ("demo", "pitch_demo"):
                    try:
                        os.startfile(self.pitch_demo if event == "pitch_demo" else self.demo)
                    except OSError as exc:
                        sg.popup_error(str(exc))
                    continue
                if event in ("sg_input_device", "sg_output_device"):
                    self.window["device_status"].update("待应用 · 可存为新组或更新当前组")
                    continue
                if event in ("group", "save_group", "rename_group", "update_group", "apply_devices"):
                    if self.recording is not None:
                        continue
                    try:
                        if event in ("save_group", "rename_group", "update_group"):
                            if not self.edit_group(event, values):
                                continue
                        pair = self.groups[values["group"]] if event == "group" else self.device_pair(values)
                        resume = self.apply_pair(pair, values)
                        if event == "group":
                            self.group_name = values["group"]
                        if not resume:
                            continue
                        event = "start_vc"
                    except (OSError, ValueError, KeyError, sd.PortAudioError) as exc:
                        self.window["group"].update(value=self.group_name)
                        sg.popup_error(str(exc))
                        continue
                if event == "reset_pitch":
                    event = "quick_pitch"
                    values[event] = self.model_presets_data["presets"][self.voice_id]["pitch"]
                    self.window[event].update(values[event])
                if event == "show_advanced":
                    panel = self.window["advanced"]
                    visible = not panel.visible
                    panel.update(visible=visible)
                    self.window["show_advanced"].update("收起设置" if visible else "高级设置")
                    continue
                if event in ["voice_"+key for key in self.voices]:
                    if self.recording is not None:
                        sg.popup("请先停止录音，保存后再切换音色。")
                        continue
                    if self.stream is not None:
                        for field in ("sg_input_device", "sg_output_device"):
                            values[field] = getattr(self.gui_config, field)
                    self.select_voice(event[6:], values)
                    self._refresh_file_vc_preview(values)
                    event = "start_vc"
                if event in ("monitor", "record", "choose_folder", "open_folder"):
                    try:
                        if event == "monitor":
                            if self.stream is not None:
                                self.set_monitor(values["monitor"])
                            self.save_preferences()
                        elif event == "record":
                            self.record_click()
                        elif event == "choose_folder":
                            self.choose_folder()
                        else:
                            os.startfile(self.record_dir)
                    except Exception as exc:
                        sg.popup_error(f"操作失败，请检查录音目录和写入权限。{exc}")
                    continue
                if event == "reload_devices" or event == "sg_hostapi":
                    self.stop_stream()
                    self.gui_config.sg_hostapi = values["sg_hostapi"]
                    self.update_devices(hostapi_name=values["sg_hostapi"])
                    if self.gui_config.sg_hostapi not in self.hostapis:
                        self.gui_config.sg_hostapi = self.hostapis[0]
                    self.window["sg_hostapi"].Update(values=self.hostapis)
                    self.window["sg_hostapi"].Update(value=self.gui_config.sg_hostapi)
                    for field, choices in (("sg_input_device", self.input_devices),
                                           ("sg_output_device", self.output_devices)):
                        self.window[field].update(values=choices, value=values[field] if values[field] in choices else "")
                    self.window["device_status"].update("设备已刷新 · 选好后点击开始变声")
                    continue
                if event == "start_vc" and not flag_vc:
                    try:
                        self.validate_pair(values)
                    except ValueError as exc:
                        self.window["device_status"].update(str(exc))
                        continue
                    if self.set_values(values) == True:
                        printt(i18n("CUDA可用：%s"), torch.cuda.is_available())
                        try:
                            self.start_vc()
                        except Exception as exc:
                            self.stop_stream()
                            self.window["voice_status"].update("启动失败")
                            sg.popup_error(f"请检查音频设备和模型。{exc}")
                            continue
                        self.window["voice_status"].update(self.voices[self.voice_id] + " · 运行中")
                        self.window["device_status"].update("QQ 麦克风选 CABLE Output" if
                            values["sg_output_device"].startswith("CABLE Input") else "耳机直出" if
                            values["sg_output_device"].startswith("3.5mm") else "已应用设备")
                        self.window["start_vc"].update(disabled=True)
                        self.window["stop_vc"].update(disabled=False)
                        self.window["record"].update(disabled=False)
                        self._save_realtime_config(values)
                        self._update_delay_display(values)
                        self.window["sr_stream"].update(self.gui_config.samplerate)
                # Parameter hot update
                if event == "threhold":
                    self.gui_config.threhold = values["threhold"]
                    if self.soft_gate is not None:
                        self.soft_gate.set_threshold(values["threhold"])
                elif event in ("pitch", "quick_pitch"):
                    self.gui_config.pitch = values[event]
                    self.window["quick_pitch" if event == "pitch" else "pitch"].update(values[event])
                    if hasattr(self, "rvc"):
                        self.rvc.change_key(values[event])
                    self.voice_pitches[self.voice_id] = values[event]
                    self._refresh_file_vc_preview(values)
                    self.save_preferences()
                elif event == "formant":
                    self.gui_config.formant = values["formant"]
                    self._refresh_file_vc_preview(values)
                    if hasattr(self, "rvc"):
                        self.rvc.change_formant(values["formant"])
                elif event == "index_rate":
                    if self.stream is not None and hasattr(self, "rvc"):
                        try:
                            self.rvc.change_index_rate(values["index_rate"])
                        except (OSError, RuntimeError, ValueError) as exc:
                            self.window["index_rate"].update(self.rvc.index_rate)
                            sg.popup_error(f"无法启用索引，已保留原比例。{exc}")
                            continue
                    self.gui_config.index_rate = values["index_rate"]
                elif event == "rms_mix_rate":
                    self.gui_config.rms_mix_rate = values["rms_mix_rate"]
                elif event in ["pm", "rmvpe", "fcpe"]:
                    self.gui_config.f0method = event
                elif event == "I_noise_reduce":
                    self.gui_config.I_noise_reduce = values["I_noise_reduce"]
                    if self.stream is not None:
                        self.delay_time += (
                            1 if values["I_noise_reduce"] else -1
                        ) * min(values["crossfade_length"], 0.04)
                        self.window["delay_time"].update(
                            int(np.round(self.delay_time * 1000))
                        )
                elif event == "O_noise_reduce":
                    self.gui_config.O_noise_reduce = values["O_noise_reduce"]
                elif event == "model_preset":
                    for key, preset in self.model_presets_data["presets"].items():
                        if values["model_preset"] == preset["label"]:
                            self.window.write_event_value("voice_"+key, True)
                            break
                elif event in ("postfx_enabled", "postfx_preset"):
                    self.gui_config.postfx_enabled = bool(
                        values.get("postfx_enabled", True)
                    )
                    preset_id = self.postfx.get_preset_id_by_name(
                        values.get("postfx_preset", "natural_chat")
                    )
                    self.gui_config.postfx_preset = preset_id
                    sr = getattr(self.gui_config, "samplerate", 0) or 48000
                    self.postfx.configure(
                        preset_id, sr, enabled=self.gui_config.postfx_enabled
                    )
                    self._refresh_postfx_widgets()
                elif event == "postfx_vst_target":
                    pass
                elif event == "open_vst_editor":
                    if not self.postfx.get_vst_labels():
                        preset_id = self.postfx.get_preset_id_by_name(
                            values.get("postfx_preset", "natural_chat")
                        )
                        sr = getattr(self.gui_config, "samplerate", 0) or 48000
                        self.postfx.configure(
                            preset_id,
                            sr,
                            enabled=bool(values.get("postfx_enabled", True)),
                        )
                    target_label = values.get("postfx_vst_target", "")
                    if target_label == "(纯DSP无VST3)":
                        target_label = 0
                    ok, msg = self.postfx.open_vst_editor(target_label)
                    self.window["postfx_status"].update(msg[:28])
                    if not ok:
                        sg.popup(msg)
                elif event == "save_vst_states":
                    ok, msg = self.postfx.save_vst_states()
                    self.window["postfx_status"].update(msg[:28])
                    sg.popup(msg)
                elif event in ["vc", "im"]:
                    if self.recording is not None and event == "im":
                        self.window["vc"].update(True)
                        continue
                    self.function = event
                elif event == "stop_vc" or event != "start_vc":
                    # Other parameters do not support hot update
                    self.stop_stream()

        def set_values(self, values):
            try:
                _check_model_paths(values["pth_path"], values["index_path"], values["index_rate"])
            except ValueError as exc:
                sg.popup(str(exc))
                return False
            self.set_devices(values["sg_input_device"], values["sg_output_device"])
            # self.device_latency = values["device_latency"]
            self.gui_config.sg_hostapi = values["sg_hostapi"]
            self.gui_config.sg_wasapi_exclusive = values["sg_wasapi_exclusive"]
            self.gui_config.sg_input_device = values["sg_input_device"]
            self.gui_config.sg_output_device = values["sg_output_device"]
            self.gui_config.pth_path = values["pth_path"]
            self.gui_config.index_path = values["index_path"]
            self.gui_config.sr_type = ["sr_model", "sr_device"][
                [
                    values["sr_model"],
                    values["sr_device"],
                ].index(True)
            ]
            self.gui_config.threhold = values["threhold"]
            self.gui_config.pitch = values["pitch"]
            self.gui_config.formant = values["formant"]
            self.gui_config.block_time = values["block_time"]
            self.gui_config.crossfade_time = values["crossfade_length"]
            self.gui_config.extra_time = values["extra_time"]
            self.gui_config.I_noise_reduce = values["I_noise_reduce"]
            self.gui_config.O_noise_reduce = values["O_noise_reduce"]
            self.gui_config.rms_mix_rate = values["rms_mix_rate"]
            self.gui_config.index_rate = values["index_rate"]
            self.gui_config.f0method = ["pm", "rmvpe", "fcpe"][
                [values["pm"], values["rmvpe"], values["fcpe"]].index(True)
            ]
            self.gui_config.postfx_enabled = bool(values.get("postfx_enabled", True))
            self.gui_config.postfx_preset = self.postfx.get_preset_id_by_name(
                values.get("postfx_preset", "natural_chat")
            )
            self.gui_config.prefx_enabled = bool(values.get("prefx_enabled", self.prefx_enabled))
            self.gui_config.prefx_preset = self.prefx.get_preset_id_by_name(
                values.get("prefx_preset", self.prefx_preset)
            )
            self.prefx_enabled = self.gui_config.prefx_enabled
            self.prefx_preset = self.gui_config.prefx_preset
            self.gui_config.sing_mix_enabled = bool(values.get("sing_mix_enabled", self.sing_mix_enabled))
            self.gui_config.sing_mix_preset = self.sing_mix.get_preset_id_by_name(
                values.get("sing_mix_preset", self.sing_mix_preset)
            )
            self.sing_mix_enabled = self.gui_config.sing_mix_enabled
            self.sing_mix_preset = self.gui_config.sing_mix_preset
            self.gui_config.dynamic_curve_enabled = bool(values.get("dynamic_curve_enabled", self.dynamic_curve_enabled))
            self.gui_config.dynamic_curve_mode = self.dynamic_curve.get_mode_id_by_name(
                values.get("dynamic_curve_mode", self.dynamic_curve_mode)
            )
            self.dynamic_curve_enabled = self.gui_config.dynamic_curve_enabled
            self.dynamic_curve_mode = self.gui_config.dynamic_curve_mode
            return True

        def start_vc(self):
            torch.cuda.empty_cache()
            self.rvc = rvc_for_realtime.RVC(
                self.gui_config.pitch,
                self.gui_config.formant,
                self.gui_config.pth_path,
                self.gui_config.index_path,
                self.gui_config.index_rate,
                self.config,
                self.rvc if hasattr(self, "rvc") else None,
            )
            self.gui_config.samplerate = (
                self.rvc.tgt_sr
                if self.gui_config.sr_type == "sr_model"
                else self.get_device_samplerate()
            )
            self.gui_config.channels = self.get_device_channels()
            self.zc = self.gui_config.samplerate // 100
            self.block_frame = (
                int(
                    np.round(
                        self.gui_config.block_time
                        * self.gui_config.samplerate
                        / self.zc
                    )
                )
                * self.zc
            )
            self.block_frame_16k = 160 * self.block_frame // self.zc
            self.crossfade_frame = (
                int(
                    np.round(
                        self.gui_config.crossfade_time
                        * self.gui_config.samplerate
                        / self.zc
                    )
                )
                * self.zc
            )
            self.sola_buffer_frame = min(self.crossfade_frame, 4 * self.zc)
            self.sola_search_frame = self.zc
            active_path = os.path.normcase(os.path.normpath(self.gui_config.pth_path))
            profile = next((m.get("realtime", {}) for m in self.model_presets_data["presets"].values()
                            if os.path.normcase(os.path.normpath(m.get("pth_path", ""))) == active_path), {})
            self.speech_pitch_guard = bool(profile.get("speech_pitch_guard", False))
            self.speech_tail_db = min(12.0, max(0.0, float(profile.get("speech_tail_db", 0))))
            self.speech_tail = SpeechTail(self.zc, self.sola_buffer_frame)
            self.speech_overlap = SpeechOverlap(self.gui_config.samplerate, self.sola_buffer_frame, .85)
            self.speech_clarity = SpeechClarity(self.gui_config.samplerate)
            self.extra_frame = (
                int(
                    np.round(
                        self.gui_config.extra_time
                        * self.gui_config.samplerate
                        / self.zc
                    )
                )
                * self.zc
            )
            self.input_wav = torch.zeros(
                self.extra_frame
                + self.crossfade_frame
                + self.sola_search_frame
                + self.block_frame,
                device=self.config.device,
                dtype=torch.float32,
            )
            self.input_wav_denoise = self.input_wav.clone()
            self.input_wav_res = torch.zeros(
                160 * self.input_wav.shape[0] // self.zc,
                device=self.config.device,
                dtype=torch.float32,
            )
            self.rms_buffer = np.zeros(4 * self.zc, dtype="float32")
            self.sola_buffer = torch.zeros(
                self.sola_buffer_frame, device=self.config.device, dtype=torch.float32
            )
            self.sola_den_kernel = torch.ones(
                1,
                1,
                self.sola_buffer_frame,
                device=self.config.device,
                dtype=torch.float32,
            )
            self.nr_buffer = self.sola_buffer.clone()
            self.output_buffer = self.input_wav.clone()
            self.skip_head = self.extra_frame // self.zc
            self.return_length = (
                self.block_frame + self.sola_buffer_frame + self.sola_search_frame
            ) // self.zc
            self.fade_in_window = (
                torch.sin(
                    0.5
                    * np.pi
                    * torch.linspace(
                        0.0,
                        1.0,
                        steps=self.sola_buffer_frame,
                        device=self.config.device,
                        dtype=torch.float32,
                    )
                )
                ** 2
            )
            self.fade_out_window = 1 - self.fade_in_window
            self.resampler = tat.Resample(
                orig_freq=self.gui_config.samplerate,
                new_freq=16000,
                dtype=torch.float32,
            ).to(self.config.device)
            if self.rvc.tgt_sr != self.gui_config.samplerate:
                self.resampler2 = tat.Resample(
                    orig_freq=self.rvc.tgt_sr,
                    new_freq=self.gui_config.samplerate,
                    dtype=torch.float32,
                ).to(self.config.device)
            else:
                self.resampler2 = None
            # Bundled torch.istft is not CUDA Graph-capturable, so TorchGate
            # stays eager while resampling and RVC inference still use graphs.
            self.tg = TorchGate(
                sr=self.gui_config.samplerate, n_fft=4 * self.zc, prop_decrease=0.9
            ).to(self.config.device)
            self.soft_gate = SoftNoiseGate(
                self.gui_config.samplerate,
                threshold_db=self.gui_config.threhold,
                hold_ms=85, release_ms=150, floor_gain=0.10,
            )
            self.sing_gate = SoftNoiseGate(
                self.gui_config.samplerate,
                threshold_db=-43.0,
                attack_ms=8.0, hold_ms=220.0, release_ms=260.0, floor_gain=0.02,
            )
            self.speech_filter = SpeechFilter(self.gui_config.samplerate)
            self.input_board = Pedalboard([
                HighpassFilter(cutoff_frequency_hz=62),
                PeakFilter(cutoff_frequency_hz=305, gain_db=-1.6, q=0.9),
                PeakFilter(cutoff_frequency_hz=1850, gain_db=1.3, q=0.85),
                Compressor(threshold_db=-21, ratio=1.8, attack_ms=12, release_ms=110),
                Gain(gain_db=4.0),
            ])
            self.prefx.configure(
                self.gui_config.prefx_preset,
                self.gui_config.samplerate,
                enabled=self.gui_config.prefx_enabled,
            )
            self.sing_prefx.configure(
                "sing_gentle",
                self.gui_config.samplerate,
                enabled=True,
            )
            self.sing_mix.configure(
                self.gui_config.sing_mix_preset,
                self.gui_config.samplerate,
                enabled=self.gui_config.sing_mix_enabled,
            )
            self.dynamic_curve.configure(
                self.gui_config.dynamic_curve_mode,
                self.gui_config.samplerate,
                enabled=self.gui_config.dynamic_curve_enabled,
            )
            self.postfx.configure(
                self.gui_config.postfx_preset,
                self.gui_config.samplerate,
                enabled=self.gui_config.postfx_enabled,
            )
            self._refresh_postfx_widgets()
            self.prewarm_cuda_graph()
            self.start_stream()
            self._refresh_prefx_status()
            self._refresh_sing_mix_status()
            self._refresh_dynamic_curve_status()

        def prewarm_cuda_graph(self):
            if not cuda_graph_enabled(self.config.device):
                return
            try:
                printt(i18n("正在预热CUDA Graph"))
                samples = self.input_wav_res.shape[0]
                phase = torch.arange(
                    samples, device=self.config.device, dtype=torch.float32
                )
                probe = 0.05 * torch.sin(2 * np.pi * 220.0 * phase / 16000.0)
                self.input_wav_res.copy_(probe)

                if self.gui_config.I_noise_reduce:
                    short = self.input_wav[
                        -self.sola_buffer_frame - self.block_frame :
                    ].unsqueeze(0)
                    self.tg(short, self.input_wav.unsqueeze(0))

                resample_input = self.input_wav[-self.block_frame - 2 * self.zc :]
                run_cuda_graph(
                    self.resampler,
                    "realtime-input-resample",
                    lambda audio: self.resampler(audio),
                    resample_input,
                )

                inferred = self.rvc.infer(
                    self.input_wav_res,
                    self.block_frame_16k,
                    self.skip_head,
                    self.return_length,
                    self.gui_config.f0method,
                )
                if self.resampler2 is not None:
                    inferred = run_cuda_graph(
                        self.resampler2,
                        "realtime-output-resample",
                        lambda audio: self.resampler2(audio),
                        inferred,
                    )
                if self.gui_config.O_noise_reduce:
                    self.tg(inferred.unsqueeze(0), self.output_buffer.unsqueeze(0))
                torch.cuda.synchronize(self.config.device)
                printt(i18n("CUDA Graph预热完成"))
            except Exception:
                printt(traceback.format_exc())
            finally:
                self.input_wav.zero_()
                self.input_wav_denoise.zero_()
                self.input_wav_res.zero_()
                self.output_buffer.zero_()
                self.sola_buffer.zero_()
                self.nr_buffer.zero_()
                self.rvc.cache_pitch.zero_()
                self.rvc.cache_pitchf.zero_()

        def start_stream(self):
            global flag_vc
            if not flag_vc:
                flag_vc = True
                if (
                    "WASAPI" in self.gui_config.sg_hostapi
                    and self.gui_config.sg_wasapi_exclusive
                ):
                    extra_settings = sd.WasapiSettings(exclusive=True)
                else:
                    extra_settings = None
                self.stream = sd.Stream(
                    callback=self.audio_callback,
                    blocksize=self.block_frame,
                    samplerate=self.gui_config.samplerate,
                    channels=self.gui_config.channels,
                    dtype="float32",
                    extra_settings=extra_settings,
                )
                self.set_monitor(self.window["monitor"].get())
                self.stream.start()

        def stop_stream(self):
            global flag_vc
            closing = self.window.TKrootDestroyed
            if self.recording is not None and self.stream is not None:
                self.recording.stop()
                deadline = time.monotonic() + 3
                while self.stream.active and not self.recording.done and not self.recording.error:
                    if time.monotonic() >= deadline:
                        self.recording.error = "音频流超时，变声尾音可能不足两秒"
                        break
                    time.sleep(0.02)
            flag_vc = False
            if self.stream is not None:
                self.stream.abort()
                self.stream.close()
                self.stream = None
            self.monitor.close()
            if self.speech_filter is not None:
                self.speech_filter = None
            self.finish_recording(closing)
            if not closing:
                self.window["start_vc"].update(disabled=False)
                self.window["stop_vc"].update(disabled=True)
                self.window["record"].update(disabled=True)
                self.window["voice_status"].update(self.voices[self.voice_id] + " · 已停止")
                self._refresh_prefx_status()
                self._refresh_sing_mix_status()
                self._refresh_dynamic_curve_status()

        def audio_callback(
            self, indata, outdata, frames, times, status
        ):
            """
            音频处理
            """
            global flag_vc
            start_time = time.perf_counter()
            recording = self.recording
            indata = librosa.to_mono(indata.T)
            dialogue = self.function == "vc" and not self.sing_mix_enabled
            self.rvc.speech_pitch_guard = dialogue and self.speech_pitch_guard
            dry_key = indata.copy() if dialogue and self.speech_tail_db else None
            if recording is not None:
                original = indata.copy()
            if self.function == "vc":
                use_vad = self.voice_only and not self.sing_mix_enabled
                if self.prefx_enabled and self.prefx is not None:
                    # 唱歌模式下 Clear 强去混响会吃掉持续元音泛音，自动切轻量 RX11+去沙哑保真前级
                    if self.sing_mix_enabled and self.prefx_preset in ("clear_natural", "clear_deep_dry"):
                        indata = self.sing_prefx.process(indata)
                    else:
                        indata = self.prefx.process(indata)
                    if use_vad and self.speech_filter is not None:
                        indata = self.speech_filter.process(indata)
                else:
                    if use_vad and self.speech_filter is not None:
                        indata = self.speech_filter.process(indata)
                    indata = self.input_board.process(indata, self.gui_config.samplerate, reset=False)
            elif self.prefx_enabled and self.prefx is not None:
                if self.sing_mix_enabled and self.prefx_preset in ("clear_natural", "clear_deep_dry"):
                    indata = self.sing_prefx.process(indata)
                else:
                    indata = self.prefx.process(indata)
            if self.sing_mix_enabled and self.sing_gate is not None:
                indata = self.sing_gate.process(indata)
            elif self.gui_config.threhold > -60:
                if self.soft_gate is not None:
                    self.soft_gate.set_threshold(self.gui_config.threhold)
                    indata = self.soft_gate.process(indata)
            self.input_wav[: -self.block_frame] = self.input_wav[
                self.block_frame :
            ].clone()
            self.input_wav[-indata.shape[0] :] = torch.from_numpy(indata).to(
                self.config.device
            )
            self.input_wav_res[: -self.block_frame_16k] = self.input_wav_res[
                self.block_frame_16k :
            ].clone()
            # input noise reduction and resampling
            if self.gui_config.I_noise_reduce:
                self.input_wav_denoise[: -self.block_frame] = self.input_wav_denoise[
                    self.block_frame :
                ].clone()
                input_wav = self.input_wav[-self.sola_buffer_frame - self.block_frame :]
                input_wav = self.tg(
                    input_wav.unsqueeze(0), self.input_wav.unsqueeze(0)
                ).squeeze(0)
                input_wav[: self.sola_buffer_frame] *= self.fade_in_window
                input_wav[: self.sola_buffer_frame] += (
                    self.nr_buffer * self.fade_out_window
                )
                self.input_wav_denoise[-self.block_frame :] = input_wav[
                    : self.block_frame
                ]
                self.nr_buffer[:] = input_wav[self.block_frame :]
                resample_input = self.input_wav_denoise[
                    -self.block_frame - 2 * self.zc :
                ]
                self.input_wav_res[-self.block_frame_16k - 160 :] = run_cuda_graph(
                    self.resampler,
                    "realtime-input-resample",
                    lambda audio: self.resampler(audio),
                    resample_input,
                )[160:]
            else:
                resample_input = self.input_wav[-indata.shape[0] - 2 * self.zc :]
                self.input_wav_res[-160 * (indata.shape[0] // self.zc + 1) :] = run_cuda_graph(
                    self.resampler,
                    "realtime-input-resample",
                    lambda audio: self.resampler(audio),
                    resample_input,
                )[160:]
            # infer
            if self.function == "vc":
                infer_wav = self.rvc.infer(
                    self.input_wav_res,
                    self.block_frame_16k,
                    self.skip_head,
                    self.return_length,
                    self.gui_config.f0method,
                )
                if self.resampler2 is not None:
                    infer_wav = run_cuda_graph(
                        self.resampler2,
                        "realtime-output-resample",
                        lambda audio: self.resampler2(audio),
                        infer_wav,
                    )
            elif self.gui_config.I_noise_reduce:
                infer_wav = self.input_wav_denoise[self.extra_frame :].clone()
            else:
                infer_wav = self.input_wav[self.extra_frame :].clone()
            # output noise reduction
            if self.gui_config.O_noise_reduce and self.function == "vc":
                self.output_buffer[: -self.block_frame] = self.output_buffer[
                    self.block_frame :
                ].clone()
                self.output_buffer[-self.block_frame :] = infer_wav[-self.block_frame :]
                infer_wav = self.tg(
                    infer_wav.unsqueeze(0), self.output_buffer.unsqueeze(0)
                ).squeeze(0)
            # volume envelop mixing
            if self.gui_config.rms_mix_rate < 1 and self.function == "vc":
                if self.gui_config.I_noise_reduce:
                    input_wav = self.input_wav_denoise[self.extra_frame :]
                else:
                    input_wav = self.input_wav[self.extra_frame :]
                rms1 = librosa.feature.rms(
                    y=input_wav[: infer_wav.shape[0]].cpu().numpy(),
                    frame_length=4 * self.zc,
                    hop_length=self.zc,
                )
                rms1 = torch.from_numpy(rms1).to(self.config.device)
                rms1 = F.interpolate(
                    rms1.unsqueeze(0),
                    size=infer_wav.shape[0] + 1,
                    mode="linear",
                    align_corners=True,
                )[0, 0, :-1]
                rms2 = librosa.feature.rms(
                    y=infer_wav[:].cpu().numpy(),
                    frame_length=4 * self.zc,
                    hop_length=self.zc,
                )
                rms2 = torch.from_numpy(rms2).to(self.config.device)
                rms2 = F.interpolate(
                    rms2.unsqueeze(0),
                    size=infer_wav.shape[0] + 1,
                    mode="linear",
                    align_corners=True,
                )[0, 0, :-1]
                rms2 = torch.max(rms2, torch.zeros_like(rms2) + 5e-3)
                rms_ratio = torch.clamp(rms1 / rms2, 0.0, 3.0)
                infer_wav *= torch.pow(
                    rms_ratio, 1.0 - self.gui_config.rms_mix_rate
                )
            # SOLA algorithm from https://github.com/yxlllc/DDSP-SVC
            conv_input = infer_wav[
                None, None, : self.sola_buffer_frame + self.sola_search_frame
            ]
            cor_nom = F.conv1d(conv_input, self.sola_buffer[None, None, :])
            cor_den = torch.sqrt(
                F.conv1d(
                    conv_input**2,
                    self.sola_den_kernel,
                )
                + 1e-8
            )
            if sys.platform == "darwin":
                _, sola_offset = torch.max(cor_nom[0, 0] / cor_den[0, 0])
                sola_offset = sola_offset.item()
            else:
                sola_offset = torch.argmax(cor_nom[0, 0] / cor_den[0, 0])
            printt(i18n("SOLA偏移：%d"), int(sola_offset))
            infer_wav = infer_wav[sola_offset:]
            infer_wav[: self.sola_buffer_frame] *= self.fade_in_window
            infer_wav[: self.sola_buffer_frame] += (
                self.sola_buffer * self.fade_out_window
            )
            self.sola_buffer[:] = infer_wav[
                self.block_frame : self.block_frame + self.sola_buffer_frame
            ]
            mono_out = (
                infer_wav[: self.block_frame]
                .detach()
                .cpu()
                .numpy()
                .astype(np.float32, copy=False)
            )
            clean_dialogue = (dialogue and self.gui_config.postfx_enabled
                              and self.gui_config.postfx_preset == "voice3_clean_f")
            if clean_dialogue:
                mono_out = self.speech_overlap.process(mono_out)
            if self.dynamic_curve_enabled and self.dynamic_curve is not None:
                mono_out = self.dynamic_curve.process(mono_out)
            if clean_dialogue:
                mono_out = self.speech_clarity.process(mono_out)
            else:
                self.speech_clarity.reset()
            if self.sing_mix_enabled and self.sing_mix is not None:
                # 唱歌混音单级接管人声润色，不再与 PostFX 叠加双重压缩与 EQ，彻底消除过载破音
                mono_out = self.sing_mix.process(mono_out)
            elif self.function == "vc" and self.postfx is not None:
                mono_out = self.postfx.process(mono_out)
            if dry_key is not None:
                mono_out = self.speech_tail.process(
                    dry_key, mono_out, self.gui_config.threhold, self.speech_tail_db
                )
            elif self.speech_tail_db:
                self.speech_tail.reset()
            mono_out = np.clip(mono_out, -0.95, 0.95).astype(np.float32, copy=False)
            if recording is not None:
                recording.push(original, mono_out)
            self.monitor.route(mono_out, outdata)
            total_time = time.perf_counter() - start_time
            self.infer_ms = int(total_time * 1000)
            printt(i18n("推理耗时：%.2f秒"), total_time)

        def update_devices(self, hostapi_name=None):
            """获取设备列表"""
            global flag_vc
            flag_vc = False
            sd._terminate()
            sd._initialize()
            devices = sd.query_devices()
            hostapis = sd.query_hostapis()
            for hostapi in hostapis:
                for device_idx in hostapi["devices"]:
                    devices[device_idx]["hostapi_name"] = hostapi["name"]
            self.hostapis = [hostapi["name"] for hostapi in hostapis]
            if hostapi_name not in self.hostapis:
                hostapi_name = self.hostapis[0]
            self.input_devices = [
                d["name"]
                for d in devices
                if d["max_input_channels"] > 0 and d["hostapi_name"] == hostapi_name
            ]
            self.output_devices = [
                d["name"]
                for d in devices
                if d["max_output_channels"] > 0 and d["hostapi_name"] == hostapi_name
            ]
            self.input_devices_indices = [
                d["index"] if "index" in d else d["name"]
                for d in devices
                if d["max_input_channels"] > 0 and d["hostapi_name"] == hostapi_name
            ]
            self.output_devices_indices = [
                d["index"] if "index" in d else d["name"]
                for d in devices
                if d["max_output_channels"] > 0 and d["hostapi_name"] == hostapi_name
            ]

        def set_devices(self, input_device, output_device):
            """设置输出设备"""
            sd.default.device[0] = self.input_devices_indices[
                self.input_devices.index(input_device)
            ]
            sd.default.device[1] = self.output_devices_indices[
                self.output_devices.index(output_device)
            ]
            printt(i18n("输入设备：%s:%s"), str(sd.default.device[0]), input_device)
            printt(i18n("输出设备：%s:%s"), str(sd.default.device[1]), output_device)

        def get_device_samplerate(self):
            return int(
                sd.query_devices(device=sd.default.device[0])["default_samplerate"]
            )

        def get_device_channels(self):
            max_input_channels = sd.query_devices(device=sd.default.device[0])[
                "max_input_channels"
            ]
            max_output_channels = sd.query_devices(device=sd.default.device[1])[
                "max_output_channels"
            ]
            return min(max_input_channels, max_output_channels, 2)

    gui = GUI()
