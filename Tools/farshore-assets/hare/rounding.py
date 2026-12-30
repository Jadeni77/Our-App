"""How far the skin of the hare that moves goes out until it is as round as the one that sits.

The one that sits is a ball of fur with its legs somewhere in there, and the one that moves is lean. One of them takes over
from the other whenever a hare sits down or gets up, and it would be fat from one picture to the next.
"""
import numpy as np
from mathutils.bvhtree import BVHTree
from scipy import sparse
from scipy.sparse.linalg import spsolve

import mesh

FAR = (0.10, 0.05)          # metres: so far out of itself the skin looks for the ball, and so far in
STIFF = (60, 20, 10, 10)    # how much a point keeps to what those next to it do: at first the whole skin goes out as one
ITSELF = ("head", "ear", "tail", "foot", "toes", "paw")         # is the same in both, or too small to matter


def rounded(lean, pose, move, points, faces):
    """For every point of the lean one how far it goes, as it was modelled. It is held like that, and `points` and `faces` are the ball."""
    turns, _ = lean.held(pose, move)
    begins = lean.posed(pose, move)
    ball = BVHTree.FromPolygons(points.tolist(), faces.tolist())
    across = mesh.across(points, faces)
    across /= np.linalg.norm(across, axis=1, keepdims=True).clip(1e-12)
    stays = lean.weights[:, [name.startswith(ITSELF) for name in lean.names]].sum(1)
    rough = sparse.eye(len(begins)) - mesh.neighbours(lean.faces, len(begins))
    skin = begins
    for stiff in STIFF:
        ways = mesh.normals(skin, lean.faces)
        found = np.array([depth(ball, across, *both) for both in zip(skin, ways)])
        # The inside of a leg would go right through it, to the other side.
        sure = np.isfinite(found) * (1 - stays) * (ways[:, 0] * np.sign(begins[:, 0]) > -0.2)
        wanted = np.nan_to_num(found)[:, None] * ways + skin - begins
        off = spsolve((sparse.diags(sure + 20 * stays) + stiff * rough.T @ rough).tocsc(), sure[:, None] * wanted)
        skin = begins + off
    own = np.einsum("pk,kij->pij", lean.weights, turns)
    return np.linalg.solve(own, (skin - begins)[:, :, None])[:, :, 0]


def followed(near, goes, far):
    """The same for the skin with fewer corners, and that is what the other one does there."""
    triangle, shares, _ = mesh.Surface(near.points, near.faces).closest(far.points)
    return (goes[near.faces[triangle]] * shares[:, :, None]).sum(1)


def depth(ball, across, point, way):
    """How far it is from that point to the skin of the ball, straight out of the lean one. Less than nothing if it sticks out of it."""
    for sign, far in zip((1, -1), FAR):
        _, _, face, distance = ball.ray_cast(point.tolist(), (sign * way).tolist(), far)
        if face is not None and across[face] @ way > 0.3:
            return sign * distance
    return np.nan
