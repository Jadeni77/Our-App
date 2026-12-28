"""From the body with the scan's head to two animals: the model's antlers off and the skull closed, a sloping rump, a
longer tail, a tucked-up belly; the buck with a thick neck, the doe slim and with a finer head."""
import numpy as np

import mesh
from mesh import smooth


def animals(body):
    """The skins of the buck and of the doe. Apart from where their points are they are the same."""
    skin = closed(bare(body))
    names = body.names.tolist()
    points, joints, ends = rump(skin["points"]), rump(body.joints), rump(body.ends)
    points, joints, ends = tail(points, joints, ends, skin["weights"], names)
    mean = mesh.neighbours(skin["faces"], len(points))
    skin.update(names=body.names, parents=body.parents, joints=joints, ends=ends, eye_faces=body.eye_faces)
    buck = neck(points, joints, skin["weights"], names, mean)
    doe = slim(points, skin["weights"], names, mean, skin["domes"])
    return {**skin, "points": buck, "eyes": body.eyes}, {**skin, "points": doe, "eyes": body.eyes * [0.925, 1, 1]}


# ---- without the model's antlers -------------------------------------------------------------------------------------

def bare(body):
    """The skin without the antlers, and a low dome over either hole."""
    points, faces, corners, uv = body.points, body.faces, body.corners, body.uv
    weights = body.weights / body.weights.sum(1, keepdims=True)
    piece = mesh.pieces(faces, corners, uv)
    height = points[faces].mean(1)[:, 1]
    antlers = np.isin(piece, [k for k in np.unique(piece) if height[piece == k].mean() > 1.27])
    before = {tuple(sorted(ring)) for ring in mesh.rings(faces)}
    faces, corners = faces[~antlers], corners[~antlers]
    domes = []
    for ring in mesh.rings(faces):
        if tuple(sorted(ring)) in before:
            continue
        more = dome(points, weights, np.array(ring), len(points), len(uv))
        points, weights, uv = (np.concatenate(pair) for pair in zip((points, weights, uv), more[:3]))
        faces, corners = np.concatenate([faces, more[3]]), np.concatenate([corners, more[4]])
        domes.append(more[5])
    needed, faces = mesh.used(faces)
    places, corners = mesh.used(corners)
    return dict(
        points=points[needed], weights=weights[needed], faces=faces,
        uv=uv[places], corners=corners, domes=np.array(domes))


def dome(points, weights, ring, first, first_uv):
    """Two rings of points pulled inwards from the edge of the hole, then one in the middle.

    In the picture it is a disc where the old antlers were. Also gives the middle of the hole, which way is up from
    there, and how far it is to the edge.
    """
    count = len(ring)
    middle = points[ring].mean(0)
    spokes = points[ring] - middle
    up = np.cross(spokes, np.roll(spokes, -1, 0)).sum(0)
    up /= np.linalg.norm(up)
    if up[1] < 0:
        up = -up
    radius = np.linalg.norm(spokes, axis=1).mean()
    aside = np.cross(up, [0, 0, 1.0])
    angle = np.unwrap(np.arctan2(spokes @ aside, spokes @ np.cross(aside, up)))
    circle = np.stack([np.cos(angle), np.sin(angle)], 1)
    disc = np.array([0.80 if middle[0] > 0 else 0.65, 0.90])

    inner = [middle + spokes * 0.66 + up * radius * 0.20, middle + spokes * 0.33 + up * radius * 0.30]
    new = np.concatenate(inner + [(middle + up * radius * 0.34)[None]])
    held = np.concatenate([weights[ring], weights[ring], weights[ring].mean(0)[None]])
    uv = np.concatenate([disc + circle * 0.030, disc + circle * 0.030 * 0.66, disc + circle * 0.030 * 0.33, disc[None]])
    rows = [ring, first + np.arange(count), first + count + np.arange(count)]
    faces = fans(rows, first + 2 * count)
    corners = fans([first_uv + k * count + np.arange(count) for k in range(3)], first_uv + 3 * count)
    inwards = (mesh.across(np.concatenate([points, new]), faces) * up).sum(1) < 0
    faces[inwards], corners[inwards] = faces[inwards][:, ::-1], corners[inwards][:, ::-1]
    return new, held, uv, faces, corners, [*middle.round(4), *up.round(3), round(float(radius), 4)]


