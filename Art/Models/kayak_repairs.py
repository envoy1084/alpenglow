"""Repairs to the kayak's meshes on their way into the game. The source stays as it is.

Source axes: X bow, Y port, Z up, metres.
"""

import math

import bmesh
import numpy as np
from mathutils import Matrix, Vector

# The dish in the fore deck that the compass stands in. Its edge runs as steps through the squares of the mesh.
DISH = Vector((0.58, 0.0))
FLOOR, RIM = 0.045, 0.125


def smooth_dish(item):
    """Finer squares round the dish, no hard edges in it, and its steps worn round."""
    mesh = bmesh.new()
    mesh.from_mesh(item.data)

    def away(vertex):
        return (vertex.co.xy - DISH).length if vertex.co.z > 0.2 else math.inf
    ring = [e for e in mesh.edges if all(FLOOR < away(v) < RIM for v in e.verts)]
    bmesh.ops.subdivide_edges(mesh, edges=ring, cuts=1, use_grid_fill=True)
    near = {v: away(v) for v in mesh.verts if away(v) < RIM}
    for vertex in near:
        for edge in vertex.link_edges:
            edge.smooth = True
    for _ in range(24):
        level = {}
        for vertex, r in near.items():
            around = [e.other_vert(vertex).co.z for e in vertex.link_edges]
            share = 0.6 * np.clip((RIM - r) / 0.02, 0, 1)
            level[vertex] = vertex.co.z + share * (sum(around) / len(around) - vertex.co.z)
        for vertex, z in level.items():
            vertex.co.z = z
    mesh.to_mesh(item.data)
    mesh.free()


def turn_letters(item):
    """East and west stand upside down on the card. On a card that turns, the head of a letter points outwards."""
    mesh = bmesh.new()
    mesh.from_mesh(item.data)
    seen = set()
    for first in mesh.verts:
        if first in seen:
            continue
        island, rest = [first], [first]
        seen.add(first)
        while rest:
            for edge in rest.pop().link_edges:
                other = edge.verts[0] if edge.verts[0] not in seen else edge.verts[1]
                if other not in seen:
                    seen.add(other)
                    island.append(other)
                    rest.append(other)
        middle = sum((v.co for v in island), Vector()) / len(island)
        if 0.022 < abs(middle.y) < 0.030 and abs(middle.x) < 0.003 and max(v.co.x for v in island) > 0.003:
            turn = Matrix.Rotation(-math.copysign(math.pi / 2, middle.y), 3, "Z")
            bmesh.ops.rotate(mesh, cent=middle, matrix=turn, verts=island)
    mesh.to_mesh(item.data)
    mesh.free()


REPAIRS = {"SM_Kayak_Hull": smooth_dish, "SM_Kayak_CompassCard": turn_letters}
