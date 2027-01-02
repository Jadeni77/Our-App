"""Turns Rocketbox figures and motion capture into the two people you can play.

    python people.py <folder of Rocketbox files> <Resources> f|m

Writes `person-<f|m>.body` (skeleton, skin, and every move the game uses) and
its pictures. A phone cannot read FBX, and SceneKit's own format would hide the
two things the game needs to know: how fast each walk really travels, so that
feet stay where they land, and where the lowest foot is in every frame.

Needs Blender as a module (`bpy`), numpy and pillow. The figures and nearly all
of the motion are Microsoft Rocketbox, MIT. Nobody in there swings an axe, digs,
throws a spear, fishes or lies down to sleep. Those are recordings of Carnegie
Mellon's, `80_71.bvh`, `79_04.bvh`, `111_33.bvh`, `80_12.bvh` and `114_02.bvh`; see
Resources/ASSETS.md.
"""
import json, math, os, sys
import bpy
import numpy as np
from mathutils.bvhtree import BVHTree
from PIL import Image, ImageFilter

SRC, OUT, WHO = sys.argv[1:4]
FIGURE, CODE = {"f": ("Female_Adult_04", "f004"), "m": ("Male_Adult_05", "m009")}[WHO]
# move: file, first and last frame (None is all of it), keep every nth, does it loop
MOVES = {
    "idle": ("idle_neutral_01", None, 2, True), "breathe": ("idle_breathe_01", None, 2, True),
    "look": ("idle_look_around_01", None, 2, False),
    "walk": ("walk_neutral_01", None, 1, True), "run": ("run_neutral_01", None, 1, True),
    "weary": ("walk_slow_01", None, 1, True),
    "kneel": ("crouch_in", None, 1, False), "work": ("crouch_gestic", (40, 190), 2, True), "rise": ("crouch_out", None, 1, False),
}
# Out of another library: file, first and last frame, keep every nth, how many of them go by in a
# second. The strokes go round from the moment the axe hits, or the spade is in the ground, through two of them, to that moment again.
# Whoever throws stands, takes a step back, throws, and stands where they stood, on the same left foot. Whoever fishes stands there
# with their hands down, swings a rod back and out over the water, and waits with it: that one does not end as it begins.
BORROWED = {"chop": ("80_71.bvh", (741, 958), 2, 84), "throw": ("111_33.bvh", (604, 994), 2, 120), "dig": ("79_04.bvh", (298, 580), 2, 120),
            "fish": ("80_12.bvh", (120, 540), 2, 120)}
ONCE = {"fish"}
# A recording of somebody lying on their right side, and the frame in which they lie as if asleep.
ASLEEP = ("114_02.bvh", 270)
# Which joint there turns which bone here.
JOINTS = {"Pelvis": "Hips", "Spine": "LowerBack", "Spine1": "Spine", "Spine2": "Spine1", "Neck": "Neck", "Head": "Head"}
for side, s in (("Left", "L"), ("Right", "R")):
    JOINTS |= {f"{s} {b}": side + j for b, j in dict(Clavicle="Shoulder", UpperArm="Arm", Forearm="ForeArm", Hand="Hand", Thigh="UpLeg", Calf="Leg", Foot="Foot", Toe0="ToeBase").items()}
FACE = ("Eye", "Jaw", "Lip", "Tongue", "Mouth", "Masseter", "Caninus", "lip", "Cheek", "brow", "Nose")
# The one thing in a face that moves here: eyes close. What pulls the lids is not a bone of the game's.
LIDS = [f"Bip01 {s}EyeBlink{end}" for s in "LR" for end in ("Top", "Bottom")]
C = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], float)        # Blender's z is up; the game's is y


def bring(name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, name))
    rig = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
    return rig


def spin(m):                                                   # nearest pure rotation
    u, _, v = np.linalg.svd(np.asarray(m, float)[:3, :3]); return u @ v


def quat(r):
    from mathutils import Matrix
    q = Matrix(r.tolist()).to_quaternion(); return np.array([q.x, q.y, q.z, q.w])


rig = bring(FIGURE + ".fbx")
body = next(o for o in bpy.context.scene.objects if o.type == "MESH")
bones = [b for b in rig.data.bones if not any(k in b.name for k in FACE)]
names = [b.name for b in bones]; index = {n: i for i, n in enumerate(names)}
def keeper(b):
    while b.name not in index: b = b.parent
    return index[b.name]
fold = {b.name: keeper(b) for b in rig.data.bones}
parent = [index[b.parent.name] if b.parent else -1 for b in bones]
rw = np.array(rig.matrix_world)
rest_r = [C @ spin(rw @ np.array(b.matrix_local)) for b in bones]
rest_p = [C @ (rw @ np.array(b.matrix_local))[:3, 3] for b in bones]

