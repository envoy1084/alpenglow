"""Paint one spray in linear colour and pad the cutout before mip filtering."""

import numpy as np
from PIL import Image
from scipy import ndimage

from bark import SIZE

DRAW = 2048


class Sheet:
    def __init__(self):
        self.color = np.zeros((DRAW, DRAW, 3), np.float32)
        self.alpha = np.zeros((DRAW, DRAW), np.float32)
        self.normal = np.zeros((DRAW, DRAW, 2), np.float32)
        self.glow = np.zeros((DRAW, DRAW), np.float32)

    def stamp(self, x0, y0, cover, color, normal, glow):
        h, w = cover.shape
        ax, ay = max(0, x0), max(0, y0)
        bx, by = min(DRAW, x0 + w), min(DRAW, y0 + h)
        if ax >= bx or ay >= by:
            return
        cut = np.s_[ay - y0 : by - y0, ax - x0 : bx - x0]
        here = np.s_[ay:by, ax:bx]
        c = cover[cut]
        # What lies under a leaf is in its shade.
        shade = 1 - 0.45 * ndimage.uniform_filter(c, 13)
        self.color[here] *= shade[..., None]
        self.color[here] += (color[cut] - self.color[here]) * c[..., None]
        self.normal[here] += (normal[cut] - self.normal[here]) * c[..., None]
        transmission = glow[cut] if isinstance(glow, np.ndarray) else glow
        self.glow[here] += (transmission - self.glow[here]) * c
        self.alpha[here] = np.maximum(self.alpha[here], c)

    def stick(self, a, b, wa, wb, color):
        a, b = np.array(a, float), np.array(b, float)
        pad = int(max(wa, wb)) + 3
        x0, y0 = (np.minimum(a, b) - pad).astype(int)
        x1, y1 = (np.maximum(a, b) + pad).astype(int)
        gx, gy = np.meshgrid(np.arange(x0, x1), np.arange(y0, y1))
        d = b - a
        t = np.clip(((gx - a[0]) * d[0] + (gy - a[1]) * d[1]) / max(1e-6, d @ d), 0, 1)
        ex, ey = gx - (a[0] + d[0] * t), gy - (a[1] + d[1] * t)
        width = wa + (wb - wa) * t
        r = np.hypot(ex, ey) / width
        cover = np.clip((1 - r) * width + 0.5, 0, 1).astype(np.float32)
        side = np.clip(r, 0, 1)[..., None] * np.dstack([ex, -ey]) / np.maximum(np.hypot(ex, ey), 1e-3)[..., None]
        tone = np.broadcast_to(np.array(color, np.float32) * (0.7 + 0.5 * (1 - r[..., None]).clip(0, 1)), (*r.shape, 3))
        self.stamp(x0, y0, cover, tone.astype(np.float32), side.astype(np.float32) * 0.8, 0)

    def finish(self):
        # Carry colour past the edges so that small mip levels do not turn dark.
        solid = self.alpha > 0.5
        near = ndimage.distance_transform_edt(~solid, return_distances=False, return_indices=True)
        fill = ~solid
        for grid in (self.color, self.normal, self.glow):
            grid[fill] = grid[tuple(near)][fill]
        encode = lambda v: np.round(np.clip(v, 0, 1) * 255).astype(np.uint8)
        color = np.dstack([np.clip(self.color, 0, 1) ** (1 / 2.2), self.alpha])
        relief = np.dstack([self.normal * 0.5 + 0.5, self.glow, 0.66 - self.glow * 0.27 + self.normal[..., 0] * 0.08])
        fit = lambda v: Image.fromarray(encode(v), "RGBA").resize((SIZE, SIZE), Image.BOX)
        return fit(color), fit(relief)
