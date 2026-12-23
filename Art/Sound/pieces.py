"""What the players play. Chords are voiced by hand: inner parts move by step or stay."""

from score import Piece, broken


def first_light():
    """Before sunrise, D major. Bare fifths, then the light gets in with the thirds."""
    p = Piece("FirstLight", 56, 4, 11)
    figure = [0, None, 1, None, 2, None, 3, None]
    open_left = broken("D2+A2+E3+A3:4 D2+A2+E3+A3:4 G2+D3+A3+D4:4 G2+D3+A3+D4:4", figure, 0.5)
    p.section(4, 0.34, left=(open_left, 1), cello=("D3:4 -:4 | D3:4 -:4", 0.6), bass=("D2:4 -:4 | G1:4 -:4", 0.5))
    tune_a = """A4:1.5 E5:0.5 D5:2 | F#5:3 r:1 | A4:1 B4:1 D5:1.5 E5:0.5 | E5:4 |
                A4:1.5 F#5:0.5 E5:2 | B5:2 A5:1 F#5:1 | G5:1.5 F#5:0.5 E5:1 D5:1 | E5:4"""
    left_a = broken(
        """D2+A2+E3+F#3:4 B2+F#3+A3+D4:4 G2+D3+F#3+B3:4 A2+E3+A3+D4:4
           F#2+D3+A3+D4:4 G2+D3+F#3+B3:4 E2+B2+G3+D4:4 A2+E3+A3+C#4:4""", figure, 0.5)
    strings_a = dict(
        violin=("r:4 r:4 | F#4:4 | E4:4 | F#4:4 | F#4:4 | G4:4 | E4:4", 0.75),
        viola=("r:4 r:4 | B3:4 | A3:2 C#4:2 | D4:4 | D4:4 | D4:4 | D4:2 C#4:2", 0.75),
        cello=("D3:4 | B2:4 | G2:4 | A2:4 | F#2:4 | G2:4 | B2:4 | A2:4", 0.7),
        bass=("D2:4 | B1:4 | G1:4 | A1:4 | F#1:4 | G1:4 | E1:4 | A1:4", 0.6))  # fmt: skip
    p.section(8, 0.42, tune=(tune_a, 1), left=(left_a, 0.9), **strings_a)
    p.section(
        8, 0.5, 0.14,
        tune=("""F#5:2 B5:1 A5:1 | A5:3 F#5:1 | D5:1.5 E5:0.5 F#5:2 | A5:4 |
                 G5:2 E5:1 B4:1 | D5:3 C#5:1 | B4:1 D5:1 G5:1 F#5:1 | E5:4""", 1),
        left=(broken("""B2+F#3+B3+D4:4 A2+F#3+A3+C#4:4 G2+D3+G3+B3:4 F#2+D3+A3+D4:4
                        E2+B2+G3+B3:4 B2+F#3+B3+D4:4 G2+E3+G3+B3:4 A2+E3+A3+C#4:4""", figure, 0.5), 0.9),
        harp=(broken("""F#4+B4+D5:4 F#4+A4+C#5:4 D4+G4+B4:4 D4+F#4+A4:4
                        E4+G4+B4:4 D4+F#4+B4:4 E4+G4+B4:4 E4+A4+C#5:4""", [None, None, 0, 1, 2, None, None, None], 0.5), 0.7),
        violin=("D5:4 | C#5:4 | B4:4 | A4:4 | B4:4 | B4:2 A4:2 | G4:4 | A4:4", 0.85),
        viola=("F#4:4 | F#4:4 | D4:4 | D4:4 | G4:4 | F#4:4 | E4:4 | E4:2 C#4:2", 0.85),
        cello=("B2:4 | A2:4 | G2:4 | F#2:4 | E3:4 | D3:4 | B2:4 | A2:4", 0.85),
        bass=("B1:4 | A1:4 | G1:4 | F#1:4 | E1:4 | B1:4 | G1:4 | A1:4", 0.7),
        horn=("r:4 r:4 | r:4 | A3:1 E4:1 D4:2 | r:4 r:4 | r:4 | r:4", 0.5))  # fmt: skip
    p.section(
        8, 0.40, 0.24,
        tune=("""A4:1.5 E5:0.5 D5:2 | F#5:4 | G5:1 F#5:1 D5:2 | B4:2 E5:2 |
                 D5:1.5 B4:0.5 A4:2 | r:2 A4:1 E5:1 | D5:4 | r:4""", 1),
        left=(broken("""D2+A2+E3+F#3:4 B2+F#3+A3+D4:4 G2+D3+F#3+B3:4 E2+B2+G3+D4:4
                        G2+D3+A3+B3:4 A2+E3+G3+D4:4 D2+A2+E3+F#3:4 D2+A2+D3+A3:4""", figure, 0.5), 0.85),
        violin=("A4:4 | A4:4 | B4:4 | G4:4 | F#4:4 | E4:4 | F#4:4 | -:4", 0.7),
        viola=("F#4:4 | F#4:4 | F#4:4 | D4:4 | D4:4 | D4:2 C#4:2 | D4:4 | -:4", 0.7),
        cello=("D3:4 | B2:4 | G2:4 | B2:4 | G2:4 | A2:4 | A2:4 | -:4", 0.7),
        bass=("D2:4 | B1:4 | G1:4 | E1:4 | G1:4 | A1:4 | D2:4 | -:4", 0.6),
        horn=("r:4 r:4 r:4 r:4 | r:4 | r:4 | A3:1 E4:1 D4:2 | -:2 r:2", 0.42))  # fmt: skip
    return p, 26


