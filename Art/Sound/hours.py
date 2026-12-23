"""Five pieces for the hours of the lake and for its storms. "Alpenglow" is the theme of the game.

All of them grow from the alphorn call sol RE do mi, which the theme sings in full.
"""

from score import Piece, broken


# The theme, in E flat. The last line falls through the minor subdominant: the light going off the summits.
THEME = """Bb4:1.5 F5:0.5 Eb5:2 | G5:3 F5:0.5 Eb5:0.5 | C5:1.5 Eb5:0.5 Ab5:1.5 G5:0.5 | F5:4 |
           Bb4:1.5 F5:0.5 Eb5:2 | G5:2 Bb5:1.5 Ab5:0.5 | G5:1 F5:1 Eb5:0.5 D5:1.5 | Eb5:3 r:1 |
           C6:1.5 Bb5:0.5 G5:2 | Ab5:1.5 G5:0.5 Eb5:2 | F5:1 G5:1 Ab5:1 C6:1 | Bb5:4 |
           Bb5:1.5 F6:0.5 Eb6:2 | G6:3 F6:0.5 Eb6:0.5 | C6:1.5 Ab5:0.5 F5:1 Eb5:1 | Eb5:4"""
GROUND = """Eb2+Bb2+Eb3+G3:4 C2+G2+Eb3+Bb3:4 Ab1+Eb2+Ab2+C3:4 Bb1+F2+Bb2+Eb3:2 Bb1+F2+Bb2+D3:2
            G1+Eb2+Bb2+G3:4 C2+G2+Eb3+G3:4 F2+C3+Eb3+Ab3:2 Bb1+F2+Ab2+D3:2 Ab1+Eb2+C3+Eb3:2 Eb2+Bb2+Eb3+G3:2
            Ab1+Eb2+C3+Eb3:4 F2+C3+Eb3+Ab3:4 Db2+Ab2+F3+Ab3:4 Bb1+F2+Ab2+Eb3:2 Bb1+F2+Ab2+D3:2
            G1+Eb2+Bb2+Eb3:4 C2+G2+Eb3+G3:4 Ab1+Eb2+C3+Eb3:2 Ab1+Eb2+Cb3+F3:2 Eb2+Bb2+Eb3+G3:4"""


