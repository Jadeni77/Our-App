"""What several of the steps need to know about a mesh, and the way into Blender and out again.

A mesh is four arrays. `points` holds a place in space for each point, in metres. `faces` holds for each triangle
which three points it hangs on. `uv` holds places in the picture, 0 to 1 across and down. `corners` holds for each
triangle which three of those places belong to its corners: along a seam one point has several of them.
"""
import bpy
import numpy as np
import scipy.sparse as sparse
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree


def smooth(start, end, x, kind=float):
    """0 before `start` and 1 beyond `end`, with an easy way from the one to the other. `end` may be the smaller one."""
    t = np.clip((np.asarray(x, kind) - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


def edges(faces):
    return np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])


def labels(rows, count):
    """Which of `count` things hang together, when the three in every row do: a number for each group."""
    joined = sparse.coo_matrix((np.ones(rows.size), (rows.ravel(), rows[:, [1, 2, 0]].ravel())), (count, count))
    return connected_components(joined, directed=False)[1]


def pieces(faces, corners, uv):
    """Which piece of the picture's layout every triangle lies in."""
    key = np.concatenate([np.round(uv, 5)[corners.ravel()], faces.ravel()[:, None]], 1)
    _, same = np.unique(key, axis=0, return_inverse=True)
    rows = same.reshape(-1, 3)
    return labels(rows, rows.max() + 1)[rows[:, 0]]


def rings(faces):
    """The open edges, as closed rings of points."""
    directed = set(map(tuple, edges(faces)))
    after = {a: b for a, b in directed if (b, a) not in directed}
    found = []
    while after:
        first = next(iter(after))
        ring, point = [first], after.pop(first)
        while point != first and point in after:
            ring.append(point)
            point = after.pop(point)
        found.append(ring)
    return found


def neighbours(faces, count):
    """A matrix. Times something that every point has, it gives for each the mean of what the points next to it have."""
    ends = edges(faces)
    joined = sparse.coo_matrix((np.ones(len(ends)), (ends[:, 0], ends[:, 1])), (count, count)).tocsr()
    joined = ((joined + joined.T) > 0).astype(float)
    return sparse.diags(1 / np.asarray(joined.sum(1)).ravel().clip(1)) @ joined


def across(points, faces):
    """The way every triangle faces, as long as twice its area."""
    a, b, c = (points[faces[:, k]] for k in range(3))
    return np.cross(b - a, c - a)


def normals(points, faces):
    """The way every point faces: that of the triangles round it, the large ones first of all."""
    own = across(points, faces)
    total = np.zeros_like(points)
    for k in range(3):
        np.add.at(total, faces[:, k], own)
    return total / np.linalg.norm(total, axis=1, keepdims=True).clip(1e-12)


def weld(points, faces):
    """Makes one point of all that are in one place. Also says which triangles are still triangles after that."""
    _, first, same = np.unique(np.round(points, 5), axis=0, return_index=True, return_inverse=True)
    faces = same.ravel()[faces]
    whole = (faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 0] != faces[:, 2])
    return points[first], faces[whole], whole


def used(faces):
    """Which points the triangles need, and the triangles counted in those alone."""
    needed, places = np.unique(faces, return_inverse=True)
    return needed, places.reshape(faces.shape)


class Surface:
    """Finds the closest place on a surface: the nearest point first, then the best of the triangles round it."""

    TRIANGLES = 6                   # this many of those round a point are tried

    def __init__(self, points, faces):
        self.points, self.faces = points, faces
        self.tree = cKDTree(points)
        order = np.argsort(faces.ravel(), kind="stable")
        self.round = order // 3
        self.start = np.searchsorted(faces.ravel()[order], np.arange(len(points) + 1))

    def closest(self, places):
        """For every place the triangle, the shares of its three corners, and how far away it is."""
        _, point = self.tree.query(places)
        distance = np.full(len(places), 1e9)
        triangle, shares = np.zeros(len(places), int), np.zeros((len(places), 3))
        for k in range(self.TRIANGLES):
            at = self.start[point] + k
            left = at < self.start[point + 1]
            tried = self.round[at[left]]
            a, b, c = (self.points[self.faces[tried][:, m]] for m in range(3))
            one, two, way = b - a, c - a, places[left] - a
            aa, ab, bb = (one * one).sum(1), (one * two).sum(1), (two * two).sum(1)
            along, over = (way * one).sum(1), (way * two).sum(1)
            size = (aa * bb - ab * ab).clip(1e-18)
            u, v = (bb * along - ab * over) / size, (aa * over - ab * along) / size
            share = np.stack([1 - u - v, u, v], 1).clip(0, None)
            share /= share.sum(1, keepdims=True)
            on = a * share[:, 0:1] + b * share[:, 1:2] + c * share[:, 2:3]
            away = np.linalg.norm(places[left] - on, axis=1)
            which = np.where(left)[0]
            better = away < distance[which]
            distance[which[better]] = away[better]
            triangle[which[better]] = tried[better]
            shares[which[better]] = share[better]
        return triangle, shares, distance