def open_water():
    """Long easy strokes on a bright lake, G major with a raised fourth. Counted in eighths, two swings to the bar."""
    p = Piece("OpenWater", 152, 6, 23)
    up = [0, 1, 2, 3, 2, 1]
    chords_a = """G2+D3+A3+B3:6 G2+E3+A3+C#4:6 E2+B2+F#3+G3:6 C3+G3+B3+D4:6
                  B2+D3+G3+B3:6 C3+E3+G3+C4:6 A2+E3+G3+C4:6 D3+G3+A3+C4:3 D3+F#3+A3+C4:3"""
    harp_a = broken("""G3+B3+D4+A4:6 G3+C#4+E4+A4:6 G3+B3+E4+F#4:6 G3+B3+D4+E4:6
                       G3+B3+D4+G4:6 G3+C4+E4+G4:6 G3+C4+E4+A4:6 A3+C4+G4:3 A3+C4+F#4:3""", up, 1)
    tune_a = """D5:3 A5:2 G5:1 | B5:3 A5:3 | G5:3 F#5:2 E5:1 | D5:5 r:1 |
                D5:3 B5:2 A5:1 | G5:3 E5:3 | C6:2 B5:1 A5:2 G5:1 | A5:3 F#5:3"""
    low = [0, None, 1, None, 2, None]
    p.section(4, 0.36, harp=(broken("G3+B3+D4+A4:6 G3+C#4+E4+A4:6 G3+B3+D4+A4:6 G3+C#4+E4+A4:6", up, 1), 1),
              left=("G2:6 | G2:6 | G2:6 | G2+D3:6", 0.8), cello=("G2:6 | -:6 | -:6 | -:6", 0.5))  # fmt: skip
    p.section(8, 0.42, 0.05, tune=(tune_a, 1), left=(broken(chords_a, low, 1), 0.85), harp=(harp_a, 0.8),
              cello=("G2:6 | -:6 | E3:6 | C3:6 | B2:6 | C3:6 | A2:6 | D3:6", 0.6),
              bass=("G1:6 | -:6 | E1:6 | C2:6 | B1:6 | C2:6 | A1:6 | D2:6", 0.5))  # fmt: skip
    p.section(
        8, 0.52, 0.12,
        tune=("""E5:3 B5:3 | D6:3 B5:2 A5:1 | G5:3 E5:3 | D5:5 r:1 |
                 C5:3 E5:2 G5:1 | B5:3 G5:3 | A5:3 C6:2 A5:1 | F#5:3 A5:3""", 1),
        left=(broken("""E2+B2+G3:6 D3+F#3+B3:6 C3+G3+E4:6 B2+G3+D4:6 A2+E3+C4:6 G2+E3+B3:6 F2+C3+A3:6 D3+A3+C4:6""", low, 1), 0.85),
        harp=(broken("""G3+B3+E4+G4:6 F#3+B3+D4+F#4:6 G3+C4+E4+G4:6 G3+B3+D4+G4:6
                        A3+C4+E4+A4:6 G3+B3+E4+G4:6 A3+C4+F4+A4:6 A3+C4+D4+F#4:6""", up, 1), 0.8),
        violin=("G4:6 | F#4:6 | E4:6 | D4:6 | E4:6 | E4:6 | F4:6 | F#4:6", 0.8),
        viola=("B3:6 | B3:6 | C4:6 | B3:6 | C4:6 | B3:6 | C4:6 | A3:3 C4:3", 0.8),
        cello=("E3:6 | D3:6 | C3:6 | B2:6 | A2:6 | G2:6 | F2:6 | D3:6", 0.85),
        bass=("E1:6 | D2:6 | C2:6 | B1:6 | A1:6 | G1:6 | F1:6 | D2:6", 0.65))  # fmt: skip
    p.section(
        8, 0.55, 0.06,
        tune=("""D5+B5:3 A5:2 G5:1 | C#5+B5:3 A5:3 | G5:3 F#5:2 E5:1 | D5:5 r:1 |
                 D5+B5:3 D6:2 A5:1 | G5:3 E5+C6:3 | C6:2 B5:1 A5:2 G5:1 | A5:3 F#5:3""", 1),
        left=(broken(chords_a, low, 1), 0.9), harp=(harp_a, 0.85),
        psaltery=("r:6 r:6 | r:3 B4:1 G5:2 | D5:6 | r:6 r:6 | r:3 E5:1 G5:2 | D5:6", 0.8),
        violin=("B4:6 | C#5:6 | B4:6 | B4:3 D5:3 | D5:6 | C5:6 | A4:6 | G4:3 F#4:3", 0.9),
        viola=("D4:6 | E4:6 | G4:6 | G4:6 | G4:6 | G4:6 | E4:6 | D4:6", 0.9),
        cello=("G2:3 D3:3 | G2:3 E3:3 | E3:3 B2:3 | C3:3 G3:3 | B2:3 D3:3 | C3:3 E3:3 | A2:3 C3:3 | D3:6", 0.9),
        bass=("G1:6 | -:6 | E1:6 | C2:6 | B1:6 | C2:6 | A1:6 | D2:6", 0.7),
        horn=("r:6 r:6 r:6 | r:3 D4:1 A4:2 | G4:6 | r:6 r:6 r:6", 0.5))  # fmt: skip
    p.section(
        8, 0.38, 0.28,
        tune=("""E5:3 G5:3 | F#5:3 D5:3 | C5:3 E5:2 D5:1 | B4:6 | D5:3 A5:2 G5:1 | B5:3 A5:3 | G5:6 | r:6""", 1),
        left=(broken("C3+G3+E4:6 B2+F#3+D4:6 A2+E3+C4:6 G2+D3+B3:6 E2+B2+G3:6 A2+E3+C#4:6 G2+D3+B3:6 G2+D3+A3:6", low, 1), 0.8),
        harp=(broken("""G3+C4+E4+B4:6 F#3+B3+D4+A4:6 A3+C4+E4+G4:6 G3+B3+D4+G4:6
                        G3+B3+E4+F#4:6 G3+C#4+E4+A4:6 G3+B3+D4+A4:6 G3+B3+D4+G4:6""", up, 1), 0.7),
        violin=("G4:6 | F#4:6 | E4:6 | D4:6 | E4:6 | E4:6 | D4:6 | -:6", 0.7),
        viola=("E4:6 | D4:6 | C4:6 | B3:6 | B3:6 | C#4:6 | B3:6 | -:6", 0.7),
        cello=("C3:6 | B2:6 | A2:6 | G2:6 | E2:6 | A2:6 | G2:6 | -:6", 0.7),
        bass=("C2:6 | B1:6 | A1:6 | G1:6 | E1:6 | A1:6 | G1:6 | -:6", 0.55))  # fmt: skip
    return p, 31


