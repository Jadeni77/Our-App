"""The finished animal and how it bends: skin, bones, and where both are in a pose.

A pose is a dictionary: for every bone that is turned a 3 x 3 matrix, its turn within its parent. The entry "slide", if
there is one, holds for some bones how far their joint moves within the parent. With it goes how far the hips move.
"""
import numpy as np

import mesh

FORE = ("scapula", "humerus", "radius", "fore", "forepastern", "forehoof")
HIND = ("femur", "tibia", "hind", "hindpastern", "hindhoof")
CIRCLE = 2 * np.pi
rad = np.radians


def rx(angle):
    """A turn about the axis that runs across the body. Positive: the lower end of a bone that hangs swings forwards."""
    c, s = np.cos(-angle), np.sin(-angle)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def ry(angle):
    c, s = np.cos(angle), np.sin(angle)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rz(angle):
    c, s = np.cos(angle), np.sin(angle)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


class Figure:
    def __init__(self, animal):
        self.points, self.faces, self.uv = animal.points, animal.faces, animal.uv[animal.corners]
        self.names, self.parents = animal.names.tolist(), animal.parents
        self.joints, self.ends, self.parts = animal.joints, animal.ends, animal.parts
        self.number = {name: k for k, name in enumerate(self.names)}
        self.weights = self._evened(animal.weights / animal.weights.sum(1, keepdims=True))
        # The foremost point of the head.
        head = self.weights[:, self.number["head"]] > 0.5
        self.nose = self.points[np.where(head, self.points[:, 2], -9).argmax()]

    def _evened(self, weights):
        """The weights of the skin run into each other a little more, and four bones at most hold a point."""
        mean = mesh.neighbours(self.faces, len(self.points))
        stiff = np.ones(len(self.points), bool)             # antlers and eyes
        stiff[self.faces[:self.parts[0][1]]] = False
        kept = weights[stiff]
        for _ in range(4):
            weights = 0.5 * weights + 0.5 * (mean @ weights)
            weights[stiff] = kept
        four = np.argsort(-weights, 1)[:, :4]
        strongest = np.zeros_like(weights)
        np.put_along_axis(strongest, four, np.take_along_axis(weights, four, 1), 1)
        return strongest / strongest.sum(1, keepdims=True)

    def leg(self, bones, side):
        """The joints of a leg at rest, from the top down, and last the tip of its hoof."""
        numbers = [self.number[bone + side] for bone in bones]
        return np.array([*self.joints[numbers], self.ends[numbers[-1]]])

    def bent(self, turns, move):
        """Where every joint is in a pose, and how every bone is turned."""
        slides = turns.get("slide", {})
        places, turned = np.zeros((len(self.names), 3)), np.zeros((len(self.names), 3, 3))
        for k, (name, parent) in enumerate(zip(self.names, self.parents)):
            turn = turns.get(name, np.eye(3))
            if parent < 0:
                places[k], turned[k] = self.joints[k] + move, turn
                continue
            offset = self.joints[k] - self.joints[parent] + slides.get(name, 0)
            places[k], turned[k] = places[parent] + turned[parent] @ offset, turned[parent] @ turn
        return places, turned

    def skin(self, places, turned, some=slice(None)):
        """Where the points of the skin are then, or some of them."""
        points, weights = self.points[some], self.weights[some]
        moved = np.zeros_like(points)
        for k in range(len(self.names)):
            held = weights[:, k] > 0
            moved[held] += weights[held, k:k + 1] * ((points[held] - self.joints[k]) @ turned[k].T + places[k])
        return moved


class Leg:
    """A leg on a trunk in some pose. It has an angle for each of its bones, and one more by which it leans aside."""

    def __init__(self, figure, bones, side, places, turned):
        self.bones, self.names = bones, [bone + side for bone in bones]
        rest = figure.leg(bones, side)
        self.parts = np.diff(rest, axis=0)
        above = figure.parents[figure.number[self.names[0]]]
        self.trunk = turned[above]
        self.top = places[above] + turned[above] @ (rest[0] - figure.joints[above])

    def chain(self, x):
        """How every bone is turned with these angles, and where its joints and the tip of the hoof are."""
        lean = rz(x[-1])
        turned, places = [], [self.top]
        for angle, part in zip(x, self.parts):
            turned.append(lean @ rx(angle))
            places.append(places[-1] + turned[-1] @ part)
        return turned, places

    def turns(self, x):
        """The same as a pose has it, every bone within its parent."""
        turned, _ = self.chain(x)
        return {name: above.T @ own for name, above, own in zip(self.names, [self.trunk, *turned], turned)}
