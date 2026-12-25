"""Recordings and instruments the game's sound is made from, CC0, CC BY or public domain, and how to fetch them.

Python loads them as float arrays at 48 kHz. Needs ffmpeg. Writes nothing outside research/scratchpad/sources.
"""

import json
import re
import subprocess
import urllib.parse
import urllib.request
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "research/scratchpad/sources"
OUT = ROOT / "Assets/Sound"
RATE = 48000
AGENT = {"User-Agent": "sound-fetch/1.0"}

COMMONS = "https://upload.wikimedia.org/wikipedia/commons/"
# name: (path on Wikimedia Commons, author, licence)
PLACES = {
    "cows": (
        "2/25/457569_florianreichelt_peaceful-sound-of-a-herd-of-cows-in-the-swiss-alps.wav",
        "florianreichelt",
        "CC0",
    ),
    "trickle": ("a/a6/363120_fractalstudios_water-trickle.wav", "FractalStudios", "CC0"),
    "stream": ("5/54/433589_jackthemurray_stream-river-water-up-close.wav", "jackthemurray", "CC0"),
    "lake": ("5/58/17650_thoschi_issyk-kul.ogg", "thoschi", "CC0"),
    "rain": ("b/b6/Light_Rain_Distant_Thunder_July_5th_2016.wav", "kvgarlic", "CC0"),
    "storm1": ("c/cd/Thunderstorm_after_hot_summer_day_17_minutes_01_of_04.ogg", "stephan", "public domain"),
    "storm2": ("b/b1/Thunderstorm_after_hot_summer_day_17_minutes_02_of_04.ogg", "stephan", "public domain"),
    "storm3": ("2/26/Thunderstorm_after_hot_summer_day_17_minutes_03_of_04.ogg", "stephan", "public domain"),
}

# Public Freesound previews. Each is CC0. See CREDITS.md for the authors.
FREESOUND = {
    "Wings": "530479_2532248-hq.mp3",
    "Pebbles": "398698_4297074-hq.mp3",
    "Bark": "535457_2587400-hq.mp3",
    "RainLeaves": "671244_12024730-hq.mp3",
    "RainDeck": "801338_14079354-hq.mp3",
    "Hum": "170768_377731-hq.mp3",
    "Handle": "335748_367313-hq.mp3",
    "Laugh": "397673_997090-hq.mp3",
    "Crowd": "678668_14787385-hq.mp3",
    "RainCap": "760054_11666191-hq.mp3",
    "Lantern": "434152_1661766-hq.mp3",
}

# iNaturalist observation, sound file and author. All CC0 except GoldenEagle, CC BY.
WILDLIFE = {
    "Cormorant": (108097119, "367008.wav", "jeremybarker"),
    "Chough": (122634474, "477212.wav", "sastreo"),
    "Gull": (272715678, "1393338.m4a", "icemuon"),
    "Goosander": (107690914, "363717.wav", "jeremybarker"),
    "Tufted": (272814647, "1394417.m4a", "crazycootlady"),
    "CragMartin": (218612206, "1092171.wav", "margherita_bg"),
    "AlpineSwift": (290266805, "1527677.wav", "margherita_bg"),
    "Swallow": (161406508, "695351.m4a", "david_hurtado"),
    "GoldenEagle": (269339316, "1366788.wav", "robin robinson"),
    "Heron": (356208685, "1909936.wav", "ellyne"),
    "Kingfisher": (187015100, "828467.wav", "norrland"),
    "chaffinch1": (83643013, "257104.m4a", "andrawaag"),
    "chaffinch2": (40871019, "64403.wav", "iNaturalist user d1618d96"),
    "chaffinch3": (111625448, "394798.m4a", "copperysprite"),
    "chaffinchcall": (210906968, "996966.wav", "paul_luap"),
    "blackbird1": (55192031, "127044.m4a", "damiano_oldoni"),
    "blackbird2": (348070949, "1845834.wav", "valentinkempf"),
    "blackbird3": (113762375, "411874.m4a", "crispinholloway"),
    "redstart1": (272143176, "1388165.wav", "paul_luap"),
    "redstart2": (273664008, "1401694.mp3", "paul_luap"),
    "redstartcall": (218217697, "1059131.wav", "vewra"),
    "kite1": (362671950, "1959575.wav", "jeremybarker"),
    "kite2": (229053056, "1130929.wav", "jeremybarker"),
    "coot1": (53268716, "121332.wav", "iNaturalist user d1618d96"),
    "coot2": (371274484, "2019587.m4a", "crazycootlady"),
    "coot3": (74613116, "191492.wav", "pieterhuy"),
    "grebe": (241246407, "1199050.m4a", "mirela88"),
    "mallard1": (110739075, "387596.mp3", "plucian"),
    "mallard2": (201398638, "918679.m4a", "chimpers"),
    "wagtail1": (215969587, "1040151.wav", "botaflo"),
    "wagtail2": (108811648, "372763.wav", "jeremybarker"),
    "raven": (300355105, "1578813.mp3", "sabear"),
    "cricket1": (163932874, "713760.m4a", "jeremybarker"),
    "cricket2": (219272343, "1068422.mp3", "marinolinic"),
    "bushcricket": (55487445, "127729.wav", "reosarevok"),
    "owl": (116469790, "433337.wav", "plucian"),
}