def high_meadow():
    """A slow three-four for zither and harp, A major, as if from a bench outside a hut."""
    p = Piece("HighMeadow", 88, 3, 37)
    tune_a = """E4:1 B4:0.5 A4:1.5 | C#5:2 B4:1 | A4:1 F#4:1 A4:1 | G#4:2 B4:1 |
                A4:1 C#5:1 A4:1 | F#4:1.5 E4:0.5 D4:1 | D4:1 F#4:1 G#4:1 | A4:3"""
    tune_b = """F#4:1 A4:1 D5:1 | E5:1.5 D5:0.5 A4:1 | B4:2 G4:1 | C#5:1 B4:1 A4:1 |
                A4:1 F#4:1 D4:1 | D4:1 F#4:1 B4:1 | G#4:2 B4:1 | E4:3"""
    waltz_a = """A2:1 E3+A3+C#4:1 E3+A3+C#4:1 | C#3:1 E3+A3+E4:1 E3+A3+E4:1 | D3:1 F#3+A3+D4:1 F#3+A3+D4:1 |
                 E3:1 G#3+B3+D4:1 G#3+B3+D4:1 | F#2:1 F#3+A3+C#4:1 F#3+A3+C#4:1 | D3:1 F#3+A3+D4:1 F#3+A3+D4:1 |
                 B2:1 F#3+A3+D4:1 E3+G#3+D4:1 | A2:1 E3+A3+C#4:1 r:1"""
    waltz_b = """D3:1 F#3+A3+D4:1 F#3+A3+D4:1 | F#2:1 A3+D4+F#4:1 A3+D4+F#4:1 | G2:1 G3+B3+D4:1 G3+B3+D4:1 |
                 A2:1 G3+C#4+E4:1 G3+C#4+E4:1 | F#2:1 A3+D4:1 A3+D4:1 | B2:1 F#3+A3+D4:1 F#3+A3+D4:1 |
                 E3:1 G#3+B3+D4:1 G#3+B3+D4:1 | E3:1 G#3+B3+D4:1 r:1"""
    strings_a = dict(
        violin=("C#5:3 | C#5:3 | A4:3 | B4:3 | A4:3 | A4:3 | A4:2 G#4:1 | A4:3", 0.6),
        viola=("E4:3 | E4:3 | F#4:3 | E4:3 | C#4:3 | D4:3 | D4:3 | C#4:3", 0.6),
        cello=("A2:3 | C#3:3 | D3:3 | E3:3 | F#3:3 | D3:3 | B2:2 E3:1 | A2:3", 0.65))  # fmt: skip
    strings_b = dict(
        violin=("A4:3 | A4:3 | B4:3 | A4:3 | A4:3 | A4:3 | B4:3 | G#4:3", 0.7),
        viola=("F#4:3 | F#4:3 | D4:3 | E4:3 | D4:3 | D4:3 | D4:3 | D4:3", 0.7),
        cello=("D3:3 | F#3:3 | G3:3 | A3:3 | F#3:3 | B2:3 | E3:3 | -:3", 0.75))  # fmt: skip
    p.section(4, 0.42, harp=("A2:1 E3+A3+C#4:1 r:1 | A2:1 E3+A3+C#4:1 r:1 | D3:1 F#3+A3+D4:1 r:1 | E3:1 G#3+B3+D4:1 r:1", 0.9),
              zither=("r:3 r:3 r:3 | r:1 E4:1 G#4:1", 0.8))  # fmt: skip
    p.section(8, 0.5, zither=(tune_a, 1), harp=(waltz_a, 0.75))
    p.section(8, 0.52, 0.16, zither=(tune_b, 1), harp=(waltz_b, 0.75), **strings_b)
    p.section(8, 0.54, zither=([(tune_a, 1), (tune_a.replace("4:", "3:").replace("5:", "4:"), 0.45)]), harp=(waltz_a, 0.8),
              psaltery=("r:3 | r:1 E5:1 A5:1 | r:3 | r:1 E5:1 G#5:1 | r:3 | r:1 A5:1 F#5:1 | r:3 | E5:1 A5:2", 0.8), **strings_a)  # fmt: skip
    p.section(
        8, 0.5, 0.18, zither=(tune_b, 0.9), harp=(waltz_b, 0.75),
        fiddle=("D5:3 | C#5:1.5 D5:0.5 F#5:1 | G5:2 D5:1 | E5:3 | D5:2 A4:1 | B4:1 D5:1 F#5:1 | E5:3 | D5:2 B4:1", 0.8), **strings_b)  # fmt: skip
    p.section(8, 0.44, 0.30, zither=(tune_a, 0.95), harp=(waltz_a, 0.7),
              horn=("r:3 r:3 r:3 r:3 | r:3 r:3 | r:3 | E4:1 B4:0.5 A4:1.5", 0.42), **strings_a)  # fmt: skip
    p.section(4, 0.34, 0.3, zither=("r:3 | E4:1 B4:1 A4:1 | C#5+A4:3 | -:3", 0.9), harp=("A2+E3:3 | D3+A3:3 | A2+E3+C#4:3 | -:3", 0.8),
              cello=("A2:3 | D3:3 | A2:3 | -:3", 0.6), viola=("C#4:3 | D4:3 | C#4:3 | -:3", 0.5))  # fmt: skip
    return p, 33


