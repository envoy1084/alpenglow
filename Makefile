MAKEFLAGS += --jobs=8
OUT := research/scratchpad/build
STAGED := $(OUT)/Alpenglow.app
BUNDLE := $(STAGED)/Contents
SWIFT := xcrun swiftc -swift-version 5 -target arm64-apple-macos15.0 -warnings-as-errors
RELEASE := -O -whole-module-optimization
GAME := $(shell find Game -name '*.swift' | sort)
APP := $(shell find App -name '*.swift' | sort)
ENGINE := $(OUT)/engine/release
ENGINE_SOURCES := Engine/Package.swift $(shell find Engine/Sources -name '*.swift' | sort)
MODULES = -I $(or $(wildcard $(ENGINE)/Modules),$(ENGINE))
LINK = $(MODULES) -L $(ENGINE) -lEngine
SHADERS := $(wildcard Shaders/*.metal)
HEADERS := $(wildcard Shaders/*.h)
AIR := $(patsubst Shaders/%.metal,$(OUT)/%.air,$(SHADERS))
TESTS := $(wildcard Tests/*.swift)
# The menus are tried without a window. Startup.swift has the program's own way in.
TRIED := $(GAME) $(filter-out App/Startup.swift,$(APP))
SWIFT_DIRS := App Game Tests Engine/Sources Engine/Package.swift
# Fonts, place names, the guided day and the credits.
RESOURCES := $(shell find App/Resources -type f ! -name '.DS_Store')
# Bakes the game loads. The rest of Assets is source material for them.
BAKES := $(shell find Assets -type f ! -name 'Basin.png' ! -name '.DS_Store' 2>/dev/null)

# A fast build for daily work: only what changed is compiled, and the assets are linked instead of copied.
DEV := $(OUT)/Dev.app/Contents

.PHONY: dev app run engine format lint test check assets cliffs forest woodland bank gardens woodlight waterfront boathouse pack-models paddler people wildlife
dev: $(DEV)/MacOS/Alpenglow $(OUT)/Alpenglow.metallib
	@mkdir -p $(DEV)/Resources
	@cp App/Info.plist $(DEV)/
	@ln -sfn $(CURDIR)/Assets $(CURDIR)/App/Resources/* $(CURDIR)/$(OUT)/Alpenglow.metallib $(DEV)/Resources/

app: Alpenglow.app/Contents/_CodeSignature/CodeResources

# Swap the signed bundle in one step, so a running game keeps its own code pages.
Alpenglow.app/Contents/_CodeSignature/CodeResources: $(OUT)/Alpenglow $(OUT)/Alpenglow.metallib App/Info.plist $(BAKES) $(RESOURCES) Makefile
	rm -rf $(STAGED)
	mkdir -p $(BUNDLE)/MacOS $(BUNDLE)/Resources
	cp App/Info.plist $(BUNDLE)/
	cp $(OUT)/Alpenglow $(BUNDLE)/MacOS/
	cp $(OUT)/Alpenglow.metallib $(BUNDLE)/Resources/
	cp -R App/Resources/ $(BUNDLE)/Resources/
	cp -cR Assets $(BUNDLE)/Resources/
	# Structures sample the source photograph during the bake. The renderer only loads Basin.ktx.
	rm -f $(BUNDLE)/Resources/Assets/Lake/Basin.png
	codesign --force --sign - $(STAGED)
	if test -d Alpenglow.app; then \
		xcrun swift -e 'import Darwin; if renamex_np("$(STAGED)", "Alpenglow.app", UInt32(RENAME_SWAP)) != 0 { perror("Alpenglow.app"); exit(1) }'; \
	else mv $(STAGED) Alpenglow.app; fi
	rm -rf $(STAGED)

$(OUT):
	mkdir -p $@

$(OUT)/%.air: Shaders/%.metal | $(OUT)
	xcrun metal -c -Wall -Werror -mmacosx-version-min=15.0 -MMD -MP -MF $(OUT)/$*.d $< -o $@
-include $(wildcard $(OUT)/*.d)
# Without a list of its headers, a shader waits for all of them.
$(filter-out $(patsubst %.d,%.air,$(wildcard $(OUT)/*.d)),$(AIR)): $(HEADERS)

$(OUT)/Alpenglow.metallib: $(AIR)
	xcrun metallib $^ -o $@

engine: $(ENGINE)/libEngine.a

$(ENGINE)/libEngine.a: $(ENGINE_SOURCES) | $(OUT)
	xcrun swift build --package-path Engine --scratch-path "$(CURDIR)/$(OUT)/engine" -c release -Xswiftc -warnings-as-errors --product Engine

$(OUT)/Alpenglow: $(APP) $(GAME) $(ENGINE)/libEngine.a | $(OUT)
	$(SWIFT) $(RELEASE) $(LINK) $(APP) $(GAME) -o $@

# Compiles the changed files of $(2) alone, optimised, and keeps their objects in $(1).
define incremental
	@mkdir -p $(1) $(dir $@)
	@{ printf '{"":{"swift-dependencies":"$(1)/all.swiftdeps"}'; for f in $(2); do o=$(1)/$$(echo $${f%.swift} | tr / _); \
		printf ',"%s":{"object":"%s.o","swift-dependencies":"%s.swiftdeps"}' $$f $$o $$o; done; printf '}'; } > $(1)/map.json
	$(SWIFT) -O -incremental -j 8 -module-name Alpenglow -output-file-map $(1)/map.json $(LINK) $(2) -o $@
endef

$(DEV)/MacOS/Alpenglow: $(APP) $(GAME) $(ENGINE)/libEngine.a | $(OUT)
	$(call incremental,$(OUT)/objects,$(APP) $(GAME))

$(OUT)/Tests: $(TRIED) $(TESTS) $(ENGINE)/libEngine.a | $(OUT)
	$(call incremental,$(OUT)/trials,$(TRIED) $(TESTS))

run: app
	open Alpenglow.app

format:
	xcrun swift-format format --in-place -r $(SWIFT_DIRS)
	xcrun clang-format -i $(SHADERS) $(HEADERS)

lint: $(ENGINE)/libEngine.a
	plutil -lint App/Info.plist
	xcrun swift-format lint --strict -r $(SWIFT_DIRS)
	xcrun clang-format --Werror --dry-run $(SHADERS) $(HEADERS)
	$(SWIFT) -typecheck $(MODULES) $(GAME) $(APP)

# All trials side by side, or a few: make test ONLY="kayak shore"
TRIALS := menu settings input strokes keys trip journal cameras kayak outfit world handling capsizes shore wildlife events steering
test: $(addprefix trial-,$(or $(ONLY),$(TRIALS)))
trial-%: $(OUT)/Tests
	@$(OUT)/Tests $*

check: lint test app

# Rebuild everything in Assets from its sources. Needs Blender, about 6 GB of disk for the surveys, and:
#   ffmpeg         on the PATH, for the sounds
#   PYTHON         Python 3.12 (3.15 has no wheel of scikit-image) with numpy, scipy, pillow, rasterio,
#                  shapely, matplotlib, scikit-image, xatlas, fast-simplification and embreex
#   KAYAK_SOURCES  the kayak and paddle project
#   KAYAK_ASSETS   the material library
#   BODY_MESHES    human_base_meshes_bundle.blend, from the zip named in Art/Paddler/SOURCES.md
#   ICT_FACE       FaceXModel of ICT-FaceKit, and MAKEHUMAN, a folder with MakeHuman's base mesh and skins.
#                  Art/Paddler/SOURCES.md says where both come from
PYTHON ?= research/scratchpad/venv/bin/python
KAYAK_SOURCES ?= $(HOME)/Projects/kayak-ue5
KAYAK_ASSETS ?= $(HOME)/Projects/kayak-assets
BODY_MESHES ?= research/scratchpad/paddler/human_base_meshes_bundle.blend
PADDLER := research/scratchpad/paddler
PEOPLE := research/scratchpad/people
ICT_FACE ?= research/scratchpad/human/ict/FaceXModel
MAKEHUMAN ?= research/scratchpad/human/mh
export KAYAK_ASSETS ICT_FACE MAKEHUMAN
BLENDER := blender -b --disable-autoexec --python-exit-code 1
EXPORT := --python Art/Models/export_model.py --

BOATHOUSE := research/scratchpad/boathouse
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
