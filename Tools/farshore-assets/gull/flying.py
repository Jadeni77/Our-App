"""The gull with its wings open, out of the model "seagull v1".

It is made anew: every feather a thin shape with an edge of its own, its skin with fewer triangles, all of it with one
picture, coloured like a grown herring gull. Up to `metres` the numbers here are in the model's own units.
"""
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter

import glb
import mesh
import plumage
import plumes
from bird import Bird, about_x, about_z, both
from mesh import smooth
from plumage import FLESH, GREY, WHITE, YELLOW

METRES = 0.0493                 # one of the model's units: with that it is as long as the one that stands
STOUT = 1.17                    # so many times as thick as the model its body is: as thick as that of the one that stands
# The model has the broad wings and the fan of a crow. These are as long and as slender as a herring gull's, 1.4 m from tip
# to tip and a ninth of that broad, and its tail is closed: so much is left of how long they are, of how broad they are at
# the body and at the tips, and of how broad the tail is.
LONG, BROAD, TAIL = 0.87, (0.70, 0.56), 0.42
SIZE = 1024                     # the picture. In it are, from the left, from the top and how wide:
ROOM = dict(strips=(0, 0, 512), head=(512, 0, 512), arm=(0, 512, 512), body=(512, 512, 384), feet=(900, 516, 120),
            eye=(900, 644, 80))

# What hangs on what, and where it begins. On its right side it is mirrored.
CENTRE = dict(body=(None, (0, -0.6, 0.6)), neck1=("body", (0, -0.15, 2.4)), neck2=("neck1", (0, 0.25, 3.3)),
              head=("neck2", (0, 0.45, 4.15)), tail=("body", (0, -2.2, -1.7)))
SIDE = dict(arm=("body", (1.15, 0.75, 1.3)), fore=("arm", (3.8, 2.35, 0.0)), hand=("fore", (8.5, 5.4, 1.1)),
            sec1=("fore", (3.9, 1.95, -0.6)), sec2=("fore", (8.25, 5.0, 0.38)),
            pri1=("hand", (8.3, 5.05, 0.42)), pri2=("hand", (9.0, 5.87, 1.32)),
            leg=("body", (0.62, -2.6, 0.15)), heel=("leg", (0.78, -3.15, -1.05)), toes=("heel", (0.78, -4.75, -1.35)))
BONES = {name: above for name, (above, _) in CENTRE.items()}
JOINTS = [at for _, at in CENTRE.values()]
for letter, sign in (("L", 1), ("R", -1)):
    for name, (above, at) in SIDE.items():
        BONES[name + letter] = above if above == "body" else above + letter
        JOINTS.append((at[0] * sign, at[1], at[2]))
NUMBER = {name: k for k, name in enumerate(BONES)}

# The model has its body up and its wings high. Flying it is level.
LEVEL = dict(body=about_x(27), neck1=about_x(-9), neck2=about_x(-9), head=about_x(-4), tail=about_x(4),
             **both(arm=about_z(-29), leg=about_x(-8), heel=about_x(40), toes=about_x(22)))

# How finely it is cut up: the long feathers and the others from root to tip, and how much of the skin, the feet and the
# eyes is left. Near, the seams between the parts of the skin stay as they are: the picture would shift there.
NEAR = dict(long=(0, 0.3, 0.6, 0.85, 1), tail=(0, 0.5, 0.85, 1), short=(0, 0.5, 1), skin=0.25, seams=True, feet=0.0026, eye=0.06)
FAR = dict(long=(0, 0.6, 1), tail=(0, 0.75, 1), short=(0, 1), skin=0.055, seams=False, feet=0.0009, eye=0.02)


def model(path):
    """Its meshes by their names, each with its picture. Of some the places in the picture are counted from the next
    picture on."""
    file = glb.File(path)
    pictures = [np.asarray(picture).astype(float) for picture in file.pictures("RGBA")]
    found = {}
    for one, picture in zip(file.meshes(), [pictures[k] for k in (0, 1, 2, 3, 4, 4, 5)]):
        name = one.name.split("_")[1].rstrip("1").replace("feea", "fea")       # that is how it is spelled there
        points, faces, uv = one.points, one.faces, one.uv
        if name != "eye":
            uv = uv - np.floor(uv.mean(0))
        if name in found:
            before = found[name]
            points, faces, uv = (np.concatenate(both_of) for both_of in (
                (before[0], points), (before[1], faces + len(before[0])), (before[2], uv)))
        found[name] = (points, faces, uv, picture)
    return found