def white_falls():
    """Coming round the point to the Giessbach. B flat major, harp falling in threes, and the widest harmony of the score."""
    p = Piece("WhiteFalls", 66, 4, 41)
    fall = [3, 2, 1, 2, 1, 0]
    one = """Bb3+D4+F4+C5:4 A3+C4+F4+C5:4 Bb3+D4+G4+D5:4 G3+Bb3+Eb4+G4:4
             Bb3+D4+F4+Bb4:4 G3+Bb3+Eb4+D5:4 G3+C4+Eb4+Bb4:4 A3+C4+F4+C5:4"""
    two = """Bb3+D4+G4+D5:4 A3+D4+F4+D5:4 G3+Bb3+Eb4+Bb4:4 F3+Bb3+D4+F4:4
             Ab3+C4+Eb4+C5:4 G3+Bb3+Eb4+G4:4 F3+Bb3+C4+F4:4 F3+A3+C4+F4:4"""
    third = 1 / 3

    def cascade(chords):
        notes = broken(chords, fall, 1)
        # Six notes to two beats: written long, played three to the beat.
        words = []
        for word in chords.replace("|", " ").split():
            names = word.split(":")[0].split("+")
            words += [names[fall[i % 6]] for i in range(12)]
        assert len(words) == 3 * len(notes.split())
        return " ".join(f"{w}:{third:.12f}" for w in words)

    p.section(4, 0.36, harp=(cascade("Bb3+D4+F4+C5:4 Bb3+D4+F4+C5:4 Bb3+Eb4+G4+C5:4 Bb3+Eb4+G4+C5:4"), 0.9),
              left=("Bb1+F2:4 -:4 | Bb1+G2:4 -:4", 0.7), bass=("Bb1:4 -:4 -:4 -:4", 0.6),
              horn=("r:4 | r:4 | F3:1 C4:1 Bb3:2 | D4:3 r:1", 0.55))  # fmt: skip
    p.section(
        8, 0.46, 0.05,
        tune=("""F4:1.5 C5:0.5 Bb4:2 | C5:3 A4:1 | Bb4:2 D5:1 F5:1 | G5:3 F5:1 |
                 F5:1.5 D5:0.5 Bb4:2 | G4:2 Bb4:1 D5:1 | Eb5:2 D5:1 C5:1 | C5:4""", 1),
        left=("""Bb1+F2:2 D3:2 | A1+F2:2 C3:2 | G1+D2:2 Bb2:2 | Eb2+Bb2:2 G3:2 |
                 D2+Bb2:2 F3:2 | Eb2+Bb2:2 G3:2 | C2+G2:2 Eb3:2 | F2+C3:2 A3:2""", 0.8),
        harp=(cascade(one), 0.75),
        cello=("Bb2:4 | A2:4 | G2:4 | Eb3:4 | D3:4 | Eb3:4 | C3:4 | F2:4", 0.7),
        bass=("Bb1:4 | A1:4 | G1:4 | Eb2:4 | D2:4 | Eb2:4 | C2:4 | F1:4", 0.6),
        viola=("D4:4 | C4:4 | D4:4 | Eb4:4 | D4:4 | Bb3:4 | Eb4:4 | C4:4", 0.6))  # fmt: skip
    p.section(
        8, 0.64, 0.14,
        tune=("""D5:2 G5:2 | F5:3 D5:1 | Eb5:1.5 D5:0.5 Bb4:2 | D5:4 |
                 C5+Eb5:2 Eb5+Ab5:2 | G5:3 Eb5:1 | F5:2 G5:2 | A5+F5:4""", 1),
        left=("""G1+D2:2 Bb2:2 | F1+D2:2 A2:2 | Eb2+Bb2:2 G3:2 | D2+Bb2:2 F3:2 |
                 Ab1+Eb2:2 C3:2 | G1+Eb2:2 Bb2:2 | F1+C2:2 Bb2:2 | F1+C2:2 A2:2""", 0.9),
        harp=(cascade(two), 0.8),
        violin=("D5:4 | D5:4 | Bb4:4 | Bb4:4 | C5:4 | Bb4:2 G5:2 | F5:2 G5:2 | A5:4", 0.95),
        viola=("G4:4 | A4:4 | G4:4 | F4:4 | Eb4:4 | Eb4:4 | F4:4 | F4:4", 0.95),
        cello=("Bb3:4 | A3:4 | Eb3:4 | D3:4 | Ab2:4 | G2:4 | F2:4 | F2:2 C3:2", 0.95),
        bass=("G1:4 | F1:4 | Eb2:4 | D2:4 | Ab1:4 | G1:4 | F1:4 | -:4", 0.8),
        horn=("r:4 r:4 | r:4 | F3:1 C4:1 Bb3:2 | r:4 r:4 | r:4 | F4:4", 0.6))  # fmt: skip
    p.section(
        8, 0.68, 0.10,
        tune=("""F5+Bb4:1.5 C6:0.5 Bb5:2 | C6+A5:3 A5:1 | Bb5+D5:2 D6:1 F6:1 | G5+Eb6:3 D6:1 |
                 D6+F5:1.5 Bb5:0.5 F5:2 | G5:2 Bb5:1 D6:1 | Eb6:2 D6:1 C6:1 | C6+F5:4""", 1),
        left=("""Bb1+F2:1 D3+F3:1 Bb3:2 | A1+F2:1 C3+F3:1 A3:2 | G1+D2:1 Bb2+D3:1 G3:2 | Eb2+Bb2:1 G3:1 Bb3:2 |
                 D2+Bb2:1 F3:1 Bb3:2 | Eb2+Bb2:1 G3:1 D4:2 | C2+G2:1 Eb3+G3:1 Bb3:2 | F2+C3:1 F3+A3:1 C4:2""", 0.9),
        harp=(cascade(one), 0.9),
        violin=("F5:1.5 C6:0.5 Bb5:2 | C6:3 A5:1 | Bb5:4 | G5:4 | F5:4 | G5:2 Bb5:2 | G5:4 | A5:4", 0.95),
        viola=("D4:4 | F4:4 | G4:4 | Bb4:4 | Bb4:4 | Bb4:4 | Eb4:4 | F4:4", 1),
        cello=("Bb2:2 F3:2 | A2:2 F3:2 | G2:2 D3:2 | Eb3:4 | D3:4 | Eb3:2 G3:2 | C3:4 | F3:2 F2:2", 1),
        bass=("Bb1:4 | A1:4 | G1:4 | Eb2:4 | D2:4 | Eb2:4 | C2:4 | F1:4", 0.85),
        horn=("Bb3:4 | r:4 | r:2 F3:1 C4:1 | Bb3:4 | D4:4 | r:4 | r:4 | F4:4", 0.62))  # fmt: skip
    p.section(
        8, 0.42, 0.30,
        tune=("Eb5:2 D5:1 Bb4:1 | G4:4 | D5:2 C5:1 Bb4:1 | F4:4 | r:4 | F4:1.5 C5:0.5 Bb4:2 | D5:4 | -:4", 1),
        left=("""Eb2+Bb2:2 G3:2 | Eb2+C3:2 G3:2 | D2+Bb2:2 F3:2 | Bb1+F2:2 D3:2 |
                 Eb2+Bb2:2 G3:2 | F2+C3:2 Eb3:2 | Bb1+F2:2 D3:2 | Bb1+F2:4""", 0.8),
        harp=(cascade("""Bb3+Eb4+G4+D5:4 G3+C4+Eb4+Bb4:4 Bb3+D4+F4+C5:4 Bb3+D4+F4+Bb4:4
                         Bb3+Eb4+G4+Bb4:4 Bb3+C4+Eb4+F4:4 Bb3+D4+F4+C5:4""") + " F3+Bb3+D4:4", 0.65),
        violin=("G4:4 | G4:4 | F4:4 | F4:4 | G4:4 | Eb4:4 | D4:4 | -:4", 0.7),
        viola=("Bb3:4 | C4:4 | Bb3:4 | D4:4 | Bb3:4 | C4:4 | Bb3:4 | -:4", 0.7),
        cello=("Eb3:4 | C3:4 | D3:4 | Bb2:4 | Eb3:4 | F2:4 | Bb2:4 | -:4", 0.75),
        bass=("Eb2:4 | C2:4 | D2:4 | Bb1:4 | Eb2:4 | F1:4 | Bb1:4 | -:4", 0.6),
        horn=("r:4 r:4 r:4 r:4 | F3:1 C4:1 Bb3:2 | r:4 | r:4 | r:4", 0.45))  # fmt: skip
    return p, 22


