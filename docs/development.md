# Development

You need macOS 15 or later on Apple silicon, and Xcode with the Metal toolchain. `Assets/` must be in place, see the [README](../README.md#build-it-yourself).

## Everyday commands

```sh
make dev                 # rebuild only what changed into build/Dev.app
make run                 # build Alpenglow.app and open it
make test ONLY="shore"   # one trial; without ONLY, all of them side by side
make lint                # formatting, property lists and types
make format              # format Swift and Metal
make check               # lint, tests and a signed build
make disk                # build/Alpenglow-<version>.dmg, the file people download (needs uv)
make clean               # remove build/
```

`Dev.app` links to `Assets/`, so new assets need no build. `build/` holds everything the Makefile compiles. `work/` holds the downloads and half-finished files of the art scripts. Git ignores both.

All Swift files are one module. Their names must be unique, whatever folder they are in.

## Pictures, films and sound without a window

```sh
Alpenglow=build/Dev.app/Contents/MacOS/Alpenglow
$Alpenglow --capture shot.png --view 0 --drive 1 --after 6 --hour 17 --weather fair
$Alpenglow --capture film.mp4 --view 0 --drive 1 --hour 6
$Alpenglow --captures list.txt
$Alpenglow --sound clip.wav --seconds 20
```

`--captures` loads the game once and draws every picture the list asks for. [Capture.swift](../App/Capture/Capture.swift) describes the options. Each picture also prints its GPU time.

- `--keys` moves the camera of a film along a path, and `--land` ends it in the seat. See [CameraTravel.swift](../App/Capture/CameraTravel.swift).
- `--until 23.5` lets the hours pass to that one while a film records.
- `--eye x,y,z --look x,y,z --fov degrees` puts the camera anywhere.
- `--weather` is `clear`, `fair`, `breezy`, `mist`, `overcast` or `rain`.
- `--room main`, `table`, `boat`, `wall`, `doors`, `set`, `seat` or `bench` draws the boathouse. `--doors 0.5` opens the doors half way. `--lamps table=1,boat=0.3` sets the lamps. Lamps that are not listed stay off.
- `--watch goosander --from -2,0.45,-0.6` follows an animal.
- `--playthrough beginner`, `expert` or `pad` plays the guided day from the menu to the boathouse through the real keys or buttons, and prints how it went. `--pictures folder` keeps a picture of every minute.

## Making the assets

The scripts in `Art/` make everything in `Assets/`. The rules are in [assets.mk](../Art/assets.mk). `make assets` runs them all.

They need Blender 5.3 and ffmpeg on the PATH, Xcode's TextureConverter, about 6 GB for the surveys, and Python 3.12:

```sh
python3.12 -m venv work/venv
work/venv/bin/pip install numpy scipy pillow rasterio shapely matplotlib scikit-image xatlas fast-simplification embreex
```

The kayak, the paddle, the gear and some rock scans start from Blender files of the author that are not public, so `make assets` cannot finish without them. `KAYAK_SOURCES` and `KAYAK_ASSETS` name their folders.

These rules rebuild one part: `make cliffs`, `forest`, `woodland`, `bank`, `gardens`, `woodlight`, `waterfront`, `boathouse`, `paddler`, `people`, `wildlife` and `icon`.

Each folder in `Art/` names its sources and licences in `SOURCES.md`, `CREDITS.md` or the header of the script that fetches them.
