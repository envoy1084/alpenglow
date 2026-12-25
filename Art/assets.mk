.PHONY: assets cliffs forest woodland bank gardens woodlight waterfront boathouse pack-models paddler people wildlife icon

# Rebuild everything in Assets from its sources. Needs Blender, about 6 GB of disk for the surveys, and:
#   ffmpeg         on the PATH, for the sounds
#   PYTHON         Python 3.12 (3.15 has no wheel of scikit-image) with numpy, scipy, pillow, rasterio,
#                  shapely, matplotlib, scikit-image, xatlas, fast-simplification and embreex
#   KAYAK_SOURCES  the kayak and paddle project
#   KAYAK_ASSETS   the material library
#   BODY_MESHES    human_base_meshes_bundle.blend, from the zip named in Art/Paddler/SOURCES.md
#   ICT_FACE       FaceXModel of ICT-FaceKit, and MAKEHUMAN, a folder with MakeHuman's base mesh and skins.
#                  Art/Paddler/SOURCES.md says where both come from
PYTHON ?= work/venv/bin/python
KAYAK_SOURCES ?= $(HOME)/Projects/kayak-ue5
KAYAK_ASSETS ?= $(HOME)/Projects/kayak-assets
BODY_MESHES ?= work/paddler/human_base_meshes_bundle.blend
PADDLER := work/paddler
PEOPLE := work/people
ICT_FACE ?= work/human/ict/FaceXModel
MAKEHUMAN ?= work/human/mh
export KAYAK_ASSETS ICT_FACE MAKEHUMAN
BLENDER := blender -b --disable-autoexec --python-exit-code 1
EXPORT := --python Art/Models/export_model.py --

BOATHOUSE := work/boathouse
BOATHOUSE_OUTPUT ?= Assets
BOATHOUSE_CYCLES ?= $(BLENDER)

boathouse:
	$(PYTHON) Art/Boathouse/sources.py
	$(PYTHON) Art/Boathouse/relief.py
	$(PYTHON) Art/Boathouse/skins.py
	$(BLENDER) --python Art/Boathouse/build.py -- "$(KAYAK_SOURCES)"
	$(BOATHOUSE_CYCLES) $(BOATHOUSE)/room.blend --python Art/Boathouse/bake.py -- 48
	$(PYTHON) Art/Boathouse/light.py
	mkdir -p "$(BOATHOUSE_OUTPUT)"
	cp $(BOATHOUSE)/Boathouse* "$(BOATHOUSE_OUTPUT)/"

cliffs:
	$(PYTHON) -I Art/Shore/cliffs.py
	$(PYTHON) Art/Shore/nooks.py

bank:
	$(PYTHON) Art/Forest/scans.py
	$(PYTHON) Art/Forest/bank.py
	$(PYTHON) Art/Forest/overhangs.py
	$(PYTHON) Art/Forest/mixture.py
	$(MAKE) gardens

# What grows between the houses of Iseltwald. bank.py starts Leaves.json and Plants.bin without it, so this follows it.
gardens:
	$(PYTHON) Art/Gardens/leaf_maps.py
	$(PYTHON) Art/Gardens/plants.py
	$(PYTHON) Art/Gardens/place.py

forest:
	$(PYTHON) Art/Forest/scans.py
	$(PYTHON) Art/Forest/leaves.py
	$(PYTHON) Art/Forest/grow.py

assets:
	mkdir -p Assets/Models
	$(PYTHON) Art/Lake/fetch.py
	$(PYTHON) Art/Lake/survey.py
	$(PYTHON) Art/FarShore/fetch.py
	$(PYTHON) Art/FarShore/houses.py
	$(PYTHON) Art/FarShore/bake.py
	$(PYTHON) Art/FarShore/meadows.py
	$(PYTHON) Art/Structures/surveyed.py
	$(PYTHON) Art/Lake/bake.py
	$(PYTHON) Art/FarShore/horizon.py
	$(PYTHON) Art/Lake/falls.py
	$(MAKE) cliffs
	xcrun TextureConverter --compression_format=ASTC6x6 --compression_quality=Normal --compressor=ISPC \
		--gamma_in=sRGB --gamma_out=sRGB --output=Assets/Lake/Basin.ktx Assets/Lake/Basin.png
	$(PYTHON) Art/Materials/ground.py
	$(BLENDER) --python Art/Shore/extract.py
	$(PYTHON) Art/Shore/stock.py
	$(PYTHON) Art/Shore/limestone.py
	$(PYTHON) Art/Shore/herbs.py
	$(PYTHON) Art/Shore/ferns.py
	$(PYTHON) Art/Shore/margin.py
	$(PYTHON) Art/Shore/masonry.py
	$(PYTHON) Art/Shore/water.py
	$(PYTHON) Art/Structures/skins.py
	$(PYTHON) Art/Structures/build.py
	$(PYTHON) Art/Gardens/lidar.py
	$(PYTHON) Art/Structures/village.py
	$(PYTHON) Art/Structures/pylons.py
	$(MAKE) forest
	$(MAKE) wildlife
	$(PYTHON) Art/Sound/clips.py
	$(PYTHON) Art/Sound/score.py
	$(PYTHON) Art/Sound/bars.py
	$(PYTHON) Art/Models/skins.py $(KAYAK_SOURCES)/assets/kayak/textures T_Kayak_
	$(PYTHON) Art/Models/skins.py $(KAYAK_SOURCES)/assets/paddle/exports T_Paddle_
	$(BLENDER) $(KAYAK_SOURCES)/assets/kayak/blender/Kayak.blend $(EXPORT) kayak 0 Assets/Models/Kayak.model
	$(BLENDER) $(KAYAK_SOURCES)/assets/kayak/blender/Kayak.blend $(EXPORT) kayak 1 Assets/Models/KayakFar.model
	$(BLENDER) $(KAYAK_SOURCES)/assets/paddle/blender/Paddle.blend $(EXPORT) paddle 0 Assets/Models/Paddle.model
	$(BLENDER) $(KAYAK_SOURCES)/assets/paddle/blender/Paddle.blend $(EXPORT) paddle 1 Assets/Models/PaddleFar.model
	$(BLENDER) $(KAYAK_SOURCES)/assets/kayak/blender/Kayak.blend --python Art/Models/export_proxy.py -- \
		Assets/Models/Kayak.hull
	$(MAKE) waterfront boathouse paddler people

