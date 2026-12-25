"""Dress a surveyed building: walls, floors of windows, balconies, roof, chimney, base."""

from dataclasses import dataclass, replace

import numpy as np
import shapely

import cladding
import joinery
import relief
import roofing
from joinery import CREAM, Wall
from mesh import Mesh, WHITE, swatch
from surveyed import UP

STOREY = 2.65


@dataclass
class Style:
    """How one building is made. Skins come with the tint that colours them."""

    lower: tuple = ("Built_Plaster", (1.5, 1.45, 1.35))
    upper: tuple = ("Built_Log", (0.9, 0.85, 0.8))
    lower_floors: int = 1
    base: tuple = ("Built_Rubble", (0.9, 0.9, 0.9))
    base_high: float = 0.45
    trim: tuple = (0.42, 0.33, 0.26)
    roof: roofing.Look = None
    frame: tuple = CREAM
    casing: tuple = CREAM
    casing_wide: float = 0.085
    hood: bool = False
    panes: int = 3
    reveal: float = 0.09
    sill: tuple = ("Built_Beam", (0.6, 0.5, 0.42))
    reveal_skin: str = "Built_Paint"
    reveal_tint: tuple = CREAM
    shutter: tuple = None
    door: tuple = ("Built_Board", (1.1, 0.9, 0.7))
    window: tuple = (0.92, 1.22)
    pitch: float = 2.1
    pairs: bool = False
    storey: float = STOREY
    balcony: tuple = (0.62, 0.45, 0.33)
    balcony_skin: str = "Built_Beam"
    balconies: bool = True
    railing: object = 0
    brackets: bool = True
    flowers: bool = True
    chimneys: int = 1
    windows: bool = True
    barn: bool = False
    belts: tuple = None
    corners: tuple = None


CLAY = [(0.56, 0.4, 0.34), (0.72, 0.46, 0.37), (0.47, 0.36, 0.32), (0.82, 0.5, 0.39)]
SHUTTERS = [swatch("2F5140"), swatch("7A2321"), swatch("3D5F4A"), None, swatch("5B3A26")]


def look_of(photo, random):
    """Roof material from the colour of the roof in the aerial photograph."""
    r, g, b = photo
    if r > b * 1.13:
        return roofing.Look(tint=CLAY[random.integers(4)], moss=random.uniform(0.15, 0.5))
    if random.random() < 0.3:
        return roofing.Look("Built_Shingle", (0.75, 0.72, 0.7), moss=0.45)
    if random.random() < 0.5:
        return roofing.Look(tint=(0.5, 0.45, 0.43), moss=random.uniform(0.3, 0.6))
    return roofing.Look("Built_Slate", (0.95, 0.9, 0.88), moss=0.25)


def style_of(building, photo):
    """A likely style for an ordinary house, from its size and its place in the list."""
    random = np.random.default_rng(building.number)
    size = building.high - building.low
    area = building.foot.area
    look = look_of(photo, random)
    style = Style(roof=look, shutter=SHUTTERS[random.integers(5)], railing=int(random.integers(3)))
    age = random.random()
    if area < 34 or size[1] < 4.6:
        return replace(style, lower=("Built_Board", (1.3, 1.2, 1.1)), upper=("Built_Board", (1.3, 1.2, 1.1)), balconies=False, chimneys=0,
                       windows=area > 16, shutter=None, barn=area > 16 and age < 0.6)
    if age < 0.14 and area > 60:
        return replace(style, upper=("Built_Board", (1.0, 0.9, 0.82)), balconies=False, chimneys=0, windows=False, barn=True, shutter=None,
                       lower=("Built_Rubble", (0.95, 0.93, 0.9)))
    if age < 0.45:
        # Old houses: dark squared logs, rows of small windows.
        return replace(style, upper=("Built_Log", (0.62, 0.54, 0.48)), window=(0.78, 1.05), pitch=1.55, trim=(0.32, 0.25, 0.2),
                       balcony=(0.42, 0.32, 0.25))
    if age < 0.75:
        stain, rail = [((1.15, 0.9, 0.7), (0.75, 0.5, 0.34)), ((1.6, 0.92, 0.62), (0.6, 0.3, 0.18))][building.number % 2]
        return replace(style, upper=("Built_Log", stain), balcony=rail)
    if age < 0.9:
        # Many newer houses wear a warm orange stain.
        stain = [(0.95, 0.85, 0.75), (1.75, 1.05, 0.65)][building.number % 2]
        return replace(style, upper=("Built_NewBoard", stain), balcony=(0.9, 0.62, 0.42), window=(1.3, 1.25), pitch=2.7, panes=1)
    plaster = [(1.5, 1.45, 1.35), (1.45, 1.3, 1.0), (1.4, 1.25, 1.1)][random.integers(3)]
    return replace(style, lower=("Built_Plaster", plaster), upper=("Built_Plaster", plaster), lower_floors=9, pitch=2.4)


