"""How a gull stands, walks, pecks and calls, and how it flies.

Every movement is a function of how far through it is, from 0 to 1. It gives the pose, and how far the body is moved.
Everything is made up from what gulls do in films and in life. No recording is in it.
"""
import numpy as np

from bird import about_x, about_y, about_z, both
from mesh import smooth

STRIDE, STEP_SECONDS = 0.24, 0.50       # both of its feet once: metres, and seconds
FOOT, APART = 0.012, 0.032              # how high up the ankle of a foot that stands is, and how far it is to the side


def ease(start, end, p):
    return float(smooth(start, end, p))


def on_its_feet(bird, body=0.0, neck=(0.0, 0.0, 0.0), turn=0.0, tilt=0.0, bill=0.0, tail=0.0, lean=0.0, low=0.0, ahead=0.0,
                aside=0.0, feet=((0, 0, 0), (0, 0, 0))):
    """A pose with both feet on the ground. Degrees: how far its body, the three parts of its neck and its tail go down
    in front, how far its head is turned to its left and tilted, how far its bill is open, and how far its body leans to
    its left. Metres: how much lower, further ahead and further to its left its body is. `feet` has for the left one and
    the right one how far ahead and how high it is, and by how many degrees its toes hang down."""
    one, two, three = neck
    pose = dict(
        body=about_z(-lean) @ about_x(body), neck1=about_x(one) @ about_y(turn * 0.25), neck2=about_x(two) @ about_y(turn * 0.3),
        head=about_x(three) @ about_y(turn * 0.45) @ about_z(tilt), jaw=about_x(bill), tail=about_x(tail))
    move = np.array([aside, -low, ahead])
    for side, sign, (forward, high, hang) in (("L", 1, feet[0]), ("R", -1, feet[1])):
        ankle = (sign * APART, FOOT + high + 0.030 * np.sin(np.radians(hang)), 0.004 + forward)
        bird.step(pose, side, ankle, hang, move)
    return pose, move


def glances(p, turns):
    """A bird turns its head at once and then holds it still. `turns` has from when on it looks where."""
    where = turns[-1][1]
    for start, turn in turns:
        where += (turn - where) * ease(start, start + 0.03, p)
    return where


def stand(bird, p):
    """At ease: it breathes, and now and then it looks elsewhere."""
    breath = np.sin(2 * np.pi * 4 * p)
    turn = glances(p, ((0.10, 24), (0.31, -8), (0.52, -34), (0.78, 4)))
    tilt = glances(p, ((0.10, 5), (0.31, 0), (0.52, -7), (0.78, 0)))
    return on_its_feet(bird, body=0.5 * breath, neck=(-0.6 * breath, 0, 2), turn=turn, tilt=tilt, low=0.004, aside=0.003 * np.sin(2 * np.pi * p))


def alert(bird, p):
    """Something is the matter: it stands up tall and looks there."""
    breath = np.sin(2 * np.pi * 3 * p)
    nod = ease(0.40, 0.44, p) - ease(0.50, 0.55, p)
    return on_its_feet(bird, body=-15 + 0.5 * breath, neck=(-8 - 3 * nod, 3, 20 + 3 * nod), tail=-5, low=-0.006)


def walk(bird, p):
    """One foot after the other. Its body goes from one side to the other over the foot that stands."""
    stands = 0.58

    def foot(side, p):
        # As far ahead of its own hip as behind it: the one on the right of the bird that was scanned is further back.
        under, p = bird.joints[bird.number["leg" + side]][2], p % 1
        if p < stands:
            return under + STRIDE * stands * (0.5 - p / stands), 0.0, 0.0
        q = (p - stands) / (1 - stands)
        return (under + STRIDE * stands * (ease(0, 1, q) - 0.5), 0.034 * np.sin(np.pi * q) ** 1.2,
                46 * np.sin(np.pi * min(q * 1.15, 1)) ** 1.3)

    # The left one stands from 0 to 0.58, and in the middle of that it has all the weight.
    over = np.cos(2 * np.pi * (p - stands / 2))
    twice = np.cos(4 * np.pi * (p - stands / 2))
    return on_its_feet(bird, body=2.5 + 0.6 * twice, neck=(-1, 0, -1 - 0.6 * twice), turn=2 * over, tilt=-2.2 * over, tail=1.5 * twice,
                       lean=-2.4 * over, low=0.018 - 0.005 * twice, aside=0.009 * over, ahead=0.002 * twice, feet=(foot("L", p), foot("R", p + 0.5)))


