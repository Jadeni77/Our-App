"""The pattern of the hair: samples of the real coat out of the scan, laid over the whole animal the way its hair grows.

Small patches of them, each turned the right way, overlap, so that the pattern of ticks runs on without a seam.
"""
import numpy as np
from scipy.ndimage import binary_erosion, gaussian_filter
from scipy.spatial import cKDTree

import glb
import mesh

SIZE = 2048                         # points the picture of the deer is across
SAMPLE, SCALE = 1000, 2000          # points a sample is across, and how many of them go into a metre

# Which way the hair grows on each bone. On ears and tail it is the way the bone goes.
WAYS = dict(
    hips=(0, -0.45, -0.9), loin=(0, -0.3, -0.95), back=(0, -0.35, -0.94), chest=(0, -0.45, -0.9),
    neck1=(0, -0.75, -0.66), neck2=(0, -0.8, -0.6), neck3=(0, -0.75, -0.66), head=(0, 0.2, -0.98), jaw=(0, -0.1, -1),
    scapula=(0, -0.75, -0.66), humerus=(0, -0.95, -0.3), radius=(0, -1, -0.15), fore=(0, -1, -0.12),
    forepastern=(0, -1, 0.1), forehoof=(0, -1, 0.1), femur=(0, -0.7, -0.7), tibia=(0, -0.85, -0.5), hind=(0, -1, -0.1),
    hindpastern=(0, -1, 0.1), hindhoof=(0, -1, 0.1))
# Where the body is thin.
THIN = ("radius", "fore", "forepastern", "forehoof", "hind", "hindpastern", "hindhoof", "ear", "head", "jaw")


# ---- samples ---------------------------------------------------------------------------------------------------------

def samples(scan, scan_file):
    """The left and the right side of the scanned neck and shoulder, seen from straight ahead and without any light."""
    points, uv = scan.points.astype(float), scan.uv.astype(float)
    picture = np.asarray(glb.File(scan_file).pictures()[0])
    middle = np.array([0, 0.93, 0.10])
    near = scan.faces[np.linalg.norm(points[scan.faces[:, 0]] - middle, axis=1) < 0.42]
    backwards = np.array([0, -0.7, -0.7])                   # and down: roughly the way the hair grows there
    half = SAMPLE / SCALE / 2
    sides = []
    for sign in (1, -1):
        front = np.array([sign * 0.94, 0.0, 0.34])
        front /= np.linalg.norm(front)
        right = np.cross([0, 1.0, 0], front)
        right /= np.linalg.norm(right)
        up = np.cross(front, right)
        corner = middle @ right - half, middle @ up - half
        place, depth = mesh.flat(points, near, uv, right, up, front, corner, (SAMPLE, SAMPLE), SCALE)
        sides.append(sample(picture, place, depth, (backwards @ right, -(backwards @ up))))
    patterns, ways, usable = (np.stack(both) for both in zip(*sides))
    return dict(patterns=patterns, ways=ways, usable=usable)


def sample(picture, place, depth, backwards):
    """The fine pattern of one side, that is every point against the soft mean round it, which way the hair lies there,
    and where it can be used."""
    seen = ~np.isnan(depth)
    tall, wide = picture.shape[:2]
    row, column = (place[..., 1] * (tall - 1)).astype(int), (place[..., 0] * (wide - 1)).astype(int)
    colour = np.where(seen[..., None], picture[row.clip(0, tall - 1), column.clip(0, wide - 1)], 0).astype(float)
    light = colour @ [0.3, 0.59, 0.11]
    cover = gaussian_filter(seen * 1.0, 16)
    soft = np.stack([gaussian_filter(colour[..., k] * seen, 16) / cover.clip(1e-3) for k in range(3)], -1)

    # The hair lies across the way in which the light changes most.
    even = light / gaussian_filter(light * seen, 16).clip(1) * cover
    across, down = gaussian_filter(even, 1.2, order=(0, 1)), gaussian_filter(even, 1.2, order=(1, 0))
    aa, ad, dd = (gaussian_filter(both, 20) for both in (across * across, across * down, down * down))
    angle = 0.5 * np.arctan2(2 * ad, aa - dd) + np.pi / 2
    clear = np.hypot(aa - dd, 2 * ad) / (aa + dd).clip(1e-9)
    x, y = np.cos(angle), np.sin(angle)
    sign = np.where(x * backwards[0] + y * backwards[1] < 0, -1, 1)
    way = np.stack([x * sign, y * sign], -1)

    # Only where the skin faces the view: elsewhere the hair would look squeezed. And not where it is white.
    steep_down, steep_across = np.gradient(np.where(seen, depth, 0))
    steep = np.hypot(gaussian_filter(steep_across, 4), gaussian_filter(steep_down, 4)) * SCALE
    white = soft.min(-1) > 120
    usable = binary_erosion(seen & (steep < 0.75) & ~white & (clear > 0.12), iterations=44)
    return (colour / soft.clip(1)).astype(np.float32), way.astype(np.float32), usable


# ---- laid over the animal --------------------------------------------------------------------------------------------

