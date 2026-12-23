"""The score of Alpenglow: original pieces, played and mixed to four stems each.

Run from the repository root. Writes Assets/Sound/Score/<Piece>-<stem>.m4a. Every piece grows from one call, sol RE do mi,
which an alphorn can play on its natural harmonics 6, 9, 8 and 10.

Parts are written as "D5:2 E5:1 | ...": pitch and length in beats, r rests, - holds on, bars only for the eye.
"""

import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np
from players import Player, hall, pitch, place
from scipy import signal
from sources import OUT, RATE

STEMS = ["keys", "strings", "plucked", "horn"]


class Piece:
    def __init__(self, name, tempo, bar, seed, free=0.0):
        """`free` is the share of the tempo a phrase may give and take. Above 0 the melody also leans on its high notes."""
        self.name, self.tempo, self.bar, self.free = name, tempo, bar, free
        self.rng = np.random.default_rng(seed)
        self.sections = []

    def section(self, bars, loud, slow=0.10, pace=1.0, breath=0.0, **parts):
        """`loud` is one level or several, spread evenly over the section and joined by hairpins. `slow` is how much the
        players ease off in the last bar, `pace` a tempo of its own, `breath` seconds of waiting before the next section.
        Parts are (text, level) or lists of them."""
        self.sections.append((bars, loud, slow, pace, breath, parts))

    def clock(self):
        """Seconds at every sixteenth of a beat, breathing within each section."""
        times, now = [2.0], 2.0
        self.starts = []
        for bars, _, slow, pace, breath, _ in self.sections:
            self.starts.append((len(times) - 1) / 16)
            steps = bars * self.bar * 16
            for i in range(steps):
                part = i / steps
                sway = 1 + 0.035 * np.sin(2 * np.pi * part * bars / 4 - 0.6)
                last = np.clip((i - (steps - self.bar * 16)) / (self.bar * 16), 0, 1)
                if self.free:
                    # A phrase starts broadly, moves on towards its third bar and takes its time to land.
                    phrase = part * bars % 4 / 4
                    sway *= 1 + self.free * (np.sin(np.pi * phrase**0.85) * 1.5 - 1 - 0.8 * max(0, phrase - 0.86) / 0.14)
                now += 60 / (self.tempo * pace) / 16 / (sway * (1 - slow * last**1.5))
                times.append(now)
            now += breath
            times[-1] = now
        self.times = np.array(times + [now + 30 * (i + 1) / 480 for i in range(480)])

    def when(self, beat):
        return float(np.interp(beat * 16, np.arange(len(self.times)), self.times))


def read(text):
    """Notes as (beat, length, [pitches])."""
    notes, beat = [], 0.0
    for word in text.replace("|", " ").split():
        names, length = word.split(":")
        length = float(length)
        if names == "-":
            start, old, pitches = notes[-1]
            notes[-1] = (start, old + length, pitches)
        elif names != "r":
            notes.append((beat, length, [pitch(n) for n in names.split("+")]))
        beat += length
    return notes, beat


def broken(chords, shape, step):
    """Turn "D2+A2+F#3" chords into a figure. `shape` indexes the chord's notes, None rests."""
    out = []
    for word in chords.replace("|", " ").split():
        names, length = word.split(":")
        names = names.split("+")
        for i in range(round(float(length) / step)):
            k = shape[i % len(shape)]
            out.append(f"r:{step}" if k is None or k >= len(names) else f"{names[k]}:{step}")
    return " ".join(out)


