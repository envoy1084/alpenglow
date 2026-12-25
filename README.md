<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>
<h1 align="center">Alpenglow</h1>
<p align="center">A quiet kayaking game for the Mac, on a real Swiss lake.</p>

![Following Lena along the shore of Lake Brienz just after sunrise](docs/images/sunrise.jpg)

You sit in a sea kayak on Lake Brienz, between Bönigen, Iseltwald and the Giessbach falls. Paddle a whole day with Lena, who knows the lake and its stories. Or pick a place, an hour and the weather, and go alone.

The mountains, the lake bed, the woods and the houses stand where the Swiss survey measured them. The game runs on its own engine, written in Swift and Metal for this lake.

| | |
| --- | --- |
| ![Mist on the lake at first light](docs/images/mist.jpg) | ![Lena in her yellow kayak](docs/images/paddler.jpg) |
| ![The shore of Iseltwald from the boat](docs/images/iseltwald.jpg) | ![Clear water over the stones of a wooded bank](docs/images/shore.jpg) |
| ![The boathouse, where the game begins](docs/images/boathouse.jpg) | ![A carved relief of the lake, to choose where to start](docs/images/chart.jpg) |
| ![Packing the deck of the kayak](docs/images/boat.jpg) | ![Pictures from past trips on the boathouse wall](docs/images/journal.jpg) |

## What is in it

- **A real place.** Terrain, lake bed, trees and buildings come from swisstopo's open survey data. One unit is one metre.
- **A boat that behaves like one.** The hull floats, heels, drifts in the wind and turns on its edge. Every stroke pushes real water. You can capsize, roll up, or swim and climb back in.
- **A paddler who moves like one.** The strokes follow how people paddle: the turn of the trunk, the catch, the exit, the hands.
- **A guided day and a short lesson.** Lena speaks, waits for you, and points out what swims and flies by.
- **Weather, seasons and hours.** From mist at dawn to rain in October, with the sun where it stands on that day.
- **Your boat, your way.** What you pack changes its weight and how it takes the wind.
- **Made to suit you.** Every key can change. There are subtitles, sounds in words, one-handed layouts, stronger contrast, colour filters and less movement.

It has no ads, accounts, purchases or tracking. It never connects to the internet. See [privacy](docs/privacy.md).

## Download

You need a Mac with Apple silicon, macOS 15 or later, 16 GB of memory and 5 GB of free disk space.

**[Download Alpenglow 1.0.0](https://cdn.envoy1084.xyz/alpenglow/Alpenglow-1.0.0.dmg)** (3.2 GB), or get it from [alpenglow.envoy1084.xyz](https://alpenglow.envoy1084.xyz).

Apple has not checked the app, so macOS stops it the first time:

1. Open the disk image and drag Alpenglow to Applications.
2. Open it. macOS says it cannot check the app. Choose Done.
3. Open System Settings, then Privacy & Security. Scroll down and choose Open Anyway.

## Controls

| Keys | Action |
| --- | --- |
| W, S | Paddle forward, paddle back |
| A, D | Turn |
| Shift | Paddle hard |
| Q, E | Lean |
| Z, C | Draw the boat sideways |
| F, G | Stern rudder, bow rudder |
| Space, 1, 3 | Brace, brace left, brace right |
| T | Hold to roll up after a capsize |
| B | Leave the boat |
| X | Skeg |
| Arrows or mouse, Tab | Look around, look ahead |
| Y | Hold to glance down at the deck |
| V, P, H | Camera, photo mode, readouts |
| R | Hold to start again |

A controller works too: the right trigger paddles, the left trigger backs up and the left stick steers. The game lists the rest under Controls.

## Build it yourself

You need Xcode with the Metal toolchain. The models, textures and sounds are 4.5 GB, so they are not in this repository. Take them from the downloaded game:

```sh
git clone https://github.com/envoy1084/alpenglow.git && cd alpenglow
cp -cR /Applications/Alpenglow.app/Contents/Resources/Assets .
make run
```

`make dev` builds only what changed, in seconds. [Development](docs/development.md) covers the tests, pictures without a window, and how the assets are made.

## Where things are

| Folder | Holds |
| --- | --- |
| [`App/`](App) | The app: menus, settings, input, trips, saves and capture |
| [`Game/`](Game) | The kayak, the paddler, people, the world, rendering and sound |
| [`Engine/`](Engine) | The window, keys, GPU passes, rigid bodies and maths, as a Swift package |
| [`Shaders/`](Shaders) | Metal shaders, in the same folders as `Game/Rendering/` |
| [`Art/`](Art) | The Python and Blender scripts that make the assets |
| [`Tests/`](Tests) | Trials of the physics, the world and the menus |
| [`docs/`](docs) | Development, privacy and the store texts |

## Credits

Survey data © swisstopo. Many rocks, barks and materials are CC0 scans from [Poly Haven](https://polyhaven.com). Bird calls come from iNaturalist and Freesound. The full list is in the game under Credits and in [`Credits.json`](App/Resources/Data/Credits.json).

Alpenglow is a personal project and is not for sale. Lena and the paddler are invented people.
