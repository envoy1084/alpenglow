"""Write the kayak's closed buoyancy hull: counts, points and triangles in game axes.

blender -b --disable-autoexec Kayak.blend --python Art/Models/export_proxy.py -- OUT.hull
"""

import sys

import bpy
import numpy as np

mesh = bpy.data.objects["SM_Kayak_PhysicsProxy"].data
mesh.calc_loop_triangles()
points = np.array([(-v.co.y, v.co.z, -v.co.x) for v in mesh.vertices], "<f4")
faces = np.array([t.vertices for t in mesh.loop_triangles], "<i4")
a, b, c = (points[faces[:, i]] for i in range(3))
volume = np.einsum("ij,ij->i", a, np.cross(b, c)).sum() / 6
if volume < 0:
    faces = faces[:, ::-1]
with open(sys.argv[-1], "wb") as sink:
    sink.write(np.array([len(points), len(faces)], "<u4").tobytes() + points.tobytes() + faces.astype("<i4").tobytes())
print("HULL", len(points), len(faces), "volume", round(abs(float(volume)), 4))
