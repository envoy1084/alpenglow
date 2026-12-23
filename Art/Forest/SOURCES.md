# Trees on Lake Brienz

The trees, leaf masks, transmission maps and smooth beech bark are original. The scripts use the lake survey in `Assets/Lake` and its source tiles. Tree heights and positions come from swissSURFACE3D and swissALTI3D, with SWISSIMAGE for cover. Credit © swisstopo.

Two bark scans include colour, normals, displacement and roughness. Both are [CC0](https://polyhaven.com/en/license).

* [Pine Bark](https://polyhaven.com/a/pine_bark) by Dimitrios Savva, Poly Haven.
* [Bark Brown 02](https://polyhaven.com/a/bark_brown_02) by Rob Tuytel, Poly Haven.

Run `leaves.py` and `grow.py` from the repository root as in `make assets`. The first builds two 2048-pixel texture arrays and a table of alpha thresholds. The second saves four meshes per tree, with wood first and the same branch order at every level. Each branch has a bounding sphere in tree coordinates. All four levels share shade sampled through the finest crown.

After the lake and buildings are in place, run `Art/Forest/plant.py`, `Art/Forest/shade.py`, then `Art/Shore/scatter.py`. Start with the cover maps written by the lake bake. Shading adds to the red channel.
