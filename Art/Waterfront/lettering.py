"""Everything along the shore with words or a flag on it, painted on one sheet. The texts are this game's own."""

import numpy as np

SIZE = 2048
YELLOW, BLACK, WHITE, BLUE, RED = (238, 176, 6), (22, 22, 24), (236, 236, 230), (18, 58, 120), (196, 22, 26)
ENAMEL, GOLD = (214, 213, 208), (186, 146, 60)
# Left, top, width, height in pixels.
SHEET = {
    "iseltwald": (0, 0, 1024, 192), "giessbach": (1024, 0, 1024, 192),
    "timetable": (0, 200, 700, 1000),
    "arm0": (720, 200, 660, 150), "arm1": (720, 358, 660, 150), "arm2": (720, 516, 660, 150),
    "arm3": (720, 674, 660, 150), "place": (720, 832, 420, 150),
    "flag": (1400, 200, 640, 640), "gauge": (1960, 860, 80, 1180),
    "ship": (0, 1210, 1024, 128), "scroll": (0, 1346, 1024, 160),
    "private": (720, 1000, 420, 190), "bathing": (1160, 860, 420, 190),
    "number": (1160, 1060, 420, 110), "map": (0, 1516, 700, 520), "blaze": (1600, 860, 340, 170),
    "dial": (1400, 1200, 300, 300),
}


