"""How a deer walks, trots, canters and flees.

Every angle of a leg is a smooth curve that comes round with the stride. The curves follow what was read off the plates,
and a hoof that stands stays where it is. Trunk, neck, head, tail and ears go on top of that, and the legs are corrected
so that what the trunk does never moves the hooves. Moments are shares of a stride, 0 to 1.
"""
from typing import Callable, NamedTuple

import numpy as np
from scipy.optimize import least_squares

from figure import CIRCLE, FORE, HIND, Figure, Leg, rad, rx, ry, rz
from plates import FALLOW_DEER, GOAT, VIRGINIA_DEER, Plate

WAVES = 5                           # a curve is a sum of this many waves


# ---- the walk, from the goat -----------------------------------------------------------------------------------------

STRIDE, SECONDS = 1.06, 0.98        # metres and seconds from one footfall of a leg to its next
STANDS = 0.66                       # for how much of that a hoof is on the ground
FORE_LANDS, HIND_LANDS = 13.5 / 26, 7.8 / 26


def fore_rise(t):
    """How far the shoulders go up and down."""
    return -0.012 + 0.008 * np.cos(4 * np.pi * (t - (FORE_LANDS + STANDS / 2)))


def hind_rise(t):
    """How far the hips go up and down."""
    return -0.014 + 0.009 * np.cos(4 * np.pi * (t - (HIND_LANDS + STANDS / 2)))


def walking(t):
    """What the trunk does in the walk."""
    fore, hind = fore_rise(t), hind_rise(t)
    pitch = np.arctan2(fore - hind, 0.63)
    yaw = rad(3.0) * np.cos(CIRCLE * (t - HIND_LANDS - 0.02))
    roll = rad(2.2) * np.sin(CIRCLE * (t - HIND_LANDS - STANDS / 2 + 0.25))
    nod = rad(3.5) * np.cos(2 * CIRCLE * (t - FORE_LANDS - 0.12))
    turns = dict(
        hips=ry(yaw) @ rz(roll) @ rx(pitch),
        loin=ry(-yaw * 0.5) @ rz(-roll * 0.5),
        back=ry(-yaw * 0.7) @ rz(-roll * 0.5),
        chest=ry(-yaw * 0.4) @ rz(-roll * 0.3),
        neck1=ry(yaw * 0.3) @ rx(rad(-14) + nod * 0.6),
        neck2=rx(rad(-6) + nod * 0.5),
        neck3=rx(rad(2) - nod * 0.3),
        head=rx(rad(12) - nod * 0.8),
        tail1=rz(rad(6) * np.sin(CIRCLE * t)) @ rx(rad(66)),
        tail2=rx(rad(14)),
        earL=ry(rad(8) * np.sin(CIRCLE * t * 2)),
        earR=ry(rad(8) * np.sin(CIRCLE * t * 2 + 0.6)))
    return turns, np.array([0, hind, 0])


def seen_walking(kind):
    """The joints of the goat's legs and the moments they belong to. The far leg is half a stride after the near one."""
    near, far = GOAT["near_" + kind], GOAT["far_" + kind]
    return [(k / 26, near[k]) for k in range(16) if near[k]] + [((k + 13) / 26, far[k]) for k in range(16) if far[k]]


# ---- the fast paces --------------------------------------------------------------------------------------------------

class Fast(NamedTuple):
    plate: Plate
    stride: float
    seconds: float
    lands: dict                     # when each hoof comes down
    stands: dict                    # and for how much of the stride it is on the ground
    rise: Callable                  # how far the hips go up and down, in metres
    pitch: Callable                 # how far the whole trunk leans back
    flex: Callable                  # how far the loin is bent
    low: float                      # how far the neck is let down, in degrees
    tail: tuple                     # the angles of its two bones, in degrees
    wag: float                      # and how far it swings to either side
    ears: float
    stiff: float                    # how much a curve that is not smooth costs


