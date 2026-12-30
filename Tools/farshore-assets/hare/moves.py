"""How a hare sits, nibbles, listens, hops, runs, lies low and falls. All metres are those of the scan.

Every movement is a function of how far through it is, from 0 to 1. It gives the pose, and how far the hips are moved.
Everything is made up from what hares do in films and in life. No recording is in it.
"""
import numpy as np
from scipy.interpolate import CubicSpline

from bones import about_x, about_y, about_z, between, from_to
from mesh import smooth


def set_(hare, turns):
    """The pose of an animal whose bones are turned like that in the world. Those that are not named go along."""
    own, pose = {}, {}
    for name, above in hare.above.items():
        before = np.eye(3) if above is None else own[above]
        own[name] = turns.get(name, before)
        pose[name] = before.T @ own[name]
    return pose


def spine(hips=0, loin=0, chest=0, neck=0, head=0, look=0, lean=0):
    """Degrees that each part of it is turned by, its front end down. `look`: how far its head is turned to its left."""
    return dict(hips=about_z(lean) @ about_x(hips), loin=about_z(lean) @ about_x(loin), chest=about_z(lean) @ about_x(chest),
                neck=about_y(0.4 * look) @ about_x(neck), head=about_y(look) @ about_x(head))


def bent(hare, turns, move, bones, end, ahead, out):
    """Turns two bones so that the second one ends at `end`. The joint between them bends one way only, like a hinge. `ahead`: 1 for
    a knee, which is in front of a leg that stands, and below one that is stretched out behind. -1 for an elbow. `out`: to the side."""
    upper, lower, after = bones
    pose = set_(hare, turns)
    root = hare.held(pose, move)[1][hare.number[upper]]
    one, two = (hare.joints[hare.number[b]] - hare.joints[hare.number[a]] for a, b in ((upper, lower), (lower, after)))
    long, short = np.linalg.norm(one), np.linalg.norm(two)
    line = np.asarray(end, float) - root
    away = np.clip(np.linalg.norm(line), abs(long - short) + 1e-4, (long + short) * 0.998)
    line /= np.linalg.norm(line)
    side = np.array((out, ahead * line[2], -ahead * line[1]))
    side -= (side @ line) * line
    side /= np.linalg.norm(side)
    along = (long ** 2 - short ** 2 + away ** 2) / (2 * away)
    at = root + along * line + np.sqrt(max(long ** 2 - along ** 2, 0)) * side
    above = turns[hare.above[upper]]
    turns[upper] = from_to(above @ one, at - root) @ above
    turns[lower] = from_to(turns[upper] @ two, root + away * line - at) @ turns[upper]
    return root + away * line


def way(pitch, out=0.0):
    """Level and ahead at 0, straight down at 90 degrees, back at 180; `out` of it to the side."""
    a = np.radians(pitch)
    return np.array((out, -np.sin(a), np.cos(a))) / np.sqrt(1 + out * out)


def pointing(hare, turns, bone, end, where):
    rest = np.asarray(end) - hare.joints[hare.number[bone]]
    above = turns[hare.above[bone]]
    turns[bone] = from_to(above @ rest, where) @ above


