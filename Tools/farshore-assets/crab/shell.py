"""The crab, out of the scan of a stuffed one in a museum.

There it lies on its belly, its legs hang down and two pairs of them touch. Here all eight are free of each other, and `moves.py`
gets it up on them. The colours are those of the scan, but redder.
"""
import numpy as np
from scipy.ndimage import distance_transform_edt
from scipy.sparse import csr_matrix, diags
from scipy.sparse.csgraph import dijkstra

import glb
import mesh
import packing
import relief
from bones import Boned, about_y
from mesh import smooth

METRES = 0.001                  # the scan is in millimetres, and as large as the crab was
# Its shell and the mirror image of its shell lie on top of each other best like this: so many degrees round to straight
# ahead, about a place so far to the side and ahead.
HEADING, MIDDLE = 6.32, (-3.455, 30.0)
SIZE, NEAR, FAR = 512, 2600, 500
# Red, green and blue. On a sunny beach the game shows everything that is much lighter as plain white, and the stuffed one
# is paler than those in the sea.
TINT = np.array((0.88, 0.66, 0.52))

# The middle of every limb, from where it comes out of the body to its tip, in the scan: where a leg bends at its knee, in
# front of that, at its ankle, and where it ends; and where a claw bends at its elbow and its wrist, and the finger that moves.
LIMBS = dict(
    leg1R=((-28, 10, 37), (-97, 35, 28), (-110, 31, 39), (-127, 27, 60), (-129.5, 21, 76)),
    leg2R=((-28, 6, 17), (-93, 39, 11), (-107, 34, 17), (-132, 29, 37), (-134.3, 14.6, 51.7)),
    leg3R=((-28, 8, -2), (-86, 36, -4), (-99, 31, -6), (-126, 19, -21), (-131, 1, -32)),
    leg4R=((-24, 16, -13), (-71, 35, -28), (-79, 31, -42), (-90, 15, -59), (-87.4, 1, -69.8)),
    leg1L=((26, 10, 38), (87, 37, 39), (104, 30, 49), (122, 26, 71), (125.4, 19.6, 80.2)),
    leg2L=((28, 6, 22), (84, 38, 22), (102, 34, 30), (125, 25, 45), (135.5, 8.8, 56.6)),
    leg3L=((29, 7, 5), (80, 42, 10), (96, 38, 11), (122, 27, 11), (128.4, 0.5, 5.9)),
    leg4L=((27, 15, -9), (75, 32, -22), (90, 25, -30), (107, 13, -39), (106.8, -8.1, -48.9)),
    armR=((-42, 30, 57), (-93, 40, 68), (-86, 38, 101), (-57, 48, 130), (-23, 49, 151.5)),
    armL=((38, 30, 58), (92, 42, 65), (80, 41, 97), (42, 47, 113), (4, 43, 114)))
LEGS = [name for name in LIMBS if name.startswith("leg")]
# The rim of its shell from above, from behind on its right and round over its front: x and z.
RIM = np.array([(-54, -1), (-72, 6), (-83, 13), (-90, 24), (-91, 37), (-89, 50), (-82, 63), (-76, 71), (-67, 79), (-54, 87),
                (-39, 90), (-21, 90), (2, 93), (24, 97), (46, 94), (63, 91), (72, 87), (78, 71), (80, 63), (81, 52), (79, 41),
                (74, 31), (61, 23), (48, 13), (37, 2), (28, -7), (20, -12), (0, -16), (-22, -13), (-35, -8)], float)


def scan(path):
    """Points in millimetres, triangles, their places in the picture, and that."""
    file = glb.File(path)
    meshes = file.meshes()
    starts = np.cumsum([0] + [len(own.points) for own in meshes])
    points = np.concatenate([own.points for own in meshes])
    faces = np.concatenate([own.faces + start for own, start in zip(meshes, starts)])
    corners = np.concatenate([own.uv for own in meshes])[faces]
    points, faces, whole = mesh.weld(points, faces)
    corners = corners[whole]
    pieces = mesh.labels(faces, len(points))[faces[:, 0]]
    largest = pieces == np.bincount(pieces).argmax()
    needed, faces = mesh.used(faces[largest])
    return points[needed], faces, corners[largest], np.asarray(file.pictures()[0]).astype(float)


def along(points, start, end):
    """How far from the line between two places, and how far along it from 0 to 1."""
    start, end = np.asarray(start, float), np.asarray(end, float)
    share = np.clip((points - start) @ (end - start) / ((end - start) @ (end - start)), 0, 1)
    return np.linalg.norm(points - (start + share[:, None] * (end - start)), axis=1), share


def within(outline, x, z):
    inside = np.zeros(len(x), bool)
    for (ax, az), (bx, bz) in zip(outline, np.roll(outline, -1, 0)):
        over = (az > z) != (bz > z)
        inside[over] ^= x[over] < (bx - ax) * (z[over] - az) / (bz - az) + ax
    return inside