# Which way is the figure looking? From heel to toe. Turn that to +z.
toe = rest_p[index["Bip01 L Toe0"]] - rest_p[index["Bip01 L Foot"]] + rest_p[index["Bip01 R Toe0"]] - rest_p[index["Bip01 R Foot"]]
a = -math.atan2(toe[0], toe[2]); TURN = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]])
middle = np.array([rest_p[0][0], 0, rest_p[0][2]])
rest_r = [TURN @ r for r in rest_r]; rest_p = [TURN @ (p - middle) for p in rest_p]
offset = [rest_r[p].T @ (rest_p[i] - rest_p[p]) if p >= 0 else rest_p[i] for i, p in enumerate(parent)]
def reach(p): return sum(np.linalg.norm(p[index[b]] - p[index[c]]) for b, c in (("Bip01 L Thigh", "Bip01 L Calf"), ("Bip01 L Calf", "Bip01 L Foot")))
legs = reach(rest_p)

# ---- the skin ----------------------------------------------------------------
m = body.data; m.calc_loop_triangles(); n = len(m.loop_triangles)
mw = np.array(body.matrix_world)
co = np.empty(len(m.vertices) * 3, np.float32); m.vertices.foreach_get("co", co); co = co.reshape(-1, 3) @ mw[:3, :3].T + mw[:3, 3]
co = (co @ C.T - middle) @ TURN.T
nor = np.empty(len(m.loops) * 3, np.float32); m.corner_normals.foreach_get("vector", nor); nor = nor.reshape(-1, 3) @ spin(mw).T @ C.T @ TURN.T
uv = np.empty(len(m.loops) * 2, np.float32); m.uv_layers.active.data.foreach_get("uv", uv); uv = uv.reshape(-1, 2) * [1, -1] + [0, 1]
tri = np.empty(n * 3, np.int32); m.loop_triangles.foreach_get("vertices", tri)
loop = np.empty(n * 3, np.int32); m.loop_triangles.foreach_get("loops", loop)
mat = np.empty(n, np.int32); m.loop_triangles.foreach_get("material_index", mat)
groups = {g.index: g.name for g in body.vertex_groups}
W, pulled = np.zeros((len(m.vertices), len(bones))), np.zeros((len(m.vertices), len(LIDS)))
for v in m.vertices:
    for g in v.groups:
        if groups[g.group] in fold: W[v.index, fold[groups[g.group]]] += g.weight
        if groups[g.group] in LIDS: pulled[v.index, LIDS.index(groups[g.group])] += g.weight
