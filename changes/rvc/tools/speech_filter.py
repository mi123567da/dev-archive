from pathlib import Path

import numpy as np
import onnxruntime as ort
from scipy import signal as sig
from scipy.signal import firwin, resample_poly


class SpeechFilter:
    def __init__(self, rate):
        model = Path(__file__).resolve().parents[1] / "assets/speech/silero_vad.onnx"
        options = ort.SessionOptions()
        options.intra_op_num_threads = 1
        options.inter_op_num_threads = 1
        self.model = ort.InferenceSession(str(model), options, providers=["CPUExecutionProvider"])
        self.rate = rate
        self.state = np.zeros((2, 1, 128), np.float32)
        self.buffer = np.zeros(64, np.float32)
        self.hold = 0
        self.open = False

    def process(self, samples):
        self.buffer = np.concatenate((self.buffer, resample_poly(samples, 16000, self.rate)))
        confidence = 0.0
        while self.buffer.size >= 576:
            score, self.state = self.model.run(None, {"input": self.buffer[:576][None, :],
                                                      "sr": np.array(16000, dtype=np.int64),
                                                      "state": self.state})
            confidence = max(confidence, float(score.item()))
            self.buffer = self.buffer[512:]
        if confidence >= (0.23 if self.open else 0.40):
            self.hold = int(self.rate * 0.27)
        was_open = self.open
        self.open = self.hold > 0
        self.hold = max(0, self.hold - len(samples))
        if self.open == was_open:
            return samples if self.open else np.zeros_like(samples)
        width = min(self.rate // 100, len(samples))
        output = samples.copy()
        output[:width] *= np.linspace(float(was_open), float(self.open), width)
        if not self.open:
            output[width:] = 0
        return output


class SpeechTail:
    """Low-level expansion keyed by the dry mic, without delaying audio."""

    def __init__(self, hop, delay):
        self.hop = hop  # 10 ms
        self.delay = delay
        self.history = np.zeros(delay, dtype=np.float32)
        self.gain = 1.0
        self.quiet = 0
        self.ramp = np.linspace(0.0, 1.0, hop, endpoint=False, dtype=np.float32)

    def reset(self):
        self.history.fill(0.0)
        self.gain = 1.0
        self.quiet = 0

    def process(self, dry, converted, threshold_db, depth_db):
        # The audio callback uses whole 10 ms hops. Use 5 ms of the existing
        # SOLA overlap to reopen before the next consonant.
        joined = np.concatenate((self.history, dry))
        self.history[:] = joined[len(dry):]
        if threshold_db <= -59.5 or depth_db <= 0 or len(dry) % self.hop:
            self.gain, self.quiet = 1.0, 0
            return converted
        samples = joined[:len(dry)].reshape(-1, self.hop)
        rms = 10 * np.log10(1e-12 + (samples * samples).mean(axis=1))
        out = converted.copy().reshape(-1, self.hop)
        for i, level in enumerate(rms):
            distance = (threshold_db - 3.0) - float(level)
            self.quiet = self.quiet + 1 if distance > 0.0 else 0
            depth = min(1.0, distance / 9.0) if self.quiet > 2 else 0.0
            target = 10 ** (-depth_db * depth / 20.0)
            # 20 ms decay and 4 ms recovery, preserving gain continuity across blocks.
            next_gain = self.gain + (target - self.gain) * (0.393469 if target < self.gain else 0.917915)
            if self.gain < .99999 or next_gain < .99999:
                out[i] *= self.gain + (next_gain - self.gain) * self.ramp
            self.gain = next_gain
        return out.reshape(-1)


class SpeechOverlap:
    """Compensate the loss of uncorrelated upper-band energy in SOLA crossfades."""

    def __init__(self, rate, width, amount):
        self.width = width
        # These are the same sin² weights used by the SOLA mixer. Above the
        # voice harmonics, the two source blocks have little phase correlation.
        fade = np.sin(np.linspace(0., np.pi / 2, width)) ** 2
        power = fade ** 2 + (1. - fade) ** 2
        self.delta = ((1. / np.sqrt(power) - 1.) * amount).astype(np.float32)
        self.highpass = firwin(49, 2050., fs=rate, pass_zero=False).astype(np.float32)

    def process(self, mono):
        width = self.width
        if width < len(self.highpass) or width > len(mono):
            return mono
        # Centred FIR on the existing overlap. Correction tapers to zero at both edges.
        out = mono.copy()
        out[:width] += self.delta * np.convolve(mono[:width], self.highpass, mode='same')
        return out


class SpeechClarity:
    """Reduce the upper-band residue of voiced frames. Open up for real consonants."""

    def __init__(self, rate):
        self.rate = rate
        self.states = {}
        self.detector = sig.butter(2, min(3600, .28 * rate), btype='highpass', fs=rate)
        self.sections = []
        for hz, q, cut in ((4780, 1.55, 3.8), (10500, 1.8, 8.0)):
            if hz >= rate * .46:
                continue
            w = 2. * np.pi * hz / rate
            a = np.sin(w) / (2. * q)
            self.sections.append(([a, 0., -a], [1. + a, -2. * np.cos(w), 1. - a], cut))

    def reset(self):
        self.states.clear()

    def _filter(self, key, b, a, x):
        initial = self.states.get(key)
        if initial is None:
            initial = np.zeros(max(len(b), len(a)) - 1)
        y, self.states[key] = sig.lfilter(b, a, x, zi=initial)
        return y

    def _average(self, key, x, ms):
        pole = np.exp(-1000. / (self.rate * ms))
        return self._filter(key, [1. - pole], [1., -pole], x)

    def process(self, mono):
        y = np.asarray(mono, dtype=np.float64)
        high = self._filter('high', *self.detector, y)
        total = self._average('all', y * y, 5.)
        power = self._average('hf', high * high, 5.)
        ratio = 10. * np.log10((power + 1e-12) / (total + 1e-12))
        amount = np.clip((-ratio - 7.) / 16., 0., 1.)
        amount = self._average('cut', amount * amount * (3. - 2. * amount), 4.)
        for i, (b, a, depth) in enumerate(self.sections):
            band = self._filter(i, b, a, y)
            y = y + np.expm1((-np.log(10.) / 20. * depth) * amount) * band
        return y.astype(np.float32)