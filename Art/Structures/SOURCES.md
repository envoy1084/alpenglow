# Building sources

Every model here is made by the scripts in this folder. `scans.py` fetches these [CC0 scans](https://polyhaven.com/license). `skins.py` packs the colour and shading. `relief.py` uses their height maps on the closest walls.

| Asset | Author | Licence | From | Used for |
| --- | --- | --- | --- | --- |
| Roof 09 | Rob Tuytel | CC0 | https://polyhaven.com/a/roof_09 | Clay tiles |
| Roof Slates 03 | Rob Tuytel | CC0 | https://polyhaven.com/a/roof_slates_03 | Slate roofs |
| Roof Slates 02 | Rob Tuytel | CC0 | https://polyhaven.com/a/roof_slates_02 | Shingle roofs |
| Weathered Brown Planks | Dimitrios Savva, Rico Cilliers | CC0 | https://polyhaven.com/a/weathered_brown_planks | Log walls |
| Weathered Planks | Dimitrios Savva, Dario Barresi | CC0 | https://polyhaven.com/a/weathered_planks | Boarded walls |
| Wood Planks Grey | Rob Tuytel | CC0 | https://polyhaven.com/a/wood_planks_grey | Old boards, fences |
| Wood Planks | Amal Kumar | CC0 | https://polyhaven.com/a/wood_planks | New boards, benches |
| Rough Wood | Rob Tuytel | CC0 | https://polyhaven.com/a/rough_wood | Beams, firewood |
| Painted Plaster Wall | Amal Kumar | CC0 | https://polyhaven.com/a/painted_plaster_wall | Plaster |
| Castle Wall Slates | Rob Tuytel | CC0 | https://polyhaven.com/a/castle_wall_slates | Rubble footings |
| Rough Block Wall | Rob Tuytel | CC0 | https://polyhaven.com/a/rough_block_wall | Squared stone |
| Concrete Wall 008 | Charlotte Baglioni, Dario Barresi | CC0 | https://polyhaven.com/a/concrete_wall_008 | Limestone trim |
| Asphalt 02 | Rob Tuytel | CC0 | https://polyhaven.com/a/asphalt_02 | Roads |

Shapes and places come from swisstopo open data (free use, name the source: © swisstopo):

| Data | From | Used for |
| --- | --- | --- |
| swissBUILDINGS3D 3.0 | https://www.swisstopo.admin.ch/en/landscape-model-swissbuildings3d-3-0-beta | Every building |
| swissTLM3D roads | https://www.swisstopo.admin.ch/en/landscape-model-swisstlm3d | Streets and paths |
| SWISSIMAGE 10 cm | https://www.swisstopo.admin.ch/en/orthoimage-swissimage-10 | Where cars, gardens and landings lie. Read by eye, not shipped |
| Electrical installations over 36 kV (Swiss Federal Office of Energy) | https://data.geo.admin.ch, layer ch.bfe.elektrische-anlagen_ueber_36 | The 220 kV pylons |

Lettering uses DejaVu Serif (Bitstream Vera licence, free to embed). Photographs on Wikimedia Commons were only looked at.

Run `python Art/Structures/skins.py` before loading the game. Each building map has a second `.far` file with just the mip levels up to 512 px. The models on the shelf keep the larger maps alive while the camera is nearby.

The [Poly Haven licence](https://polyhaven.com/license) covers the CC0 scans listed above. The close log walls use the 4K Weathered Brown Planks scan. Rough Wood supplies the grain under the paint. The scripts generate end grain, leaf veins, pits in metal and worn paint. The structures bake uses the same embreex package as the people bake for shadows in the joinery.
