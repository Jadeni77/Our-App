"""What a deer does besides its paces: it stands, is alert, grazes, and falls.

Hooves are planted: the legs are worked out from where they stand and from what the trunk does. A movement is a function
of the time, 0 to 1 from beginning to end, that gives a pose and how far the hips move.
"""
import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.optimize import least_squares, minimize
from scipy.spatial.transform import Rotation, Slerp

from figure import CIRCLE, FORE, HIND, Figure, Leg, rad, rx, ry, rz

FALL_SECONDS = 1.7

# How far forwards and how far to its left each hoof stands of where it was modelled, in metres.
STANDING = {(FORE, "L"): (0.030, 0), (FORE, "R"): (-0.030, 0), (HIND, "L"): (-0.055, 0), (HIND, "R"): (0.060, 0)}
ALERT = {(FORE, "L"): (0.045, 0), (FORE, "R"): (-0.015, 0), (HIND, "L"): (-0.075, 0), (HIND, "R"): (0.050, 0)}
GRAZING = {(FORE, "L"): (0.190, 0.012), (FORE, "R"): (-0.090, 0), (HIND, "L"): (-0.050, 0), (HIND, "R"): (0.050, 0)}

# How far a standing leg's bones may turn from how they were modelled, in degrees.
LOOSE = {FORE: rad([11, 22, 15, 15, 6, 2]), HIND: rad([12, 12, 12, 6, 2])}


# ---- hooves on the ground --------------------------------------------------------------------------------------------

def hooves(figure, stance):
    """Where the tip of each hoof stands."""
    return {
        (bones, side): figure.ends[figure.number[bones[-1] + side]] + [aside, 0, ahead]
        for (bones, side), (ahead, aside) in stance.items()}


def planted(figure, turns, move, stance):
    """The pose with every hoof where it stands."""
    places, turned = figure.bent(turns, move)
    turns = dict(turns)
    for (bones, side), tip in hooves(figure, stance).items():
        turns.update(stand_on(tip, Leg(figure, bones, side, places, turned)))
    return turns, move


def stand_on(tip, leg):
    """The turns of a leg whose hoof stands flat on the ground, its tip in that place."""
    def wrong(x):
        angles, lean = x[:-1], x[-1]
        _, places = leg.chain(x)
        if leg.bones is FORE:                               # straight at the knee, and never bent backwards there
            bend = angles[3] - angles[2]
            habit = bend / rad(4) + max(bend - rad(2), 0) / rad(1)
        else:                                               # stifle and hock open and close together
            habit = (angles[0] - angles[2]) / rad(5)
        return np.concatenate([(places[-1] - tip) / 0.0015, angles / LOOSE[leg.bones], [lean / rad(10)], [habit]])

    return leg.turns(least_squares(wrong, np.zeros(len(leg.bones) + 1), max_nfev=40).x)


# ---- standing, alert, grazing ----------------------------------------------------------------------------------------

def once(t, at, wide):
    """Something that happens once in the round: 1 at that moment, 0 long before and after."""
    away = (t - at + 0.5) % 1 - 0.5
    return np.exp(-(away / wide) ** 2)


def ears(left, right, back=0.0):
    return dict(earL=ry(rad(-left)) @ rx(rad(back)), earR=ry(rad(right)) @ rx(rad(back)))


def hanging(angle, sway=0.0, flick=0.0):
    """The tail."""
    return dict(tail1=rz(sway) @ rx(rad(angle - 55 * flick)), tail2=rx(rad(14 - 20 * flick)))


def stand(figure, t):
    """Eight seconds: breathing, shifting its weight, an ear, a flick of the tail."""
    breath, shift, flick = np.sin(CIRCLE * t * 3), np.sin(CIRCLE * t), once(t, 0.45, 0.05)
    left = 22 * once(t, 0.22, 0.03) - 14 * once(t, 0.62, 0.05)
    right = 18 * once(t, 0.24, 0.03) + 24 * once(t, 0.80, 0.03)
    turns = dict(
        hips=rz(rad(0.8) * shift) @ rx(rad(0.25) * breath),
        back=rx(rad(-0.4) * breath),
        chest=rz(rad(-0.6) * shift) @ rx(rad(0.35) * breath),
        neck1=rx(rad(2.0) + rad(0.8) * np.sin(CIRCLE * t + 1)),
        neck2=rx(rad(0.8) * np.sin(CIRCLE * t + 0.6)),
        neck3=rx(rad(-1)),
        head=rx(rad(-3) - rad(1.4) * np.sin(CIRCLE * t + 0.8)),
        **ears(left, right),
        **hanging(66, rad(16) * np.sin(CIRCLE * t * 12) * flick, 0.35 * flick))
    move = np.array([0.006 * shift, -0.006 + 0.002 * breath, 0.004 * np.sin(CIRCLE * t + 1)])
    return planted(figure, turns, move, STANDING)


