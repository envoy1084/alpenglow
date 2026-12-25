"""What the paddler can wear on the trunk: how far each garment reaches, how loose it is, and how its cloth behaves."""

from dataclasses import dataclass, field

import numpy as np
from figure import STANDING
from hands import unit
from skeleton import UPPER_LENGTH, step

# The hem lies this high on the standing sculpt, under the spray deck.
HEM = 1.005


@dataclass(frozen=True)
class Top:
    name: str
    look: str
    # The sleeve ends this far down the arm.
    sleeve: float
    # Widths of the doubled cloth at the neck and at the end of the sleeve.
    collar: float
    cuff: float
    # Look of the cuff if it is made of something else.
    cuff_look: str | None = None
    # Rounds of smoothing that stretch the cut from hill to hill of the muscles.
    bridged: int = 0
    # How much deeper than simulated the folds start out. Between two poses each shows only in part.
    folds: float = 1.5
    # Settings of Blender's cloth that differ from cotton jersey.
    cloth: dict = field(default_factory=dict)

    def neck(self, p):
        """Metres from the edge of the collar down to each point `p` of the standing sculpt."""
        y, z = p[:, 1] - 1.4425, p[:, 2] + 0.010
        if self.name == "jacket":
            # It stands up round the neck, higher at the nape.
            near = np.hypot(p[:, 0], z) < 0.11
            return np.where(near, 0.042 - (y - 0.15 * z), 1.0)
        # The neckline is an ellipse square to the neck, which leans forward.
        inside = (np.hypot(p[:, 0] / 0.076, (0.476 * y + 0.879 * z) / 0.069) - 1) * 0.072
        return np.where(0.879 * y - 0.476 * z > -0.03, inside, 1.0)

    def end(self, along):
        return np.where(along > -0.5, self.sleeve - along, 1.0)

    def reach(self, figure):
        """Metres inside the edge at each point of the standing sculpt, negative outside it."""
        hem = np.where(figure.along < -0.5, figure.rest[:, 1] - HEM, 1.0)
        return np.minimum.reduce([self.neck(figure.rest), self.end(figure.along), hem])

    def lines(self, figure):
        """Metres to the edge of the collar, to the end of the sleeve, and to each seam."""
        p = figure.rest
        side = np.abs(p[:, 0])
        shoulder = STANDING["shoulder"]
        armhole = (np.stack([side, p[:, 1]], 1) - shoulder[:2]) @ unit(np.array([-0.93, 0.36])) + 0.012
        ridge = np.where((p[:, 1] > 1.40) & (side < shoulder[0] + 0.02), p[:, 2] - 0.012 - 0.12 * (0.18 - side), 0.3)
        return np.stack([self.neck(p), self.end(figure.along), armhole, ridge], 1)

    def room(self, figure):
        """How far the cloth is cut from the body."""
        along, y = figure.along, figure.rest[:, 1]
        if self.name == "shirt":
            room = 0.013 + 0.006 * step(0.02, 0.18, along) + 0.006 * step(1.30, 1.12, y) * (along < 0)
            return np.where(y > 1.42, 0.013 - 0.008 * step(1.42, 1.48, y), room)
        # Sleeves are wide enough for a jumper, and gathered into a tight cuff.
        room = 0.016 + 0.011 * step(0.02, 0.18, along) + 0.005 * step(1.30, 1.12, y) * (along < 0)
        room -= 0.005 * step(0.30, 0.42, along)
        room += (0.0028 - room) * step(self.sleeve - self.cuff - 0.045, self.sleeve - self.cuff + 0.004, along)
        return room + (0.0060 - room) * step(0.085, 0.045, self.neck(figure.rest))

    def led(self, figure):
        """How firmly each point follows the garment as it was cut. Without a light pull a raised arm slides out of
        its sleeve, and the cloth never finds its way back."""
        along = figure.along
        if self.name == "shirt":
            return 0.13 + 0.40 * step(-0.02, 0.06, along)
        led = 0.20 + 0.10 * step(-0.02, 0.06, along)
        # The sleeve is cut roomy at the elbow. A light one would tear open over a bent arm.
        led += 0.25 * np.exp(-(((along - UPPER_LENGTH) / 0.075) ** 2)) * (along > 0)
        # Neoprene grips the wrist, and a collar of three layers stands by itself.
        led = np.maximum(led, step(self.sleeve - self.cuff - 0.012, self.sleeve - self.cuff + 0.004, along))
        return np.maximum(led, step(0.110, 0.062, self.neck(figure.rest)))


SHIRT = Top("shirt", "Shirt", sleeve=0.200, collar=0.017, cuff=0.021)
JACKET = Top(
    "jacket", "Jacket", sleeve=0.560, collar=0.052, cuff=0.058, cuff_look="Cuff", bridged=200, folds=1.25,
    # A woven shell hardly stretches and breaks into long, crisp folds.
    cloth={
        "tension_stiffness": 30, "compression_stiffness": 30, "shear_stiffness": 11, "bending_stiffness": 4.0,
        "bending_damping": 1.5, "shrink_min": -0.055, "shrink_max": -0.055,
    },
)  # fmt: skip
TOPS = {top.name: top for top in (SHIRT, JACKET)}
