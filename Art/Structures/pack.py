"""Pack streamed meshes after the village and waterfront bakes. Run with make pack-models."""

import json
import struct
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

from access import Water
from surveyed import Ground, ROOT

MODELS = ROOT / "Assets/Models"
VESSELS = {"RowLake", "RowClassic", "RowLakeCovered", "MotorBoat", "FishingBoat", "SailingDinghy",
           "BuoyYellow", "BuoyMooring", "Lotschberg", "LotschbergDetail"}


def house_positions():
    villages = json.loads((ROOT / "Assets/Structures/Villages.json").read_text())
    return {row["model"]: row["position"] for village in villages for row in village.get("members", [])
            if row["model"].startswith("House") and not row.get("farOnly")}


def reachable(panel, position, lake):
    """Conservative bound for the 11 m panel fade, including 1 m for waves and survey sampling."""
    low, high = np.array([panel["low"], panel["high"]]) + position
    centre = (low + high) * 0.5
    radius = np.linalg.norm((high - low)[[0, 2]]) * 0.5
    water = lake.distances(centre[None, [0, 2]], 0)[0]
    return np.hypot(max(0, water - radius), max(0, low[1] - 1.6)) < 12


def compress(body, head):
    """Store like bytes together. The deltas of a regular grid repeat, even across runs of triangles."""
    blocks = []
    offset = 0
    for rows, words in ((head["vertices"], 6), (head["indices"], 1), (head["vertices"] if head.get("dressed") else 0, 2)):
        if rows:
            table = np.frombuffer(body, "<u4", rows * words, offset).reshape(rows, words)
            delta = np.diff(table, axis=0, prepend=np.zeros((1, words), "<u4"))
            blocks.append(delta.view("u1").T.tobytes())
            offset += table.nbytes
    if offset != len(body):
        raise ValueError("Unexpected model length")
    return zlib.compress(b"".join(blocks), level=6, wbits=-15)


def pack(path, position=None, lake=None):
    with path.open("rb") as source:
        magic, size = struct.unpack("<4sI", source.read(8))
        if magic != b"AMDL":
            return
        head = json.loads(source.read(size))
        if head.get("deflated"):
            return
        # Leave the distant meshes and walkable decks readable by the forest and crowd bakes.
        if path.stem == "HotelTerrace" or not (head.get("dressed") or "Face" in path.stem or path.stem in VESSELS):
            return
        body = source.read()
    removed = []
    if position is not None and head.get("panels"):
        removed = [p for p in head["panels"] if not reachable(p, position, lake)]
        head["panels"] = [p for p in head["panels"] if p not in removed]
    head["deflated"] = True
    header = json.dumps(head, separators=(",", ":")).encode()
    header += b" " * (-(8 + len(header)) % 16)
    path.write_bytes(struct.pack("<4sI", magic, len(header)) + header + compress(body, head))
    for panel in removed:
        (MODELS / (panel["name"] + ".model")).unlink()


def main():
    lake = Water(Ground())
    for name, position in house_positions().items():
        pack(MODELS / f"{name}.model", position, lake)
    candidates = [p for p in MODELS.glob("*.model") if not p.stem.endswith("Far") and p.stat().st_size > 65536]
    with ThreadPoolExecutor(4) as pool:
        list(pool.map(pack, candidates))


if __name__ == "__main__":
    main()
