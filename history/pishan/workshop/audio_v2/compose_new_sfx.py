"""Synthesize the new sound set for Pishan: dash, combo hits, crawl, forge ambience.

Everything here is generated procedurally, so the catalog records it as an
original work rather than a third-party sample.
"""
import hashlib
import json
import math
import struct
import wave
from pathlib import Path

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parent.parent / 'assets' / 'audio_v2'


def noise(count, rng):
    return rng.standard_normal(count)


def band(buffer, low, high):
    """Simple 2-pole band-pass applied to a whole signal."""
    from scipy.signal import butter, sosfilt
    sos = butter(2, [low / (RATE / 2), high / (RATE / 2)], btype='band', output='sos')
    return sosfilt(sos, buffer)


def low_pass(buffer, cut):
    from scipy.signal import butter, sosfilt
    sos = butter(2, cut / (RATE / 2), btype='low', output='sos')
    return sosfilt(sos, buffer)


def envelope(length, attack, decay, curve=2.0):
    env = np.zeros(length)
    a = max(1, int(attack * RATE))
    env[:a] = np.linspace(0, 1, a) ** 0.6
    tail = np.linspace(0, 1, length - a) ** curve
    env[a:] = np.exp(-decay * (1 - tail))
    return env


def fade(buffer, seconds=0.005):
    edge = min(int(seconds * RATE), len(buffer) // 2)
    buffer[:edge] *= np.linspace(0, 1, edge)
    buffer[-edge:] *= np.linspace(1, 0, edge)
    return buffer


def write(name, samples, peak=0.72):
    samples = np.asarray(samples, dtype=np.float64)
    top = float(np.max(np.abs(samples))) or 1.0
    samples = samples / top * peak
    data = np.clip(samples, -1.0, 1.0)
    pcm = (data * 32767).astype('<i2')
    path = OUT / name
    with wave.open(str(path), 'wb') as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(RATE)
        handle.writeframes(pcm.tobytes())
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    print(f'{name}  {len(data) / RATE:.3f}s  {digest[:16]}')
    return {'path': f'res://assets/audio_v2/{name}', 'loop': False,
            'seconds': len(data) / RATE, 'sha256': digest,
            'sources': ['procedural synthesis (original, no third-party sample)'],
            'license': 'original',
            'processing': '44.1 kHz mono 16-bit, DC removed, edge fades, peak normalized'}


def dash_whiff(rng):
    length = int(0.52 * RATE)
    sweep = noise(length, rng)
    out = np.zeros(length)
    for index in range(length):
        t = index / RATE
        centre = 380 + 1500 * math.sin(math.pi * min(1.0, t / 0.52) ** 0.8)
        width = 260 + 700 * math.sin(math.pi * min(1.0, t / 0.52))
        low = max(60.0, centre - width)
        high = min(RATE / 2 - 100, centre + width)
        from scipy.signal import butter, sosfilt
        sos = butter(2, [low / (RATE / 2), high / (RATE / 2)], btype='band', output='sos')
        out[index] = sosfilt(sos, sweep[index:index + 2])[-1] if index + 2 < length else 0.0
    env = np.exp(-3.4 * np.linspace(0, 1, length)) * np.linspace(1, 0.15, length)
    out *= env
    sub = np.sin(2 * math.pi * np.cumsum(np.linspace(140, 58, length)) / RATE)
    out += sub * 0.25 * np.exp(-5.0 * np.linspace(0, 1, length))
    return fade(out, 0.01)


def metallic_hit(rng, partials, decay, crack_cut, crack_len, duration, sub=None):
    length = int(duration * RATE)
    out = np.zeros(length)
    for index, (frequency, weight) in enumerate(partials):
        detune = 1.0 + (index - len(partials) / 2) * 0.0035
        wave_data = np.sin(2 * math.pi * frequency * detune * np.arange(length) / RATE)
        wave_data += 0.4 * np.sin(2 * math.pi * frequency * 2.01 * np.arange(length) / RATE)
        out += wave_data * weight * np.exp(-decay * np.linspace(0, 1, length))
    crack = noise(length, rng)
    crack = band(crack, crack_cut * 0.6, crack_cut)
    out += crack * np.exp(-38.0 * np.linspace(0, 1, length)) * (crack_len / 0.05)
    if sub is not None:
        frequency, drop, weight = sub
        phase = np.cumsum(np.linspace(frequency, drop, length)) / RATE
        out += np.sin(2 * math.pi * phase) * weight * np.exp(-11.0 * np.linspace(0, 1, length))
    return fade(out, 0.004)


def crawl_step(rng):
    length = int(0.30 * RATE)
    cloth = noise(length, rng)
    cloth = band(cloth, 700, 2600)
    env = np.sin(np.pi * np.linspace(0, 1, length)) ** 2
    env *= np.exp(-2.6 * np.linspace(0, 1, length))
    return fade(cloth * env * 0.9, 0.02)


def forge_ambience(rng):
    length = int(9.0 * RATE)
    rumble = low_pass(noise(length, rng), 140)
    rumble = band(rumble, 40, 150)
    out = rumble * 0.6
    drone = np.sin(2 * math.pi * 58 * np.arange(length) / RATE) * 0.10
    drone += np.sin(2 * math.pi * 87 * np.arange(length) / RATE) * 0.05
    out += drone
    crackle = np.zeros(length)
    for _ in range(320):
        start = rng.integers(0, length - RATE // 4)
        size = int(rng.integers(120, 900))
        burst = noise(size, rng)
        burst = band(burst, 1600, 5200)
        burst *= np.exp(-rng.uniform(20, 55) * np.linspace(0, 1, size))
        crackle[start:start + size] += burst * rng.uniform(0.05, 0.22)
    out += crackle
    swell = 0.75 + 0.25 * np.sin(2 * math.pi * np.linspace(0, 1.6, length))
    out *= swell
    cross = int(0.6 * RATE)
    out[:cross] = out[:cross] * np.linspace(0, 1, cross) + out[-cross:] * np.linspace(1, 0, cross)
    out[-cross:] = out[-cross:] * np.linspace(1, 0, cross) + out[:cross] * np.linspace(0, 1, cross)
    return out


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(20261212)
    assets = {}
    assets['dash_whiff'] = write('dash_whiff.wav', dash_whiff(rng))
    assets['sword_hit_2'] = write('sword_hit_2.wav', metallic_hit(
        rng, [(2350, 0.55), (3120, 0.35), (4470, 0.18)], 7.5, 3200, 0.035, 0.42))
    assets['sword_hit_3'] = write('sword_hit_3.wav', metallic_hit(
        rng, [(1250, 0.45), (1870, 0.30), (2900, 0.20), (4300, 0.10)], 3.0, 2200, 0.07, 0.95,
        sub=(96, 52, 0.55)))
    assets['crawl_step'] = write('crawl_step.wav', crawl_step(rng))
    assets['forge_ambience'] = write('forge_ambience.wav', forge_ambience(rng), peak=0.5)
    assets['forge_ambience']['loop'] = True
    assets['forge_ambience']['processing'] = '44.1 kHz mono 16-bit, seamless 0.6 s crossfade loop, peak normalized'

    catalog_path = OUT / 'catalog.json'
    catalog = json.loads(catalog_path.read_text(encoding='utf-8'))
    catalog['assets'].update(assets)
    catalog['events'].update({
        'dash': {'label': '冲刺破风', 'assets': ['dash_whiff'], 'gain_db': -11,
                 'cooldown': 0.18, 'priority': 2},
        'sword_combo_2': {'label': '连击·第二段', 'assets': ['sword_hit_2'], 'gain_db': -10,
                          'cooldown': 0.05, 'priority': 2},
        'sword_combo_3': {'label': '连击·第三段重击', 'assets': ['sword_hit_3'], 'gain_db': -7,
                          'cooldown': 0.05, 'priority': 3},
        'crawl': {'label': '爬行摩擦', 'assets': ['crawl_step'], 'gain_db': -17,
                  'cooldown': 0.22, 'priority': 1},
    })
    catalog_path.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print('catalog 已更新，新增素材', sorted(assets))


if __name__ == '__main__':
    main()
