# Paddler sources

| Asset | Author | Licence | Use |
| --- | --- | --- | --- |
| [Human Base Meshes 1.4.1](https://download.blender.org/demo/asset-bundles/human-base-meshes/human-base-meshes-bundle-v1.4.1.zip) | Blender Studio and the Blender community | CC0, as stated in the bundle README | Multires sculpt and UV tiles for the head and hands |
| `Kayak.blend` in the owner's kayak project | The owner | Own work | Cockpit rim and hull |

The head is an invented person. The scripts make the clothes, eyes, hair, rig, weights and maps.
No photographs go into the game.

## Build

Extract `human_base_meshes_bundle.blend` into `research/scratchpad/paddler` or set `BODY_MESHES` to its path.
Run `make paddler` at the repository root before `make people`. The crowd reads the same cockpit rim.

The seated pose uses metres, X right, Y up and negative Z forward. The 29 mm shaft runs across X at Y 0.49 and Z -0.40.
The grip centres lie 0.34 m each side of the middle. The first 25 joints drive the stroke and face. Each side adds 28 joints.
The jacket and vest share a chest profile. Each sleeve has a correction for elbow bend and shoulder lift.

`Paddler.person` holds a JSON header, 48-byte vertices with eight influences each and 32-bit indices.
Each part specifies its detail level. The skin map stores colour and transmission. Its companion stores the two normal components,
roughness and cavity. The pore tile covers 24 mm. The diffusion table gives diffuse light by incidence and curvature.
