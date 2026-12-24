"""Build the birds: python Art/Wildlife/build_birds.py [NAME ...]. Writes Assets/Wildlife."""

import sys

import atlas
import divers
import flightbirds
import landbirds
import waterfowl
from birds import Bird
from cormorant import cormorant

SPECIES = waterfowl.SPECIES | landbirds.SPECIES | flightbirds.SPECIES | divers.SPECIES | dict(Cormorant=cormorant)


def main(names):
    for name in names or SPECIES:
        spec, paint = SPECIES[name]()
        length = abs(spec["body"][0][0]) + spec["bill"]["root"][0]
        for level, suffix in ((0, ""), (1, "Far")):
            bird = Bird(spec, level)
            facts = dict(stand=-spec["leg"]["joints"][2][1] + spec["leg"]["thick"], span=spec["wing"]["span"] * 2, length=length)
            near = 2048 if length > .2 else 1024
            picture = atlas.build(name + suffix, bird.mesh, bird.bones(), paint, spec["cells"], near if not level else 512, facts)
            if "--look" in sys.argv:
                picture.convert("RGB").save(atlas.ROOT / f"research/scratchpad/{name}{suffix}.png")


if __name__ == "__main__":
    main([a for a in sys.argv[1:] if not a.startswith("-")])