# Which player, stem, place from left to right, share of hall, level, seconds early or late, and whether a pedal holds.
CAST = {
    "tune": ("piano", "keys", 0.10, 0.34, 1.05, -0.008, True),
    "left": ("piano", "keys", -0.18, 0.32, 0.48, 0.006, True),
    "zither": ("zither", "keys", 0.05, 0.30, 0.95, -0.004, True),
    "violin": ("violin", "strings", -0.42, 0.42, 0.20, -0.05, False),
    "viola": ("viola", "strings", 0.18, 0.42, 0.18, -0.05, False),
    "cello": ("cello", "strings", 0.40, 0.40, 0.23, -0.05, False),
    "bass": ("bass", "strings", 0.52, 0.36, 0.23, -0.04, False),
    "fiddle": ("fiddle", "strings", -0.12, 0.50, 0.26, -0.04, False),
    "harp": ("harp", "plucked", -0.34, 0.40, 0.42, 0.0, True),
    "psaltery": ("psaltery", "plucked", 0.36, 0.44, 0.30, 0.004, True),
    "horn": ("horn", "horn", 0.22, 0.86, 0.40, 0.0, False),
}

# Harmonics 3 to 12 of an alphorn against equal temperament, in cents, by semitones above its fundamental.
NATURAL = {19: 2, 24: 0, 28: -14, 31: 2, 34: -31, 36: 0, 38: 4, 40: -14, 42: -49, 43: 2}

_players = {}


def player(name):
    if name not in _players:
        held = dict(held=True)
        _players[name] = {
            "piano": lambda: Player("piano", release=0.7, bright=3000),
            "zither": lambda: Player("zither", release=0.9, bright=5200),
            "harp": lambda: Player("harp", release=1.0, bright=5200),
            "psaltery": lambda: Player("psaltery", release=1.2, bright=6000),
            "violin": lambda: Player("violin", attack=0.38, release=0.55, bright=4200, **held),
            "viola": lambda: Player("viola", attack=0.36, release=0.55, bright=3600, **held),
            "cello": lambda: Player("cello", attack=0.30, release=0.55, bright=3200, **held),
            "bass": lambda: Player("bass", attack=0.30, release=0.6, bright=2200, **held),
            "fiddle": lambda: Player("fiddle", attack=0.16, release=0.35, bright=4600, **held),
            "horn": lambda: Player("horn", attack=0.09, release=0.35, bright=1900, **held),
        }[name]()
    return _players[name]


def perform(piece, horn_root=None):
    piece.clock()
    rng = piece.rng
    length = int((piece.times[-481] + 9) * RATE)
    dry = {}
    for (bars, loud, _, _, _, parts), start in zip(piece.sections, piece.starts):
        levels = np.atleast_1d(loud)
        corners = np.linspace(0, bars * piece.bar, len(levels)) if len(levels) > 1 else [0]
        for role, versions in parts.items():
            for text, level in versions if isinstance(versions, list) else [versions]:
                notes, beats = read(text)
                if abs(beats - bars * piece.bar) > 1e-6:
                    sys.exit(f"{piece.name}: {role} has {beats} beats, wants {bars * piece.bar}: {text[:60]}")
                name, _, _, _, gain, lean, pedal = CAST[role]
                out = dry.setdefault(role, np.zeros(length))
                drift = 0.0
                middle = np.mean([p for _, _, chord in notes for p in chord]) if notes else 0
                for index, (beat, held, pitches) in enumerate(notes):
                    # Phrases of four bars swell and settle. The players drift together and find each other again.
                    phrase = (beat / piece.bar % 4) / 4
                    force = np.interp(beat, corners, levels) * level * (0.84 + 0.24 * np.sin(np.pi * min(1, phrase * 1.15)))
                    force *= 1.06 if beat % piece.bar < 1e-6 else rng.normal(0.97, 0.045)
                    if piece.free and role in ("tune", "violin", "fiddle", "horn"):
                        force *= 1 + 0.018 * np.clip(max(pitches) - middle, -10, 10)
                    drift = 0.7 * drift + rng.normal(0, 0.007)
                    until = beat + held
                    if pedal:
                        # The pedal keeps a note until the harmony moves on with the bar.
                        until = max(until, (int(beat / piece.bar + 1e-6) + 1) * piece.bar)
                        # It lifts for a neighbour a semitone away, which would smear.
                        for later, _, others in notes[index + 1 :]:
                            if later >= until:
                                break
                            if any(abs(a - b) % 12 in (1, 11) for a in pitches for b in others):
                                until = later
                    t0 = piece.when(start + beat)
                    seconds = piece.when(start + until) - t0 + (0.12 if not pedal else 0.05)
                    for k, midi in enumerate(pitches):
                        tune = NATURAL.get(midi - horn_root, 0) if role == "horn" else 0
                        roll = 0.028 * k if pedal else 0.012 * k
                        y = player(name).play(midi, seconds, float(np.clip(force, 0.05, 1)), tune)
                        at = max(0, int((t0 + lean + drift + roll) * RATE))
                        y = y[: length - at]
                        out[at : at + len(y)] += y * gain
    room = hall(2.7, rng)
    valley = hall(4.2, rng, damping=2600, first=0.09, echoes=[(0.92, 0.42, 1500, 0.4), (1.75, 0.24, 1000, -0.5)])
    stems = {s: np.zeros((length, 2)) for s in STEMS}
    for role, x in dry.items():
        _, stem, pan, wet, *_ = CAST[role]
        stems[stem] += place(x, pan, valley if role == "horn" else room, wet)
    return stems