def afterglow():
    """The peaks keep the light after the lake has lost it. F major, the call whole at last on the alphorn."""
    p = Piece("Afterglow", 54, 4, 53)
    figure = [0, 1, 2, 3, 4, 3, 2, 1]
    call = "C4:1.5 G4:0.5 F4:2 | A4:3 r:1 | A4:1 F4:1 C4:2 | F4:4"
    p.section(4, 0.46, 0.2, horn=(call, 1), violin=("r:4 r:4 | r:4 | A4:4", 0.5), viola=("r:4 r:4 | r:4 | C4:4", 0.5),
              cello=("r:4 r:4 | F2:4 -:4", 0.6), bass=("r:4 r:4 | F1:4 -:4", 0.5))  # fmt: skip
    left_a = broken("""F2+C3+G3+A3+C4:4 D2+A2+F3+A3+C4:4 Bb2+F3+A3+D4+F4:4 C3+G3+C4+E4+G4:4
                       A2+F3+A3+C4+F4:4 Bb2+F3+Bb3+D4+F4:4 G2+D3+Bb3+D4+F4:4 C3+G3+Bb3+C4+E4:4""", figure, 0.5)
    p.section(
        8, 0.40, 0.10,
        tune=("""C5:1.5 G5:0.5 F5:2 | A5:3 G5:1 | F5:1.5 D5:0.5 F5:2 | G5:4 |
                 C5:1.5 A5:0.5 G5:2 | D6:2 C6:1 A5:1 | Bb5:1.5 A5:0.5 G5:1 F5:1 | G5:4""", 1),
        left=(left_a, 0.75),
        cello=("F2:4 | D3:4 | Bb2:4 | C3:4 | A2:4 | Bb2:4 | G2:4 | C3:4", 0.6),
        viola=("r:4 r:4 | D4:4 | E4:4 | F4:4 | D4:4 | D4:4 | E4:4", 0.55))  # fmt: skip
    p.section(
        8, 0.52, 0.16,
        tune=("""A5:2 F5:1 D5:1 | E5:3 C5:1 | D5:1.5 F5:0.5 Bb5:2 | A5:4 |
                 Bb5:1 A5:1 G5:1 D5:1 | F5:2 C5:2 | D5:1.5 F5:0.5 Db5:2 | C5:4""", 1),
        left=(broken("""D2+A2+D3+F3+A3:4 C2+A2+E3+A3+C4:4 Bb1+F2+D3+F3+Bb3:4 A1+F2+C3+F3+A3:4
                        G1+D2+Bb2+D3+G3:4 A1+F2+C3+F3+A3:4 Bb1+F2+D3+F3+Bb3:2 Bb1+F2+Db3+G3:2 C2+G2+C3+F3+Bb3:2 C2+G2+C3+E3+Bb3:2""", figure, 0.5), 0.75),
        harp=("r:4 | r:2 E4:0.5 A4:0.5 C5:1 | r:4 | r:2 F4:0.5 A4:0.5 C5:1 | r:4 | r:2 F4:0.5 A4:0.5 C5:1 | r:4 | r:4", 0.8),
        violin=("F4:4 | E4:4 | F4:4 | F4:4 | G4:4 | F4:4 | F4:4 | F4:2 E4:2", 0.85),
        viola=("A3:4 | A3:4 | Bb3:4 | C4:4 | Bb3:4 | C4:4 | D4:2 Db4:2 | C4:2 Bb3:2", 0.85),
        cello=("D3:4 | C3:4 | Bb2:4 | A2:4 | G2:4 | A2:4 | Bb2:4 | C3:4", 0.9),
        bass=("D2:4 | C2:4 | Bb1:4 | A1:4 | G1:4 | A1:4 | Bb1:4 | C2:4", 0.7))  # fmt: skip
    p.section(
        8, 0.62, 0.12,
        tune=("""C5+A5:1.5 G5:0.5 F5:2 | A5+F5:3 G5:1 | F5:1.5 D5:0.5 F5+Bb5:2 | G5+C6:4 |
                 C6:1.5 A5:0.5 G5:2 | F5+D6:2 C6:1 A5:1 | Bb5:1.5 A5:0.5 G5:1 F5:1 | G5:4""", 0.9),
        left=(left_a, 0.85),
        harp=(broken("""A4+C5+F5:4 A4+D5+F5:4 A4+D5+F5:4 G4+C5+E5:4 A4+C5+F5:4 Bb4+D5+F5:4 Bb4+D5+G5:4 Bb4+C5+E5:4""",
                     [None, None, None, None, 0, 1, 2, None], 0.5), 0.8),
        violin=("A4:2 C5:2 | D5:4 | D5:2 F5:2 | E5:4 | F5:4 | F5:4 | D5:4 | E5:2 C5:2", 1),
        viola=("F4:4 | F4:4 | F4:4 | G4:4 | F4:4 | F4:4 | G4:4 | G4:2 Bb4:2", 1),
        cello=("F2:2 C3:2 | D3:4 | Bb2:2 F3:2 | C3:2 G3:2 | A2:4 | Bb2:2 D3:2 | G2:4 | C3:4", 1),
        bass=("F1:4 | D2:4 | Bb1:4 | C2:4 | A1:4 | Bb1:4 | G1:4 | C2:4", 0.8),
        horn=("r:4 | r:4 | r:4 | C4:1.5 G4:0.5 F4:2 | A4:4 | r:4 | r:4 | r:4", 0.72))  # fmt: skip
    p.section(
        8, 0.40, 0.34,
        tune=("D5:2 F5:1 Bb5:1 | A5:4 | G5:2 F5:1 D5:1 | C5:4 | r:4 | r:4 | r:2 C5:1 G5:1 | F5:4", 1),
        left=(broken("""Bb1+F2+D3+F3+Bb3:4 A1+F2+C3+F3+A3:4 G1+D2+Bb2+F3+Bb3:4 F1+C2+A2+F3+A3:4
                        Bb1+F2+D3+F3+Bb3:4 Bb1+F2+Db3+G3+Bb3:4 F1+C2+A2+C3+F3:4""", figure, 0.5) + " F1+C2+A2:4", 0.7),
        violin=("F4:4 | F4:4 | D4:4 | C4:4 | F4:4 | G4:4 | A4:4 | -:4", 0.75),
        viola=("Bb3:4 | C4:4 | Bb3:4 | A3:4 | D4:4 | Db4:4 | C4:4 | -:4", 0.75),
        cello=("Bb2:4 | A2:4 | G2:4 | F2:4 | Bb2:4 | -:4 | F2:4 | -:4", 0.8),
        bass=("Bb1:4 | A1:4 | G1:4 | F1:4 | Bb1:4 | -:4 | F1:4 | -:4", 0.65),
        horn=("r:4 r:4 r:4 r:4 | C4:1.5 G4:0.5 F4:2 | -:2 r:2 | A4:4 | -:2 r:2", 0.6))  # fmt: skip
    return p, 29


