"""The gull that stands, out of the scan of a stuffed herring gull in a museum.

There it stands on a red base, looks aside with its bill open, and is mottled as they are before they are grown up. It
comes off its base, looks ahead, closes its bill and is coloured like a grown one. What the scan has of light and dark
between the feathers stays.
"""
import numpy as np
from scipy.ndimage import distance_transform_edt

import glb
import mesh
import packing
from bird import Bird, about_x, between
from mesh import smooth
from plumage import BLACK, FLESH, GREY, WHITE, YELLOW

LONG = 1.4111                   # so many times as large as the scan has it, from bill to tail it is 60 cm
TOP, UP = (0.01164003, -0.16268845, -0.02411646), (-0.00498447, 0.97869729, 0.20524808)     # of its base
HEADING = 53.0559               # degrees: from where it looks in the scan to straight ahead
MIDDLE = (0.00254, -0.02455)    # from there on it is left and right of it, and ahead and behind: in x and z
SIZE, NEAR, FAR = 512, 4600, 700

# Its head has a frame of its own, found by laying its two halves over one another: to its left, and ahead. Counted from
# the middle of it, in the scan as it stands there.
SKULL, LEFT, AHEAD = (0.0070, 0.4130, 0.2010), (0.8530, -0.3230, -0.4090), (0.0310, -0.0400, 0.0920)
GAPE = (-0.0155, 0.0180)        # the corner of its bill in there: up, and ahead
SHUT = 22.5                     # degrees that its lower half goes up by

RED, MOUTH = (np.array(c, float) for c in ((190, 62, 42), (186, 96, 82)))
EYE, PUPIL, RING = (np.array(c, float) for c in ((226, 208, 128), (24, 21, 20), (150, 92, 52)))

BONES = dict(body=None, neck1="body", neck2="neck1", head="neck2", jaw="head", tail="body",
             legL="body", heelL="legL", toesL="heelL", legR="body", heelR="legR", toesR="heelR")
JOINTS = dict(body=(0.003, 0.160, -0.004), neck1=(0, 0.300, 0.105), neck2=(0, 0.350, 0.150), head=(0.004, 0.395, 0.180),
              tail=(0, 0.185, -0.090), legL=(0.036, 0.150, 0.010), heelL=(0.036, 0.098, 0.018), toesL=(0.035, 0.012, 0.026),
              legR=(-0.029, 0.150, -0.014), heelR=(-0.030, 0.098, -0.024), toesR=(-0.031, 0.012, -0.027))


def frame():
    """The three ways of its head, as rows: to its left, up and ahead."""
    left, ahead = np.array(LEFT), np.array(AHEAD)
    left = left / np.linalg.norm(left)
    ahead = ahead - (ahead @ left) * left
    ahead /= np.linalg.norm(ahead)
    return np.stack([left, np.cross(ahead, left), ahead])


def in_its_head(points):
    return (points - np.array(SKULL)) @ frame().T


def scan(path):
    """The bird alone, on the ground, looking ahead: points, triangles, their places in the picture, and that."""
    file = glb.File(path)
    points, faces, uv = file.meshes()[0].points, file.meshes()[0].faces, file.meshes()[0].uv
    picture = np.asarray(file.pictures()[0]).astype(float)
    up = np.array(UP) / np.linalg.norm(UP)
    across, along = np.cross(up, [0, 1, 0]), up[1]
    k = np.array([[0, -across[2], across[1]], [across[2], 0, -across[0]], [-across[1], across[0], 0]])
    points = (points - np.array(TOP)) @ (np.eye(3) + k + k @ k / (1 + along)).T
    # Whatever is red and low is the base, and what is purple round its feet is the rim of it in the shade.
    own, middle = mesh.pick(picture, uv[faces].mean(1)), points[faces].mean(1)
    red = (own[:, 0] > 1.45 * own[:, 1]) & (own[:, 0] > 1.45 * own[:, 2])
    purple = own[:, 1] < 0.86 * (own[:, 0] + own[:, 2]) / 2
    faces = faces[(middle[:, 1] > 0.0012) & ~(red & (middle[:, 1] < 0.012)) & ~(purple & (middle[:, 1] < 0.006))]
    c, s = np.cos(np.radians(HEADING)), np.sin(np.radians(HEADING))
    points = points @ np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    corners = uv[faces]
    points, faces, whole = mesh.weld(points, faces)
    corners = corners[whole]
    pieces = mesh.labels(faces, len(points))[faces[:, 0]]
    largest = pieces == np.bincount(pieces).argmax()
    needed, faces = mesh.used(faces[largest])
    points = points[needed] - (MIDDLE[0], 0, MIDDLE[1])
    return points * LONG, faces, corners[largest], picture


def lower_edge(z):
    """How high the lower edge of its folded wing is, seen from the side."""
    return np.interp(z, [-0.30, -0.22, -0.142, -0.06, 0.05, 0.11, 0.14, 0.152],
                     [0.100, 0.125, 0.150, 0.168, 0.205, 0.255, 0.300, 0.330])


