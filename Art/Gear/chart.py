"""Draw the map in the case on the deck: the lake between Iseltwald and Giessbach, from the survey the game stands on.

python Art/Gear/chart.py
Reads Assets/Lake and Assets/Structures. Writes Assets/Skins/Gear_Survey. The sheet is 1:20 000, north up.
"""

import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from scipy import ndimage
from skimage import measure

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "Models"))
from skins import OUT, compress  # noqa: E402

ROOT = HERE.parents[1]
LAKE, FONT = ROOT / "Assets/Lake", ROOT / "App/Resources/Fonts/Ysabeau.ttf"
# Metres of the sheet, its scale and the middle of what it shows. Art/Gear/export.py lays it out to the same size.
SHEET, SCALE, MIDDLE = (0.244, 0.297), 20000, (1290.0, -850.0)
SIDE = 2048
TREE = 8  # Numbers kept of each. See `crowns` in Art/Lake/bake.py.
LEVEL = 564  # Metres above the sea of the lake, which is 0 in the game.
DRAWN = 2  # Everything is drawn larger and then reduced.
# The guided day's way, from Game/World/Shore/Places.swift, and where a name stands from its place, by kind, with its size.
WAY = [(-690, 318), (-420, 170), (-60, -30), (256, 60), (640, -290), (1240, -700), (1950, -1130), (2330, -1330),
       (3300, -2090)]
NAMED = {"Village": (420, 330, 62), "Island": (60, -120, 40), "Peak": (0, -60, 44), "Landing stage": (-230, 330, 50)}
PAPER, WOOD, INK = (243, 238, 222), (205, 219, 180), (58, 52, 48)
CONTOUR, WATER, DEEP = (176, 120, 74), (190, 219, 230), (120, 172, 200)
ROOF, STREAM, PENCIL = (46, 42, 42), (92, 150, 186), (196, 40, 34)


def heights():
    data = (LAKE / "Basin.height").read_bytes()
    _, size, spacing, low, span = struct.unpack("<4sIfff", data[:20])
    return np.frombuffer(data, "<u2", size * size, 20).reshape(size, size) / 65535 * span + low, spacing


class Sheet:
    def __init__(self):
        self.size = (SIDE * DRAWN, round(SIDE * SHEET[1] / SHEET[0]) * DRAWN)
        self.metre = self.size[0] / (SHEET[0] * SCALE)
        self.corner = [MIDDLE[k] - SHEET[k] * SCALE / 2 for k in (0, 1)]

    def spot(self, x, z):
        return (x - self.corner[0]) * self.metre, (z - self.corner[1]) * self.metre

    def sampled(self, grid, spacing):
        """A square grid round the origin, seen at every pixel of the sheet."""
        x = (self.corner[0] + (np.arange(self.size[0]) + 0.5) / self.metre) / spacing + len(grid) / 2 - 0.5
        z = (self.corner[1] + (np.arange(self.size[1]) + 0.5) / self.metre) / spacing + len(grid) / 2 - 0.5
        return ndimage.map_coordinates(grid, np.meshgrid(z, x, indexing="ij"), order=1, mode="nearest")


def mixed(low, high, share):
    return np.array(low) + (np.array(high) - np.array(low)) * share[..., None]


def lines(draw, field, levels, color, width):
    # A quarter of the pixels carry a contour as well and bend it less.
    for level in levels:
        for line in measure.find_contours(field[::4, ::4], level):
            if len(line) > 24:
                draw.line([(x * 4, y * 4) for y, x in line], fill=color, width=width, joint="curve")


