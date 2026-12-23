"""Seconds at which every bar of the score begins, so that the film camera can cut with the music.

Run from the repository root. Writes Assets/Sound/Score/Bars.json. It plays nothing, so it takes no time.
"""

import json

from hours import HOURS
from pieces import PIECES
from sources import OUT

bars = {}
for make in PIECES + HOURS:
    piece, _ = make()
    piece.clock()
    count = sum(length for length, *_ in piece.sections)
    bars[piece.name] = [round(piece.when(index * piece.bar), 3) for index in range(count + 1)]
folder = OUT / "Score"
folder.mkdir(parents=True, exist_ok=True)
(folder / "Bars.json").write_text(json.dumps(bars))
print({name: len(times) for name, times in bars.items()})
