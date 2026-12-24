"""Close faces of the quays, boat sheds and jetties. The same atlas rectangles drive the mesh and its skin."""

from functools import cache

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates

from atlas import BOARDS, DECK, SIDING
from fetch import CACHE
from mesh import Mesh, unit

# Height range of each scanned board, excluding outliers in the deep cracks.
RANGES = {"brown_planks_09": (38, 201), "wood_planks_grey": (108, 141),
          "old_planks_02": (136, 223), "weathered_brown_planks": (117, 188)}


@cache
def scan(name):
    with Image.open(CACHE / f"{name}.height.jpg") as image:
        raw = np.asarray(image.convert("L"), np.float32)
    return gaussian_filter(raw, 3.7, mode="wrap")


def sample(uv, skin):
    if skin == "Wall":
        image = scan("rock_wall_08")
        low, high = 105, 231
        coords, rise = uv * 2, 0.045
    else:
        index = int(uv[..., 1].mean() * BOARDS)
        name, turn, a, b, _, _ = (DECK if skin == "Deck" else SIDING)[index]
        image = scan(name)
        if turn:
            image = np.rot90(image)
        low, high = RANGES[name]
        coords = uv.copy()
        coords[..., 1] = a + 0.006 + (uv[..., 1] * BOARDS - index) * (b - a - 0.012)
        rise = 0.0031 if skin == "Deck" else 0.0043
    texels = np.moveaxis(coords[..., ::-1], -1, 0) * len(image) - 0.5
    h = map_coordinates(image, texels, order=1, mode="grid-wrap")
    return 0.00025 + rise * np.clip((h - low) / (high - low), 0, 1)


class Wear:
    def __init__(self):
        self.panels = {}

    def patch(self, place, normal, skin, surface, uv, tint):
        outward = place[:3, :3] @ normal
        centre = place[:3, :3] @ surface.mean((0, 1)) + place[:3, 3]
        key = (*np.rint(outward), *np.floor(centre / 5))
        if key not in self.panels:
            self.panels[key] = (Mesh(), outward)
        patch, _ = self.panels[key]
        patch.place = place
        patch.grid(skin, surface, tint, uv=uv)

    def plank(self, place, skin, corners, uv, tint):
        sides = corners[[1, 3]] - corners[0]
        lengths = np.linalg.norm(sides, axis=1)
        if lengths.min() < 0.055 or lengths.max() < 0.28:
            return
        # The deck is often viewed from a few centimetres above its edge.
        pitch = np.where(lengths > 0.24, 0.011, 0.0055) if skin == "Deck" else np.where(lengths > 0.24, 0.016, 0.007)
        rows, cols = np.ceil(lengths / pitch).astype(int) + 1
        along = np.linspace(0, 1, rows)[:, None, None]
        across = np.linspace(0, 1, cols)[None, :, None]
        tex = uv[0] + along * (uv[1] - uv[0]) + across * (uv[3] - uv[0])
        h = sample(tex, skin)
        # End the surface at the original bevel instead of leaving a detached edge.
        h[[0, -1], :] = h[:, [0, -1]] = 0.00008
        n = unit(np.cross(*sides))
        surface = corners[0] + along * sides[0] + across * sides[1] + h[..., None] * n
        self.patch(place, n, skin, surface, tex, tint)

    def stone(self, place, x, y, z, uv):
        # Subdivide the backing triangles on the same diagonal so that even pits sit above the backing.
        rows, cols = z.shape
        u, v = np.meshgrid(np.linspace(0, cols - 1, (cols - 1) * 12 + 1),
                            np.linspace(0, rows - 1, (rows - 1) * 10 + 1))
        i, j = np.minimum(u.astype(int), cols - 2), np.minimum(v.astype(int), rows - 2)
        a, b = u - i, v - j
        depth = z[j, i] * np.maximum(1 - a - b, 0) + z[j + 1, i + 1] * np.maximum(a + b - 1, 0)
        depth += z[j, i + 1] * np.minimum(a, 1 - b) + z[j + 1, i] * np.minimum(1 - a, b)
        tex = np.stack([map_coordinates(channel, (v, u), order=1) for channel in uv.transpose(2, 0, 1)], 2)
        depth -= sample(tex, "Wall")
        surface = np.stack([map_coordinates(x, (v, u), order=1), map_coordinates(y, (v, u), order=1), depth], 2)
        # A quay can run for 41 m. Keep the same seam positions but stream just the facing bays.
        for j in range(0, len(surface) - 1, 230):
            for i in range(0, surface.shape[1] - 1, 260):
                bay = np.s_[j : j + 231, i : i + 261]
                self.patch(place, np.array([0, 0, -1]), "Wall", surface[bay], tex[bay], (1, 1, 1))

    def save(self, path):
        panels = []
        for index, (mesh, direction) in enumerate(self.panels.values()):
            points = np.concatenate([table["p"] for pieces in mesh.groups.values() for table, _ in pieces])
            name = f"{path.stem}Face{index}"
            mesh.save(path.with_name(name + ".model"))
            panels.append(dict(name=name, low=points.min(0).tolist(), high=points.max(0).tolist(), normal=direction.tolist()))
        return panels