W /= np.maximum(W.sum(1, keepdims=True), 1e-9)
if WHO == "f":
    # **Boots to cross an island in.** Hers come with pointed toes, on heels a centimetre across.
    # The toes are let out. By how far ahead of the middle of the foot: how far they go to either
    # side of theirs, how high the sole is over the ground (both as they came, and as they are to
    # be), and how much taller the boot gets over its sole.
    AHEAD = [0.045, 0.065, 0.080, 0.100, 0.113, 0.123]; TALLER = [1, 1.15, 1.25, 1.30, 1.30, 1.25]
    WIDE = [0.0420, 0.0367, 0.0312, 0.0228, 0.0140, 0.0036], [0.0420, 0.0412, 0.0388, 0.0328, 0.0245, 0.0115]
    SOLE = [0, 0, 0.003, 0.008, 0.012, 0.014], [0, 0, 0.002, 0.005, 0.008, 0.010]
    def let_out(p):
        (wide, wider), (sole, lower), (taller,) = ([np.interp(p[:, 2], AHEAD, row) for row in rows] for rows in (WIDE, SOLE, [TALLER]))
        middle = np.sign(p[:, 0]) * 0.141
        return np.column_stack([middle + (p[:, 0] - middle) * wider / wide, lower + (p[:, 1] - sole) * taller, p[:, 2]])
    whose = np.empty(len(m.loops), np.int32); m.loops.foreach_get("vertex_index", whose)
    toes = (co[:, 2] > AHEAD[0]) & (co[:, 1] < 0.1); lit = np.where(toes[whose])[0]; at = co[whose[lit]].astype(float)
    stretch = np.stack([(let_out(at + e) - let_out(at - e)) / 2e-4 for e in np.eye(3) * 1e-4], 2)       # and stretched, a surface faces another way
    faces = np.linalg.solve(stretch.transpose(0, 2, 1), nor[lit][:, :, None])[:, :, 0]
    nor[lit] = faces / np.linalg.norm(faces, axis=1, keepdims=True); co[toes] = let_out(co[toes].astype(float))
    # Each heel makes way for a block: from the edge it hung on straight down to the ground, no
    # higher and no lower than it was, so that every move still fits.
    for side in (-1, 1):
        thin = (co[:, 1] < 0.030) & (co[:, 2] < -0.075) & (co[:, 0] * side > 0)
        corners, loops = tri.reshape(-1, 3), loop.reshape(-1, 3); gone = thin[corners].any(1)
        painted = {(t[i], t[j]): uv[l[[i, j]]] for t, l in zip(corners[gone], loops[gone]) for i in range(3) for j in range(3)}
        tip = uv[loops[gone][co[corners[gone], 1] < 0.005]].mean(0)
        edge = np.setdiff1d(corners[gone], np.where(thin)[0]); seat = co[edge].mean(0)
        edge = edge[np.argsort(np.arctan2(co[edge, 0] - seat[0], co[edge, 2] - seat[2]))]; k = len(edge)
        low = np.arange(k) + len(co); co = np.vstack([co, (seat + (co[edge] - seat) * 0.95) * [1, 0, 1]]).astype(np.float32)
        # Its lower end hangs on the foot alone. The edge above hangs on the leg as well, here
        # and there, and a block that did would fold and come open whenever she kneels.
        W = np.vstack([W, np.eye(len(bones))[[index["Bip01 L Foot" if side > 0 else "Bip01 R Foot"]] * k]])
        out = np.cross(co[low] - co[edge], co[np.roll(edge, -1)] - co[edge]); out /= np.linalg.norm(out, axis=1, keepdims=True)
        both = out + np.roll(out, 1, 0); is_round = np.linalg.norm(both, axis=1) > 1.8; both /= np.linalg.norm(both, axis=1, keepdims=True)
        made = []                                              # point, light and paint of every corner
        for i in range(k):
            j = (i + 1) % k; a, b = painted[edge[i], edge[j]]; left, right = (both[e] if is_round[e] else out[i] for e in (i, j))
            quad = (low[i], left, tip + (a - tip) * 0.4), (low[j], right, tip + (b - tip) * 0.4), (edge[j], right, b), (edge[i], left, a)
            made += [quad[c] for c in (0, 1, 2, 0, 2, 3)]
        made += [(low[c], [0, -1, 0], tip) for i in range(1, k - 1) for c in (0, i + 1, i)]
        points, lights, paints = zip(*made); stay = np.repeat(~gone, 3)
        tri, loop = np.append(tri[stay], points), np.append(loop[stay], np.arange(len(made)) + len(nor)); mat = np.append(mat[~gone], np.full(len(made) // 3, mat[gone][0])); n = len(mat)
        nor, uv = np.vstack([nor, lights]), np.vstack([uv, paints])
four = np.argsort(-W, 1)[:, :4]; w4 = np.take_along_axis(W, four, 1); w4 /= np.maximum(w4.sum(1, keepdims=True), 1e-9)
skull, hair = (next(k for k in range(len(m.materials)) if m.materials[k].name.endswith(part)) for part in ("head", "opacity"))
if WHO == "f":                                                 # earrings: the one ring drawn on the hair sheet
    ring = (mat == hair) & (np.hypot(*(uv[loop].reshape(-1, 3, 2).mean(1) - [273 / 512, 391 / 512]).T) < 0.06)
    keep = np.repeat(~ring, 3); tri, loop, mat = tri[keep], loop[keep], mat[~ring]; n = len(mat); print("earrings:", ring.sum(), "triangles gone")
# Hair stands up in strips, and lit as the strips they are they draw a grid over the
# head. Each takes its light as the head right under it does, and on both sides alike.
under, faces = tri.reshape(-1, 3)[mat == skull], nor[loop].reshape(-1, 3, 3)[mat == skull]
tree = BVHTree.FromPolygons(co.tolist(), under.tolist())
for k in np.unique(loop[np.repeat(mat == hair, 3)]):
    at, _, face, _ = tree.find_nearest(co[m.loops[k].vertex_index])
    corners = co[under[face]]; share = np.linalg.lstsq(np.vstack([corners.T, np.ones(3)]), np.append(at, 1), rcond=None)[0]
    lit = share @ faces[face]; nor[k] = lit / np.linalg.norm(lit)
back = np.repeat(mat == hair, 3)
tri, loop = (np.append(a, a[back].reshape(-1, 3)[:, ::-1]) for a in (tri, loop)); mat = np.append(mat, mat[mat == hair])
order = np.argsort(np.repeat(mat, 3), kind="stable")           # one run of triangles to each material
tri, loop, part = tri[order], loop[order], np.repeat(mat, 3)[order]
key = np.column_stack([tri, np.round(uv[loop] * 8192), np.round(nor[loop] * 60)]).astype(np.int64)
_, first, idx = np.unique(key, axis=0, return_index=True, return_inverse=True); idx = idx.reshape(-1)
V, L = tri[first], loop[first]
parts = [dict(material=m.materials[k].name.split("_")[-1], first=int(np.argmax(part == k)), count=int((part == k).sum())) for k in range(len(m.materials))]

rec = np.zeros(len(V), dtype=[("p", "<f4", 3), ("n", "i1", 4), ("uv", "<i2", 2), ("w", "u1", 4), ("b", "u1", 4)])
rec["p"] = co[V]; rec["n"][:, :3] = np.round(np.clip(nor[L], -1, 1) * 127); rec["uv"] = np.round(uv[L] * 8192)
ww = np.round(w4[V] * 255).astype(int); ww[:, 0] += 255 - ww.sum(1); rec["w"] = ww; rec["b"] = four[V]
blob = bytearray(rec.tobytes()); at_indices = len(blob); blob += idx.astype("<u2").tobytes(); blob += b"\0" * (-len(blob) % 4)
inverse = []
for r, p in zip(rest_r, rest_p):
    q = np.eye(4); q[:3, :3] = r.T; q[:3, 3] = -r.T @ p; inverse.append(q)
at_inverse = len(blob); blob += np.array([q.T for q in inverse], "<f4").tobytes()      # column by column

# ---- the moves ---------------------------------------------------------------
def held(*of):
    """The points of the skin that mostly belong to those bones."""
    return np.where(W[:, [index["Bip01 " + b] for b in of]].sum(1) > 0.6)[0]
def heights(rots, pos, points):
    """How high those points of the skin are, in one frame."""
    wr, wp = [None] * len(bones), [None] * len(bones)
    for i, p in enumerate(parent):
        wr[i], wp[i] = (rots[i], pos) if p < 0 else (wr[p] @ rots[i], wr[p] @ offset[i] + wp[p])
    y = np.zeros(len(points))
    for k in range(4):
        for b in np.unique(four[points, k]):
            s = four[points, k] == b; d = wr[b] @ rest_r[b].T
            y[s] += w4[points[s], k] * ((co[points[s]] - rest_p[b]) @ d.T + wp[b])[:, 1]
    return y
soles = held(*(f"{s} {b}" for s in "LR" for b in ("Foot", "Toe0")))
def lowest(rots, pos):
    """The height of the lowest point of either foot, in one frame."""
    return heights(rots, pos, soles).min()

def stands(rots, pos):
    """Where every joint is, in one frame."""
    wr, wp = [None] * len(bones), [None] * len(bones)
    for i, p in enumerate(parent):
        wr[i], wp[i] = (rots[i], pos) if p < 0 else (wr[p] @ rots[i], wr[p] @ offset[i] + wp[p])
    return wp

def onto(a, b):
    """The shortest turn from the one way to the other."""
    from mathutils import Vector
    return np.array(Vector(a).rotation_difference(Vector(b)).to_matrix())

def joints(path):
    """A BVH: where each joint is and how it is turned, in every frame. In the first one they stand
    straight and have their arms out."""
    head, motion = open(path, errors="replace").read().split("MOTION"); names, above, offsets, channels, open_ones = [], [], [], [], []
    for line in head.splitlines():
        w = line.split()
        if not w: continue
        if w[0] in ("ROOT", "JOINT", "End"):
            names.append(w[1] if w[0] != "End" else ""); above.append(open_ones[-1] if open_ones else -1); offsets.append(np.zeros(3)); channels.append([])
        elif w[0] == "{": open_ones.append(len(names) - 1)
        elif w[0] == "}": open_ones.pop()
        elif w[0] == "OFFSET": offsets[-1] = np.array(w[1:4], float)
        elif w[0] == "CHANNELS": channels[-1] = w[2:]
    data = np.array([line.split() for line in motion.strip().splitlines()[2:]], float); at, places, turned = 0, [], []
    for up, offset, own in zip(above, offsets, channels):
        turn, move = np.tile(np.eye(3), (len(data), 1, 1)), np.tile(offset, (len(data), 1))
        for channel in own:
            v = data[:, at]; at += 1; k = "XYZ".index(channel[0])
            if channel.endswith("position"): move[:, k] = v + (0 if up < 0 else offset[k]); continue
            c, s = np.cos(np.radians(v)), np.sin(np.radians(v)); a, b = (k + 1) % 3, (k + 2) % 3; r = np.zeros((len(data), 3, 3))
            r[:, k, k], r[:, a, a], r[:, b, b], r[:, a, b], r[:, b, a] = 1, c, c, -s, s; turn = turn @ r
        places.append(move if up < 0 else places[up] + np.einsum("nij,nj->ni", turned[up], move)); turned.append(turn if up < 0 else turned[up] @ turn)
    return names, np.array(places), np.array(turned)

def own(wr): return [wr[n] if parent[i] < 0 else wr[names[parent[i]]].T @ wr[n] for i, n in enumerate(names)]

def hinged(wr, s):
    """A knee is a hinge, and in the recording it is not quite one. Here it is bent about the one way
    that it does bend, so far that the foot is as far from the hip as it was, and the thigh is
    turned until the foot is where it was."""
    thigh, calf, foot = (f"Bip01 {s} {b}" for b in ("Thigh", "Calf", "Foot")); a, b = offset[index[calf]], offset[index[foot]]
    to = wr[thigh] @ a + wr[calf] @ b; reach = np.linalg.norm(to)
    def bent(angle): c, n = math.cos(angle), math.sin(angle); return a + np.array([c * b[0] - n * b[1], n * b[0] + c * b[1], b[2]])
    near, far = -math.pi, 0.0
    for _ in range(60):
        mid = (near + far) / 2
        if np.linalg.norm(bent(mid)) < reach: near = mid
        else: far = mid
    c, n = math.cos(far), math.sin(far); wr[thigh] = onto(wr[thigh] @ bent(far), to) @ wr[thigh]; wr[calf] = wr[thigh] @ np.array([[c, -n, 0], [n, c, 0], [0, 0, 1]])

def elbowed(wr, s):
    """An elbow is a hinge as well. The recorded one is, but here it bends about an axis of its own, which is
    30 or 40 degrees off that. So the upper arm turns about itself until that is right, and the forearm with
    it. The elbow, the wrist and the hand stay where they are."""
    upper, fore = (f"Bip01 {s} {b}" for b in ("UpperArm", "Forearm")); x, y, z = wr[upper].T @ wr[fore][:, 0]
    bend, turn = math.atan2(math.hypot(y, z), x), math.atan2(-z, -y); c, n = math.cos(turn), math.sin(turn)
    wr[upper] = wr[upper] @ np.array([[1, 0, 0], [0, c, -n], [0, n, c]]); c, n = math.cos(bend), math.sin(bend)
    wr[fore] = wr[upper] @ np.array([[c, n, 0], [-n, c, 0], [0, 0, 1]])

def lent(file):
    """Somebody else's movement on this body. Each bone turns as far from how it is when they stand
    straight as the joint did. An arm that hangs lower here than there is first lifted to where it was.
    Gives where the joints there are, what they are called, and how every bone here is turned in one frame."""
    names_there, places, turned = joints(os.path.join(SRC, file)); there = {n: i for i, n in enumerate(names_there) if n}
    def way(points, a, b): d = points[b] - points[a]; return d / np.linalg.norm(d)
    straight = {}
    for side, s in (("Left", "L"), ("Right", "R")):
        for bone, after in (("UpperArm", "Forearm"), ("Forearm", "Hand"), ("Thigh", "Calf"), ("Calf", "Foot")):
            own, other = f"Bip01 {s} {bone}", f"Bip01 {s} {after}"
            straight[own] = onto(way(rest_p, index[own], index[other]), way(places[:, 0], there[JOINTS[own[6:]]], there[JOINTS[other[6:]]]))
        straight[f"Bip01 {s} Hand"] = straight[f"Bip01 {s} Forearm"]
        # Feet stand flat in both. They only point another way.
        for bone in ("Foot", "Toe0"):
            a = way(rest_p, index[f"Bip01 {s} Foot"], index[f"Bip01 {s} Toe0"]) * [1, 0, 1]; b = way(places[:, 0], there[side + "Foot"], there[side + "ToeBase"]) * [1, 0, 1]
            straight[f"Bip01 {s} {bone}"] = onto(a, b)
    def pose(f, soles={}):
        wr = {}
        for i, n in enumerate(names):
            j = JOINTS.get(n[6:]); up = names[parent[i]] if parent[i] >= 0 else None
            wr[n] = turned[there[j], f] @ turned[there[j], 0].T @ straight.get(n, np.eye(3)) @ rest_r[i] if j else wr[up] @ rest_r[parent[i]].T @ rest_r[i]
            if n[8:] in ("Foot", "Toe0") and soles: wr[n] = soles[n[6]] @ wr[n]
        return wr
    return places, there, pose

def borrowed(file, span, nth, is_round):
    """A stretch of such a recording, and one that begins as it ends if it goes round."""
    places, there, pose = lent(file)
    def tipped(side, frames=slice(None)):
        """How far the toes point up, compared with the first frame."""
        d = places[there[side + "ToeBase"], frames] - places[there[side + "Foot"], frames]; up = np.arctan2(d[..., 1], np.hypot(d[..., 0], d[..., 2])); return d, up
    def flat(side, f):
        """Turns a foot whose toes are in the air down again, or nearly. In a studio people rock on
        their heels. On soft ground and in boots nobody does. A heel that comes up may."""
        ways, ups = tipped(side); up = ups[f] - np.median(ups); d = ways[f]; a = (min(up, 0) + max(up, 0) * 0.2) - (ups[f] - ups[0])
        from mathutils import Matrix
        return np.array(Matrix.Rotation(-a, 3, (d[2], 0, -d[0])))
    long = sum(np.linalg.norm(places[there[a], 0] - places[there[b], 0]) for a, b in (("LeftUpLeg", "LeftLeg"), ("LeftLeg", "LeftFoot")))
    lo, hi = span; quats, hips = [], []
    for f in range(lo, hi + 1, nth):
        wr = pose(f, {s: flat(side, f) for side, s in (("Left", "L"), ("Right", "R"))})
        quats.append(own(wr)); hips.append(places[there["Hips"], f] * legs / long)
    # It ends a little off how it began. Shared out over all of it that is not seen.
    from mathutils import Matrix, Quaternion
    count = len(quats) - 1; hips = np.array(hips)
    if is_round: hips -= np.outer(np.arange(count + 1) / count, hips[-1] - hips[0])
    else: count += 1
    for i in range(len(names) if is_round else 0):
        off = Matrix((quats[-1][i].T @ quats[0][i]).tolist()).to_quaternion()
        for f in range(count): quats[f][i] = quats[f][i] @ np.array(Quaternion().slerp(off, f / count).to_matrix())
    for f in range(count):
        wr = {}
        for i, n in enumerate(names): wr[n] = quats[f][i] if parent[i] < 0 else wr[names[parent[i]]] @ quats[f][i]
        for s in "LR": hinged(wr, s); elbowed(wr, s)
        quats[f] = own(wr)
    return quats[:count], list(hips[:count])

def asleep(file, frame, fingers):
    """Asleep on their right side, their feet along x and their face along z. Whoever was recorded was
    of another build and lay on a hard floor. Here the hips, the lower knee and the lower foot come
    down to the ground, the other leg lies on that one, and the lower arm goes under the head.

    Gives how they are held when they have breathed out, and when they have breathed in."""
    X, Y, Z = np.eye(3); joint = lambda b: index["Bip01 " + b]; unit = lambda v: v / np.linalg.norm(v)
    def about(axis, degrees):
        from mathutils import Matrix
        return np.array(Matrix.Rotation(math.radians(degrees), 3, axis.tolist()))
    def turned(wr, bone, spin):
        """That bone, and everything that hangs on it."""
        inside = {joint(bone)}
        for i, p in enumerate(parent):
            if p in inside: inside.add(i)
        return {n: spin @ r if index[n] in inside else r for n, r in wr.items()}
    def at(wr): return stands(own(wr), np.zeros(3))
    def near(b, far, *of): p = held(*of); return p[np.linalg.norm(co[p] - rest_p[joint(b)], axis=1) < far]
    parts = dict(chest=held("Spine1", "Spine2"), hip=near("R Thigh", 0.17, "Pelvis", "R Thigh"), head=held("Head"), **{
        s + k: v for s in "LR" for k, v in dict(knee=near(s + " Calf", 0.11, s + " Thigh", s + " Calf"), foot=held(s + " Foot", s + " Toe0")).items()})
    def low(wr, part): return heights(own(wr), np.zeros(3), parts[part]).min()
    def high(wr, part): return heights(own(wr), np.zeros(3), parts[part]).max()

    _, _, pose = lent(file); wr = pose(frame)
    for s in "LR": hinged(wr, s)
    p = at(wr); along = onto((p[joint("Pelvis")] - p[joint("Neck")]) * [1, 0, 1], X); wr = {n: along @ r for n, r in wr.items()}
    # As far over as it takes for the chest and the hips to be equally low. Half of that is in the waist.
    def tipped(t): return turned({n: about(Z, t / 2) @ r for n, r in wr.items()}, "Spine", about(Z, t / 2))
    down, up = -25.0, 25.0
    for _ in range(18):
        mid = (down + up) / 2
        if low(tipped(mid), "chest") > low(tipped(mid), "hip"): down = mid
        else: up = mid
    wr = tipped(down); floor = low(wr, "hip")
    def leg(wr, s, knee, foot):
        """Lifted and rolled at the hip until both are as low as that."""
        p = at(wr); d = p[joint(s + " Calf")] - p[joint(s + " Thigh")]; over = np.cross(d, Y)
        def to(a, b): return turned(wr, s + " Thigh", about(d, b) @ about(over, a))
        def off(a, b): w = to(a, b); return abs(low(w, s + "knee") - knee) + abs(low(w, s + "foot") - foot) + 0.0002 * (abs(a) + abs(b))
        best = (off(0, 0), 0, 0)
        for step in (8, 4, 2, 1, 0.5):
            while (new := min((off(best[1] + i * step, best[2] + j * step), best[1] + i * step, best[2] + j * step) for i in (-1, 0, 1) for j in (-1, 0, 1)))[0] < best[0]: best = new
        return to(*best[1:])
    wr = leg(wr, "R", floor, floor); wr = leg(wr, "L", high(wr, "Rknee") - 0.03, high(wr, "Rfoot") - 0.03)
    def arm(wr, s, wrist, elbow, fits):
        """The wrist there, the elbow as near to that height as it can be, and the hand flat on the ground."""
        a, b, c = (f"{s} {k}" for k in ("UpperArm", "Forearm", "Hand")); la, lb = (np.linalg.norm(offset[joint(k)]) for k in (b, c)); p = at(wr)
        top = p[joint(a)]; u = unit(wrist - top); far = min(np.linalg.norm(wrist - top), (la + lb) * 0.985)
        on = (la * la - lb * lb + far * far) / (2 * far); off = math.sqrt(max(la * la - on * on, 0)); side = unit(Z - u * u[2]); under = np.cross(u, side)
        ring = [top + u * on + (side * math.cos(t) + under * math.sin(t)) * off for t in np.linspace(-math.pi, math.pi, 721)]
        bend = min([e for e in ring if fits(e, top)] or ring, key=lambda e: abs(e[1] - elbow))
        wr = turned(wr, a, onto(p[joint(b)] - top, bend - top)); p = at(wr); wr = turned(wr, b, onto(p[joint(c)] - p[joint(b)], top + u * far - p[joint(b)]))
        p = at(wr); d = p[joint(s + " Finger2")] - p[joint(c)]; return turned(wr, c, onto(d, [d[0], -0.012, d[2]]))
    p = at(wr); left = p[joint("L Hand")] * [1, 0, 1] + [0, floor + 0.045, 0.03]; bent = p[joint("L Forearm")][1]; under = None
    def breathing(wr, much):
        nonlocal under
        wr = turned(turned(wr, "Spine1", about(Z, -1.7 * much)), "Spine2", about(X, -1.4 * much))
        # The head goes down until there is room for a hand under it, and no more.
        def bowed(t): return turned(turned(wr, "Neck", about(Z, t * 0.55)), "Head", about(Z, t * 0.45))
        wr = bowed(min(np.arange(-10, 45, 0.5), key=lambda t: abs(low(bowed(t), "head") - floor - 0.062)))
        if under is None:
            y, p = heights(own(wr), np.zeros(3), parts["head"]), at(wr); d = co[parts["head"][y.argmin()]] - rest_p[joint("Head")]
            cheek = wr["Bip01 Head"] @ rest_r[joint("Head")].T @ d + p[joint("Head")]; under = np.array([cheek[0] + 0.075, floor + 0.04, cheek[2] + 0.03])
        wr = arm(wr, "R", under, floor + 0.05, lambda e, top: e[2] > top[2] + 0.05)
        wr = arm(wr, "L", left, bent, lambda e, top: e[1] > floor + 0.08); turns = own(wr)
        return [fingers[i] if "Finger" in n else turns[i] for i, n in enumerate(names)]
    return breathing(wr, 0), breathing(wr, 1), np.array([0, -floor, 0])

clips = []
def write(move, quats, places, fps, loops, speed):
    global blob
    Q = np.array([[quat(r) for r in q] for q in quats])
    for f in range(1, len(Q)): Q[f][(Q[f] * Q[f - 1]).sum(1) < 0] *= -1    # the short way round, always
    if len(blob) % 4: blob += b"\0" * (4 - len(blob) % 4)
    clips.append(dict(name=move, frames=len(Q), fps=fps, loops=loops, speed=round(speed, 3), at=len(blob)))
    blob += places.astype("<f4").tobytes() + np.round(Q * 32767).astype("<i2").tobytes()

for move, (file, span, nth, loops) in MOVES.items():
    rig = bring(f"{WHO}_{file}.max.fbx"); s = bpy.context.scene
    lo, hi = span or [int(x) for x in rig.animation_data.action.frame_range]
    helper = bpy.data.objects.get("MotionExtractionHelper")
    pose = {b.name: b for b in rig.pose.bones}
    quats, places, walked, scale = [], [], [], None
    for f in range(lo, hi + 1 - (1 if loops and span is None else 0), nth):
        s.frame_set(f); o = np.array(rig.matrix_world)
        wr = {n: C @ spin(o @ np.array(pose[n].matrix)) for n in names}
        wp = {n: C @ (o @ np.array(pose[n].matrix))[:3, 3] for n in names}
        if scale is None: scale = legs / reach([wp[n] for n in names])
        local = [wr[n] if parent[i] < 0 else wr[names[parent[i]]].T @ wr[n] for i, n in enumerate(names)]
        quats.append(local); places.append(wp[names[0]] * scale)
        if helper: walked.append((C @ np.array(helper.matrix_world)[:3, 3]) * scale)
    # Every figure in the library faces the same way; so must this one.
    face = TURN
    gone = np.array(walked[-1]) - walked[0] if walked else np.zeros(3)
    if np.hypot(gone[0], gone[2]) > 0.4:                       # it went somewhere: that way is forward
        a = -math.atan2(gone[0], gone[2]); face = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]])
    places = np.array(places) @ face.T
    # Walked on the spot: the game does the travelling. What is left is how the
    # body surges and sways within a stride, which is part of the walk.
    if loops: places -= np.outer(np.arange(len(places)) / max(len(places) - 1, 1), (face @ gone) * [1, 0, 1])
    centre = places.mean(0) if loops else places[0]; places[:, [0, 2]] -= centre[[0, 2]]
    for q in quats: q[0] = face @ q[0]
    # Feet on the ground. In what goes round and round, a walk for one, where they are at their
    # lowest. In what is done once and in one place, the whole time: those were recorded with the
    # feet up to 2.7 centimetres over the floor.
    low = np.array([lowest(q, p) for q, p in zip(quats, places)])
    ground = np.percentile(low, 6) if loops else low
    places[:, 1] -= ground; low -= ground
    seconds = len(quats) * nth / 30
    speed = float(np.hypot(gone[0], gone[2]) / (seconds - nth / 30)) if walked else 0.0
    if speed > 0.4:
        # Every stride starts as the left foot is farthest forward, so that a
        # walk can turn into a run without the feet changing places.
        ahead = [stands(q, p)[index["Bip01 L Foot"]][2] - stands(q, p)[index["Bip01 R Foot"]][2] for q, p in zip(quats, places)]
        start = int(np.argmax(ahead)); quats = quats[start:] + quats[:start]; places = np.roll(places, -start, 0)
    if move == "idle":
        loose, seen = quats[0], []
        for f in range(lo, hi + 1):                            # they blink in it, and in every frame an eye is open or shut
            s.frame_set(f); skull = np.linalg.inv(np.array(pose["Bip01 Head"].matrix)); seen.append([(skull @ np.array(pose[n].matrix))[:3, 3] for n in LIDS])
        seen = (np.array(seen) - seen[0]) * np.linalg.norm(np.array(rig.matrix_world)[:3, 0]); shut = seen[np.linalg.norm(seen[:, 0], axis=1).argmax()] @ rest_r[index["Bip01 Head"]].T
    write(move, quats, places, 30 / nth, loops, speed)
    print(f"  {move}: {len(quats)} frames, {seconds:.2f} s, {speed:.2f} m/s, feet {low.min():+.3f} to {low.max():+.3f} m", flush=True)

