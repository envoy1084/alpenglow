"""Cut and clean the field recordings and model the bells, horn, knocks and interface sounds.

Run from the repository root, with the names of the groups to make or none for all. Writes 16 bit mono clips to Assets/Sound/Clips, numbered per sound: Chaffinch-1.wav.
"""

import sys
import wave

import numpy as np
from players import Player, hall, pitch
from scipy import signal
from sources import OUT, RATE, decode, recording

rng = np.random.default_rng(1084)


def band(x, low=None, high=None, order=4):
    if low:
        x = signal.sosfiltfilt(signal.butter(order, low, "high", fs=RATE, output="sos"), x)
    if high:
        x = signal.sosfiltfilt(signal.butter(order, high, "low", fs=RATE, output="sos"), x)
    return x


def gate(x, noise, strength=2.2, floor=0.02):
    """Take a steady noise out bin by bin. `noise` is a stretch of the same recording without the subject."""
    size = dict(nperseg=1024, noverlap=768)
    _, _, z = signal.stft(x, RATE, **size)
    _, _, n = signal.stft(noise, RATE, **size)
    level = np.sqrt(np.median(np.abs(n) ** 2, 1, keepdims=True)) * strength
    share = np.clip(1 - (level / (np.abs(z) + 1e-12)) ** 2, floor, 1)
    share = signal.convolve2d(share, np.ones((3, 5)) / 15, "same", "symm")
    return signal.istft(z * share, RATE, **size)[1][: len(x)]


def fade(x, rise=0.01, fall=0.06):
    a, b = int(rise * RATE), int(fall * RATE)
    x = x.copy()
    x[:a] *= np.sin(np.linspace(0, np.pi / 2, a)) ** 2
    x[-b:] *= np.cos(np.linspace(0, np.pi / 2, b)) ** 2
    return x


