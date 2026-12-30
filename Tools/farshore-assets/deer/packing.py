"""The `.body` file, as the game reads its people and its animals: skin near and far, bones, and every movement frame by
frame.

`Figure.swift` in the game is the other side of this.
"""
import json

import bpy
import numpy as np
from scipy.spatial.transform import Rotation

import mesh

VERTEX = [("p", "<f4", 3), ("n", "i1", 4), ("uv", "<i2", 2), ("w", "u1", 4), ("b", "u1", 4)]


class Blob(bytearray):
    def add(self, values):
        """Puts numbers at the end, at a place that can be divided by four. Says where that is."""
        self += b"\0" * (-len(self) % 4)
        at = len(self)
        self += values.tobytes()
        return at


def file(figure, near, far, movements, sliding=(), middle=(0, 0, 0), other=(None, None)):
    """The bytes of it. `figure` has the names of the bones, their parents and their joints. Both skins are points, faces,
    uv of every corner, and weights. `sliding` are the bones whose joints move, and `middle` is how far the figure is
    moved, for its place in the game to be where it turns. `other` is how far every point of both skins goes for the other
    shape that they have, if they have one."""
    blob = Blob()
    vertices, indices, parts, shifts = [], [], [], []
    for name, skin, off in zip(("near", "far"), (near, far), other):
        own, index, point = packed(*skin)
        if off is not None:
            shifts.append(shifted(off[point], sum(map(len, vertices))))
        parts.append(dict(material=name, first=sum(map(len, indices)), count=len(index)))
        indices.append(index + sum(map(len, vertices)))
        vertices.append(own)
    vertices, indices = np.concatenate(vertices), np.concatenate(indices)
    if len(vertices) > 65535:
        raise ValueError("more points than two bytes can count")
    blob.add(vertices)
    indices_at = blob.add(indices.astype("<u2"))
    inverse = np.tile(np.eye(4), (len(figure.names), 1, 1))
    inverse[:, 3, :3] = -figure.joints                      # column by column
    inverse_at = blob.add(inverse.astype("<f4"))
    clips = [recorded(figure, blob, sliding, middle, *movement) for movement in movements]
    shifts = np.concatenate(shifts) if shifts else []
    shifts_at = blob.add(shifts) if len(shifts) else indices_at
    offsets = figure.joints - np.where(figure.parents[:, None] < 0, 0, figure.joints[figure.parents])
    head = dict(
        bones=[
            dict(name=name, parent=parent, offset=[round(x, 6) for x in offset])
            for name, parent, offset in zip(figure.names, figure.parents.tolist(), offsets.tolist())],
        vertices=len(vertices), indices=len(indices), indicesAt=indices_at, inverseAt=inverse_at,
        lids=len(shifts), lidsAt=shifts_at,                 # in people it is their eyes that shut
        parts=parts, clips=clips,
        slides=[figure.number[bone] for bone in sliding], height=float(figure.points[:, 1].max()))
    head = json.dumps(head, separators=(",", ":")).encode()
    head += b" " * (-len(head) % 4)
    return b"FSB1" + len(head).to_bytes(4, "little") + head + blob


# ---- the skin --------------------------------------------------------------------------------------------------------

def lighter(points, faces, uv, weights, ratio):
    """Fewer triangles, the same picture, the same bones."""
    ob = mesh.into_blender(points, faces)
    mesh.paint(ob, uv)
    mesh.hang(ob, weights)
    mesh.change(ob, "DECIMATE", ratio=ratio)
    points, faces, corners, uv = mesh.out_of_blender(ob)
    held = mesh.weights(ob, [str(bone) for bone in range(weights.shape[1])])
    bpy.data.objects.remove(ob)
    return points, faces, uv[corners], held / held.sum(1, keepdims=True).clip(1e-9)


def joined(parts):
    points, faces, uv, weights = zip(*parts)
    starts = np.cumsum([0] + [len(own) for own in points[:-1]])
    faces = [own + start for own, start in zip(faces, starts)]
    return tuple(np.concatenate(lists) for lists in (points, faces, uv, weights))


def packed(points, faces, uv, weights):
    """The points as the file has them, the triangles counted in those, and which of the points each of them was. Along the
    seams of the picture one point is there more than once, for every place in the picture that it has."""
    normals = mesh.normals(points, faces)
    uv = uv.reshape(-1, 2)
    key = np.concatenate([faces.ravel()[:, None], np.round(uv * 8192)], 1).astype(int)
    _, first, index = np.unique(key, axis=0, return_index=True, return_inverse=True)
    point = faces.ravel()[first]
    bones = np.argsort(-weights[point], 1)[:, :4]
    shares = np.take_along_axis(weights[point], bones, 1)
    shares = np.round(shares / shares.sum(1, keepdims=True) * 255).astype(int)
    shares[:, 0] += 255 - shares.sum(1)
    out = np.zeros(len(point), dtype=VERTEX)
    out["p"] = points[point]
    out["n"][:, :3] = np.round(np.clip(normals[point], -1, 1) * 127)
    out["uv"] = np.round(uv[first] * 8192)
    out["w"], out["b"] = shares, bones
    return out, index.ravel(), point


def shifted(off, start):
    """The points that go anywhere for the other shape, counted from `start`, and how far they go."""
    goes = np.flatnonzero(np.linalg.norm(off, axis=1) > 1e-4)
    out = np.zeros(len(goes), dtype=[("point", "<u4"), ("off", "<f4", 3)])
    out["point"], out["off"] = goes + start, off[goes]
    return out


# ---- the movements ---------------------------------------------------------------------------------------------------

def recorded(figure, blob, sliding, middle, name, frames, seconds, loops, speed, movement):
    """Puts a movement into the file and gives what its header says about it."""
    steps = frames if loops else frames - 1                 # one that goes round does not come to its beginning again
    hips, turns, slides = [], [], []
    for frame in range(frames):
        pose, move = movement(frame / steps)
        hips.append(figure.joints[0] + move + middle)
        turns.append(Rotation.from_matrix(np.stack([pose.get(bone, np.eye(3)) for bone in figure.names])).as_quat())
        slide = pose.get("slide", {})
        slides.append([slide.get(bone, np.zeros(3)) for bone in sliding])
    # Two quaternions mean the same turn. It is always the one closer to that of the frame before.
    for before, after in zip(turns, turns[1:]):
        after[(after * before).sum(1) < 0] *= -1
    clip = dict(
        name=name, frames=frames, fps=round(steps / seconds, 4), loops=loops, speed=round(speed, 3),
        at=blob.add(np.array(hips, "<f4")))
    blob.add(np.round(np.array(turns) * 32767).astype("<i2"))
    if np.any(slides):
        clip["slidesAt"] = blob.add(np.array(slides, "<f4"))
    return clip
