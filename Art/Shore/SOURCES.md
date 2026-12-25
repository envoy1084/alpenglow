# Shore sources

`make assets` builds the shore. Its `waterfront` step plants the forest before placing roots under those trees.
To rebuild just the loose stone, wood and ground with the lake, forest, waterfront and limestone already baked,
use the scan library in `KAYAK_ASSETS` and run from the project root.

```sh
python=research/scratchpad/venv/bin/python
"$python" -I Art/Materials/ground.py
lockf -k /tmp/alpenglow-blender.lock blender -b --disable-autoexec --python-exit-code 1 \
    --python Art/Shore/extract.py -- Branch Twig Tangle MossBlock MossSlab Root
"$python" -I Art/Shore/stock.py Branch Twig Tangle MossBlock MossSlab Root
"$python" -I Art/Shore/scatter.py
```

`ground.py` fetches 2K JPEGs and reads only the named maps in the ambientCG archives.
The last relief layer stores the fine grain of Rock 051. The terrain samples it once within six metres.

Scans are toned to one grey limestone and cut to three levels by the scripts in this folder. Sedge, reeds, pondweed, ivy,
fallen leaves, alpenrose and wild flowers are painted and modelled in `herbs.py`.

`limestone.py` cuts twelve closed blocks and six groups of flakes. It uses Rock Boulder Cracked at 4K.
`scatter.py` fits them to the surveyed bank. It writes hull and camera contacts in `rocks.json` as
centre XYZ, half extents XYZ and heading in radians. Rebuild the meshes before the placements.
`margin.py` paints and models hart's tongue, brambles, stonewort, moss cushions and shells here.
`deposits.py` places wood and gravel at the surveyed mouths. Only the shading and the placement
of existing wood scans change. `Lakeside.bin` marks the basin cells within 37 m of the lake at kayak draught.

`heaps.py` drops blocks and wood on the surveyed slope. Crests in Coast Land Rocks 04 locate patches of closed
limestone flakes. `undercut.py` reads `Forest/Plants.bin` to place roots, twigs and litter. The last float of each
32-byte scatter record limits how far this detail shows in metres at High. Zero keeps the usual range for that kind.

Run `make cliffs` after the Falls survey. It caches the three Poly Haven glTF meshes and their 4K diffuse
maps in `research/scratchpad/cliffs`. The shell at Giessbach replaces the old wall scans in this patch.
The bake writes one `Assets/Shore/<Name>.cliff` for each wall and `Assets/Shore/cliff.json`. Keep these files together.
The first holds a closed grid, material values and tile bounds for four levels. The second holds slices
of the same grid at hull and paddler height. The cliff uses the bank's existing ground maps.

