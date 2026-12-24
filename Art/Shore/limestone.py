"""Build fallen limestone and shingle. Run from the root after Art/Shore/stock.py."""

import subprocess

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree

import stock
from cards import Bush

# Long axis, thickness across the beds, breadth in metres. The same joint cuts a thin slab
# and a thick block quite differently. Local Y follows the bedding even after a fall.
BLOCKS = [
    (1.47, 1.05, 1.21), (1.96, 1.26, 1.09), (1.22, .81, 1.36), (2.10, 1.35, 1.84),
    (1.81, .92, 1.16), (1.16, 1.18, .93), (1.67, 1.13, 1.08), (1.85, .84, 1.39),
    (2.22, .59, 1.35), (1.72, .46, .84), (1.62, .39, 1.13), (1.31, .55, 1.09),
]


def surface(divisions):
    """Six joined grids. Every ray from the centre meets exactly one face."""
    axis = np.linspace(-1, 1, divisions + 1)
    u, v = (a.ravel() for a in np.meshgrid(axis, axis))
    base = np.arange(len(u)).reshape(divisions + 1, -1)[:-1, :-1].ravel()
    triangles = base[:, None] + [0, 1, divisions + 1, divisions + 1, 1, divisions + 2]
    points, faces = [], []
    for i in range(3):
        for sign in (1, -1):
            tri = triangles.reshape(-1, 3) + len(points) * len(u)
            faces.append(tri[:, ::sign])
            points.append(np.roll(np.stack([u, v, np.full_like(u, sign)], 1), i, 1))
    rays, index = np.unique(np.concatenate(points), axis=0, return_inverse=True)
    return rays, index[np.concatenate(faces)]


def cut(rng, rays, extent):
    # Two broad bedding planes, steep joints and a few oblique breaks at the corners.
    planes = np.vstack([np.eye(3), -np.eye(3)])
    planes += rng.normal(0, .24, planes.shape) * np.tile([[1], [.24], [1]], (2, 1))
    corners = rng.normal(size=(13, 3))
    planes = np.vstack([planes, corners])
    planes /= np.linalg.norm(planes, axis=1, keepdims=True)
    planes[6:] /= rng.uniform(.96, 1.36, (len(corners), 1))
    distance = np.full(len(rays), -np.inf)
    for plane in planes:
        distance = np.maximum(distance, rays @ plane)
    p = rays / distance[:, None]
    x, y, z = p.T

    def noise(freq):
        grid = rng.normal(size=(31, 31, 31))
        return ndimage.map_coordinates(grid, p.T * freq, order=1, mode="grid-wrap")

    # Undercut a few beds. A joint widens towards the side where a flake broke off.
    bed = y + .09 * x + .032 * z + .022 * noise(2)
    recess = np.zeros(len(p))
    for _ in range(rng.integers(3, 7)):
        away = bed - rng.uniform(-.91, .91)
        wear = np.clip(.48 + rng.uniform(-1, 1) * x + rng.uniform(-1, 1) * z, 0, 1)
        recess += wear * np.maximum(0, rng.uniform(.04, .13) - abs(away) * rng.uniform(.6, 1.4))
    for _ in range(3):
        split = p @ rng.normal(size=3) + rng.uniform(-.7, .7) + .035 * noise(3)
        recess += np.maximum(0, .085 - abs(split)) * np.clip(.42 + noise(1.4), 0, 1)
    flake = .042 * noise(2.3) + .019 * noise(6) + .009 * noise(14) + .004 * noise(28)
    p *= (1 + flake - recess)[:, None]
    return (p - p.min(0)) * (extent / np.ptp(p, 0)) - np.array(extent) * [.5, 0, .5]


def nested(fine, medium, coarse):
    # All three grids share corners and seams. Collapsing the triangles across a deep
    # joint can weld opposite lips and leave a non-manifold edge.
    rays, faces = surface(fine)
    tree = cKDTree(rays)
    levels = [(slice(None), faces)]
    for divisions in (medium, coarse):
        subset, tris = surface(divisions)
        distance, indices = tree.query(subset)
        assert distance.max() < 1e-6
        levels.append((indices, tris))
    return rays, levels


