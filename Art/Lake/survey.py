"""Read swisstopo tiles as arrays in the game's frame.

World frame: metres, X east, Y up, Z south. Rows run north to south, so row index grows with Z.
"""

import concurrent.futures
import glob
import io
import zipfile
from pathlib import Path

import numpy as np
import rasterio
from rasterio.enums import Resampling
from rasterio.merge import merge

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "research/scratchpad/geodata"
EAST, NORTH = 2641000.0, 1174100.0
# Mean summer level of the lake above sea in LN02.
LEVEL = 563.75


def square(size, spacing, centre=(0.0, 0.0)):
    """West, south, east and north of a square around a place in the game's frame (X, Z)."""
    half, east, north = size * spacing / 2, EAST + centre[0], NORTH - centre[1]
    return (east - half, north - half, east + half, north + half)


def tiles(name, size, spacing, resampling=Resampling.bilinear, centre=(0.0, 0.0)):
    """Mosaic one tile set. Cells without a tile are NaN."""
    bounds = square(size, spacing, centre)
    files = []
    for file in sorted(glob.glob(str(CACHE / name / "*.tif"))):
        east, north = (1000 * int(v) for v in Path(file).stem.split("_")[2].split("-"))
        if east < bounds[2] and east + 1000 > bounds[0] and north < bounds[3] and north + 1000 > bounds[1]:
            files.append(file)
    data, _ = merge(files, bounds=bounds, res=spacing, nodata=-9999, dtype="float32", resampling=resampling)
    data = data[:, :size, :size]
    data[data == -9999] = np.nan
    return data


def bed(size, spacing, centre=(0.0, 0.0)):
    """Lake bed in metres above the lake surface. NaN on land."""
    folder = CACHE / "bed-grid"
    if not folder.exists():
        folder.mkdir()
        archive = next((CACHE / "bed").glob("*.zip"))
        with zipfile.ZipFile(archive) as pack:
            for name in pack.namelist():
                text = pack.read(name)
                lines = text.split(b"\n", 6)
                head = {k.lower(): float(v) for k, v in (l.split() for l in lines[:6])}
                grid = np.fromstring(lines[6], dtype=np.float32, sep=" ").reshape(int(head[b"nrows"]), -1)
                grid[grid == head[b"nodata_value"]] = np.nan
                corner = [head.get(k, head.get(k.replace(b"corner", b"center"))) for k in (b"xllcorner", b"yllcorner")]
                np.savez(folder / (Path(name).stem + ".npz"), grid=grid, corner=corner, cell=head[b"cellsize"])
    west, south, east, north = square(size, spacing, centre)
    out = np.full((size, size), np.nan, np.float32)
    x = west + (np.arange(size) + 0.5) * spacing
    y = north - (np.arange(size) + 0.5) * spacing
    for file in sorted(folder.glob("*.npz")):
        data = np.load(file)
        grid, corner, cell = data["grid"], data["corner"], float(data["cell"])
        rows, columns = grid.shape
        i = np.floor((x - corner[0]) / cell).astype(int)
        j = rows - 1 - np.floor((y - corner[1]) / cell).astype(int)
        across, down = (i >= 0) & (i < columns), (j >= 0) & (j < rows)
        if across.any() and down.any():
            patch = grid[np.ix_(j[down], i[across])]
            block = out[np.ix_(down, across)]
            out[np.ix_(down, across)] = np.where(np.isnan(patch), block, patch)
    return out - LEVEL


def coarse_surface():
    """Cache every lidar surface tile of the basin at 4 m, read from the remote overviews."""
    import fetch

    folder = CACHE / "surface-4m"
    folder.mkdir(exist_ok=True)
    newest = {}
    for item in fetch.items("ch.swisstopo.swisssurface3d-raster", fetch.BASIN):
        name = item["id"].split("_")[-1]
        url = next(a["href"] for k, a in item["assets"].items() if k.endswith(".tif"))
        if name not in newest or url > newest[name]:
            newest[name] = url

    def read(entry):
        name, url = entry
        target = folder / f"surface_0_{name}_4.tif"
        if target.exists():
            return
        with rasterio.open(url) as source:
            data = source.read(1, out_shape=(250, 250), resampling=Resampling.average)
            transform = source.transform * source.transform.scale(source.width / 250, source.height / 250)
            profile = dict(driver="GTiff", width=250, height=250, count=1, dtype="float32", crs=source.crs)
        with rasterio.open(target, "w", transform=transform, nodata=-9999, compress="deflate", **profile) as sink:
            sink.write(data, 1)

    with concurrent.futures.ThreadPoolExecutor(12) as pool:
        list(pool.map(read, newest.items()))
    print("surface-4m", len(newest), "tiles", flush=True)


if __name__ == "__main__":
    coarse_surface()