def lay(corners, uv, size):
    """For every point of a picture `size` across which triangle it lies on, or -1, and the shares of its three corners.

    Triangles are drawn a little larger than they are, so that their edges are covered.
    """
    triangle = np.full(size * size, -1, np.int32)
    shares = np.zeros((size * size, 3), np.float32)
    outside = np.full(size * size, 1e9, np.float32)
    q = uv[corners] * size - 0.5
    low = np.floor(q.min(1) - 1).clip(0, size - 1).astype(int)
    high = np.ceil(q.max(1) + 1).clip(0, size - 1).astype(int)
    a, b, c = q[:, 0], q[:, 1], q[:, 2]
    double = (b[:, 1] - c[:, 1]) * (a[:, 0] - c[:, 0]) + (c[:, 0] - b[:, 0]) * (a[:, 1] - c[:, 1])
    wide, tall = (high - low + 1).T
    order = np.argsort(wide * tall)
    for first in range(0, len(corners), 4000):              # triangles of like size are drawn together
        some = order[first:first + 4000]
        x, y = np.meshgrid(np.arange(wide[some].max()), np.arange(tall[some].max()))
        x, y = low[some, 0][:, None] + x.ravel()[None], low[some, 1][:, None] + y.ravel()[None]
        A, B, C = a[some], b[some], c[some]
        area = double[some][:, None]
        area = np.where(np.abs(area) < 1e-12, 1e-12, area)
        u = ((B[:, 1] - C[:, 1])[:, None] * (x - C[:, 0:1]) + (C[:, 0] - B[:, 0])[:, None] * (y - C[:, 1:2])) / area
        v = ((C[:, 1] - A[:, 1])[:, None] * (x - C[:, 0:1]) + (A[:, 0] - C[:, 0])[:, None] * (y - C[:, 1:2])) / area
        s = 1 - u - v
        off = np.maximum(-np.minimum(np.minimum(u, v), s), 0) * np.sqrt(np.abs(area))
        row, column = np.nonzero((off < 1.6) & (x < size) & (y < size))
        point = y[row, column] * size + x[row, column]
        off = off[row, column].astype(np.float32)
        # The triangle that a point is least outside of comes last, and the last one stays.
        last = np.argsort(-off, kind="stable")
        row, column, point, off = row[last], column[last], point[last], off[last]
        better = off < outside[point]
        row, column, point, off = row[better], column[better], point[better], off[better]
        outside[point] = off
        triangle[point] = some[row]
        share = np.stack([u[row, column], v[row, column], s[row, column]], 1).clip(0, 1)
        shares[point] = share / share.sum(1, keepdims=True)
    return triangle.reshape(size, size), shares.reshape(size, size, 3)


def pick(picture, uv):
    """The colours at those places of a picture, mixed from the four points round each."""
    tall, wide = picture.shape[:2]
    x, y = uv[:, 0] * wide - 0.5, uv[:, 1] * tall - 0.5
    left, top = np.floor(x).astype(int), np.floor(y).astype(int)
    right, down = (x - left)[:, None], (y - top)[:, None]

    def at(column, row):
        return picture[row.clip(0, tall - 1), column.clip(0, wide - 1)].astype(float)

    upper = at(left, top) * (1 - right) + at(left + 1, top) * right
    lower = at(left, top + 1) * (1 - right) + at(left + 1, top + 1) * right
    return upper * (1 - down) + lower * down


