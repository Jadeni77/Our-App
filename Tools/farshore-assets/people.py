"""Turns Rocketbox figures and motion capture into the two people you can play.

    python people.py <folder of Rocketbox files> <Resources> f|m

Writes `person-<f|m>.body` (skeleton, skin, and every move the game uses) and
its pictures. A phone cannot read FBX, and SceneKit's own format would hide the
two things the game needs to know: how fast each walk really travels, so that
feet stay where they land, and where the lowest foot is in every frame.

Needs Blender as a module (`bpy`), numpy and pillow. The figures and the motion
are Microsoft Rocketbox, MIT; see Resources/ASSETS.md.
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
FACE = ("Eye", "Jaw", "Lip", "Tongue", "Mouth", "Masseter", "Caninus", "lip", "Cheek", "brow", "Nose")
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
W = np.zeros((len(m.vertices), len(bones)))
for v in m.vertices:
    for g in v.groups:
        if groups[g.group] in fold: W[v.index, fold[groups[g.group]]] += g.weight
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
soles = np.where((W[:, [index[f"Bip01 {s} {b}"] for s in "LR" for b in ("Foot", "Toe0")]].sum(1) > 0.6))[0]
def lowest(rots, pos):
    """The height of the lowest point of either foot, in one frame."""
    wr, wp = [None] * len(bones), [None] * len(bones)
    for i, p in enumerate(parent):
        wr[i], wp[i] = (rots[i], pos) if p < 0 else (wr[p] @ rots[i], wr[p] @ offset[i] + wp[p])
    y = np.zeros(len(soles))
    for k in range(4):
        for b in np.unique(four[soles, k]):
            s = four[soles, k] == b; d = wr[b] @ rest_r[b].T
            y[s] += w4[soles[s], k] * ((co[soles[s]] - rest_p[b]) @ d.T + wp[b])[:, 1]
    return y.min()

def stands(rots, pos):
    """Where every joint is, in one frame."""
    wr, wp = [None] * len(bones), [None] * len(bones)
    for i, p in enumerate(parent):
        wr[i], wp[i] = (rots[i], pos) if p < 0 else (wr[p] @ rots[i], wr[p] @ offset[i] + wp[p])
    return wp

clips = []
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
    Q = np.array([[quat(r) for r in q] for q in quats])
    for f in range(1, len(Q)): Q[f][(Q[f] * Q[f - 1]).sum(1) < 0] *= -1    # the short way round, always
    if len(blob) % 4: blob += b"\0" * (4 - len(blob) % 4)
    clips.append(dict(name=move, frames=len(Q), fps=30 / nth, loops=loops, speed=round(speed, 3), at=len(blob)))
    blob += places.astype("<f4").tobytes() + np.round(Q * 32767).astype("<i2").tobytes()
    print(f"  {move}: {len(Q)} frames, {seconds:.2f} s, {speed:.2f} m/s, feet {low.min():+.3f} to {low.max():+.3f} m", flush=True)

head = dict(bones=[dict(name=n, parent=p, offset=[float(x) for x in o]) for n, p, o in zip(names, parent, offset)],
            vertices=len(V), indices=len(idx), indicesAt=at_indices, inverseAt=at_inverse, parts=parts, clips=clips,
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