| Asset | Author | Licence | From |
| --- | --- | --- | --- |
| Rock Boulder Cracked | Dario Barresi, Dimitrios Savva | CC0 | https://polyhaven.com/a/rock_boulder_cracked |
| Boulder 01 | Rico Cilliers | CC0 | https://polyhaven.com/a/boulder_01 |
| Rock 07 | Jenelle van Heerden | CC0 | https://polyhaven.com/a/rock_07 |
| Namaqualand Stones 01 | Greg Zaal, Jenelle van Heerden | CC0 | https://polyhaven.com/a/namaqualand_stones_01 |
| Namaqualand Boulder 04 | Jenelle van Heerden | CC0 | https://polyhaven.com/a/namaqualand_boulder_04 |
| Rock Face 01 | Dario Barresi | CC0 | https://polyhaven.com/a/rock_face_01 |
| Rock Face 02 | Dario Barresi, Rico Cilliers | CC0 | https://polyhaven.com/a/rock_face_02 |
| Coastal Cliff 02 | Rob Tuytel | CC0 | https://polyhaven.com/a/coastal_cliff_02 |
| Mountainside | Dario Barresi, Rico Cilliers | CC0 | https://polyhaven.com/a/mountainside |
| Namaqualand Cliff 02 | Dario Barresi, Rico Cilliers | CC0 | https://polyhaven.com/a/namaqualand_cliff_02 |
| Coast Land Rocks 04 | Rob Tuytel, Rico Cilliers | CC0 | https://polyhaven.com/a/coast_land_rocks_04 |
| Rock Moss Set 01 | Kless Gyzen | CC0 | https://polyhaven.com/a/rock_moss_set_01 |
| Root Cluster 01 | Jenelle van Heerden, Rico Cilliers | CC0 | https://polyhaven.com/a/root_cluster_01 |
| Rock Moss Set 02 | Kless Gyzen | CC0 | https://polyhaven.com/a/rock_moss_set_02 |
| Dead Tree Trunk | Rob Tuytel | CC0 | https://polyhaven.com/a/dead_tree_trunk |
| Dead Tree Trunk 02 | Jenelle van Heerden, Rico Cilliers | CC0 | https://polyhaven.com/a/dead_tree_trunk_02 |
| Dry Branches Medium 01 | Rico Cilliers | CC0 | https://polyhaven.com/a/dry_branches_medium_01 |
| Single Root | Jenelle van Heerden | CC0 | https://polyhaven.com/a/single_root |
| Fern 02 | Rob Tuytel, Rico Cilliers | CC0 | https://polyhaven.com/a/fern_02 |
| Shrub 02 | Rico Cilliers | CC0 | https://polyhaven.com/a/shrub_02 |
| Periwinkle Plant | Amal Kumar | CC0 | https://polyhaven.com/a/periwinkle_plant |
| Weed Plant 02 | Rob Tuytel, Rico Cilliers | CC0 | https://polyhaven.com/a/weed_plant_02 |
| Grass Medium 01 | Rob Tuytel, Rico Cilliers | CC0 | https://polyhaven.com/a/grass_medium_01 |
| Granite Rock Photoscan | EB Adventure Photoscans | BlenderKit Royalty Free | https://www.blendkit.com/asset-gallery-detail/4a84bf9a-3956-414b-af99-8bae9de79cde/ |
| Rock Granite | REAL SCANS | BlenderKit Royalty Free | https://www.blendkit.com/asset-gallery-detail/b04188e5-406f-4ff9-a72c-cc6aba8f173a/ |
| Driftwood Log | REAL SCANS | BlenderKit Royalty Free | https://www.blendkit.com/asset-gallery-detail/0fc003c4-cc7a-478e-a14e-7c5af3569001/ |
| Grey Limestone | Ardis mari | BlenderKit Royalty Free | https://www.blendkit.com/asset-gallery-detail/8edd2244-14b0-433e-a765-957fe46c1ded/ |
| Mossy Outcrop 01 | Matthew Ames | BlenderKit Royalty Free | https://www.blendkit.com/asset-gallery-detail/1923e6cd-0b60-482e-85cb-ee8feb05a50a/ |
| Sharp River Rocks | Calvin Serrano | BlenderKit Royalty Free | https://www.blendkit.com/asset-gallery-detail/c3214f19-0ef1-4b06-a66d-5a3d11c414af/ |
| Red Flat Stone With Moss | Dennis Hafemann | BlenderKit Royalty Free | https://www.blendkit.com/asset-gallery-detail/e3280bd3-3b98-4e7e-be31-addd8e8a22ae/ |
| Leaves Forest Ground | Dario Barresi, Dimitrios Savva | CC0 | https://polyhaven.com/a/leaves_forest_ground |
| Forest Ground 01 | Rob Tuytel | CC0 | https://polyhaven.com/a/forrest_ground_01 |
| Ganges River Pebbles | Amal Kumar | CC0 | https://polyhaven.com/a/ganges_river_pebbles |
| Rock Face 04 | Dimitrios Savva | CC0 | https://polyhaven.com/a/rock_face_04 |
| Rock 051 | Lennart Demes | CC0 | https://ambientcg.com/view?id=Rock051 |
| Forest Ground 04 | Rob Tuytel, Rico Cilliers | CC0 | https://polyhaven.com/a/forest_ground_04 |
| Rocky Trail | Amal Kumar | CC0 | https://polyhaven.com/a/rocky_trail |
| Rock 030 | Lennart Demes | CC0 | https://ambientcg.com/view?id=Rock030 |
| Mossy Rock | Rob Tuytel | CC0 | https://polyhaven.com/a/mossy_rock |
| Forest Leaves 03 | Rob Tuytel, Dimitrios Savva | CC0 | https://polyhaven.com/a/forest_leaves_03 |
| Heights, lake bed, canopy, stream courses | swisstopo swissALTI3D, swissBATHY3D, swissSURFACE3D | Open data, © swisstopo | https://data.geo.admin.ch |
