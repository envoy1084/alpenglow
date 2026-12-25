# The gardens of Iseltwald

Where the trees, hedges and shrubs stand comes from the survey. What kind they are is a choice.

| Source | Link | Used for |
| --- | --- | --- |
| swissSURFACE3D, points of 2024 | https://www.swisstopo.admin.ch/en/height-model-swisssurface3d | Place, height and width of every hedge, tree and shrub |
| SWISSIMAGE 10 cm | https://www.swisstopo.admin.ch/en/orthoimage-swissimage-10 | Colour of the crowns, and the vegetable beds, traced by eye. Not shipped |
| swissTLM3D, swissBUILDINGS3D | https://www.swisstopo.admin.ch/en | Roads and walls that must stay free |

Credit © swisstopo, Open Government Data. The models and leaf maps are original. Trunks reuse the bark maps of `Art/Forest`. Photographs from Wikimedia Commons served only as reference.

* `lidar.py` reads the points and writes `gardens.json` to the geodata cache. The village builder reads it to keep fences clear.
* `leaf_maps.py` paints eight layers after those of the forest: two twigs of apple, cherry laurel, thuja, hydrangea, and three maps of four pictures each for flower heads, vegetables and the border.
* `plants.py` builds the trees and plants, four levels each. Sizes are true. Hedges come in lengths of two metres that join.
* `kitchen.py` holds the traced beds, `choice.py` picks the kind for each find.
* `place.py` replaces the forest's guesses within 26 m of the houses and marks the lawns in the alpha of `Cover.png`: 255 is wild, 240 a garden without ferns, 224 a lawn with short grass.

`make gardens` runs the last three steps. `make bank` calls it, because `bank.py` writes `Leaves.json` and `Plants.bin` without the gardens. Run `make woodlight` afterwards.

A record of a hedge, shrub or bed has 3 in byte 22, and its last byte holds the slope it follows: 128 is level, 256 steps are one metre in a metre. These plants have no picture. They draw a mesh at every distance and fade when they are small. The order of `TREES` and `PLANTS` must match `Forest.gardenTrees` and `Forest.gardenPlants`.
