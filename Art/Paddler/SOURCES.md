# Paddler sources

| Asset | Author | Licence | Use |
| --- | --- | --- | --- |
| [Human Base Meshes 1.4.1](https://download.blender.org/demo/asset-bundles/human-base-meshes/human-base-meshes-bundle-v1.4.1.zip) | Blender Studio and the Blender community | CC0, as stated in the bundle README | Multires sculpt and UV tiles for the hands |
| [ICT-FaceKit](https://github.com/ICT-VGL/ICT-FaceKit), light model | USC Institute for Creative Technologies | MIT | Head, expressions, teeth and lash strips. Random identity weights make the person |
| [MakeHuman](https://static.makehumancommunity.org/) base mesh and `middleage_lightskinned_male_diffuse.png` | MakeHuman community | CC0 | Skin tones, warped onto the head |
| `Kayak.blend` in the author's kayak project | The author | Own work | Cockpit rim and hull |

The head is an invented person: fixed random weights over a model averaged from many scans. The scripts make the clothes,
eyes, hair, rig, weights and maps.

## Build

Extract `human_base_meshes_bundle.blend` into `research/scratchpad/paddler` or set `BODY_MESHES` to its path.
Clone ICT-FaceKit and point `ICT_FACE` at its `FaceXModel`. Put MakeHuman's `base.obj` and its system skins in one folder and
point `MAKEHUMAN` at it. Run `make paddler` at the repository root before `make people`. The crowd reads the same cockpit rim.

The seated pose uses metres, X right, Y up and negative Z forward. The 29 mm shaft runs across X at Y 0.49 and Z -0.40.
The grip centres lie 0.34 m each side of the middle. The first 22 joints drive the stroke, the eyes and the deck. Each side adds 25 joints.
The face moves by eleven shapes, listed in `visage.py`, which the vertex shader adds before the joints.
The jacket and vest share a chest profile. Each sleeve has a correction for elbow bend and shoulder lift.

`Paddler.person` holds a JSON header, 48-byte vertices with eight influences each, 32-bit indices, and the shapes.
Each part specifies its detail level. Each skin map stores colour and transmission. Its companion stores the two normal components,
roughness and cavity. The pore tile covers 24 mm. The diffusion table gives diffuse light by incidence and curvature.
