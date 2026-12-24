"""Build the waterfront's models into Assets/Models, with the boxes the kayak can bump into beside them.

python Art/Waterfront/build.py [NAME...]
"""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Models"))
import afloat  # noqa: E402
import boathouses  # noqa: E402
import jetties  # noqa: E402
import landings  # noqa: E402
import quays  # noqa: E402
import shorelife  # noqa: E402
import steamer  # noqa: E402
from weathering import Wear  # noqa: E402
from mesh import Mesh  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
BUILDERS = {
    "JettyIseltwald": jetties.iseltwald, "JettyRental": jetties.rental, "JettyPontoon": jetties.pontoon,
    "JettyGarden": jetties.garden,
    "BoathouseVillage": boathouses.village, "BoathouseSlip": boathouses.slip, "BoathouseBank": boathouses.bank,
    "LandingIseltwald": landings.iseltwald, "LandingGiessbach": landings.giessbach,
    "LandingGiessbachWall": landings.giessbach_wall,
    "QuayWall": quays.wall, "QuaySteps": quays.steps, "QuayPier": quays.pier,
    "Bench": shorelife.bench, "PicnicTable": shorelife.table, "Signpost": shorelife.signpost,
    "Flagpole": shorelife.flagpole, "StormLight": shorelife.storm_light, "CanoeRack": shorelife.canoe_rack,
    "Swing": shorelife.swing, "FirePit": shorelife.fire_pit, "BathingNotice": shorelife.notice,
    "MotorBoat": afloat.motorboat, "SailingDinghy": afloat.dinghy, "FishingBoat": afloat.fishing,
    "BathingRaft": afloat.raft, "BuoyYellow": afloat.buoy_yellow, "BuoyMooring": afloat.buoy_mooring,
    "MooringLineTaut": afloat.mooring_line(0.03), "MooringLineEasy": afloat.mooring_line(0.10),
    "MooringLineSlack": afloat.mooring_line(0.28), "NoPassage": afloat.mark,
    "Lotschberg": steamer.lotschberg, "TowLine": afloat.tow_line,
}


def build(name):
    for far in (False, True):
        mesh = Mesh(far, seed=sum(map(ord, name)))
        if not far and name.startswith(("Boathouse", "Jetty", "Landing", "Quay")):
            mesh.wear = Wear()
        BUILDERS[name](mesh)
        triangles, parts = mesh.save(ROOT / f"Assets/Models/{name}{'Far' if far else ''}.model")
        print(f"{name}{'Far' if far else ''}: {triangles} triangles, {parts} parts, {len(mesh.solids)} solids", flush=True)
    if name == "Lotschberg":
        detail = Mesh(seed=1914)
        steamer.close_fittings(detail)
        triangles, parts = detail.save(ROOT / "Assets/Models/LotschbergDetail.model")
        print(f"LotschbergDetail: {triangles} triangles, {parts} parts", flush=True)
    if mesh.solids:
        folder = ROOT / "Assets/Solids"
        folder.mkdir(exist_ok=True)
        (folder / f"{name}.json").write_text(json.dumps(mesh.solids))


if __name__ == "__main__":
    for name in sys.argv[1:] or BUILDERS:
        build(name)
