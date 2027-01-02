"""Makes the sea bass out of the scan of a real one.

    python make.py <folder with the GLB file> <Resources folder>

Writes `fish.mesh` (the whole fish, near and far) and its picture, `fish.jpg`.

Wants in the first folder, from Sketchfab and CC0:

    seabass.glb    "CC0 Japanese Seabass, L. japonicus" by ffish.asia / floraZia.com, a scan of six hundred thousand triangles

See also Resources/ASSETS.md. The body is laid round the scan anew, as so many cuts through it, and each fin is cut out along its edge.
The picture is both of its sides in one, since they are alike, and below that its fins, and its colours are those of the nearest points of
the scan. It bends in the game: see `Shaders.fishShape`.

Needs numpy, scipy and pillow, and takes two seconds. The two files in Resources were made with numpy 1.26.4, scipy 1.17.1 and pillow 13.0.0. With
those they come out the same to the last byte.
"""
import io
import json
import os
import sys
from typing import NamedTuple

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, "..", "deer")]             # python -I leaves them out
os.environ["OMP_NUM_THREADS"] = "1"

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree

import glb

# How long it is from its mouth to the end of its tail, in metres, and how far from its mouth its middle is, of all of that.
LONG, MIDDLE = 0.45, 0.40
# The picture, how high the strip in it is that is its skin, and how many dots of that are as long as the scan counts one.
WIDE, HIGH, SKIN = 1024, 512, 268
DOTS = 100.0
# Where its mouth and the root of its tail are in the scan, and from where on it is only tail.
MOUTH, ROOT = -4.62, 4.06


class Scan(NamedTuple):
    points: np.ndarray
    colours: np.ndarray


def scan(path):
    """Every point of it with its colour, and nothing of the chart that lay beside it. Its middle is a line from there on: it was a little bent."""
    file = glb.File(path)
    pictures = file.pictures()
    used = {m["name"]: m for m in file.head["materials"]}
    points, colours = [], []
    for mesh, primitive in zip(file.meshes(), [p for m in file.head["meshes"] for p in m["primitives"]]):
        material = file.head["materials"][primitive["material"]]
        paint = (material.get("extensions", {}).get("KHR_materials_pbrSpecularGlossiness", {}).get("diffuseTexture")
                 or material.get("pbrMetallicRoughness", {}).get("baseColorTexture"))
        if paint is None or len(mesh.points) < 100:
            continue
        picture = np.asarray(pictures[file.head["textures"][paint["index"]]["source"]]).astype(float)
        high, wide = picture.shape[:2]
        at = np.mod(mesh.uv, 1) * [wide, high] - 0.5
        colours.append(np.stack([ndimage.map_coordinates(picture[..., k], at[:, ::-1].T, order=1, mode="wrap") for k in range(3)], 1))
        points.append(mesh.points)
    points, colours = np.concatenate(points), np.concatenate(colours)
    line = []
    for x in np.arange(-4.4, 5.3, 0.1):
        near = points[(abs(points[:, 0] - x) < 0.05) & (abs(points[:, 1] - 0.1) < 0.25)]
        line.append((x, (near[:, 2].max() + near[:, 2].min()) / 2))
    x, z = np.array(line).T
    points[:, 2] -= np.polyval(np.polyfit(x, z, 5), points[:, 0])
    return Scan(points, colours)