def rear_of_bill(up):
    """How far ahead its bill begins at that height, in its head's frame. Behind there are feathers, and at the corner of
    it the skin goes back as far as under its eye."""
    return np.interp(up, [-0.040, -0.033, -0.026, -0.022, -0.019, -0.0155, -0.011, -0.006, 0.0, 0.003, 0.010],
                     [0.052, 0.049, 0.043, 0.035, 0.026, 0.016, 0.024, 0.034, 0.045, 0.052, 0.054])


def colours(at, way, light):
    """What a grown herring gull is like at those places. `way` is where the skin faces there, and `light` how much
    brighter or darker the scan is there than round about."""
    x, y, z = at.T
    out = np.tile(WHITE, (len(at), 1))

    def put(colour, much):
        out[:] = out * (1 - much)[:, None] + colour * much[:, None]

    # The cape: its back and its folded wings, down to their lower edge, and forward to the root of its neck.
    wing = smooth(-0.004, 0.006, y - lower_edge(z))
    put(GREY, wing * smooth(0.160, 0.140, z + 0.55 * (y - 0.33).clip(0)))
    # Behind it a white line, and then the black tips, with a white spot at the end of each feather.
    back = z + 0.35 * (y - 0.15) + 0.022 * (light - 1)
    put(WHITE, wing * smooth(-0.150, -0.160, back + 0.10 * (y - lower_edge(z) - 0.03).clip(0)))
    put(BLACK, wing * smooth(-0.163, -0.172, back))
    for spot in (-0.212, -0.240, -0.266, -0.291):
        away = np.hypot((z - spot) / 0.0050, (y - (0.114 + (spot + 0.30) * 0.55)) / 0.0065)
        put(WHITE, wing * smooth(1.2, 0.8, away))
    legs = np.minimum(np.hypot(x - 0.036, z - 0.02), np.hypot(x + 0.030, z + 0.026))
    put(FLESH, np.maximum(smooth(0.150, 0.136, y) * smooth(0.05, 0.04, legs), smooth(0.025, 0.018, y)))

    # Its head.
    p, facing = in_its_head(at), way @ frame().T
    left, up, ahead = p.T
    close = np.abs(left) < 0.05
    bill = smooth(-0.0015, 0.0015, ahead - rear_of_bill(up)) * close * (up > -0.046) * (up < 0.014)
    put(YELLOW, bill)
    put(RED, bill * smooth(0.0085, 0.0055, np.hypot(ahead - 0.083, up + 0.034)))
    # What shows only while its bill is open: the upper half from below and the lower one from above.
    line = GAPE[0] + (ahead - GAPE[1]) * 0.02
    inside = np.where(up > line, smooth(-0.25, -0.65, facing[:, 1]), smooth(0.35, 0.75, facing[:, 1]))
    put(MOUTH, bill * inside)
    for side, middle in ((1, 0.0045), (-1, 0.0005)):
        away = np.hypot(ahead - middle, up - 0.0125) + 1.0 * (left * side < 0.015)
        put(RING, smooth(0.0060, 0.0052, away))
        put(EYE, smooth(0.0050, 0.0042, away))
        put(PUPIL, smooth(0.0029, 0.0021, away))
    return out * light[:, None]


def weights(points):
    """How much every bone holds of each point."""
    x, y, z = points.T
    held = {name: np.zeros(len(points)) for name in BONES}
    # Its neck goes up and ahead. The bend of the wings beside it stays where it is.
    along = (points - np.array(JOINTS["neck1"])) @ np.array((0, 0.79, 0.613))
    free = 1 - smooth(0.050, 0.075, np.abs(x)) * smooth(0.385, 0.365, y)
    one, two, three = (smooth(start, end, along) * free for start, end in ((-0.030, 0.035), (0.030, 0.085), (0.080, 0.125)))
    p = in_its_head(points)
    ahead, up = p[:, 2] - GAPE[1], p[:, 1] - GAPE[0]
    # The lower half of its bill, and with it the skin of its chin. Between the two halves all of it folds up.
    angle = np.degrees(np.arctan2(up, ahead.clip(1e-4)))
    lower = smooth(9, -7, angle) * smooth(-0.012, 0.012, ahead) * (np.abs(p[:, 0]) < 0.05)
    lower *= smooth(-0.075, -0.045, p[:, 1])
    held["neck1"], held["neck2"] = one - two, two - three
    held["head"], held["jaw"] = three * (1 - lower), three * lower
    # What is under the tips of its wings.
    tail = smooth(0.006, -0.006, y - (0.137 + 0.40 * (z + 0.10))) * smooth(-0.075, -0.110, z)
    held["tail"] = tail
    rest = 1 - one - tail
    for side in "LR":
        hip, heel, toes = (np.array(JOINTS[bone + side]) for bone in ("leg", "heel", "toes"))
        share = np.clip((heel[1] - y) / (heel[1] - toes[1]), 0, 1)[:, None]
        away = np.hypot(*((points - (heel + (toes - heel) * share))[:, [0, 2]]).T)
        mine = smooth(0.036, 0.022, away) * smooth(0.168, 0.138, y)
        # Its left foot reaches in front of the right one.
        isLeft = z > np.interp(x, [-0.04, -0.03, -0.02, -0.01, 0, 0.01], [0.043, 0.041, 0.039, 0.036, 0.026, 0.0])
        mine = np.where(y < 0.030, isLeft == (side == "L"), mine)
        mine = mine * rest * (z > -0.09)
        down, flat = smooth(0.108, 0.088, y), smooth(0.022, 0.011, y)
        held["leg" + side], held["heel" + side], held["toes" + side] = mine * (1 - down), mine * (down - flat), mine * flat
        rest = rest - mine
    held["body"] = rest
    held = np.stack([held[name] for name in BONES], 1).clip(0)
    return held / held.sum(1, keepdims=True)


