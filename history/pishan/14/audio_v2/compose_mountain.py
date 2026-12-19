"""Reproducible original flute/string score; numpy/scipy + ffmpeg, no samples.
Run from any directory. Preview is written before the runtime assets.
"""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

import numpy as np
from scipy.signal import butter, sosfilt
from scipy.io import wavfile

ROOT = Path(__file__).resolve().parents[3]
ASSETS = ROOT / 'work/game/assets/audio_v2'
OUT = ROOT / 'outputs'
SR = 44100
RNG = np.random.default_rng(20261118)
BEAT = .75


def note(midi, duration, voice):
    t = np.arange(int(duration * SR)) / SR
    freq = 440 * 2 ** ((midi - 69 + RNG.uniform(-.035, .035)) / 12)
    vibrato = (1 - np.exp(-t * 3)) * .003 * np.sin(2 * np.pi * 5.1 * t)
    phase = 2 * np.pi * np.cumsum(freq * (1 + vibrato)) / SR
    if voice == 'flute':
        y = sum(a * np.sin(h * phase + .08 * np.sin(t * 8)) for h, a in [(1, 1), (2, .24), (3, .12), (4, .035), (6, .02)])
        air = sosfilt(butter(2, [1700, 6000], fs=SR, btype='bandpass', output='sos'), RNG.normal(size=len(t)))
        y += .035 * air
        attack, release = .11, .24
    elif voice == 'string':
        y = np.zeros_like(t)
        for detune in [-.0017, .0013]:
            y += sum(np.sin(h * phase * (1 + detune) + h * .1) / h ** 1.65 for h in range(1, 10)) * .38
        attack, release = .36, .5
    else:
        y = sum(np.sin(h * phase) * np.exp(-t * (1.2 + h * .7)) / h ** 1.4 for h in range(1, 8))
        attack, release = .008, .25
    envelope = np.minimum(t / attack, 1) * np.minimum(np.maximum(duration - t, 0) / release, 1)
    return (y * envelope * (1 + .025 * np.sin(t * 3.7))).astype(np.float32)


def put(mix, start, midi, duration, voice, gain, pan):
    start = max(0, start + RNG.uniform(-.018, .018))
    y = note(midi, duration, voice) * gain * RNG.uniform(.93, 1.06)
    pos = int(start * SR)
    size = min(len(y), len(mix) - pos)
    if size <= 0:
        return
    angle = (pan + 1) * np.pi / 4
    mix[pos:pos + size, 0] += y[:size] * np.cos(angle)
    mix[pos:pos + size, 1] += y[:size] * np.sin(angle)


def space(mix, loop):
    dry = mix.copy()
    for delay, gain in [(.19, .14), (.37, .10), (.61, .065), (.89, .035)]:
        shift = int(delay * SR)
        if loop:
            mix += np.roll(dry[:, ::-1], shift, axis=0) * gain
        else:
            mix[shift:] += dry[:-shift, ::-1] * gain
    mix -= mix.mean(axis=0)
    return mix


def theme(east=False):
    mix = np.zeros((48 * SR, 2), np.float32)
    # D pentatonic: a question, rising answer, higher development, tonic return.
    phrases = [
        [(74, 0, 1.5), (78, 2, .8), (81, 3, 1), (78, 4.5, 1), (76, 6, 1.5)],
        [(74, 0, 1), (76, 1.5, 1), (78, 3, 1.5), (81, 5, 1), (86, 6, 1.5)],
        [(81, 0, 1), (86, 1.5, 1), (88, 3, .75), (90, 4, .75), (88, 5, 1), (86, 6.5, 1)],
        [(81, 0, 1.5), (78, 2, 1.5), (76, 4, 1), (74, 5.5, 2.25)],
    ]
    for bar in range(16):
        start = bar * 3
        root = [50, 47, 55, 50][bar // 4]
        strength = (.048 + .003 * bar) if east else .042
        for pitch, pan in [(root, -.55), (root + 7, .5), (root + 12, .05)]:
            put(mix, start, pitch, 2.95, 'string', strength, pan)
        pattern = [0, 7, 12, 7] if east and bar >= 4 else [0, 12]
        for i, step in enumerate(pattern):
            put(mix, start + i * 3 / len(pattern), root + 12 + step, 1.15, 'pluck', .065 if east else .045, (-1) ** i * .4)
        if east and bar >= 8:
            put(mix, start + 1.5, root + 19, 1.4, 'string', .035, .65)
    for section in range(4):
        for repeat in range(2):
            phrase = phrases[section]
            for pitch, beat, length in phrase:
                put(mix, section * 12 + repeat * 6 + beat * BEAT,
                    pitch if east else pitch - 12, length * BEAT, 'flute', .15 if east else .135, -.18)
    return space(mix, True)


def bow_phrase():
    mix = np.zeros((12 * SR, 2), np.float32)
    for pitch, start, duration in [(74, 0, .7), (78, .8, .7), (81, 1.6, 1), (86, 2.8, 1.4), (81, 4.4, .9), (78, 5.5, .9), (74, 6.7, 3.2)]:
        put(mix, start, pitch, duration, 'flute', .18, -.12)
        put(mix, start, pitch - 12, duration + .3, 'pluck', .07, .3)
    for pitch, pan in [(50, -.5), (57, .5), (62, 0), (66, .25)]:
        put(mix, .1, pitch, 9.8, 'string', .065, pan)
    return space(mix, False)


def export(path, mix):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='pishan_score_') as temp:
        wav = Path(temp) / 'source.wav'
        wavfile.write(wav, SR, (np.clip(mix, -.98, .98) * 32767).astype(np.int16))
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', str(wav), '-c:a', 'libvorbis', '-q:a', '6', str(path)], check=True)
    print(f'{path}: {len(mix) / SR:.3f}s, {path.stat().st_size} bytes', flush=True)


def main():
    mountain, east, bow = theme(), theme(True), bow_phrase()
    preview = np.zeros((72 * SR, 2), np.float32)
    preview[:24 * SR] = mountain[:24 * SR]
    preview[24 * SR:60 * SR] = east[12 * SR:48 * SR]
    # Gentle transitions; preserve the whole final cadence and its decay.
    for boundary in [24, 60]:
        n = int(.4 * SR)
        preview[boundary * SR - n:boundary * SR] *= np.linspace(1, 0, n)[:, None]
    preview[60 * SR:] = bow
    preview[:SR] *= np.linspace(0, 1, SR)[:, None]
    preview[-SR:] *= np.linspace(1, 0, SR)[:, None]
    export(OUT / '劈山-配乐试听.ogg', preview)
    for name, mix in [('foothill_theme', mountain), ('east_peak_theme', east), ('bow_acquired', bow)]:
        export(ASSETS / f'{name}.ogg', mix)
    manifest = {}
    for path in [OUT / '劈山-配乐试听.ogg', *[ASSETS / f'{name}.ogg' for name in ['foothill_theme', 'east_peak_theme', 'bow_acquired']]]:
        manifest[path.name] = {'bytes': path.stat().st_size, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()}
    (ASSETS / 'original_score_manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


if __name__ == '__main__':
    main()