def alert(figure, t):
    """Head high, ears towards what it has noticed, everything still."""
    breath = np.sin(CIRCLE * t * 4)
    turns = dict(
        hips=rx(rad(0.6)),
        back=rx(rad(-0.35) * breath),
        chest=rx(rad(1.0) + rad(0.3) * breath),
        neck1=rx(rad(11)),
        neck2=rx(rad(8)),
        neck3=rx(rad(4)),
        head=rx(rad(-22) + rad(0.5) * np.sin(CIRCLE * t)),
        **ears(30, 30, 6),
        **hanging(48))
    return planted(figure, turns, np.array([0, 0.004 + 0.0015 * breath, 0.008]), ALERT)


SPINE = ("hips", "loin", "back", "chest", "neck1", "neck2", "neck3", "head")
# With its muzzle in the grass: the angle of each of these, and how low the hips are in centimetres. Then how far from
# that is still natural.
DOWN = np.array([-3.5, -2, -4, -8, -66, -26, -20, 56, -3.0])
DOWN_LOOSE = np.array([1.5, 1.2, 2, 3, 9, 9, 7, 14, 1.2])


def grazing(figure):
    """Six seconds: it works through the grass from side to side, tearing in short nods, chewing all the while."""
    def way(name, parent):
        return figure.joints[figure.number[name]] - figure.joints[figure.number[parent]]

    # To bring the muzzle down into the grass the neck is set lower on the chest and drawn out.
    slide = dict(
        neck1=np.array([0, -0.092, 0.022]), neck2=way("neck2", "neck1") * 0.10,
        neck3=way("neck3", "neck2") * 0.10, head=way("head", "neck3") * 0.06)
    head = figure.number["head"]
    known = {}

    def lowered(x):
        turns = {bone: rx(rad(angle)) for bone, angle in zip(SPINE, x)}
        return {**turns, "slide": slide}, np.array([0, x[8] / 100, -0.015])

    def down(low, ahead):
        """The pose with the muzzle that high and that far ahead. One found for the same millimetre serves again."""
        def wrong(x):
            places, turned = figure.bent(*lowered(x))
            nose = places[head] + turned[head] @ (figure.nose - figure.joints[head])
            off = (nose[1] - low) / 0.002, (nose[2] - ahead) / 0.02
            steep = (x[:8].sum() + 56) / 8                  # all of them together are how the head is held
            return np.concatenate([off, (x - DOWN) / DOWN_LOOSE, [steep]])

        key = round(low, 3), round(ahead, 3)
        if key not in known:
            known[key] = least_squares(wrong, DOWN).x
        return lowered(known[key])

    def graze(t):
        tear = np.sin(CIRCLE * t * 9) * (0.35 + 0.65 * np.clip(np.sin(CIRCLE * t * 2 + 0.6), 0, 1))
        side = rad(9) * np.sin(CIRCLE * t + 0.9)
        flick = once(t, 0.55, 0.06)
        turns, move = down(
            0.030 + 0.012 * np.sin(CIRCLE * t * 2) + 0.006 * max(tear, 0), 0.60 + 0.035 * np.sin(CIRCLE * t))
        turns.update(
            neck1=ry(side * 0.45) @ turns["neck1"],
            neck2=ry(side * 0.35) @ turns["neck2"],
            head=turns["head"] @ ry(-side * 0.5) @ rx(rad(2.6) * tear),
            jaw=rx(rad(-5) * (0.5 + 0.5 * np.sin(CIRCLE * t * 11))),
            **ears(-8 + 26 * once(t, 0.33, 0.03), -8 + 30 * once(t, 0.71, 0.03), -6),
            **hanging(66, rad(20) * np.sin(CIRCLE * t * 10) * flick, 0.45 * flick))
        return planted(figure, turns, move, GRAZING)

    return graze


# ---- lying on the ground ---------------------------------------------------------------------------------------------

