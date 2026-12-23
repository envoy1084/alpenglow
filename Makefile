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
SWIFT_DIRS := App Game Tests Engine/Sources Engine/Package.swift
# Fonts, place names, the tour and the credits.
RESOURCES := $(shell find App/Resources -type f ! -name '.DS_Store')
# Bakes the game loads. The rest of Assets is source material for them.
BAKES := $(shell find Assets -type f ! -name 'Basin.png' ! -name '.DS_Store' 2>/dev/null)

.PHONY: app run engine format lint test check
app: Alpenglow.app/Contents/_CodeSignature/CodeResources

# Swap the signed bundle in one step, so a running game keeps its own code pages.
Alpenglow.app/Contents/_CodeSignature/CodeResources: $(OUT)/Alpenglow $(OUT)/Alpenglow.metallib App/Info.plist $(BAKES) $(RESOURCES) Makefile
	rm -rf $(STAGED)
	mkdir -p $(BUNDLE)/MacOS $(BUNDLE)/Resources
	cp App/Info.plist $(BUNDLE)/
	cp $(OUT)/Alpenglow $(BUNDLE)/MacOS/
	cp $(OUT)/Alpenglow.metallib $(BUNDLE)/Resources/
	cp -R App/Resources/ $(BUNDLE)/Resources/
	for f in $(BAKES); do mkdir -p "$(BUNDLE)/Resources/$$(dirname $$f)" && cp -c "$$f" "$(BUNDLE)/Resources/$$f" || exit 1; done
	codesign --force --sign - $(STAGED)
	codesign --verify --strict $(STAGED)
	if test -d Alpenglow.app; then \
		xcrun swift -e 'import Darwin; if renamex_np("$(STAGED)", "Alpenglow.app", UInt32(RENAME_SWAP)) != 0 { perror("Alpenglow.app"); exit(1) }'; \
	else mv $(STAGED) Alpenglow.app; fi
	rm -rf $(STAGED)

$(OUT):
	mkdir -p $@

$(OUT)/%.air: Shaders/%.metal $(HEADERS) | $(OUT)
	xcrun metal -c -Wall -Werror -mmacosx-version-min=15.0 $< -o $@

$(OUT)/Alpenglow.metallib: $(AIR)
	xcrun metallib $^ -o $@

engine: $(ENGINE)/libEngine.a

$(ENGINE)/libEngine.a: $(ENGINE_SOURCES) | $(OUT)
	xcrun swift build --package-path Engine --scratch-path "$(CURDIR)/$(OUT)/engine" -c release -Xswiftc -warnings-as-errors --product Engine

$(OUT)/Alpenglow: $(APP) $(GAME) $(ENGINE)/libEngine.a | $(OUT)
	$(SWIFT) $(RELEASE) $(LINK) $(APP) $(GAME) -o $@

$(OUT)/Tests: $(GAME) $(TESTS) $(ENGINE)/libEngine.a | $(OUT)
	$(SWIFT) $(RELEASE) $(LINK) $(GAME) $(TESTS) -o $@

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

test: $(OUT)/Tests
	$(OUT)/Tests

check: lint test app