def straightened(bird):
    """Its bill closed, looking ahead, its body more level, and its feet side by side."""
    level = about_x(13)
    looks = np.stack([(1, 0, 0), (0, np.cos(np.radians(12)), np.sin(np.radians(12))),
                      (0, -np.sin(np.radians(12)), np.cos(np.radians(12)))], 1) @ frame()
    one, two = between(level, looks, 0.30), between(level, looks, 0.65)
    left = frame()[0]
    shut = np.outer(left, left) + np.cos(np.radians(SHUT)) * (np.eye(3) - np.outer(left, left)) + np.sin(np.radians(-SHUT)) * np.array(
        [[0, -left[2], left[1]], [left[2], 0, -left[0]], [-left[1], left[0], 0]])
    pose = dict(body=level, neck1=level.T @ one, neck2=one.T @ two, head=two.T @ looks, jaw=shut, tail=about_x(17))
    for side, x in (("L", 0.036), ("R", -0.030)):
        bird.step(pose, side, (x, 0.012, 0.004))
    bird = bird.straight(pose)
    # The middle of it is where it has its feet.
    move = np.array([-0.003, 0, 0])
    return Bird(bird.points + move, bird.faces, bird.uv, bird.weights, bird.above, bird.joints + move)


def lighter(points, faces, ratio, uv=None):
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = mesh.into_blender(points, faces)
    if uv is not None:
        mesh.paint(ob, uv)
    mesh.change(ob, "DECIMATE", ratio=ratio)
    return ob


def standing(path):
    """The bird near and far, and the picture of both."""
    import bpy
    points, faces, corners, picture = scan(path)
    ob = lighter(points, faces, NEAR / len(faces))
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=np.radians(66), island_margin=0.006, area_weight=0.2)
    bpy.ops.object.mode_set(mode="OBJECT")
    few, triangles, places, uv = mesh.out_of_blender(ob)

    # For every point of the new picture the place on the scan.
    triangle, share = mesh.lay(places, uv, SIZE)
    hit = triangle >= 0
    at = (few[triangles[triangle[hit]]] * share[hit][..., None]).sum(1)
    on, part, _ = mesh.Surface(points, faces).closest(at)
    own = mesh.pick(picture, (corners[on] * part[..., None]).sum(1)).mean(1)
    way = (mesh.normals(points, faces)[faces[on]] * part[..., None]).sum(1)
    # How bright the scan is at each of its points, and how bright it is round about.
    bright = mesh.pick(picture, corners.reshape(-1, 2)).mean(1)
    broad = np.bincount(faces.ravel(), bright, len(points)) / np.bincount(faces.ravel(), minlength=len(points)).clip(1)
    round_about = mesh.neighbours(faces, len(points))
    for _ in range(60):
        broad = 0.5 * broad + 0.5 * (round_about @ broad)
    light = np.clip(1 + (own / (broad[faces[on]] * part).sum(1).clip(8) - 1) * 0.7, 0.62, 1.2)
    painted = np.zeros((SIZE, SIZE, 3))
    painted[hit] = colours(at, way, light)
    nearest = distance_transform_edt(~hit, return_distances=False, return_indices=True)
    painted = np.round(painted[tuple(nearest)].clip(0, 255)).astype(np.uint8)

    joints = dict(JOINTS)
    joints["jaw"] = tuple(np.array(SKULL) + np.array((0, *GAPE)) @ frame())
    held = weights(few)
    names = list(BONES)
    # In the scan its feet stand so close that they hang together. They have to walk.
    left, right = (held[:, [names.index(bone + side) for bone in ("heel", "toes")]].sum(1) > 0.5 for side in "LR")
    apart = ~(left[triangles].any(1) & right[triangles].any(1))
    near = straightened(Bird(few, triangles[apart], uv[places][apart], held, BONES, [joints[name] for name in BONES]))
    points, faces, corners, own = packing.lighter(near.points, near.faces, near.uv, near.weights, FAR / len(near.faces))
    return near, Bird(points, faces, corners, own, BONES, near.joints), painted
