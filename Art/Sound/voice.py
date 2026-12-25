"""Cut and level Lena's lines, and give each line of the trips the time it takes to say.

Run from the repository root with the folder of the chosen takes: voice.py research/scratchpad/voice/chosen. A take
carries the name the game looks for (see Game/Sound/LeadVoice.swift). Writes 16 bit mono clips to Assets/Sound/Voice.
"""

import json
import re
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np
from clips import band, fade
from sources import OUT, RATE

rng = np.random.default_rng(1084)
TRIPS = [Path("App/Resources/Trip.json"), Path("App/Resources/Lesson.json")]
# Speech stands at this level, whatever the take came with. Quiet words stay a little quieter.
LEVEL = 0.085
QUIET = 0.4


def read(path):
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
        capture_output=True, check=True,
    ).stdout  # fmt: skip
    return np.frombuffer(raw, np.float32).astype(np.float64)


def loudness(x, size=RATE // 50):
    return np.sqrt(np.mean(x[: len(x) // size * size].reshape(-1, size) ** 2, 1))


def master(x):
    x = band(x, 75)
    level = loudness(x)
    heard = np.flatnonzero(level > level.max() * 0.018)
    step = RATE // 50
    # A breath before the first word belongs to it.
    x = x[max(0, heard[0] * step - RATE // 25) : (heard[-1] + 1) * step + RATE // 8]
    level = loudness(x)
    speech = np.sqrt(np.mean(level[level > level.max() * 0.2] ** 2))
    x = x * (LEVEL / speech) ** (1 - QUIET * (speech < 0.03))
    # Peaks bend softly instead of clipping.
    x = np.where(np.abs(x) < 0.5, x, np.sign(x) * (0.5 + 0.4 * np.tanh((np.abs(x) - 0.5) / 0.4)))
    return fade(x, 0.008, 0.09)


def save(name, x):
    data = np.round(x * 32767 + rng.uniform(-0.5, 0.5, len(x)) + rng.uniform(-0.5, 0.5, len(x)))
    folder = OUT / "Voice"
    folder.mkdir(parents=True, exist_ok=True)
    with wave.open(str(folder / f"{name}.wav"), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(np.clip(data, -32768, 32767).astype("<i2").tobytes())


def name(line):
    return re.sub(r"[^a-z0-9]+", "-", line.lower().replace("’", "")).strip("-")


def spoken(line):
    """Every way a line can be said."""
    if "{" not in line:
        return [line]
    other = {"left": "right", "right": "left"}
    return [
        line.replace("{side}", way).replace("{turn}", way).replace("{far}", other[way]) for way in ("left", "right")
    ]


def main(folder):
    lengths = {}
    for take in sorted(Path(folder).glob("*.wav")):
        clip = master(read(take))
        save(take.stem, clip)
        lengths[take.stem] = len(clip) / RATE
    for trip in TRIPS:
        text = trip.read_text()

        def timed(match):
            line = json.loads(match[1])
            missing = [name(way) for way in spoken(line) if name(way) not in lengths]
            if missing:
                print("not spoken:", *missing)
                return match[0]
            said = max(lengths[name(way)] for way in spoken(line))
            # Who reads along needs some time for every letter.
            return f'{match[1]}{match[2]}{max(said + 0.3, 0.6 + 0.073 * len(line)):.1f}'

        trip.write_text(re.sub(r'(?<="text": )("(?:[^"\\]|\\.)*")(,\s*"seconds": )[\d.]+', timed, text))
    print(len(lengths), "lines,", round(sum(lengths.values())), "seconds")


if __name__ == "__main__":
    main(sys.argv[1])
