# Paddler sources

| Asset | Author | Licence | Used for |
| --- | --- | --- | --- |
| [Human Base Meshes 1.4.1](https://download.blender.org/demo/asset-bundles/human-base-meshes/human-base-meshes-bundle-v1.4.1.zip) | Blender Studio | CC0 | The bare body, reshaped, posed and rigged here |
| `Kayak.blend` from the kayak-ue5 project | this project's owner | own work | The shape of the cockpit rim, for the spray deck |

Clothes, vest, spray deck, cap, hair, eyes, weights and every texture are made by the scripts in this folder.
No photograph or scan of a person is used.

## Build

Run from the repository root. `W` is a scratch folder. Blender steps are marked with a B.

1. `extract.py -- body W` and `extract.py -- kayak W` (B)
2. `body.py stand W`, then `heat.py -- W` (B), then `body.py seat W`
3. `drape.py -- W` (B)
4. `assemble.py W`, then `shade.py -- W` (B), then `assemble.py W` again to bake the shade in
5. `cloth_maps.py` and `skin_maps.py W`
