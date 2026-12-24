"""How the baked skins are laid out. Read by the baker and by the mesh kit."""

# Metres above the lake at the bottom and the top of the maps that keep a fixed height.
PILE = (-2.6, 1.8)
WALL = (-2.0, 1.6)
BOARDS = 8

# The very same strips of the scan supply colour, normals and geometry.
PALE = [(0.215, 0.338), (0.338, 0.485), (0.485, 0.638), (0.638, 0.794), (0.794, 0.918)]
DARK = [(0.2, 0.398), (0.402, 0.6), (0.604, 0.796)]
DECK = ([("brown_planks_09", False, a, b, 0.12 + 0.12 * i, 0.80 - 0.02 * i) for i, (a, b) in enumerate(PALE)]
        + [("wood_planks_grey", True, 1 - b, 1 - a, 0.1, 1.5) for a, b in DARK])
OLD = [(0.024, 0.162), (0.162, 0.309), (0.309, 0.456), (0.456, 0.597), (0.597, 0.738), (0.738, 0.876)]
SIDING = ([("old_planks_02", True, 1 - b, 1 - a, 0.05, 0.86 + 0.07 * (i % 3)) for i, (a, b) in enumerate(OLD)]
          + [("weathered_brown_planks", False, 0.195, 0.262, 0.3, 1.0),
             ("weathered_brown_planks", False, 0.350, 0.417, 0.3, 0.92)])