def painted(sheet):
    ground, spacing = heights()
    high = ndimage.gaussian_filter(sheet.sampled(ndimage.gaussian_filter(ground, 0.8), spacing), 5)
    woods = np.asarray(Image.open(LAKE / "Woods.png"), np.float32)
    woods = woods if woods.ndim == 2 else woods[..., 0]
    woods = woods > 30
    # Near the origin every tree stands for itself: x, height, z and how tall it is.
    trees = np.fromfile(LAKE / "Trees.bin", "<f4").reshape(-1, TREE)
    x, z = (np.floor(trees[:, k] / 6 + 2048).astype(int) for k in (0, 2))
    crowns = np.zeros_like(woods)
    crowns[z, x] = trees[:, 3] > 6
    woods = woods | ndimage.binary_closing(crowns, iterations=2)
    wooded = sheet.sampled(ndimage.gaussian_filter(woods.astype(float), 1.6), spacing) > 0.5
    dz, dx = np.gradient(high, 1 / sheet.metre)
    # Lit from the north-west, as maps are.
    shade = np.clip((-0.6 * dx * -1 - 0.6 * dz * -1) / np.sqrt(1 + dx**2 + dz**2) + 0.55, 0, 1)
    paint = np.where(wooded[..., None], WOOD, PAPER) * (0.76 + 0.26 * shade[..., None])
    lake = high < 0
    paint[lake] = mixed(WATER, DEEP, np.clip(-high / 240, 0, 1) ** 0.7)[lake]
    image = Image.fromarray(np.clip(paint, 0, 255).astype(np.uint8))
    draw = ImageDraw.Draw(image)
    land = np.where(lake, np.nan, high)
    lines(draw, land, [l - LEVEL for l in range(580, 3000, 20) if l % 100], CONTOUR, 2)
    lines(draw, land, range(600 - LEVEL, 3000 - LEVEL, 100), CONTOUR, 5)
    lines(draw, high, range(-250, 0, 50), STREAM, 2)
    lines(draw, high, [0], (50, 110, 150), 5)
    return image, draw


def named(image, sheet, text, x, z, size, color, spread=0.0, turn=0, back=PAPER):
    """Letters along a line, with a soft edge that keeps the ground off them. `size` and `spread` in pixels."""
    font = ImageFont.truetype(str(FONT), size * DRAWN)
    font.set_variation_by_axes([600])
    room = 12 * DRAWN
    wide = int(sum(font.getlength(c) + spread * DRAWN for c in text)) + 2 * room
    plate = Image.new("L", (wide, int(size * DRAWN * 1.3) + 2 * room), 0)
    pen, at = ImageDraw.Draw(plate), room
    for letter in text:
        pen.text((at, room), letter, font=font, fill=255)
        at += font.getlength(letter) + spread * DRAWN
    plate = plate.rotate(turn, expand=True, resample=Image.BICUBIC)
    left, top = sheet.spot(x, z)
    place = (int(left - plate.width / 2), int(top - plate.height / 2))
    halo = plate.filter(ImageFilter.GaussianBlur(3 * DRAWN)).point(lambda v: min(200, v * 4))
    image.paste(back, place, halo)
    image.paste(color, place, plate)


def houses():
    for name in ("Villages", "Landmarks", "Boathouses"):
        for placed in json.loads((ROOT / f"Assets/Structures/{name}.json").read_text()):
            # A hamlet without houses of its own only marks a square of the far slope.
            for house in placed.get("members", [] if name == "Villages" else [placed]):
                yield house["position"][0], house["position"][2]


def pencilled(draw, sheet):
    """The way to the falls as somebody drew it by hand before setting out."""
    ground, spacing = heights()

    def afloat(x, z):
        # The way follows the bank itself. A pencil line keeps to the water off it.
        while ground[int(z / spacing + 2048), int(x / spacing + 2048)] > -25:
            x, z = x - 5.3, z - 8.5
        return x, z
    way = np.array([sheet.spot(*afloat(*p)) for p in WAY])
    length = np.r_[0, np.hypot(*np.diff(way, axis=0).T).cumsum()]
    at = np.arange(0, length[-1], 6)
    line = np.stack([np.interp(at, length, way[:, k]) for k in (0, 1)], 1)
    line = ndimage.gaussian_filter1d(line, 40, axis=0, mode="nearest")
    line += ndimage.gaussian_filter1d(np.random.default_rng(7).normal(0, 26, line.shape), 22, axis=0)
    for k in range(0, len(line) - 11, 17):
        draw.line([tuple(p) for p in line[k : k + 11]], fill=PENCIL, width=16, joint="curve")
    for x, y in (line[0], line[-1]):
        draw.ellipse([x - 26, y - 26, x + 26, y + 26], outline=PENCIL, width=13)