def flat(points, faces, uv, right, up, front, corner, size, scale):
    """Looks at a surface from straight ahead and without perspective.

    `right`, `up` and `front` are the ways of the view, `corner` is its lower left one and `size` how many points it
    has across and down, `scale` of them to a metre. Gives for each point the place in the surface's own picture, and
    how far in front it is: not a number where nothing is seen.
    """
    wide, tall = size
    x = (points @ right - corner[0]) * scale
    y = tall - (points @ up - corner[1]) * scale
    z = points @ front
    inside = (x[faces].max(1) > 0) & (x[faces].min(1) < wide) & (y[faces].max(1) > 0) & (y[faces].min(1) < tall)
    faces = faces[inside]
    faces = faces[across(points, faces) @ front > 0]
    a, b, c = faces.T
    sides = [np.hypot(x[p] - x[q], y[p] - y[q]) for p, q in ((a, b), (c, b), (a, c))]
    steps = np.clip(np.ceil(np.max(sides, 0) * 1.6), 1, 80).astype(int)
    seen, depth, places = [], [], []
    for n in np.unique(steps):                              # every triangle is a grid of points without a gap
        some = faces[steps == n]
        i, j = np.meshgrid(np.arange(n + 1), np.arange(n + 1), indexing="ij")
        half = i + j <= n
        u, v = (i[half] / n)[None, :], (j[half] / n)[None, :]
        s = 1 - u - v

        def spread(values):
            one, two, three = (values[some[:, k]][:, None] for k in range(3))
            shares = (s, u, v) if values.ndim == 1 else (s[..., None], u[..., None], v[..., None])
            return one * shares[0] + two * shares[1] + three * shares[2]

        column, row = spread(x).astype(int), spread(y).astype(int)
        inside = (column >= 0) & (column < wide) & (row >= 0) & (row < tall)
        seen.append((row * wide + column)[inside])
        depth.append(spread(z)[inside])
        places.append(spread(uv)[inside])
    seen, depth, places = np.concatenate(seen), np.concatenate(depth), np.concatenate(places)
    order = np.argsort(depth, kind="stable")                # what is in front is put down last
    nearest, place = np.full(tall * wide, np.nan), np.zeros((tall * wide, 2))
    nearest[seen[order]] = depth[order]
    place[seen[order]] = places[order]
    return place.reshape(tall, wide, 2), nearest.reshape(tall, wide)


# ---- Blender ---------------------------------------------------------------------------------------------------------

def into_blender(points, faces):
    """A new object, chosen and active."""
    made = bpy.data.meshes.new("mesh")
    made.from_pydata(points.tolist(), [], faces.tolist())
    ob = bpy.data.objects.new("object", made)
    bpy.context.collection.objects.link(ob)
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    return ob


def paint(ob, uv):
    """Gives a place in the picture to every corner; `uv` has a row for each triangle."""
    ob.data.uv_layers.new(name="uv").data.foreach_set("uv", uv.astype(np.float32).ravel())


def change(ob, kind, **settings):
    """Puts one of Blender's modifiers on the active object and makes what it does last."""
    modifier = ob.modifiers.new(kind, kind)
    for name, value in settings.items():
        setattr(modifier, name, value)
    bpy.ops.object.modifier_apply(modifier=kind)


def hang(ob, weights):
    """Gives every point its weights. The groups are called by the numbers of the bones."""
    for bone in range(weights.shape[1]):
        group = ob.vertex_groups.new(name=str(bone))
        for point in np.nonzero(weights[:, bone] > 1e-4)[0]:
            group.add([int(point)], float(weights[point, bone]), "REPLACE")


def weights(ob, names):
    """How much each of those groups holds every point."""
    column = {group.index: names.index(group.name) for group in ob.vertex_groups}
    held = np.zeros((len(ob.data.vertices), len(names)))
    for vertex in ob.data.vertices:
        for group in vertex.groups:
            held[vertex.index, column[group.group]] = group.weight
    return held


def out_of_blender(ob):
    """The object as points, faces, corners and uv."""
    def read(items, what, width, kind):
        values = np.empty(len(items) * width, kind)
        items.foreach_get(what, values)
        return values.reshape(-1, width)

    ob.data.calc_loop_triangles()
    triangles = ob.data.loop_triangles
    points = read(ob.data.vertices, "co", 3, np.float32).astype(float)
    faces = read(triangles, "vertices", 3, np.int32).astype(int)
    corners = read(triangles, "loops", 3, np.int32).astype(int)
    uv = read(ob.data.uv_layers[0].data, "uv", 2, np.float32).astype(float)
    return points, faces, corners, uv