FAST = dict(
    # The fallow buck.
    trot=Fast(
        plate=FALLOW_DEER, stride=2.3, seconds=0.64,
        lands=dict(near_fore=0.0, far_hind=0.02, far_fore=0.5, near_hind=0.52),
        stands=dict(near_fore=0.37, far_fore=0.37, far_hind=0.355, near_hind=0.355),
        rise=lambda t: 0.002 + 0.020 * np.cos(2 * CIRCLE * (t - 0.435)),
        pitch=lambda t: rad(0.8) * np.cos(2 * CIRCLE * (t - 0.2)),
        flex=lambda t: 0.0,
        low=8, tail=(10, 10), wag=5, ears=0, stiff=0.30),
    # The Virginia deer as it was photographed.
    canter=Fast(
        plate=VIRGINIA_DEER, stride=2.6, seconds=0.56,
        lands=dict(near_hind=0.0, far_hind=2.5 / 13.6, far_fore=5.5 / 13.6, near_fore=7.8 / 13.6),
        stands=dict(near_hind=2.9 / 13.6, far_hind=2.9 / 13.6, far_fore=4.4 / 13.6, near_fore=4.6 / 13.6),
        rise=lambda t: 0.012 + 0.030 * np.cos(CIRCLE * (t - 0.52)),
        pitch=lambda t: rad(-3 - 6.5 * np.cos(CIRCLE * (t - 8.8 / 13.6))),
        flex=lambda t: rad(6) * np.cos(CIRCLE * t),
        low=20, tail=(-25, 8), wag=6, ears=-14, stiff=0.28),
    # The same steps with a long leap in them.
    flight=Fast(
        plate=VIRGINIA_DEER, stride=5.6, seconds=0.66,
        lands=dict(near_hind=0.0, far_hind=0.045, far_fore=0.61, near_fore=0.69),
        stands=dict(near_hind=0.150, far_hind=0.150, far_fore=0.165, near_fore=0.165),
        rise=lambda t: 0.055 + 0.095 * np.cos(CIRCLE * (t - 0.40)),
        pitch=lambda t: rad(-1 + 8.5 * np.cos(CIRCLE * (t - 0.17))),
        flex=lambda t: rad(10) * np.cos(CIRCLE * (t - 0.98)),
        low=24, tail=(-78, -12), wag=16, ears=-26, stiff=0.30),
)
LEGS = dict(near_hind=(HIND, "R"), far_hind=(HIND, "L"), near_fore=(FORE, "R"), far_fore=(FORE, "L"))


def running(pace):
    """What the trunk does in a fast pace."""
    def trunk(t):
        pitch, flex = pace.pitch(t), pace.flex(t)
        neck = rad(-pace.low) - pitch                       # it keeps its slope however the trunk leans
        turns = dict(
            hips=rx(pitch + flex),
            loin=rx(-0.6 * flex),
            back=rx(-0.4 * flex),
            neck1=rx(neck * 0.55),
            neck2=rx(neck * 0.30),
            neck3=rx(neck * 0.15),
            head=rx(rad(pace.low * 0.85)),
            tail1=rz(rad(pace.wag) * np.sin(CIRCLE * t)) @ rx(rad(pace.tail[0]) - (pitch + flex)),
            tail2=rx(rad(pace.tail[1])),
            earL=ry(rad(-pace.ears)),
            earR=ry(rad(pace.ears)))
        return turns, np.array([0, pace.rise(t), 0])
    return trunk


def seen_running(pace, leg):
    """The joints of one kind of leg, both sides together so that nothing is missing. When they land and how long they
    stand on the plate is carried over to when this leg does and how long it does here."""
    lands, stands, plate = pace.lands[leg], pace.stands[leg], pace.plate
    kind = leg.split("_")[1]
    found = []
    for either in ("near_" + kind, "far_" + kind):
        first, count = plate.stands[either]
        for k, joints in enumerate(plate.joints[either]):
            if joints is None:
                continue
            since = (k + 1 - first) % plate.stride
            if since < count:
                share = since / count * stands
            else:
                share = stands + (since - count) / (plate.stride - count) * (1 - stands)
            found.append((lands + share, joints))
    return found


# ---- the legs --------------------------------------------------------------------------------------------------------

def waves(t):
    turn = np.arange(1, WAVES + 1)[:, None] * 2 * np.pi * np.atleast_1d(t)[None]
    return np.concatenate([np.ones((1, turn.shape[1])), np.cos(turn), np.sin(turn)])


class Side:
    """A leg seen from its side, forwards and up."""

    def __init__(self, figure, bones):
        rest = figure.leg(bones, "L")[:, [2, 1]]
        self.top, self.parts = rest[0], np.diff(rest, axis=0)

    def chain(self, angles, rise):
        """Where its joints and the tip of its hoof are, a column for each moment, forwards and then up."""
        c, s = np.cos(angles), np.sin(angles)
        ahead, up = self.parts[:, 0:1], self.parts[:, 1:2]
        start = np.zeros((1, angles.shape[1]))
        z = np.concatenate([start, np.cumsum(ahead * c - up * s, 0)])
        y = np.concatenate([start, np.cumsum(ahead * s + up * c, 0)])
        return self.top[0] + z, self.top[1] + rise + y