def limbs(points, faces):
    """Which limb every point belongs to, by its number in LIMBS, and to none: as many as there are.

    It starts out from places that are clear, and grows. Where two of them meet there is a groove, and to grow across one is
    far."""
    count, way = len(points), mesh.normals(points, faces)
    edge = np.unique(np.sort(mesh.edges(faces), 1), axis=0)
    ends = np.concatenate([edge, edge[:, ::-1]]).T
    long = np.tile(np.linalg.norm(points[edge[:, 0]] - points[edge[:, 1]], axis=1), 2)
    round_about = csr_matrix((np.ones(ends.shape[1]), ends), shape=(count, count))
    round_about = diags(1 / np.asarray(round_about.sum(1)).ravel()) @ round_about
    even = points
    for _ in range(4):
        even = 0.5 * even + 0.5 * (round_about @ even)
    groove = ((round_about @ even - even) * way).sum(1)
    groove = round_about @ (round_about @ groove)
    groove = np.clip(groove / np.percentile(groove, 95), 0, 3)
    graph = csr_matrix((long * (1 + 7 * groove[ends].sum(0)), ends), shape=(count, count))

    x, y, z = points.T
    seeds = np.full(count, -1)
    for number, (name, middle) in enumerate(LIMBS.items()):
        for part, (start, end) in enumerate(zip(middle, middle[1:])):
            away, share = along(points, start, end)
            own = away < (6 if part == 3 else 15 if name.startswith("arm") else 8)
            if part == 0:                                   # as far as its body it is only clear from below
                own &= (share > 0.25) & (y < start[1] + (end[1] - start[1]) * share)
            seeds[own] = number
    inner = RIM + (np.array((-4, 40)) - RIM) * 0.05
    seeds[within(inner, x, z) & (way[:, 1] > 0.1) & (y > 36)] = len(LIMBS)
    seeds[(np.abs(x) < 23) & (y < 14) & (z < 50) | (np.abs(x + 6) < 18) & (60 < z) & (z < 92) & (y > 5)] = len(LIMBS)
    sources = np.flatnonzero(seeds >= 0)
    return seeds[dijkstra(graph, indices=sources, min_only=True, return_predecessors=True)[2]]


def apart(points, faces, own):
    """Every limb and the body by itself, and closed again. A crab is made of stiff parts that move against each other.
    Also says for the new points what they belong to."""
    limb = own[faces]
    faces = faces[(limb[:, 0] == limb[:, 1]) & (limb[:, 1] == limb[:, 2])]
    more, whose, lids = [], [], []
    for ring in mesh.rings(faces):
        if len(ring) < 3:
            continue
        middle = len(points) + len(more)
        more.append(points[ring].mean(0))
        whose.append(own[ring[0]])
        lids += [(ring[k], ring[k - 1], middle) for k in range(len(ring))]
    return np.concatenate([points, more]), np.concatenate([faces, lids]), np.concatenate([own, whose])


def straight(places):
    """From the scan to metres, looking ahead, the middle of its shell over the middle."""
    places = np.asarray(places, float) - (MIDDLE[0], 0, MIDDLE[1])
    return places @ about_y(HEADING).T * METRES


def skeleton():
    """Every bone, what it hangs on, and where it begins in the scan."""
    bones, joints = dict(body=None), dict(body=(MIDDLE[0], 25.0, MIDDLE[1]))
    for name, middle in LIMBS.items():
        parts, begins = (("thigh", "shin", "toe"), (0, 1, 3)) if name in LEGS else (("arm", "wrist", "hand", "finger"), (0, 1, 2, 3))
        which, above = name[3:], "body"
        for part, begin in zip(parts, begins):
            bones[part + which], joints[part + which], above = above, middle[begin], part + which
    return bones, joints


def weights(points, own):
    """How much every bone holds of each point. `points` are those of the scan."""
    bones, _ = skeleton()
    names = list(bones)
    held = np.zeros((len(points), len(names)))
    held[:, 0] = own == len(LIMBS)
    for number, (name, middle) in enumerate(LIMBS.items()):
        mine = np.flatnonzero(own == number)
        parts = [along(points[mine], start, end) for start, end in zip(middle, middle[1:])]
        long = [np.linalg.norm(np.subtract(end, start)) for start, end in zip(middle, middle[1:])]
        starts = np.cumsum([0] + long[:-1])
        away = np.stack([part[0] for part in parts], 1)
        at = np.stack([start + part[1] * size for start, part, size in zip(starts, parts, long)], 1)
        # Between two parts it is somewhere in the bend.
        near = np.exp(-(away - away.min(1, keepdims=True)) / 2.0)
        at = (at * near).sum(1) / near.sum(1)
        which = name[3:]
        if name in LEGS:
            bends = [("thigh", 0, 1), ("shin", starts[1], 4), ("toe", starts[3], 2)]
        else:
            bends = [("arm", 0, 1), ("wrist", starts[1], 5), ("hand", starts[2], 5)]
        shares = [np.ones(len(mine))] + [smooth(where - room, where + room, at) for _, where, room in bends[1:]] + [np.zeros(len(mine))]
        for (part, _, _), here, after in zip(bends, shares, shares[1:]):
            held[mine, names.index(part + which)] = here - after
        if name not in LEGS:
            # The finger that moves is the upper one.
            start, end = np.array(middle[3], float), np.array(middle[4], float)
            away, share = along(points[mine], start, end)
            ahead = (points[mine] - start) @ (end - start) / np.linalg.norm(end - start)
            lower = np.array((-21, 21, 128) if which == "R" else (10, 21.6, 98), float)
            other = along(points[mine], start + (lower - start) * 0.35 + (0, -8, 0), lower)[0]
            finger = smooth(-3, 6, ahead) * smooth(-2, 2, other - away)
            hand = names.index("hand" + which)
            held[mine, names.index("finger" + which)] = held[mine, hand] * finger
            held[mine, hand] *= 1 - finger
    return held / held.sum(1, keepdims=True)


