"""Write App/Resources/Data/Places.json: real place names around the lake in the game's frame.

Source: swissNAMES3D by the Federal Office of Topography swisstopo (Open Government Data).
"""

import json
import urllib.parse
import urllib.request
from pathlib import Path

API = "https://api3.geo.admin.ch/rest/services/"
OUT = Path(__file__).resolve().parents[2] / "App/Resources/Data/Places.json"
EAST, NORTH = 2641000.0, 1174100.0
BOUNDS = "2628000,1166000,2654000,1186000"

# Name in the game, what to search for, the object type to accept, what it is, metres within which it is announced.
PLACES = [
    ("Iseltwald", "Iseltwald See", "Schiff", "Village", 330),
    ("Schnäggeninseli", "Schnäggeninseli", "Seeinsel", "Island", 110),
    ("Schoren", "Schoren Iseltwald", "Quartierteil", "Shore", 420),
    ("Chüebalm", "Chüebalm", "Flurname swisstopo", "Wooded bank", 260),
    ("Gool", "Gool Iseltwald", "Flurname swisstopo", "Wooded bank", 260),
    ("Gloota", "Gloota", "Ort", "Wooded bank", 220),
    ("Hohflue", "Hohflue", "Ort", "Cliff", 240),
    ("Chusterbode", "Chusterbode", "Flurname swisstopo", "Wooded bank", 240),
    ("Giessbach See", "Giessbach See", "Schiff", "Landing stage", 260),
    ("Erschwanden", "Erschwanden", "Ort", "Shore", 320),
    ("Bönigen", "Bönigen See", "Bus", "Village", 480),
    ("Oberried", "Oberried", "Schiff", "Village", 420),
    ("Niederried", "Niederried", "Schiff", "Village", 420),
    ("Ringgenberg", "Ringgenberg", "Schiff", "Village", 420),
    ("Brienzer Rothorn", "Brienzer Rothorn", "Zahnradbahn", "Peak", 0),
    ("Tannhorn", "Tannhorn", "Hauptgipfel", "Peak", 0),
    ("Augstmatthorn", "Augstmatthorn", "Hauptgipfel", "Peak", 0),
    ("Harder Kulm", "Harder Kulm", "Aussichtspunkt", "Peak", 0),
    ("Loucherhorn", "Loucherhorn", "Gipfel", "Peak", 0),
    ("Bättenalpburg", "Bättenalpburg", "Gipfel", "Peak", 0),
    ("Litschgiburg", "Litschgiburg", "Gipfel", "Peak", 0),
    ("Faulhorn", "Faulhorn", "Alpiner Gipfel", "Peak", 0),
    ("Schwarzhoren", "Schwarzhoren", "Alpiner Gipfel", "Peak", 0),
    ("Oltschiburg", "Oltschiburg", "Gipfel", "Peak", 0),
]


def read(path, **query):
    with urllib.request.urlopen(f"{API}{path}?{urllib.parse.urlencode(query)}", timeout=30) as reply:
        return json.load(reply)


def place(name, search, kind, what, within):
    found = read("api/SearchServer", searchText=search, type="locations", sr=2056, bbox=BOUNDS, limit=20,
                 origins="gazetteer,haltestellen")["results"]
    spot = next((r["attrs"] for r in found if r["attrs"]["label"].startswith(f"<i>{kind}</i>")), None)
    if spot is None:
        raise SystemExit(f"{name}: no {kind} among {[r['attrs']['label'] for r in found]}")
    east, north = spot["y"], spot["x"]
    return {"name": name, "kind": what, "x": round(east - EAST), "z": round(NORTH - north), "within": within}


if __name__ == "__main__":
    rows = [json.dumps(place(*row), ensure_ascii=False) for row in PLACES]
    OUT.write_text("[\n  " + ",\n  ".join(rows) + "\n]\n")
    print(OUT, len(rows), "places")
