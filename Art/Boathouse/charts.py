"""Light charts in texels. A shelf owns full rectangles, including the filter gutters."""

import bpy
import numpy as np

SIZE = 1664
GUTTER = 2


def unwrap():
    charts = []
    layers = {}
    for item in bpy.context.scene.objects:
        if not (item.get("timber") or item.name.startswith("print")) or item.name == "shingles":
            continue
        mesh = item.data
        # Cut after bevelling so an edge never interpolates across two unrelated charts.
        bpy.context.view_layer.objects.active = item
        for mod in list(item.modifiers):
            bpy.ops.object.modifier_apply(modifier=mod.name)
        layers[item] = np.zeros((len(mesh.loops), 2), "f4")
        for face in mesh.polygons:
            pts = np.array([mesh.vertices[i].co[:] for i in face.vertices])
            e = np.roll(pts, -1, axis=0) - pts
            u = e[np.argmax(np.linalg.norm(e, axis=1))]
            u = u / max(np.linalg.norm(u), 1e-8)
            v = np.cross(face.normal[:], u)
            xy = pts @ np.array([u, v]).T
            xy -= xy.min(axis=0)
            span = xy.max(axis=0)
            if span[0] < span[1]:
                xy = xy[:, ::-1]
                span = span[::-1]
            rate = {"floor": 1.65, "bench": 1.6, "walls": 1.15, "roof": 0.62, "beams": 0.72}.get(item.name, 1.25)
            if item.name.startswith("print"):
                rate = 2.5
            if pts[:, 2].min() < -5:
                rate = 0.23
            if span[1] < 0.014:
                rate = 0.12
            elif item.name == "floor" and face.normal.z < 0.5:
                rate = 0.55
            charts.append((item, face.loop_start, xy / np.maximum(span, 1.0e-9), span * rate))
    sizes = np.stack([c[3] for c in charts])
    for density in range(60, 9, -1):
        rects = np.maximum(1, np.ceil(sizes * density).astype(int))
        x = y = h = 0
        for index in np.argsort(-rects[:, 1], kind="stable"):
            item, start, uv, _ = charts[index]
            w, t = rects[index] + 2 * GUTTER + 1
            if x + w > SIZE:
                x = 0
                y += h
                h = 0
            if y + t > SIZE or w > SIZE:
                break
            layers[item][start : start + len(uv)] = (uv * rects[index] + [x, y] + GUTTER + 0.5) / SIZE
            x += w
            h = max(h, t)
        else:
            print("LIGHT CHARTS", len(charts), density, "texels/m", y + h, "rows", flush=True)
            for item, coords in layers.items():
                layer = item.data.uv_layers.new(name="Light", do_init=False)
                layer.data.foreach_set("uv", coords.ravel())
            return list(layers)
    raise ValueError("The light atlas is full")