def finish(p, faces):
    tri = p[faces]
    cross = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    normal = np.zeros_like(p)
    for i in range(3):
        np.add.at(normal, faces[:, i], cross)
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
    # On the narrow lip of a fracture the broad face opposite can pull all
    # three smooth normals behind the lip. Restore its direction locally.
    outward = cross / np.linalg.norm(cross, axis=1, keepdims=True)
    for _ in range(3):
        alignment = (normal[faces].mean(1) * outward).sum(1)
        if alignment.min() > .01:
            break
        lip = alignment < .02
        for i in range(3):
            np.add.at(normal, faces[lip, i], outward[lip] * (.08 - alignment[lip, None]))
        normal /= np.linalg.norm(normal, axis=1, keepdims=True)
    # The shader projects the scan in metres. The two spare coordinates hold the bed
    # and how far this vertex sits inside or outside its neighbours.
    mid = tri.mean(1)
    curvature = np.zeros(len(p))
    for i in range(3):
        ids = faces[:, i]
        delta = p[ids] - mid
        slope = (delta * normal[ids]).sum(1) / np.maximum(np.linalg.norm(delta, axis=1), 1e-10)
        np.add.at(curvature, ids, slope)
    bed = p @ np.array([.066, 1., .026])
    return np.column_stack([p, normal, bed, np.clip(curvature * .42, -1, 1)]), faces


def shingle(seed):
    """A patch of independent, partly buried flakes with gaps for the finer bed to show through."""
    rng = np.random.default_rng(seed)
    levels = [Bush(), Bush(), Bush()]
    rays, grids = nested(4, 2, 1)
    centres = []
    for _ in range(36):
        x, z = rng.uniform([-.30, -.19], [.30, .19])
        long = rng.uniform(.048, .18)
        if any(np.hypot(x - u, z - v) < .35 * (other + long) for u, v, other in centres):
            continue
        centres.append((x, z, long))
        extent = long * rng.uniform([1., .17, .44], [1., .62, .94])
        p = cut(rng, rays, extent)
        angle = rng.uniform(0, 2 * np.pi)
        c, s = np.cos(angle), np.sin(angle)
        rotation = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
        p = p @ rotation + [x, -.28 * extent[1], z]
        for level, (subset, faces) in zip(levels, grids):
            level.mesh(*finish(p[subset], faces))
    return [level.done() for level in levels]


def material():
    """CC0 mineral grain. Desaturate the orange rock to match the limestone of the bank."""
    stock.TAKEN.mkdir(exist_ok=True, parents=True)

    def scan(channel):
        name = f"rock_boulder_cracked_{channel}_4k.jpg"
        path = stock.TAKEN / name
        if not path.exists():
            url = f"https://dl.polyhaven.org/file/ph-assets/Textures/jpg/4k/rock_boulder_cracked/{name}"
            subprocess.run(["curl", "-fsSL", "--retry", "2", "-A", "asset-fetch", "-o", str(path), url], check=True)
        return np.asarray(Image.open(path).convert("RGB"), np.float32) / 255

    raw = scan("diff") ** 2.2
    grey = raw @ stock.LUMA.astype(np.float32)
    colour = (.07 * raw + .93 * grey[..., None]) * (.176 / grey.mean())
    del raw, grey
    arm = scan("arm")
    stock.write_skin("Limestone", colour, scan("nor_gl"), np.clip(arm[..., 1], .46, .95), arm[..., 0])


def main():
    material()
    rays, grids = nested(60, 12, 4)
    for i, extent in enumerate(BLOCKS):
        p = cut(np.random.default_rng(409 + i), rays, extent)
        levels = [finish(p[subset], faces) for subset, faces in grids]
        stock.write_model(f"Karst{i:02}", levels, "Limestone")
    for i in range(6):
        stock.write_model(f"Shingle{i}", shingle(196 + i), "Limestone")


if __name__ == "__main__":
    main()
