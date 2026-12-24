"""Build the birds with python Art/Wildlife/build_birds.py [--near] [NAME ...].

Writes Assets/Wildlife. Use --near to leave light models alone when tuning feathers.
A species may supply a close function that refines the shape after the common rig is bound.
"""

import sys

import atlas
import contours
import divers
import flightbirds
import landbirds
import waterfowl
from birds import Bird
from cormorant import cormorant

SPECIES = waterfowl.SPECIES | landbirds.SPECIES | flightbirds.SPECIES | divers.SPECIES | dict(Cormorant=cormorant)


def main(names):
    for name in names or SPECIES:
        for level, suffix in ((0, ""), (1, "Far")):
            if level and "--near" in sys.argv:
                continue
            spec, paint = SPECIES[name]()
            length = abs(spec["body"][0][0]) + spec["bill"]["root"][0]
            facts = dict(stand=-spec["leg"]["joints"][2][1] + spec["leg"]["thick"], span=spec["wing"]["span"] * 2, length=length)
            bird = Bird(spec, level)
            detail = contours.dress(bird, paint) if "contour" in spec else None
            near = 2048 if length > .2 else 1024
            picture = atlas.build(name + suffix, bird.mesh, bird.bind, paint, spec["cells"],
                                  near if not level else 512, facts, detail=detail)
            if "--look" in sys.argv:
                picture.convert("RGB").save(atlas.ROOT / f"research/scratchpad/{name}{suffix}.png")


if __name__ == "__main__":
    main([a for a in sys.argv[1:] if not a.startswith("-")])
