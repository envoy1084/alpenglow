"""How much of the sky each vertex sees, traced through a coarse solid of the building."""

import numpy as np

CELL = 0.22
STEPS = np.array([0.5, 0.85, 1.3, 1.9, 2.7, 3.8, 5.2, 7.0])


def directions(count):
    """Even spread over the sphere."""
    k = np.arange(count) + 0.5
    up = 1 - 2 * k / count
    turn = np.pi * (1 + 5**0.5) * k
    ring = np.sqrt(1 - up * up)
    return np.stack([np.cos(turn) * ring, up, np.sin(turn) * ring], 1)


def solid(meshes, low, shape):
    """Fill the cells that surfaces pass through by scattering points over every triangle."""
    grid = np.zeros(shape, bool)
    rng = np.random.default_rng(5)
    for points, faces in meshes:
        a, b, c = (points[faces[:, i]].astype(np.float64) for i in range(3))
        area = np.linalg.norm(np.cross(b - a, c - a), axis=1) / 2
        need = np.ceil(area / CELL**2 * 4).astype(int) + 1
        which = np.repeat(np.arange(len(faces)), need)
        s, t = rng.random((2, len(which)))
        flip = s + t > 1
        s, t = np.where(flip, 1 - s, s), np.where(flip, 1 - t, t)
        p = a[which] + s[:, None] * (b - a)[which] + t[:, None] * (c - a)[which]
        i = ((p - low) / CELL).astype(int)
        grid[i[:, 0], i[:, 1], i[:, 2]] = True
    return grid


def bake(meshes, points, normals, ground):
    everything = np.concatenate([p for p, _ in meshes])
    low = everything.min(0) - 2 * CELL
    shape = tuple(((everything.max(0) - low) / CELL + 4).astype(int))
    grid = solid(meshes, low, shape)
    ways = directions(40)
    seen = np.zeros(len(points), np.float32)
    weight = np.zeros(len(points), np.float32)
    start = points + normals * CELL * 0.9
    for way in ways:
        facing = normals @ way
        live = np.flatnonzero(facing > 0.05)
        if not len(live):
            continue
        clear = np.ones(len(live), np.float32)
        for step in STEPS:
            p = start[live] + way * step
            i = ((p - low) / CELL).astype(int)
            inside = np.all((i >= 0) & (i < shape), axis=1)
            hit = np.zeros(len(live), bool)
            hit[inside] = grid[i[inside, 0], i[inside, 1], i[inside, 2]]
            hit |= (step < 1) & (p[:, 1] < ground)
            clear[hit] = np.minimum(clear[hit], 0.0 if step < 4 else 0.35)
        seen[live] += clear * facing[live]
        weight[live] += facing[live]
    return np.clip(seen / np.maximum(weight, 1e-6), 0.04, 1)


class Faces:
    """Spots inside the large triangles, whose corners alone would spread a contact shadow over a whole wall."""

    LARGE = 0.8
    SPOTS = np.array([[1, 1, 1], [4, 1, 1], [1, 4, 1], [1, 1, 4], [3, 3, 1], [3, 1, 3], [1, 3, 3]], np.float32)

    def __init__(self, points, normals, faces):
        base = np.cumsum([0] + [len(p) for p in points[:-1]])
        block = np.repeat(np.arange(len(points)), [len(p) for p in points])
        points, normals = np.concatenate(points), np.concatenate(normals)
        faces = np.concatenate([f + b for f, b in zip(faces, base)])
        a, b, c = (points[faces[:, k]].astype(np.float64) for k in range(3))
        self.area = np.linalg.norm(np.cross(b - a, c - a), axis=1) / 2
        longest = np.max([np.linalg.norm(e, axis=1) for e in (b - a, c - b, a - c)], axis=0)
        self.large = np.flatnonzero(longest > self.LARGE)
        self.faces, spots = faces, self.SPOTS / self.SPOTS.sum(1, keepdims=True)
        self.points = np.einsum("sk,tkx->tsx", spots, points[faces[self.large]]).reshape(-1, 3).astype(np.float32)
        self.normals = np.einsum("sk,tkx->tsx", spots, normals[faces[self.large]]).reshape(-1, 3).astype(np.float32)
        # Corners of one flat face share their light, also where triangles do not share vertices.
        key = np.column_stack([block, np.round(points / 0.002), np.round(normals * 50)]).astype(np.int64)
        self.corner = np.unique(key, axis=0, return_inverse=True)[1].ravel()

    def lift(self, seen, spots):
        """Moves the corners of large triangles to the mean light on the faces around them."""
        count = self.corner.max() + 1
        whole, light, large = np.zeros((3, count))
        inside = spots.reshape(-1, len(self.SPOTS)).mean(1)
        for k in range(3):
            np.add.at(whole, self.corner[self.faces[:, k]], self.area)
            at = self.corner[self.faces[self.large, k]]
            np.add.at(large, at, self.area[self.large])
            np.add.at(light, at, self.area[self.large] * inside)
        share = (0.9 * large / np.maximum(whole, 1e-12))[self.corner]
        seen += share * ((light / np.maximum(large, 1e-12))[self.corner] - seen)


def joinery(meshes, points, normals, ground):
    """Resolve centimetre-scale contact shadows inside reveals and below eaves."""
    from embreex.mesh_construction import TriangleMesh
    from embreex.rtcore_scene import EmbreeScene

    scene = EmbreeScene()
    TriangleMesh(scene, np.concatenate([p[f] for p, f in meshes]))
    start = points + 0.0025 * normals
    seen = np.zeros(len(points), np.float32)
    weight = np.zeros_like(seen)
    # Rays share a direction, so a continuous board gives the same answer at a joint.
    for way in directions(56).astype(np.float32):
        facing = normals @ way
        live = np.flatnonzero(facing > 0.03)
        if not len(live):
            continue
        limit = np.full(len(live), 6, np.float32)
        hit = scene.run(start[live], np.broadcast_to(way, (len(live), 3)).copy(), limit, query="DISTANCE")
        if way[1] < 0:
            hit = np.minimum(hit, np.maximum(0.0, (ground - start[live, 1]) / way[1]))
        seen[live] += facing[live] * np.minimum(1, (hit / 6) ** 0.48)
        weight[live] += facing[live]
    return np.clip(seen / np.maximum(weight, 1e-6), 0.08, 1)
