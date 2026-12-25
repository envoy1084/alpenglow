# Trees on Lake Brienz

The trees, leaf masks, transmission maps and smooth beech bark are original. The lidar records height and the shape of the crown, not the species. `mixture.py` gives each tall tree needles or leaves by the forest mix rate of the National Forest Inventory (WSL, Federal Office for the Environment FOEN, Open Government Data, 10 m cells). Which needle or leaf tree it is remains an estimate. The scripts use the lake survey in `Assets/Lake` and its source tiles. Tree heights and positions come from swissSURFACE3D and swissALTI3D, with SWISSIMAGE for cover. Credit © swisstopo.

Eight scans include colour, normals, displacement and roughness. All are [CC0](https://polyhaven.com/en/license).

* [Pine Bark](https://polyhaven.com/a/pine_bark) by Dimitrios Savva, Poly Haven.
* [Bark Brown 02](https://polyhaven.com/a/bark_brown_02) by Rob Tuytel, Poly Haven.
* [Knotted Pine Bark](https://polyhaven.com/a/knotted_pine_bark) by Dimitrios Savva, Poly Haven.
* [Bark Brown 01](https://polyhaven.com/a/bark_brown_01) by Rob Tuytel, Poly Haven.
* [Bark Willow 02](https://polyhaven.com/a/bark_willow_02) by Charlotte Baglioni, Poly Haven.
* [Tree Bark 03](https://polyhaven.com/a/tree_bark_03) by Rob Tuytel, Poly Haven.
* [Bark Willow](https://polyhaven.com/a/bark_willow) by Dario Barresi and Dimitrios Savva, Poly Haven.
* [Moss Wood](https://polyhaven.com/a/moss_wood) by Rob Tuytel, Poly Haven.

Run `make forest` from the repository root to fetch and cache the 2K Poly Haven maps and build the models. This target needs the macOS Metal tools, Python, NumPy, SciPy and Pillow. The textures are visual matches for the trees here. The scan names identify the source material. Individual species share bark with a similar pattern.

`leaves.py` builds two arrays of 46 textures at 2048 pixels square and a table of alpha thresholds. The last layer holds sixteen individual blades in 512 pixel cells. `Art/Gardens/leaf_maps.py` adds eight more. `grow.py` saves four meshes per tree, with wood first and the same branch order at every level. Each branch has a bounding sphere in tree coordinates. All four levels share shade sampled through the finest crown.

The height in each mesh header runs from the trunk foot to the highest tip. The separate lower bound includes branches hanging below the foot. The renderer frames the pictures with the finest mesh and tests visibility against the bounds of all four meshes. Rebuild the whole set together when the header changes.

After the lake and buildings are in place, run `make woodland`. It plants, shades, scatters and runs `make bank` in order. Start with the cover maps written by the lake bake. Shading adds to the red channel.

Run `make bank` after `Art/Shore/scatter.py`. It checks low stems against the posed rock and wall meshes and looks for a clear site within five metres. It fills any gaps in the bark cache with `Art/Forest/scans.py`. It reads the half-metre shore and tree surveys. It replaces the previous close records in `Plants.bin` and writes four levels each for BankAlder, BankBeech, BankAsh and BankHazel. Each has four individuals. The unsuffixed one leans over the water. B has shed a low fork, C grows sideways into a gap and D has lost its leader. These original forms reuse the bark and twig maps above.

Byte 22 of each record is zero on shared trees, one on infill seen only at distance, two on close bank trees and three on hedges, shrubs and beds of the village. The middle two groups crossfade at 40 to 60 m. Cameras and wildlife use the close forms. The distant pictures and cover maps still use the original stand.

Planting checks the survey over two metres. On grades steeper than 55°, a tree needs a dry shelf within 1.5 m.
Above 65° only low yew, spruce and shrubs can move to one. Every shelf has a 1.2 m footprint and a grade below
35°. Four percent of the tall stand forms groups of snags. The fine Giessbach survey supplies the shrub sites.

The six wall openings in `shelves.py` are off. Add a wall name to `OPEN` when its rock is ready, for example
`OPEN = ("stream",)`, then repeat the planting and bank bakes. The short understorey and the upper fringe stay.

At all four levels the same gaps follow groups of broadleaf forks. Spruces have a bare stretch along the inside
of each tier. Each main stem has three to six tapered roots. Run `make forest` and `make bank` together after
changing the crown or root shapes. A meshlet group covers 32 tufts and must fit 1,024 batches during a fade.

The fourth tag byte on wood stores the root's weight on the ground survey, from zero at the socket to 125 at
the tip. A value of 255 marks the metre of litter under each tree. It uses the bank's litter map. The survey
sets the height of this patch and the 25 cm band of earth on the bark.

`make bank` finishes with eight overhanging forks. Each has four levels, a fixed foot and a low lateral
measured along its centre line. The last byte of its plant is one. The twelve tips per tree in `Drips.bin`
are float4 records in tree coordinates, with the plant index in w. Copy the meshes, tips and planting together.
The lower fork rises as the hull nears. Rain leaves the twigs wet for up to 20 seconds.
