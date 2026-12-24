"""Bake the waterfront's skins from the CC0 photographs that fetch.py downloads.

python Art/Waterfront/bake_skins.py [NAME...]

Boards are cut out of photographed plank walls and stacked, eight to a map, so each board on a jetty is a real one.
Piles and quay walls keep a fixed height: weed below the lake, a slimy band at it, a pale tide line above.
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, zoom

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Models"))
from atlas import BOARDS, DECK, PILE, SIDING, WALL  # noqa: E402
from fetch import CACHE  # noqa: E402
from lettering import signs  # noqa: E402
from skins import OUT, compress, distant  # noqa: E402



def photo(name):
    """Colour, and normal XY with roughness and occlusion, both 0 to 1."""
    color = np.asarray(Image.open(CACHE / f"{name}.color.jpg").convert("RGB"), np.float32) / 255
    normal = np.asarray(Image.open(CACHE / f"{name}.normal.jpg").convert("RGB"), np.float32) / 255
    arm = np.asarray(Image.open(CACHE / f"{name}.arm.jpg").convert("RGB"), np.float32) / 255
    return color, np.dstack([normal[..., :2], arm[..., 1], arm[..., 0]])


def turn(color, surface):
    """A quarter turn that keeps relief pointing the right way."""
    color, surface = np.rot90(color), np.rot90(surface).copy()
    x, y = surface[..., 0].copy(), surface[..., 1].copy()
    surface[..., 0], surface[..., 1] = 1 - y, x
    return color, surface


def noise(shape, scale, seed, octaves=4):
    """Smooth noise that repeats at the edges, 0 to 1."""
    rng, total = np.random.default_rng(seed), np.zeros(shape, np.float32)
    for octave in range(octaves):
        size = max(0.6, scale / 2**octave)
        layer = gaussian_filter(rng.standard_normal(shape).astype(np.float32), size, mode="wrap")
        total += layer / layer.std() / 2**octave
    low, high = np.percentile(total, [1, 99])
    return np.clip((total - low) / (high - low), 0, 1)


def grey(color, share, level=1.0):
    """Sun takes the brown out of timber."""
    tone = color @ [0.3, 0.59, 0.11]
    return (color + (tone[..., None] * [1.0, 0.975, 0.93] - color) * share) * level


def save(name, color, surface):
    OUT.mkdir(parents=True, exist_ok=True)
    pixels = lambda a: Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8))  # noqa: E731
    compress(pixels(color), OUT / f"{name}.color.ktx", True)
    compress(pixels(surface), OUT / f"{name}.surface.ktx", False)
    distant(name)
    print(name, color.shape[:2], np.round(color.mean((0, 1)), 3), flush=True)


def boards(sources, size=2048):
    """Stack boards given as (photo, upright, first seam, last seam, greying, level)."""
    color, surface = np.zeros((size, size, 3), np.float32), np.zeros((size, size, 4), np.float32)
    row = size // BOARDS
    for index, (name, upright, low, high, share, level) in enumerate(sources):
        maps = photo(name)
        if upright:
            maps = turn(*maps)
        side = maps[0].shape[0]
        cut = slice(int((low + 0.006) * side), int((high - 0.006) * side))
        for target, source in zip((color, surface), maps):
            strip = source[cut]
            target[index * row : (index + 1) * row] = zoom(
                strip, (row / strip.shape[0], size / side, 1), order=1)[:row, :size]
        color[index * row : (index + 1) * row] = grey(color[index * row : (index + 1) * row], share, level)
    return color, surface


def deck():
    save("Shore_Deck", *boards(DECK))


def varnish():
    """Mahogany planks under clear varnish. The grain survives under the levelled surface."""
    color, surface = boards(DECK)
    tone = np.mean(color, axis=2, keepdims=True)
    grain = np.clip(tone * 1.28, .14, .93)
    surface[..., :2] = .5 + (surface[..., :2] - .5) * .17
    surface[..., 2] = .15 + .10 * surface[..., 2]
    save("Shore_Varnish", grain * [.82, .56, .37], surface)


def chrome():
    grain = noise((512, 512), 9, 71)
    level = .83 + .10 * grain
    save("Shore_Chrome", level[..., None] * [.98, .99, 1], flat(grain, .03, .10 + .09 * grain))


def siding():
    save("Shore_Siding", *boards(SIDING))


def timber():
    color, surface = photo("rough_wood")
    save("Shore_Timber", grey(color, 0.2, 1.05), surface)


def heights(rows, low, high):
    return (high - (np.arange(rows) + 0.5) / rows * (high - low))[:, None]


def drown(color, surface, low, high, seed):
    """Weed, slime and tide lines by height above the lake."""
    rows, columns = color.shape[:2]
    y = heights(rows, low, high)
    ragged = y + (noise((rows, columns), columns / 14, seed) - 0.5) * 0.14
    fine = noise((rows, columns), columns / 90, seed + 1)
    ramp = lambda a, b: np.clip((ragged - a) / (b - a), 0, 1)[..., None]  # noqa: E731
    moss = photo("concrete_moss")[0]
    moss = np.tile(moss, (rows // moss.shape[0] + 1, columns // moss.shape[1] + 1, 1))[:rows, :columns]
    weed = grey(moss, 0.55) * [0.80, 0.70, 0.62] * (0.35 + 0.65 * fine[..., None])
    under = 1 - ramp(-0.05, 0.10)
    slime = np.clip(1 - np.abs(ragged - 0.05) / 0.13, 0, 1)[..., None] * (0.35 + 0.65 * fine[..., None])
    tide = np.clip(1 - np.abs(ragged - 0.30) / 0.05, 0, 1)[..., None] * fine[..., None]
    dark = 1 - ramp(0.10, 0.27)
    color = color * (1 - 0.48 * dark)
    color = color + (weed - color) * np.clip(under * (0.3 + 0.4 * fine[..., None]) + 0.55 * slime, 0, 0.95)
    color = color + (np.array([0.50, 0.49, 0.45]) - color) * tide * 0.45
    surface = surface.copy()
    surface[..., 2] = surface[..., 2] * (1 - 0.35 * dark[..., 0])
    return color, surface


def pile():
    """Rough wood for 0.9 m of girth, pieced from shifted copies so the photo does not repeat up the pile."""
    rows, columns = 4096, 1024
    source = photo("rough_wood")
    rng = np.random.default_rng(5)
    maps = [np.zeros((rows, columns, 3), np.float32), np.zeros((rows, columns, 4), np.float32)]
    step, overlap = 760, 180
    for index, top in enumerate(range(0, rows, step)):
        shift, start = rng.integers(0, 1024), rng.integers(0, 1024)
        for target, whole in zip(maps, source):
            patch = zoom(np.roll(whole, (start, shift * 2), (0, 1))[::2, ::2], (1, 1, 1))[: step + overlap]
            patch = patch[: rows - top]
            blend = np.ones((len(patch), 1, 1), np.float32)
            if index:
                blend[:overlap, 0, 0] = np.linspace(0, 1, overlap)
            here = target[top : top + len(patch)]
            target[top : top + len(patch)] = here * (1 - blend) + patch * blend
    color = grey(maps[0], 0.25, 1.05)
    bleached = np.clip((heights(rows, *PILE) - 0.3) / 0.7, 0, 1)[..., None]
    save("Shore_Pile", *drown(color * (0.86 + 0.28 * bleached), maps[1], *PILE, 11))


def wall():
    color, surface = (np.tile(m, (2, 2, 1))[::2, ::2] for m in photo("rock_wall_08"))
    broad = noise(color.shape[:2], 170, 23)[..., None]
    color = grey(color, 0.45, 1.65) * (0.82 + 0.36 * broad)
    save("Shore_Wall", *drown(color, surface, *WALL, 31))


def concrete():
    color, surface = photo("concrete_wall_008")
    stain = noise(color.shape[:2], 120, 41)[..., None]
    save("Shore_Concrete", grey(color, 0.6, 0.86) * (0.78 + 0.3 * stain), surface)


def tiles():
    """Eight by eight clay tiles, each with its own fire, dust and lichen."""
    size, rng = 2048, np.random.default_rng(3)
    grain, broad = noise((size, size), 3, 51), noise((size, size), 26, 52)
    clay = np.array([[0.30, 0.19, 0.145], [0.34, 0.215, 0.155], [0.245, 0.175, 0.145], [0.28, 0.21, 0.175],
                     [0.39, 0.24, 0.165]])
    tone = clay[rng.integers(0, 5, (8, 8))] * rng.uniform(0.82, 1.15, (8, 8, 1))
    color = np.kron(tone, np.ones((size // 8, size // 8, 1))) * (0.72 + 0.35 * grain + 0.2 * broad)[..., None]
    lichen = np.clip((noise((size, size), 9, 53) - 0.66) * 6, 0, 1)[..., None]
    color = color + (np.array([0.44, 0.44, 0.37]) - color) * lichen * 0.6
    save("Shore_Tile", color, flat(grain + lichen[..., 0], 1.2, 0.86))


def flat(relief, strength, roughness, open_=1.0):
    """Surface map of a height field."""
    dy, dx = (np.roll(relief, -1, a) - np.roll(relief, 1, a) for a in (0, 1))
    scale = strength * 0.5 / np.sqrt(1 + dx**2 + dy**2)
    rough = np.broadcast_to(roughness, relief.shape)
    return np.dstack([0.5 - dx * scale, 0.5 + dy * scale, rough, np.broadcast_to(open_, relief.shape)])


def paint():
    """White paint with rain streaks down V. A tint gives it its colour."""
    shape = (2048, 2048)
    streak = gaussian_filter(np.random.default_rng(61).standard_normal(shape), (164, 3.4), mode="wrap")
    streak = np.clip(0.5 + streak / streak.std() * 0.22, 0, 1)
    broad, fine = noise(shape, 60, 62), noise(shape, 4, 63)
    pores = noise(shape, 1.4, 65, 2)
    pits = np.clip((0.24 - pores) * 7 * streak * broad, 0, 1)
    level = 0.86 - 0.12 * streak * broad - 0.05 * fine * broad - 0.15 * pits
    save("Shore_Paint", level[..., None] * [1, 0.995, 0.975], flat(fine * 0.6 + broad * 5 - pits * 2, 0.29, 0.26 + 0.22 * broad + 0.32 * pits))


def enamel():
    """Rolled marine enamel. The gloss varies more than the pigment."""
    shape = (1024, 1024)
    roll, grain = noise(shape, 47, 145), noise(shape, 1.6, 146, 2)
    pits = np.clip((.13 - grain) * 9 * roll, 0, 1)
    level = .911 - .034 * roll - .018 * grain - .18 * pits
    rough = .275 + .096 * roll + .075 * grain + .21 * pits
    save("Shore_Enamel", level[..., None] * [1, .997, .985], flat(roll * 2 + .13 * grain - pits, .18, rough))


def zinc():
    """Galvanised steel gone dull."""
    from scipy.spatial import cKDTree

    size = 2048
    shape = (size, size)
    rng = np.random.default_rng(71)
    seeds = rng.uniform(0, size, (12500, 2))
    y, x = np.indices(shape)
    # Periodic Voronoi cells conserve the spangle across tile boundaries.
    index = cKDTree(seeds, boxsize=size).query(np.stack([y, x], 2))[1]
    flake = rng.random(len(seeds))[index]
    broad = noise(shape, 54, 72)
    patina = broad * noise(shape, 13, 73)
    level = 0.50 + 0.095 * flake - 0.09 * broad - 0.11 * patina
    save("Shore_SteelZinc", level[..., None] * [0.97, 1.0, 1.02], flat(broad * 2 + 0.12 * flake - patina, 0.4, 0.34 + 0.17 * flake + 0.25 * broad))


def rust():
    color, surface = photo("rusty_metal_02")
    stain = np.clip((color[..., 0] - color[..., 2]) * 1.6, 0, 1)[..., None]
    dark = np.array([0.13, 0.095, 0.075]) * (0.7 + 0.7 * color[..., 1:2])
    save("Shore_Rust", dark + (color * [0.42, 0.36, 0.4] - dark) * stain, surface)


def canvas():
    color, surface = photo("rough_linen")
    tone = color @ [0.3, 0.59, 0.11]
    fold = noise(tone.shape, 130, 81)
    level = tone / tone.mean() * 0.72 * (0.86 + 0.24 * fold)
    save("Shore_Canvas", np.repeat(level[..., None], 3, 2), surface)


def rope():
    """Three strands with yarns. U runs around, V along, one twist to the square."""
    v, u = (np.mgrid[:512, :512] + 0.5) / 512
    strand = (u + v) * 3 % 1
    yarn = (u * 3 - v * 3 + strand * 2) * 6 % 1
    round_ = np.sqrt(np.clip(1 - (2 * strand - 1) ** 2, 0, 1))
    relief = round_ * 20 + np.sin(yarn * 2 * np.pi) * 1.2
    dirt = noise((512, 512), 12, 91)
    level = (0.30 + 0.70 * round_) * (0.9 + 0.1 * np.sin(yarn * 2 * np.pi)) * (0.8 + 0.25 * dirt)
    save("Shore_Rope", level[..., None] * [0.74, 0.70, 0.60], flat(relief, 0.9, 0.85, 0.35 + 0.65 * round_))


def bark():
    color, surface = photo("bark_brown_02")
    save("Shore_Bark", grey(color, 0.3, 0.9)[::2, ::2], surface[::2, ::2])


def ends():
    """Sawn ends: growth rings with drying cracks."""
    v, u = (np.mgrid[:512, :512] + 0.5) / 256 - 1
    wander = noise((512, 512), 60, 95) * 0.12
    r, a = np.hypot(u, v) + wander, np.arctan2(v, u)
    ring = 0.5 + 0.5 * np.sin(r * 95 + 2 * noise((512, 512), 20, 96))
    crack = sum(np.exp(-((np.angle(np.exp(1j * (a - t))) * r / 0.012) ** 2)) * (r > s)
                for t, s in [(0.4, 0.1), (1.9, 0.3), (2.8, 0.15), (-1.2, 0.2), (-2.4, 0.35)])
    level = (0.40 + 0.12 * ring) * (1 - 0.75 * np.clip(crack, 0, 1))
    save("Shore_Ends", level[..., None] * [1.0, 0.85, 0.66], flat(ring * 1.5 - 8 * crack, 0.7, 0.85))


def window():
    shape = (1024, 1024)
    dirt = noise(shape, 45, 97) + 0.16 * noise(shape, 3, 98)
    save("Shore_Window", (0.02 + 0.03 * dirt)[..., None] * [0.9, 1, 1], flat(dirt * 3, 0.3, 0.07 + 0.08 * dirt))


BAKES = dict(Varnish=varnish, Chrome=chrome, Deck=deck, Siding=siding, Timber=timber, Pile=pile, Wall=wall, Concrete=concrete, Tile=tiles,
             Paint=paint, Enamel=enamel, SteelZinc=zinc, Rust=rust, Canvas=canvas, Rope=rope, Bark=bark, Ends=ends, Window=window,
             Signs=lambda: save("Shore_Signs", *signs(flat)))

if __name__ == "__main__":
    for name in sys.argv[1:] or BAKES:
        BAKES[name]()
