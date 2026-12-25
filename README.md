# Alpenglow

A kayaking game for the Mac, set on the south shore of Lake Brienz between Bönigen, Iseltwald and the Giessbach falls. It runs on its own engine, written in Swift and Metal.

The mountains, the lake bed, the woods and the houses stand where swisstopo's surveys put them. One unit is one metre.

## Build and run

You need macOS 15 or later on Apple silicon, and Xcode with the Metal toolchain.

```sh
make run                 # build and open the game
make dev                 # rebuild only what changed, in seconds, into research/scratchpad/build/Dev.app
make test ONLY="shore"   # one trial; without ONLY, all of them side by side
make check               # lint, tests and a signed build, before a release
```

`make dev` links to `Assets/`, so new assets need no build. `Dev.app/Contents/MacOS/Alpenglow --captures list.txt` loads the game once and draws every picture the list asks for. See `App/Capture/Capture.swift`.

`Assets/` is not in the repository. `make assets` rebuilds it from the surveys and the sources named in the Makefile. It needs Blender and ffmpeg on the PATH, Xcode's TextureConverter, several GB of downloads and Python 3.12 with these packages:

```sh
python3.12 -m venv research/scratchpad/venv
research/scratchpad/venv/bin/pip install numpy scipy pillow rasterio shapely matplotlib scikit-image xatlas fast-simplification embreex
```

The Makefile also reads three folders and a Blender file. Use `make waterfront`, `make paddler`, `make people` or `make wildlife` to rebuild one part.

Run `make boathouse` to rebuild the room with Blender 5.3 and Cycles on Metal. It downloads the Poly Haven sources listed in the credits. The contour grid in `Art/Boathouse/Contour.png` records the swisstopo survey at 10 m intervals. The wall prints in `Journal.jpg` come from the game. The room shares the boat's gear textures from `make waterfront`.

Use `--room main`, `table`, `boat`, `wall`, `doors`, `set`, `seat` or `bench` in a capture. Add `--doors 0.5` for half-open doors or `--lamps table=1,boat=0.3` to set the lamps. Unlisted lamps stay off. The table view follows the sun at the chosen hour.

Wildlife models come from `Art/Wildlife/`. The renderer loads the close meshes as the camera approaches. Birds also have a rigged silhouette beyond 60 m. Use `--watch goosander --from -2,0.45,-0.6` in a capture to follow a family near the launch in early summer.

## Play

| Keys | Action |
| --- | --- |
| W, S | Paddle forward, paddle back |
| A, D | Turn |
| Q, E | Lean |
| Z, C | Draw the boat sideways |
| F, G | Stern rudder, bow rudder |
| Space, 1, 3 | Brace, brace left, brace right |
| Shift | Paddle hard |
| T | Hold to roll up after a capsize |
| B | Leave the boat |
| X | Skeg |
| Arrows or mouse, Tab | Look around, look ahead |
| Y | Hold to glance down at the deck |
| V, P, H | Camera, photo mode, readouts |
| R | Hold to start again |

The boat is yours to dress: under Your boat, gear comes off and goes on, with its weight and its wind. Hull, deck and clothes take new colours, and there are three kinds of paddle.

The bow stays where you point it. Steering help in the settings goes from Off, a bare kayak in the wind, to Firm.

Every key can be changed in the settings. With a controller, the right trigger paddles, the left trigger backs up and the left stick steers. The page Controls in the game lists the rest, and the paddler shows every stroke there.

## Pictures and films without a window

```sh
Alpenglow.app/Contents/MacOS/Alpenglow --capture shot.png --view 0 --drive 1 --after 6 --hour 17 --weather fair
Alpenglow.app/Contents/MacOS/Alpenglow --capture film.mp4 --view 0 --drive 1 --hour 6
Alpenglow.app/Contents/MacOS/Alpenglow --sound clip.wav --seconds 20
```

`--playthrough beginner`, `expert` or `pad` plays the whole guided day from the menu to the boathouse without a window, through the real keys or buttons, and prints how it went. `--pictures folder` keeps a picture of every minute.

`--eye x,y,z --look x,y,z --fov degrees` puts the camera anywhere. The weather is `clear`, `fair`, `breezy`, `mist`, `overcast` or `rain`. Each picture also prints its GPU time.

## Layout

| Folder | Holds |
| --- | --- |
| `Engine/` | Window, keys, GPU passes, rigid bodies and maths |
| `Game/` | Kayak physics, paddler, people, world, renderer and sound |
| `App/` | The app: screens, settings, input and capture |
| `Shaders/` | Metal shaders |
| `Art/` | Scripts that build everything in `Assets/` |
| `Tests/` | Physics and world tests |

## Sources

The folders in `Art/` name their sources and licences in `SOURCES.md`, `CREDITS.md` or the header of the script that fetches them. The game shows them under Credits. Survey data © swisstopo.
