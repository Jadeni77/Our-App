"""An animal as points and triangles on bones, and how it bends.

All of it is in metres: x to its left, y up, z ahead. A pose is a dictionary: for the name of a bone how that is
turned against the one it hangs on.
"""
import numpy as np


def about_x(degrees):
    """Its head goes down."""
    c, s = np.cos(np.radians(degrees)), np.sin(np.radians(degrees))
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def about_y(degrees):
    """It turns to its left."""
    c, s = np.cos(np.radians(degrees)), np.sin(np.radians(degrees))
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def about_z(degrees):
    """Its left side goes up."""
    c, s = np.cos(np.radians(degrees)), np.sin(np.radians(degrees))
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def from_to(one, other):
    """The shortest turn that brings the one way to the other."""
    one, other = one / np.linalg.norm(one), other / np.linalg.norm(other)
    across, along = np.cross(one, other), one @ other
    k = np.array([[0, -across[2], across[1]], [across[2], 0, -across[0]], [-across[1], across[0], 0]])
    return np.eye(3) + k + k @ k / (1 + along)


def both(**turns):
    """The same for its left side and, mirrored, for its right one."""
    mirror = np.diag([-1, 1, 1])
    return {name + side: turn if side == "L" else mirror @ turn @ mirror
            for name, turn in turns.items() for side in "LR"}


def between(one, other, share):
    """Part of the way from one turn to another."""
    from scipy.spatial.transform import Rotation
    way = Rotation.from_matrix(one.T @ other).as_rotvec()
    return one @ Rotation.from_rotvec(way * share).as_matrix()


class Boned:
    """`bones` has the name of every bone and what it hangs on, those higher up first. `joints` is where each begins."""

    def __init__(self, points, faces, uv, weights, bones, joints):
        self.points, self.faces, self.uv, self.weights = points, faces, uv, weights
        self.names = list(bones)
        self.number = {name: k for k, name in enumerate(self.names)}
        self.parents = np.array([-1 if above is None else self.number[above] for above in bones.values()])
        self.joints = np.asarray(joints, float)
        self.above = bones

    def held(self, pose, move=(0, 0, 0)):
        """How every bone is turned in the world, and where it begins."""
        turns, places = [], []
        for k, above in enumerate(self.parents):
            own = pose.get(self.names[k], np.eye(3))
            if above < 0:
                turns.append(own)
                places.append(self.joints[k] + np.asarray(move, float))
            else:
                turns.append(turns[above] @ own)
                places.append(places[above] + turns[above] @ (self.joints[k] - self.joints[above]))
        return np.array(turns), np.array(places)

    def posed(self, pose, move=(0, 0, 0)):
        turns, places = self.held(pose, move)
        out = np.zeros_like(self.points)
        for k in range(len(self.names)):
            some = self.weights[:, k] > 1e-4
            out[some] += self.weights[some, k][:, None] * ((self.points[some] - self.joints[k]) @ turns[k].T + places[k])
        return out

    def straight(self, pose, move=(0, 0, 0)):
        """The same animal, and that is how it is when nothing is bent."""
        joints = self.held(pose, move)[1]
        return type(self)(self.posed(pose, move), self.faces, self.uv, self.weights, self.above, joints)

    def local(self, name, turn, turns):
        """What a bone has to be turned by itself, to be turned like that in the world."""
        return turns[self.parents[self.number[name]]].T @ turn