def fans(rings, middle):
    """Triangles from every ring to the next, and from the last one to the middle."""
    found = []
    for outer, inner in zip(rings, rings[1:]):
        after = np.roll(outer, -1)
        found.append(np.stack([after, outer, inner], 1))
        found.append(np.stack([after, inner, np.roll(inner, -1)], 1))
    last = rings[-1]
    found.append(np.stack([np.roll(last, -1), last, np.full(len(last), middle)], 1))
    return np.concatenate(found)


def closed(skin):
    """Closes the two slits the model was left with, between the lips and under the tail."""
    faces, corners = skin["faces"], skin["corners"]
    own = {}
    for point, corner in zip(faces.ravel().tolist(), corners.ravel().tolist()):
        own.setdefault(point, corner)
    for ring in mesh.rings(faces):
        more = np.array([(ring[0], ring[k + 1], ring[k]) for k in range(1, len(ring) - 1)])
        faces = np.concatenate([faces, more])
        corners = np.concatenate([corners, np.vectorize(own.get)(more)])
    return {**skin, "faces": faces, "corners": corners}


# ---- the shape of a whitetail ----------------------------------------------------------------------------------------

def rump(points):
    """The croup slopes down to the tail and its corner is round; the belly rises towards the groin."""
    x, y, z = points.T
    down = 0.062 * smooth(-0.40, -0.68, z) * smooth(0.56, 0.86, y)
    ahead = 0.018 * smooth(0.70, 0.88, y) * smooth(-0.56, -0.66, z) * (1 - smooth(-0.70, -0.76, z))
    belly = np.exp(-((z + 0.32) / 0.17) ** 2) * (1 - smooth(0.52, 0.66, y)) * smooth(0.40, 0.50, y)
    return np.stack([x, y - down + 0.026 * belly, z + ahead], 1)


def tail(points, joints, ends, weights, names):
    """A third longer, and with hanging hair."""
    upper, lower = names.index("tail1"), names.index("tail2")
    root = joints[upper]
    way = ends[lower] - root
    way = way / np.linalg.norm(way)

    def longer(places, share):
        return places + (np.maximum((places - root) @ way, 0) * share)[:, None] * 0.34 * way

    points = longer(points, smooth(0.25, 0.95, weights[:, upper] + weights[:, lower]))
    joints, ends = joints.copy(), ends.copy()
    joints[lower] = longer(joints[[lower]], np.ones(1))[0]
    ends[lower] = longer(ends[[lower]], np.ones(1))[0]
    ends[upper] = joints[lower]
    return points, joints, ends


def neck(points, joints, weights, names, mean):
    """The buck's is thicker round its own axis: by a quarter half way up, a little less where it leaves the trunk."""
    line = joints[[names.index(name) for name in ("chest", "neck1", "neck2", "neck3", "head")]]
    line[0] = line[1] + (line[1] - line[2])                 # below the shoulders it goes on as it came
    # The closest place on that line, how far away it is, and how far along the line.
    foot, nearest, along = np.zeros_like(points), np.full(len(points), 1e9), np.zeros(len(points))
    for k in range(len(line) - 1):
        way = line[k + 1] - line[k]
        share = np.clip(((points - line[k]) @ way) / (way @ way), 0, 1)
        on = line[k] + share[:, None] * way
        away = np.linalg.norm(points - on, axis=1)
        closer = away < nearest
        nearest[closer], foot[closer], along[closer] = away[closer], on[closer], k + share[closer]
    held = weights[:, [names.index(name) for name in ("neck1", "neck2", "neck3")]].sum(1)
    held = (held + 0.35 * weights[:, names.index("chest")] + 0.5 * weights[:, names.index("head")]).clip(0, 1)
    thicker = np.interp(along, [0, 0.9, 2.0, 3.0, 3.75, 4.0], [0, 0.22, 0.25, 0.25 * 0.80, 0.25 * 0.28, 0]) * held
    move = (points - foot) * thicker[:, None]
    for _ in range(22):
        move = 0.5 * move + 0.5 * (mean @ move)
    return points + move


def slim(points, weights, names, mean, domes):
    """The doe's head is narrower, and smooth where a buck has his antlers."""
    head = weights[:, [names.index("head"), names.index("jaw")]].sum(1)
    narrow = 1 - 0.075 * smooth(0.3, 1.0, head) * (1 - smooth(0.44, 0.52, points[:, 2]) * 0.2)
    away = np.min([np.linalg.norm(points - middle, axis=1) for middle in domes[:, :3]], 0)
    even = 0.6 * (1 - smooth(0.020, 0.045, away))
    for _ in range(60):
        points = points + even[:, None] * (mean @ points - points)
    points[:, 0] *= narrow
    return points
