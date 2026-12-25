"""Draws the picture on the app icon: the sun going down in a gap between the mountains, over the lake.

usage: draw.py App/AppIcon.icon/Assets/Picture.png
"""
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
from scipy.interpolate import PchipInterpolator

SIZE = 2048
SHORE = 0.65
DOWN, ACROSS = np.mgrid[0:SIZE, 0:SIZE] / SIZE

SKY = [(0, "#f0566a"), (0.25, "#ff8a63"), (0.45, "#ffc27a"), (0.62, "#ffeab8")]
LAKE = [(0, "#ff9e78"), (0.35, "#a03f80"), (1, "#241a5a")]
SUNLIGHT = "#fff1c4"
# Each ridge from far to near: its line, the colour at its crest and at its foot, how rough and how sharp it is.
RIDGES = [
    ([(0, 0.36), (0.12, 0.30), (0.24, 0.38), (0.36, 0.47), (0.5, 0.52), (0.63, 0.45), (0.76, 0.33), (0.88, 0.38), (1, 0.31)],
     "#f7906f", "#ffc08a", 0.006, 9),
    ([(0, 0.28), (0.1, 0.35), (0.22, 0.44), (0.36, 0.55), (0.5, 0.60), (0.64, 0.55), (0.8, 0.45), (0.92, 0.36), (1, 0.40)],
     "#cf5679", "#f39079", 0.005, 11),
    ([(0, 0.40), (0.1, 0.43), (0.25, 0.53), (0.40, 0.61), (0.5, 0.63), (0.62, 0.615), (0.75, 0.55), (0.9, 0.42), (1, 0.35)],
     "#7e3280", "#bd5580", 0.004, 13),
]
WOOD = [0.49, 0.55, 0.60, 0.632, 0.645, 0.635, 0.605, 0.55, 0.47]


def colour(text):
    return np.array([int(text[i:i + 2], 16) for i in (1, 3, 5)]) / 255


def gradient(at, stops):
    places = [place for place, _ in stops]
    colours = np.array([colour(text) for _, text in stops])
    return np.stack([np.interp(at, places, colours[:, channel]) for channel in range(3)], -1)


def paint(picture, ink, cover):
    ink = colour(ink) if isinstance(ink, str) else ink
    return picture * (1 - cover[..., None]) + ink * cover[..., None]


def smooth(low, high, value):
    t = np.clip((value - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def draw_sun(picture):
    away = np.hypot(ACROSS - 0.5, DOWN - 0.40)
    picture = paint(picture, "#fff0b4", np.exp(-(away / 0.2835) ** 2) * 0.75)
    return paint(picture, "#fffbe6", smooth(0.1358, 0.1342, away))


def draw_ridge(picture, seed, line, crest, foot, rough, soft):
    places, heights = zip(*line)
    height = PchipInterpolator(places, heights)(np.linspace(0, 1, SIZE))
    noise = ndimage.gaussian_filter1d(np.random.default_rng(seed).normal(size=SIZE), soft)
    height = height + noise / noise.std() * rough
    cover = ndimage.gaussian_filter((DOWN > height).astype(float), 0.8)
    return paint(picture, gradient((DOWN - height) / 0.25, [(0, crest), (1, foot)]), cover)


def draw_wood(picture):
    """A line of firs, each six tiers of branches on a trunk."""
    mask = Image.new("L", (SIZE, SIZE), 0)
    pen = ImageDraw.Draw(mask)
    chance = np.random.default_rng(12)
    places = np.linspace(0, SIZE, len(WOOD))
    x = -40.0
    while x < SIZE + 40:
        foot = np.interp(x, places, WOOD) * SIZE
        tall = 0.075 * SIZE * chance.uniform(0.55, 1.25)
        wide = tall * chance.uniform(0.30, 0.38)
        for tier in range(6):
            top = foot - tall + tall * 0.95 * tier / 6
            bottom = top + tall * 0.95 / 6 * 1.9
            reach = wide * (tier + 1.1) / 6
            notch = bottom - tall * 0.02
            pen.polygon([(x, top), (x - reach, bottom), (x - reach * 0.3, notch), (x + reach * 0.3, notch), (x + reach, bottom)], fill=255)
        pen.rectangle((x - tall * 0.02, foot - tall * 0.1, x + tall * 0.02, foot + tall * 0.1), fill=255)
        x += wide * chance.uniform(0.55, 1.25) / 1.1
    ground = DOWN > np.interp(ACROSS[0], np.linspace(0, 1, len(WOOD)), WOOD)
    return paint(picture, "#38205f", np.maximum(np.array(mask) / 255, ground))


def glint(pen, x, y, half, thick, strength):
    pen.polygon([(x - half, y), (x - half * 0.5, y - thick * 0.75), (x, y - thick), (x + half * 0.5, y - thick * 0.75),
                 (x + half, y), (x + half * 0.5, y + thick * 0.75), (x, y + thick), (x - half * 0.5, y + thick * 0.75)], fill=int(strength))


def draw_lake(picture):
    """The picture above the shore upside down, broken by ripples, with the sun's path on top."""
    shore = int(SHORE * SIZE)
    rows = SIZE - shore
    near = np.linspace(0, 1, rows)
    chance = np.random.default_rng(1)
    mirror = picture[:shore][::-1][np.minimum((np.arange(rows) * 1.15).astype(int), shore - 1)]
    ripple = ndimage.gaussian_filter(chance.normal(size=(rows, SIZE // 16)), (4, 9))
    ripple = ndimage.zoom(ripple / ripple.std(), (1, 16), order=1)[:, :SIZE]
    shift = (ripple * 20 * (0.25 + 1.6 * near)[:, None]).astype(int)
    mirror = mirror[np.arange(rows)[:, None], np.clip(np.arange(SIZE)[None] + shift, 0, SIZE - 1)]
    mirror = ndimage.gaussian_filter(mirror, (0, 2, 0))
    depth = np.repeat(near[:, None], SIZE, 1)
    picture[shore:] = paint(mirror, gradient(depth, LAKE), 0.25 + 0.63 * depth ** 0.7)

    faint, bright = Image.new("L", (SIZE, SIZE), 0), Image.new("L", (SIZE, SIZE), 0)
    faint_pen, bright_pen = ImageDraw.Draw(faint), ImageDraw.Draw(bright)
    y = shore + 6.0
    while y < SIZE:
        close = (y - shore) / rows
        thick = 1.6 + 11 * close
        for _ in range(3):
            glint(faint_pen, chance.uniform(0, SIZE), y + chance.uniform(-thick, thick),
                  (60 + 260 * close) * chance.uniform(0.5, 1.4), thick * 0.55, chance.uniform(40, 120))
        spread = (0.035 + 0.115 * close) * SIZE
        for _ in range(3):
            glint(bright_pen, SIZE / 2 + chance.normal() * spread * 0.6, y + chance.uniform(-thick * 0.3, thick * 0.3),
                  spread * chance.uniform(0.35, 1.0), thick * 0.8, 255)
        y += thick * 1.75
    picture = paint(picture, SUNLIGHT, np.array(faint) / 255 * 0.38)
    return paint(picture, SUNLIGHT, np.array(bright) / 255 * 0.92)


picture = draw_sun(gradient(DOWN, SKY))
for number, ridge in enumerate(RIDGES):
    picture = draw_ridge(picture, 20 + number, *ridge)
picture = draw_lake(draw_wood(picture))
pixels = (np.clip(picture, 0, 1) * 255).astype(np.uint8)
Image.fromarray(pixels).resize((1024, 1024), Image.LANCZOS).save(sys.argv[1], optimize=True)
