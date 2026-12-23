"""Let water run down the courses of the streams and note how it moves: Streams.water in Assets/Shore.

Run Art/Lake/falls.py first. A parcel of water follows the bed, speeds up where it is steep, leaves the rock where the bed
drops away faster than it can fall, and turns white where it lands. Each stop on its way becomes one row of the mesh.
"""

import json
from pathlib import Path

import numpy as np
from scipy import ndimage

LAKE, OUT = Path("Assets/Lake"), Path("Assets/Shore")
GRAVITY = 9.81
STEP = 0.35  # metres between rows, along the water
ACROSS = 13  # points in a row
ROW = np.dtype([("place", "<f4", 3), ("speed", "<f4"), ("way", "<f4", 3), ("width", "<f4"), ("time", "<f4"),
                ("white", "<f4"), ("fall", "<f4"), ("run", "<f4"), ("lift", "<f4", ACROSS), ("spare", "<f4", 3)])
SPLASH = np.dtype([("place", "<f4", 3), ("width", "<f4"), ("way", "<f4", 3), ("power", "<f4")])


def heights(name, centre):
    raw = (LAKE / name).read_bytes()
    size = int(np.frombuffer(raw[4:8], "<u4")[0])
    spacing, low, span = np.frombuffer(raw[8:20], "<f4")
    grid = np.frombuffer(raw[20:], "<u2").reshape(size, size) / 65535 * span + low

    def at(x, z):
        return ndimage.map_coordinates(
            grid, [(z - centre[1]) / spacing + size / 2 - 0.5, (x - centre[0]) / spacing + size / 2 - 0.5], order=1)
    return at


def pour(stream, ground):
    line = np.array(stream["line"])
    # Stop where it is just inside the lake.
    line = line[:np.argmax(line[:, 1] < 0.03) + 2]
    run = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(line[:, [0, 2]], axis=0).T))])
    level = np.minimum.accumulate(ndimage.gaussian_filter1d(line[:, 1], 0.6))
    way = ndimage.gaussian_filter1d(np.gradient(line[:, [0, 2]], axis=0), 2.0, axis=0)
    way /= np.linalg.norm(way, axis=1, keepdims=True)

    def bed(s):
        return float(np.interp(s, run, level))
    s, y, along, down, time, white, dropped = 0.0, level[0], 1.5, 0.0, 0.0, 0.2, 0.0
    rough = 0.075 / (0.35 + stream["flow"])  # share of its energy the water loses to the bed on each metre
    rows, splashes = [], []
    while s < run[-1] - 0.05:
        speed = max(0.6, np.hypot(along, down))
        dt = STEP / speed
        nearer = s + along * dt
        fly = y - down * dt - 0.5 * GRAVITY * dt * dt
        air = fly > bed(nearer) + 0.03
        if air:
            down += GRAVITY * dt
            dropped += y - fly
            white = min(1.0, white + dt * 1.6)
            s, y = nearer, fly
        else:
            if dropped > 1.2:
                x, z = np.interp(s, run, line[:, 0]), np.interp(s, run, line[:, 2])
                w = [np.interp(s, run, way[:, k]) for k in (0, 1)]
                splashes.append(((x, bed(s), z), stream["width"], (w[0], 0, w[1]), dropped * stream["flow"]))
                along, down, white = min(along * 0.6 + down * 0.1, 3.0), 0.0, 1.0
                speed = max(0.8, along)
            slope = max(0.0, (bed(s) - bed(s + 0.5)) / 0.5)
            lean = np.hypot(1, slope)
            to = s + STEP / lean
            fallen = max(0.0, y - bed(to))
            # Slow water keeps moving because more of it is behind.
            speed = np.sqrt(max(0.7, speed**2 * np.exp(-2 * rough * STEP * 3) + 2 * GRAVITY * fallen))
            along, down = speed / lean, speed * slope / lean
            dt, s, y, dropped = STEP / speed, to, bed(to), 0.0
            churn = np.clip(slope * 1.1 + (speed - 2.5) * 0.12, 0, 1)
            white += (churn - white) * (0.35 if churn > white else 0.05)
        time += dt
        x, z = np.interp(s, run, line[:, 0]), np.interp(s, run, line[:, 2])
        w = np.array([np.interp(s, run, way[:, k]) for k in (0, 1)])
        w /= np.linalg.norm(w)
        total = np.hypot(along, down)
        wide = stream["width"] * (1.25 if air else 1.0 + 0.3 * white)
        side = (np.arange(ACROSS) / (ACROSS - 1) - 0.5) * wide
        land = ground(x - w[1] * side, z + w[0] * side)
        lift = np.zeros(ACROSS) if air else np.clip(land + 0.07 - y, 0, 1.5)
        rows.append(((x, y, z), total, (w[0] * along / total, -down / total, w[1] * along / total), wide, time, white,
                     min(1.0, dropped / 1.5) if air else 0.0, s, lift, 0))
    rows = np.array(rows, ROW)
    for name in ("width", "white", "fall", "speed"):
        rows[name] = ndimage.gaussian_filter1d(rows[name], 1.5)
    rows["way"] = ndimage.gaussian_filter1d(rows["way"], 2.0, axis=0)
    rows["way"] /= np.linalg.norm(rows["way"], axis=1, keepdims=True)
    rows["lift"] = ndimage.gaussian_filter(rows["lift"], (1.2, 0.6))
    # The last splash is where the stream meets the lake.
    end = rows[-1]
    splashes.append((end["place"], stream["width"], end["way"] * [1, 0, 1], 0.6 * (rows["place"][-30, 1] - end["place"][1]) * stream["flow"]))
    return rows, np.array(splashes, SPLASH)


def main():
    falls, shore = heights("Falls.height", (3650.0, -2050.0)), heights("Shore.height", (0.0, 0.0))
    parts = []
    for stream in json.loads((LAKE / "Streams.json").read_text()):
        rows, splashes = pour(stream, falls if stream["name"] == "Giessbach" else shore)
        parts.append((rows, splashes))
        print(stream["name"], len(rows), "rows,", round(float(rows["time"][-1])), "s to the lake, fastest",
              rows["speed"].max().round(1), "m/s, falls of", splashes["power"].round(1).tolist())
    with open(OUT / "Streams.water", "wb") as file:
        file.write(b"AWTR" + np.uint32([len(parts)]).tobytes())
        file.write(np.uint32([[len(r), len(s)] for r, s in parts]).tobytes())
        for rows, _ in parts:
            file.write(rows.tobytes())
        for _, splashes in parts:
            file.write(splashes.tobytes())


if __name__ == "__main__":
    main()
