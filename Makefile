MAKEFLAGS += --jobs=8
OUT := build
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
SHADERS := $(shell find Shaders -name '*.metal' | sort)
HEADERS := $(shell find Shaders -name '*.h' | sort)
SHADER_FOLDERS := $(sort $(dir $(SHADERS) $(HEADERS)))
AIR := $(patsubst %.metal,$(OUT)/%.air,$(notdir $(SHADERS)))
vpath %.metal $(SHADER_FOLDERS)
TESTS := $(wildcard Tests/*.swift)
# The menus are tried without a window. Startup.swift has the program's own way in.
TRIED := $(GAME) $(filter-out App/Startup.swift,$(APP))
SWIFT_DIRS := App Game Tests Engine/Sources Engine/Package.swift
# Fonts, place names, the guided day and the credits.
RESOURCES := $(shell find App/Resources -type f ! -name '.DS_Store')
# Drawn in layers with Icon Composer. macOS makes the dark, clear and tinted looks from them.
ICON := $(OUT)/icon/Assets.car
# Bakes the game loads. The rest of Assets is source material for them.
BAKES := $(shell find Assets -type f ! -name 'Basin.png' ! -name '.DS_Store' 2>/dev/null)

# A fast build for daily work: only what changed is compiled, and the assets are linked instead of copied.
DEV := $(OUT)/Dev.app/Contents

VERSION = $(shell plutil -extract CFBundleShortVersionString raw App/Info.plist)

.PHONY: dev app disk run engine format lint test check clean
dev: $(DEV)/MacOS/Alpenglow $(OUT)/Alpenglow.metallib $(ICON)
	@mkdir -p $(DEV)/Resources
	@cp App/Info.plist $(DEV)/
	@ln -sfn $(CURDIR)/Assets $(CURDIR)/App/Resources/* $(CURDIR)/$(OUT)/Alpenglow.metallib \
		$(CURDIR)/$(OUT)/icon/* $(DEV)/Resources/

app: Alpenglow.app/Contents/_CodeSignature/CodeResources

# Swap the signed bundle in one step, so a running game keeps its own code pages.
Alpenglow.app/Contents/_CodeSignature/CodeResources: $(OUT)/Alpenglow $(OUT)/Alpenglow.metallib $(ICON) App/Info.plist $(BAKES) $(RESOURCES) Makefile
	rm -rf $(STAGED)
	mkdir -p $(BUNDLE)/MacOS $(BUNDLE)/Resources
	cp App/Info.plist $(BUNDLE)/
	cp $(OUT)/Alpenglow $(BUNDLE)/MacOS/
	cp $(OUT)/Alpenglow.metallib $(BUNDLE)/Resources/
	cp -R App/Resources/ $(OUT)/icon/ $(BUNDLE)/Resources/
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

$(OUT)/%.air: %.metal | $(OUT)
	xcrun metal -c $(SHADER_FOLDERS:%=-I %) -Wall -Werror -mmacosx-version-min=15.0 -MMD -MP -MF $(OUT)/$*.d $< -o $@
-include $(wildcard $(OUT)/*.d)
# Without a list of its headers, a shader waits for all of them.
$(filter-out $(patsubst %.d,%.air,$(wildcard $(OUT)/*.d)),$(AIR)): $(HEADERS)

$(OUT)/Alpenglow.metallib: $(AIR)
	xcrun metallib $^ -o $@

$(ICON): $(shell find App/AppIcon.icon -type f ! -name '.DS_Store')
	mkdir -p $(dir $@)
	xcrun actool App/AppIcon.icon --compile $(dir $@) --app-icon AppIcon --platform macosx --target-device mac \
		--minimum-deployment-target 15.0 --output-partial-info-plist $(OUT)/icon.plist > /dev/null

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

# The file people download: a disk with the game and a way to the Applications folder. uv fetches dmgbuild.
disk: app
	rm -f $(OUT)/Alpenglow-$(VERSION).dmg
	uvx dmgbuild@1.6.5 -s App/Disk/layout.py -D app=Alpenglow.app Alpenglow $(OUT)/Alpenglow-$(VERSION).dmg
	cd $(OUT) && shasum -a 256 Alpenglow-$(VERSION).dmg | tee Alpenglow-$(VERSION).dmg.sha256

run: app
	open Alpenglow.app

format:
	xcrun swift-format format --in-place -r $(SWIFT_DIRS)
	xcrun clang-format -i $(SHADERS) $(HEADERS)

lint: $(ENGINE)/libEngine.a
	plutil -lint App/Info.plist App/Resources/PrivacyInfo.xcprivacy
	xcrun swift-format lint --strict -r $(SWIFT_DIRS)
	xcrun clang-format --Werror --dry-run $(SHADERS) $(HEADERS)
	$(SWIFT) -typecheck $(MODULES) $(GAME) $(APP)

# All trials side by side, or a few: make test ONLY="kayak shore"
TRIALS := menu settings input strokes keys trip journal cameras kayak outfit world handling capsizes shore wildlife events steering
test: $(addprefix trial-,$(or $(ONLY),$(TRIALS)))
trial-%: $(OUT)/Tests
	@$(OUT)/Tests $*

check: lint test app

# Only what this file builds. Assets/ and the downloads in work/ stay.
clean:
	rm -rf $(OUT)

# Everything that makes Assets/ has rules of its own.
include Art/assets.mk
