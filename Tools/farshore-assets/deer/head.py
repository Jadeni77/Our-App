"""The scanned head: brought into the deer's own measurements, and then the model's head given its shape.

First a smooth bend of space takes matching points to each other. After that every point of the face is drawn onto the
scanned surface, both sides alike.
"""
import numpy as np
import scipy.sparse as sparse
from scipy.optimize import least_squares
from scipy.sparse.linalg import spsolve
from scipy.spatial import cKDTree

import glb
import mesh

UNIT = 0.034                        # metres in one unit of the scan
ANTLERS = (0, 1.20, 0.375)          # where the middle between its antlers belongs

# Matching points in centimetres: on the model, and on a drawing of the scan. Where only height and depth could be
# read off that, the width is the scan's own. A point that is not in the middle stands for the other side as well.
MARKS = (
    ((0, 103.7, 52.6), (0, 104.2, 53.9)),
    ((0, 107.0, 49.7), (0, 107.4, 51.8)),
    ((0, 102.2, 52.0), (0, 102.6, 53.4)),
    ((0, 101.6, 50.6), (0, 101.9, 52.6)),
    ((0, 100.2, 48.0), (0, 99.8, 49.2)),
    ((3.5, 103.5, 45.8), (None, 103.7, 43.8)),
    ((6.7, 112.2, 36.4), (None, 113.9, 35.6)),
    ((4.6, 111.5, 41.9), (None, 112.7, 38.6)),
    ((5.9, 113.9, 39.0), (None, 114.9, 37.2)),
    ((5.9, 110.6, 39.4), (None, 112.4, 37.2)),
    ((0, 117.1, 40.5), (0, 117.2, 39.5)),
    ((0, 113.5, 43.5), (0, 114.2, 43.5)),
    ((0, 110.2, 46.7), (0, 111.1, 47.5)),
    ((0, 120.3, 30.0), (0, 121.6, 32.3)),
    ((4.5, 119.8, 30.8), (6.0, 120.2, 33.5)),
    ((7.2, 117.0, 27.5), (8.0, 117.3, 28.0)),
    ((0, 100.8, 42.0), (0, 100.5, 41.5)),
    ((0, 100.9, 38.5), (0, 99.9, 37.0)),
    ((0, 100.8, 37.0), (0, 98.4, 32.0)),
    ((3.45, 104.5, 48.5), (3.8, 105.0, 50.0)),
    ((3.6, 107.0, 45.5), (3.7, 108.0, 46.0)),
    ((7.2, 109.0, 37.0), (None, 109.0, 35.0)),
)
AHEAD = 3.0                         # and the scan stands this many centimetres further forwards than in that drawing
# The lower neck and the trunk stay as they are.
STAY = (
    (0, 92.5, 14.0), (0, 83.0, 30.2), (6.8, 86.0, 20.0), (6.5, 95.0, 25.0), (0, 97.0, 17.5), (0, 90.0, 32.4),
    (8, 80, 14), (0, 62, 19), (12, 75, 5), (0, 91, 0), (0, 60, 0),
)
LIDS = [here for here, _ in MARKS[6:10]]        # the corners of the eye and the middles of its lids, on the model


# ---- the scan --------------------------------------------------------------------------------------------------------

def scan(path):
    """The scan as one surface, where the deer has its head. The plane in which it is its own mirror image is x = 0."""
    meshes = glb.File(path).meshes()
    starts = np.cumsum([0] + [len(part.points) for part in meshes[:-1]])
    points = np.concatenate([part.points for part in meshes]).astype(np.float32).astype(float)
    faces = np.concatenate([part.faces + start for part, start in zip(meshes, starts)])
    uv = np.concatenate([part.uv for part in meshes])
    points = turned(points, *straight(points)) * UNIT + ANTLERS
    return dict(points=points.astype(np.float32), faces=faces.astype(np.int32), uv=uv.astype(np.float32))


def turned(points, yaw, roll, aside):
    """The scan looking along +z, the middle between its antlers in the origin."""
    x, y, z = -points[:, 0] + 4.0 - aside, points[:, 1] - 2.4, -points[:, 2] - 15.2
    c, s = np.cos(yaw), np.sin(yaw)
    x, z = c * x - s * z, s * x + c * z
    c, s = np.cos(roll), np.sin(roll)
    x, y = c * x - s * y, s * x + c * y
    return np.stack([x, y, z], 1)


def straight(points):
    """How it has to be turned and how far moved aside so that its two sides are alike."""
    x, y, z = turned(points, np.radians(4.6), 0, 0).T
    face = points[(z > -0.8) & (y < 0.2) & (y > -6.2) & (np.abs(x) < 3.2)][::40]

    def unlike(guess):
        here = turned(face, *guess)
        away, _ = cKDTree(here).query(here * [-1, 1, 1])
        return np.minimum(away, 0.4)

    found = []
    for yaw in (3.0, 4.6, 6.0):
        for roll in (-1.5, 0, 1.5):
            guess = np.array([np.radians(yaw), np.radians(roll), 0.0])
            found.append(least_squares(unlike, guess, diff_step=1e-3, max_nfev=25, x_scale=[0.02, 0.02, 0.1]))
    return min(found, key=lambda one: one.cost).x


# ---- the model's head ------------------------------------------------------------------------------------------------

