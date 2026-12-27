"""Turns film-grade plants and rocks into ones a phone can draw thousands of.

    python plants.py <models dir> <work dir> <species>      bake one species
    python plants.py <models dir> <work dir> wood           only the wood of all of them again
    python plants.py <models dir> <work dir> pack <Resources>

A tree arrives as one or two million triangles, nearly all of it leaves. What
leaves here is a simplified trunk, a few hundred cards each carrying a picture
of a real clump of those leaves, and a strip of pictures of the whole tree from
eight sides for when it is far away.

Besides the models that folder holds two textures, `oak_veneer_02` and
`rough_wood`: they are what wood looks like that was cut just now.

Needs Blender as a module (`bpy`), numpy, scipy and pillow. The sources and
their licences are in Resources/ASSETS.md.
"""
import json, math, os, sys
import numpy as np

RNG = np.random.default_rng(7)

# name: model, which part, height in metres on the island, leaf cards, picture size,
# triangles for the trunk and for the branches
TREES = {
    "windbent": dict(model="island_tree_02", part=None, leaves="island_tree_02_leaves", trunk="island_tree_02", clumps=230, radius=0.30, wood=(2200, 2200), tile=512),
    "tall": dict(model="tree_small_02", part=None, leaves="tree_small_02_leaves", trunk="tree_small_02_trunk", clumps=230, radius=0.36, wood=(1900, 1900), tile=512),
    "bush": dict(model="searsia_lucida", part="searsia_lucida_a", leaves="searsia_lucida_leaves", trunk=None, clumps=120, radius=0.20, wood=(0, 1200), tile=512),
    "shrub": dict(model="searsia_lucida", part="searsia_lucida_d", leaves="searsia_lucida_leaves", trunk=None, clumps=64, radius=0.17, wood=(0, 700), tile=512),
}


def blender():
    import bpy
    return bpy


def load(models, name, part=None):
    """Every triangle of the model as plain arrays, one entry per material."""
    bpy = blender()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(models, name, name + ".gltf"))
    out = {}
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH" or (part and not o.name.startswith(part)):
            continue
        m = o.data
        m.calc_loop_triangles()
        n = len(m.loop_triangles)
        v = np.empty(len(m.vertices) * 3, np.float32); m.vertices.foreach_get("co", v); v = v.reshape(-1, 3)
        w = np.array(o.matrix_world); origin = w[:3, 3].copy() if part else np.zeros(3)
        v = v @ w[:3, :3].T + w[:3, 3] - origin
        tri = np.empty(n * 3, np.int32); m.loop_triangles.foreach_get("vertices", tri); tri = tri.reshape(-1, 3)
        loops = np.empty(n * 3, np.int32); m.loop_triangles.foreach_get("loops", loops); loops = loops.reshape(-1, 3)
        mat = np.empty(n, np.int32); m.loop_triangles.foreach_get("material_index", mat)
        uv = np.empty(len(m.loops) * 2, np.float32); m.uv_layers.active.data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)
        for i, slot in enumerate(o.material_slots):
            keep = mat == i
            entry = out.setdefault(slot.material.name.split(".")[0], dict(v=[], tri=[], uv=[], image=None, base=0))
            entry["v"].append(v); entry["tri"].append(tri[keep] + entry["base"]); entry["uv"].append(uv[loops[keep]])
            entry["base"] += len(v)
            for node in slot.material.node_tree.nodes:
                if node.type == "TEX_IMAGE" and "diff" in node.image.name.lower():
                    entry["image"] = bpy.path.abspath(node.image.filepath)
    return {k: dict(v=np.concatenate(e["v"]), tri=np.concatenate(e["tri"]), uv=np.concatenate(e["uv"]), image=e["image"])
            for k, e in out.items()}


