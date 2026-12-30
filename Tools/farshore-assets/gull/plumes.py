"""The feathers of the gull with open wings, as thin shapes with an edge of their own.

In the model a feather is a card, bent as a feather is, with one of four pictures on it. Where a picture is see-through
there is no feather. Many cards that are see-through one behind the other take long to draw, so the edge is looked for
in the picture, and what is outside of it goes.
"""
import numpy as np

import mesh

STEPS = 100
KINDS = 4                       # as many pictures of feathers are side by side in the model's


def outline(alpha, kind):
    """From where to where there is feather, at every hundredth of its length: from side to side, as shares of the
    picture. Also where its vane begins, and where it ends."""
    tall, wide = alpha.shape
    left, right = kind * wide // KINDS, (kind + 1) * wide // KINDS
    edges = np.full((STEPS + 1, 2), np.nan)
    for step in range(STEPS + 1):
        there = np.flatnonzero(alpha[min(step * tall // STEPS, tall - 1), left:right])
        if not len(there):
            continue
        # The widest stretch without a gap. A line at the side of the picture is no feather, and a barb that has come
        # loose is left out.
        widest = max(np.split(there, np.flatnonzero(np.diff(there) > 3) + 1), key=len)
        if len(widest) > 2 and not (widest[0] < 3 and len(widest) < 12):
            edges[step] = (left + widest[0]) / wide, (left + widest[-1] + 1) / wide
    across = edges[:, 1] - edges[:, 0]
    vane, end = np.flatnonzero(across > 0.45 * np.nanmax(across))[0], STEPS // 2
    # It ends where what is there does not go on from what was there before.
    while (end < STEPS and np.isfinite(across[end + 1]) and edges[end + 1, 0] < edges[end, 1]
           and edges[end + 1, 1] > edges[end, 0] and across[end + 1] < across[end] * 1.15):
        end += 1
    return edges, vane / STEPS, end / STEPS


class Plume:
    """One feather: its card, and where on that it is."""

    def __init__(self, points, faces, uv, outlines):
        self.points, self.faces = points, faces
        self.edges, self.vane, end = outlines[int(uv[:, 0].mean() * KINDS)]
        self.end = min(end, uv[:, 1].max() - 0.004)
        self.vane = max(self.vane, uv[:, 1].min() + 0.004)
        a, b, c = (uv[faces[:, k]] for k in range(3))
        self.first, self.inverse = a, np.linalg.inv(np.stack([b - a, c - a], 2))
        start = uv[:, 1].min()
        self.root = self.at(np.nanmean(self.edge(max(0.06, start))), max(0.02, start))
        self.tip = self.at(np.nanmean(self.edge(self.end)), self.end)

    def edge(self, v):
        """From where to where it is, so far down the picture."""
        exact = min(max(v, 0), 1) * STEPS
        step = min(int(exact), STEPS - 1)
        mixed = self.edges[step] * (1 - (exact - step)) + self.edges[step + 1] * (exact - step)
        return mixed if np.isfinite(mixed).all() else self.edges[step]

    def at(self, u, v):
        """Where in space a place of the picture is."""
        two = np.einsum("nij,nj->ni", self.inverse, np.array([u, v]) - self.first)
        shares = np.c_[1 - two.sum(1), two]
        best = np.argmax(shares.min(1))
        share = np.clip(shares[best], 0, 1)
        return (share / share.sum()) @ self.points[self.faces[best]]

    def rows(self, cuts):
        """Its left edge, its rib and its right edge, at each of the cuts: those go from 0, where its vane begins, to 1,
        its tip."""
        found = []
        for v in self.vane + (self.end - self.vane) * np.asarray(cuts):
            left, right = self.edge(v)
            found.append([self.at(u, v) for u in (left, (left + right) / 2, right)])
        return np.array(found)


def plumes(points, faces, uv, alpha):
    outlines = [outline(alpha > 110, kind) for kind in range(KINDS)]
    pieces = mesh.labels(faces, len(points))
    found = []
    for piece in np.unique(pieces):
        some = np.flatnonzero(pieces == piece)
        place = np.full(len(points), -1)
        place[some] = np.arange(len(some))
        found.append(Plume(points[some], place[faces[pieces[faces[:, 0]] == piece]], uv[some], outlines))
    return found, outlines