class Body:
    """How thick it is at each height in so many cuts through it, without its fins."""
    def __init__(self, it):
        self.xs, self.ys = np.linspace(MOUTH, ROOT, 175), np.arange(-1.40, 1.44, 0.04)
        half, thick = np.full((len(self.xs), len(self.ys)), np.nan), np.zeros((len(self.xs), len(self.ys)))
        flat = abs(it.points[:, 2])
        # What sticks out farther than the thickest part of it does is a fin.
        keep = flat < 0.68
        i = np.round((it.points[:, 0] - self.xs[0]) / (self.xs[1] - self.xs[0])).astype(int)
        j = np.round((it.points[:, 1] - self.ys[0]) / 0.04).astype(int)
        keep &= (i >= 0) & (i < len(self.xs)) & (j >= 0) & (j < len(self.ys))
        for what, into in (flat, half), (it.points[:, 2], thick):
            order = np.lexsort((what[keep], j[keep], i[keep]))
            cells = (i[keep] * len(self.ys) + j[keep])[order]
            values = what[keep][order]
            first = np.searchsorted(cells, np.arange(half.size))
            last = np.searchsorted(cells, np.arange(half.size), side="right")
            for cell in np.nonzero(last - first > 2)[0]:
                some = values[first[cell]:last[cell]]
                # From the one side to the other: a fin that leans over is no thicker for that.
                into.flat[cell] = some[int(len(some) * 0.55)] if into is half else (some[int(len(some) * 0.95)] - some[int(len(some) * 0.05)]) / 2
        # Two fins on either side are in the way, and under those it is as in front of them and behind them.
        for (front, back), (low, high) in [((-2.25, -0.55), (-1.05, 0.10)), ((-1.95, -0.15), (-1.45, -0.80))]:
            a, b = np.searchsorted(self.xs, [front, back])
            rows = np.nonzero((self.ys > low) & (self.ys < high))[0]
            for row in rows:
                ends = [np.nanmedian(half[a - 6:a + 1, row]), np.nanmedian(half[b:b + 7, row])]
                ends = [0 if np.isnan(e) else e for e in ends]
                part = (self.xs[a:b] - self.xs[a]) / (self.xs[b] - self.xs[a])
                half[a:b, row] = np.fmin(half[a:b, row], ends[0] + (ends[1] - ends[0]) * part + 0.02)
        half = np.nan_to_num(half)
        self.half = ndimage.median_filter(half, (5, 3))
        # Where its back is, and its belly. Anything thinner than that is a fin.
        thin = 0.065
        self.tops, self.bottoms = [], []
        for n, row in enumerate(ndimage.median_filter(thick, (5, 1))):
            limit = thin if self.xs[n] < 3.2 else 0.045
            there = np.nonzero(row > limit)[0]
            middle = there[np.argmin(abs(self.ys[there] - 0.0))]
            up = down = middle
            while up + 1 < len(row) and row[up + 1] > limit: up += 1
            while down > 0 and row[down - 1] > limit: down -= 1
            self.tops.append(self.ys[up] + 0.02), self.bottoms.append(self.ys[down] - 0.02)
        self.tops = ndimage.gaussian_filter1d(ndimage.median_filter(np.array(self.tops), 9), 2)
        bottoms = ndimage.median_filter(np.array(self.bottoms), 9)
        # Where the two fins are on its belly, that goes straight on.
        a, b = np.searchsorted(self.xs, [-1.95, -0.25])
        bottoms[a:b] = np.linspace(bottoms[a], bottoms[b], b - a)
        self.bottoms = ndimage.gaussian_filter1d(bottoms, 2)
        self.half = ndimage.gaussian_filter(self.half, (1.5, 0.7))

    def top(self, x): return np.interp(x, self.xs, self.tops)
    def bottom(self, x): return np.interp(x, self.xs, self.bottoms)

    def cut(self, x, count):
        """So many points down its side there, from its back to its belly, equally far apart along its skin."""
        x = np.clip(x, self.xs[0], self.xs[-1])
        n = min(int((x - self.xs[0]) / (self.xs[1] - self.xs[0])), len(self.xs) - 2)
        part = (x - self.xs[n]) / (self.xs[n + 1] - self.xs[n])
        row = self.half[n] * (1 - part) + self.half[n + 1] * part
        top, bottom = self.top(x), self.bottom(x)
        # Round at both ends, where there are too few heights to say how.
        turn = np.linspace(0, np.pi, 60)
        y = (top + bottom) / 2 + np.cos(turn) * (top - bottom) / 2
        z = np.interp(y, self.ys, row) * np.clip(np.sin(turn) / 0.35, 0, 1) ** 0.5
        z[0] = z[-1] = 0
        far = np.concatenate([[0], np.cumsum(np.hypot(np.diff(y), np.diff(z)))])
        at = np.linspace(0, far[-1], count)
        return np.stack([np.full(count, x), np.interp(at, far, y), np.interp(at, far, z)], 1)


def simpler(line, off):
    """The same line with no more corners than it takes to stay so close to it."""
    if len(line) < 3: return line
    a, b = line[0], line[-1]
    way = (b - a) / max(np.linalg.norm(b - a), 1e-9)
    away = abs((line[:, 0] - a[0]) * way[1] - (line[:, 1] - a[1]) * way[0])
    n = int(np.argmax(away))
    if away[n] <= off: return np.array([a, b])
    return np.concatenate([simpler(line[:n + 1], off)[:-1], simpler(line[n:], off)])