for move, (file, span, nth, rate) in BORROWED.items():
    quats, places = borrowed(file, span, nth, move not in ONCE); places = np.array(places); places[:, [0, 2]] -= places.mean(0)[[0, 2]]
    # Whoever does any of it has at least one foot on the ground.
    low = np.array([lowest(q, p) for q, p in zip(quats, places)]); places[:, 1] -= low
    write(move, quats, places, rate / nth, move not in ONCE, 0.0)
    print(f"  {move}: {len(quats)} frames, {len(quats) * nth / rate:.2f} s, feet {low.min():+.3f} to {low.max():+.3f} m before", flush=True)

# In a little faster than out, and then nothing for a moment.
from mathutils import Matrix, Quaternion
out, full, place = asleep(*ASLEEP, loose); every, breath = 10, 4.6; count = round(every * breath)
def between(a, b, t): return a @ np.array(Quaternion().slerp(Matrix((a.T @ b).tolist()).to_quaternion(), t).to_matrix())
def ease(t): t = min(max(t, 0), 1); return t * t * (3 - 2 * t)
much = [ease(k / count / 0.38) * (1 - ease((k / count - 0.40) / 0.48)) for k in range(count)]
write("sleep", [[between(a, b, t) for a, b in zip(out, full)] for t in much], np.array([place] * count), every, True, 0.0)
print(f"  sleep: {count} frames, {breath} s, {max(heights(q, place, held('L UpperArm')).max() for q in (out, full)) :.2f} m high", flush=True)