def night_lake():
    """Hardly anything. Piano alone over a low string note, E minor, with room for the owl."""
    p = Piece("NightLake", 47, 4, 67)
    figure = [0, None, 1, None, 2, None, None, None]
    p.section(
        8, 0.32, 0.12,
        tune=("""B4:1.5 F#5:0.5 E5:2 | G5:4 | B4:1 C5:1 E5:2 | D5:4 |
                 B4:1.5 G5:0.5 F#5:2 | E5:2 G5:1 B5:1 | A5:1.5 F#5:0.5 D5:2 | E5:2 D#5:2""", 1),
        left=(broken("""E2+B2+G3:4 C2+G2+E3:4 A2+E3+B3:4 B2+F#3+A3:4 G2+D3+B3:4 C3+G3+B3:4 D3+A3+C4:4 B2+F#3+B3:4""", figure, 0.5), 0.8),
        cello=("E2:4 | -:4 | A2:4 | B2:4 | G2:4 | C3:4 | D3:4 | B2:4", 0.5),
        bass=("E1:4 | -:4 | A1:4 | B1:4 | G1:4 | C2:4 | D2:4 | B1:4", 0.5))  # fmt: skip
    p.section(
        8, 0.38, 0.16,
        tune=("""D5:2 B5:2 | A5:3 F#5:1 | E5:1 A5:1 G5:1 E5:1 | B4:4 |
                 G5:1.5 E5:0.5 C5:2 | C5:1 E5:1 F#5:1 A5:1 | F#5:3 D5:1 | E5:4""", 1),
        left=(broken("""G2+D3+B3:4 F#2+D3+A3:4 A2+E3+C4:4 E2+B2+G3:4 C3+G3+E4:4 A2+E3+C4:4 B2+F#3+D4:4 E2+B2+G3:4""", figure, 0.5), 0.8),
        harp=("r:4 | r:4 | r:4 | r:2 E4:0.5 G4:0.5 B4:1 | r:4 | r:4 | r:4 | r:2 G4:0.5 B4:0.5 E5:1", 0.7),
        violin=("D4:4 | D4:4 | C4:4 | B3:4 | C4:4 | C4:4 | B3:4 | B3:4", 0.6),
        viola=("B3:4 | A3:4 | A3:4 | G3:4 | G3:4 | A3:4 | A3:4 | G3:4", 0.6),
        cello=("G2:4 | F#2:4 | A2:4 | E3:4 | C3:4 | A2:4 | B2:4 | E2:4", 0.65),
        bass=("G1:4 | F#1:4 | A1:4 | E1:4 | C2:4 | A1:4 | B1:4 | E1:4", 0.55))  # fmt: skip
    p.section(
        8, 0.30, 0.36,
        tune=("""B4:1.5 F#5:0.5 E5:2 | G5:4 | r:4 | A4:1 B4:1 D5:2 | C5:2 B4:2 | r:4 | B4:1.5 F#5:0.5 E5:2 | -:4""", 1),
        left=(broken("""E2+B2+G3:4 C2+G2+E3:4 A2+E3+C4:4 F#2+D3+A3:4 A2+E3+G3:4 B2+F#3+A3:4 E2+B2+G3:4""", figure, 0.5) + " E2+B2:4", 0.8),
        violin=("r:4 r:4 | E4:4 | D4:4 | C4:4 | B3:2 D#4:2 | E4:4 | -:4", 0.5),
        viola=("r:4 r:4 | C4:4 | A3:4 | A3:4 | A3:4 | B3:4 | -:4", 0.5),
        cello=("E2:4 | C3:4 | A2:4 | F#2:4 | A2:4 | B2:4 | E2:4 | -:4", 0.55),
        bass=("E1:4 | C2:4 | A1:4 | F#1:4 | A1:4 | B1:4 | E1:4 | -:4", 0.5),
        horn=("r:4 r:4 | r:4 r:4 | r:4 r:4 | B3:1 F#4:1 E4:2 | -:4", 0.3))  # fmt: skip
    return p, 28


PIECES = [first_light, open_water, high_meadow, white_falls, afterglow, night_lake]