def peck(bird, p):
    """It bends down, takes three quick looks and pecks at what is there, and comes up again."""
    down = ease(0.0, 0.17, p) - ease(0.80, 0.98, p)
    jab = sum(np.sin(np.pi * np.clip((p - start) / 0.085, 0, 1)) for start in (0.20, 0.36, 0.60))
    turn = down * (glances(p, ((0.02, 0), (0.29, 14), (0.47, -12), (0.70, 0))) - 0)
    return on_its_feet(bird, body=(30 + 5 * jab) * down, neck=((26 + 6 * jab) * down, (18 + 4 * jab) * down, (6 - 8 * jab) * down),
                       turn=turn, bill=9 * down * np.sin(np.pi * np.clip(jab, 0, 1)) ** 2, tail=-6 * down, low=0.012 * down, ahead=-0.018 * down)


CALL_SECONDS = 4.4
# When in `sound-gull.m4a` each of its cries is at its loudest. Between the two that are in there it is a twentieth of a second at most.
LONG_NOTE, CRIES = (0.06, 0.54), (0.74, 1.06, 1.38, 1.70, 2.01, 2.32, 2.63, 2.95, 3.28, 3.64, 4.06)


def call(bird, p):
    """One long note with its bill down on its breast, and then its head thrown back for a row of short ones."""
    now = p * CALL_SECONDS
    bow = ease(0.0, 0.16, now) - ease(0.44, 0.66, now)
    up = ease(0.46, 0.74, now) - ease(4.02, 4.36, now)
    note = ease(LONG_NOTE[0], 0.14, now) - ease(0.42, LONG_NOTE[1], now)
    cry = max(np.cos(np.pi * np.clip((now - at) / 0.20, -0.5, 0.5)) ** 1.5 for at in CRIES)
    return on_its_feet(bird, body=12 * bow - (12 + 2 * cry) * up, neck=(26 * bow - (10 + 4 * cry) * up, 24 * bow - (16 + 4 * cry) * up,
                       18 * bow - (20 + 6 * cry) * up), bill=12 * note + 26 * cry * up, tail=-4 * up, low=0.004)


def spring(bird, p):
    """It crouches, stretches its neck out and jumps. At the end its feet are leaving the ground, and it is where `spread`
    has it at the beginning: there the one that flies takes over from the one that stands."""
    down = ease(0.0, 0.45, p) - ease(0.50, 0.95, p)
    off = ease(0.55, 1.0, p)
    return on_its_feet(bird, body=6 * down - 18 * off, neck=(-4 * down + 24 * off, 10 * off, -16 * off), tail=-8 * off, low=0.034 * down - 0.050 * off, ahead=0.035 * off,
                       feet=((-0.01 * off, 0.012 * off, 30 * off), (-0.03 * off, 0.012 * off, 34 * off)))


# ---- in the air ------------------------------------------------------------------------------------------------------

DOWN = 0.54                             # so much of a beat the wings go down


def wings(high, back=0.0, close=0.0, wrist=0.0, tip=0.0, twist=0.0):
    """Both of its wings, in degrees: how high they are held, how far the arm is drawn back, the elbow closed and the
    hand folded back, how far the tips are bent up, and how far the front edge is turned down. The long feathers stay
    where the air has them: they turn back against the arm and the hand."""
    return both(
        arm=about_z(high) @ about_y(back) @ about_x(twist * 0.5), fore=about_z(0.35 * tip) @ about_y(-close) @ about_x(twist * 0.5),
        hand=about_z(0.75 * tip) @ about_y(wrist) @ about_x(twist * 0.6),
        sec1=about_y(0.72 * close), sec2=about_y(0.42 * close), pri1=about_y(-0.72 * wrist), pri2=about_y(-0.18 * wrist))


