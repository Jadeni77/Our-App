"""The antler of the scan: cut off at the burr, brought down to 1,500 triangles, cut open once along the back of beam
and tines, and unrolled in one piece.

It is the right one. The left one is made out of it later.
"""
import bpy                          # first: it brings bmesh and mathutils with it
import bmesh
import numpy as np
import scipy.sparse as sparse
from mathutils import Vector
from scipy.sparse.csgraph import dijkstra

import mesh

TRIANGLES = 1500
FOOT = np.array([-0.054, 1.2030, 0.3650])       # where the beam comes out of the skin
ROUGHLY = np.array([-0.060, 1.2030, 0.3650])    # the same, for the first cut
BEAM = np.array([-0.40, 0.60, -0.69])           # and which way it goes from there
BEAM /= np.linalg.norm(BEAM)
HIDDEN = np.array([0.5, -0.25, -0.8])           # back and inwards


def antler(scan):
    """The antler as a mesh. Its uv are in metres, so that it can be given its true size in the picture."""
    points, faces = cut(scan)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = mesh.into_blender(points, faces)
    trimmed(ob)
    mesh.change(ob, "SMOOTH", factor=0.5, iterations=3)
    mesh.change(ob, "DECIMATE", ratio=TRIANGLES / sum(len(face.vertices) - 2 for face in ob.data.polygons))
    opened(ob)
    points, faces, corners, uv = unrolled(ob)
    return dict(points=points, faces=faces, corners=corners, uv=uv)


def cut(scan):
    """What hangs together over the right half of the skull, without the ear."""
    points, faces, _ = mesh.weld(scan.points.astype(float), scan.faces)
    height = (points - ROUGHLY) @ BEAM
    aside = np.linalg.norm(points - ROUGHLY - np.outer(height, BEAM), axis=1)
    ear = (points[:, 1] < 1.215) & (points[:, 2] < 0.345) & (aside > 0.045)
    inside = (height > -0.004) & (points[:, 0] < -0.005) & ~ear
    faces = faces[inside[faces].all(1)]
    piece = mesh.labels(faces, len(points))[faces[:, 0]]
    needed, faces = mesh.used(faces[piece == np.bincount(piece).argmax()])
    return points[needed], faces


def trimmed(ob):
    """A clean cut just above the skin, no scalp and no ear, and no holes where the scan has some."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    everything = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(
        bm, geom=everything, plane_co=Vector(FOOT + BEAM * 0.004), plane_no=Vector(BEAM), clear_inner=True)
    apart = []                                  # near the head only what belongs to the beam stays
    for face in bm.faces:
        way = np.array(face.calc_center_median()) - FOOT
        height = way @ BEAM
        if height < 0.060 and np.linalg.norm(way - height * BEAM) > 0.029:
            apart.append(face)
    bmesh.ops.delete(bm, geom=apart, context="FACES")
    parts = connected(bm)
    antler = max(parts, key=len)
    bmesh.ops.delete(bm, geom=[face for part in parts if part is not antler for face in part], context="FACES")

    def torn(edge):
        """Open, but not where it was cut."""
        if not edge.is_boundary:
            return False
        return not all(abs((np.array(end.co) - FOOT) @ BEAM - 0.004) < 0.0006 for end in edge.verts)

    for _ in range(3):                          # loose flaps at the edges of the holes
        loose = [face for face in bm.faces if sum(torn(edge) for edge in face.edges) >= 2]
        bmesh.ops.delete(bm, geom=loose, context="FACES")
    bmesh.ops.holes_fill(bm, edges=[edge for edge in bm.edges if torn(edge)], sides=0)
    bmesh.ops.triangulate(bm, faces=[face for face in bm.faces if len(face.verts) > 3])
    bm.to_mesh(ob.data)
    bm.free()


def connected(bm):
    """The faces, sorted by what hangs together."""
    seen, parts = set(), []
    for first in bm.faces:
        if first in seen:
            continue
        seen.add(first)
        waiting, part = [first], []
        while waiting:
            face = waiting.pop()
            part.append(face)
            for edge in face.edges:
                for other in edge.link_faces:
                    if other not in seen:
                        seen.add(other)
                        waiting.append(other)
        parts.append(part)
    return parts


def opened(ob):
    """Marks where the antler is cut open: from the burr to the end of every tine, along the side that is not seen."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.dissolve_degenerate(bm, dist=1e-5, edges=bm.edges[:])
    bm.verts.index_update()
    points = np.array([vert.co[:] for vert in bm.verts])
    ends = np.array([[vert.index for vert in edge.verts] for edge in bm.edges])
    long = np.linalg.norm(points[ends[:, 0]] - points[ends[:, 1]], axis=1)
    rim = sorted({vert.index for edge in bm.edges if edge.is_boundary for vert in edge.verts})
    foot = min(rim, key=lambda k: points[k, 2])             # the point of the burr that lies furthest back

    def paths(cost, **more):
        graph = sparse.coo_matrix((cost, (ends[:, 0], ends[:, 1])), (len(points), len(points))).tocsr()
        return dijkstra(graph, directed=False, indices=foot, **more)

    tips = tines(ends, paths(long))
    # Walking on the hidden side is cheaper.
    hidden = (np.array([vert.normal[:] for vert in bm.verts]) @ HIDDEN).clip(-1, 1)
    _, before = paths(long * (1.6 - 0.5 * (hidden[ends[:, 0]] + hidden[ends[:, 1]])), return_predecessors=True)
    seam = set()
    for point in tips:
        while before[point] >= 0:
            seam.add(frozenset((point, before[point])))
            point = before[point]
    for edge in bm.edges:
        crowded = len(edge.link_faces) > 2
        edge.seam = frozenset(vert.index for vert in edge.verts) in seam or edge.is_boundary or crowded
    bm.to_mesh(ob.data)
    bm.free()


def tines(ends, distance):
    """The ends of the tines: peaks of the distance from the burr that stand out by more than 2.5 cm.

    The points are gone through from the furthest one down. Where two hills meet, the lower one ends.
    """
    beside = [[] for _ in distance]
    for a, b in ends:
        beside[a].append(b)
        beside[b].append(a)
    order = np.argsort(-np.where(np.isfinite(distance), distance, -1))
    root, peak, found = {}, {}, []

    def hill(point):
        while root[point] != point:
            root[point] = root[root[point]]
            point = root[point]
        return point

    for point in order.tolist():
        if not np.isfinite(distance[point]):
            continue
        hills = sorted({hill(other) for other in beside[point] if other in root}, key=lambda one: -distance[peak[one]])
        root[point] = peak[point] = point
        if hills:
            root[point] = hills[0]
            for lower in hills[1:]:
                if distance[peak[lower]] - distance[point] > 0.025:
                    found.append(peak[lower])
                root[lower] = hills[0]
    return found + [order[0]]


def unrolled(ob):
    """Laid flat along the seams, with as little stretching as can be, and in metres by its area."""
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    ob.data.uv_layers.new(name="uv")
    bpy.ops.uv.unwrap(method="MINIMUM_STRETCH", margin=0.0, correct_aspect=False, iterations=60)
    bpy.ops.object.mode_set(mode="OBJECT")
    points, faces, corners, uv = mesh.out_of_blender(ob)
    true = np.linalg.norm(mesh.across(points, faces), axis=1)
    one, two = uv[corners[:, 1]] - uv[corners[:, 0]], uv[corners[:, 2]] - uv[corners[:, 0]]
    laid = np.abs(one[:, 0] * two[:, 1] - one[:, 1] * two[:, 0])
    return points, faces, corners, uv * np.sqrt(true.sum() / laid.sum())