def save(name, number, x, peak=0.7):
    x = x / np.abs(x).max() * peak
    data = np.round(x * 32767 + rng.uniform(-0.5, 0.5, len(x)) + rng.uniform(-0.5, 0.5, len(x)))
    folder = OUT / "Clips"
    folder.mkdir(parents=True, exist_ok=True)
    with wave.open(str(folder / f"{name}-{number}.wav"), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(np.clip(data, -32768, 32767).astype("<i2").tobytes())


# sound: (low and high cut in Hz, [(recording, from, to)]). Seconds.
CALLS = {
    "Chaffinch": (1800, 9500, [
        ("chaffinch1", 2.6, 4.85), ("chaffinch1", 5.15, 7.7), ("chaffinch2", 2.05, 4.4), ("chaffinch3", 1.1, 4.4)]),
    "ChaffinchCall": (2400, 6500, [("chaffinchcall", 0.1, 0.75), ("chaffinchcall", 1.9, 2.6)]),
    "Blackbird": (1300, 9000, [
        ("blackbird1", 0.5, 4.85), ("blackbird1", 7.2, 10.3), ("blackbird2", 2.7, 5.5), ("blackbird2", 8.0, 10.9),
        ("blackbird3", 6.1, 9.3)]),
    "Redstart": (2300, 9000, [("redstart1", 1.1, 5.5), ("redstart2", 5.4, 9.3)]),
    "RedstartCall": (3500, 7000, [("redstartcall", 0.05, 1.8), ("redstartcall", 2.7, 4.6)]),
    "Kite": (1100, 7000, [
        ("kite1", 1.1, 2.2), ("kite1", 2.45, 3.65), ("kite1", 4.0, 5.05), ("kite1", 5.35, 6.5), ("kite2", 5.2, 7.4)]),
    "Coot": (900, 9000, [
        ("coot1", 1.4, 2.0), ("coot1", 3.4, 4.05), ("coot2", 2.0, 2.75), ("coot2", 4.1, 4.95), ("coot3", 2.95, 3.4)]),
    "Grebe": (900, 4500, [("grebe", 0.3, 1.6), ("grebe", 10.2, 11.6)]),
    "Mallard": (350, 6500, [("mallard1", 0.6, 5.0), ("mallard2", 0.1, 3.8)]),
    "Wagtail": (2800, 11000, [
        ("wagtail1", 0.45, 1.0), ("wagtail1", 2.0, 2.6), ("wagtail1", 4.3, 5.0), ("wagtail2", 0.9, 1.5),
        ("wagtail2", 4.6, 5.3)]),
    "Raven": (300, 8000, [("raven", 1.4, 3.4)]),
    "Owl": (620, 1150, [("owl", 0.7, 2.4), ("owl", 4.4, 6.1), ("owl", 8.4, 11.2)]),
}  # fmt: skip

# Long stretches the game reads in small random grains.
BEDS = {
    "Trickle": ("trickle", 0.5, 32.0, 250, None),
    "Stream": ("stream", 1.0, 40.0, 90, None),
    "LakeWash": ("lake", 96.0, 136.0, 90, None),
    "Rain": ("rain", 60.0, 74.0, 700, None),
    "Herd": ("cows", 0.3, 28.4, 420, 6500),
    "Cricket": ("cricket1", 3.3, 7.4, 3400, None),
    "MeadowCricket": ("cricket2", 1.0, 11.5, 3400, None),
    "BushCricket": ("bushcricket", 6.45, 8.6, 6500, None),
}

THUNDER = [("storm2", 94, 112), ("storm2", 224, 243), ("storm3", 46, 66), ("storm3", 183, 206), ("storm1", 154, 178)]


def recordings():
    for name, (low, high, cuts) in CALLS.items():
        for number, (source, start, end) in enumerate(cuts, 1):
            whole = band(recording(source), low, min(high, 0.49 * RATE))
            x = whole[int(start * RATE) : int(end * RATE)]
            # The quietest second of the take shows the noise.
            step = RATE // 4
            power = np.array([np.std(whole[i : i + step]) for i in range(RATE // 2, len(whole) - step, step)])
            # Digital silence is not the noise under the bird.
            power[power < 1e-5] = np.inf
            quiet = np.argsort(power)[: max(2, len(power) // 6)]
            noise = np.concatenate([whole[RATE // 2 + i * step :][:step] for i in quiet])
            save(name, number, fade(gate(x, noise), 0.02, 0.12))
    for name, (source, start, end, low, high) in BEDS.items():
        x = band(recording(source), low, high)[int(start * RATE) : int(end * RATE)]
        x /= np.std(x)
        save(name, 1, fade(np.tanh(x / 6) * 6, 0.02, 0.02), 0.9)
    for number, (source, start, end) in enumerate(THUNDER, 1):
        x = recording(source)
        rain = x[20 * RATE : 28 * RATE]
        cut = gate(x[start * RATE : end * RATE], rain, 3.0, 0.004)
        # The game adds the flight time of the sound, so the clip starts at the first crack.
        rise = signal.sosfilt(signal.butter(1, 6, fs=RATE, output="sos"), np.abs(cut))
        cut = cut[max(0, int(np.argmax(rise > 0.22 * rise.max())) - RATE // 4) :]
        save("Thunder", number, fade(band(cut, 22), 0.02, 3.0), 0.9)


def strokes():
    """Four contacts per force, ordered by the energy in the spray. Leave the pull to the blade model."""
    kayak = recording("kayak")
    for force, peaks in enumerate((
        (2.90, 4.38, 8.30, 10.92),
        (0.60, 2.14, 5.18, 24.36),
        (7.32, 13.18, 20.58, 24.98),
        (9.66, 11.64, 15.86, 27.22),
    )):
        for index, peak in enumerate(peaks, 1):
            start = round((peak - 0.035) * RATE)
            water = kayak[start : start + round(0.24 * RATE)]
            if len(water) < round(0.24 * RATE):
                raise ValueError("The kayak recording is incomplete.")
            save(f"Blade{force}", index, fade(band(water, 280, 15000), 0.015, 0.14))


# Single pulls of a blade: (take, from, to). The soft ones roll dark water, the hard ones break it up.
PULLS = {
    "PullSoft": [
        ("swirl-1", 3.60, 4.46), ("swirl-1", 5.40, 6.25), ("swirl-1", 6.56, 7.42), ("swirl-1", 7.58, 8.50),
        ("swirl-1", 8.96, 9.82), ("swirl-1", 10.20, 11.04), ("swirl-2", 6.36, 7.28), ("swirl-4", 3.42, 4.52),
        ("swirl-4", 5.52, 6.64), ("swirl-4", 7.50, 8.50), ("swirl-4", 9.26, 10.30)],
    "PullHard": [
        ("strokes-4", 5.20, 6.16), ("strokes-4", 6.56, 7.46), ("strokes-4", 8.00, 8.88), ("strokes-4", 9.40, 10.38),
        ("strokes-4", 10.88, 11.80), ("strokes-3", 3.86, 5.20)],
}  # fmt: skip
SLAPS = [
    ("slap-1", 6.82, 7.30), ("slap-1", 8.57, 9.05), ("slap-2", 3.30, 3.80), ("slap-2", 5.36, 6.05),
    ("slap-3", 3.81, 4.45), ("slap-4", 5.54, 6.20)]  # fmt: skip


def paddling():
    """What the lake does around a blade: the pull, the eddies behind it, a flat slap, and drops. And water at the bow."""
    for name, cuts in PULLS.items():
        for number, (take, start, end) in enumerate(cuts, 1):
            whole = band(recording(take), 130, 13000)
            power = np.convolve(whole**2, np.ones(RATE // 4) / (RATE // 4), "valid")
            still = int(np.argmin(np.where(power > 1e-10, power, np.inf)))
            x = gate(whole, whole[still : still + RATE // 4], 1.8, 0.05)[int(start * RATE) : int(end * RATE)]
            x = fade(x, 0.05, 0.2)
            # Alike in loudness, so that the force of the stroke alone decides it.
            x *= 0.16 / np.sqrt(np.mean(np.sort(x**2)[len(x) // 2 :]))
            save(name, number, np.tanh(x / 0.8) * 0.8, min(0.9, np.abs(np.tanh(x / 0.8) * 0.8).max()))
    for number, (take, start, end) in enumerate(SLAPS, 1):
        save("Slap", number, fade(band(recording(take), 90, 14000)[int(start * RATE) : int(end * RATE)], 0.002, 0.2), 0.8)
    for name, takes, low, high in (
        ("Swirl", [("swirl-3", 4.2, 11.0)], 130, 9000),
        ("Bow", [("bow-2", 0.3, 19.7), ("bow-3", 0.3, 19.7)], 170, 11000),
    ):
        x = np.concatenate([level(band(recording(t)[int(a * RATE) : int(b * RATE)], low, high), 0.8, 0.6) for t, a, b in takes])
        x = np.tanh(x / np.std(x) / 5) * 5 * 0.14
        save(name, 1, fade(x, 0.02, 0.02), np.abs(x).max())
    number = 0
    for take in range(1, 5):
        x = band(recording(f"drips-{take}"), 600, 14000)
        loud = np.sqrt(np.convolve(x**2, np.ones(480) / 480, "same"))
        peaks, _ = signal.find_peaks(loud, height=8 * np.median(loud), distance=int(0.35 * RATE))
        for peak in peaks[:4]:
            start = max(0, peak - int(0.02 * RATE))
            number += 1
            save("Drop", number, fade(x[start : start + int(0.2 * RATE)], 0.004, 0.12), 0.6)


def level(x, seconds=0.6, share=0.8):
    """Take the slow rise and fall out of a bed. The gusts of the game bring their own."""
    power = signal.sosfiltfilt(signal.butter(1, 1 / seconds, fs=RATE, output="sos"), x**2)
    return x / np.sqrt(np.maximum(power, 1e-3 * power.max())) ** share


def weather():
    """Air in needles and leaves, past the ears and over the ridges, and water that laps on a boat."""
    for name, source, start, end, low, high in (
        ("Needles", "needles", 0.5, 29.5, 140, 9000),
        ("Leaves", "leaves", 0.5, 29.5, 420, 15000),
        ("Breeze", "breeze", 0.5, 24.5, 70, 2600),
        ("Ridge", "ridge", 0.5, 17.2, 90, 1800),
        ("Lapping", "lapping", 0.1, 9.9, 170, 11000),
    ):
        x = band(recording(source)[int(start * RATE) : int(end * RATE)], low, high)
        x = level(x) if name != "Lapping" else level(x, 1.5, 0.4)
        x /= np.std(x)
        # The same loudness for every bed, whatever its peaks are.
        x = np.tanh(x / 5) * 5 * 0.14
        save(name, 1, fade(x, 0.02, 0.02), np.abs(x).max())


def ring(partials, seconds, strike=0.0008):
    """Sum of decaying modes: (Hz, level, seconds to fall 60 dB)."""
    t = np.arange(int(seconds * RATE)) / RATE
    x = np.zeros_like(t)
    for hertz, level, fall in partials:
        x += level * np.exp(-6.91 * t / fall) * np.sin(2 * np.pi * hertz * t + rng.uniform(0, 2 * np.pi))
    return x * np.clip(t / strike, 0, 1)


def cow_bells():
    """Forged sheet bells (Treicheln, dull and clanking) and small cast bells (bright), several blows of each."""
    number = 0
    for root, cast in [(410, False), (505, False), (620, False), (365, False), (880, True), (1090, True)]:
        ratios = [1, 2.0, 2.41, 3.0, 4.1, 5.4, 6.7] if cast else [1, 1.47, 2.09, 2.56, 3.39, 4.22, 5.7, 7.3]
        for _ in range(3):
            force = rng.uniform(0.5, 1)
            modes = []
            for k, ratio in enumerate(ratios):
                hertz = root * ratio * rng.normal(1, 0.0015)
                fall = (1.9 if cast else 0.62) / (1 + 0.55 * k)
                level = rng.uniform(0.5, 1) * force ** (0.4 * k) / (1 + 0.35 * k)
                modes += [(hertz, level, fall), (hertz * rng.uniform(1.002, 1.006), level * 0.6, fall * 0.9)]
            x = ring(modes, 2.4 if cast else 1.0, 0.0004)
            clack = band(rng.normal(size=len(x)), 1500, 9000) * np.exp(-np.arange(len(x)) / RATE / 0.004)
            number += 1
            save("CowBell", number, fade(x / np.abs(x).max() + clack * 0.25, 0.0005, 0.2))


def church_bell():
    """A village bell near A flat 4: hum, prime, tierce, quint, nominal and the upper partials of a minor third bell."""
    prime = 415.3
    partials = [(0.5, 0.55, 17), (1.0, 0.75, 9), (1.189, 0.9, 7.5), (1.5, 0.25, 4), (2.0, 1.0, 5), (2.52, 0.35, 2.4),
                (3.01, 0.5, 2.6), (4.17, 0.4, 1.5), (5.43, 0.28, 0.9), (6.8, 0.16, 0.6)]  # fmt: skip
    for number in (1, 2, 3):
        modes = []
        for ratio, level, fall in partials:
            level *= rng.uniform(0.85, 1.15)
            # Castings are never quite round, so every partial beats slowly.
            modes += [(prime * ratio, level, fall), (prime * ratio + rng.uniform(0.25, 0.8), level * 0.45, fall)]
        x = ring(modes, 12, 0.002)
        clapper = band(rng.normal(size=len(x)), 900, 5000) * np.exp(-np.arange(len(x)) / RATE / 0.012)
        save("ChurchBell", number, fade(x / np.abs(x).max() + clapper * 0.12, 0.001, 2.5))


def steamer():
    """Three-note steam whistle of a lake paddle steamer: closed pipes, so odd harmonics, with breath and a sag."""
    for number, length in ((1, 3.4), (2, 1.3)):
        t = np.arange(int((length + 1.2) * RATE)) / RATE
        press = np.clip(t / 0.16, 0, 1) ** 1.5 * np.clip((length - t) / 0.35 + 1, 0, 1) ** 1.3
        x = np.zeros_like(t)
        for hertz, level in ((311.1, 1.0), (369.0, 0.8), (466.6, 0.75)):
            sag = 1 - 0.035 * (1 - press) + 0.0016 * np.sin(2 * np.pi * 5.3 * t + hertz)
            turn = 2 * np.pi * np.cumsum(hertz * sag) / RATE
            for k, h in enumerate((1, 2, 3, 5, 7)):
                x += level * [1, 0.12, 0.42, 0.16, 0.07][k] * np.sin(h * turn + rng.uniform(0, 6)) * press ** (1 + k / 2)
        hiss = band(rng.normal(size=len(t)), 700, 7000) * (press * 0.22 + 0.1 * (t < length + 0.5) * (t > 0.02))
        save("Steamer", number, fade(x / 3 + hiss, 0.03, 0.3))


def knocks():
    """Hull against rock and timber, felt through a 4.3 m composite shell."""
    shell = [(74, 1, 0.24), (118, 0.9, 0.2), (171, 0.7, 0.15), (243, 0.55, 0.11), (356, 0.35, 0.08), (560, 0.2, 0.05)]
    other = {
        "BumpWood": [(210, 0.8, 0.16), (395, 0.6, 0.1), (690, 0.3, 0.06), (1180, 0.12, 0.04)],
        "BumpRock": [(980, 0.25, 0.03), (1730, 0.25, 0.025), (2900, 0.2, 0.018), (4600, 0.12, 0.012)],
    }
    for name, extra in other.items():
        for number in range(1, 5):
            modes = [(f * rng.normal(1, 0.05), a * rng.uniform(0.5, 1.2), d) for f, a, d in shell + extra]
            x = ring(modes, 0.6, 0.0015 if name == "BumpWood" else 0.0006)
            if name == "BumpRock":
                late = int(rng.uniform(0.03, 0.09) * RATE)
                x[late:] += 0.4 * x[:-late]
            grit = band(rng.normal(size=len(x)), 300, 3500) * np.exp(-np.arange(len(x)) / RATE / 0.02)
            save(name, number, fade(x / np.abs(x).max() + 0.2 * grit, 0.0005, 0.1))


def scrape():
    """Keel over gravel: thousands of small stone knocks through the hull."""
    n = 7 * RATE
    x = np.zeros(n + RATE)
    for _ in range(5200):
        at = int(rng.uniform(0, n))
        hertz = np.exp(rng.uniform(np.log(500), np.log(6500)))
        size = int(0.03 * RATE)
        t = np.arange(size) / RATE
        x[at : at + size] += rng.pareto(2.2) * np.exp(-t / rng.uniform(0.0008, 0.005)) * np.sin(2 * np.pi * hertz * t)
    x = np.tanh(x / (3 * x.std()))
    hull = sum(signal.lfilter(*signal.iirpeak(f, 5, RATE), x) for f in (128, 236, 410))
    save("Scrape", 1, fade((x * 0.45 + hull * 2.2)[:n], 0.02, 0.02))


def body():
    """Breath through nose and lips, and the rub of a nylon jacket."""
    for number in range(1, 9):
        out = number > 4
        length = rng.uniform(0.7, 0.95) if out else rng.uniform(0.5, 0.7)
        t = np.arange(int(length * RATE)) / RATE / length
        air = rng.normal(size=len(t))
        x = np.zeros_like(t)
        throat = [(620, 1), (1500, 0.8), (2700, 0.5)] if out else [(1150, 0.6), (2300, 1), (4300, 0.7)]
        for hertz, level in throat:
            x += level * signal.lfilter(*signal.iirpeak(hertz * rng.normal(1, 0.06), 1.4, RATE), air)
        shape = np.sin(np.pi * t ** (0.55 if out else 0.8)) ** 1.6
        save("BreathOut" if out else "BreathIn", number - 4 if out else number, band(x * shape, 300, 9000), 0.5)
    n = 6 * RATE
    creases = rng.random(n) < 90 / RATE
    snaps = signal.fftconvolve(creases * rng.pareto(2.5, n), np.exp(-np.arange(400) / 90))[:n]
    x = band(rng.normal(size=n), 900, 9500) * (0.35 + signal.fftconvolve(snaps, np.hanning(900), "same") * 0.05)
    save("Cloth", 1, fade(np.tanh(x / x.std() / 3), 0.02, 0.02))


def interface():
    """Fingertips on a wooden boat, and a harp for a place found. No tone rings long enough to be a beep."""

    def tap(body, hush, fall, seconds=0.16):
        """A dull knock of wood under felt: mostly noise, with a trace of the plank's own modes."""
        n = int(seconds * RATE)
        t = np.arange(n) / RATE
        felt = band(rng.normal(size=n + RATE), 180, hush)[RATE:] * np.exp(-t / fall) * np.clip(t / 0.003, 0, 1)
        plank = ring([(body, 1, 0.07), (body * 1.71, 0.45, 0.045), (body * 2.63, 0.25, 0.03)], seconds, 0.003)
        return felt / np.abs(felt).max() * 0.75 + plank[:n] / np.abs(plank).max() * 0.5

    save("Move", 1, fade(tap(310, 1500, 0.012), 0.002, 0.05), 0.4)
    choose = tap(205, 1300, 0.022, 0.3)
    # A second, lighter touch, like an oar laid down.
    late = int(0.075 * RATE)
    choose[late:] += 0.45 * tap(330, 1900, 0.012, 0.3)[: len(choose) - late]
    save("Choose", 1, fade(choose, 0.002, 0.08), 0.5)
    save("Back", 1, fade(tap(165, 900, 0.024, 0.24), 0.002, 0.08), 0.45)
    # The first three notes of the call.
    harp = Player("harp", release=1.0, bright=4200)
    notes = np.zeros(int(3.4 * RATE))
    for start, name, loud in ((0, "Bb3", 0.4), (0.2, "F4", 0.42), (0.44, "Eb4", 0.36)):
        note = harp.play(pitch(name), 2.0, loud)[: len(notes) - int(start * RATE)]
        notes[int(start * RATE) :][: len(note)] += note
    room = hall(1.6, rng)[:, 0]
    notes = notes * 0.8 + signal.fftconvolve(notes, room)[: len(notes)] * 0.5
    save("Discover", 1, fade(notes, 0.002, 1.2), 0.5)


def boathouse():
    """Friction and short impacts through wood. The mixer locates them on the moving boat and in the room."""
    def noise(seconds, low, high):
        x = band(rng.normal(size=round(seconds * RATE)), low, high)
        return x / np.abs(x).max()

    def slip(seconds, start, end, modes, irregular):
        # A loaded joint sticks, then slips a little. Friction excites the same wood at each slip.
        n = round(seconds * RATE)
        force = np.zeros(n)
        i = 0
        while i < n:
            u = i / n
            speed = (start + (end - start) * u) * (1 + 0.24 * np.sin(15 * u))
            force[i] = rng.uniform(0.25, 1.0)
            i += round(RATE / speed * rng.uniform(1 - irregular, 1 + irregular))
        joint = sum(signal.lfilter(*signal.iirpeak(f, q, RATE), force) for f, q in modes)
        return fade(joint / np.abs(joint).max(), seconds * 0.19, seconds * 0.36)

    def rub(seconds, low, high, rate):
        # A dry fold has a few hard edges in the softer rustle.
        x = noise(seconds, low, high)
        snaps = np.zeros(len(x))
        points = rng.integers(0, len(x), size=int(seconds * rate))
        snaps[points] = rng.uniform(0.2, 1, len(points)) ** 2
        folds = signal.fftconvolve(snaps, np.hanning(960), mode="same")
        return fade(x * (0.12 + folds), 0.04, seconds * 0.5)

    for number in range(1, 4):
        wood = [(144, 6), (276, 8), (483, 13), (914, 7)]
        rope = [(410, 8), (735, 11), (1350, 9)]
        save("Planks", number, slip(rng.uniform(0.44, 0.83), 74, 18, wood, 0.45))
        save("Rope", number, slip(rng.uniform(0.26, 0.5), 55, 128, rope, 0.22))
        door = slip(1.48, 45, 11, wood + [(835, 23)], 0.18)
        hinge = slip(0.94, 112, 68, [(585, 24), (1170, 31)], 0.08)
        door[7200:7200 + len(hinge)] += 0.25 * hinge
        save("Hinge", number, door)
        paper = rub(0.47, 950, 12500, 90)
        fold = rub(0.25, 400, 8500, 65)
        paper[8200:8200 + len(fold)] += 0.7 * fold
        save("Paper", number, paper)
        webbing = rub(0.34, 450, 7300, 210)
        webbing *= 0.68 + 0.32 * np.sin(np.linspace(0, np.pi * 72, len(webbing)) ** 1.15)
        buckle = ring([(1430, 0.3, 0.034), (3150, 0.2, 0.02)], 0.05)
        webbing[-3500:-3500 + len(buckle)] += buckle
        save("Strap", number, webbing)
        t = np.arange(round(0.4 * RATE)) / RATE
        lap = noise(0.4, 72, 620) * np.exp(-t * 14)
        lap += ring([(107, 0.25, 0.23), (243, 0.14, 0.32)], 0.4, 0.008)
        save("Underfloor", number, fade(lap, 0.01, 0.08))
    pin = ring([(620, 0.5, 0.033), (1850, 0.28, 0.052), (4670, 0.12, 0.075)], 0.1)
    save("Pin", 1, pin + fade(noise(0.1, 900, 8500), 0.001, 0.098) * 0.17)
    t = np.arange(RATE) / RATE
    switch = noise(1, 760, 6900) * np.exp(-t * 310)
    switch[800:] += switch[:-800].copy() * 0.63
    switch += ring([(390, 0.28, 0.08), (1170, 0.13, 0.04)], 1)
    # Mains hum at twice the line frequency, with a little buzz as the light comes up.
    hum = np.sin(2 * np.pi * 100 * t) + 0.18 * np.sin(2 * np.pi * 300 * t)
    switch += 0.038 * fade(hum * np.exp(-t * 4.6), 0.035, 0.4)
    save("Switch", 1, fade(switch, 0.0004, 0.03))
    # Take just the first two attacks of the existing discovery clip, before the third at 440 ms.
    call = decode(OUT / "Clips" / "Discover-1.wav")
    save("Departure", 1, fade(call[: int(0.435 * RATE)], 0.002, 0.18))


def valley():
    # A short attack keeps each call, footfall or knock on the movement that made it.
    cuts = {
        "Goosander": (300, 5100, [(22.0, 23.3), (30.1, 32.0)]),
        "Tufted": (500, 6400, [(1.25, 2.95), (7.55, 8.88)]),
        "Heron": (270, 4900, [(20.14, 20.93), (21.46, 22.45)]),
        "Cormorant": (230, 3600, [(15.65, 16.85), (16.9, 18.0)]),
        "Gull": (450, 7200, [(0.83, 2.08), (3.98, 4.82)]),
        "Swallow": (1900, 10500, [(4.27, 5.72), (6.32, 7.55)]),
        "Chough": (950, 7800, [(1.06, 2.4), (9.34, 10.44)]),
        "GoldenEagle": (800, 7000, [(1.58, 2.61), (2.73, 3.64)]),
        "CragMartin": (1650, 9000, [(2.08, 2.97), (4.38, 5.57)]),
        "AlpineSwift": (1800, 9400, [(1.65, 2.72), (3.48, 4.38)]),
        "Kingfisher": (3500, 9200, [(0.65, 1.03), (2.64, 3.18)]),
        "Wings": (90, 7200, [(1.42, 1.83), (4.15, 4.54), (4.93, 5.31)]),
        "Pebbles": (240, 9800, [(0, 0.99)]),
        "Bark": (110, 6500, [(0, 0.45)]),
        "RainCap": (180, 9200, [(0.7, 9.7)]),
        "RainDeck": (135, 6700, [(17, 26)]),
        "RainLeaves": (790, 12600, [(7, 16)]),
        "Laugh": (190, 8000, [(0.10, 0.93)]),
        "Hum": (140, 4300, [(0.03, 0.69)]),
        "Crowd": (200, 5100, [(0.08, 1.4)]),
        "Handle": (1100, 10200, [(0.19, 0.42)]),
        # Bring out the 687 Hz ring under the bright clapper.
        "Lantern": (320, 980, [(0.21, 3.05)]),
    }
    for name, (low, high, parts) in cuts.items():
        whole = band(recording(name), low, high)
        for i, (start, end) in enumerate(parts, 1):
            x = whole[int(start * RATE):int(end * RATE)]
            save(name, i, fade(x, 0.005, min(0.12, (end - start) / 5)))


if __name__ == "__main__":
    wanted = sys.argv[1:]
    for make in (recordings, cow_bells, church_bell, steamer, knocks, scrape, body, interface, strokes, boathouse, valley, weather, paddling):
        if wanted and make.__name__ not in wanted:
            continue
        # The blade, room and valley packs must match whether baked alone or after all the older recordings.
        if make in (strokes, boathouse, valley):
            rng = np.random.default_rng(1084)
        make()
        print(make.__name__, flush=True)
