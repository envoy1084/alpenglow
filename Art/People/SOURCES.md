# People sources

| Asset | Author | Licence | Used for |
| --- | --- | --- | --- |
| [Human Base Meshes 1.4.1](https://download.blender.org/demo/asset-bundles/human-base-meshes/human-base-meshes-bundle-v1.4.1.zip) | Blender Studio | CC0 | The bare man and woman, reshaped into thirteen figures |

Clothes, hair, hats, the board and the rod are made by `wardrobe.py` and `build.py`. Colours are chosen in the game.
No photograph or scan of a person is used, and no figure is meant to look like anyone.

The build uses two Python packages that the game does not ship: fast-simplification (MIT) for the far versions and embreex for the sky each point sees.

## Build

`make people`, after `make waterfront` and `make paddler`, whose kayak outline shapes the spray decks. `place.py` reads the deck heights from the finished models.
