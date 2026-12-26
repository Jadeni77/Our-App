"""Authors the island: `farshore-02.png` (16-bit heights), `farshore-02-cover.png`
(what the ground is) and `farshore-02.things` (every tree, bush and stone).

    python island.py <Resources folder> [preview.jpg]

The island is drawn, not rolled: every headland, bay and peak below is placed
by hand in metres, and noise and erosion only roughen what was placed. Fixed
seeds throughout, so running it again gives the same island. Moving anything
moves every bush, spring and tree on it, because those are derived from this.

x runs east, z runs south, both 0...511 m. The sun sets to the west (-x), which
is why the landing beach faces that way.
"""
import sys
import numpy as np
from numba import njit
from PIL import Image
from scipy.ndimage import gaussian_filter, distance_transform_edt, label, map_coordinates, maximum_filter

N = 512
SCALE = 64.0      # metres at full white; IslandDefinition.heightScale
SEA = 12.0        # metres; IslandDefinition.seaLevel
LANDING = (240, 262)  # where you wash ashore; IslandDefinition.landing
zz, xx = np.mgrid[0:N, 0:N].astype(np.float64)


def noise(cell, seed, octaves=4, gain=0.5):
    """Smooth value noise, `cell` metres across at its largest."""
    rng, out, amp, total = np.random.default_rng(seed), np.zeros((N, N)), 1.0, 0.0
    for o in range(octaves):
        c = cell / 2 ** o
        n = int(N / c) + 4
        g = rng.standard_normal((n, n))
        out += amp * map_coordinates(g, [zz / c + 1, xx / c + 1], order=3, mode="nearest")
        total += amp
        amp *= gain
    return out / total


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def ellipse(cx, cz, rx, rz, turn=0.0):
    """Signed distance-ish field: negative inside, in rough metres."""
    c, s = np.cos(turn), np.sin(turn)
    x, z = (xx - cx) * c + (zz - cz) * s, -(xx - cx) * s + (zz - cz) * c
    return (np.hypot(x / rx, z / rz) - 1) * min(rx, rz)


