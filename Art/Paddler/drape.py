"""Hang one of the `tops` on the moving body with a cloth simulation, and keep it in every frame.

blender -b --python Art/Paddler/drape.py -- FOLDER TOP RUN    reads TOP.npz and TOP_runRUN.npz, writes TOP_drapedRUN.npz
"""

import sys
from pathlib import Path

import bpy
import numpy as np

# Blender simulates fine folds better at ten times life size.
SCALE = 10.0


def turned(p):
    return np.stack([p[..., 0], -p[..., 2], p[..., 1]], -1).astype(np.float32)


def add(name, place, quads):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata((turned(place) * SCALE).tolist(), [], quads.tolist())
    mesh.shade_smooth()
    thing = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(thing)
    return thing


def write_cache(path, frames):
    """A PC2 point cache."""
    count, points = frames.shape[:2]
    with open(path, "wb") as f:
        f.write(b"POINTCACHE2\0")
        f.write(np.array([1, points], "<i4").tobytes())
        f.write(np.array([0, 1], "<f4").tobytes())
        f.write(np.array([count], "<i4").tobytes())
        f.write((turned(frames) * SCALE).astype("<f4").tobytes())


def follow(thing, path):
    cache = thing.modifiers.new("follow", "MESH_CACHE")
    cache.cache_format = "PC2"
    cache.filepath = str(path)
    cache.frame_start = 1


def cloth(worn, held, changes):
    group = worn.vertex_groups.new(name="held")
    for i in np.nonzero(held)[0]:
        group.add([int(i)], float(held[i]), "REPLACE")
    modifier = worn.modifiers.new("cloth", "CLOTH")
    s = modifier.settings
    s.quality = 9
    s.time_scale = 1.0
    s.mass = 0.18
    s.air_damping = 2.0
    s.bending_model = "ANGULAR"
    s.tension_stiffness = s.compression_stiffness = 22
    s.shear_stiffness = 9
    s.bending_stiffness = 0.35
    s.tension_damping = s.compression_damping = 8
    s.shear_damping = 5
    s.bending_damping = 0.6
    s.vertex_group_mass = "held"
    s.pin_stiffness = 1.0
    s.shrink_min = -0.035
    s.shrink_max = -0.035
    for name, value in changes:
        setattr(s, name, value)
    c = modifier.collision_settings
    c.collision_quality = 4
    c.distance_min = 0.022
    c.use_self_collision = True
    c.self_distance_min = 0.018
    c.self_friction = 3
    return modifier


def main(folder, top, run):
    cut, data = np.load(folder / f"{top}.npz"), np.load(folder / f"{top}_run{run}.npz")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    frames = len(data["body"])
    scene.frame_start, scene.frame_end = 1, frames

    body = add("body", data["body"][0], data["body_quads"])
    write_cache(folder / f"{top}_body{run}.pc2", data["body"])
    follow(body, folder / f"{top}_body{run}.pc2")
    body.modifiers.new("collision", "COLLISION")
    body.collision.thickness_outer = 0.02
    body.collision.thickness_inner = 0.2
    body.collision.cloth_friction = 12
    body.collision.damping = 0.4

    worn = add("worn", cut["place"], cut["quads"])
    write_cache(folder / f"{top}_guide{run}.pc2", data["guide"])
    follow(worn, folder / f"{top}_guide{run}.pc2")
    cloth(worn, cut["held"], zip(cut["cloth"].tolist(), cut["values"].tolist())).point_cache.frame_end = frames

    kept = np.empty((frames, len(cut["place"]), 3), np.float32)
    for frame in range(frames):
        scene.frame_set(frame + 1)
        shown = worn.evaluated_get(bpy.context.evaluated_depsgraph_get()).data
        place = np.empty(kept[frame].size, np.float32)
        shown.vertices.foreach_get("co", place)
        place = place.reshape(-1, 3) / SCALE
        kept[frame] = np.stack([place[:, 0], place[:, 2], -place[:, 1]], 1)
        if frame % 50 == 0:
            print("Frame", frame, "of", frames, flush=True)
    np.savez(folder / f"{top}_draped{run}.npz", place=kept)


if __name__ == "__main__":
    main(Path(sys.argv[-3]), sys.argv[-2], sys.argv[-1])
