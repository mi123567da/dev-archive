from collections import deque
from datetime import datetime
from pathlib import Path
from queue import Full, Queue
from threading import Thread

import sounddevice as sd
import soundfile as sf


class Recording:
    def __init__(self, directory, rate):
        self.name = datetime.now().strftime("RVC_%Y%m%d_%H%M%S_%f")
        self.original = Path(directory) / f"{self.name}_原声.wav"
        self.converted = Path(directory) / f"{self.name}_变声.wav"
        self.rate = rate
        self.frames = 0
        self.error = None
        self.blocks = Queue(maxsize=128)
        self.remaining = None
        self.done = False
        self.raw = sf.SoundFile(str(self.original), "x", rate, 1, subtype="PCM_16")
        try:
            self.voice = sf.SoundFile(str(self.converted), "x", rate, 1, subtype="PCM_16")
        except Exception:
            self.raw.close()
            raise
        self.worker = Thread(target=self._write)
        self.worker.start()

    def push(self, original, converted):
        if not self.done and self.error is None:
            try:
                if self.remaining is None:
                    self.blocks.put_nowait((original.copy(), converted.copy()))
                else:
                    tail = converted[:self.remaining]
                    self.blocks.put_nowait((None, tail.copy()))
                    self.remaining -= len(tail)
                    self.done = self.remaining == 0
            except Full:
                self.error = "磁盘写入过慢，录音已中断"

    def stop(self):
        if self.remaining is None:
            self.remaining = self.rate * 2

    def _write(self):
        try:
            with self.raw, self.voice:
                while True:
                    block = self.blocks.get()
                    if block is None:
                        break
                    original, converted = block
                    if self.frames + len(converted) >= 2**31 - 128 - 2 * self.rate:
                        raise OSError("达到 WAV 文件大小上限，请分段录音")
                    if original is not None:
                        self.raw.write(original)
                        self.frames += len(original)
                    self.voice.write(converted)
        except Exception as exc:
            self.error = str(exc)

    def finish(self):
        while self.worker.is_alive():
            try:
                self.blocks.put(None, timeout=0.1)
                break
            except Full:
                continue
        self.worker.join()


class Monitor:
    def __init__(self):
        self.enabled = True
        self.virtual = False
        self.stream = None
        self.blocks = deque(maxlen=2)

    def configure(self, enabled, config, blocksize):
        self.close()
        self.virtual = config.sg_output_device.startswith(("CABLE ", "Voicemeeter "))
        if enabled and self.virtual:
            # RVC points sd.default.device at the virtual cable. Read the host default instead.
            device = next((api["default_output_device"] for api in sd.query_hostapis()
                           if api["name"] == "Windows WASAPI"), -1)
            if device < 0:
                raise RuntimeError("未找到系统默认输出，请检查 Windows 声音设置并刷新设备。")
            info = sd.query_devices(device, "output")
            if info["name"] == config.sg_output_device:
                raise RuntimeError("系统默认输出和变声输出相同，请在 Windows 中选择监听设备并刷新设备。")
            self.stream = sd.OutputStream(device=device, channels=min(2, info["max_output_channels"]),
                                          dtype="float32", samplerate=config.samplerate,
                                          blocksize=blocksize, extra_settings=sd.WasapiSettings(auto_convert=True),
                                          callback=self._play)
            self.stream.start()
            print("监听使用系统默认输出", info["name"], flush=True)
        self.enabled = enabled

    def _play(self, output, frames, timing, status):
        try:
            output[:] = self.blocks.popleft()[:, None]
        except IndexError:
            output.fill(0)

    def route(self, audio, output):
        if self.enabled or self.virtual:
            output[:] = audio[:, None]
        else:
            output.fill(0)
        if self.enabled and self.stream is not None:
            self.blocks.append(audio.copy())

    def close(self):
        self.enabled = False
        if self.stream is not None:
            self.stream.close()
            self.stream = None
        self.blocks.clear()
