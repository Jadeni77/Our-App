"""A bird on its bones: see `../deer/bones.py`. It can put its feet where they are to be."""
import numpy as np

from bones import Boned, about_x, about_y, about_z, between, both, from_to
from mesh import smooth


class Bird(Boned):
    def step(self, pose, side, foot, tilt=0.0, move=(0, 0, 0)):
        """Bends a leg so that its foot is there, its heel to the back, and turns the foot by `tilt` degrees: its toes
        go down. The pose has to be complete but for that."""
        leg, heel, toes = (self.number[name + side] for name in ("leg", "heel", "toes"))
        turns, places = self.held({k: v for k, v in pose.items() if k not in ("leg" + side, "heel" + side, "toes" + side)}, move)
        upper, lower = self.joints[heel] - self.joints[leg], self.joints[toes] - self.joints[heel]
        long, short = np.linalg.norm(upper), np.linalg.norm(lower)
        way = np.asarray(foot, float) - places[leg]
        away = np.clip(np.linalg.norm(way), abs(long - short) + 1e-4, long + short - 1e-4)
        way = way / np.linalg.norm(way)
        back = np.array([0, 0, -1.0])
        back = back - (back @ way) * way
        back /= np.linalg.norm(back)
        along = (long ** 2 - short ** 2 + away ** 2) / (2 * away)
        joint = places[leg] + along * way + np.sqrt(max(long ** 2 - along ** 2, 0)) * back
        above = turns[self.parents[leg]]
        one = from_to(above @ upper, joint - places[leg]) @ above
        two = from_to(one @ lower, places[leg] + away * way - joint) @ one
        pose["leg" + side], pose["heel" + side] = above.T @ one, one.T @ two
        pose["toes" + side] = two.T @ about_x(tilt)
        return pose


__all__ = ["Bird", "about_x", "about_y", "about_z", "between", "both", "from_to", "smooth"]