# What is free while it settles: bone, axis, the most natural angle, and how far from that is still natural.
FREE = [
    ("hips", ry, 0, 4), ("loin", ry, 0, 5), ("back", ry, 0, 5), ("chest", ry, 0, 5),
    ("back", rx, 4, 4), ("chest", rx, 2, 4),
    ("neck1", rx, -6, 8), ("neck1", ry, 0, 11), ("neck1", rz, 0, 6),
    ("neck2", rx, 4, 8), ("neck2", ry, 0, 11), ("neck2", rz, 0, 6),
    ("neck3", rx, 4, 8), ("neck3", ry, 0, 11), ("neck3", rz, 0, 6),
    ("head", rx, -14, 12), ("head", ry, 0, 12), ("head", rz, 0, 14),
    ("scapulaL", rz, -6, 7), ("scapulaL", rx, 6, 8), ("humerusL", rx, 10, 10), ("radiusL", rx, -22, 10),
    ("foreL", rx, -18, 8), ("forepasternL", rx, -14, 8),
    ("femurL", rz, -8, 7), ("femurL", rx, -6, 9), ("tibiaL", rx, -10, 9),
    ("hindL", rx, 12, 9), ("hindpasternL", rx, -10, 8),
    ("scapulaR", rz, -2, 7), ("scapulaR", rx, -4, 8), ("humerusR", rx, 22, 10), ("radiusR", rx, -34, 10),
    ("foreR", rx, -10, 8), ("forepasternR", rx, -14, 8),
    ("femurR", rz, -2, 7), ("femurR", rx, 12, 9), ("tibiaR", rx, -24, 9),
    ("hindR", rx, 22, 9), ("hindpasternR", rx, -10, 8),
    ("earR", ry, 42, 3), ("earL", ry, -10, 5), ("tail1", rx, 58, 10), ("tail1", ry, 0, 14), ("tail2", rx, 10, 10),
]
LOW = (-60, 6)                      # and how low the hips are, in centimetres


def lying(x):
    """The pose with these values: how low the hips are, and then an angle for each that is free."""
    turns = {}
    for (bone, axis, _, _), angle in zip(FREE, x[1:]):
        turns[bone] = turns.get(bone, np.eye(3)) @ axis(rad(angle))
    turns["hips"] = rz(rad(88)) @ turns["hips"]
    return turns, np.array([-0.30, x[0] / 100, 0.02])


def settle(animal):
    """How it lies on its right side, found by letting its weight settle on the ground."""
    figure = Figure(animal)
    some = slice(None, None, 6)
    weights = figure.weights[some]
    natural, loose = np.array([LOW] + [entry[2:] for entry in FREE], float).T
    mass = 0.35 + 0.65 * weights[:, [figure.number[bone] for bone in ("hips", "loin", "back", "chest")]].sum(1)
    mass /= mass.sum()
    head = weights[:, figure.number["head"]] > 0.5

    def effort(x):
        height = figure.skin(*figure.bent(*lying(x)), some)[:, 1]
        sunk = (np.minimum(height + 0.004, 0) ** 2).sum()
        strain = (((x - natural) / loose) ** 2).sum()
        return 9.0 * (mass @ height) + sunk * 220 + 0.020 * strain / 2 + 3.0 * height[head].clip(0).mean()

    def slope(x):
        here = effort(x)
        return np.array([(effort(x + step) - here) / 0.4 for step in np.eye(len(x)) * 0.4])

    return dict(values=minimize(effort, natural, jac=slope, method="L-BFGS-B", options=dict(maxiter=70)).x)


# ---- the fall --------------------------------------------------------------------------------------------------------

def stages(figure, values):
    """A flinch, the fore legs give way, the hindquarters follow, it rolls onto its right side and lies still: the
    second in which each of them is reached, the pose, and how far the hips have moved."""
    upright, start = stand(figure, 0.0)
    down, rest = lying(values)
    flinch = dict(
        upright, hips=rx(rad(4)), loin=rx(rad(5)), back=rx(rad(3)), chest=rx(rad(2)),
        neck1=rx(rad(13)), neck2=rx(rad(6)), neck3=rx(rad(-4)), head=rx(rad(-14)),
        earL=ry(rad(25)), earR=ry(rad(-25)), tail1=rx(rad(40)))
    kneeling = dict(
        upright, hips=rz(rad(8)) @ rx(rad(-17)), loin=rx(rad(-3)), back=rx(rad(-4)), chest=rx(rad(-2)),
        neck1=rx(rad(-4)), neck2=rx(rad(6)), neck3=rx(rad(6)), head=rx(rad(8)),
        earL=ry(rad(20)), earR=ry(rad(-20)), tail1=rx(rad(48)))
    for side in "LR":
        for bone, angle in zip(FORE, (6, 20, -52, -88, -26, -14)):
            kneeling[bone + side] = rx(rad(angle))
    rolling = dict(
        kneeling, hips=rz(rad(42)) @ rx(rad(-10)), loin=ry(rad(4)), back=ry(rad(4)),
        neck1=rx(rad(-10)) @ ry(rad(10)), neck2=ry(rad(8)), head=rx(rad(-6)),
        femurL=rx(rad(26)), tibiaL=rx(rad(-52)), hindL=rx(rad(56)), hindpasternL=rx(rad(-20)),
        femurR=rx(rad(30)), tibiaR=rx(rad(-58)), hindR=rx(rad(60)), hindpasternR=rx(rad(-20)))
    landing = dict(down, neck1=down["neck1"] @ ry(rad(16)), neck2=down["neck2"] @ ry(rad(8)))
    for side in "LR":
        for bone, angle in (("femur", 14), ("hind", 10), ("humerus", -12), ("radius", -22)):
            landing[bone + side] = down[bone + side] @ rx(rad(angle))
    return (
        (0.0, upright, start),
        (0.13, flinch, np.array([0, -0.012, -0.02])),
        (0.42, kneeling, np.array([-0.02, -0.085, 0.05])),
        (0.74, rolling, np.array([-0.13, -0.36, 0.06])),
        (1.02, landing, rest + [0.01, 0.018, 0]),
        (1.30, down, rest + [0, 0.004, 0]),
        (FALL_SECONDS, down, rest))


