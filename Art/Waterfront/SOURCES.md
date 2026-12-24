# Waterfront sources

Everything here is modelled for this game by the scripts in this folder, except:

| Asset | Author | Licence | From |
| --- | --- | --- | --- |
| Plank and wall scans | See the links below | [CC0](https://polyhaven.com/license) | Poly Haven |
| Timber and bark | Rob Tuytel | CC0 | [Rough Wood](https://polyhaven.com/a/rough_wood), [Bark Brown 02](https://polyhaven.com/a/bark_brown_02) |
| Moss and iron | Rob Tuytel | CC0 | [Concrete Moss](https://polyhaven.com/a/concrete_moss), [Rusty Metal 02](https://polyhaven.com/a/rusty_metal_02) |
| Concrete | Charlotte Baglioni and Dario Barresi | CC0 | [Concrete Wall 008](https://polyhaven.com/a/concrete_wall_008) |
| Canvas | colormass and Rico Cilliers | CC0 | [Rough Linen](https://polyhaven.com/a/rough_linen) |
| Rowing boats, deck gear | This project's owner | Own work | `kayak-ue5/assets/boats`, `kayak-ue5/assets/gear` |
| Plan positions | swisstopo SWISSIMAGE 10 cm, swissALTI3D | Open data, © swisstopo | `https://data.geo.admin.ch` |

Run `make waterfront` after the lake bake. The boat skins use the same 512 px distant mip chains as the buildings. Keep the `Face` files with their parent meshes. They hold the stone and timber relief that the game loads within reach of the kayak. The steamer has a separate `LotschbergDetail` mesh for views within 30 m.

The close meshes also use the CC0 height maps of [Rock Wall 08](https://polyhaven.com/a/rock_wall_08) by Amal Kumar,
[Brown Planks 09](https://polyhaven.com/a/brown_planks_09), [Old Planks 02](https://polyhaven.com/a/old_planks_02) and
[Wood Planks Grey](https://polyhaven.com/a/wood_planks_grey) by Rob Tuytel, and
[Weathered Brown Planks](https://polyhaven.com/a/weathered_brown_planks) by Dimitrios Savva and Rico Cilliers.

The varnished hulls reuse the deck strips from Brown Planks 09 and Wood Planks Grey.
The chrome, marine enamel, nameplates, paddleboard and boat fittings are made by the scripts here.
After a partial rebuild, run `make pack-models` before copying the assets. It packs the close vessel meshes losslessly and leaves the distant hulls and walkable decks readable by the other bakes.
