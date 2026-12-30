"""Packs the ground layers, the sackcloth and the shared noise the shaders read.

    python textures.py <folder of Poly Haven 1k jpgs> <Resources folder>

Each layer becomes two files: `ground-<name>.jpg` (colour) and
`ground-<name>-n.jpg` (normal in red and green, roughness in blue), so a layer
costs the shader two reads instead of three.

Needs numpy, scipy and pillow.
"""
import sys
import numpy as np
from PIL import Image
from scipy.spatial import cKDTree

SRC, OUT = sys.argv[1], sys.argv[2]
LAYERS = {"sand": "dense_sand", "grass": "forrest_ground_01",
          "soil": "brown_mud_leaves_01", "rock": "rock_boulder_dry", "earth": "farm_soil"}
for name, source in LAYERS.items():
    Image.open(f"{SRC}/{source}_diff.jpg").convert("RGB").save(f"{OUT}/ground-{name}.jpg", quality=88)
    normal = np.asarray(Image.open(f"{SRC}/{source}_nor_gl.jpg").convert("RGB")).copy()
    normal[..., 2] = np.asarray(Image.open(f"{SRC}/{source}_rough.jpg").convert("L"))
    Image.fromarray(normal).save(f"{OUT}/ground-{name}-n.jpg", quality=90, subsampling=0)

# What the sack and the straps are made of, in the same two files. They are never seen from
# closer than two steps, so half the size will do.
def half(name, mode="RGB"):
    return Image.open(f"{SRC}/hessian_380_{name}.jpg").convert(mode).resize((512, 512), Image.LANCZOS)
half("diff").save(f"{OUT}/sack.jpg", quality=86)
lean = np.asarray(half("nor_gl")) / 127.5 - 1
lean = np.dstack([(lean / np.linalg.norm(lean, axis=2)[..., None])[..., :2] * 0.5 + 0.5, np.asarray(half("rough", "L")) / 255])
Image.fromarray((lean * 255).round().astype(np.uint8)).save(f"{OUT}/sack-n.jpg", quality=88, subsampling=0)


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


def walls(cells, seed, lean, amount, n=512):
    """1 on the walls between bubbles, falling to 0 in the middle of each. Repeats.

    `lean`: two pictures that push the walls about, so that none of them is straight."""
    grid = np.stack(np.meshgrid(np.arange(cells), np.arange(cells)), -1).reshape(-1, 2)
    middles = (grid + 0.5 + np.random.default_rng(seed).uniform(-0.42, 0.42, grid.shape)) / cells % 1.0
    y, x = np.mgrid[0:n, 0:n] / n
    at = np.stack([x + (lean[0] - 0.5) * amount, y + (lean[1] - 0.5) * amount], -1).reshape(-1, 2) % 1.0
    near = cKDTree(middles, boxsize=1.0).query(at, k=2)[0]
    return np.exp(-(near[:, 1] - near[:, 0]) * cells * 3.2).reshape(n, n)


def even(h):
    """The same picture with as much of every shade as of any other. Whatever is
    lighter than 0.7 is then three tenths of it, which is what lets a shader ask for
    foam by how much of the water it is to cover."""
    return (np.argsort(np.argsort(h.ravel(), kind="stable"), kind="stable") / (h.size - 1)).reshape(h.shape)


# red: billows for clouds. green: fine grain. blue: ripples for the sea.
noise = np.dstack([tiling(4, 1, 7, 0.55), tiling(16, 2, 5), 1 - np.abs(tiling(8, 3, 4) * 2 - 1)])
Image.fromarray((noise * 255).astype(np.uint8)).save(f"{OUT}/noise.png")

# The sea's surface. red and green: which way it leans, two scales of ripple. blue:
# foam, a net of bubbles within bubbles, thicker in some places than in others.
h = tiling(6, 5, 6, 0.52) * 1.0
gy, gx = (np.roll(h, -1, 0) - np.roll(h, 1, 0)), (np.roll(h, -1, 1) - np.roll(h, 1, 1))
k = 16.0; v = np.dstack([-gx * k, -gy * k, np.ones_like(h)]); v /= np.linalg.norm(v, axis=2)[..., None]
one, other = tiling(3, 21, 5, 0.55), tiling(3, 22, 5, 0.55)
foam = even(walls(5, 23, (one, other), 0.16) + 0.55 * walls(13, 24, (other, one), 0.10)
            + 0.30 * walls(34, 25, (one, other), 0.05) + 0.85 * tiling(4, 26, 4, 0.6))
v = np.dstack([v[..., :2] * 0.5 + 0.5, foam])
Image.fromarray((v * 255).astype(np.uint8)).save(f"{OUT}/ripples.png")