# How the time runs from each stage to the next.
EASING = (
    lambda u: u * (2 - u),
    lambda u: u * u * (3 - 2 * u),
    lambda u: 0.35 * u + 0.65 * u * u,
    lambda u: 0.8 * u + 0.2 * u * u,
    lambda u: u * u * (3 - 2 * u),
    lambda u: u,
)


def between(one, other):
    """The turns from the one to the other."""
    return Slerp([0, 1], Rotation.from_matrix(np.stack([one, other])))


def falling(figure, values):
    """The fall, `values` being how it lies in the end."""
    seconds, poses, moves = zip(*stages(figure, values))
    seconds = np.array(seconds)
    turning = {
        name: Slerp(seconds, Rotation.from_matrix(np.stack([pose.get(name, np.eye(3)) for pose in poses])))
        for name in figure.names}
    moving = PchipInterpolator(seconds, np.stack(moves))
    stood = hooves(figure, STANDING)

    def held(turns, move, second):
        """Hooves stay where they stand until the leg gives way."""
        for (bones, side), tip in stood.items():
            start, end = (0.20, 0.34) if bones is FORE else (0.42, 0.66)
            share = 1 - np.clip((second - start) / (end - start), 0, 1)
            share = share * share * (3 - 2 * share)
            if share > 0:
                leg = Leg(figure, bones, side, *figure.bent(turns, move))
                for name, turn in stand_on(tip, leg).items():
                    turns[name] = between(turns[name], turn)(share).as_matrix()

    def folded(turns, move):
        """None of them sinks into the ground after that: the leg folds up instead."""
        for _ in range(4):
            places, turned = figure.bent(turns, move)
            low = False
            for bones, side in stood:
                hoof, pastern, top = (figure.number[bone + side] for bone in (bones[-1], bones[-2], bones[0]))
                tip = places[hoof] + turned[hoof] @ (figure.ends[hoof] - figure.joints[hoof])
                dip = min(tip[1] - 0.004, places[pastern][1] - 0.03, places[hoof][1] - 0.02)
                if dip < -0.002:
                    way = tip - places[top]
                    higher = way - [0, dip * 1.15, 0]
                    axis = np.cross(way, higher)
                    long = np.linalg.norm(axis)
                    lift = Rotation.from_rotvec(axis / max(long, 1e-9) * np.arctan2(long, way @ higher)).as_matrix()
                    turns[bones[0] + side] = turned[figure.parents[top]].T @ lift @ turned[top]
                    low = True
            if not low:
                break

    def fall(t):
        second = float(np.clip(t * FALL_SECONDS, 0, FALL_SECONDS))
        k = int(np.clip(np.searchsorted(seconds, second, side="right") - 1, 0, len(seconds) - 2))
        long = seconds[k + 1] - seconds[k]
        eased = seconds[k] + EASING[k]((second - seconds[k]) / long) * long
        turns = {name: turn(eased).as_matrix() for name, turn in turning.items()}
        move = moving(second)
        held(turns, move, second)
        folded(turns, move)
        if second > 0.40:                                   # the ground carries what kneels on it
            lowest = figure.skin(*figure.bent(turns, move), slice(None, None, 5))[:, 1].min()
            move = move + [0, max(0.0, -lowest - 0.008) * (1 - np.clip((second - 1.0) / 0.1, 0, 1)), 0]
        return turns, move

    return fall
