"""The white shield is raised, bare skin, continuous with the coot's upper bill."""

import numpy as np

import birds as part
from patterns import rgb
from surface import side


def profile(s):
    s.update(contour=.016, eye=(.128, .142, .0037), iris=rgb("A32618"),
             neck=[(.102, .060, .038, .98), (.089, .093, .024, .96), (.099, .117, .023, .98)],
             head=[(.116, .135, .026, .94), (.132, .137, .019, .90), (.141, .133, .012, .92)],
             bare=lambda p: (np.abs(p[:, 0]) < .0105) & (-p[:, 2] > .125) & (p[:, 1] > .135),
             extras=shield)
    s["bill"].update(root=(.139, .136), way=(1, -.48), length=.046, rough=.48)
    s["fold"].update(tips=(-.082, .068), rise=-.26, reach=.085,
                     layers=[dict(start=(.027, .047), stop=(-.063, .082), rows=8, columns=5,
                                  length=.044, width=.022, cell=part.BODY, down=.08, hug=1, lift=.0015)])
    s["tail"].update(rise=.07, roll=.63, cup=.19)


def shield(bird):
    a = np.linspace(0, 2 * np.pi, 33)[None, :, None]
    r = np.linspace(0, 1.04, 10)[:, None, None]
    rim = [1, 0, 0] * (.0095 * np.cos(a)) + side(-.0135, .016) * np.sin(a)
    skin = bird.skin
    p = skin.settle(side(.146, .149) + rim * r)
    n = skin.normal(p)
    p += n * (.0031 * (1 - r * r) + .0006)
    coord = np.stack(np.broadcast_arrays(.8 * np.ones_like(r[..., 0]), a[..., 0]), -1)
    bird.mesh.grid(p, part.B["head"], part.BILL, coord, closed=True, normal=n)