def standing(hare, turns, move, hind, fore, ears, ends, tail=0, apart=1.0):
    """The whole of it. For each side `hind`: where the ball of the foot is, and how the foot and the toes point, in degrees as in
    `way`. `fore`: where the end of the paw is, how the paw points and how far its shoulder blade is swung ahead. `ears`: the ways they point.
    `apart`: 1 when its knees and elbows are out to the sides as far as in life, and 0 when they are not at all."""
    turns = dict(turns)
    move = np.asarray(move, float)
    for side, sign in (("L", 1), ("R", -1)):
        ball, foot, toes = hind[side]
        ball = np.array(ball, float) * (sign, 1, 1)
        long = np.linalg.norm(hare.joints[hare.number["toes" + side]] - hare.joints[hare.number["foot" + side]])
        spread = 0.16 * sign
        bent(hare, turns, move, ("thigh" + side, "shin" + side, "foot" + side), ball - way(foot, spread) * long, 1, 0.45 * apart * sign)
        pointing(hare, turns, "foot" + side, hare.joints[hare.number["toes" + side]], way(foot, spread))
        pointing(hare, turns, "toes" + side, ends["toes" + side], way(toes, spread))
        end, paw, swing = fore[side]
        long = np.linalg.norm(ends["paw" + side] - hare.joints[hare.number["paw" + side]])
        turns["blade" + side] = about_x(-swing) @ turns["chest"]
        bent(hare, turns, move, ("arm" + side, "fore" + side, "paw" + side), np.array(end, float) * (sign, 1, 1) - way(paw) * long, -1, 0.25 * apart * sign)
        pointing(hare, turns, "paw" + side, ends["paw" + side], way(paw))
        ear = ears[side] if isinstance(ears, dict) else ears
        pointing(hare, turns, "ear" + side, ends["ear" + side], np.array(ear, float) * (sign, 1, 1) / np.linalg.norm(ear))
    turns["tail"] = about_x(tail) @ turns["hips"]
    return set_(hare, turns), move


def both(place):
    return dict(L=place, R=place)


# ---- The one that sits ----------------------------------------------------------------------------------------------

EARS = np.array((0.5, 1, -0.5))


def twitch(p, start, long):
    """Once, from 0 to 1 and back."""
    return np.sin(np.pi * np.clip((p - start) / long, 0, 1)) ** 2


def turned_ear(way, ahead, out=0.0):
    """An ear that is turned to what is in front of it, by that much."""
    return np.asarray(way, float) + (out, 0, ahead)


def seated(hare, ends, turns, move=(0, 0, 0), ears=EARS):
    """All four feet stay where they are in the scan."""
    return standing(hare, turns, move, both(((0.087, 0.016, 0.012), 12, 6)), both((ends["pawL"], 29, 0)), ears, ends)


def sit(hare, ends, p):
    """It breathes, and one ear after the other turns."""
    breath = np.sin(6 * np.pi * p)
    ears = dict(L=turned_ear(EARS, 0.7 * twitch(p, 0.18, 0.12) - 0.4 * twitch(p, 0.62, 0.2)), R=turned_ear(EARS, 0.8 * twitch(p, 0.40, 0.14)))
    return seated(hare, ends, spine(chest=0.6 * breath, neck=-0.6 * breath, head=2 * twitch(p, 0.7, 0.2), look=9 * np.sin(2 * np.pi * p) ** 3), (0, 0.0012 * breath, 0), ears)


# ---- The one that moves ---------------------------------------------------------------------------------------------

UP, BACK = np.array((0.30, 1, -0.25)), np.array((0.24, 0.42, -1))


def crouch(hare, ends, turns=None, move=(0, -0.037, 0.011), ears=EARS - (0, 0, 0.08)):
    """As near to the one that sits as this one comes: here one of them takes over from the other."""
    return standing(hare, turns or spine(-34, 3, 22, -39, -6), move, both(((0.082, 0.016, 0.020), 12, 6)), both(((0.033, 0.005, 0.161), 30, 0)), ears, ends, tail=-67)


def up(hare, ends, p):
    """On its haunches, its forefeet off the ground. It listens, first to one side and then to the other."""
    breath, look = np.sin(6 * np.pi * p), 24 * np.sin(2 * np.pi * p) ** 3
    ears = dict(L=turned_ear(UP, 0.5 * twitch(p, 0.1, 0.2)), R=turned_ear(UP, 0.6 * twitch(p, 0.55, 0.2)))
    return standing(hare, spine(-64, -72, -78 + 0.5 * breath, -46, -4, look), (0, -0.060, -0.030), both(((0.080, 0.016, -0.010), 10, 6)),
                    both(((0.030, 0.190 + 0.001 * breath, -0.007), 112, -30)), ears, ends, tail=-20)