def there(room, uv):
    left, top, wide = ROOM[room]
    return (np.array([left, top]) + uv * wide) / SIZE


# ---- the feathers ----------------------------------------------------------------------------------------------------

def feathers(found, fine):
    """All of them as triangles, with their places in the picture, and what every point belongs to: whether that is one
    of the tail, on which side, and how far out its root is. The long ones are seen from both sides, those that cover
    them from one."""
    parts = []
    tail = [one for one in found if one.root[2] < -1.5]
    for side in (1, -1):
        own = [one for one in found if one.root[0] * side > 0 and one.root[2] > -1.5]
        long = sorted((one for one in own if len(one.points) == 65), key=lambda one: one.root[0] * side)
        for one in own:
            out = one.root[0] * side
            if any(one is other for other in long):
                k = next(k for k, other in enumerate(long) if other is one)
                left = len(long) - k
                above = ("outer" if left <= 2 else "next" if left <= 5 else "inner" if left <= 7
                         else "tertial" if k < 6 else "trailing")
                parts.append((one, above, above if left <= 7 else "under", fine["long"], (False, side, out)))
                continue
            # Over the long ones or under them: on which side of the closest of those it is.
            middle = (one.root + one.tip) / 2
            closest = min(long, key=lambda other: np.linalg.norm(other.root * 0.7 + other.tip * 0.3 - middle))
            a, b = closest.rows([0.3, 0.5])
            up = np.cross(b[1] - a[1], a[2] - a[0])
            isOver = (middle - (a[1] + b[1]) / 2) @ (up * np.sign(up[1])) > 0
            parts.append((one, "covert" if isOver else None, None if isOver else "white", fine["short"], (False, side, out)))
    parts += [(one, "white", "white", fine["tail"], (True, 0, 0)) for one in tail]

    points, faces, uv, about = [], [], [], []
    for one, above, below, cuts, who in parts:
        rows = one.rows(cuts)
        if above not in (None, "white"):
            # They are narrow where they begin, and one could look through the wing between them. So they begin as broad
            # as they are, and those that cover the others further ahead.
            broad = one.rows([0.5 if above == "covert" else 0.35])[0]
            rows[0] = rows[0, 1] + broad - broad[1]
            if above == "covert":
                rows[0] -= 0.2 * (rows[-1, 1] - rows[0, 1])
        if above in ("trailing", "tertial"):
            # Side by side the ends of these are the rear edge of the wing. With the points they have in the model that
            # would be a comb.
            broad, end = one.rows([0.6])[0], rows[-1, 1] - rows[-2, 1]
            rows[-2] = rows[-2, 1] + broad - broad[1]
            rows[-1] = rows[-1, 1] + 0.85 * (broad - broad[1]) - np.outer((0.35, 0, 0.35), end)
        middle = max(len(rows) // 2 - 1, 0)
        isUp = np.cross(rows[middle + 1, 1] - rows[middle, 1], rows[middle, 2] - rows[middle, 0])[1] > 0
        for kind, isTop in ((above, True), (below, False)):
            if kind is None:
                continue
            first = len(points)
            for cut, row in zip(cuts, rows):
                points += list(row)
                uv += [plumage.place(kind, across, cut) for across in (0, 0.5, 1)]
                about += [who] * 3
            for a in (first + 3 * row + column for row in range(len(cuts) - 1) for column in range(2)):
                faces += [(a, a + 3, a + 4), (a, a + 4, a + 1)] if isUp == isTop else [(a, a + 4, a + 3), (a, a + 1, a + 4)]
    faces = np.array(faces)
    return np.array(points), faces, there("strips", np.array(uv))[faces], about


def hold_feathers(points, about):
    """Those of the hand go from its first finger bone to its last, and those of the forearm from the elbow to the
    wrist: between two of them a wing opens like a fan."""
    held = np.zeros((len(points), len(BONES)))
    for i, (isTail, side, out) in enumerate(about):
        letter = "L" if side > 0 else "R"

        def hold(bone, much):
            held[i, NUMBER[bone]] = much

        if isTail:
            hold("tail", 1)
        elif out >= 8.26:
            share = np.clip((out - 8.28) / 0.72, 0, 1)
            hold("pri1" + letter, 1 - share)
            hold("pri2" + letter, share)
        elif out >= 3.9:
            share = (out - 3.9) / 4.36
            hold("sec1" + letter, 1 - share)
            hold("sec2" + letter, share)
        else:
            # Next to its body they go with the skin there, or they come through it.
            share, on = smooth(2.2, 3.9, out), smooth(0.85, 1.9, abs(points[i, 0]))
            hold("body", 1 - on)
            hold("arm" + letter, on * (1 - share))
            hold("sec1" + letter, on * share)
    return held


# ---- the rest of it --------------------------------------------------------------------------------------------------

def skin(meshes):
    """Its head, its body and the arms of its wings are one skin. What is see-through of it goes. Also says which of
    those three every triangle is of."""
    points, faces, uv, part, count = [], [], [], [], 0
    for number, (name, room) in enumerate((("head", "head"), ("wing", "arm"), ("body", "body"))):
        own, triangles, places, picture = meshes[name]
        alpha, corners = picture[..., 3], places[triangles]
        tall, wide = alpha.shape
        there_is = np.zeros(len(triangles), bool)
        for shares in ((1/3, 1/3, 1/3), (0.8, 0.1, 0.1), (0.1, 0.8, 0.1), (0.1, 0.1, 0.8), (0.45, 0.45, 0.1),
                       (0.45, 0.1, 0.45), (0.1, 0.45, 0.45)):
            at = np.einsum("nkj,k->nj", corners, np.array(shares))
            there_is |= alpha[(at[:, 1] * tall).astype(int).clip(0, tall - 1),
                              (at[:, 0] * wide).astype(int).clip(0, wide - 1)] > 110
        if name == "wing":
            # The loose tips under its shoulders have no place in a wing that beats. They face down, and its flank does not.
            x, y, z = own[triangles].mean(1).T
            x, down = abs(x), mesh.across(own, triangles)[:, 1] < 0
            there_is &= ~(down & (x > 0.75) & (x < 2.6) & (y < 0.45 + 0.62 * (x - 1.2)) & (z < 0.1))
        points.append(own)
        faces.append(triangles[there_is] + count)
        uv.append(there(room, corners[there_is].clip(0.002, 0.998)))
        part.append(np.full(there_is.sum(), number))
        count += len(own)
    return tuple(np.concatenate(lists) for lists in (points, faces, uv, part))


def hold_skin(points):
    held = {name: np.zeros(len(points)) for name in BONES}
    x, y, z = abs(points[:, 0]), points[:, 1], points[:, 2]
    wing = (y > -0.6 + 0.4 * (x - 1.0)) & (z > -1.9)
    arm, fore, hand = (smooth(start, end, x) * wing for start, end in ((0.85, 1.9), (3.2, 4.4), (7.9, 9.0)))
    one, two, three = (smooth(start, end, z) for start, end in ((1.9, 2.9), (2.9, 3.7), (3.8, 4.5)))
    tail = smooth(-1.2, -2.2, z)
    held["body"], held["tail"] = (1 - arm) * (1 - one) * (1 - tail), (1 - arm) * tail
    held["neck1"], held["neck2"], held["head"] = (1 - arm) * (one - two), (1 - arm) * (two - three), (1 - arm) * three
    for letter, own in (("L", points[:, 0] > 0), ("R", points[:, 0] <= 0)):
        held["arm" + letter], held["fore" + letter], held["hand" + letter] = (
            (arm - fore) * own, (fore - hand) * own, hand * own)
    return whole(held)


def hold_feet(points):
    held = {name: np.zeros(len(points)) for name in BONES}
    down, flat = smooth(-0.75, -1.25, points[:, 2]), smooth(-4.3, -5.0, points[:, 1])
    for letter, own in (("L", points[:, 0] > 0), ("R", points[:, 0] <= 0)):
        held["leg" + letter], held["heel" + letter], held["toes" + letter] = (
            (1 - down) * own, down * (1 - flat) * own, down * flat * own)
    return whole(held)


def hold_head(points):
    return whole({name: np.full(len(points), float(name == "head")) for name in BONES})


def whole(held):
    held = np.stack([held[name] for name in BONES], 1).clip(0)
    return held / held.sum(1, keepdims=True)


def lighter(points, faces, uv, ratio, part=None):
    """The same with fewer triangles. With `part`, a number for each triangle, all points between two parts stay."""
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True)
    points, faces, kept = mesh.weld(points, faces)
    ob = mesh.into_blender(points, faces)
    mesh.paint(ob, uv[kept])
    more = {}
    if part is not None:
        touched = np.zeros((len(points), part.max() + 1), bool)
        touched[faces, part[kept][:, None]] = True
        ob.vertex_groups.new(name="seams").add(np.flatnonzero(touched.sum(1) > 1).tolist(), 1.0, "REPLACE")
        more = dict(vertex_group="seams", invert_vertex_group=True, vertex_group_factor=1000)
    mesh.change(ob, "DECIMATE", ratio=ratio, **more)
    points, faces, corners, uv = mesh.out_of_blender(ob)
    return points, faces, uv[corners]


