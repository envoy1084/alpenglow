"""Sampled players for the score: they read a part, keep human time and play into a hall."""

import re

import numpy as np
from scipy import signal
from sources import RATE, decode, instrument

STEPS = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
# Semitones between the octave in each library's file names and scientific pitch.
SHIFT = {"piano": 0, "fiddle": 0}


def pitch(name):
    note, sharp, octave = re.fullmatch(r"([A-G])([#b]?)(-?\d)", name).groups()
    return STEPS[note] + {"#": 1, "b": -1, "": 0}[sharp] + 12 * (int(octave) + 1)


def hertz(midi):
    return 440 * 2 ** ((midi - 69) / 12)


def _cents_off(x, midi):
    """How far a take is out of tune, from its three lowest partials."""
    part = x[RATE // 5 : RATE // 5 + RATE]
    if len(part) < RATE // 2:
        return 0.0
    n = 1 << 18
    spectrum = np.abs(np.fft.rfft(part * np.hanning(len(part)), n))
    votes, weights = [], []
    for k in (1, 2, 3):
        low, high = (int(hertz(midi) * k * 2 ** (c / 1200) * n / RATE) for c in (-55, 55))
        if high >= len(spectrum):
            break
        at = low + int(np.argmax(spectrum[low : high + 1]))
        votes.append(1200 * np.log2(at * RATE / n / (hertz(midi) * k)))
        weights.append(spectrum[at])
    return float(np.average(votes, weights=weights)) if votes else 0.0


class Player:
    def __init__(self, name, held=False, attack=0.004, release=0.5, bright=9000):
        self.name, self.held, self.attack, self.release, self.bright = name, held, attack, release, bright
        self.takes = {}
        for path in instrument(name):
            note = re.search(r"(?:^|_)([A-Ga-g])(#?)(\d)_", path.name)
            midi = pitch(note[1].upper() + note[2] + note[3]) + SHIFT.get(name, 12)
            layer = re.search(r"_(?:vl|v)?(\d|mf|f|ff|p)_?", path.name[note.end() - 1 :])
            self.takes.setdefault(midi, []).append((layer[1] if layer else "1", path))
        self.cache = {}

    def _take(self, midi, loud):
        rank = {"p": 0, "mf": 1, "f": 2, "ff": 3}
        layers = sorted(self.takes[midi], key=lambda take: rank[take[0]] if take[0] in rank else int(take[0]))
        path = layers[min(len(layers) - 1, int(loud * len(layers)))][1]
        if path not in self.cache:
            x = decode(path)
            level = np.abs(signal.sosfilt(signal.butter(1, 25, fs=RATE, output="sos"), np.abs(x)))
            start = max(0, int(np.argmax(level > level.max() * (0.10 if self.held else 0.04))) - RATE // 200)
            x = x[start:]
            body = x[: int(RATE * (2.5 if self.held else 0.6))]
            self.cache[path] = (x / (np.sqrt(np.mean(body**2)) + 1e-9) * 0.1, _cents_off(x, midi))
        return self.cache[path]

    def play(self, midi, seconds, loud, tune=0.0):
        """One note. `tune` is in cents, for natural harmonics."""
        root = min(self.takes, key=lambda m: (abs(m - midi), m))
        x, off = self._take(root, loud)
        speed = 2 ** ((midi - root + (tune - off) / 100) / 12)
        n = min(int((seconds + self.release) * RATE), int((len(x) - 4) / speed))
        at = np.arange(n) * speed
        i = at.astype(int)
        t = at - i
        # Cubic, so transposed takes keep their treble clean.
        a, b, c, d = x[np.maximum(i - 1, 0)], x[i], x[i + 1], x[i + 2]
        y = b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)))
        shape = np.ones(n)
        rise = min(n, int(self.attack * RATE))
        shape[:rise] = np.sin(np.linspace(0, np.pi / 2, rise)) ** 2
        fall = min(n, int(self.release * RATE))
        if self.held:
            # The bow leans into the middle of a long note.
            shape *= 0.86 + 0.14 * np.sin(np.pi * np.clip(np.arange(n) / max(1, n - fall), 0, 1))
            shape[-fall:] *= np.cos(np.linspace(0, np.pi / 2, fall)) ** 2
        else:
            shape[-fall:] *= np.exp(-np.linspace(0, 6, fall)) * np.linspace(1, 0, fall) ** 0.3
        cut = min(0.45 * RATE, max(900, self.bright * (0.35 + 0.9 * loud) * (0.7 + 0.6 * (midi - 48) / 36)))
        y = signal.sosfilt(signal.butter(1, cut, fs=RATE, output="sos"), y * shape)
        return y * (0.05 + 1.15 * loud**1.5)


def hall(seconds, rng, damping=5200, first=0.018, echoes=()):
    """Stereo answer of a hall: sparse early reflections, then a tail whose treble dies first."""
    n = int((seconds * 1.25 + 0.1) * RATE)
    t = np.arange(n) / RATE
    out = np.zeros((n, 2))
    edges = [120, 400, 1200, 3000, 7000, 14000]
    for side in range(2):
        noise = rng.normal(size=n)
        for k, (low, high) in enumerate(zip(edges, edges[1:])):
            fall = seconds / (1 + (np.sqrt(low * high) / damping) ** 1.3) * (0.9 if k == 0 else 1)
            band = signal.sosfilt(signal.butter(2, [low, high], "band", fs=RATE, output="sos"), noise)
            out[:, side] += band * np.exp(-6.91 * t / fall)
        grow = np.clip((t - first) / 0.07, 0, 1) ** 1.2
        out[:, side] *= grow
        for _ in range(9):
            at = int((first + rng.uniform(0, 0.07)) * RATE)
            out[at, side] += rng.choice([-1, 1]) * rng.uniform(0.8, 2.6) * np.exp(-at / RATE / 0.05)
    out /= np.sqrt((out**2).sum(0, keepdims=True))
    for delay, level, cutoff, lean in echoes:
        at = int(delay * RATE)
        soft = signal.sosfilt(signal.butter(2, cutoff, fs=RATE, output="sos"), out[: n - at], axis=0)
        out[at:] += soft * level * np.array([1 - lean, 1 + lean])
    return out


def place(dry, pan, answer, wet):
    """Mono player to stereo: a little delay and level between the ears, and the hall around it."""
    late = int(abs(pan) * 0.00045 * RATE)
    left, right = np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)
    near = np.stack([np.roll(dry, late if pan > 0 else 0) * left, np.roll(dry, late if pan < 0 else 0) * right], 1)
    far = np.stack([signal.fftconvolve(dry, answer[:, s])[: len(dry)] for s in range(2)], 1)
    return near * (1 - wet * 0.55) + far * wet