def legs(out=0.0):
    """Its legs, from lying flat under its tail to hanging down and ahead, 0 to 1."""
    flat = max(1 - 2 * out, 0)
    return both(leg=about_y(4 * flat) @ about_x(17 * flat - 62 * out), heel=about_x(13 * flat - 34 * out),
                toes=about_x(-62 * flat - 8 * out))


def beat(p, big=1.0, folds=1.0, middle=8.0):
    """One beat of its wings: down with all of them open, and up again half closed. The tips come last."""
    swing = np.cos(np.pi * p / DOWN) if p < DOWN else -np.cos(np.pi * (p - DOWN) / (1 - DOWN))
    up = np.sin(np.pi * np.clip((p - DOWN + 0.06) / (1 - DOWN), 0, 1)) ** 1.5 * folds
    press = np.sin(np.pi * np.clip(p / DOWN, 0, 1)) * big
    return swing, press, wings(middle + 33 * swing * big, back=13 * up - 5.7 * press, close=34 * up, wrist=52 * up,
                               tip=6 * press - 26 * up * big, twist=7 * press - 12 * up)


def flap(bird, p):
    """On its way: three beats a second."""
    swing, _, pose = beat(p)
    pose.update(body=about_x(-1.5 * swing), neck1=about_x(1.0 * swing), tail=about_x(1.5 * swing), **legs())
    return pose, np.array([0, -0.012 * swing, 0])


def climb(bird, p):
    """Off the ground: its body is steep, its beats are large, and its legs still hang down."""
    swing, press, pose = beat(p, big=1.25, folds=1.25, middle=12.0)
    pose.update(body=about_x(-27 - 3 * swing), neck1=about_x(7), neck2=about_x(7), head=about_x(12 + 2 * swing), tail=about_x(9 + 6 * press), **legs(0.55))
    return pose, np.array([0, -0.022 * swing, 0])


def glide(bird, p):
    """Its wings are open and still, all but a little: it feels for the air."""
    a, b = np.sin(2 * np.pi * p), np.sin(2 * np.pi * (2 * p + 0.17))
    pose = wings(7 + 1.0 * a, back=6, close=19 + 2 * b, wrist=31 + 3 * b, tip=-9 + 2 * a, twist=1.5 * b)
    turn = glances(p, ((0.12, 16), (0.40, -4), (0.63, -20), (0.88, 0)))
    for bone, own in (("armL", 1), ("armR", -1)):
        pose[bone] = about_z(1.6 * b * own) @ pose[bone]
    pose.update(body=about_z(0), neck1=about_y(0.3 * turn), head=about_y(0.7 * turn) @ about_x(3), tail=about_z(4 * a) @ about_x(-2 + b),
                **legs())
    return pose, np.array([0, 0.004 * a, 0])


def brake(bird, p):
    """Just before it lands: its body nearly upright, its wings far ahead and beating short, its tail down and its feet out."""
    swing, press, pose = beat(p, big=0.72, folds=0.7, middle=20.0)
    for bone, sign in (("armL", 1), ("armR", -1)):
        pose[bone] = about_y(-16 * sign) @ pose[bone]
    pose.update(body=about_x(-46 - 3 * swing), neck1=about_x(14), neck2=about_x(13), head=about_x(18 + 2 * swing), tail=about_x(30 + 4 * press), **legs(1.0))
    return pose, np.array([0, -0.012 * swing, 0])


def spread(bird, p):
    """Its wings open, from nearly folded on its back to up over it. At the beginning its bill, its tail and its feet are
    where those of the one that stands are when that has jumped. Backwards it closes them."""
    shut = 1 - ease(0.0, 1.0, p)

    def way(start, end):
        return about_x(start * shut + end * (1 - shut))

    pose = wings(48 - 62 * shut, back=52 * shut, close=104 * shut, wrist=118 * shut, tip=-6 + 4 * shut, twist=8 * shut)
    pose.update(body=way(-33, -30), neck1=way(-9, 6), neck2=way(-7, 6), head=way(21, 16), tail=way(1, 4),
                **both(leg=way(-16, -37), heel=way(-2, -20), toes=way(-117, -5)))
    return pose, np.array([0, 0.016, 0.069]) * shut
