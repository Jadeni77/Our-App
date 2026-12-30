"""How a crab stands, runs, feeds and threatens, and what it does when somebody holds it. All metres are those of the scan.

Every movement is a function of how far through it is, from 0 to 1. It gives the pose, and how far the body is moved.
Everything is made up from what crabs do in films and in life. No recording is in it.
"""
import numpy as np

from bones import about_x, about_y, about_z, from_to
from mesh import smooth

# Where its feet are when it stands, on its left side: to the side, and ahead. They are on the ground.
FEET = dict(leg1=(0.124, 0.066), leg2=(0.140, 0.026), leg3=(0.137, -0.020), leg4=(0.112, -0.066))
UP = 0.017                      # so much higher than in the scan its body is
STEEP = dict(leg1=58, leg2=60, leg3=60, leg4=56)     # degrees from level: how its toes go down to the ground
STRIDE, STEP_SECONDS = 0.105, 0.168                  # all of its feet once: metres, and seconds
DUTY, LIFT = 0.58, 0.016        # how much of a step a foot is down for, and how high it goes in between
FEED_SECONDS = 5.0              # what `CrabRules.feeding` in the game is


def reach(crab, pose, which, foot, move=(0, 0, 0), steep=62):
    """Bends a leg so that it ends there, its knee up. `steep` is how its toes go down, in degrees from level, unless it has to
    stretch out farther than that. The pose has to be complete but for that."""
    thigh, shin, toe = (crab.number[part + which] for part in ("thigh", "shin", "toe"))
    turns, places = crab.held({k: v for k, v in pose.items() if not k.endswith(which) or k.startswith("arm")}, move)
    hip, tip = places[thigh], np.asarray(foot, float)
    out = tip - hip
    out[1] = 0
    out /= np.linalg.norm(out)
    last = crab.tips[which] - crab.joints[toe]
    upper, lower = crab.joints[shin] - crab.joints[thigh], crab.joints[toe] - crab.joints[shin]
    long, short = np.linalg.norm(upper), np.linalg.norm(lower)

    def down(steep):
        way = out * np.cos(np.radians(steep)) - np.array([0, np.sin(np.radians(steep)), 0])
        return way, tip - way * np.linalg.norm(last)

    flat = 5.0
    if np.linalg.norm(down(steep)[1] - hip) > (long + short) * 0.995:
        for _ in range(30):
            middle = (flat + steep) / 2
            flat, steep = (flat, middle) if np.linalg.norm(down(middle)[1] - hip) > (long + short) * 0.995 else (middle, steep)
    way, ankle = down(steep)
    line = ankle - hip
    away = np.clip(np.linalg.norm(line), abs(long - short) + 1e-4, long + short - 1e-4)
    line = line / np.linalg.norm(line)
    up = np.array([0, 1.0, 0]) - line[1] * line
    up /= np.linalg.norm(up)
    along = (long ** 2 - short ** 2 + away ** 2) / (2 * away)
    knee = hip + along * line + np.sqrt(max(long ** 2 - along ** 2, 0)) * up
    above = turns[crab.parents[thigh]]
    one = from_to(above @ upper, knee - hip) @ above
    two = from_to(one @ lower, hip + away * line - knee) @ one
    three = from_to(two @ last, way) @ two
    pose["thigh" + which], pose["shin" + which], pose["toe" + which] = above.T @ one, one.T @ two, two.T @ three
    return pose


# Where the parts of its left claw point: its arm to the elbow, from there to the wrist, and its hand. As it threatens, and as
# it picks something up from the sand.
RAISED = dict(arm=(0.74, 0.58, 0.34), wrist=(0.26, 0.76, 0.60), hand=(-0.26, 0.56, 0.78))
LOW = dict(arm=(0.84, 0.06, 0.54), wrist=(-0.25, -0.08, 0.93), hand=(-0.66, -0.30, 0.66))
STRETCHED = 24                  # degrees: in the scan its right hand is stretched out by so much more than the left one


