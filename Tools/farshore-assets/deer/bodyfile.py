"""The `.body` file, as the game reads its people: skin near and far, bones, and every movement frame by frame.

`Figure.swift` in the game is the other side of this.
"""
import json
from functools import partial

import bpy
import numpy as np
from scipy.spatial.transform import Rotation

import mesh
import paces
import poses
from figure import Figure

SLIDING = ("neck1", "neck2", "neck3", "head")       # the bones whose joints move while it grazes
MIDDLE = (0, 0, 0.244)      # so far forward its place in the game is halfway between its fore and hind hooves: it turns there
VERTEX = [("p", "<f4", 3), ("n", "i1", 4), ("uv", "<i2", 2), ("w", "u1", 4), ("b", "u1", 4)]


class Blob(bytearray):
    def add(self, values):
        """Puts numbers at the end, at a place that can be divided by four. Says where that is."""
        self += b"\0" * (-len(self) % 4)
        at = len(self)
        self += values.tobytes()
        return at


def body(animal, strides, rest):
    """The bytes of the file."""
    figure, blob = Figure(animal), Blob()
    vertices, indices, parts = [], [], []
    for name, skin in zip(("near", "far"), skins(figure)):
        own, index = packed(*skin)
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
    clips = [recorded(figure, blob, *movement) for movement in movements(figure, strides, rest)]
    offsets = figure.joints - np.where(figure.parents[:, None] < 0, 0, figure.joints[figure.parents])
    head = dict(
        bones=[
            dict(name=name, parent=parent, offset=[round(x, 6) for x in offset])
            for name, parent, offset in zip(figure.names, figure.parents.tolist(), offsets.tolist())],
        vertices=len(vertices), indices=len(indices), indicesAt=indices_at, inverseAt=inverse_at,
        lids=0, lidsAt=indices_at,                          # its eyes do not close
        parts=parts, clips=clips,
        slides=[figure.number[bone] for bone in SLIDING], height=float(figure.points[:, 1].max()))
    head = json.dumps(head, separators=(",", ":")).encode()
    head += b" " * (-len(head) % 4)
    return b"FSB1" + len(head).to_bytes(4, "little") + head + blob


# ---- the skin --------------------------------------------------------------------------------------------------------

def skins(figure):
    """The skin to be seen from near and the one from far away: points, faces, uv of every corner, and weights."""
    def part(first, count):
        needed, faces = mesh.used(figure.faces[first:first + count])
        return figure.points[needed], faces, figure.uv[first:first + count], figure.weights[needed]

    skin, antlers, eyes = (part(first, count) for first, count in figure.parts)
    antlers = [antlers] if len(antlers[1]) else []
    bpy.ops.wm.read_factory_settings(use_empty=True)
    near = joined([skin, *antlers, lighter(*eyes, 0.36)])
    far = joined([lighter(*skin, 0.20), *(lighter(*both, 0.36) for both in antlers), lighter(*eyes, 0.08)])
    return near, far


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
    """The points as the file has them, and the triangles counted in those. Along the seams of the picture one point is
    there more than once, for every place in the picture that it has."""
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
    return out, index.ravel()


# ---- the movements ---------------------------------------------------------------------------------------------------

def movements(figure, strides, rest):
    """Name, number of frames, seconds, whether it goes round and round, metres in a second, and what it is."""
    yield "stand", 96, 8.0, True, 0, partial(poses.stand, figure)
    yield "alert", 50, 5.0, True, 0, partial(poses.alert, figure)
    yield "graze", 90, 6.0, True, 0, poses.grazing(figure)
    yield "walk", 32, paces.SECONDS, True, paces.STRIDE / paces.SECONDS, paces.pace(figure, "walk", strides)
    for name, frames in (("trot", 24), ("canter", 24), ("flight", 28)):
        fast = paces.FAST[name]
        yield name, frames, fast.seconds, True, fast.stride / fast.seconds, paces.pace(figure, name, strides)
    yield "fall", 52, poses.FALL_SECONDS, False, 0, poses.falling(figure, rest.values)


def recorded(figure, blob, name, frames, seconds, loops, speed, movement):
    """Puts a movement into the file and gives what its header says about it."""
    steps = frames if loops else frames - 1                 # one that goes round does not come to its beginning again
    hips, turns, slides = [], [], []
    for frame in range(frames):
        pose, move = movement(frame / steps)
        hips.append(figure.joints[0] + move + MIDDLE)
        turns.append(Rotation.from_matrix(np.stack([pose.get(bone, np.eye(3)) for bone in figure.names])).as_quat())
        slide = pose.get("slide", {})
        slides.append([slide.get(bone, np.zeros(3)) for bone in SLIDING])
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