def edge(u, v, ends, step, highest=True):
    """How far up a cloud of points goes, for so many steps along it."""
    at = np.arange(ends[0], ends[1] + step / 2, step)
    out = []
    for here in at:
        near = v[abs(u - here) < step * 0.6]
        out.append(np.nan if len(near) < 3 else np.percentile(near, 98.5 if highest else 1.5))
    out = np.array(out)
    good = ~np.isnan(out)
    return np.stack([at, np.interp(at, at[good], out[good])], 1)


class Fin(NamedTuple):
    """What is thin. Its root and its edge, as many points of each, in the scan. What it is painted from, as points beside each other in the plane of
    the fin, and how any point of it gets there."""
    name: str
    root: np.ndarray
    edge: np.ndarray
    spots: np.ndarray
    colours: np.ndarray
    flat: object


def upright(name, it, here, root, edge):
    """One in the middle plane of the fish."""
    def stood(line): return np.stack([line[:, 0], line[:, 1], np.zeros(len(line))], 1)
    return Fin(name, stood(root), stood(edge), it.points[here][:, :2], it.colours[here], lambda p: p[:, :2])


def aside(name, it, here, size):
    """One of a pair, in a plane of its own: from where it grows out of the fish to its end."""
    points = it.points[here]
    middle = points.mean(0)
    _, _, ways = np.linalg.svd(points - middle, full_matrices=False)
    along, across = ways[0], ways[1]
    if along @ [0.6, 0, np.sign(middle[2])] < 0: along = -along
    spots = (points - middle) @ np.stack([along, across], 1)
    ends = np.percentile(spots[:, 0], [0.5, 99.0])
    up, down = (simpler(edge(spots[:, 0], spots[:, 1], ends, 0.03, highest), 0) for highest in (True, False))
    rows = np.linspace(0, 1, size)
    at = ends[0] + (ends[1] - ends[0]) * rows
    top, low = np.interp(at, *up.T), np.interp(at, *down.T)
    # Its root is in the fish.
    at[0] -= 0.14
    def placed(a, b): return middle + a[:, None] * along + b[:, None] * across
    return Fin(name, placed(at, low), placed(at, top), spots, it.colours[here], lambda p: (p - middle) @ np.stack([along, across], 1))


def fins(it, body, off):
    x, y, z = it.points.T
    top, bottom, thin = body.top(x), body.bottom(x), abs(z) < 0.22
    found = []
    # The two on its back and the one under its tail, each from where it grows out of it straight up to its edge, or down.
    for name, ends, up in [("spines", (-1.84, 0.44), True), ("back", (0.40, 2.28), True), ("under", (1.02, 2.46), False)]:
        here = ((y > top + 0.01) if up else (y < bottom - 0.01)) & thin & (x > ends[0] - 0.05) & (x < ends[1] + 0.05)
        line = simpler(edge(x[here], y[here], ends, 0.025, up), off)
        # Behind where it has grown to it there is water between the two.
        foot, free = body.top(line[:, 0]) - 0.06 if up else body.bottom(line[:, 0]) + 0.06, edge(x[here], y[here], ends, 0.05, not up)
        free = np.interp(line[:, 0], *free.T)
        foot = np.where(free > foot + 0.20, free, foot) if up else np.where(free < foot - 0.20, free, foot)
        root = np.stack([line[:, 0], foot], 1)
        # It begins on its back, and not as a step.
        line[0, 1] = root[0, 1]
        found.append(upright(name, it, here, root, line))
    # The tail, like a fan.
    here, hub = (x > 3.55) & (abs(z) < 0.3), np.array([2.7, -0.03])
    way, far = np.arctan2(y[here] - hub[1], x[here] - hub[0]), np.hypot(x[here] - hub[0], y[here] - hub[1])
    line = edge(way, far, np.percentile(way[far > 1.7], [0.4, 99.6]), 0.012)
    line = simpler(line * [2.6, 1], off) / [2.6, 1]
    def fan(far): return hub + np.stack([np.cos(line[:, 0]), np.sin(line[:, 0])], 1) * np.broadcast_to(far, len(line))[:, None]
    found.append(upright("tail", it, here, fan(np.minimum(0.95 / np.cos(line[:, 0]), 0.95)), fan(line[:, 1])))
    # And the ones at its sides. It has two of each, and they are taken from the better side.
    half = np.interp(x, body.xs, body.half.max(1))
    chest = (x > -2.1) & (x < -0.5) & (y > -1.0) & (y < 0.15) & (abs(z) > half + 0.03)
    belly = (x > -1.9) & (x < 0.0) & (y < bottom - 0.02) & (abs(z) > 0.05)
    found.append(aside("chest", it, chest & (z < 0), 7))
    found.append(aside("belly", it, belly & (z > 0), 7))
    return found