def reduced(points, faces, count):
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = mesh.into_blender(points, faces)
    mesh.change(ob, "DECIMATE", ratio=count / len(faces))
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.fill_holes(sides=4)                        # where two edges of a cut met there was a corner left open
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=np.radians(66), island_margin=0.006, area_weight=0.2)
    bpy.ops.object.mode_set(mode="OBJECT")
    return mesh.out_of_blender(ob)


def painted(few, triangles, places, uv, points, faces, corners, picture):
    """The colours of the scan, laid out for the crab with few triangles."""
    triangle, share = mesh.lay(places, uv, SIZE)
    hit = triangle >= 0
    at = (few[triangles[triangle[hit]]] * share[hit][..., None]).sum(1)
    on, part, _ = mesh.Surface(points, faces).closest(at)
    out = np.zeros((SIZE, SIZE, 3))
    out[hit] = mesh.pick(picture, (corners[on] * part[..., None]).sum(1)) * TINT
    # Where the scanner could not see in between two legs it has the blue of what the crab was laid on.
    out[..., 2] = np.minimum(out[..., 2], 0.88 * out[..., :2].mean(-1))
    nearest = distance_transform_edt(~hit, return_distances=False, return_indices=True)
    return np.round(out[tuple(nearest)].clip(0, 255)).astype(np.uint8)


def shaded(picture, crab, pose, move):
    """The picture, darker wherever little light gets to while it stands on the sand like that: under its shell, and in between
    its legs. The game throws no shadows that are as small."""
    points, ground = crab.posed(pose, move), np.array([(-1, 0, -1), (-1, 0, 1), (1, 0, 1), (1, 0, -1)], float)
    solid = np.concatenate([points, ground]), np.concatenate([crab.faces, len(points) + np.array([(0, 1, 2), (0, 2, 3)])])
    light = relief.light(points, mesh.normals(points, crab.faces), solid, 0.12, 0.001)
    triangle, share = mesh.lay(np.arange(crab.faces.size).reshape(-1, 3), crab.uv.reshape(-1, 2), SIZE)
    hit = triangle >= 0
    out = np.zeros((SIZE, SIZE))
    out[hit] = (light[crab.faces[triangle[hit]]] * share[hit]).sum(1)
    nearest = distance_transform_edt(~hit, return_distances=False, return_indices=True)
    return np.round(picture * (0.25 + 0.75 * out[tuple(nearest)].clip(0, 1))[..., None]).astype(np.uint8)


def tip(crab, name):
    """Where that part of it ends: at the point that is farthest from where it begins."""
    bone = crab.number[name]
    own = crab.points[crab.weights[:, bone] > 0.5]
    return own[np.linalg.norm(own - crab.joints[bone], axis=1).argmax()]


def crab(path):
    """The crab near and far, and the picture of both. `tips` is where each of its legs ends."""
    points, faces, corners, picture = scan(path)
    own = limbs(points, faces)
    cut, closed, whose = apart(points, faces, own)
    few, triangles, places, uv = reduced(cut, closed, NEAR)
    colours = painted(few, triangles, places, uv, points, faces, corners, picture)
    # Whatever hangs together is one limb, or the body.
    piece, nearest = mesh.labels(triangles, len(few)), whose[mesh.Surface(cut, closed).tree.query(few)[1]]
    whole = np.array([np.bincount(nearest[piece == one]).argmax() for one in range(piece.max() + 1)])
    held = weights(few, whole[piece])
    bones, joints = skeleton()
    near = Boned(straight(few), triangles, uv[places], held, bones, straight([joints[name] for name in bones]))
    near.tips = {name[3:]: tip(near, "toe" + name[3:]) for name in LEGS}
    points, faces, corners, own = packing.lighter(near.points, near.faces, near.uv, near.weights, FAR / len(near.faces))
    return near, Boned(points, faces, corners, own, bones, near.joints), colours