def wrap(body, scan):
    """The body with the scan's head on it. The joints of the head move along with the skin, and so do the eyes."""
    names, points, faces = body.names.tolist(), body.points, body.faces
    surface, triangles = scan.points.astype(float), scan.faces
    bent = bend(*marks(surface, triangles, scan.uv.astype(float)))
    near = points[:, 1] > 0.80
    start = points.copy()
    start[near] = bent(points[near])
    twin = cKDTree(points).query(points * [-1, 1, 1])[1]
    wrapped = drawn(start, faces, face(body, start), np.where(near)[0], twin, surface, triangles)

    joints, ends = body.joints.copy(), body.ends.copy()
    for k, name in enumerate(names):
        if name in ("neck3", "head", "jaw", "earL", "earR"):
            joints[k] = bent(joints[k:k + 1])[0]
        if name in ("neck2", "neck3", "head", "jaw", "earL", "earR"):
            ends[k] = bent(ends[k:k + 1])[0]
    eyes = body.eyes.copy()
    for sign in (1, -1):
        own = eyes[:, 0] * sign > 0
        middle = 0.5 * (eyes[own].min(0) + eyes[own].max(0))
        before = np.mean(LIDS, 0) / 100 * [sign, 1, 1]
        after = np.mean([bent(np.array([lid]) / 100 * [sign, 1, 1])[0] for lid in LIDS], 0)
        eyes[own] = (eyes[own] - middle) * 0.80 + middle + (after - before)
    return {**vars(body), "points": wrapped, "joints": joints, "ends": ends, "eyes": eyes}


def marks(points, faces, uv):
    """Where the matching points are on the model, and where they belong."""
    corner, size, scale = (0.2, 0.9), (420, 360), 1000
    right, up, front = np.array([0, 0, 1.0]), np.array([0, 1.0, 0]), np.array([1.0, 0, 0])
    widths = [
        mesh.flat(side, wound, uv, right, up, front, corner, size, scale)[1]
        for side, wound in ((points, faces), (points * [-1, 1, 1], faces[:, ::-1]))]
    here, there = [], []
    for (x, y, z), (wide, high, deep) in MARKS:
        high, deep = high / 100, (deep + AHEAD) / 100
        if wide is None:                                    # the scan's own, the mean of both sides
            row, column = int(size[1] - (high - corner[1]) * scale), int((deep - corner[0]) * scale)
            wide = 100 * np.nanmean([np.nanmedian(side[row - 3:row + 4, column - 3:column + 4]) for side in widths])
        for sign in (1, -1) if x else (1,):
            here.append((x * sign / 100, y / 100, z / 100))
            there.append((wide * sign / 100, high, deep))
    for x, y, z in STAY:
        for sign in (1, -1) if x else (1,):
            here.append((x * sign / 100, y / 100, z / 100))
            there.append(here[-1])
    return np.array(here), np.array(there)


def bend(here, there):
    """The smoothest bend of space that takes the one set of points to the other: a thin-plate spline."""
    n = len(here)
    system = np.zeros((n + 4, n + 4))
    system[:n, :n] = -np.linalg.norm(here[:, None] - here[None], axis=2) + 1e-5 * np.eye(n)
    system[:n, n] = system[n, :n] = 1
    system[:n, n + 1:] = here
    system[n + 1:, :n] = here.T
    share = np.linalg.solve(system, np.concatenate([there - here, np.zeros((4, 3))]))

    def bent(points):
        away = np.linalg.norm(points[:, None] - here[None], axis=2)
        return points - away @ share[:n] + share[n] + points @ share[n + 1:]
    return bent


def face(body, points):
    """How much of every point belongs to the face that is drawn onto the scan: the head without the ears and the
    antlers, fading out down the neck."""
    held = body.weights / body.weights.sum(1, keepdims=True)
    names = body.names.tolist()
    head, jaw, neck, left, right = (held[:, names.index(name)] for name in ("head", "jaw", "neck3", "earL", "earR"))
    place = np.zeros((len(points), 2))
    place[body.faces.ravel()] = body.uv[body.corners.ravel()]
    antler = (place[:, 1] < 0.215) & (place[:, 0] > 0.54)
    ahead = np.clip((points[:, 2] - 0.315) / 0.05, 0, 1)
    share = (head + jaw + 0.8 * neck).clip(0, 1)
    return share * ahead * ahead * (3 - 2 * ahead) * np.clip(1 - 3 * (left + right), 0, 1) * ~antler


def drawn(start, faces, share, near, twin, surface, triangles):
    """Draws points onto the scanned surface as far as `share` says, `near` being those that may move at all.

    What a point does its `twin` on the other side does too. How far each moves is kept even with its neighbours, less
    so from round to round.
    """
    count = len(start)
    uneven = (mesh.neighbours(faces, count) - sparse.identity(count)).tocsr()
    uneven = uneven.T @ uneven
    outwards = mesh.normals(surface, triangles)
    tree = cKDTree(surface)
    points = start.copy()
    for stiffness in (60, 60, 30, 15, 8, 5, 3, 3):
        away, closest = tree.query(points[near], k=1)
        way = surface[closest] - points[near]
        out = outwards[closest]
        alike = (mesh.normals(points, faces)[near] * out).sum(1) > 0.35
        # Mostly straight up or down onto the surface; along it only where that is close already.
        step = np.zeros_like(points)
        step[near] = (way * out).sum(1, keepdims=True) * out * 0.9 + 0.1 * way * (away[:, None] < 0.004)
        pull = np.zeros(count)
        pull[near] = ((away < 0.022) & alike) * share[near]
        wanted = (points - start + step) * pull[:, None]
        wanted = 0.5 * (wanted + wanted[twin] * [-1, 1, 1])
        system = (stiffness * uneven + sparse.diags(0.5 * (pull + pull[twin]) + 1e-3)).tocsc()
        points = start + np.stack([spsolve(system, wanted[:, k]) for k in range(3)], 1)
    return points