def spread(width, pitch, item, pairs):
    """Left edges of evenly spread windows on a wall, centred on it."""
    count = int((width - 0.7) / pitch)
    if count < 1:
        return [width / 2 - item / 2] if width > item + 0.9 else []
    centre = width * (np.arange(count) + 0.5) / count
    if pairs:
        return [c + s for c in centre for s in (-item - 0.09, 0.09)]
    return list(centre - item / 2)


class House:
    def __init__(self, building, ground, style, near):
        self.building, self.style, self.near = building, style, near
        self.fine = near and style.roof.fine
        self.mesh = Mesh(building.number)
        x, _, z = building.centre
        self.ground = lambda u, v: ground.height(u + x, v + z)
        ring = np.array(building.foot.convex_hull.exterior.coords)
        heights = self.ground(ring[:, 0], ring[:, 1])
        self.low = float(heights.min())
        self.level = float(np.median(heights))

    def build(self):
        gables = self.gables()
        for plane in self.building.walls:
            wall = Wall(self.mesh, plane, self.near)
            wall.fine = self.fine
            if self.fine and wall.shape.area > 0.8:
                wall.detail = Mesh(self.building.number)
            self.furnish(wall, plane is gables)
            if wall.detail is not None:
                relief.panels(wall)
        for piece in self.building.roofs:
            roofing.roof(self.mesh, self.building, piece, self.style.roof, self.near, self.building.foot, self.ground)
        for k in range(self.style.chimneys if len(self.building.roofs) > 1 else 0):
            self.chimney(k)
        return self.mesh

    def gables(self):
        """The show side: the tallest pointed wall, or else the longest."""
        def rank(plane):
            return (len(plane.shape.exterior.coords) > 5 if plane.shape.geom_type == "Polygon" else False, plane.shape.area)
        lakeward = lambda p: 1.35 if self.ground(*(p.at([p.shape.centroid.coords[0]])[0] + 25 * p.n)[[0, 2]]) < self.level else 1.0
        return max(self.building.walls, key=lambda p: (rank(p)[0], rank(p)[1] * lakeward(p)), default=None)

    def furnish(self, wall, show):
        style = self.style
        a, foot, b, top = wall.shape.bounds
        wide = b - a
        lower_top = self.level + 0.25 + style.storey * style.lower_floors
        floors = self.level + 0.25 + style.storey * np.arange(12)
        if foot > self.level + 2.2:
            floors = foot + 0.15 + style.storey * np.arange(3)
            lower_top = foot - 1 if style.lower_floors < 9 else top + 1
        if style.barn:
            self.barn(wall, show, a, b, lower_top)
        elif style.windows and wide > 1.7:
            self.windows(wall, show, floors[floors < top - 1.6], a, b, foot, top)
        self.surfaces(wall, min(lower_top, top + 1), a, b, foot, top)

    def windows(self, wall, show, floors, a, b, foot, top):
        style = self.style
        w, h = style.window
        wide = b - a
        entrance = show or (self.mesh.random.random() < 0.3)
        for k, floor in enumerate(floors):
            sits = floor + style.storey - 0.42 - h
            step = max(style.pitch, 2 * w + 0.4) if style.shutter and not style.pairs else style.pitch
            for left in spread(wide, step, w, style.pairs):
                u = a + left
                if not wall.room_for(u, sits, w, h):
                    continue
                p = wall.at(u + w / 2, 0, 0.8)
                if self.ground(p[0], p[2]) > sits - 0.15:
                    continue
                if k == 0 and entrance and foot < self.level + 1 and abs(self.ground(p[0], p[2]) - floor + 0.25) < 0.7:
                    entrance = False
                    joinery.door(wall, u - 0.05, floor, 1.0, 2.08, style)
                    continue
                joinery.window(wall, u, sits, w, h, style)
                if style.shutter and not style.pairs:
                    joinery.shutters(wall, u, sits, w, h, style)
                if style.flowers and not (show and style.balconies and k > 0) and self.mesh.random.random() < (0.55 if show else 0.2):
                    joinery.flower_box(wall, (u + 0.02, u + w - 0.02), sits - 0.2, 0.08, style)
            if show and style.balconies and k > 0 and wide > 4:
                self.balcony(wall, floor, a, b)

    def balcony(self, wall, floor, a, b):
        """As wide as the wall is at that height, and no deeper than the roof above shelters."""
        slice_ = wall.shape.intersection(shapely.box(a, floor + 1.7, b, floor + 1.9))
        if slice_.is_empty:
            return
        left, _, right, _ = slice_.bounds
        if right - left < 2.6:
            return
        cover = 1.25
        middle = wall.at((left + right) / 2, 0)
        for d in (0.7, 0.95, 1.2):
            p = middle + wall.n * d
            if self.building.roof_height(p[0], p[2]) < floor:
                cover = d - 0.15 if d > 0.7 else 0.95
                break
        joinery.balcony(wall, (left + 0.12, right - 0.12), floor, cover, self.style, self.style.flowers)

    def barn(self, wall, show, a, b, lower_top):
        style = self.style
        if show and b - a > 4:
            w = min(3.0, (b - a) * 0.45)
            middle = (a + b) / 2
            if wall.room_for(middle - w / 2, self.level + 0.2, w, 2.7, 0.1):
                joinery.door(wall, middle - w / 2, self.level + 0.1, w, 2.7, style, True)
        for left in spread(b - a, 3.2, 0.6, False):
            if wall.room_for(a + left, lower_top - 1.0, 0.6, 0.45) and not any(h.intersects(shapely.box(a + left - 0.2, lower_top - 1.2, a + left + 0.8, lower_top)) for h in wall.holes):
                joinery.window(wall, a + left, lower_top - 1.0, 0.6, 0.45, style)

    def surfaces(self, wall, lower_top, a, b, foot, top):
        """The wall itself, with openings cut out, its base, and the boards that finish it."""
        style, mesh = self.style, self.mesh
        shape = wall.shape
        if foot < self.level + 1.5:
            # Down into the ground wherever it falls away.
            line = [wall.at(u, 0) for u in np.linspace(a, b, 8)]
            deep = min(float(self.ground(p[0], p[2])) for p in line) - 0.5
            bottom = shape.intersection(shapely.box(a, foot, b, foot + 0.4)).bounds
            if len(bottom) == 4 and deep < foot + 0.4 and np.isfinite(bottom[0]):
                shape = shape.union(shapely.box(bottom[0], deep, bottom[2], foot + 0.41))
            foot = deep
        whole = shape
        for hole in wall.holes:
            shape = shape.difference(hole)
        spacing = 0.55 if self.fine else 6
        base_top = self.level + style.base_high
        zones = [(style.base, foot - 1, base_top, 0.05 if self.near else 0.02), (style.lower, base_top, lower_top, 0.0),
                 (style.upper, lower_top, top + 1, 0.0)]
        for (skin, tint), low, high, out in zones:
            part = shape.intersection(shapely.box(a - 1, low, b + 1, high)) if high > low else None
            if part is None or part.is_empty:
                continue
            if self.near and style.roof.fine and skin in cladding.BOARDS:
                cladding.boards(wall, part, skin, tint, low, self.building.number + int(abs(a * 100)))
                continue
            finish = dict(tint=tint, grime=0.7 if low < foot else 0.45, moss=0.35 if low < foot else 0.0)
            mesh.sheet(skin, part, wall.at(0, 0, out), wall.u, UP, spacing, **finish)
            relief.surface(wall, part, wall.at(0, 0, out), wall.u, UP, skin, **finish)
        if self.near and base_top > foot:
            self.ledge(wall, whole, base_top, "Built_Limestone", (0.85, 0.85, 0.85), 0.05, 0.075)
        if style.upper[0] != style.lower[0] and lower_top < top - 0.4:
            self.ledge(wall, whole, lower_top, "Built_Beam", style.trim, 0.2, 0.07)
        if self.fine and style.upper[0] == "Built_Log" and top > lower_top + 1:
            cladding.log_ends(wall, whole.intersection(shapely.box(a, lower_top, b, top)), lower_top, style.trim)
        for k in range(1, 9) if style.belts else ():
            self.ledge(wall, whole, self.level + 0.25 + style.storey * k, "Built_Paint", style.belts, 0.26, 0.045)
        if style.corners:
            for left, right in ((a, a + 0.34), (b - 0.34, b)):
                board = whole.intersection(shapely.box(left, base_top, right, top + 1))
                if not board.is_empty and b - a > 1.5:
                    mesh.prism("Built_Paint", board, wall.at(0, 0, 0), wall.u, UP, 0.03, back=False, tint=style.corners)

    def ledge(self, wall, whole, height, skin, tint, high, deep):
        line = whole.intersection(shapely.box(-1e4, height - 0.01, 1e4, height + 0.01))
        for part in shapely.get_parts(line):
            if not part.is_empty and part.bounds[2] - part.bounds[0] > 0.3:
                wall.box(skin, (part.bounds[0] - deep, part.bounds[2] + deep), (height - high / 2, height + high / 2), (0, deep), tint=tint, grime=0.3)

    def flue(self, k):
        """The slope a chimney stands on, where it leaves the roof, and how high it rises. Nothing if there is no room."""
        roofs = sorted((r for r in self.building.roofs if r.n[1] < 0.985), key=lambda r: -r.shape.area)[: 2]
        if len(roofs) <= k:
            return None
        piece = roofs[k]
        west, south, east, north = piece.shape.bounds
        spot = np.array([west + (east - west) * (0.35 if k == 0 else 0.68), south + (north - south) * 0.72])
        if not piece.shape.contains(shapely.Point(*spot)):
            return None
        p = piece.at(spot)
        crown = max(r.at(np.array(r.shape.exterior.coords if r.shape.geom_type == "Polygon" else r.shape.convex_hull.exterior.coords))[:, 1].max() for r in roofs)
        return piece, p, max(0.9, crown - p[1] + 0.45)

    def chimney(self, k):
        flue = self.flue(k)
        if flue is None:
            return
        piece, p, high = flue
        side = np.array([piece.u[0], 0, piece.u[2]])
        axes = np.stack([side, UP, np.cross(side, UP)])
        mesh = self.mesh
        mesh.box("Built_Plaster", p, axes, (-0.32, -0.7, -0.3), (0.32, high, 0.3), "-v", tint=(1.2, 1.15, 1.05), grime=0.8, moss=0.1)
        mesh.box("Built_Limestone", p, axes, (-0.42, high, -0.4), (0.42, high + 0.08, 0.4), tint=(0.8, 0.8, 0.8), moss=0.3)
        if self.fine:
            # The apron follows the pitched tiles, with upstands against the masonry.
            pitch = np.stack([piece.u, piece.v, piece.n])
            run = 0.44 / piece.n[1]
            for wide, reach, rise in ((0.46, run, 0.066), (0.355, 0.34 / piece.n[1], 0.21)):
                mesh.box("Built_Metal", p, pitch, (-wide, -reach, -0.015), (wide, reach, rise), "-w", tint=(0.26, 0.18, 0.14))
            for x in (-0.3, 0.22):
                for z in (-0.28, 0.2):
                    mesh.box("Built_Limestone", p, axes, (x, high + 0.08, z), (x + 0.08, high + 0.3, z + 0.08), tint=(0.7, 0.7, 0.7))
            mesh.box("Built_Limestone", p, axes, (-0.44, high + 0.3, -0.42), (0.44, high + 0.36, 0.42), tint=(0.7, 0.7, 0.7), moss=0.5)
