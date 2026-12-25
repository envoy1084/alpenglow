"""Vegetable plots of Iseltwald, traced from SWISSIMAGE 10 cm (© swisstopo).

World X, Z in metres. The village builder digs the beds and the garden planting fills them.
"""

import numpy as np

# Middle lines of the beds, each BROAD metres wide.
BROAD = 1.2
BEDS = [
    # The large gardens below the road along the bay.
    [(-820.5, 494.0), (-817.5, 499.0)], [(-818.7, 493.3), (-815.9, 498.0)], [(-823.9, 495.4), (-821.6, 499.8)],
    [(-842.0, 508.5), (-837.6, 507.0)], [(-841.5, 510.8), (-837.0, 509.3)], [(-841.0, 513.0), (-836.5, 511.5)],
    [(-833.0, 503.0), (-830.5, 508.5)], [(-831.2, 502.2), (-828.6, 507.8)], [(-829.4, 501.6), (-826.8, 507.0)],
    [(-822.0, 503.0), (-820.0, 508.0)],
    # On the shore by the boat park.
    [(-695.2, 635.0), (-692.6, 636.2)], [(-694.8, 637.2), (-692.0, 638.3)], [(-687.6, 633.0), (-685.6, 639.0)],
    [(-685.9, 632.5), (-684.0, 638.0)], [(-689.3, 636.6), (-687.6, 640.6)],
    # Along the harbour, and behind the houses of the west shore.
    [(-723.0, 474.6), (-714.0, 469.6)], [(-721.5, 477.6), (-713.0, 472.2)],
    [(-917.3, 732.0), (-917.0, 737.0)], [(-915.6, 732.0), (-915.3, 736.8)], [(-912.4, 731.6), (-912.0, 736.2)],
    [(-910.6, 731.4), (-910.2, 735.6)], [(-889.4, 674.0), (-888.2, 681.0)], [(-884.0, 684.0), (-882.5, 687.0)],
]


def lengths(line, unit=2.4):
    """A bed as pieces no longer than `unit`: middle, direction and length of each."""
    a, b = np.array(line, float)
    whole = np.linalg.norm(b - a)
    count = max(1, round(whole / unit))
    for k in range(count):
        yield a + (b - a) * (k + 0.5) / count, (b - a) / whole, whole / count