def sewn(points, faces, uv, part):
    """Its skin is open where feathers come out of it, behind its wings and at the end of its tail, and where its legs do.
    One would look into the bird there, and out of it on the other side. So all of that is closed."""
    points, faces, kept = mesh.weld(points, faces)
    uv, part = uv[kept], part[kept]
    more = []
    for ring in mesh.rings(faces):
        x, _, z = points[ring].T
        if z.mean() > 4 or len(ring) < 3:
            continue                                        # that is an eye, or nothing
        # Its upper edge and its lower one, from one end of it on: behind a wing from the place next to its body as far
        # out as is to be seen, anywhere else all of it.
        isWing = abs(x).max() > 3
        ring = np.roll(ring, -(abs(x) if isWing else x).argmin())
        one, other = ring, np.roll(ring[::-1], 1)
        ends = [int(np.argmax(abs(points[edge, 0]) > 3)) if isWing else len(ring) for edge in (one, other)]
        more.append((one[1], one[0], other[1]))
        a = b = 1
        while (a < ends[0] or b < ends[1]) and a + b < len(ring) - 1:
            to_a, to_b = (np.linalg.norm(points[one[a + i]] - points[other[b + 1 - i]]) for i in (1, 0))
            if b == ends[1] or (a < ends[0] and to_a < to_b):
                more.append((one[a + 1], one[a], other[b]))
                a += 1
            else:
                more.append((other[b], other[b + 1], one[a]))
                b += 1
    more, places = np.array(more), np.zeros((len(points), 2))
    places[faces.ravel()] = uv.reshape(-1, 2)
    # Whatever is new belongs to the part that the skin next to it is of.
    owner = np.zeros(len(points), int)
    owner[faces.ravel()] = np.repeat(part, 3)
    return points, np.concatenate([faces, more]), np.concatenate([uv, places[more]]), np.concatenate([part, owner[more[:, 0]]])


