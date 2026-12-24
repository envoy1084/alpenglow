# Gear sources

| Asset | Author | Licence | From |
| --- | --- | --- | --- |
| Deck bag, map case, bottle, paddle float, bilge pump, dry bag, spare paddle, elastic cords | This project's owner | Own work | `kayak-ue5/assets/gear`, `kayak-ue5/assets/kayak` |
| Lantern, flag, fishing rod, legs, wing blades, Greenland paddle | Modelled for this game by `build.py` | Own work | |

Build order: the kayak's model (`Art/Models/export_model.py`), whose deck the gear lies on, then `export.py`, then `build.py`.
`mounts.py` says where a piece lies, `tautness.py` how the cords stretch over it. `Tests/OutfitTests.swift` keeps the way of elbows and shaft clear.
