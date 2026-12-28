"""How open every point of the skin is to the light, and the relief that goes with the coat."""
import bpy                          # first: it brings mathutils with it
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from PIL import Image
from scipy.ndimage import gaussian_filter

import glb
import mesh


def openness(animal):
    """How much of the light around it reaches every point: less in folds, in the armpits and inside the ears."""
    points, faces = animal.points, animal.faces
    outwards = mesh.normals(points, faces)
    solid = BVHTree.FromPolygons(points.tolist(), faces[:animal.parts[2][0]].tolist())      # without the eyes
    # The rays spread like the light of an even sky.
    count = 40
    share = (np.arange(count) + 0.5) / count
    turn = np.pi * (3 - 5 ** 0.5) * np.arange(count)
    rays = np.stack([np.sqrt(share) * np.cos(turn), np.sqrt(share) * np.sin(turn), np.sqrt(1 - share)], 1)
    found = np.zeros(len(points))
    for k, (point, out) in enumerate(zip(points, outwards)):
        aside = np.cross(out, [0, 1.0, 0] if abs(out[1]) < 0.9 else [1.0, 0, 0])
        aside /= np.linalg.norm(aside)
        start = Vector(point + out * 0.003)
        closed = 0.0
        for ray in rays[:, 0:1] * aside + rays[:, 1:2] * np.cross(out, aside) + rays[:, 2:3] * out:
            hit, _, _, away = solid.ray_cast(start, Vector(ray), 0.45)
            if hit is not None:
                closed += 1.0 - away / 0.45 * 0.8
        found[k] = 1 - closed / count
    mean = mesh.neighbours(faces, len(points))
    for _ in range(3):
        found = 0.5 * found + 0.5 * (mean @ found)
    return dict(share=found)


def relief(animal, hair, coat, body_file):
    """How far every point leans to the right in the red and upwards in the green, and in the blue how rough it is.

    Strands and ticks come out of the painted heights, the broad forms out of the model's own relief.
    """
    own = modelled(body_file, len(hair.triangle))
    painted = hair.triangle >= 0
    head = animal.weights[:, animal.names == "head"][:, 0] / animal.weights.sum(1)
    head = head[animal.faces[np.where(painted, hair.triangle, 0)]].mean(-1)
    # The model's own is not for antlers, eyes and skull caps.
    has = np.append(~animal.capped, np.zeros(len(animal.faces) - len(animal.capped), bool))
    without = ~painted | ~has[np.where(painted, hair.triangle, 0)]
    share = np.where(without, 0, 1 - 0.65 * np.clip(head, 0, 1)).astype(np.float32)
    share = gaussian_filter(share, 4) * np.where(without, 0.0, 1.0)
    down, right = np.gradient(gaussian_filter(coat.height.astype(np.float32), 0.6))
    x = -right * 0.34 + own[..., 0] * 0.75 * share
    y = down * 0.34 + own[..., 1] * 0.75 * share
    most = np.minimum(1, 0.85 / np.hypot(x, y).clip(1e-6))
    x, y = x * most, y * most
    rough = coat.rough.astype(np.float32)
    return np.stack([(x * 0.5 + 0.5) * 255, (y * 0.5 + 0.5) * 255, rough * 255], -1).clip(0, 255).astype(np.uint8)


def modelled(body_file, size):
    """The relief that came with the model, -1 to 1. Of its pictures it is the blue one."""
    for picture in glb.File(body_file).pictures():
        if np.asarray(picture.resize((64, 64))).mean((0, 1))[2] > 200:
            return np.asarray(picture.resize((size, size), Image.BICUBIC)).astype(np.float32) / 127.5 - 1
    raise ValueError("the model has no relief")
