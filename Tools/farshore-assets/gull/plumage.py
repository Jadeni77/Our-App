"""What the feathers of a grown herring gull are coloured like.

The picture has a strip for each kind of feather, all of them made out of one feather of the model: the rib and the
barbs are that one's, the colours are those of the kind. From the root of the vane at the top to its tip.
"""
import numpy as np
from scipy.ndimage import gaussian_filter

from mesh import smooth

# All of them are darker than on a gull: on a sunny beach the game shows everything lighter than this white as plain
# white. A white bird would have no shape there, and its grey back would be as white as the rest.
WHITE, GREY, BLACK, PALE = (np.array(c, float) for c in ((197, 196, 193), (122, 128, 134), (34, 34, 37), (174, 176, 177)))
YELLOW, FLESH = (np.array(c, float) for c in ((190, 148, 60), (178, 136, 123)))         # its bill, and its legs
# The two outermost of the hand, the three next to them, the two next to those, the rest of the long ones, those that
# cover them from above, the tail and whatever else is white, the long ones from below, and those next to the body.
KINDS = ("outer", "next", "inner", "trailing", "covert", "white", "under", "tertial")
WIDE, TALL, MODEL = 64, 512, 2


def coloured(kind, across, down):
    """`across` goes from -1 to 1 and `down` from 0, the root of the vane, to 1, its tip."""
    down = down - 0.05 * across ** 2                        # what goes across a feather goes in a bow

    def mix(one, other, much):
        return one * (1 - much)[..., None] + other * much[..., None]

    def all_over(colour):
        return colour + 0 * across[..., None]

    tip = smooth(0.93, 0.97, down)
    if kind == "outer":
        dark = mix(all_over(PALE), BLACK, smooth(0.30, 0.42, down - 0.05 * across))
        return mix(mix(dark, WHITE, smooth(0.79, 0.81, down) * (1 - smooth(0.88, 0.90, down))), WHITE, tip)
    if kind == "next":
        return mix(mix(all_over(GREY * 1.05), BLACK, smooth(0.52, 0.62, down - 0.06 * across)), WHITE, tip)
    if kind == "inner":
        light = mix(all_over(GREY * 1.02), WHITE, smooth(0.70, 0.78, down) * 0.75)
        return mix(mix(light, BLACK, smooth(0.78, 0.81, down) * (1 - smooth(0.90, 0.92, down))), WHITE,
                   smooth(0.91, 0.94, down))
    if kind == "trailing":
        return mix(all_over(GREY), WHITE, smooth(0.80, 0.86, down))
    if kind == "tertial":
        return mix(all_over(GREY), WHITE, smooth(0.74, 0.82, down))
    if kind == "covert":
        return mix(all_over(GREY), GREY * 1.10, smooth(0.80, 1.0, down))
    if kind == "under":
        return mix(all_over(PALE), WHITE, smooth(0.72, 0.84, down))
    return all_over(WHITE)


def strips(picture, outlines):
    """All the kinds, side by side."""
    edges, vane, end = outlines[MODEL]
    tall, wide = picture.shape[:2]
    bright = picture[..., :3].astype(float).mean(2)
    own = np.zeros((TALL, WIDE))
    for row in range(TALL):
        v = vane + (end - vane) * (row + 0.5) / TALL
        step = min(int(v * 100), 99)
        left, right = edges[step] * (1 - (v * 100 - step)) + edges[step + 1] * (v * 100 - step)
        x = (left + (right - left) * np.linspace(0.05, 0.95, WIDE)) * wide
        whole = x.astype(int)
        line = bright[min(int(v * tall), tall - 1)]
        own[row] = line[whole] * (1 - (x - whole)) + line[whole + 1] * (x - whole)
    own /= gaussian_filter(own, (40, 12))
    own = np.clip(1 + (own - 1) * 1.25, 0.72, 1.18)
    across, down = np.meshgrid(np.linspace(-1, 1, WIDE), (np.arange(TALL) + 0.5) / TALL)
    return np.concatenate([np.clip(coloured(kind, across, down) * own[..., None], 0, 255) for kind in KINDS], 1)


def place(kind, across, down):
    """Where in that picture a place of a feather is, all of it 0 to 1."""
    return (KINDS.index(kind) + 0.06 + 0.88 * across) / len(KINDS), 0.004 + 0.992 * down