def pieces(tri, count):
    """Which leaf each triangle belongs to: the connected parts of the mesh."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    a = np.concatenate([tri[:, 0], tri[:, 1]]); b = np.concatenate([tri[:, 1], tri[:, 2]])
    _, label = connected_components(coo_matrix((np.ones(len(a), np.int8), (a, b)), shape=(count, count)), directed=False)
    _, compact = np.unique(label[tri[:, 0]], return_inverse=True)
    return compact


def clumps(points, k, rounds=14):
    from scipy.spatial import cKDTree
    centres = points[RNG.choice(len(points), k, replace=False)]
    for _ in range(rounds):
        near = cKDTree(centres).query(points)[1]
        total = np.zeros((k, 3)); np.add.at(total, near, points)
        n = np.bincount(near, minlength=k)
        centres = np.where(n[:, None] > 0, total / np.maximum(n, 1)[:, None], points[RNG.integers(0, len(points), k)])
    return centres, near


class Studio:
    """An orthographic camera that photographs colour, shape and nothing else."""

    def __init__(self, threads=3):
        bpy = self.bpy = blender()
        bpy.ops.wm.read_factory_settings(use_empty=True)
        s = self.scene = bpy.context.scene
        s.render.engine = "CYCLES"; s.cycles.samples = 24; s.cycles.use_denoising = False; s.cycles.max_bounces = 2; s.cycles.transparent_max_bounces = 24
        s.render.film_transparent = True; s.view_settings.view_transform = "Standard"
        s.render.image_settings.file_format = "PNG"; s.render.image_settings.color_mode = "RGBA"
        s.render.threads_mode = "FIXED"; s.render.threads = threads
        cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; cam.clip_start = 0.001; cam.clip_end = 100
        self.camera = bpy.data.objects.new("c", cam); s.collection.objects.link(self.camera); s.camera = self.camera
        self.materials = {}; self.objects = []

    def paint(self, image, shade, cut):
        """`cut`: the picture is leaves on black, and the black is not leaf."""
        key = (image, shade, cut)
        if key in self.materials:
            return self.materials[key]
        m = self.bpy.data.materials.new("m"); m.use_nodes = True; t = m.node_tree; t.nodes.clear()
        tex = t.nodes.new("ShaderNodeTexImage"); tex.image = self.bpy.data.images.load(image)
        ao = t.nodes.new("ShaderNodeAmbientOcclusion"); ao.samples = 8; ao.inputs["Distance"].default_value = shade
        mul = t.nodes.new("ShaderNodeMix"); mul.data_type = "RGBA"; mul.blend_type = "MULTIPLY"; mul.inputs[0].default_value = 0.72
        emit = t.nodes.new("ShaderNodeEmission"); out = t.nodes.new("ShaderNodeOutputMaterial")
        t.links.new(tex.outputs[0], mul.inputs[6]); t.links.new(ao.outputs["AO"], mul.inputs[7])
        t.links.new(mul.outputs[2], emit.inputs[0])
        if cut:
            grey = t.nodes.new("ShaderNodeSeparateColor"); grey.mode = "HSV"
            there = t.nodes.new("ShaderNodeMath"); there.operation = "GREATER_THAN"; there.inputs[1].default_value = 0.012
            none = t.nodes.new("ShaderNodeBsdfTransparent"); mix = t.nodes.new("ShaderNodeMixShader")
            t.links.new(tex.outputs[0], grey.inputs[0]); t.links.new(grey.outputs[2], there.inputs[0])
            t.links.new(there.outputs[0], mix.inputs[0]); t.links.new(none.outputs[0], mix.inputs[1])
            t.links.new(emit.outputs[0], mix.inputs[2]); t.links.new(mix.outputs[0], out.inputs[0])
        else:
            t.links.new(emit.outputs[0], out.inputs[0])
        self.materials[key] = m
        return m

    def put(self, v, tri, uv, image, shade, cut=False):
        used, tri = np.unique(tri, return_inverse=True); tri = tri.reshape(-1, 3); v = v[used]
        me = self.bpy.data.meshes.new("x")
        me.vertices.add(len(v)); me.vertices.foreach_set("co", v.astype(np.float32).ravel())
        me.loops.add(len(tri) * 3); me.loops.foreach_set("vertex_index", tri.astype(np.int32).ravel())
        me.polygons.add(len(tri)); me.polygons.foreach_set("loop_start", np.arange(0, len(tri) * 3, 3, dtype=np.int32))
        me.uv_layers.new(name="u").data.foreach_set("uv", uv.astype(np.float32).ravel())
        me.update(calc_edges=True); me.materials.append(self.paint(image, shade, cut))
        o = self.bpy.data.objects.new("x", me); self.scene.collection.objects.link(o); self.objects.append(o)

    def clear(self):
        for o in self.objects:
            m = o.data; self.bpy.data.objects.remove(o); self.bpy.data.meshes.remove(m)
        self.objects = []

    def shoot(self, centre, right, up, width, height, px, path):
        from mathutils import Matrix
        back = np.cross(right, up)
        m = np.eye(4); m[:3, 0], m[:3, 1], m[:3, 2] = right, up, back; m[:3, 3] = np.asarray(centre) + back * 30
        self.camera.matrix_world = Matrix(m.tolist())
        self.camera.data.ortho_scale = max(width, height)
        self.scene.render.resolution_x = int(px * width / max(width, height)); self.scene.render.resolution_y = int(px * height / max(width, height))
        self.scene.render.filepath = path
        self.bpy.ops.render.render(write_still=True)


def bleed(im):
    """Colour carried out past the edge of every leaf, so that shrinking the
    picture does not mix in the black behind it and rim each leaf in dark."""
    from PIL import Image
    a = np.asarray(im).astype(np.float32) / 255
    rgb, alpha = a[..., :3] * a[..., 3:], a[..., 3:]
    levels = [(rgb, alpha)]
    while min(levels[-1][0].shape[:2]) > 1:
        c, w = levels[-1]
        h, k = c.shape[0] // 2 * 2, c.shape[1] // 2 * 2
        f = lambda x: (x[0:h:2, 0:k:2] + x[1:h:2, 0:k:2] + x[0:h:2, 1:k:2] + x[1:h:2, 1:k:2]) / 4
        levels.append((f(c), f(w)))
    c, w = levels[-1]; fill = c / np.maximum(w, 1e-6)
    for c, w in reversed(levels[:-1]):
        up = np.asarray(fill).repeat(2, 0).repeat(2, 1)
        up = np.pad(up, ((0, max(0, c.shape[0] - up.shape[0])), (0, max(0, c.shape[1] - up.shape[1])), (0, 0)), "edge")[:c.shape[0], :c.shape[1]]
        fill = c + up * (1 - w)
    # Alpha is firmed up: a leaf is there or it is not.
    hard = np.clip((a[..., 3] - 0.12) / 0.6, 0, 1)
    return Image.fromarray((np.dstack([np.clip(fill, 0, 1), hard]) * 255 + 0.5).astype(np.uint8), "RGBA")


def sewn(v, tri, uv):
    """The same surface with its cuts sewn up. A model arrives cut open wherever
    its picture has an edge, and whatever makes it simpler takes the two sides of
    a cut for two edges. Each goes its own way, and the gap between them shows
    what is behind the tree. The picture does not mind: it is kept by corner."""
    _, first, same = np.unique(np.round(v * 1e5).astype(np.int64), axis=0, return_index=True, return_inverse=True)
    t = same.reshape(-1)[tri]
    whole = (t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 2] != t[:, 0])
    return v[first], t[whole], uv.reshape(-1, 3, 2)[whole].reshape(-1, 2)


def boughs(v, tri, uv, count, leaves=None):
    """The `count` branches with the most bark on them. A crown is thousands of
    twigs. Shared out among all of them the triangles do not go round, and what is
    left of each is a splinter.

    With `leaves`, only branches from inside the crown. Out at its edge the
    photographs of the leaves have twigs of their own, and a whole branch would
    lie across them like a scratch."""
    piece = pieces(tri, len(v)); c = v[tri]
    bark = np.bincount(piece, np.linalg.norm(np.cross(c[:, 1] - c[:, 0], c[:, 2] - c[:, 0]), axis=1))
    if leaves is not None:
        middle = np.stack([np.bincount(piece, c.mean(1)[:, i]) for i in range(3)], 1) / np.bincount(piece)[:, None]
        low, high = leaves.min(0), leaves.max(0)
        bark[np.linalg.norm((middle - (low + high) / 2) / ((high - low) / 2), axis=1) > 0.55] = 0
    keep = np.isin(piece, [k for k in np.argsort(-bark)[:count] if bark[k] > 0])
    return v, tri[keep], uv.reshape(-1, 3, 2)[keep].reshape(-1, 2)


def simplify(v, tri, uv, target):
    """Fewer triangles for the same shape, texture coordinates kept."""
    v, tri, uv = sewn(v, tri, uv)
    bpy = blender()
    me = bpy.data.meshes.new("w")
    me.from_pydata(v.tolist(), [], tri.tolist())
    me.uv_layers.new(name="u").data.foreach_set("uv", uv.astype(np.float32).ravel())
    o = bpy.data.objects.new("w", me); bpy.context.scene.collection.objects.link(o)
    if len(tri) > target:
        d = o.modifiers.new("d", "DECIMATE"); d.ratio = target / len(tri); d.use_collapse_triangulate = True
    ev = o.evaluated_get(bpy.context.evaluated_depsgraph_get()); m = ev.to_mesh(); m.calc_loop_triangles()
    n = len(m.loop_triangles)
    co = np.empty(len(m.vertices) * 3, np.float32); m.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    no = np.empty(len(m.vertices) * 3, np.float32); m.vertices.foreach_get("normal", no); no = no.reshape(-1, 3)
    t = np.empty(n * 3, np.int32); m.loop_triangles.foreach_get("vertices", t)
    l = np.empty(n * 3, np.int32); m.loop_triangles.foreach_get("loops", l)
    u = np.empty(len(m.loops) * 2, np.float32); m.uv_layers.active.data.foreach_get("uv", u); u = u.reshape(-1, 2)
    corner = np.column_stack([t, np.round(u[l] * 4096).astype(np.int64)])
    _, first, index = np.unique(corner, axis=0, return_index=True, return_inverse=True)
    ev.to_mesh_clear(); bpy.data.objects.remove(o); bpy.data.meshes.remove(me)
    return dict(p=co[t[first]], n=no[t[first]], uv=u[l][first], i=index.reshape(-1).astype(np.uint32))


def unit(v): return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def wooden(spec, parts, leaves):
    """The trunk and the branches; and from a little way off only the trunk, which
    is all that shows through the leaves."""
    main, wood = spec["trunk"] or next(iter(parts)), []
    def made(key, target):
        """A bush has no trunk: it is branches down to the ground."""
        p = parts[key]; q = p["v"], p["tri"], p["uv"]
        if key != spec["trunk"]: q = boughs(*sewn(*q), max(target // 24, 1), leaves if spec["trunk"] else None)
        q = simplify(*q, target); q["key"] = key
        return q
    for key in parts:
        s = made(key, spec["wood"][0 if key == spec["trunk"] else 1]); wood.append(s)
        if np.ptp(s["uv"]) == 0:                               # arrived unwrapped: wind the bark on by height
            s["uv"] = np.stack([(s["p"][:, 0] + s["p"][:, 1]) * 2.2, s["p"][:, 2] * 1.4], 1).astype(np.float32)
    return wood, [made(main, sum(spec["wood"]) * 9 // 100)]


def taken_apart(models, spec):
    """A tree's leaves, its twigs that are pictures rather than wood and go with the
    leaves, and its wood."""
    wood = load(models, spec["model"], spec["part"])
    leaves = wood.pop(spec["leaves"])
    return leaves, {k: wood.pop(k) for k in list(wood) if k.endswith("_twigs")}, wood


def bake_wood(models, work):
    """After a change to `wooden`: the photographs of the leaves can stay."""
    for name, spec in TREES.items():
        path = f"{work}/{name}.npy"; t = np.load(path, allow_pickle=True).item()
        _, _, wood = taken_apart(models, spec)
        t["wood"], t["thin"] = wooden(spec, wood, t["levels"]["near"]["p"]); np.save(path, t, allow_pickle=True)
        print(name, "wood", [len(w["i"]) // 3 for w in t["wood"]], "thin", [len(w["i"]) // 3 for w in t["thin"]], flush=True)


def bake_tree(models, work, name):
    spec = TREES[name]
    leaves, twigs, parts = taken_apart(models, spec)
    leaf = pieces(leaves["tri"], len(leaves["v"]))
    middle = leaves["v"][leaves["tri"]].mean(1)
    count = np.bincount(leaf); where = np.stack([np.bincount(leaf, middle[:, i]) for i in range(3)], 1) / count[:, None]
    everything = np.concatenate([leaves["v"][np.unique(leaves["tri"])]] + [p["v"][np.unique(p["tri"])] for p in parts.values()])
    lo, hi = everything.min(0), everything.max(0); tall = hi[2] - lo[2]
    crown = where.mean(0)
    print(name, "leaves", len(count), "height", round(float(tall), 2), flush=True)

    centres, near = clumps(where, spec["clumps"])
    heart = np.array([crown[0], crown[1], lo[2] + (crown[2] - lo[2]) * 0.72])
    studio = Studio()

    # Four clumps, photographed side-on with their growth pointing up.
    sizes = np.bincount(near, minlength=len(centres)); r = spec["radius"]
    def frame(c):
        up = unit(centres[c] - heart); side = unit(np.cross(up, [0.31, 0.22, 0.93]))
        return up, side, np.cross(side, up)
    def inside(points, c, wide):
        """In the picture: a circle seen from the front, deeper than it is wide."""
        up, side, back = frame(c); q = points - centres[c]
        a = np.arctan2(q @ up, q @ side)
        ragged = 0.80 + 0.12 * np.sin(a * 3 + c) + 0.08 * np.sin(a * 7 + c * 2.3)
        if len(points) == len(where): ragged = ragged * loose
        return (np.hypot(q @ side, q @ up) < wide * ragged) & (np.abs(q @ back) < wide * 1.7)
    loose = RNG.uniform(0.72, 1.12, len(where))
    full = np.array([inside(where, c, r).sum() for c in range(len(centres))])
    order = np.argsort(-full); picks = []
    for c in order:
        if all(np.linalg.norm(centres[c] - centres[q]) > r * 1.5 for q in picks): picks.append(int(c))
        if len(picks) == 4: break
    tiles = []
    for k, c in enumerate(picks):
        studio.clear()
        keep = inside(where, c, r)[leaf]
        studio.put(leaves["v"], leaves["tri"][keep], leaves["uv"][keep], leaves["image"], r * 0.5, cut=True)
        for key, p in list(parts.items()) + list(twigs.items()):
            if key == spec["trunk"]: continue
            thin = inside(p["v"][p["tri"]].mean(1), c, r * 0.8)
            if thin.any(): studio.put(p["v"], p["tri"][thin], p["uv"][thin], p["image"], r * 0.5, cut=key in twigs)
        up, side, _ = frame(c)
        path = f"{work}/{name}-clump{k}.png"
        studio.shoot(centres[c], side, up, r * 2.1, r * 2.1, spec["tile"], path); tiles.append(path)

    # The whole tree, from eight sides, for the far side of the valley.
    studio.clear()
    for p in [leaves] + list(twigs.values()):
        studio.put(p["v"], p["tri"], p["uv"], p["image"], tall * 0.10, cut=True)
    for p in parts.values():
        studio.put(p["v"], p["tri"], p["uv"], p["image"], tall * 0.10)
    wide = float(np.abs(everything[:, :2] - crown[:2]).max()) * 2.04; high = float(tall) * 1.02
    far = []
    for k in range(8):
        a = k / 8 * 2 * math.pi
        path = f"{work}/{name}-far{k}.png"
        studio.shoot([crown[0], crown[1], lo[2] + high / 2], [math.cos(a), math.sin(a), 0], [0, 0, 1], wide, high, 320, path); far.append(path)
    studio.clear()

    # The cards: three to a clump, crossed, normals pointing out of the crown
    # so that it takes the light like one round thing and not like confetti.
    P, N, U, S, I = [], [], [], [], []
    reach = np.linalg.norm(where - crown, axis=1).max()
    def card(c, up, side, half, tile, shade, sway, bend):
        b = len(P) * 4
        out = unit(c - heart)
        for (x, y) in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            q = c + side * x * half + up * y * half
            Q = unit(unit(q - heart) * 0.8 + out * 0.35 + np.array([0, 0, 0.25]))
            P_.append(q); N_.append(Q); U_.append(((tile % 2 + (x + 1) / 2) / 2, (tile // 2 + (1 - y) / 2) / 2)); S_.append((shade, sway))
    levels = {}
    for level, (stride, planes, grow) in dict(near=(1, 3, 1.0), mid=(3, 2, 1.62)).items():
        P_, N_, U_, S_ = [], [], [], []
        chosen = range(len(centres)) if stride == 1 else [int(x) for x in np.argsort(np.random.default_rng(3).random(len(centres)))[: len(centres) // stride]]
        for j in chosen:
            c = centres[j]
            out = unit(c - heart + RNG.normal(0, 0.12, 3) * reach)
            deep = np.linalg.norm(c - crown) / reach
            shade = float(np.clip((0.34 + 0.52 * deep + 0.30 * (c[2] - crown[2]) / reach) * RNG.uniform(0.80, 1.16), 0.18, 1))
            sway = float(np.clip((c[2] - lo[2]) / tall, 0, 1))
            half = r * 1.12 * grow * float(RNG.uniform(0.88, 1.18)) * (0.8 + 0.2 * min(1.6, (sizes[j] / sizes.mean()) ** 0.5))
            side0 = unit(np.cross(out, RNG.normal(0, 1, 3)))
            for q in range(planes):
                a = q * math.pi / planes; side = side0 * math.cos(a) + np.cross(out, side0) * math.sin(a)
                card(c, out, side, half, int(RNG.integers(0, 4)), shade, sway, 0)
        n = len(P_) // 4
        idx = (np.arange(n)[:, None] * 4 + np.array([0, 1, 2, 0, 2, 3])).reshape(-1).astype(np.uint32)
        levels[level] = dict(p=np.array(P_), n=np.array(N_), uv=np.array(U_), s=np.array(S_), i=idx)
    wood, thin = wooden(spec, parts, levels["near"]["p"])
    np.save(f"{work}/{name}.npy", dict(levels=levels, wood=wood, thin=thin, lo=lo, hi=hi, crown=crown, wide=wide, high=high,
                                       tiles=tiles, far=far, base=lo[2]), allow_pickle=True)
    print(name, "wood", [len(w["i"]) // 3 for w in wood], "thin", [len(w["i"]) // 3 for w in thin],
          "cards", {k: len(v["i"]) // 3 for k, v in levels.items()}, flush=True)


GRASS = 8


def bake_grass(models, work):
    """Eight cards of grass and flowers, each a strip of many real plants."""
    def tufts(name):
        """Each plant on the sheet, standing on the origin."""
        bpy = blender(); bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=os.path.join(models, name, name + ".gltf"))
        out = []
        for part in sorted(o.name for o in bpy.context.scene.objects if o.type == "MESH"):
            p = next(iter(load(models, name, part).values()))
            if len(p["tri"]) < 30: continue
            v = p["v"] - [p["v"][:, 0].mean(), p["v"][:, 1].mean(), p["v"][:, 2].min()]
            out.append((v, p["tri"], p["uv"], p["image"], float(np.ptp(v[:, 2]))))
        return out
    grass, clover, spikes = tufts("grass_medium_02"), tufts("shrub_sorrel_01"), tufts("shrub_03")
    print("tufts", len(grass), len(clover), len(spikes), flush=True)
    studio = Studio(threads=8)
    # Every card is 1 wide by 0.75 tall. (what, how many, how tall)
    cards = [[(grass, 26, 0.50)], [(grass, 30, 0.62)], [(grass, 24, 0.42)], [(grass, 16, 0.72)],
             [(grass, 14, 0.36), (clover, 26, 0.26)], [(grass, 16, 0.44), (spikes, 7, 0.58)],
             [(grass, 10, 0.34), (clover, 34, 0.32)], [(grass, 9, 0.74)]]
    for k, recipe in enumerate(cards):
        studio.clear()
        for plants, n, tall in recipe:
            for j in range(n):
                v, tri, uv, image, h = plants[RNG.integers(0, len(plants))]
                size = tall / h * RNG.uniform(0.72, 1.12); a = RNG.uniform(0, 6.28)
                size = min(size, 0.70 / h, 3.4 if plants is not clover else 6.0)
                turn = np.array([[math.cos(a), -math.sin(a), 0], [math.sin(a), math.cos(a), 0], [0, 0, 1]]) * size
                at = np.array([RNG.uniform(-0.40, 0.40), RNG.uniform(-0.25, 0.25), 0])
                studio.put(v @ turn.T + at, tri, uv, image, 0.16, cut=True)
        studio.shoot([0, 0, 0.375], [1, 0, 0], [0, 0, 1], 1.0, 0.75, 512, f"{work}/grass{k}.png")


def bake_small(models, work):
    out = {}
    fern = load(models, "fern_02")["fern_02"]
    x = fern["v"][fern["tri"]].mean(1)
    for k, (cx, cy) in enumerate([(0, 0), (1, 0), (0, -1), (1, -1)]):
        t = (np.abs(x[:, 0] - cx) < 0.55) & (np.abs(x[:, 1] - cy) < 0.5)
        m = simplify(*trim(fern["v"] - [cx, cy, 0], fern["tri"][t], fern["uv"][t]), 520 if k < 2 else 360)
        far = simplify(*trim(fern["v"] - [cx, cy, 0], fern["tri"][t], fern["uv"][t]), 150)
        far["n"] = unit(far["n"] * 0.35 + unit(far["p"] * [1, 1, 0.6] + [0, 0, 0.25]) * 0.65); out[f"fern{k}-mid"] = far
        m["n"] = unit(m["n"] * 0.35 + unit(m["p"] * [1, 1, 0.6] + [0, 0, 0.25]) * 0.65)
        out[f"fern{k}"] = m
    rocks = {}
    bpy = blender(); bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(models, "rock_moss_set_01", "rock_moss_set_01.gltf"))
    names = sorted(o.name for o in bpy.context.scene.objects if o.type == "MESH")
    for k, name in enumerate(names):
        r = load(models, "rock_moss_set_01", name)["rock_moss_set_01"]
        v = r["v"]; v = v - [(v[:, 0].min() + v[:, 0].max()) / 2, (v[:, 1].min() + v[:, 1].max()) / 2, 0]
        out[f"rock{k}"] = simplify(v, r["tri"], r["uv"], 1100); out[f"rock{k}-mid"] = simplify(v, r["tri"], r["uv"], 260)
    pit = load(models, "stone_fire_pit")["stone_fire_pit"]; out["pit"] = simplify(pit["v"], pit["tri"], pit["uv"], 2600)
    for k in "abc":
        b = load(models, "dry_branches_medium_01", f"dry_branches_medium_01_{k}")["dry_branches_medium_01"]
        out[f"branch{k}"] = simplify(b["v"], b["tri"], b["uv"], 700)
    log = load(models, "dead_tree_trunk_02")["dead_tree_trunk_02"]
    out["log"] = simplify(log["v"], log["tri"], log["uv"], 1500); out["log-mid"] = simplify(log["v"], log["tri"], log["uv"], 300)
    shell = load(models, "lambis_shell")["lambis_shell"]; out["shell"] = simplify(shell["v"], shell["tri"], shell["uv"], 420)
    np.save(f"{work}/small.npy", out, allow_pickle=True)
    for k, m in out.items(): print(k, len(m["i"]) // 3, "size", np.round(np.ptp(m["p"], 0), 2), "low", round(float(m["p"][:, 2].min()), 2), flush=True)


def trim(v, tri, uv):
    used, t = np.unique(tri, return_inverse=True)
    return v[used], t.reshape(-1, 3), uv


# ---- packing ----------------------------------------------------------------

def pack(models, work, out):
    from PIL import Image
    tex = lambda model, name: os.path.join(models, model, "textures", name)
    lay = lambda ims, path, **k: strip(ims).save(path, **k)
    def strip(ims):
        w, h = ims[0].size; s = Image.new(ims[0].mode, (w, h * len(ims)))
        for i, im in enumerate(ims): s.paste(im, (0, h * i))
        return s
    # Everything green is one stack of sheets, so that all of it is one material:
    # four trees and bushes (four clumps each), the fern, the grass.
    sheets = []
    for name in TREES:
        s = Image.new("RGBA", (1024, 1024))
        for k in range(4): s.paste(Image.open(f"{work}/{name}-clump{k}.png").convert("RGBA").resize((512, 512), 3), (k % 2 * 512, k // 2 * 512))
        sheets.append(bleed(s))
    fern = Image.open(tex("fern_02", "fern_02_diff_1k.jpg")).convert("RGB")
    fern.putalpha(Image.open(tex("fern_02", "fern_02_alpha_1k.png")).convert("L").resize(fern.size)); sheets.append(bleed(fern.resize((1024, 1024), 3)))
    grass = Image.new("RGBA", (1024, 1024))
    for k in range(GRASS): grass.paste(Image.open(f"{work}/grass{k}.png").convert("RGBA").resize((256, 512), 3), (k % 4 * 256, k // 4 * 512))
    sheets.append(bleed(grass))
    lay(sheets, f"{out}/plants-leaves.png")
    far = []
    for name in TREES:
        s = Image.new("RGBA", (1024, 512))
        for k in range(8): s.paste(Image.open(f"{work}/{name}-far{k}.png").convert("RGBA").resize((256, 256), 3), (k % 4 * 256, k // 4 * 256))
        far.append(bleed(s))
    lay(far, f"{out}/plants-far.png")

    # Wood and stone: colour, and a normal with roughness where blue was.
    def fresh(px):
        """Wood that was bark on the outside a moment ago: the colour of a board, and the splits and
        fibres of a beam that was never planed. The grain goes up the picture, as bark does.

        A board has dried for years and is pale, and that beam has been handled until it shines. With the
        sun on it wood like that was white in the game, without any grain. What was cut just now is deeper
        in colour, and dull."""
        open_ = lambda model, map_, mode: Image.open(tex(model, f"{model}_{map_}_1k.jpg")).convert(mode)
        board = np.asarray(open_("oak_veneer_02", "diff", "RGB").transpose(Image.Transpose.ROTATE_90).resize((px, px), 3)).astype(float)
        beam = np.asarray(open_("rough_wood", "diff", "L").resize((px, px), 3)).astype(float); low, high = np.percentile(beam, (3, 97))
        shape = np.asarray(open_("rough_wood", "nor_gl", "RGB").resize((px, px), 3)).copy(); shape[..., 2] = np.clip(np.asarray(open_("rough_wood", "rough", "L").resize((px, px), 3)).astype(int) + 95, 0, 255)
        colour = np.clip(board * (0.52 + 0.60 * np.clip((beam - low) / (high - low), 0, 1))[..., None] / 255, 0, 1) ** 1.7 * [1.06, 1.08, 1.11]
        return Image.fromarray(np.clip(colour * 255, 0, 255).astype(np.uint8)), Image.fromarray(shape)
    def solid(sources, px, path, *more):
        colours, shapes = [c for c, _ in more], [n for _, n in more]
        for model, t in sources:
            colours.append(Image.open(tex(model, f"{t}_diff_1k.jpg")).convert("RGB").resize((px, px), 3))
            n = np.asarray(Image.open(tex(model, f"{t}_nor_gl_1k.jpg")).convert("RGB").resize((px, px), 3)).copy()
            rough = tex(model, f"{t}_rough_1k.jpg")
            r = Image.open(rough).convert("L") if os.path.exists(rough) else Image.open(tex(model, f"{t}_arm_1k.jpg")).convert("RGB").getchannel(1)
            n[..., 2] = np.asarray(r.resize((px, px), 3)); shapes.append(Image.fromarray(n))
        colours, shapes = (x[len(more):] + x[:len(more)] for x in (colours, shapes))
        lay(colours, f"{out}/{path}.jpg", quality=86); lay(shapes, f"{out}/{path}-n.jpg", quality=88, subsampling=0)
    solid([("island_tree_02", "island_tree_02"), ("island_tree_02", "island_tree_02_branches"), ("tree_small_02", "tree_small_02"),
           ("tree_small_02", "tree_small_02_branch"), ("searsia_lucida", "searsia_lucida"), ("dry_branches_medium_01", "dry_branches_medium_01"),
           ("lambis_shell", "lambis_shell")], 512, "wood", fresh(512))
    solid([("rock_moss_set_01", "rock_moss_set_01"), ("stone_fire_pit", "stone_fire_pit"), ("dead_tree_trunk_02", "dead_tree_trunk_02")], 1024, "stone")
    BARK = dict(island_tree_02=0, island_tree_02_branches=1, tree_small_02_trunk=2, tree_small_02_branches=3, searsia_lucida=4)

    # Meshes: a table of contents, then plain arrays. Blender's z is up; the game's is y.
    turn = lambda v: np.stack([v[:, 0], v[:, 2], -v[:, 1]], 1)
    table, blob = [], bytearray()
    def add(name, parts, extra=None):
        P = np.concatenate([turn(q["p"]) for q in parts]).astype(np.float32); N = np.concatenate([turn(q["n"]) for q in parts])
        UV = np.concatenate([q["uv"] for q in parts]).astype(np.float64)
        S = np.concatenate([q["s"] for q in parts])
        off = np.cumsum([0] + [len(q["p"]) for q in parts]); I = np.concatenate([q["i"].astype(np.uint32) + o for q, o in zip(parts, off)])
        lo, hi = P.min(0), P.max(0); span = np.maximum(hi - lo, 1e-5)
        assert np.isfinite(P).all() and np.isfinite(N).all() and np.isfinite(UV).all(), name
        quant = np.clip(np.round((P.astype(np.float64) - lo) / span * 65535), 0, 65535).astype(np.uint16)
        nn = np.round(np.clip(unit(N), -1, 1) * 127).astype(np.int8)
        rec = np.zeros(len(P), dtype=[("p", "<u2", 3), ("n", "i1", 3), ("l", "u1"), ("uv", "<i2", 2), ("s", "u1", 2)])
        assert np.abs(UV).max() < 7.99, name
        rec["p"], rec["n"], rec["uv"] = quant, nn, np.round(UV * 4096)
        rec["l"] = np.concatenate([np.full(len(q["p"]), q["l"], np.uint8) for q in parts]); rec["s"] = np.round(np.clip(S, 0, 1) * 255)
        assert len(P) < 65536
        entry = dict(name=name, at=len(blob), vertices=len(P), indices=len(I), low=[float(x) for x in lo], high=[float(x) for x in hi], **(extra or {}))
        blob.extend(rec.tobytes()); blob.extend(I.astype("<u2").tobytes())
        if len(blob) % 4: blob.extend(b"\0" * (4 - len(blob) % 4))
        table.append(entry)
    for layer, name in enumerate(TREES):
        t = np.load(f"{work}/{name}.npy", allow_pickle=True).item()
        foot = np.array([0, 0, t["base"]]); tall = t["hi"][2] - t["lo"][2]
        # Stand the trunk on the origin, wherever the model had it.
        w0 = next(q for q in t["wood"] if q["key"] == t["thin"][0]["key"])["p"]
        low = w0[w0[:, 2] <= w0[:, 2].min() + tall * 0.05]; foot[:2] = low[:, :2].mean(0)
        def wood(parts):
            res = []
            for q in parts:
                p = q["p"] - foot; res.append(dict(p=p, n=q["n"], uv=q["uv"] * [1, -1] + [0, 1], i=q["i"], l=BARK[q["key"]], s=np.stack([np.clip(0.55 + 0.45 * (1 - p[:, 2] / tall), 0, 1), np.clip(p[:, 2] / tall, 0, 1) ** 1.5], 1)))
            return res
        add(f"{name}-wood", wood(t["wood"]), dict(tall=float(tall)))
        add(f"{name}-wood-mid", wood(t["thin"]))
        for level in ("near", "mid"):
            q = t["levels"][level]
            add(f"{name}-leaves" + ("" if level == "near" else "-mid"), [dict(p=q["p"] - foot, n=q["n"], uv=q["uv"], i=q["i"], l=layer, s=q["s"])])
        table[-1]["far"] = [t["wide"], t["high"], float(t["crown"][0] - foot[0]), float(-(t["crown"][1] - foot[1]))]
    small = np.load(f"{work}/small.npy", allow_pickle=True).item()
    for name, q in small.items():
        p = q["p"].copy()
        sway = np.clip(np.hypot(p[:, 0], p[:, 1]) * 1.4, 0, 1) if name.startswith("fern") else np.zeros(len(p))
        shade = np.clip(0.45 + p[:, 2] * 2.0, 0, 1) if name.startswith("fern") else np.ones(len(p))
        sheet = 4 if name.startswith("fern") else 5 if name.startswith("branch") else dict(shell=6, pit=1, log=2).get(name.split("-")[0], 0)
        add(name, [dict(p=p, n=q["n"], uv=q["uv"] * [1, -1] + [0, 1], i=q["i"], l=sheet, s=np.stack([shade, sway], 1))])
    head = json.dumps(table, separators=(",", ":")).encode(); head += b" " * (-len(head) % 4)
    with open(f"{out}/plants.mesh", "wb") as fh:
        fh.write(b"FSM1" + len(head).to_bytes(4, "little") + head + bytes(blob))
    print(len(table), "meshes,", len(blob) // 1024, "KB")


if __name__ == "__main__":
    models, work, what = sys.argv[1:4]
    os.makedirs(work, exist_ok=True)
    if what in TREES: bake_tree(models, work, what)
    elif what == "grass": bake_grass(models, work)
    elif what == "small": bake_small(models, work)
    elif what == "wood": bake_wood(models, work)
    elif what == "pack": pack(models, work, sys.argv[4])