def measure(x):
    """Integrated loudness and true peak by EBU R128."""
    raw = x.astype("<f4").tobytes()
    command = ["ffmpeg", "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", "-"]
    text = subprocess.run([*command, "-af", "ebur128=peak=true", "-f", "null", "-"], input=raw, capture_output=True)
    tail = text.stderr.decode().split("Summary:")[-1]
    value = lambda key: float(tail.split(key)[1].split()[0])
    return value("I:"), value("Peak:")


def lifted(stems):
    """Brings the quiet pages up towards the loud ones over many bars, as the lake would cover them."""
    hop = RATE // 4
    total = sum(stems.values()).mean(1)
    power = (total[: len(total) // hop * hop].reshape(-1, hop) ** 2).mean(1)
    level = 10 * np.log10(signal.convolve(np.pad(power, 12, "edge"), signal.windows.hann(25) / 12, "valid") + 1e-12)
    gain = np.clip((np.percentile(level, 90) - level) * 0.5, 0, 10)
    curve = np.interp(np.arange(len(total)), np.arange(len(gain)) * hop + hop / 2, gain)
    return {stem: x * 10 ** (curve[:, None] / 20) for stem, x in stems.items()}


def write(piece, stems, target=-20.0):
    total = sum(stems.values())
    loud, peak = measure(total)
    gain = min(10 ** ((target - loud) / 20), 10 ** ((-3 - peak) / 20))
    folder = OUT / "Score"
    folder.mkdir(parents=True, exist_ok=True)
    end = len(total)
    for stem, x in stems.items():
        x = x * gain
        x[-RATE * 3 :] *= np.linspace(1, 0, RATE * 3)[:, None] ** 2
        with tempfile.TemporaryDirectory() as scratch:
            path = Path(scratch) / "stem.wav"
            with wave.open(str(path), "wb") as f:
                f.setnchannels(2)
                f.setsampwidth(2)
                f.setframerate(RATE)
                noise = piece.rng.uniform(-0.5, 0.5, x.shape) + piece.rng.uniform(-0.5, 0.5, x.shape)
                f.writeframes(np.clip(np.round(x * 32767 + noise), -32768, 32767).astype("<i2").tobytes())
            subprocess.run(
                ["afconvert", "-f", "m4af", "-d", "aac", "-b", "160000", "-q", "127", str(path),
                 str(folder / f"{piece.name}-{stem}.m4a")], check=True)  # fmt: skip
    print(f"{piece.name}: {end / RATE:.0f} s, {loud + 20 * np.log10(gain):.1f} LUFS, "
          f"peak {peak + 20 * np.log10(gain):.1f} dB", flush=True)  # fmt: skip


if __name__ == "__main__":
    from hours import HOURS
    from pieces import PIECES

    wanted = sys.argv[1:]
    for make in PIECES + HOURS:
        piece, horn_root = make()
        if not wanted or piece.name in wanted:
            stems = perform(piece, horn_root)
            write(piece, lifted(stems) if piece.free else stems)
