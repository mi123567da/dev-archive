import numpy as np

class SpeechTail:
    """Low-level expansion keyed by the dry mic, without delaying audio."""

    def __init__(self, hop, delay):
        self.hop = hop  # 10 ms
        self.delay = delay
        self.history = np.zeros(delay, dtype=np.float32)
        self.gain = 1.0
        self.quiet = 0
        self.ramp = np.linspace(0.0, 1.0, hop, endpoint=False, dtype=np.float32)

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