def bird(meshes, found, fine):
    """All of it, level, in metres, with the middle of its body in the middle."""
    parts = []
    points, faces, uv, about = feathers(found, fine)
    parts.append((points, faces, uv, hold_feathers(points, about)))
    points, faces, uv, part = sewn(*skin(meshes))
    points, faces, uv = lighter(points, faces, uv, fine["skin"], part if fine["seams"] else None)
    parts.append((points, faces, uv, hold_skin(points)))
    points, faces, uv, _ = meshes["feet"]
    points, faces, uv = lighter(points, faces, there("feet", uv.clip(0.01, 0.99))[faces], fine["feet"])
    parts.append((points, faces, uv, hold_feet(points)))
    points, faces, _, _ = meshes["eye"]
    # The middle of it is where its lids are open, and what is coloured of an eye is as large as that.
    uv = np.stack([0.5 + (points[:, 2] - 4.885) / 0.25, 0.5 - (points[:, 1] - 0.585) / 0.25], 1).clip(0.02, 0.98)
    points, faces, uv = lighter(points, faces, there("eye", uv)[faces], fine["eye"])
    parts.append((points, faces, uv, hold_head(points)))

    starts = np.cumsum([0] + [len(part[0]) for part in parts])
    whole_bird = Bird(
        np.concatenate([part[0] for part in parts]), np.concatenate([part[1] + start for part, start in zip(parts, starts)]),
        np.concatenate([part[2] for part in parts]), np.concatenate([part[3] for part in parts]), BONES, JOINTS).straight(LEVEL)
    middle = whole_bird.joints[0]
    points, joints = (slender(stouter((at - middle) * METRES), tail) for at, tail in (
        (whole_bird.points, whole_bird.weights[:, NUMBER["tail"]]), (whole_bird.joints, 0)))
    return Bird(points, whole_bird.faces, whole_bird.uv, whole_bird.weights, BONES, joints)


