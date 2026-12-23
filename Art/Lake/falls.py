"""Bake the Giessbach: its ravine at half a metre, the trees beside it, and the courses of the streams that reach the lake.

Run fetch.py first. Writes Falls.height, Falls.trees, FallsCover.png and
Streams.json to Assets/Lake, and adds the wet ground beside streams to Cover.png.
"""

import heapq
import json

import numpy as np
from PIL import Image
from scipy import ndimage

import bake
import survey

CENTRE = (3650.0, -2050.0)
SIZE, SPACING = 2048, 0.5
# Where each stream is first seen, in metres of the game's frame, with its width and how much water it carries.
SPRINGS = {
    # The survey shows bridges as solid ground, so the lower course is given point by point.
    "Giessbach": dict(points=[(3773.0, -1553.0), (3773.0, -1671.0), (3727.0, -1763.0),
                              (3730.0, -1896.0), (3711.0, -1968.0), (3692.0, -2003.0), (3610.0, -2012.0),
                              (3566.0, -2008.0), (3522.0, -2022.0), (3496.0, -2046.0)], width=6.5, flow=1.0),
}
SHORE_SPRINGS = {
    "Ravine": dict(points=[(300.0, 150.0)], width=1.8, flow=0.35),
    "Culvert": dict(points=[(90.0, 335.0)], width=1.1, flow=0.2),
    "Cliff": dict(points=[(455.0, 60.0)], width=1.5, flow=0.3),
}


def descend(ground, level, cell, goal):
    """Cells water crosses from one place to a goal, or to the lake. Going up costs far more than going round."""
    queue, came, best = [(0.0, cell)], {cell: None}, {cell: 0.0}
    while queue:
        cost, at = heapq.heappop(queue)
        if at == goal or (goal is None and ground[at] < -0.4):
            break
        if cost > best[at]:
            continue
        for step in [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)]:
            to = (at[0] + step[0], at[1] + step[1])
            if not (0 <= to[0] < len(ground) and 0 <= to[1] < len(ground)):
                continue
            rise = float(level[to] - level[at])
            sum_ = cost + np.hypot(*step) * SPACING * 0.3 + max(0.0, rise) * 60 + 0.05 * float(max(-1, level[to]) + 1)
            if sum_ < best.get(to, np.inf):
                best[to], came[to] = sum_, at
                heapq.heappush(queue, (sum_, to))
    cells = []
    while at is not None:
        cells.append(at)
        at = came[at]
    return cells[::-1]


def course(ground, points, centre):
    """The line of a stream from its spring to the lake, a point each metre."""
    half = SPACING * len(ground) / 2
    level = ndimage.gaussian_filter(ground, 0.7)
    stops = [tuple(int((p[k] - centre[k] + half) / SPACING) for k in (1, 0)) for p in points] + [None]
    cells = np.array([c for a, b in zip(stops, stops[1:]) for c in descend(ground, level, a, b)], float)
    # Even steps along a smoothed line.
    cells = ndimage.gaussian_filter1d(cells, 3.0, axis=0, mode="nearest")
    run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(cells, axis=0), axis=1))]) * SPACING
    even = np.arange(0, run[-1], 1.0)
    line = np.stack([np.interp(even, run, cells[:, k]) for k in (1, 0)], 1)
    # Water lies on the highest thing it has yet to pass, and never climbs.
    height = ndimage.map_coordinates(ground, [line[:, 1], line[:, 0]], order=1)
    height = np.minimum.accumulate(ndimage.minimum_filter1d(height, 3))
    # The last step is into the lake.
    ahead = line[-1] - line[-4]
    line = np.vstack([line, line[-1] + ahead / 3 * np.arange(1, 5)[:, None]])
    height = np.concatenate([height[:-3], np.linspace(height[-4], 0, 4)[1:], np.zeros(4)])
    x = centre[0] - half + (line[:, 0] + 0.5) * SPACING
    z = centre[1] - half + (line[:, 1] + 0.5) * SPACING
    return np.stack([x, height, z], 1)


def carve(ground, line, width):
    """Sink a bed for the water, so that the bank never pokes through it."""
    size = len(ground)
    x, z = bake.axes(size, SPACING)
    wet = np.ones_like(ground, bool)
    cells = np.round(np.stack([line[:, 2] - CENTRE[1], line[:, 0] - CENTRE[0]], 1) / SPACING + size / 2 - 0.5).astype(int)
    inside = ((cells >= 0) & (cells < size)).all(1)
    level = np.zeros_like(ground)
    wet[tuple(cells[inside].T)], level[tuple(cells[inside].T)] = False, line[inside, 1]
    away, near = ndimage.distance_transform_edt(wet, sampling=SPACING, return_indices=True)
    level = ndimage.gaussian_filter(level[tuple(near)], 1.0)
    bank = level - 0.45 + np.maximum(0, away - width * 0.5) * 1.3
    return np.where(away < width * 1.5, np.minimum(ground, bank), ground)


