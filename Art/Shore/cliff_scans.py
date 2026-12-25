"""Transfer shape and mineral value from the front of the three CC0 scans to a continuous wall."""

import json
import subprocess
from functools import cache
from pathlib import Path

import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from PIL import Image
from scipy import ndimage

CACHE = Path(__file__).resolve().parents[2] / "research/scratchpad/cliffs"


def files(name):
    folder = CACHE / name
    manifest = folder / f"{name}.gltf"
    binary = folder / f"{name}.bin"
    image = folder / f"textures/{name}_diff_4k.jpg"
    wanted = [manifest, binary, image]
    if not all(path.exists() for path in wanted):
        args = ["curl", "-fsSL", "--retry", "3", "-A", "asset-fetch"]
        listing = json.loads(subprocess.check_output([*args, f"https://api.polyhaven.com/files/{name}"]))
        model = listing["gltf"]["4k"]["gltf"]
        for path in wanted:
            if path.exists():
                continue
            item = model if path == manifest else model["include"][str(path.relative_to(folder))]
            path.parent.mkdir(exist_ok=True, parents=True)
            temp = path.with_suffix(".part")
            subprocess.run([*args, item["url"], "-o", temp], check=True)
            if temp.stat().st_size != item["size"]:
                raise ValueError(f"Incomplete download of {path}")
            temp.replace(path)
    return json.loads(manifest.read_text()), binary, image


@cache
def outcrop(name):
    return Outcrop(name)


class Outcrop:
    def __init__(self, name):
        model, binary, image = files(name)
        mesh = model["meshes"][0]["primitives"][0]

        def read(index, columns, kind=5126):
            accessor = model["accessors"][index]
            view = model["bufferViews"][accessor["bufferView"]]
            if accessor["componentType"] != kind or "byteStride" in view:
                raise ValueError(f"Unexpected layout for {name}")
            offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
            return np.fromfile(binary, "<f4" if kind == 5126 else "<u4", accessor["count"] * columns,
                               offset=offset).reshape(-1, columns)

        points = read(mesh["attributes"]["POSITION"], 3)
        self.faces = read(mesh["indices"], 3, 5125)
        self.uv = read(mesh["attributes"]["TEXCOORD_0"], 2)
        with Image.open(image) as source:
            self.grey = np.asarray(source.convert("L"))
        self.scene = EmbreeScene()
        TriangleMesh(self.scene, points[self.faces])
        print(name, "metres", np.ptp(points, 0).round(3), "triangles", len(self.faces), "map", self.grey.shape)

    def sample(self, x, y):
        origin = np.stack([x, y, np.full_like(y, 10.)], -1).reshape(-1, 3).astype(np.float32)
        direction = np.zeros_like(origin)
        direction[:, 2] = -1
        hit = self.scene.run(origin, direction, output=1)
        good = hit["primID"] >= 0
        a, b, c = self.uv[self.faces[hit["primID"][good]]].transpose(1, 0, 2)
        uv = a + (b - a) * hit["u"][good, None] + (c - a) * hit["v"][good, None]
        value = np.zeros(len(good))
        value[good] = ndimage.map_coordinates(self.grey, (uv * self.grey.shape - .5).T[::-1], order=1)
        # Keep the local contrast of the photograph, without importing the colour of its rock.
        value[good] = np.clip((value[good] / np.median(value[good])) ** 1.8, .16, 1.9)
        return (10. - hit["tfar"]).reshape(x.shape), value.reshape(x.shape), good.reshape(x.shape)


COAST, RIDGE, BLOCK = "coastal_cliff_02", "mountainside", "namaqualand_cliff_02"


def ledges(x, y, spacing, seed):
    """Cut seven overlapping coastal panels. The other scans supply the long ledge and the two ends."""
    rng = np.random.default_rng(seed)
    weight = np.zeros_like(x)
    relief = np.zeros_like(x)
    value = np.zeros_like(x)

    def place(scan, centre, altitude, source, width, scale, tilt, mirror=False):
        patch = np.abs(x[0] - centre) < width * .5
        u, v = (x[:, patch] - centre) / scale, (y[:, patch] - altitude) / scale
        a = np.radians(tilt)
        across = u * np.cos(a) + v * np.sin(a)
        up = v * np.cos(a) - u * np.sin(a)
        depth, tone, valid = scan.sample(source + (-across if mirror else across), up)
        # The survey supplies the broad slope. Keep the measured projections, breaks and recesses.
        sigma = .76 / spacing
        mean = ndimage.gaussian_filter(np.where(valid, depth, 0.), sigma)
        mean /= np.maximum(.001, ndimage.gaussian_filter(valid.astype(float), sigma))
        edge = (width * .5 - abs(x[:, patch] - centre)) / .65
        w = np.clip(edge, 0, 1) * np.minimum(1., ndimage.distance_transform_edt(valid) * spacing / .38)
        relief[:, patch] += w * np.clip((depth - mean) * scale, -.64, .78)
        value[:, patch] += w * tone
        weight[:, patch] += w

    coast, ridge, block = outcrop(COAST), outcrop(RIDGE), outcrop(BLOCK)
    panels = [(-16, 1.28, 9), (6, 1.21, -12), (-5, 1.34, -8),
                                                (16, 1.30, 14), (0, 1.38, 6), (-11, 1.28, -7), (11, 1.36, 11)]
    if seed:
        rng.shuffle(panels)
    for i, (source, scale, angle) in enumerate(panels):
        place(coast, 9 * i - 27, -.95, source, 10.7, scale, angle, (i + seed) % 2 == 1)
    # Every wall sets them elsewhere, or one would meet the same ledge at each.
    side = 1 if seed % 2 == 0 else -1
    by = rng.uniform(-4, 4) if seed else 0
    place(ridge, side * -15 + by, -.6, 0, 11, 1.24, 13, True)
    place(ridge, side * 19 + by, 3, 0, 10, .91, -9)
    place(block, side + by, 4, 0, 21, 1.16, -8, True)
    place(block, side * -23 + by, 6, 0, 17, 1.08, 6)
    place(block, side * 26 + by, 5.5, 0, 18, 1.25, -11)
    fade = np.clip(12. - y, 0., 1.)
    print("scan coverage below 12 m", np.mean(weight[(y >= 0) & (y < 12)] > 0).round(3))
    return relief / np.maximum(weight, 1.) * fade, 1. + (value - weight) / np.maximum(weight, 1.) * fade