def framed(image, draw, sheet):
    """Title, scale and north in the corner over the open lake, and a bare edge round the sheet."""
    left, top = sheet.corner[0], sheet.corner[1]
    x, z = left + 3560, top + 330
    named(image, sheet, "Brienzersee", x, z, 104, INK, 3, back=DEEP)
    named(image, sheet, "Iseltwald – Giessbach   1:20 000", x, z + 170, 38, INK, 1, back=DEEP)
    for k in range(4):
        (a, b), (c, d) = sheet.spot(x - 500 + 250 * k, z + 270), sheet.spot(x - 250 + 250 * k, z + 292)
        draw.rectangle([a, b, c, d], fill=INK if k % 2 == 0 else PAPER, outline=INK, width=4)
    named(image, sheet, "0", x - 500, z + 345, 30, INK, back=DEEP)
    named(image, sheet, "1 km", x + 500, z + 345, 30, INK, back=DEEP)
    a, b = sheet.spot(x + 920, z + 60)
    draw.polygon([(a, b - 130), (a - 34, b + 90), (a, b + 60)], fill=INK)
    draw.polygon([(a, b - 130), (a + 34, b + 90), (a, b + 60)], outline=INK, width=5)
    named(image, sheet, "N", x + 920, z - 120, 44, INK, back=DEEP)
    edge = 60 * DRAWN
    for box in ([0, 0, image.width, edge], [0, image.height - edge, image.width, image.height],
                [0, 0, edge, image.height], [image.width - edge, 0, image.width, image.height]):
        draw.rectangle(box, fill=PAPER)
    draw.rectangle([edge, edge, image.width - edge, image.height - edge], outline=INK, width=6)


def folded():
    """The feel of the sheet: paper that was folded in eight and never lay quite flat again, behind clear film."""
    side = np.linspace(0, 1, 1024, endpoint=False)
    rng = np.random.default_rng(3)
    high = sum(ndimage.gaussian_filter(rng.normal(size=(1024, 1024)), s) * s * k for s, k in [(60, 0.10), (22, 0.05)])
    for place, axis, way in [(0.5, 1, 1), (0.25, 0, -1), (0.5, 0, 1), (0.75, 0, -1)]:
        ridge = way * 1.6 * np.exp(-np.abs(side - place) / 0.004)
        high += ridge[None, :] if axis else ridge[:, None]
    dz, dx = np.gradient(ndimage.gaussian_filter(high, 1))
    normal = np.stack([-dx, dz, np.ones_like(dx)], -1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    packed = np.dstack([normal[..., :2] * 0.5 + 0.5, np.full_like(high, 0.34), np.ones_like(high)])
    return Image.fromarray(np.round(packed * 255).astype(np.uint8), "RGBA")


def main():
    sheet = Sheet()
    image, draw = painted(sheet)
    for stream in json.loads((LAKE / "Streams.json").read_text()):
        draw.line([sheet.spot(p[0], p[2]) for p in stream["line"]], fill=STREAM, width=7, joint="curve")
    for x, y in (sheet.spot(*p) for p in houses()):
        draw.rectangle([x - 8, y - 7, x + 8, y + 7], fill=ROOF)
    for k in range(-10, 10):
        for line in ([(k * 1000, -9e3), (k * 1000, 9e3)], [(-9e3, k * 1000), (9e3, k * 1000)]):
            draw.line([sheet.spot(*p) for p in line], fill=(120, 116, 116), width=2)
    pencilled(draw, sheet)
    for place in json.loads((ROOT / "App/Resources/Data/Places.json").read_text()):
        x, y = sheet.spot(place["x"], place["z"])
        # Schoren is a part of Iseltwald and would run into its name.
        if not (0 < x < image.width and 0 < y < image.height) or place["kind"] == "Shore":
            continue
        dx, dz, size = NAMED.get(place["kind"], (150, 150, 40))
        named(image, sheet, place["name"], place["x"] + dx, place["z"] + dz, size, INK, 1)
    framed(image, draw, sheet)
    image = image.resize((SIDE, SIDE), Image.LANCZOS)
    compress(image, OUT / "Gear_Survey.color.ktx", True, fine=True)
    compress(folded(), OUT / "Gear_Survey.surface.ktx", False)


if __name__ == "__main__":
    main()