def nibble(hare, ends, p):
    """Its nose in the grass, and small quick bites."""
    bite = np.sin(2 * np.pi * 9 * p)
    return crouch(hare, ends, spine(-26, 14, 38, 62, 50 + 1.6 * bite, 7 * np.sin(2 * np.pi * p)), (0, -0.024, 0.010), both(turned_ear(EARS, -0.35)))


def flat(hare, ends, p):
    """Pressed to the ground, with its ears on its back."""
    breath = np.sin(8 * np.pi * p)
    return standing(hare, spine(-6, 8, 16, 34, 2), (0, -0.122 + 0.0012 * breath, 0.0), both(((0.088, 0.016, -0.020), 8, 4)), both(((0.040, 0.007, 0.157), 8, 4)),
                    (0.16, 0.06, -1), ends, tail=-40)


class Round:
    """What goes on and on: how far through, and what each number is then. It goes through all of them without a corner."""
    def __init__(self, **rows):
        self.lines = {}
        for name, row in rows.items():
            at, values = np.array([k for k, _ in row], float), np.array([v for _, v in row], float)
            self.lines[name] = CubicSpline(np.r_[at, at[0] + 1], np.concatenate([values, values[:1]]), bc_type="periodic")

    def __getattr__(self, name):
        return self.lines[name]


# A hare runs in leaps: both hind feet push at once, it flies stretched out, its forefeet touch the ground one after the other, it
# flies once more with its legs drawn in, and its hind feet come down in front of where its forefeet were.
# Trunk: hips, loin, chest, neck and head in degrees. Hind: how high the ball of the foot is, how far ahead, and how the foot and the
# toes point. Fore: how high the end of the paw is, how far ahead, how the paw points, and how far the shoulder blade is swung.
# A foot that is down goes back as fast as the ground does: by all of RUN_METRES in one round.
RUN_SECONDS, RUN_METRES = 0.29, 2.75
RUN = Round(
    trunk=((0.00, (-24, -4, 14, 2, 4)), (0.08, (-22, -16, -10, -4, 6)), (0.17, (-16, -20, -21, -12, 8)), (0.31, (4, -5, -11, -8, 5)), (0.45, (15, 8, 6, -8, 0)),
           (0.57, (13, 12, 17, -4, -4)), (0.70, (0, 14, 28, 6, 0)), (0.85, (-24, 8, 32, 10, 2))),
    high=((0.00, 0.012), (0.08, 0.004), (0.17, 0.030), (0.31, 0.056), (0.45, 0.036), (0.57, 0.016), (0.70, 0.030), (0.85, 0.046)),
    hind=((0.00, (0.014, 0.125, 26, 6)), (0.07, (0.014, -0.068, 40, 8)), (0.145, (0.019, -0.274, 72, 18)), (0.27, (0.160, -0.410, 148, 158)), (0.42, (0.185, -0.350, 140, 140)),
          (0.55, (0.088, -0.262, 132, 128)), (0.67, (0.072, -0.120, 138, 126)), (0.76, (0.066, 0.030, 88, 66)), (0.86, (0.050, 0.158, 40, 18)), (0.95, (0.022, 0.186, 28, 8))),
    fore=((0.00, (0.075, 0.089, 118, -20)), (0.12, (0.120, 0.201, 95, 4)), (0.23, (0.160, 0.286, 62, 16)), (0.34, (0.160, 0.390, 24, 36)), (0.435, (0.036, 0.360, 30, 28)),
          (0.475, (0.005, 0.265, 42, 20)), (0.53, (0.005, 0.114, 68, -2)), (0.585, (0.005, -0.037, 108, -22)), (0.70, (0.066, -0.126, 155, -32)), (0.85, (0.077, -0.026, 142, -30))))


def run(hare, ends, p):
    hind = {side: ((0.066 + (0.012 if RUN.hind(q)[1] > 0 else 0.0), *RUN.hind(q)[:2]), *RUN.hind(q)[2:]) for side, q in (("L", p), ("R", p + 0.025))}
    fore = {side: ((0.030, *RUN.fore(q)[:2]), *RUN.fore(q)[2:]) for side, q in (("L", p + 0.035), ("R", p - 0.055))}
    flap = 0.10 * np.sin(2 * np.pi * p)
    return standing(hare, spine(*RUN.trunk(p)), (0, float(RUN.high(p)), 0), hind, fore, BACK + (0, flap, 0), ends, tail=25)