def alpenglow():
    """The sun has left the lake and the summits burn. The horn calls, the piano sings it, everybody joins, it goes out."""
    p = Piece("Alpenglow", 60, 4, 83, free=0.07)
    p.section(4, (0.42, 0.5, 0.36), 0.22, breath=0.8,
              horn=("Bb3:1.5 F4:0.5 Eb4:2 | G4:3 r:1 | G4:1.5 F4:0.5 Eb4:1 Bb3:1 | Eb4:4", 1),
              cello=("r:4 r:4 | Eb2:4 | -:4", 0.6), bass=("r:4 r:4 | Eb1:4 | -:4", 0.5))  # fmt: skip
    inner = dict(
        viola="""Eb4:4 | Eb4:4 | C4:4 | Bb3:4 | Eb4:4 | Eb4:4 | C4:2 D4:2 | Eb4:4 | Eb4:4 | C4:4 | F4:4 | Eb4:2 D4:2 |
                 G4:4 | G4:4 | Eb4:2 Cb4:2 | Bb3:4""",
        cello="""Bb3:4 | C4:2 Bb3:2 | Ab3:4 | F3:4 | Bb3:4 | G3:2 C4:2 | Ab3:2 F3:2 | Ab3:2 G3:2 | C4:4 | Ab3:4 | Ab3:4 | Ab3:4 |
                 Bb3:4 | C4:2 Bb3:2 | Ab3:4 | G3:4""",
        bass="""Eb2:4 | C2:4 | Ab1:4 | Bb1:4 | G1:4 | C2:4 | F1:2 Bb1:2 | Ab1:2 Eb2:2 | Ab1:4 | F1:4 | Db2:4 | Bb1:4 |
                G1:4 | C2:4 | Ab1:4 | Eb2:4""")  # fmt: skip
    # The strings wait until the second half, one breath behind the piano.
    late = {role: ("r:32 | " + " ".join(text.replace("|", " ").split()[at:]), 0.7)
            for (role, text), at in zip(inner.items(), (9, 12, 10))}  # fmt: skip
    p.section(16, (0.34, 0.40, 0.38, 0.5, 0.4), 0.2, breath=0.3, tune=(THEME, 1),
              left=(broken(GROUND, [0, None, 1, None, 2, None, 3, None], 0.5), 0.9), **late)  # fmt: skip
    p.section(4, (0.34, 0.44), 0.16, pace=0.96, tune=("F5:3 Eb5:1 | G5:3 Eb5:1 | F5:3 Eb5:1 | F5:4", 0.85),
              harp=(broken("Db3+Ab3+Eb4+F4:4 C3+Ab3+Eb4+G4:4 Cb3+Ab3+Eb4+F4:4 Bb2+F3+Eb4+F4:2 Bb2+F3+D4+F4:2",
                           [0, 1, 2, 3, 2, 1, 2, 1], 0.5), 0.9),
              cello=("Db3:4 | C3:4 | Cb3:4 | Bb2:4", 0.8), viola=("Ab3:4 | Ab3:4 | Ab3:4 | F3:4", 0.7),
              horn=("r:4 | r:4 | r:4 | r:2 Bb3:1 F4:1", 0.7))  # fmt: skip
    p.section(
        16, (0.5, 0.62, 0.56, 0.68, 0.84, 0.5), 0.28, pace=1.04, breath=0.7,
        tune=(THEME.replace("Bb5:1.5 F6:0.5 Eb6:2", "Bb5+Eb5:1.5 F6:0.5 Eb6+G5:2"), 0.62),
        violin=(THEME, 1.35), viola=(inner["viola"], 1), cello=(inner["cello"], 1.05), bass=(inner["bass"], 0.85),
        left=(broken(GROUND, [0, 1, 2, 3, 2, 1, 2, 3], 0.5), 0.75),
        harp=(broken("""r:12 F4+Bb4+Eb5:2 F4+Bb4+D5:2 r:12 Eb4+Ab4+C5:2 Eb4+G4+Bb4:2 r:12 F4+Ab4+Eb5:2 F4+Ab4+D5:2
                        G4+Bb4+Eb5:4 G4+C5+Eb5:4 Eb4+Ab4+C5:2 Eb4+Ab4+Cb5:2 Eb4+G4+Bb4:4""".replace("r:", "r+r+r:"),
                     [0, 1, 2, 1], 0.5), 0.8),
        horn=("""r:4 r:4 r:4 | r:2 Bb3:1 F4:1 | Eb4:4 | r:4 r:4 | r:2 Bb3:1 Eb4:1 | r:4 r:4 r:4 | F4:4 |
                 Eb4:4 | G4:4 | Eb4:4 | G4:3 r:1""", 0.85))  # fmt: skip
    p.section(
        8, (0.42, 0.36, 0.30, 0.22), 0.34, pace=0.93,
        horn=("Bb3:1.5 F4:0.5 Eb4:2 | G4:3 r:1 | r:4 r:4 | Bb3:1.5 F4:0.5 Eb4:2 | -:3 r:1 | r:4 r:4", 0.95),
        tune=("""r:4 | r:2 Bb5:1 G5:1 | Eb5:1.5 C5:0.5 Eb5:2 | F5:2 Eb5:2 | r:4 | r:4 | Bb4:1.5 F5:0.5 Eb5:2 | G5:4""", 1),
        left=(broken("""Eb2+Bb2+Eb3+G3:4 C2+G2+Eb3+Bb3:4 Ab1+Eb2+C3+Eb3:4 Ab1+Eb2+Cb3+F3:4 Eb2+Bb2+Eb3+G3:4
                        Ab1+Eb2+Cb3+F3:4 Eb2+Bb2+Eb3+G3:4""", [0, None, 1, None, 2, None, 3, None], 0.5) + " Eb2+Bb2:4", 0.85),
        viola=("G3:4 | G3:4 | C4:4 | Cb4:4 | Bb3:4 | Cb4:4 | Bb3:4 | -:4", 0.7),
        cello=("Eb3:4 | Eb3:4 | Ab3:4 | Ab3:4 | G3:4 | Ab3:4 | G3:4 | -:4", 0.7),
        bass=("Eb2:4 | C2:4 | Ab1:4 | -:4 | Eb2:4 | Ab1:4 | Eb2:4 | -:4", 0.6))  # fmt: skip
    return p, 27


