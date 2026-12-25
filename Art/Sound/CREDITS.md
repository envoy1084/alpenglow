# Sound sources

The golden eagle recording is CC BY. All other recordings are CC0 or public domain. `sources.py` fetches each file. Anything not listed is modelled in `clips.py` or in `Game/Sound`: bubbles, splashes, wind, bells, whistle, knocks, scrape, breath, cloth and the boathouse sounds. The music is original (`pieces.py`, `hours.py`).

Run `research/scratchpad/venv/bin/python Art/Sound/clips.py strokes boathouse` to rebuild the blade and room clips. The departure uses the first two attacks of the existing Discover clip.

## Paddle

The 16 blade contacts use the public preview of [Kayaking on the Chattahoochie after dark](https://freesound.org/s/155853/) by britelife, CC0.

Everything after the contact is made with the ElevenLabs sound effects model (v3, 25 December 2026): the pulls, the eddies, the flat slaps, the drops, and the water at the bow. Wind in needles, leaves, breeze, ridge and lapping come from its library. Neither can be fetched by a script. Both lie in `research/scratchpad/sources/elevenlabs`. Rebuild with `clips.py weather paddling`.

## Lena

Her voice is made on this Mac with Fish Audio S2 Pro from a recording of the game's maker, who gave it for this use. The recording and the raw takes stay out of the repository. `voice.py <folder of takes>` cuts and levels them into `Assets/Sound/Voice` and sets how long each line stands in `Trip.json` and `Lesson.json`. The model's licence allows personal and research use; selling the game needs a licence from Fish Audio.

## The valley

Run `research/scratchpad/venv/bin/python Art/Sound/clips.py valley` to rebuild these clips. The bake cuts, filters and normalizes the original recordings. The game changes speed and level with distance and movement.

The swan uses a wing recording. The pebbles are foley. Rain on plastic and canvas stands in for the deck and cap. The lantern bell is a small bell from the Fribourg funicular. The steamer uses a modelled steam whistle. It is not a recording of the Lötschberg.

| Clip | Author | Licence | Source |
| --- | --- | --- | --- |
| Cormorant | jeremybarker | CC0 | https://www.inaturalist.org/observations/108097119 |
| Chough | sastreo | CC0 | https://www.inaturalist.org/observations/122634474 |
| Gull | icemuon | CC0 | https://www.inaturalist.org/observations/272715678 |
| Goosander | jeremybarker | CC0 | https://www.inaturalist.org/observations/107690914 |
| Tufted | crazycootlady | CC0 | https://www.inaturalist.org/observations/272814647 |
| CragMartin | margherita_bg | CC0 | https://www.inaturalist.org/observations/218612206 |
| AlpineSwift | margherita_bg | CC0 | https://www.inaturalist.org/observations/290266805 |
| Swallow | david_hurtado | CC0 | https://www.inaturalist.org/observations/161406508 |
| GoldenEagle | robin robinson | [CC BY](https://creativecommons.org/licenses/by/4.0/) | https://www.inaturalist.org/observations/269339316 |
| Heron | ellyne | CC0 | https://www.inaturalist.org/observations/356208685 |
| Kingfisher | norrland | CC0 | https://www.inaturalist.org/observations/187015100 |
| Wings | Rickplayer | CC0 | https://freesound.org/s/530479/ |
| Pebbles | bbrocer | CC0 | https://freesound.org/s/398698/ |
| Bark | exe2be | CC0 | https://freesound.org/s/535457/ |
| RainLeaves | Damascus8 | CC0 | https://freesound.org/s/671244/ |
| RainDeck | TSP-Talk | CC0 | https://freesound.org/s/801338/ |
| Handle | j1987 | CC0 | https://freesound.org/s/335748/ |
| Crowd | mglennsound | CC0 | https://freesound.org/s/678668/ |
| RainCap | Colonnades | CC0 | https://freesound.org/s/760054/ |
| Lantern | felix.blume | CC0 | https://freesound.org/s/434152/ |

## Places, Wikimedia Commons

| Use | Recording | Author | Licence | URL |
| --- | --- | --- | --- | --- |
| Distant herd | Peaceful sound of a herd of cows in the Swiss Alps | florianreichelt | CC0 | https://commons.wikimedia.org/wiki/File:457569_florianreichelt_peaceful-sound-of-a-herd-of-cows-in-the-swiss-alps.wav |
| Hull and blade water | Water trickle | FractalStudios | CC0 | https://commons.wikimedia.org/wiki/File:363120_fractalstudios_water-trickle.wav |
| Bow, waterfalls | Stream, river water up close | jackthemurray | CC0 | https://commons.wikimedia.org/wiki/File:433589_jackthemurray_stream-river-water-up-close.wav |
| Wash on the shore | Issyk-Kul | thoschi | CC0 | https://commons.wikimedia.org/wiki/File:17650_thoschi_issyk-kul.ogg |
| Rain | Light Rain Distant Thunder July 5th 2016 | kvgarlic | CC0 | https://commons.wikimedia.org/wiki/File:Light_Rain_Distant_Thunder_July_5th_2016.wav |
| Thunder | Thunderstorm after hot summer day, parts 1 to 3 | stephan | public domain | https://commons.wikimedia.org/wiki/File:Thunderstorm_after_hot_summer_day_17_minutes_01_of_04.ogg |

## Animals, iNaturalist, all CC0

| Clip | Author | URL |
| --- | --- | --- |
| chaffinch1 | andrawaag | https://www.inaturalist.org/observations/83643013 |
| chaffinch2 | iNaturalist user d1618d96 | https://www.inaturalist.org/observations/40871019 |
| chaffinch3 | copperysprite | https://www.inaturalist.org/observations/111625448 |
| chaffinchcall | paul_luap | https://www.inaturalist.org/observations/210906968 |
| blackbird1 | damiano_oldoni | https://www.inaturalist.org/observations/55192031 |
| blackbird2 | valentinkempf | https://www.inaturalist.org/observations/348070949 |
| blackbird3 | crispinholloway | https://www.inaturalist.org/observations/113762375 |
| redstart1 | paul_luap | https://www.inaturalist.org/observations/272143176 |
| redstart2 | paul_luap | https://www.inaturalist.org/observations/273664008 |
| redstartcall | vewra | https://www.inaturalist.org/observations/218217697 |
| kite1 | jeremybarker | https://www.inaturalist.org/observations/362671950 |
| kite2 | jeremybarker | https://www.inaturalist.org/observations/229053056 |
| coot1 | iNaturalist user d1618d96 | https://www.inaturalist.org/observations/53268716 |
| coot2 | crazycootlady | https://www.inaturalist.org/observations/371274484 |
| coot3 | pieterhuy | https://www.inaturalist.org/observations/74613116 |
| grebe | mirela88 | https://www.inaturalist.org/observations/241246407 |
| mallard1 | plucian | https://www.inaturalist.org/observations/110739075 |
| mallard2 | chimpers | https://www.inaturalist.org/observations/201398638 |
| wagtail1 | botaflo | https://www.inaturalist.org/observations/215969587 |
| wagtail2 | jeremybarker | https://www.inaturalist.org/observations/108811648 |
| raven | sabear | https://www.inaturalist.org/observations/300355105 |
| cricket1 | jeremybarker | https://www.inaturalist.org/observations/163932874 |
| cricket2 | marinolinic | https://www.inaturalist.org/observations/219272343 |
| bushcricket | reosarevok | https://www.inaturalist.org/observations/55487445 |
| owl | plucian | https://www.inaturalist.org/observations/116469790 |

## Instruments, Versilian Studios, CC0

| Player | Samples | URL |
| --- | --- | --- |
| horn | French horn, darkened to an alphorn and tuned to natural harmonics | https://github.com/sgossner/VSCO-2-CE |
| cello | Cello section | https://github.com/sgossner/VSCO-2-CE |
| viola | Viola section | https://github.com/sgossner/VSCO-2-CE |
| violin | Violin section | https://github.com/sgossner/VSCO-2-CE |
| bass | Solo contrabass | https://github.com/sgossner/VSCO-2-CE |
| fiddle | Solo violin | https://github.com/sgossner/VSCO-2-CE |
| piano | Steinway B, softest layers | https://github.com/sgossner/VCSL |
| harp | Folk harp | https://github.com/sgossner/VCSL |
| zither | Dan tranh, a plucked zither | https://github.com/sgossner/VCSL |
| psaltery | Psaltery, plucked | https://github.com/sgossner/VCSL |