def growth(animal):
    """For every point of the skin which way the hair lies there, and which way the skin faces."""
    points, faces = animal.points, animal.faces
    weights = animal.weights / animal.weights.sum(1, keepdims=True)
    outwards = mesh.normals(points, faces)
    ways = np.zeros_like(points)
    for k, name in enumerate(animal.names.tolist()):
        along = animal.ends[k] - animal.joints[k]
        way = np.array(WAYS.get(name.rstrip("LR"), along / np.linalg.norm(along)), float)
        ways += weights[:, k:k + 1] * way / np.linalg.norm(way)

    def flat(ways):
        ways = ways - outwards * (ways * outwards).sum(1, keepdims=True)
        return ways / np.linalg.norm(ways, axis=1, keepdims=True).clip(1e-9)

    mean = mesh.neighbours(faces, len(points))
    for _ in range(14):
        ways = flat(ways)
        ways = 0.4 * ways + 0.6 * (mean @ ways)
    return flat(ways), outwards


def patches(animal, ways, outwards, thin, rng):
    """Where the patches lie: thrown at random over the skin, and each one kept that is not too close to one before it.

    They are smaller on legs, ears and face, where the body is thin. Gives for each its place, the way the hair lies on
    it, the way across that, its size, and by what the closest one is found.
    """
    faces = animal.faces[:animal.parts[0][1]]
    size = 0.017 - 0.0075 * thin.clip(0, 1)
    area = np.linalg.norm(mesh.across(animal.points, faces), axis=1) / 2
    crowd = area / size[faces].mean(1) ** 2
    count = int(crowd.sum() * 5)
    face = faces[rng.choice(len(faces), count, p=crowd / crowd.sum())]
    share = rng.random((count, 2))
    share = np.where(share.sum(1, keepdims=True) > 1, 1 - share, share)
    share = np.concatenate([1 - share.sum(1, keepdims=True), share], 1)

    def there(values):
        return (values[face] * share[..., None]).sum(1)

    place, out, way = there(animal.points), there(outwards), there(ways)
    size = (size[face] * share).sum(1)
    key = np.concatenate([place, 0.02 * out], 1)            # what faces another way counts as further away
    close = cKDTree(key).query_ball_point(key, size * 0.93)
    free, kept = np.ones(count, bool), []
    for k in range(count):
        if free[k]:
            kept.append(k)
            free[close[k]] = False
    place, out, way, size, key = place[kept], out[kept], way[kept], size[kept], key[kept]
    way = way - out * (way * out).sum(1, keepdims=True)
    way /= np.linalg.norm(way, axis=1, keepdims=True).clip(1e-9)
    out /= np.linalg.norm(out, axis=1, keepdims=True)
    return place, way, np.cross(out, way), size, key


def spots(samples, count, rng):
    """For every patch which sample it is taken from, about four of five from the left one, where in that its middle is,
    and which way the hair lies there."""
    kind = (rng.random(count) < 0.22).astype(int)
    spot, lies = np.zeros((count, 2)), np.zeros((count, 2))
    for k, (ways, usable) in enumerate(zip(samples.ways, samples.usable)):
        own = kind == k
        free = np.argwhere(usable)
        some = free[rng.integers(0, len(free), own.sum())]
        spot[own], lies[own] = some[:, ::-1], ways[some[:, 0], some[:, 1]]
    return kind, spot, lies / np.linalg.norm(lies, axis=1, keepdims=True)


def lay(animal, samples):
    """The pattern on the whole picture, and what the coat needs besides: the triangle under every point of the picture,
    the shares of its corners, and for every point of the skin the way its hair lies."""
    triangle, shares = mesh.lay(animal.corners, animal.uv, SIZE)
    ways, outwards = growth(animal)
    weights = animal.weights / animal.weights.sum(1, keepdims=True)
    thin = weights[:, [name.rstrip("LR") in THIN for name in animal.names.tolist()]].sum(1)
    rng = np.random.default_rng(7)
    place, way, aside, size, key = patches(animal, ways, outwards, thin, rng)
    kind, spot, lies = spots(samples, len(place), rng)
    middle = [pattern[usable].mean(0) for pattern, usable in zip(samples.patterns, samples.usable)]

    furry = (triangle >= 0) & (triangle < animal.parts[0][1])
    corners = animal.faces[triangle[furry]]
    share = shares[furry][..., None]

    def there(values):
        return (values.astype(np.float32)[corners] * share).sum(1)

    # Every point takes from the four patches closest to it, most of all from the closest.
    here = there(animal.points)
    away, nearest = cKDTree(key).query(np.concatenate([here, 0.02 * there(outwards)], 1), k=4, workers=3)
    pull = (1 - away / (size[nearest] * 1.75)).clip(0, None) ** 6 + 1e-9
    pull /= pull.sum(1, keepdims=True)
    long = 0.80 + 0.2 * (1 - thin[corners].mean(1))         # the hair of face and legs is shorter and finer
    mixed = np.zeros((len(here), 3), np.float32)
    for k in range(4):
        patch = nearest[:, k]
        off = here - place[patch]
        along, over = ((off * axis[patch]).sum(1) * SCALE / long for axis in (way, aside))
        turn = lies[patch]
        x = spot[patch, 0] + turn[:, 0] * along - turn[:, 1] * over
        y = spot[patch, 1] + turn[:, 1] * along + turn[:, 0] * over
        at = (np.stack([x, y], 1) + 0.5) / SAMPLE
        values = np.zeros((len(here), 3), np.float32)
        for m, pattern in enumerate(samples.patterns):
            own = kind[patch] == m
            values[own] = mesh.pick(pattern, at[own]) - middle[m]
        mixed += pull[:, k:k + 1] * values
    mixed /= np.sqrt((pull ** 2).sum(1, keepdims=True))     # mixing makes a pattern weaker, and this makes up for it
    pattern = np.zeros((SIZE, SIZE, 3), np.float16)
    pattern[furry] = mixed
    return dict(pattern=pattern, triangle=triangle, shares=shares, ways=ways)
