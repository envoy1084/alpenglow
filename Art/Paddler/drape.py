"""Hang the paddling shirt on the moving body with a cloth simulation, and keep it once per key pose.

blender -b --python Art/Paddler/drape.py -- FOLDER    reads shirt.npz, writes draped.npz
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


def cloth(shirt, held):
    group = shirt.vertex_groups.new(name="held")
    for i in np.nonzero(held)[0]:
        group.add([int(i)], float(held[i]), "REPLACE")
    modifier = shirt.modifiers.new("cloth", "CLOTH")
    s = modifier.settings
    s.quality = 12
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
    c = modifier.collision_settings
    c.collision_quality = 6
    c.distance_min = 0.022
    c.use_self_collision = True
    c.self_distance_min = 0.018
    c.self_friction = 3
    return modifier


def main(folder):
    data = np.load(folder / "shirt.npz")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    frames = len(data["body"])
    scene.frame_start, scene.frame_end = 1, frames

    body = add("body", data["body"][0], data["body_quads"])
    write_cache(folder / "body.pc2", data["body"])
    follow(body, folder / "body.pc2")
    collision = body.modifiers.new("collision", "COLLISION")
    body.collision.thickness_outer = 0.02
    body.collision.thickness_inner = 0.2
    body.collision.cloth_friction = 12
    body.collision.damping = 0.4
    assert collision

    shirt = add("shirt", data["place"], data["quads"])
    write_cache(folder / "guide.pc2", data["guide"])
    follow(shirt, folder / "guide.pc2")
    cloth(shirt, data["held"]).point_cache.frame_end = frames

    kept, marks = [], {int(m) for m in data["marks"]}
    for frame in range(1, frames + 1):
        scene.frame_set(frame)
        if frame in marks or (len(sys.argv) > sys.argv.index("--") + 2 and frame % 6 == 0):
            shown = shirt.evaluated_get(bpy.context.evaluated_depsgraph_get()).data
            place = np.empty(len(shown.vertices) * 3, np.float32)
            shown.vertices.foreach_get("co", place)
            place = place.reshape(-1, 3) / SCALE
            kept.append(np.stack([place[:, 0], place[:, 2], -place[:, 1]], 1))
    np.savez(folder / "draped.npz", place=np.array(kept), quads=data["quads"])
    print("Draped", len(kept), "poses")


if __name__ == "__main__":
    main(Path(sys.argv[sys.argv.index("--") + 1]))