# Where each fin lies in the picture, from its left upper corner.
CORNERS = {"tail": (4, 276), "spines": (226, 276), "back": (474, 276), "under": (680, 276), "chest": (846, 276), "belly": (846, 372)}
# How far apart the cuts are that its body is made of, near and far, and into how many pieces the way is from its back to its belly.
NEAR = [0, 0.010, 0.032, 0.065, 0.105, 0.15, 0.20, 0.25, 0.31, 0.37, 0.43, 0.49, 0.55, 0.61, 0.67, 0.73, 0.79, 0.85, 0.91, 0.96, 1], 8
FAR = [0, 0.03, 0.10, 0.20, 0.34, 0.50, 0.66, 0.82, 0.94, 1], 4


def nearest(spots, colours, at):
    """The colour of the scan there: of the three points of it that are nearest."""
    far, which = cKDTree(spots).query(at, k=3)
    part = 1 / (far + 1e-4)
    return (colours[which] * part[..., None]).sum(1) / part.sum(1)[:, None]


def picture(it, body, found):
    dots = np.zeros((HIGH, WIDE, 3))
    # Its skin, from the side that was better lit: nothing that lies over it, and nothing that grows out of it.
    x, y, z = it.points.T
    i = np.clip(np.round((x - body.xs[0]) / (body.xs[1] - body.xs[0])).astype(int), 0, len(body.xs) - 1)
    j = np.clip(np.round((y - body.ys[0]) / 0.04).astype(int), 0, len(body.ys) - 1)
    skin = (z > -0.06) & (abs(z) < body.half[i, j] + 0.06) & (y < body.top(x) + 0.015) & (y > body.bottom(x) - 0.015) & (x < ROOT + 0.1)
    cuts = np.stack([body.cut(MOUTH + (ROOT - MOUTH) * (n + 0.5) / WIDE, SKIN) for n in range(WIDE)], 1)
    dots[:SKIN] = nearest(it.points[skin], it.colours[skin], cuts.reshape(-1, 3)).reshape(SKIN, WIDE, 3)
    for fin in found:
        left, top = CORNERS[fin.name]
        low, high = box(fin)
        wide, tall = np.ceil((high - low) * DOTS).astype(int) + 4
        columns, rows = np.meshgrid(np.arange(wide), np.arange(tall))
        at = np.stack([low[0] + (columns - 1.5) / DOTS, high[1] - (rows - 1.5) / DOTS], -1).reshape(-1, 2)
        # Those of the living are not as dark as they are once it is out of the water for a while.
        dots[top:top + tall, left:left + wide] = (nearest(fin.spots, fin.colours, at) * 1.25 + 8).reshape(tall, wide, 3)
    return np.clip(dots + 0.5, 0, 255).astype(np.uint8)


def box(fin):
    """In its own plane, from corner to corner."""
    all = fin.flat(np.concatenate([fin.root, fin.edge]))
    return all.min(0), all.max(0)


class Shape:
    """All of it, as it is put together: points, where each is in the picture, how far out on a fin that moves, and its faces."""
    def __init__(self): self.points, self.dots, self.sway, self.faces, self.count = [], [], [], [], 0

    def add(self, points, dots, sway, faces):
        self.points.append(points), self.dots.append(dots), self.sway.append(sway), self.faces.append(np.array(faces) + self.count)
        self.count += len(points)


