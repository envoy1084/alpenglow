"""Build the waterfront's models into Assets/Models, with the boxes the kayak can bump into beside them.

python Art/Waterfront/build.py [NAME...]
"""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Models"))
import jetties  # noqa: E402
from mesh import Mesh  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
BUILDERS = {
    "JettyIseltwald": jetties.iseltwald, "JettyRental": jetties.rental, "JettyPontoon": jetties.pontoon,
}


def build(name):
    for far in (False, True):
        mesh = Mesh(far, seed=sum(map(ord, name)))
        BUILDERS[name](mesh)
        triangles, parts = mesh.save(ROOT / f"Assets/Models/{name}{'Far' if far else ''}.model")
        print(f"{name}{'Far' if far else ''}: {triangles} triangles, {parts} parts, {len(mesh.solids)} solids", flush=True)
    if mesh.solids:
        folder = ROOT / "Assets/Solids"
        folder.mkdir(exist_ok=True)
        (folder / f"{name}.json").write_text(json.dumps(mesh.solids))


if __name__ == "__main__":
    for name in sys.argv[1:] or BUILDERS:
        build(name)