def union(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b + (a - b) * h - k * h * (1 - h)


def carve(a, b, k):
    return -union(-a, b, k)


# ---- the outline -------------------------------------------------------------
land = ellipse(296, 236, 150, 148, 0.25)                       # the body
land = union(land, ellipse(180, 150, 104, 44, 0.42), 34)       # north-west headland
land = union(land, ellipse(222, 380, 104, 42, -0.42), 34)      # southern spit
land = union(land, ellipse(420, 150, 58, 74, 0.5), 30)         # north-east shoulder
land = carve(land, ellipse(118, 268, 104, 72, 0.06), 30)       # the bay
land = carve(land, ellipse(412, 372, 58, 34, -0.7), 22)        # eastern cove
land += noise(58, 3, 4) * 11 + noise(16, 4, 3) * 2.2           # a coast, not a curve
stacks = np.minimum.reduce([ellipse(70, 170, 9, 6, 0.4), ellipse(56, 184, 6, 5),
                            ellipse(150, 432, 7, 9, 0.2), ellipse(470, 300, 10, 7, 0.9)])
stacks += noise(9, 9, 3) * 1.8

inland = np.maximum(-land, 0)                                  # metres from the sea
offshore = np.maximum(land, 0)

# ---- where it is a beach and where it is a cliff -----------------------------
beach = np.maximum.reduce([
    smooth(112, 58, np.hypot(xx - 190, (zz - 262) * 0.80)),    # the landing bay
    smooth(76, 34, np.hypot(xx - 392, zz - 352)),              # the eastern cove
    smooth(70, 30, np.hypot(xx - 246, zz - 420)) * 0.8])
cliff = np.clip(smooth(230, 90, zz + noise(60, 21) * 26) + smooth(400, 452, xx) * 0.8, 0, 1) * (1 - beach)

# ---- the shape of the land ---------------------------------------------------
rise = 1.6 + inland * 0.055                                    # a gentle back-shore
coast_step = smooth(0, 7, inland) * (1.4 + cliff * 12.0)       # cliffs come up fast
sand = 0.045 * np.minimum(inland, 34) + 0.10 * np.maximum(inland - 34, 0) ** 0.85
meadow = noise(74, 31, 3) * 2.6 + noise(26, 32, 3) * 0.9


def peak(cx, cz, h, r, sharp):
    return h * np.exp(-(np.hypot(xx - cx, zz - cz) / r) ** sharp)


wx, wz = noise(70, 41, 3) * 13, noise(70, 42, 3) * 13          # bend the ridges
xs, zs = xx, zz
xx, zz = xx + wx, zz + wz
mount = (peak(338, 158, 33, 66, 1.35) + peak(392, 178, 17, 48, 1.5) + peak(286, 122, 14, 46, 1.6)
         + peak(206, 142, 10, 42, 1.8) + peak(300, 300, 8, 60, 2.0) + peak(236, 372, 6, 38, 2.0))
xx, zz = xs, zs
ridge = 1 - np.abs(noise(62, 51, 5, 0.55)) * 1.7
mount = mount * (0.80 + 0.30 * np.clip(ridge, -0.4, 1))

height = rise + coast_step + mount * smooth(4, 60, inland) + meadow * smooth(8, 46, inland)
height = height * (1 - beach * smooth(66, 20, inland)) + (0.15 + sand) * beach * smooth(66, 20, inland)
# A clearing behind the beach: level enough to stand, build and look out from.
flat = smooth(36, 12, np.hypot(xx - LANDING[0], zz - LANDING[1]))
height = height * (1 - flat * 0.8) + 2.1 * flat * 0.8

floor = -(0.9 + 0.085 * offshore + 0.0022 * offshore ** 2)     # shelf, then away
floor = np.maximum(floor + noise(40, 61, 3) * 0.5 * smooth(6, 40, offshore), -SEA + 0.4)
base = np.where(land < 0, height, floor)
base = np.where((land < 5) & (land > -5), gaussian_filter(base, 1.6), base)
# Stacks: what is left of a headland. Sheer from the water, broken at the top.
column = (8.2 + noise(8, 71) * 4.5) * smooth(0, 2.4, -stacks) + noise(4, 72, 2) * 1.3 * smooth(1, 3, -stacks)
base = np.where(stacks < 0, np.maximum(base, column), base)
z = base + SEA


# ---- rain --------------------------------------------------------------------
@njit(cache=True)
def erode(h, drops, seed, sea):
    np.random.seed(seed)
    n = h.shape[0]
    flow = np.zeros_like(h)
    for _ in range(drops):
        x, y = np.random.random() * (n - 3) + 1, np.random.random() * (n - 3) + 1
        dx = dy = sed = 0.0
        speed, water = 1.0, 1.0
        for _ in range(70):
            i, j = int(y), int(x)
            if i < 2 or j < 2 or i >= n - 4 or j >= n - 4:
                break
            u, v = x - j, y - i
            a, b, c, d = h[i, j], h[i, j + 1], h[i + 1, j], h[i + 1, j + 1]
            here = (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v
            if here < sea - 0.4:
                break
            gx, gy = (b - a) * (1 - v) + (d - c) * v, (c - a) * (1 - u) + (d - b) * u
            dx, dy = dx * 0.28 - gx * 0.72, dy * 0.28 - gy * 0.72
            l = (dx * dx + dy * dy) ** 0.5
            if l < 1e-6:
                break
            dx, dy = dx / l, dy / l
            nx, ny = x + dx, y + dy
            ni, nj = int(ny), int(nx)
            if ni < 1 or nj < 1 or ni >= n - 2 or nj >= n - 2:
                break
            nu, nv = nx - nj, ny - ni
            there = ((h[ni, nj] * (1 - nu) + h[ni, nj + 1] * nu) * (1 - nv)
                     + (h[ni + 1, nj] * (1 - nu) + h[ni + 1, nj + 1] * nu) * nv)
            drop = there - here
            can = max(-drop, 0.006) * speed * water * 3.2
            flow[i, j] += water
            if sed > can or drop > 0:
                put = min(drop, sed) if drop > 0 else (sed - can) * 0.28
                sed -= put
                h[i, j] += put * (1 - u) * (1 - v); h[i, j + 1] += put * u * (1 - v)
                h[i + 1, j] += put * (1 - u) * v; h[i + 1, j + 1] += put * u * v
            else:
                take = min((can - sed) * 0.085, -drop)
                sed += take
                for oi in range(-2, 4):
                    for oj in range(-2, 4):
                        w = max(0.0, 2.9 - ((oj - u) ** 2 + (oi - v) ** 2) ** 0.5) / 25.0
                        h[i + oi, j + oj] -= take * w
            speed = max(0.05, speed * speed - drop * 3.6) ** 0.5
            water *= 0.985
            x, y = nx, ny
    return flow


before = z.copy()
flow = erode(z, 170_000, 7, SEA)
keep = np.clip(beach * smooth(70, 26, inland) + flat, 0, 1)    # rain spares the beach
z = before + (z - before) * (1 - keep) * 0.55              # gullies, not combs
z = np.where(land > 6, before, z)
z = gaussian_filter(z, 0.7)
z += noise(7, 81, 2) * 0.10 * smooth(SEA + 1.5, SEA + 5, z)
edge = smooth(0, 26, np.minimum.reduce([xx, zz, N - 1 - xx, N - 1 - zz]))
z = z * edge + 0.3 * (1 - edge)
z = np.clip(z, 0, SCALE)

# ---- what grows where --------------------------------------------------------
gz, gx = np.gradient(z)
slope = np.hypot(gx, gz)
above = z - SEA
wet = gaussian_filter(np.log1p(flow), 1.6); wet = np.clip(wet / np.percentile(wet[above > 0], 99), 0, 1)
soil = smooth(2.6, 5.0, above) * smooth(0.95, 0.45, gaussian_filter(slope, 1.5))
clump = smooth(-0.35, 0.55, noise(46, 91, 3) + wet * 0.7)
wood = soil * clump * smooth(46, 26, above) * (1 - flat * 0.9)
wood *= 1 - 0.85 * smooth(30, 12, np.hypot(xx - 292, zz - 262))   # the glade
rock = np.clip(smooth(0.55, 1.05, slope) + smooth(30, 44, above) * 0.55, 0, 1)
cover = np.dstack([wood, rock, wet])

out = sys.argv[1]
Image.fromarray(np.round(z / SCALE * 65535).astype(np.uint16)).save(f"{out}/farshore-02.png")
Image.fromarray(np.round(cover * 255).astype(np.uint8)).save(f"{out}/farshore-02-cover.png")
print(f"peak {above.max():.1f} m above the sea, {100 * (above > 0).mean():.0f}% land, "
      f"deepest {-above.min():.1f} m, landing at {above[LANDING[1], LANDING[0]]:.2f} m, "
      f"walkable (<45°) {100 * ((slope < 1) & (above > 0)).sum() / (above > 0).sum():.0f}%")

# ---- every tree, bush and stone ------------------------------------------------
KINDS = ["tall", "windbent", "bush", "shrub", "fern", "rock", "driftwood", "log", "shell", "stone"]
things = []                                                    # kind, x, z, turn, scale, variant
pick = np.random.default_rng(1117)


def at(field, x, y):
    if callable(field): return field(x, y)
    return map_coordinates(field, [np.atleast_1d(y), np.atleast_1d(x)], order=1, mode="nearest")


def scatter(kind, tries, chance, gap, low, high, away=()):
    """Darts thrown at the island. One sticks where `chance` allows it and
    nothing of its own sort is nearer than `gap`; `away` is what else to avoid
    and by how far."""
    x, y = pick.uniform(4, N - 5, tries), pick.uniform(4, N - 5, tries)
    good = pick.random(tries) < at(chance, x, y); x, y = x[good], y[good]
    room = at(gap, x, y) if isinstance(gap, np.ndarray) else np.full(len(x), float(gap))
    grid, cell, kept = {}, 4.0, 0
    for other in things:
        for k, r in away:
            if other[0] == KINDS.index(k): grid.setdefault((int(other[1] // cell), int(other[2] // cell)), []).append((other[1], other[2], r))
    for a, b, g in zip(x, y, room):
        i, j, s = int(a // cell), int(b // cell), int(max(g, 4) // cell) + 1
        if any((a - p) ** 2 + (b - q) ** 2 < max(r, 0 if r else 0) ** 2 if r else (a - p) ** 2 + (b - q) ** 2 < g * g
               for di in range(-s, s + 1) for dj in range(-s, s + 1) for p, q, r in grid.get((i + di, j + dj), ())): continue
        grid.setdefault((i, j), []).append((a, b, 0)); kept += 1
        things.append((KINDS.index(kind), a, b, pick.random(), low + (high - low) * pick.random() ** 1.3, pick.integers(0, 256)))
    print(f"  {kind}: {kept}")


from_camp = np.hypot(xx - LANDING[0], zz - LANDING[1])
clear = smooth(9, 17, from_camp)                               # room to live in
gentle = smooth(0.85, 0.45, gaussian_filter(slope, 1.2))
dry = smooth(2.0, 3.2, above)
high_and_dry = dry * gentle * clear
fringe = smooth(0.04, 0.24, wood) * smooth(0.62, 0.30, wood)
openland = smooth(0.20, 0.02, wood) * high_and_dry * smooth(40, 24, above)

# Two that are placed by hand: the tree you wake beside, and its answer across the camp.
for x, y, turn, size in [(254, 250, 0.62, 2.05), (229, 280, 0.15, 1.72)]:
    things.append((KINDS.index("windbent"), float(x), float(y), turn, size, 90))
scatter("windbent", 60000, fringe * high_and_dry * 0.9 + openland * 0.05, 10.0, 1.45, 2.2)
scatter("tall", 90000, smooth(0.34, 0.70, wood) * high_and_dry, 7.4 - 2.7 * wood, 1.55, 2.45, away=[("windbent", 6.0)])
scatter("bush", 60000, (fringe * 0.8 + openland * 0.10 + wood * 0.06) * high_and_dry, 5.0, 0.75, 1.35, away=[("tall", 2.2), ("windbent", 3.2)])
scatter("shrub", 80000, (fringe * 0.7 + openland * 0.13 + wood * 0.10) * high_and_dry, 3.4, 0.8, 1.5, away=[("tall", 1.6), ("windbent", 2.4), ("bush", 2.2)])
damp = np.clip(smooth(0.30, 0.75, wood) + wet * 0.35, 0, 1) * smooth(-0.5, 0.4, noise(19, 131, 2))
scatter("fern", 160000, damp * high_and_dry, 1.35, 0.7, 1.5, away=[("tall", 0.7), ("windbent", 1.0), ("bush", 1.2)])
under_cliffs = gaussian_filter(smooth(0.8, 1.3, slope), 5) * smooth(1.1, 0.6, slope)
tide = smooth(-1.6, -0.4, above) * smooth(2.6, 1.0, above) * smooth(0.25, 0.8, noise(34, 141, 2) + cliff * 0.7)
heaps = smooth(0.35, 0.9, noise(24, 151, 2))                   # stones lie where stones lie
scatter("rock", 90000, np.clip((under_cliffs * 0.7 + tide * 0.5 + openland * 0.05 + wood * 0.05 + rock * 0.05 * (above > 0.5)) * heaps, 0, 1) * smooth(5, 9, from_camp),
        2.6, 0.22, 1.15, away=[("tall", 1.8), ("windbent", 2.6)])
strand = smooth(0.55, 0.9, above) * smooth(1.9, 1.3, above) * smooth(0.35, 0.2, slope)
scatter("driftwood", 40000, strand * 0.12, 6.0, 0.8, 1.7)
scatter("log", 40000, (strand * 0.02 + smooth(0.5, 0.8, wood) * high_and_dry * 0.012) * smooth(7, 11, from_camp), 26.0, 0.8, 1.25, away=[("tall", 2.4)])
scatter("shell", 40000, strand * 0.10, 7.0, 0.8, 1.5)

# What can be picked up: more sticks, under the trees they fell from, and stones a hand
# can hold. Last of all, so that nothing before them has moved. Only where the grass does
# not hide them; and only where somebody can walk to, with a little to spare, because a
# stick on a ledge is a promise the island does not keep.
speckle = np.asarray(Image.open(f"{out}/noise.png").convert("RGB")) / 255.0


def grass(x, y):
    """How thick it stands there and a hand's breadth round it, 0 to 1. The game grows it
    blade by blade, and this is what it goes by: `fsGrows` in `PlantShaders.swift`."""
    def speckled(often, k, x, y):
        side = speckle.shape[0]
        return map_coordinates(speckle[..., k], [y * often * side - 0.5, x * often * side - 0.5], order=1, mode="grid-wrap")

    def grows(x, y):
        rise = np.hypot(at(z, x + 1, y) - at(z, x - 1, y), at(z, x, y + 1) - at(z, x, y - 1)) / 2
        red, green, blue = (speckled(0.071, k, x, y) for k in range(3))
        height = at(above, x, y)
        sandy = smooth(3.0, 1.5, height + (red - 0.5) * 1.5 + (speckled(0.0113, 0, x, y) - 0.5) * 1.2)
        rocky = smooth(0.17, 0.28, 1 - 1 / np.sqrt(1 + rise ** 2) + (green - 0.5) * 0.16 + (at(rock, x, y) - 0.5) * 0.10)
        woody = smooth(0.30, 0.62, at(wood, x, y) + (red - 0.5) * 0.55)
        turf = (1 - sandy) * (1 - rocky) * (1 - woody * 0.72) * (0.55 + 0.75 * green)
        return np.maximum(turf, sandy * (1 - rocky) * smooth(0.95, 1.7, height) * smooth(0.50, 0.78, blue) * 0.75)

    return sum(grows(x + a, y + b) for a, b in [(0, 0), (0.25, 0), (-0.25, 0), (0, 0.25), (0, -0.25)]) / 5


def seen(chance, grown):
    """That chance, and none of it where there is more grass than that."""
    return lambda x, y: at(np.clip(chance, 0, 1), x, y) * (grass(x, y) < grown)


walkable = (maximum_filter(slope, 3) < 1.0) & (above > 0.3)
parts, _ = label(walkable)
reached = (parts == parts[LANDING[1], LANDING[0]]) * smooth(7.5, 9, from_camp)     # and not in the fire you wake at
near = smooth(38, 24, from_camp)                               # some of each for the first day
litter = smooth(0.46, 0.62, wood) * high_and_dry
scatter("driftwood", 40000, seen((litter * 0.034 + strand * near * 0.05) * reached, 0.34), 7.0, 1.05, 1.55,
        away=[("driftwood", 6.0), ("tall", 0.8), ("rock", 1.2), ("log", 1.5)])
beach = smooth(0.35, 0.6, above) * smooth(2.3, 1.8, above)
scatter("stone", 40000, seen((beach * (0.02 + heaps * 0.14 + near * 0.18) + litter * 0.016) * reached, 0.24), 5.2, 0.11, 0.16,
        away=[("driftwood", 3.7), ("rock", 1.0), ("log", 1.5), ("tall", 0.8)])

row = np.zeros(len(things), dtype=[("kind", "u1"), ("turn", "u1"), ("scale", "u1"), ("variant", "u1"), ("x", "<f4"), ("z", "<f4")])
for i, (k, x, y, turn, size, v) in enumerate(things):
    row[i] = (k, int(turn * 255), int(round(size * 64)), v, x, y)
row.tofile(f"{out}/farshore-02.things")
print(f"  {len(row)} things, {row.nbytes // 1024} KB")

if len(sys.argv) > 2:
    light = np.array([-0.62, 0.62, 0.48]); n = np.dstack([-gx, np.ones_like(z), -gz]); n /= np.linalg.norm(n, axis=2)[..., None]
    lit = np.clip((n * (light / np.linalg.norm(light))).sum(2), 0, 1)[..., None] * 0.95 + 0.15
    col = np.zeros((N, N, 3)) + [0.40, 0.46, 0.24]
    def mix(c, m): return col * (1 - m[..., None]) + np.array(c) * m[..., None]
    col = mix([0.17, 0.27, 0.13], wood); col = mix([0.45, 0.43, 0.40], rock); col = mix([0.86, 0.77, 0.58], smooth(2.6, 1.2, above))
    deep = np.clip(-above / 9, 0, 1)[..., None]
    water = np.array([0.35, 0.72, 0.70]) * (1 - deep) + np.array([0.03, 0.17, 0.27]) * deep
    img = np.where((above < 0)[..., None], water, col * lit)
    img = (np.clip(img, 0, 1) ** 0.85)
    for k, x, y, _, size, _ in things:
        c = {0: (.10, .20, .08), 1: (.16, .22, .06), 2: (.24, .34, .10), 3: (.28, .38, .14), 5: (.5, .48, .45), 6: (.95, .35, .1), 7: (.5, .35, .2), 9: (.1, .4, .95)}.get(k)
        r = {0: 2, 1: 3, 5: 1, 6: 1, 9: 1}.get(k, 0)
        if c: img[int(y) - r:int(y) + r + 1, int(x) - r:int(x) + r + 1] = c
    Image.fromarray((img * 255).astype(np.uint8)).resize((1024, 1024), 3).save(sys.argv[2], quality=88)
