"""Packs the ground layers and the shared noise the shaders read.

    python textures.py <folder of Poly Haven 1k jpgs> <Resources folder>

Each layer becomes two files: `ground-<name>.jpg` (colour) and
`ground-<name>-n.jpg` (normal in red and green, roughness in blue), so a layer
costs the shader two reads instead of three.
"""
import sys
import numpy as np
from PIL import Image

SRC, OUT = sys.argv[1], sys.argv[2]
LAYERS = {"sand": "dense_sand", "grass": "forrest_ground_01",
          "soil": "brown_mud_leaves_01", "rock": "rock_boulder_dry"}
for name, source in LAYERS.items():
    Image.open(f"{SRC}/{source}_diff.jpg").convert("RGB").save(f"{OUT}/ground-{name}.jpg", quality=88)
    normal = np.asarray(Image.open(f"{SRC}/{source}_nor_gl.jpg").convert("RGB")).copy()
    normal[..., 2] = np.asarray(Image.open(f"{SRC}/{source}_rough.jpg").convert("L"))
    Image.fromarray(normal).save(f"{OUT}/ground-{name}-n.jpg", quality=90, subsampling=0)


def tiling(cells, seed, octaves, gain=0.5, n=512):
    """Gradient noise that repeats, by building it on a wrapped lattice."""
    rng, out, amp = np.random.default_rng(seed), np.zeros((n, n)), 1.0
    for _ in range(octaves):
        a = rng.uniform(0, 2 * np.pi, (cells, cells)); gx, gy = np.cos(a), np.sin(a)
        p = np.arange(n) * cells / n; i = p.astype(int); f = p - i
        u = f * f * f * (f * (f * 6 - 15) + 10)
        def corner(di, dj):
            ii, jj = (i + di) % cells, (i + dj) % cells
            return gx[np.ix_(ii, jj)] * (f - dj)[None, :] + gy[np.ix_(ii, jj)] * (f - di)[:, None]
        top = corner(0, 0) * (1 - u) + corner(0, 1) * u
        low = corner(1, 0) * (1 - u) + corner(1, 1) * u
        out += amp * (top * (1 - u)[:, None] + low * u[:, None])
        amp *= gain; cells *= 2
    lo, hi = np.percentile(out, [0.5, 99.5])
    return np.clip((out - lo) / (hi - lo), 0, 1)


# red: billows for clouds. green: fine grain. blue: ripples for the sea.
noise = np.dstack([tiling(4, 1, 7, 0.55), tiling(16, 2, 5), 1 - np.abs(tiling(8, 3, 4) * 2 - 1)])
Image.fromarray((noise * 255).astype(np.uint8)).save(f"{OUT}/noise.png")

# The sea's surface, as a normal map: two scales of ripple.
h = tiling(6, 5, 6, 0.52) * 1.0
gy, gx = (np.roll(h, -1, 0) - np.roll(h, 1, 0)), (np.roll(h, -1, 1) - np.roll(h, 1, 1))
k = 16.0; v = np.dstack([-gx * k, -gy * k, np.ones_like(h)]); v /= np.linalg.norm(v, axis=2)[..., None]
Image.fromarray(((v * 0.5 + 0.5) * 255).astype(np.uint8)).save(f"{OUT}/ripples.png")