NAMES = ("Linde", "Moos", "Fluh", "Elva", "Silber", "Flosse")
for i, name in enumerate(NAMES):
    SHEET[name] = (730 + (i % 2) * 606, 1520 + (i // 2) * 170, 588, 136)


# Blender needs the sheet coordinates but has no image processing packages.
def font(size, bold=False):
    from PIL import ImageFont

    return ImageFont.truetype("/System/Library/Fonts/HelveticaNeue.ttc", size, index=1 if bold else 0)


def spot(name):
    """UV rectangle of a sign: left, top, right, bottom with V down."""
    x, y, w, h = SHEET[name]
    return (x + 2) / SIZE, (y + 2) / SIZE, (x + w - 2) / SIZE, (y + h - 2) / SIZE


def plate(name, ground):
    from PIL import Image, ImageDraw

    x, y, w, h = SHEET[name]
    image = Image.new("RGB", (w, h), ground)
    return image, ImageDraw.Draw(image)


def station(name, text):
    image, pen = plate(name, BLUE)
    pen.text((512, 94), text, WHITE, font(128, True), "mm")
    pen.rectangle((8, 8, 1015, 183), outline=WHITE, width=5)
    return image


def arm(name, rows):
    image, pen = plate(name, YELLOW)
    for i, (place, time) in enumerate(rows):
        pen.text((64, 38 + i * 38), place, BLACK, font(33, True), "lm")
        pen.text((560, 38 + i * 38), time, BLACK, font(33), "rm")
    return image


def timetable():
    image, pen = plate("timetable", WHITE)
    pen.rectangle((0, 0, 700, 120), fill=BLUE)
    pen.text((30, 60), "Fahrplan  Brienzersee", WHITE, font(50, True), "lm")
    pen.text((30, 150), "Sommer, täglich", BLACK, font(30, True), "lm")
    stops = ["Interlaken Ost", "Bönigen", "Ringgenberg", "Niederried", "Iseltwald", "Oberried", "Giessbach See",
             "Brienz"]
    for row, stop in enumerate(stops):
        y = 212 + row * 44
        if row % 2 == 0:
            pen.rectangle((20, y - 22, 680, y + 22), fill=(216, 224, 232))
        pen.text((30, y), stop, BLACK, font(27, stop in ("Iseltwald", "Giessbach See")), "lm")
        back = 212 + 420 + (7 - row) * 44
        if row % 2 == 0:
            pen.rectangle((20, back - 22, 680, back + 22), fill=(216, 224, 232))
        pen.text((30, back), stop, BLACK, font(27, stop in ("Iseltwald", "Giessbach See")), "lm")
        for column, start in enumerate((547, 667, 787, 907)):
            out, home = start + [0, 12, 19, 32, 44, 51, 62, 73][row], start + 95 + [73, 61, 54, 41, 29, 22, 11, 0][row]
            for y_, t in ((y, out), (back, home)):
                pen.text((330 + column * 100, y_), f"{t // 60}.{t % 60:02}", BLACK, font(26), "lm")
    return image


def flag():
    image, pen = plate("flag", RED)
    # Arms one sixth longer than wide, as the law has it.
    unit = 640 / 32
    pen.rectangle((13 * unit, 6 * unit, 19 * unit, 26 * unit), fill=WHITE)
    pen.rectangle((6 * unit, 13 * unit, 26 * unit, 19 * unit), fill=WHITE)
    return image


def gauge():
    image, pen = plate("gauge", WHITE)
    for i in range(118):
        if i % 2 == 0:
            pen.rectangle((44 if i % 10 else 26, i * 10, 80, i * 10 + 9), fill=BLACK)
        if i % 10 == 0:
            pen.text((4, i * 10 + 4), str(11 - i // 10), RED, font(30, True), "lt")
    return image


def scroll():
    """Gilt leaves at the bow."""
    image, pen = plate("scroll", ENAMEL)
    for i in range(9):
        x, r = 60 + i * 104, 52 - i * 3.6
        for t in np.linspace(0, 1, 26):
            a = t * 5.2 + (np.pi if i % 2 else 0)
            q = r * (1 - 0.75 * t)
            px, py = x + q * np.cos(a), 80 + q * np.sin(a)
            w = 7 - 4 * t
            pen.ellipse((px - w, py - w, px + w, py + w), fill=GOLD)
        pen.line((x, 80 + (r if i % 2 else -r), x + 104, 80 + (r if i % 2 else -r) * 0.7), fill=GOLD, width=7)
    return image


def survey():
    image, pen = plate("map", (214, 226, 205))
    pen.rectangle((0, 0, 700, 60), fill=BLUE)
    pen.text((20, 30), "Uferweg Iseltwald – Giessbach", WHITE, font(30, True), "lm")
    shore = [(0, 400), (90, 380), (170, 300), (205, 262), (240, 330), (330, 300), (430, 250), (560, 180), (700, 90)]
    pen.polygon([(0, 60), (700, 60)] + shore[::-1], fill=(120, 178, 200))
    pen.line([(x, y + 16) for x, y in shore], fill=RED, width=5)
    for k in range(5):
        pen.line([(x, y + 60 + k * 34) for x, y in shore], fill=(176, 150, 110), width=2)
    return image


def private(name, lines):
    image, pen = plate(name, WHITE)
    pen.rectangle((6, 6, 413, 183), outline=BLACK, width=4)
    for i, text in enumerate(lines):
        pen.text((210, 95 + (i - (len(lines) - 1) / 2) * 54), text, BLACK, font(44, i == 0), "mm")
    return image


def signs(flat):
    from PIL import Image
    from scipy.ndimage import zoom

    sheet = Image.new("RGB", (SIZE, SIZE), (150, 150, 146))
    ship, pen = plate("ship", ENAMEL)
    pen.text((512, 64), "·  LÖTSCHBERG  ·", (150, 28, 24), font(104, True), "mm")
    place, pen = plate("place", WHITE)
    pen.text((210, 48), "Iseltwald", BLACK, font(50, True), "mm")
    pen.text((210, 106), "566 m", BLACK, font(40), "mm")
    number, pen = plate("number", WHITE)
    pen.text((210, 56), "BE 4127", BLACK, font(82, True), "mm")
    blaze, pen = plate("blaze", (150, 150, 146))
    pen.polygon([(0, 85), (170, 0), (340, 85), (170, 170)], fill=YELLOW)
    dial, pen = plate("dial", WHITE)
    for i in range(12):
        a = i * np.pi / 6
        pen.line([(150 + r * np.sin(a), 150 - r * np.cos(a)) for r in (112, 138)], fill=BLACK, width=12)
    pen.line((150, 150, 90, 100), fill=BLACK, width=14)
    pen.line((150, 150, 190, 48), fill=BLACK, width=10)
    pages = {
        "iseltwald": station("iseltwald", "Iseltwald"), "giessbach": station("giessbach", "Giessbach See"),
        "timetable": timetable(), "flag": flag(), "gauge": gauge(), "ship": ship, "scroll": scroll(),
        "place": place, "number": number, "blaze": blaze, "dial": dial, "map": survey(),
        "arm0": arm("arm0", [("Bönigen", "2 h"), ("Interlaken Ost", "2 h 40 min")]),
        "arm1": arm("arm1", [("Giessbach", "1 h 30 min"), ("Brienz", "2 h 50 min"), ("Uferweg", "")]),
        "arm2": arm("arm2", [("Schiffstation", "5 min")]),
        "arm3": arm("arm3", [("Burgstollen", "1 h 10 min"), ("Axalp", "3 h 30 min")]),
        "private": private("private", ["Privatsteg", "Kein Zutritt"]),
        "bathing": private("bathing", ["Badeplatz", "Auf eigene Gefahr"]),
    }
    for name in NAMES:
        board, pen = plate(name, (23, 45, 58))
        pen.rounded_rectangle((7, 7, 580, 128), radius=12, outline=GOLD, width=5)
        pen.text((294, 65), name.upper(), (247, 225, 151), font(82, True), "mm")
        pages[name] = board
    for name, image in pages.items():
        sheet.paste(image, SHEET[name][:2])
    color = np.asarray(sheet, np.float32) / 255
    rng = np.random.default_rng(8)
    dust = zoom(rng.uniform(0.88, 1, (128, 128)), 16, order=3)[..., None]
    return color * dust * 0.92, flat(np.zeros((SIZE, SIZE)), 0, 0.34)