wildlife:
	$(PYTHON) Art/Wildlife/build_birds.py
	$(PYTHON) Art/Wildlife/outlines.py
	$(PYTHON) Art/Wildlife/fish.py
	$(PYTHON) Art/Wildlife/grazers.py
	$(PYTHON) Art/Wildlife/insects.py

# Jetties, boathouses, boats and the steamer, then the forest around all that is built and the shore
# plants in its shade. Reads the baked lake.
waterfront:
	mkdir -p Assets/Models Assets/Skins
	$(PYTHON) Art/Waterfront/fetch.py
	$(PYTHON) Art/Waterfront/bake_skins.py
	$(PYTHON) Art/Models/skins.py $(KAYAK_SOURCES)/assets/boats/textures T_Boats_ 2048
	$(PYTHON) Art/Models/skins.py $(KAYAK_SOURCES)/assets/gear/textures T_Gear_
	$(BLENDER) $(KAYAK_SOURCES)/assets/boats/blender/RowingBoats.blend --python Art/Waterfront/export_craft.py
	$(PYTHON) Art/Gear/chart.py
	$(BLENDER) $(KAYAK_SOURCES)/assets/gear/blender/DeckStates.blend --python Art/Gear/export.py
	$(PYTHON) Art/Gear/build.py
	$(PYTHON) Art/Waterfront/build.py
	$(PYTHON) Art/Waterfront/place.py
	$(MAKE) woodland
	$(MAKE) pack-models

woodland:
	$(PYTHON) Art/Forest/plant.py
	$(PYTHON) Art/Forest/shade.py
	$(PYTHON) Art/Shore/scatter.py
	$(MAKE) bank woodlight

# The sky that the woods by the shore leave open, place by place. After everything is planted.
woodlight:
	$(PYTHON) Art/Light/woodlight.py

pack-models:
	$(PYTHON) Art/Structures/pack.py

# The person in the kayak: body, clothes, then the maps.
paddler:
	mkdir -p $(PADDLER) Assets/Models Assets/Skins
	$(BLENDER) $(BODY_MESHES) --python Art/Paddler/extract.py -- body $(PADDLER)
	$(BLENDER) $(KAYAK_SOURCES)/assets/kayak/blender/Kayak.blend --python Art/Paddler/extract.py -- kayak $(PADDLER)
	$(PYTHON) Art/Models/hull_field.py $(PADDLER)/kayak.npz Assets/Models/Kayak.field
	$(PYTHON) Art/Paddler/body.py $(PADDLER)
	for top in shirt jacket; do $(PYTHON) Art/Paddler/tailor.py $(PADDLER) $$top || exit 1; \
	  for run in 0 1 2; do $(BLENDER) --python Art/Paddler/drape.py -- $(PADDLER) $$top $$run || exit 1; done; done
	$(PYTHON) Art/Paddler/assemble.py $(PADDLER)
	$(PYTHON) Art/Paddler/lena.py
	$(PYTHON) Art/Paddler/cloth_maps.py
	$(PYTHON) Art/Paddler/hand_maps.py $(PADDLER)
	$(PYTHON) Art/Paddler/face_maps.py $(PADDLER)

# The people around the lake, and where they stand. Reads the waterfront and the kayak that `paddler` extracts.
people:
	mkdir -p $(PEOPLE) Assets/Models Assets/People
	$(BLENDER) $(BODY_MESHES) --python Art/People/extract.py -- $(PEOPLE)
	$(PYTHON) Art/People/build.py $(PEOPLE)
	$(PYTHON) Art/People/place.py

icon:
	$(PYTHON) Art/Icon/draw.py App/AppIcon.icon/Assets/Picture.png