def shape(body, found, cuts, down, coarse):
    it = Shape()
    # Its body: round both sides of it, and the two sides are painted alike.
    at, round = np.array(cuts), 2 * down
    points, dots, faces = [], [], []
    for n, part in enumerate(at):
        cut = body.cut(MOUTH + (ROOT - MOUTH) * part, down + 1)
        # Closed at both ends.
        if n in (0, len(at) - 1): cut = (cut - cut.mean(0)) * ([1, 0.25, 0.25] if n == 0 else [1, 1, 0.05]) + cut.mean(0)
        for k in range(round):
            own = min(k, round - k)
            points.append(cut[own] * [1, 1, 1 if k <= down else -1])
            dots.append([part * WIDE, 0.5 + own / down * (SKIN - 2)])
            if n + 1 < len(at):
                a, b = n * round + k, n * round + (k + 1) % round
                faces += [(a, b, a + round), (b, b + round, a + round)]
    for n in (0, (len(at) - 1) * round): faces += [(n, n + k, n + k + 1) if n else (n, n + k + 1, n + k) for k in range(1, round - 1)]
    it.add(np.array(points), np.array(dots), np.zeros(len(points)), faces)
    for fin in found:
        (left, top), (low, high) = CORNERS[fin.name], box(fin)
        root, rim = fin.root, fin.edge
        if coarse and len(root) > 7:
            keep = np.unique(np.linspace(0, len(root) - 1, 7).astype(int)); root, rim = root[keep], rim[keep]
        flat = fin.flat(np.concatenate([root, rim]))
        spots = np.stack([left + 2 + (flat[:, 0] - low[0]) * DOTS, top + 2 + (high[1] - flat[:, 1]) * DOTS], 1)
        size, strip = len(root), []
        for n in range(size - 1): strip += [(n, n + 1, size + n), (n + 1, size + n + 1, size + n)]
        for side in ((1,) if fin.name in ("tail", "spines", "back", "under") else (1, -1)):
            turned = np.concatenate([root, rim]) * [1, 1, side]
            # How far out it is from where it grows, for those that it rows with.
            out = np.zeros(2 * size) if side == 1 and fin.name not in ("chest", "belly") else np.linalg.norm(turned - turned[0], axis=1) / np.linalg.norm(turned - turned[0], axis=1).max()
            it.add(turned, spots, out if fin.name == "chest" else out * 0.5, strip)
    return it


def turned(points):
    """From how it lies in the scan to how it is in the game: with its head along z, its back along y, and in metres."""
    size = LONG / 10.16
    return np.stack([points[:, 2], points[:, 1] - 0.05, -(points[:, 0] - MOUTH - MIDDLE * 10.16)], 1) * size


def smooth(points, faces):
    """Which way each point looks: as the faces round it do on the whole. What is thin looks to one side."""
    corners = points[faces]
    ways = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
    out = np.zeros_like(points)
    for k in range(3): np.add.at(out, faces[:, k], ways)
    return out / np.linalg.norm(out, axis=1, keepdims=True).clip(1e-12)


def write(path, contents):
    with open(path, "wb") as file: file.write(contents)
    print(f"{os.path.basename(path)}: {len(contents) // 1024} KB", flush=True)


def main(source, resources):
    it = scan(os.path.join(source, "seabass.glb"))
    body = Body(it)
    found = fins(it, body, 0.045)
    file = io.BytesIO()
    Image.fromarray(picture(it, body, found)).save(file, "JPEG", quality=88, subsampling=0)
    table, blob = [], bytearray()
    for name, (cuts, down), coarse in (("fish", NEAR, False), ("fish-far", FAR, True)):
        made = shape(body, found, cuts, down, coarse)
        points, dots, sway, faces = turned(np.concatenate(made.points)), np.concatenate(made.dots) / [WIDE, HIGH], np.concatenate(made.sway), np.concatenate(made.faces)
        ways = smooth(points, faces)
        first = len(made.points[0])
        if ((points[:first] - points[:first].mean(0)) * ways[:first]).sum() < 0: faces, ways = faces[:, ::-1], -ways
        low, high = points.min(0), points.max(0)
        rows = np.zeros(len(points), dtype=[("p", "<u2", 3), ("n", "i1", 3), ("l", "u1"), ("uv", "<i2", 2), ("s", "u1", 2)])
        rows["p"], rows["n"], rows["uv"] = np.round((points - low) / (high - low) * 65535), np.round(ways * 127), np.round(dots * 4096)
        rows["s"][:, 0], rows["s"][:, 1] = 255, np.round(sway * 255)
        table.append(dict(name=name, at=len(blob), vertices=len(points), indices=faces.size, low=low.tolist(), high=high.tolist()))
        blob.extend(rows.tobytes()), blob.extend(faces.astype("<u2").tobytes()), blob.extend(b"\0" * (-len(blob) % 4))
        print(name, len(points), "points", len(faces), "triangles", np.round(high - low, 3))
    head = json.dumps(table, separators=(",", ":")).encode()
    head += b" " * (-len(head) % 4)
    write(os.path.join(resources, "fish.mesh"), b"FSM1" + len(head).to_bytes(4, "little") + head + bytes(blob))
    write(os.path.join(resources, "fish.jpg"), file.getvalue())


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
