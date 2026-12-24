"""Frost, growing in from the edges of the screen when you are freezing.

    python frost.py <Resources folder>

Ice on glass grows as feathers: a stem, side branches at sixty degrees, and side
branches on those, each shorter than the one before it. So that is what is drawn,
a few hundred of them, all starting at an edge. Writes `frost.png`, white with
the ice in its alpha. Needs numpy, scipy and Pillow; nobody else's work is in it.
"""
import math
import pathlib
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import gaussian_filter

W, H, BIG = 1024, 472, 3
random.seed(11)
canvas = Image.new("L", (W * BIG, H * BIG), 0)
draw = ImageDraw.Draw(canvas)


def feather(x, y, angle, length, width, light, depth):
    """A stem that bends a little, with branches either side of it."""
    steps = max(int(length / 7), 2)
    step, bend = length / steps, random.uniform(-0.012, 0.012)
    for i in range(steps):
        t = i / steps
        nx, ny = x + math.cos(angle) * step, y + math.sin(angle) * step
        draw.line((x * BIG, y * BIG, nx * BIG, ny * BIG), fill=int(light * (1 - 0.55 * t)), width=max(int(width * (1 - 0.7 * t) * BIG), 1))
        x, y, angle = nx, ny, angle + bend
        if depth and i % (2 if depth == 2 else 1) == 0 and t > 0.06:
            reach = length * (0.36 if depth == 2 else 0.30) * (1 - t) ** 0.8 * random.uniform(0.7, 1.15)
            for side in (-1, 1):
                if random.random() < 0.9 and reach > 3:
                    feather(x, y, angle + side * math.radians(60 + random.uniform(-6, 6)), reach, width * 0.55, light * 0.80, depth - 1)


def edge():
    """A place on the rim, the way in from it, and how far ice gets from there:
    farthest in the corners, where glass is coldest."""
    along = random.random() * 2 * (W + H)
    if along < W: x, y, inward = along, -4, math.pi / 2
    elif along < W + H: x, y, inward = W + 4, along - W, math.pi
    elif along < 2 * W + H: x, y, inward = along - W - H, H + 4, -math.pi / 2
    else: x, y, inward = -4, along - 2 * W - H, 0
    corner = min(math.hypot(x - cx, y - cy) for cx in (0, W) for cy in (0, H)) / 260
    return x, y, inward, max(1.35 - corner, 0.35)


for _ in range(330):
    x, y, inward, reach = edge()
    feather(x, y, inward + random.gauss(0, 0.55), reach * random.uniform(45, 150), random.uniform(1.1, 2.2), random.uniform(120, 235), 2)

ice = np.asarray(canvas.resize((W, H), Image.LANCZOS), dtype=np.float32) / 255
# The haze between the feathers, thickest at the rim, and grainy like breath that
# has frozen where it landed.
yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
rim = np.minimum(np.minimum(xx, W - xx) / 150, np.minimum(yy, H - yy) / 95)
noise = np.random.default_rng(5)
grain = sum(gaussian_filter(noise.standard_normal((H, W)), s) * s for s in (1.2, 5, 18))
grain = (grain - grain.min()) / (grain.max() - grain.min())
haze = np.clip(1 - rim, 0, 1) ** 1.6 * (0.30 + 0.55 * grain)
glow = gaussian_filter(ice, 3.5) * 0.55
alpha = np.clip(ice * 0.85 + glow + haze * 0.75, 0, 1) * np.clip(1.25 - rim * 0.62, 0, 1)
out = np.full((H, W, 2), 255, dtype=np.uint8)
out[..., 1] = (np.clip(alpha, 0, 1) * 255).astype(np.uint8)
path = pathlib.Path(sys.argv[1]) / "frost.png"
Image.fromarray(out, "LA").save(path, optimize=True)
print(path.name, path.stat().st_size // 1024, "KB")