def damp(streams, size, spacing, centre):
    """How wet each square is, from the spray and splash of the streams."""
    wet = np.zeros((size, size), np.float32)
    for stream in streams:
        line = np.array(stream["line"])
        cells = np.stack([line[:, 2] - centre[1], line[:, 0] - centre[0]], 1) / spacing + size / 2 - 0.5
        inside = ((cells >= 0) & (cells < size - 1)).all(1)
        dry = np.ones((size, size), bool)
        dry[tuple(np.round(cells[inside]).astype(int).T)] = False
        if inside.any():
            away = ndimage.distance_transform_edt(dry, sampling=spacing)
            half = stream["width"] / 2
            wet = np.maximum(wet, np.clip(1 - (away - half) / (half + 1.5), 0, 1))
            # Spray drifts further, and moss grows as far as it reaches.
            wet = np.maximum(wet, 0.38 * np.exp(-np.maximum(0, away - half) / (2.5 * half)))
    return wet


def write_cover(name, shade, wet):
    """Red: how thickly trees stand. Green: how wet the ground is."""
    packed = np.round(np.dstack([shade, wet, np.zeros_like(wet)]) * 255).astype(np.uint8)
    Image.fromarray(packed).save(bake.OUT / name)


def main():
    ground = bake.holes(survey.tiles("falls-ground", SIZE, SPACING, centre=CENTRE)[0] - survey.LEVEL)
    bed = survey.bed(SIZE, SPACING, CENTRE)
    smooth = ndimage.gaussian_filter(bake.holes(bed.copy()), 1.0)
    smooth[np.isnan(bed)] = np.nan
    land = bake.shoreline(ground, smooth).astype(np.float32)
    trees = bake.crowns(SIZE, SPACING, ("falls-ground", "falls-surface"), CENTRE, 505.0)
    streams = []
    raw = (bake.OUT / "Shore.height").read_bytes()
    low, span = np.frombuffer(raw[12:20], "<f4")
    shore = np.frombuffer(raw[20:], "<u2").reshape(4096, 4096) / 65535 * span + low
    for springs, height, centre in [(SPRINGS, land, CENTRE), (SHORE_SPRINGS, shore, (0.0, 0.0))]:
        for name, spring in springs.items():
            line = course(height, spring["points"], centre)
            streams.append(dict(name=name, width=spring["width"], flow=spring["flow"],
                                line=[[round(float(v), 2) for v in p] for p in line]))
            print(name, len(line), "m from", line[0].round(1), "to", line[-1].round(1))
    (bake.OUT / "Streams.json").write_text(json.dumps(streams))

    spring = SPRINGS["Giessbach"]
    land = carve(land, np.array(streams[0]["line"]), spring["width"]).astype(np.float32)
    bake.write_height("Falls.height", land, SPACING)

    # Nothing grows in the bed of the stream.
    bedline = np.array(streams[0]["line"])
    away = np.min(np.hypot(trees[:, 0, None] - bedline[None, :, 0], trees[:, 2, None] - bedline[None, :, 2]), 1)
    trees = trees[away > 5.5]
    trees.tofile(bake.OUT / "Falls.trees")
    print("Falls.trees", len(trees))
    span = 1024
    cells = np.clip((trees[:, [2, 0]] - np.array(CENTRE)[::-1] + span / 2).astype(int), 0, span - 1)
    cover = np.zeros((span, span), np.float32)
    np.maximum.at(cover, (cells[:, 0], cells[:, 1]), trees[:, 3])
    shade = np.clip(ndimage.gaussian_filter(ndimage.maximum_filter(cover, 9), 2.5) / 12, 0, 1)
    write_cover("FallsCover.png", shade, damp(streams, span, 1.0, CENTRE))
    shore_cover = np.asarray(Image.open(bake.OUT / "Cover.png").convert("RGB"), np.float32)[..., 0] / 255
    write_cover("Cover.png", shore_cover, damp(streams, len(shore_cover), 2.0, (0.0, 0.0)))


if __name__ == "__main__":
    main()