def daybreak():
    """Grey, then a line of light. E major in a slow three, a harp naming the call one note at a time."""
    p = Piece("Daybreak", 66, 3, 89, free=0.08)
    p.section(8, (0.16, 0.34), 0.18, breath=0.5, harp=("r:3 | B4:3 | r:3 | F#5:3 | r:3 | E5:3 | r:3 | G#5:3", 1.1),
              violin=("r:3 | B4:3 | -:3 | -:3 | -:3 | E5:3 | -:3 | -:3", 0.8),
              cello=("E2:3 | -:3 | -:3 | -:3 | E2:3 | -:3 | -:3 | -:3", 0.8), bass=("r:12 | E1:3 | -:9", 0.6))  # fmt: skip
    chords = """E2+B2+G#3:3 C#2+G#2+E3:3 G#2+E3+B3:3 A2+E3+C#4:3 F#2+C#3+A3:3 B1+F#2+E3:2 r+r+r:1 A1+E2+C#3:3 B1+F#2+B2:3"""
    p.section(8, (0.32, 0.4, 0.34), 0.2,
              tune=("B4:2 F#5:1 | E5:3 | G#5:2 F#5:1 | E5:1 C#5:2 | A4:2 C#5:1 | E5:2 D#5:1 | C#5:2 A4:1 | B4:3", 1),
              left=(broken(chords, [0, 1, 2], 1), 0.9), cello=("E2:3 | C#3:3 | B2:3 | A2:3 | F#2:3 | B2:3 | A2:3 | B2:3", 0.6))  # fmt: skip
    light = "B4:1 F#5:1 E5:1 | G#5:3 | B5:2 A5:1 | G#5:1 E5:2 | C#6:2 B5:1 | A5:1 F#5:1 C#5:1 | E5:2 D#5:1 | E5:3"
    under = "E2+B2+G#3:3 C#2+G#2+E3:3 G#2+D#3+B3:3 A2+E3+C#4:3 F#2+C#3+A3:3 D2+A2+F#3:3 B1+F#2+E3:3 E2+B2+G#3:3"
    pads = dict(
        viola=("G#4:3 | E4:3 | D#4:3 | E4:3 | C#4:3 | D4:3 | E4:2 D#4:1 | E4:3", 0.8),
        cello=("B3:3 | G#3:3 | B3:3 | C#4:3 | A3:3 | F#3:3 | A3:3 | G#3:3", 0.8),
        bass=("E2:3 | C#2:3 | G#1:3 | A1:3 | F#1:3 | D2:3 | B1:3 | E2:3", 0.7))  # fmt: skip
    p.section(8, (0.38, 0.52, 0.42), 0.16, breath=0.4, tune=(light, 1), left=(broken(under, [0, 1, 2], 1), 0.85), **pads)
    p.section(
        8, (0.34, 0.42, 0.32), 0.2, pace=0.95, breath=0.3,
        tune=("G#4:2 C#5:1 | E5:3 | D#5:2 C#5:1 | B4:3 | A4:2 C#5:1 | G#5:3 | F#5:1 E5:1 C#5:1 | F#5:3", 1),
        left=(broken("""C#2+G#2+E3:3 A1+E2+C#3:3 B1+F#2+D#3:3 E2+B2+G#3:3 F#2+C#3+A3:3 E2+C#3+G#3:3 F#2+C#3+A3:3
                        B1+F#2+B2:3""", [0, 1, 2], 1), 0.9),
        horn=("r:9 | r:3 | r:9 | B3:1 F#4:2", 0.6))  # fmt: skip
    p.section(8, (0.5, 0.74, 0.5), 0.24, pace=1.05, breath=0.4, tune=(light, 0.6), violin=(light, 1.3),
              left=(broken(under, [0, 1, 2], 1), 0.8),
              harp=(broken("""G#4+B4+E5:3 G#4+C#5+E5:3 G#4+B4+D#5:3 A4+C#5+E5:3 A4+C#5+F#5:3 A4+D5+F#5:3 F#4+B4+E5:3
                              G#4+B4+E5:3""", [0, 1, 2, 1, 2, 1], 0.5), 0.8),
              horn=("r:12 | r:3 | F#4:3 | r:3 | E4:3", 0.7), **pads)  # fmt: skip
    p.section(6, (0.36, 0.18), 0.3, pace=0.92, harp=("B4:1 F#5:1 E5:1 | G#5:3 | r:3 | B4:3 | E5:3 | -:3", 1),
              violin=("E5:3 | -:3 | -:3 | -:3 | -:3 | -:3", 0.6), viola=("G#4:3 | -:3 | -:3 | -:3 | -:3 | -:3", 0.6),
              cello=("E2:3 | -:3 | -:3 | -:3 | -:3 | -:3", 0.7))  # fmt: skip
    return p, 28