def fitted(side, seen, lands, stands, stride, rise, upper, sigma, flat, clear, stiff):
    """The curves of one leg: a row for every bone.

    `seen` are the moments and joints of a plate, and `sigma` says how closely, in degrees, the three bones between
    them are followed. `upper` is for the bones above those: a mean, how far they swing, when they are furthest ahead,
    and how closely that is followed. The hoof is flat for the share `flat` of the time it stands, and as high as
    `clear` in the air.
    """
    count = len(side.parts)
    t = np.arange(64) / 64
    share = ((t - lands) % 1) / stands
    ground = share <= 1.0
    air = ~ground
    level = ground & (share < flat) & (share > 0.06)
    here, there = waves(t), waves([moment % 1.0 for moment, _ in seen])
    here_rise, there_rise = rise(t), rise(np.array([moment % 1.0 for moment, _ in seen]))
    wanted = np.full((3, len(seen)), np.nan)
    for k, (_, joints) in enumerate(seen):
        for i in range(3):
            if joints[i] is not None and joints[i + 1] is not None:
                (x0, y0), (x1, y1) = joints[i], joints[i + 1]
                wanted[i, k] = np.arctan2(x1 - x0, y1 - y0)
    known, wanted = ~np.isnan(wanted), np.nan_to_num(wanted)
    joint = [count - 4, count - 3, count - 2, count]        # those that the plates show
    rough = np.concatenate([[0], np.arange(1, WAVES + 1) ** 2, np.arange(1, WAVES + 1) ** 2])
    rough = np.tile(rough, count).astype(float)

    def beyond(angle, low, high):
        return (np.maximum(angle - rad(high), 0) + np.maximum(rad(low) - angle, 0)) / rad(3)

    def wrong(x):
        curves, middle = x[:-1].reshape(count, -1), x[-1]
        angles = curves @ here
        z, y = side.chain(angles, here_rise)
        found = [
            # A hoof that stands goes back as fast as the body goes forwards, on the ground and flat on it.
            (z[-1] - (middle + stride * stands * (0.5 - share)))[ground] / 0.0025,
            (y[-1] - 0.002)[ground] / 0.0015,
            angles[-1][level] / rad(1.5),
            # In the air it is clear of the ground, and so are the joints above it.
            np.minimum(y[-1] - clear, 0)[air] / 0.004,
            np.minimum(y[-2] - clear - 0.01, 0)[air] / 0.004,
            np.minimum(y[-3] - 0.05, 0) / 0.004]
        z, y = side.chain(curves @ there, there_rise)
        z, y = np.diff(z[joint], axis=0), np.diff(y[joint], axis=0)
        off = (np.arctan2(z, -y) - wanted + np.pi) % (2 * np.pi) - np.pi
        found.append((off / rad(sigma)[:, None])[known])
        for bone, (mean, swing, furthest, close) in enumerate(upper):
            found.append((angles[bone] - rad(mean + swing * np.cos(CIRCLE * (t - furthest)))) / rad(close) / 3)
        found.append(x[:-1] * rough * stiff)
        # As far as fetlock and hoof can be bent.
        found.append(beyond(angles[-2] - angles[-3], -85, 38))
        found.append(beyond(angles[-1] - angles[-2], -48, 25))
        found.append((angles[-1] - angles[-2]) / rad(60))
        # The knee of a fore leg never bends backwards. Of a hind leg nothing of the kind is asked.
        found.append(np.maximum(angles[-3] - angles[-4] - rad(4), 0) / rad(3) if count == len(FORE) else np.zeros(1))
        return np.concatenate(found)

    start = np.zeros(count * (2 * WAVES + 1) + 1)
    start[-1] = side.top[0]
    return least_squares(wrong, start, max_nfev=60, x_scale="jac").x[:-1].reshape(count, -1)


def height(figure, trunk, bone):
    """How far the place a leg hangs from goes up and down, read off what the trunk does."""
    number = figure.number[bone]
    moments = np.arange(65) / 64
    rise = [figure.bent(*trunk(t))[0][number][1] - figure.joints[number][1] for t in moments[:-1]]
    rise.append(rise[0])                                    # the end is the beginning again
    return lambda t: np.interp(np.asarray(t, float) % 1.0, moments, rise)