# At ease it goes in the same way, but its forefeet go ahead while its hind feet stand, and those come after them in one jump.
HOP_SECONDS, HOP_METRES = 0.56, 0.42
HOP = Round(
    trunk=((0.00, (-26, 6, 24, 0, 0)), (0.18, (-22, -2, 8, -4, 2)), (0.36, (-12, -4, 0, -4, 3)), (0.52, (0, 6, 10, -2, 0)), (0.68, (4, 14, 22, 0, -2)), (0.84, (-14, 12, 28, 2, -1))),
    high=((0.00, -0.020), (0.18, -0.012), (0.36, -0.004), (0.52, 0.010), (0.68, 0.016), (0.84, 0.000)),
    hind=((0.00, (0.014, 0.075, 14, 6)), (0.18, (0.014, -0.001, 18, 7)), (0.36, (0.014, -0.076, 30, 8)), (0.52, (0.022, -0.143, 60, 18)), (0.68, (0.070, -0.080, 52, 40)), (0.84, (0.050, 0.040, 24, 14)),
          (0.94, (0.020, 0.096, 14, 6))),
    fore=((0.04, (0.028, 0.050, 84, -4)), (0.12, (0.030, 0.120, 76, 6)), (0.25, (0.024, 0.235, 46, 16)), (0.38, (0.005, 0.254, 30, 14)), (0.50, (0.005, 0.204, 32, 8)),
          (0.62, (0.005, 0.153, 37, 0)), (0.76, (0.005, 0.094, 47, -9)), (0.90, (0.005, 0.036, 66, -16)), (0.96, (0.016, 0.026, 78, -14))))


def hop(hare, ends, p):
    hind = {side: ((0.080, *HOP.hind(p)[:2]), *HOP.hind(p)[2:]) for side in "LR"}
    fore = {side: ((0.032, *HOP.fore(q)[:2]), *HOP.fore(q)[2:]) for side, q in (("L", p + 0.03), ("R", p - 0.05))}
    return standing(hare, spine(*HOP.trunk(p)), (0, float(HOP.high(p)), 0), hind, fore, EARS + (0, 0.05 * np.sin(2 * np.pi * p), 0), ends, tail=-30)


def fall(hare, ends, p):
    """Out of its leap on to its left side. That is how it stays: the last of it goes on for as long as it lies there."""
    down, up = smooth(0.0, 0.6, p), np.sin(np.pi * np.clip(p / 0.6, 0, 1))
    pose, move = standing(hare, spine(-10 + 6 * down, 2, 6 - 6 * down, -4 + 12 * down, 4 + 8 * down), (0, 0, 0),
                          both(((0.056 - 0.02 * down, 0.080 - 0.02 * down, -0.23 - 0.06 * down), 90 + 45 * down, 60 + 60 * down)),
                          dict(L=((0.034 - 0.01 * down, 0.005, 0.138 + 0.05 * down), 80, 0), R=((0.034, 0.005 - 0.02 * down, 0.138), 80, 0)), BACK, ends, apart=1 - down)
    # All of it is turned about its length, and comes to lie on its ribs.
    pose = dict(pose, hips=about_z(-86 * down) @ pose["hips"])
    return pose, np.array((0, (0.070 - hare.joints[0][1]) * down + 0.10 * up, 0))


def held(hare, ends, p):
    """Across somebody's two hands. Its head and its legs hang down. The middle of its body is where it was as it lay there after `fall`: that is what they have hold of."""
    pose, move = standing(hare, spine(-20, 14, 44, 52, 58), (0, 0, 0), both(((0.050, 0.000, -0.215), 110, 100)), both(((0.034, -0.045, 0.078), 92, 60)), (0.3, -1, -0.1), ends)
    return pose, move + (-0.032, -0.133, 0)