# Versilian Studios, CC0: repository, folder pattern.
INSTRUMENTS = {
    "horn": ("VSCO-2-CE", r"Brass/F Horn/sus/"),
    "cello": ("VSCO-2-CE", r"Strings/Cello Section/susvib/"),
    "viola": ("VSCO-2-CE", r"Strings/Viola Section/susvib/"),
    "violin": ("VSCO-2-CE", r"Strings/Violin Section/susVib/"),
    "bass": ("VSCO-2-CE", r"Strings/Solo Contrabass/SusVib/"),
    "fiddle": ("VSCO-2-CE", r"Strings/Solo Violin/Arco Vib/.*_p"),
    "piano": ("VCSL", r"Steinway B/Sus/.*vl[12]_"),
    "harp": ("VCSL", r"Folk Harp/.*(v1|v2)_RR1"),
    "zither": ("VCSL", r"Dan Tranh/Normal/"),
    "psaltery": ("VCSL", r"Bowed and Plucked/Pluck/"),
}

# Sound effects from the ElevenLabs library, saved by hand from a signed-in account as 48 kHz WAV. See CREDITS.md.
LIBRARY = ("needles", "leaves", "breeze", "ridge", "lapping")
# Made with its sound effects model, each in up to four takes: "swirl-3" is the third take of the swirl.
MADE = ("strokes", "swirl", "bow", "drips", "slap")


def _fetch(url, target):
    if target.exists() and target.stat().st_size:
        return target
    target.parent.mkdir(parents=True, exist_ok=True)
    with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=120) as answer:
        data = answer.read()
    target.write_bytes(data)
    return target


def decode(path, channels=1):
    command = ["ffmpeg", "-v", "error", "-i", str(path), "-ac", str(channels), "-ar", str(RATE), "-f", "f32le", "-"]
    raw = np.frombuffer(subprocess.run(command, capture_output=True, check=True).stdout, np.float32)
    return raw.astype(np.float64).reshape(-1, channels) if channels > 1 else raw.astype(np.float64)


def recording(name):
    if name == "kayak":
        # britelife, CC0. The public preview includes the first 30 seconds we need.
        url = "https://cdn.freesound.org/previews/155/155853_1431067-hq.mp3"
        return decode(_fetch(url, CACHE / "freesound" / "kayak.mp3"))
    if name in FREESOUND:
        file = FREESOUND[name]
        folder = int(file.split("_")[0]) // 1000
        return decode(_fetch(f"https://cdn.freesound.org/previews/{folder}/{file}", CACHE / "freesound" / file))
    if name in LIBRARY or name.split("-")[0] in MADE:
        path = CACHE / "elevenlabs" / (f"{name}.wav" if name in LIBRARY else f"{name}.mp3")
        if not path.exists():
            raise FileNotFoundError(f"{path} is missing. It comes from an ElevenLabs account, see CREDITS.md.")
        return decode(path)
    if name in PLACES:
        path = PLACES[name][0]
        return decode(_fetch(COMMONS + path, CACHE / "commons" / f"{name}{Path(path).suffix}"))
    _, file, _ = WILDLIFE[name]
    return decode(_fetch(f"https://static.inaturalist.org/sounds/{file}", CACHE / "wildlife" / file))


def instrument(name):
    """Local paths of every sample of one instrument."""
    repository, pattern = INSTRUMENTS[name]
    index = _fetch(
        f"https://api.github.com/repos/sgossner/{repository}/git/trees/master?recursive=1", CACHE / f"{repository}.json"
    )
    paths = [e["path"] for e in json.loads(index.read_text())["tree"]]
    base = f"https://raw.githubusercontent.com/sgossner/{repository}/master/"
    return [
        _fetch(base + urllib.parse.quote(p), CACHE / "instruments" / repository / p)
        for p in paths
        if p.lower().endswith(".wav") and re.search(pattern, p)
    ]