def strides(animal):
    """The curves of every leg in every pace. The buck's bones are the doe's as well, so they do for both."""
    figure = Figure(animal)
    fore, hind = Side(figure, FORE), Side(figure, HIND)
    slow = dict(sigma=(5, 5, 10), flat=0.62, clear=0.012, stiff=0.35)
    found = dict(
        walk_fore=fitted(
            fore, seen_walking("fore"), FORE_LANDS, STANDS, STRIDE, fore_rise,
            upper=[(0, 9, FORE_LANDS + 0.03, 0.8), (8, 20, FORE_LANDS, 5.0)], **slow),
        walk_hind=fitted(
            hind, seen_walking("hind"), HIND_LANDS, STANDS, STRIDE, hind_rise,
            upper=[(4, 20, HIND_LANDS - 0.03, 5.0)], **slow))
    for name, pace in FAST.items():
        shoulders, hips = (height(figure, running(pace), bone) for bone in ("scapulaL", "femurL"))
        for leg, (bones, _) in LEGS.items():
            lands = pace.lands[leg]
            seen = seen_running(pace, leg)
            if bones is FORE:
                curves = fitted(
                    fore, seen, lands, pace.stands[leg], pace.stride, shoulders,
                    upper=[(0, 13, lands + 0.03, 1.5), (8, 28, lands, 9.0)],
                    sigma=(7, 7, 16), flat=0.5, clear=0.04, stiff=pace.stiff)
            else:
                curves = fitted(
                    hind, seen, lands, pace.stands[leg], pace.stride, hips,
                    upper=[(6, 28, lands - 0.02, 9.0)],
                    sigma=(7, 6, 16), flat=0.45, clear=0.04, stiff=pace.stiff)
            found[f"{name}_{leg}"] = curves
    return found


# ---- the whole animal ------------------------------------------------------------------------------------------------

class Step(NamedTuple):
    """What one leg does in a stride."""

    bones: tuple
    side: str
    late: float                     # how much later than its curves it goes
    lands: float
    stands: float
    curves: np.ndarray
    rise: Callable


def pace(figure, name, curves):
    """The walk or one of the fast paces, as a function of the moment that gives a pose and how far the hips move."""
    if name == "walk":
        trunk = walking
        steps = [
            Step(bones, side, late, lands, STANDS, getattr(curves, key), rise)
            for bones, lands, key, rise in (
                (FORE, FORE_LANDS, "walk_fore", fore_rise), (HIND, HIND_LANDS, "walk_hind", hind_rise))
            for side, late in (("L", 0.0), ("R", 0.5))]
    else:
        fast = FAST[name]
        trunk = running(fast)
        rise = {FORE: height(figure, trunk, "scapulaL"), HIND: height(figure, trunk, "femurL")}
        steps = [
            Step(bones, side, 0.0, fast.lands[leg], fast.stands[leg], getattr(curves, f"{name}_{leg}"), rise[bones])
            for leg, (bones, side) in LEGS.items()]

    def go(t):
        turns, move = trunk(t)
        places, turned = figure.bent(turns, move)
        for step in steps:
            turns.update(stepping(figure, step, Leg(figure, step.bones, step.side, places, turned), t))
        return turns, move
    return go


def stepping(figure, step, leg, t):
    """The turns of a leg whose hoof is where its curves have it, whatever the trunk does."""
    moment = np.array([(t - step.late) % 1.0])
    angles = step.curves @ waves(moment)
    z, y = Side(figure, step.bones).chain(angles, step.rise(moment))
    aside = figure.ends[figure.number[leg.names[-1]]][0]
    tip, joint = np.array([aside, y[-1, 0], z[-1, 0]]), np.array([aside, y[-2, 0], z[-2, 0]])
    grounded = ((moment[0] - step.lands) % 1) / step.stands <= 1.0
    close = 0.001 if grounded else 0.006

    def wrong(x):
        _, places = leg.chain(x)
        off = (places[-1] - tip) / close, (places[-2] - joint) / (2 * close)
        return np.concatenate([*off, (x[:-1] - angles[:, 0]) / rad(3), [x[-1] / rad(4)]])

    return leg.turns(least_squares(wrong, np.append(angles[:, 0], 0.0), max_nfev=8).x)