def noonday():
    """Wind on bright water: harp in fives, psaltery and fiddle passing the call. C major with a sharpened fourth."""
    p = Piece("Noonday", 126, 5, 97, free=0.035)
    turn = [0, 2, 1, 3, 2, 1, 3, 2, 1, 2]
    one = """C3+G3+C4+E4:5 C3+A3+D4+F#4:5 A2+E3+C4+G4:5 G2+D3+B3+G4:5 E3+B3+E4+G4:5 A2+E3+C4+E4:5 D3+A3+C4+F#4:5
             G2+D3+B3+D4:5"""
    two = """F2+C3+A3+C4:5 E2+C3+G3+C4:5 D3+A3+C4+F4:5 G2+D3+B3+D4:5 F2+C3+A3+C4:5 E3+B3+E4+G4:5 D3+A3+D4+F#4:5
             G2+D3+C4+D4:5"""
    call = """G4:1.5 D5:1.5 C5:2 | F#5:3 E5:1 D5:1 | E5:1.5 C5:1.5 A4:2 | B4:4 r:1 |
              G4:1.5 B4:1.5 E5:2 | G5:3 E5:1 C5:1 | D5:1.5 E5:1.5 F#5:2 | G5:3 r:2"""
    answer = """A5:3 G5:2 | G5:1.5 E5:1.5 C5:2 | F5:3 D5:2 | B4:1.5 D5:1.5 G5:2 |
                C6:3 A5:2 | B5:1.5 G5:1.5 E5:2 | A5:3 F#5:2 | G5:4 r:1"""
    floor = dict(
        cello=("C3:5 | D3:5 | A2:5 | G2:5 | E3:5 | A2:5 | D3:5 | G2:5", 0.7),
        bass=("C2:5 | C2:5 | A1:5 | G1:5 | E1:5 | A1:5 | D2:5 | G1:5", 0.55),
        viola=("E4:5 | F#4:5 | E4:5 | D4:5 | E4:5 | E4:5 | F#4:5 | D4:5", 0.6))  # fmt: skip
    sky = dict(
        cello=("F2:5 | E2:5 | D3:5 | G2:5 | F3:5 | E3:5 | D3:5 | G2:5", 0.8),
        bass=("F1:5 | E1:5 | D2:5 | G1:5 | F1:5 | E1:5 | D2:5 | G1:5", 0.6),
        viola=("A4:5 | G4:5 | F4:5 | D4:5 | A4:5 | G4:5 | F#4:5 | D4:5", 0.75))  # fmt: skip
    p.section(4, (0.26, 0.4), 0.05, harp=(broken("C3+G3+C4+E4:5 C3+A3+D4+F#4:5 C3+G3+C4+E4:5 C3+A3+D4+F#4:5", turn, 0.5), 1))
    p.section(8, (0.42, 0.5, 0.44), 0.10, psaltery=(call, 1.5), harp=(broken(one, turn, 0.5), 0.85))
    p.section(8, (0.44, 0.6, 0.5), 0.14, breath=0.3, fiddle=(answer, 1.2), harp=(broken(two, turn, 0.5), 0.85), **sky)
    p.section(8, (0.48, 0.56, 0.5), 0.08, psaltery=(call, 1.3), harp=(broken(one, turn, 0.5), 0.85),
              fiddle=("r:5 | r:5 | r:5 | D5:3 G5:2 | E5:5 | r:5 | r:5 | B4:3 D5:2", 0.9), **floor)  # fmt: skip
    p.section(8, (0.5, 0.74, 0.56), 0.16, breath=0.5, fiddle=(answer, 1.3), tune=(answer, 0.6),
              harp=(broken(two, turn, 0.5), 0.9),
              horn=("C4:3 G4:2 | r:5 | r:5 | G3:1.5 D4:1.5 C4:2 | r:5 | E4:5 | r:5 | G3:3 D4:2", 0.65), **sky)  # fmt: skip
    p.section(8, (0.42, 0.24), 0.3, pace=0.94,
              psaltery=("G4:1.5 D5:1.5 C5:2 | F#5:3 E5:1 D5:1 | E5:5 | r:5 | G4:1.5 D5:1.5 C5:2 | E5:5 | r:5 | r:5", 1.3),
              harp=(broken("""C3+G3+C4+E4:5 C3+A3+D4+F#4:5 A2+E3+C4+G4:5 G2+D3+C4+D4:5 C3+G3+C4+E4:5 C3+A3+D4+F#4:5
                              C3+G3+C4+E4:5""", turn, 0.5) + " C3+G3+E4:5", 0.8),
              cello=("C3:5 | -:5 | A2:5 | G2:5 | C3:5 | -:5 | C3:5 | -:5", 0.5))  # fmt: skip
    return p, 24


