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

## Baking and distance

The Makefile runs `Art/Structures/surveyed.py` before the lake bake. Once the lake, Falls and far shore are baked, run `Art/Structures/skins.py`, `Art/Structures/build.py` and `Art/Structures/village.py` in that order from the repository root. The roads come from `Art/FarShore/fetch.py`.

`access.py` samples the surveyed footprint against connected lake water. A house within 30 m gets a close mesh and a `Mid` mesh. From 30 to 150 m it only needs the latter. Every house has a distant shell, either in its own `Far` file or in its hamlet. In the placement lists, `farOnly` omits the close file and `medium` enables the middle one.

The game checks distance to each local bounding box. The closest walls carry separate panels of relief. Keep the panel files next to the model that names them. Each skin has a second `.far` file containing the mip levels up to 512 px. The camera brings the larger maps into memory with the close mesh.

Run `make pack-models` after a partial rebuild. The waterfront bake runs it automatically. It drops relief panels on ordinary houses outside the 11 m viewing range of connected water, with an extra metre for waves and survey spacing. It keeps all panels on landmarks and boat sheds.

A model with `deflated` in its AMDL header has a raw DEFLATE body. Each block stores the byte planes of the differences between adjacent rows of 32-bit words. The loader restores the original vertices, indices and dressing before upload. Distant models and walkable decks stay readable by the forest and crowd bakes.

The [Poly Haven licence](https://polyhaven.com/license) covers the CC0 scans listed above. The close log walls use the 4K Weathered Brown Planks scan. Rough Wood supplies the grain under the paint. The scripts generate end grain, leaf veins, pits in metal and worn paint. The structures bake uses the same embreex package as the people bake for shadows in the joinery.

Between 24 and 30 m the close shell gives up its pixels to the next level. Shadows and reflections use the distant shell once.

Keep `Assets/Lake/Basin.png` for the building survey. The app ships the converted `Basin.ktx` and omits the original photograph.