def stouter(at):
    """Its body thicker all round, and its wings only where they begin."""
    x, y, z = at.T
    more = (STOUT - 1) * smooth(0.21, 0.07, abs(x)) * smooth(0.27, 0.12, abs(z + 0.01))
    return np.stack([x * (1 + more), y * (1 + more), z], 1)


def slender(at, tail):
    """Its wings drawn in towards the body and towards their front edge, and its tail towards the middle. `tail` is how
    much of every point belongs to that."""
    x, y, z = at.T
    out, front = abs(x), 0.03
    broad = 1 - (1 - tail) * smooth(0.07, 0.20, out) * (1 - np.interp(out, (0.2, 0.8), BROAD))
    drawn = tail * out * (1 - TAIL) + (1 - tail) * (out - 0.07).clip(0) * (1 - LONG)
    return np.stack([np.sign(x) * (out - drawn), y, front + (z - front) * broad], 1)


# ---- the picture -----------------------------------------------------------------------------------------------------

def light(picture, broad, much=1.0):
    """How much brighter or darker a picture is at every place than round about."""
    bright, there_is = picture[..., :3].mean(2), (picture[..., 3] > 110).astype(float)
    mean = gaussian_filter(bright * there_is, broad) / gaussian_filter(there_is, broad).clip(1e-3)
    return np.where(there_is > 0, np.clip(1 + (bright / mean.clip(1) - 1) * much, 0.6, 1.25), 1.0)[..., None]


def picture(meshes, outlines):
    out = np.zeros((SIZE, SIZE, 3))

    def put(room, own):
        left, top, wide = ROOM[room]
        own = Image.fromarray(np.clip(own, 0, 255).astype(np.uint8))
        out[top:top + own.height * wide // own.width, left:left + wide] = np.asarray(
            own.resize((wide, own.height * wide // own.width), Image.LANCZOS))

    put("strips", plumage.strips(meshes["feathers"][3], outlines))
    own = meshes["head"][3]
    colour = own[..., :3]
    # Its bill, all of it yellow, and what is dark: the edge of its eyes, and where its bill opens. The rest of it is white.
    bill = smooth(45, 75, colour[..., 0] - colour[..., 2])[..., None]
    dark = smooth(110 - 62 * bill, 60 - 30 * bill, colour.mean(2)[..., None])
    put("head", ((WHITE * (1 - bill) + YELLOW * bill) * (1 - dark) + colour * dark) * (1 + (light(own, 40) - 1) * (1 - 0.6 * bill)))
    for name, room, much in (("wing", "arm", 1.2), ("body", "body", 0.5)):
        points, faces, uv, own = meshes[name]
        triangle, share = mesh.lay(faces, uv, len(own))
        hit = triangle >= 0
        grey = np.zeros(hit.shape)
        # Grey from above and white from below. The arm goes up from the body as steeply as the model has it, and the body
        # up in front.
        normals = mesh.normals(points, faces)
        at, way = ((values[faces[triangle[hit]]] * share[hit][..., None]).sum(1) for values in (points, normals))
        x, z = abs(at[:, 0]), at[:, 2]
        lean = smooth(1.0, 2.2, x) * np.radians(31)
        up = way[:, 1] * np.cos(lean) - way[:, 0] * np.sign(at[:, 0]) * np.sin(lean)
        if name == "body":
            up = way[:, 1] * np.cos(np.radians(27)) - way[:, 2] * np.sin(np.radians(27))
        grey[hit] = (smooth(0.02, 0.38, up) * smooth(2.75, 2.2, z + 0.25 * (1.2 - x).clip(0)) * smooth(-1.5, -0.9, z))
        nearest = distance_transform_edt(~hit, return_distances=False, return_indices=True)
        grey = grey[tuple(nearest)][..., None]
        put(room, (WHITE * (1 - grey) + GREY * grey) * light(own, 14, much))
    bright = meshes["feet"][3][..., :3].mean(2, keepdims=True)
    put("feet", FLESH * np.clip(1 + 0.6 * (bright / bright.mean() - 1), 0.6, 1.25))
    put("eye", meshes["eye"][3][..., :3] * 0.87)
    return np.round(out).astype(np.uint8)


def flying(path):
    """The bird near and far, and the picture of both."""
    meshes = model(path)
    points, faces, uv, own = meshes["feathers"]
    found, outlines = plumes.plumes(points, faces, uv, own[..., 3])
    return bird(meshes, found, NEAR), bird(meshes, found, FAR), picture(meshes, outlines)