def thunderhead():
    """D minor over a drumming left hand. The horn cannot play the minor third, so its call breaks off until the sky clears."""
    p = Piece("Thunderhead", 96, 4, 101, free=0.05)
    drum = [0, 1, 2, 0, 1, 2, 0, 1]
    ground = """D2+A2+D3:4 C2+A2+D3:4 Bb1+F2+D3:4 A1+E2+C#3:4 D2+A2+F3:4 G1+D2+Bb2:4 Eb2+Bb2+Eb3:4 A1+E2+C#3:4"""
    song = """A4:1.5 E5:0.5 D5:2 | F5:3 E5:0.5 D5:0.5 | D5:1.5 F5:0.5 Bb5:2 | A5:3 E5:1 |
              D5:1.5 A5:0.5 F5:2 | G5:1.5 D5:0.5 Bb4:2 | G5:1 Eb5:1 Bb4:1 G4:1 | A4:4"""
    high = """A5:1.5 E6:0.5 D6:2 | F6:3 E6:0.5 D6:0.5 | D6:1.5 C6:0.5 Bb5:2 | A5:3 E5:1 |
              F5:1.5 A5:0.5 D6:2 | Bb5:1.5 G5:0.5 D5:2 | Eb5:1 G5:1 Bb5:1 Eb6:1 | C#6:2 A5:2"""
    mid = dict(
        viola=("F4:4 | F4:4 | D4:4 | E4:4 | F4:4 | D4:4 | Eb4:4 | E4:4", 1),
        cello=("A3:4 | A3:4 | F3:4 | A3:4 | A3:4 | G3:4 | G3:4 | A3:2 C#4:2", 1),
        bass=("D2:4 | C2:4 | Bb1:4 | A1:4 | D2:4 | G1:4 | Eb2:4 | A1:4", 1))  # fmt: skip
    p.section(6, (0.2, 0.3, 0.42), 0.04,
              left=(broken("D2+A2+D3:4 D2+A2+D3:4 D2+Bb2+D3:4 D2+A2+D3:4 C2+A2+D3:4 A1+E2+C#3:4", drum, 0.5), 1),
              cello=("D2:4 | -:4 | -:4 | -:4 | C2:4 | A2:4", 1), bass=("D1:4 | -:4 | -:4 | -:4 | C2:4 | A1:4", 0.9),
              horn=("r:4 | r:4 | A3:1.5 E4:0.5 D4:2 | r:4 | r:4 | r:4", 0.9))  # fmt: skip
    p.section(8, (0.46, 0.56, 0.48), 0.06, tune=(song, 1), left=(broken(ground, drum, 0.5), 0.9),
              cello=("D3:4 | C3:4 | Bb2:4 | A2:4 | D3:4 | G2:4 | Eb3:4 | A2:4", 0.8), bass=(mid["bass"][0], 0.8))  # fmt: skip
    p.section(8, (0.56, 0.78, 0.7, 0.9), 0.14, pace=1.05, breath=0.9, violin=(high, 1.25), tune=(song, 0.8),
              left=(broken(ground, drum, 0.5), 0.95),
              horn=("D4:4 | r:4 | D4:3 r:1 | A3:2 E4:2 | D4:4 | D4:4 | r:4 | A3:1 E4:3", 1), **mid)  # fmt: skip
    # The eye: the drumming stops and one voice is left.
    p.section(
        8, (0.3, 0.38, 0.32), 0.18, pace=0.86, breath=0.3,
        tune=("F5:2 D5:2 | C5:3 A4:1 | Bb4:2 G4:2 | A4:4 | Bb4:2 D5:2 | F5:3 E5:1 | D5:2 C#5:2 | A4:4", 1),
        left=(broken("""Bb1+F2+D3:4 A1+F2+C3:4 G1+D2+Bb2:4 A1+E2+C#3:4 G1+D2+Bb2:4 D2+A2+F3:4 A1+E2+D3:2 A1+E2+C#3:2
                        A1+E2+G2:4""", [0, None, 1, None, 2, None, None, None], 0.5), 0.9),
        cello=("D3:4 | C3:4 | Bb2:4 | A2:4 | G2:4 | A2:4 | A2:4 | -:4", 0.8))  # fmt: skip
    p.section(8, (0.48, 0.86, 0.94, 0.7), 0.2, pace=1.08, breath=0.6, violin=(high, 1.3), tune=(song, 0.85),
              left=(broken(ground, drum, 0.5), 1), horn=("r:4 r:4 r:4 | E4:4 | D4:4 | D4:4 | r:4 | A3:4", 1.1), **mid)  # fmt: skip
    p.section(8, (0.4, 0.34, 0.2), 0.3, pace=0.82, horn=("A3:1.5 E4:0.5 D4:2 | F#4:4 | r:4 r:4 | A3:1.5 E4:0.5 D4:2 | F#4:4 | -:4 | r:4", 1),
              tune=("r:4 r:4 | A5:2 F#5:2 | E5:4 | r:4 r:4 | D5:4 | -:4", 0.8),
              left=("D2+A2:4 | -:4 | G2+D3+B3:4 | A2+E3+C#4:4 | D2+A2:4 | -:4 | D2+A2+F#3:4 | -:4", 0.7),
              violin=("D5:4 | D5:4 | D5:4 | C#5:4 | D5:4 | -:4 | -:4 | -:4", 0.7),
              viola=("A4:4 | A4:4 | B4:4 | A4:4 | A4:4 | -:4 | -:4 | -:4", 0.7),
              cello=("D3:4 | -:4 | G3:4 | E3:4 | D3:4 | -:4 | -:4 | -:4", 0.8))  # fmt: skip
    return p, 26