# How far each point of the lids goes when the eyes close, as they were modelled. As they were recorded they do not quite
# meet: a hair of one of her eyes can still be seen.
shut = shut * 1.07
far = np.vstack([pulled @ shut, np.zeros((len(co) - len(pulled), 3))])[V]; lids = np.where(np.linalg.norm(far, axis=1) > 1e-5)[0]; at_lids = len(blob) + -len(blob) % 4; blob += b"\0" * (at_lids - len(blob))
blob += b"".join(int(v).to_bytes(4, "little") + far[v].astype("<f4").tobytes() for v in lids)
print(f"  eyes: {len(lids)} points, upper lids {np.round(shut[0] * 1000, 1)} mm, lower {np.round(shut[1] * 1000, 1)} mm")

head = dict(bones=[dict(name=n, parent=p, offset=[float(x) for x in o]) for n, p, o in zip(names, parent, offset)],
            vertices=len(V), indices=len(idx), indicesAt=at_indices, inverseAt=at_inverse, lids=len(lids), lidsAt=at_lids, parts=parts, clips=clips,
            height=float(co[:, 1].max() - co[:, 1].min()))
raw = json.dumps(head, separators=(",", ":")).encode(); raw += b" " * (-len(raw) % 4)
with open(f"{OUT}/person-{WHO}.body", "wb") as fh: fh.write(b"FSB1" + len(raw).to_bytes(4, "little") + raw + bytes(blob))
print(f"{WHO}: {len(bones)} bones, {len(V)} vertices, {len(idx) // 3} triangles, {head['height']:.2f} m, {len(blob) // 1024} KB; parts", [(p["material"], p["count"] // 3) for p in parts])

for p, px in (("body", 1024), ("head", 1024)):
    Image.open(f"{SRC}/{CODE}_{p}_color.tga").convert("RGB").resize((px, px), 3).save(f"{OUT}/person-{WHO}-{p}.jpg", quality=88)
    # Normal in red and green; where blue was, how rough: matte, except where the figure's own sheen says otherwise.
    k = np.asarray(Image.open(f"{SRC}/{CODE}_{p}_normal.tga").convert("RGB").resize((px, px), 3)).copy()
    sheen = np.asarray(Image.open(f"{SRC}/{CODE}_{p}_specular.tga").convert("L").resize((px, px), 3)).astype(float) / 255
    rough = np.clip(0.92 - sheen * (0.75 if p == "head" else 0.55), 0.3, 1)
    if p == "head":                                            # painted hair, dark and above the chin: as matte as the strips that stand in it
        dark = np.asarray(Image.open(f"{SRC}/{CODE}_{p}_color.tga").convert("L").resize((px, px), 3).filter(ImageFilter.GaussianBlur(4))).astype(float) / 255
        rough[:px * 9 // 20] += ((1 - rough) * np.clip((0.34 - dark) / 0.14, 0, 1))[:px * 9 // 20]
    k[..., 2] = rough * 255
    Image.fromarray(k).save(f"{OUT}/person-{WHO}-{p}-n.jpg", quality=88, subsampling=0)
Image.open(f"{SRC}/{CODE}_opacity_color.tga").convert("RGBA").resize((512, 512), 3).save(f"{OUT}/person-{WHO}-opacity.png")