def claws(crab, body, up=0.0, left=0.0, right=0.0, open_=0.0):
    """Its claws lie folded in front of it. `up`: both are raised and spread. `left` and `right`: that one goes down to the
    sand. `open_`: degrees that they are open by, more than at rest."""
    pose = {}
    for side, sign, low in (("L", 1, left), ("R", -1, right)):
        above = body
        for part, after in (("arm", "wrist"), ("wrist", "hand"), ("hand", "finger")):
            rest = crab.joints[crab.number[after + side]] - crab.joints[crab.number[part + side]]
            rest = rest / np.linalg.norm(rest)
            still = about_y(STRETCHED) @ rest if part + side == "handR" else rest
            wanted = still * (1 - max(up, low))
            for much, ways in ((up, RAISED), (low, LOW)):
                way = np.array(ways[part]) * (sign, 1, 1)
                wanted = wanted + much * way / np.linalg.norm(way)
            turn = body @ from_to(rest, wanted)
            pose[part + side], above = above.T @ turn, turn
        pose["finger" + side] = about_x(-open_)
    return pose


def on_its_feet(crab, body=np.eye(3), move=(0, 0, 0), feet=None, **own):
    """The whole of it. `feet`: how far from where it is when it stands every foot is, to its left and up."""
    pose = dict(body=body, **claws(crab, body, **own))
    move = np.asarray(move, float) + (0, UP, 0)
    for leg, (x, z) in FEET.items():
        for side, sign in (("L", 1), ("R", -1)):
            dx, dy = (0, 0) if feet is None else feet[leg + side]
            reach(crab, pose, leg[3:] + side, (sign * x + dx, dy, z), move, STEEP[leg])
    return pose, move


def stand(crab, p):
    """It breathes, and now and then it moves a claw."""
    round_ = 2 * np.pi * p
    twitch = smooth(0.30, 0.36, p) * smooth(0.46, 0.38, p)
    return on_its_feet(crab, move=(0, 0.0012 * np.sin(2 * round_), 0), body=about_x(0.6 * np.sin(round_)),
                       left=0.15 * twitch, open_=6 * twitch + 2 + 2 * np.sin(round_))


def feed(crab, p):
    """One claw after the other picks something up and brings it to its mouth."""
    one, other = np.sin(np.pi * np.clip(2 * p, 0, 1)) ** 2, np.sin(np.pi * np.clip(2 * p - 1, 0, 1)) ** 2
    return on_its_feet(crab, body=about_x(3), left=one, right=other, open_=8 * (1 - max(one, other)))


def threat(crab, p):
    """It leans back and holds both claws up, open."""
    sway = np.sin(2 * np.pi * p)
    return on_its_feet(crab, body=about_z(1.5 * sway) @ about_x(-13), move=(0, 0.010, 0), up=1.0, open_=16 + 5 * np.sin(4 * np.pi * p))


def run(crab, p):
    """Sideways, to its left. Every other foot is down while the ones in between go."""
    feet = {}
    for number, leg in enumerate(FEET):
        for side in "LR":
            phase = (p + 0.5 * ((number + (side == "R")) % 2) + 0.06 * number) % 1
            half = STRIDE * DUTY / 2
            if phase < DUTY:                                # it stands, and the crab goes over it
                feet[leg + side] = (half - STRIDE * phase, 0.0)
            else:                                           # it leaves the ground as it stood there, and comes down so again
                t = (phase - DUTY) / (1 - DUTY)
                back = -STRIDE * (1 - DUTY)
                on = -half * (2 * t ** 3 - 3 * t ** 2 + 1) + half * (3 * t ** 2 - 2 * t ** 3) + back * (2 * t ** 3 - 3 * t ** 2 + t)
                feet[leg + side] = (on, LIFT * np.sin(np.pi * t) ** 1.5)
    return on_its_feet(crab, body=about_z(2.0 * np.sin(4 * np.pi * p)), move=(0, 0.002 * np.cos(4 * np.pi * p) + 0.006, 0), feet=feet, open_=3)


def held(crab, p):
    """Somebody has it by its shell. Its legs go on without the ground, one after the other, and its claws are open."""
    feet = {}
    for number, leg in enumerate(FEET):
        for side, sign in (("L", 1), ("R", -1)):
            round_ = 2 * np.pi * (p + 0.21 * number + 0.5 * (side == "R"))
            feet[leg + side] = (sign * (-0.026 + 0.012 * np.cos(round_)), -0.016 + 0.012 * np.sin(round_))
    return on_its_feet(crab, feet=feet, up=0.55 + 0.08 * np.sin(2 * np.pi * p), open_=20 + 6 * np.sin(4 * np.pi * p))