def village_lights():
    """Windows across the water at night. A slow waltz in A flat for piano, harp and a cello that hums along."""
    p = Piece("VillageLights", 69, 3, 103, free=0.09)

    def waltz(chords):
        out = []
        for word in chords.split():
            low, upper = word.split("/")
            out.append(f"{low}:1 {upper}:1 {upper}:1")
        return " | ".join(out)

    first = "Ab2/Eb3+Ab3+C4 F2/C3+Ab3+C4 Db3/F3+Ab3+C4 Eb2/Eb3+G3+Bb3 C3/Eb3+Ab3+C4 Db3/F3+Ab3+Db4 Eb2/Db3+G3+Bb3 Ab2/Eb3+Ab3+C4"
    second = "F2/C3+Ab3+C4 C3/Eb3+G3+Bb3 Db3/F3+Ab3+Db4 Eb2/Eb3+G3+Bb3 Db3/F3+Ab3+C4 Bb2/F3+Ab3+Db4 Db3/Fb3+Ab3+Bb3 Eb2/Db3+Ab3+Bb3"
    lamp = "Eb5:1 Bb5:1 Ab5:1 | C6:3 | Db6:1 C6:1 Ab5:1 | Bb5:3 | Eb5:1 C6:1 Bb5:1 | Ab5:2 F5:1 | G5:1 Ab5:1 Bb5:1 | Ab5:3"
    home = lamp.replace("5:", "4:").replace("6:", "5:")
    away = "C5:1 Eb5:1 F5:1 | Eb5:3 | Db5:1 F5:1 Ab5:1 | G5:3 | F5:1 Ab5:1 C6:1 | Bb5:2 Ab5:1 | Fb5:2 Db5:1 | Eb5:3"
    p.section(8, (0.2, 0.34), 0.16, breath=0.4, harp=("r:3 | Eb5:3 | r:3 | Bb5:3 | r:1 Ab5:2 | r:3 | C6:3 | r:3", 1),
              left=("Ab2+Eb3+C4:3 | -:3 | Db3+Ab3+F4:3 | -:3 | F2+C3+Ab3:3 | -:3 | Eb2+Bb2+Ab3:3 | -:3", 0.9))  # fmt: skip
    p.section(8, (0.32, 0.4, 0.32), 0.18, tune=(home, 1), left=(waltz(first), 0.75))
    p.section(8, (0.34, 0.5, 0.36), 0.24, breath=0.5, tune=(away, 1), left=(waltz(second), 0.75),
              viola=("Ab3:3 | Bb3:3 | Ab3:3 | Bb3:3 | C4:3 | Db4:3 | Db4:3 | Db4:3", 0.6),
              cello=("F2:3 | C3:3 | Db3:3 | Eb3:3 | Db3:3 | Bb2:3 | Db3:3 | Eb2:3", 0.7))  # fmt: skip
    p.section(8, (0.36, 0.46, 0.36), 0.16, psaltery=(lamp, 1.2), left=(waltz(first), 0.7),
              cello=("C4:3 | Ab3:2 C4:1 | F3:3 | G3:3 | Ab3:3 | F3:2 Ab3:1 | G3:3 | Ab3:3", 1.1))  # fmt: skip
    p.section(8, (0.38, 0.58, 0.34), 0.28, breath=0.6, violin=(away, 1), tune=(away, 0.6), left=(waltz(second), 0.75),
              harp=("r:3 | G4:1 Bb4:1 Eb5:1 | r:3 | Bb4:1 Eb5:1 G5:1 | r:3 | F4:1 Bb4:1 Db5:1 | r:3 | Ab4:1 Db5:1 Eb5:1", 0.8),
              viola=("Ab3:3 | Bb3:3 | Ab3:3 | Bb3:3 | C4:3 | Db4:3 | Db4:3 | Db4:3", 0.7),
              cello=("F2:3 | C3:3 | Db3:3 | Eb3:3 | Db3:3 | Bb2:3 | Db3:3 | Eb2:3", 0.8))  # fmt: skip
    p.section(8, (0.32, 0.16), 0.34, pace=0.9, tune=("Eb4:1 Bb4:1 Ab4:1 | C5:3 | r:3 | r:3 | Eb4:1 Bb4:1 Ab4:1 | C5:3 | -:3 | r:3", 1),
              left=("Ab2+Eb3+C4:3 | -:3 | Db3+Ab3+Fb4:3 | -:3 | Ab2+Eb3:3 | -:3 | Ab2+Eb3+Ab3:3 | -:3", 0.8),
              harp=("r:3 | r:3 | Ab5:3 | Fb5:3 | r:3 | r:3 | r:1 Eb5:2 | C6:3", 0.8),
              horn=("r:12 | r:6 | Eb3:2 Ab3:1 | -:3", 0.45), cello=("Ab2:3 | -:3 | Db3:3 | -:3 | Ab2:3 | -:3 | -:3 | -:3", 0.6))  # fmt: skip
    return p, 20


HOURS = [daybreak, noonday, thunderhead, alpenglow, village_lights]
