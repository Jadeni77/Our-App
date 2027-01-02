"""Cuts the recordings the game plays: the ones that go on for ever, and the short
ones that answer something.

    python sound.py <folder of recordings> <Resources folder> [name ...]

Wants, anywhere in the folder, one file for each key in the two tables below: a
number or a word, found by looking for it in the file names. Where each of them
comes from is in `Resources/ASSETS.md`. Writes `sound-<name>.m4a`.

A recording that goes on for ever is cut so that its end is already turning into
its beginning, and there is no seam to hear. All of those come out at one loudness
and all the short ones at another, so that how loud a thing is can be decided in
one place, in the game (`SoundMix`), and not once here and once there.

Needs numpy and scipy, `ffmpeg` to read and macOS's own `afconvert` to write.
"""
import pathlib
import subprocess
import sys
import tempfile
import warnings

import numpy as np
from scipy.io import wavfile
from scipy.signal import lfilter

RATE = 44100
# Apple's files have a chunk in them that scipy has never heard of, and says so.
warnings.filterwarnings("ignore", category=wavfile.WavFileWarning)

# name: which recording, from when, how long it goes round for, how much of that
# is spent turning into the beginning, channels, and what is cut off below.
ENDLESS = {
    "surf": ("510236", 14.0, 66.0, 5.0, 2, 45),
    "wind": ("205109", 3.0, 78.0, 6.0, 2, 90),
    "birds": ("573080", 250.0, 74.0, 5.0, 2, 500),
    "crickets": ("210540", 1.0, 32.0, 3.0, 2, 700),
    "spring": ("550756", 120.0, 26.0, 3.0, 1, 160),
    "fire": ("414767", 2.5, 50.0, 3.0, 1, 90),
}

# name: how long each take is given, and then the takes. A take is one or more
# pieces laid over each other: (recording, from, for how long, how many dB down,
# how far in, what is cut off below and above, and how fast it is played. Half as
# fast is an octave lower: a trunk breaks like a twig, only bigger. From when there are four tenths
# of a second of nothing but what goes on behind it, if that is to be taken out. And how long it
# takes to be all there: a blow does at once, and air does not). What is called `sound-` something
# is one of these as it was cut before.
SHORT = {
    "step-sand": (0.50, [[("564893", t, 0.46)] for t in (5.757, 6.730, 9.814, 10.837, 13.003, 14.068, 18.549, 20.750)]),
    "step-grass": (0.50, [[("556042", t, 0.48)] for t in (1.065, 2.125, 4.235, 6.325, 8.545, 12.475, 15.665, 16.835)]),
    "step-leaves": (0.50, [[("119765", t, 0.48, 0, 0, 220)] for t in (0.76, 2.14, 5.05, 7.00, 10.47, 12.90, 14.26, 26.22)]),
    "step-rock": (0.50, [[("558472", t, 0.34)] for t in (1.865, 3.745, 4.700, 6.495, 7.450, 8.353, 13.195, 18.005)]),
    "step-water": (0.70, [[("342932", t, 0.68, 0, 0, 120)] for t in (0.57, 4.80, 6.34, 9.12, 12.42, 13.45, 16.59, 18.86)]),
    "pick": (1.50, [[("437356", 5.26, 1.40), ("552006", 7.98, 0.14, 11, 0.42)],
                    [("437356", 2.42, 1.40), ("552006", 3.06, 0.14, 12, 0.30)]]),
    "drink": (2.40, [[("390006", 0.32, 1.30), ("422263", 2.50, 0.40, 5, 1.30, 150), ("422263", 3.71, 0.40, 6, 1.90, 150)]]),
    "wood": (1.60, [[("59319", 4.14, 0.60, 3, 0, 80), ("59319", 6.11, 0.66, 0, 0.52, 80), ("552006", 13.02, 0.34, 12, 0.98)]]),
    # One stick laid on the others in the fire, and the flames that go up for it.
    "feed": (1.30, [[("59319", 0.455, 0.26, 0, 0, 120), ("475879", 0.02, 1.10, 9, 0.05, 200), ("414767", 14.65, 0.80, 12, 0.14, 400)],
                    [("59319", 16.060, 0.26, 0, 0, 120), ("475879", 0.02, 1.00, 10, 0.06, 240), ("414767", 18.40, 0.80, 12, 0.16, 400)],
                    [("59319", 21.140, 0.26, 0, 0, 120), ("475879", 0.02, 1.15, 9, 0.04, 180), ("414767", 28.75, 0.80, 12, 0.12, 400)]]),
    # What lies round it, the stick itself coming off the ground, and then on their back against
    # the others: when that is, `Hands` says.
    "stick": (1.10, [[("119765", 5.10, 0.22, 7, 0.00, 500), ("59319", 2.760, 0.12, 6, 0.09, 200), ("59319", 7.835, 0.12, 0, 0.70, 250), ("59319", 8.380, 0.14, 7, 0.81, 250)],
                     [("119765", 12.92, 0.24, 7, 0.00, 500), ("59319", 6.455, 0.14, 8, 0.10, 250), ("59319", 18.360, 0.12, 0, 0.70, 250), ("59319", 18.540, 0.20, 6, 0.79, 250)],
                     [("119765", 10.50, 0.20, 7, 0.00, 500), ("59319", 13.690, 0.14, 7, 0.08, 250), ("59319", 11.165, 0.16, 1, 0.70, 250), ("59319", 11.425, 0.20, 6, 0.83, 250)],
                     [("119765", 14.27, 0.24, 7, 0.00, 500), ("59319", 8.380, 0.12, 6, 0.10, 250), ("59319", 16.420, 0.20, 0, 0.70, 250)]]),
    # Fingers in the grit, a stone against the ones beside it, and then in the sack with the rest.
    "stone": (1.30, [[("556002", 19.448, 0.14, 12, 0, 300), ("556002", 15.645, 0.10, 2, 0.18, 200), ("558472", 1.862, 0.16, 6, 0.86, 120),
                      ("556002", 14.590, 0.08, 4, 0.87, 300), ("556002", 6.036, 0.06, 8, 0.98, 300)],
                     [("556002", 42.482, 0.12, 12, 0, 300), ("556002", 6.036, 0.09, 2, 0.17, 200), ("558472", 15.082, 0.16, 6, 0.86, 120),
                      ("556002", 15.645, 0.08, 5, 0.87, 300), ("556002", 6.160, 0.07, 9, 0.99, 300)]]),
    # One stone put down beside another. There are twelve of them round a fire.
    "clack": (0.34, [[("558472", 8.359, 0.16, 4, 0, 120), ("556002", 15.648, 0.10, 0, 0.003, 200), ("556002", 6.038, 0.07, 10, 0.075, 300)],
                     [("558472", 6.501, 0.16, 5, 0, 120), ("556002", 43.521, 0.10, 0, 0.003, 200)],
                     [("558472", 15.074, 0.16, 4, 0, 120), ("556002", 45.989, 0.10, 0, 0.002, 200), ("556002", 11.681, 0.06, 9, 0.060, 300)],
                     [("558472", 7.453, 0.16, 5, 0, 120), ("556002", 42.465, 0.10, 0, 0.003, 200)],
                     [("558472", 14.092, 0.16, 4, 0, 120), ("556002", 38.756, 0.10, 1, 0.002, 200), ("556002", 15.648, 0.06, 11, 0.090, 300)],
                     [("558472", 17.035, 0.16, 5, 0, 120), ("556002", 6.038, 0.10, 0, 0.004, 200), ("556002", 43.521, 0.05, 12, 0.070, 300)]]),
    # A stone edge in green wood: a stroke on a block, what a trunk makes of it, and a little of
    # it back from the other trees.
    "chop": (0.50, [[("47547", t, 0.24, 0, 0, 90), ("54309", 135.505, 0.17, down, 0, 70, 1400, speed), ("47547", t, 0.12, 21, 0.13, 250, 1600)]
                    for t, down, speed in ((142.968, 5, 1), (196.104, 4, 0.92), (199.598, 6, 1.06), (198.254, 5, 0.96), (154.170, 6, 1.1), (184.375, 4, 0.88))]),
    # The last of the wood gives way: it creaks, and then a bit of it breaks.
    "crack": (1.10, [[("54309", 134.660, 0.44, 5, 0, 140), ("Branch-Snaps", 1.104, 0.24, 0, 0.36, 150, 7000, 0.5), ("54309", 135.505, 0.17, 6, 0.36, 70, 1400, 0.9)],
                     [("42775", 21.720, 0.60, 6, 0, 160), ("Twig-Medium", 1.873, 0.20, 0, 0.42, 150, 7000, 0.45), ("Twig-Medium", 4.387, 0.20, 9, 0.60, 200, 7000, 0.5), ("54309", 135.505, 0.17, 6, 0.42, 70, 1400, 0.8)],
                     [("42775", 26.860, 0.52, 5, 0, 160), ("Branch-Snaps", 4.791, 0.22, 1, 0.34, 150, 7000, 0.4), ("Twig-Medium", 8.967, 0.20, 8, 0.45, 200, 7000, 0.5), ("54309", 135.690, 0.17, 5, 0.34, 70, 1400, 0.9)]]),
    # Leaves and twigs through the air and onto the ground, and what goes on giving way after that.
    "crown": (3.60, [[("21933", 139.040, 1.90, 0, 0, 130), ("437356", 3.150, 2.10, 13, 1.10, 350), ("552006", 7.98, 0.14, 19, 1.35, 300), ("552006", 3.06, 0.14, 21, 1.85, 300), ("552006", 13.02, 0.30, 20, 2.45, 300)]]),
    # The trunk, on soft ground. A second one came down right after that one.
    "thud": (0.90, [[("21933", 139.800, 0.20, 2, 0, 60, 420), ("54309", 135.505, 0.17, 0, 0, 60, 1400, 0.7), ("59319", 4.14, 0.18, 13, 0.02, 200)]]),
    # A log let go of: one end of it before the other, and the grass it lands in.
    "log": (1.00, [[("59319", 11.122, 0.24, 0, 0, 60, 2600, 0.62), ("54309", 135.505, 0.17, 4, 0.004, 60, 1200, 0.7), ("59319", 11.392, 0.22, 4, 0.15, 70, 2600, 0.68), ("119765", 5.10, 0.30, 13, 0.01, 400)],
                    [("59319", 2.531, 0.20, 0, 0, 60, 2600, 0.70), ("54309", 135.690, 0.17, 4, 0.004, 60, 1200, 0.75), ("59319", 13.648, 0.20, 5, 0.12, 70, 2600, 0.62), ("119765", 12.92, 0.30, 13, 0.02, 400)]]),
    # A post into the ground: dull, with some wood in it, and grit that gives way.
    "ram": (0.60, [[("21933", 139.800, 0.20, 2, 0, 60, 420, speed), ("59319", t, 0.24, 2, 0, 60, 1100, 0.55 * speed), ("119765", grass, 0.24, 13, 0.01, 500), ("556002", 19.448, 0.14, 15, 0.02, 300)]
                   for t, grass, speed in ((11.122, 5.10, 1), (2.531, 12.92, 0.93), (13.648, 10.50, 1.07))]),
    # One log against another, and once more, more softly.
    "knock": (0.50, [[("59319", t, 0.22, 0, 0, 90, 4200, speed), ("59319", again, 0.16, 9, at, 120, 3600, speed * 1.1)]
                     for t, again, at, speed in ((11.122, 11.392, 0.085, 0.80), (2.531, 13.648, 0.070, 0.86), (13.648, 2.531, 0.100, 0.76))]),
    # Cord pulled round a stick.
    "cord": (0.60, [[("437356", t, 0.42, 0, 0, 900), ("42775", creak, 0.24, 5, 0.12, 300, None, 1.35)] for t, creak in ((3.30, 23.340), (3.82, 23.620), (4.30, 26.960), (4.62, 29.420))]),
    # A gull that takes off. Every beat of its wings is a gust, a little later than the one before, as it is seen to, and
    # softer with every beat that takes it away.
    "wings": (2.10, [[gust for n, at in enumerate((0.16, 0.42, 0.68, 0.95, 1.24, 1.57)) for gust in (
        ("sound-wind", t + 1.3 * n, 0.20, 2.2 * n, at, 150, 1200, 1, None, 0.08), ("sound-wind", t + 1.3 * n + 0.6, 0.14, 7 + 2.8 * n, at + 0.02, 1200, 5000, 1.15, None, 0.05))]
        for t in (15.0, 27.0, 52.0)]),
    # A deer that has seen somebody blows the air out of its nose, so that all the others know. It did so
    # fifteen times and more in a wood in New Jersey, at whoever had come to record a sand plant. That hums.
    "snort": (0.80, [[("33770", t, 0.66, 0, 0, 350, None, 1, t - 0.45)] for t in (435.775, 414.555, 398.915, 425.135, 402.025, 392.285)]),
    # One stride of it at full speed, from one forefoot to the other and then both of its hind feet: that is
    # when they come down in `deer-*.body`. Each is a dull thud with a bit of a step in the grass on it, and
    # those are cut already.
    "hooves": (0.62, [[piece for n, (at, down) in enumerate(((0, 0), (0.055, 2), (0.248, 1), (0.281, 3)))
                       for piece in (("21933", 139.800, 0.16, down, at, 70, 500, speed), ("step-grass", 0.5 * ((take + 3 * n) % 8) + 0.02, 0.15, down + 5, at, 180, 3200, 0.8))]
                      for take, speed in ((0, 1.35), (1, 1.5), (4, 1.25), (6, 1.42))]),
    # A spear through the air, for as long as an arm takes to throw it and a little longer: the wind, low at first and then higher.
    "swish": (0.40, [[("sound-wind", t, 0.30, 0, 0, 260, 1100, 1, None, 0.13), ("sound-wind", t + 2, 0.22, 3, 0.035, 1100, 4200, 1.1, None, 0.10)] for t in (20.0, 31.0, 47.0)]),
    # Its point into a trunk, which is a small axe, and the shaft that goes on shaking.
    "thunk": (0.50, [[("47547", t, 0.22, 0, 0, 110, None, 1.22), ("54309", 135.505, 0.15, 7, 0, 90, 1400, 1.3), ("sound-knock", 0.5 * n + 0.02, 0.34, 9, 0.012, 260, 5200, 1.55)]
                      for n, t in enumerate((142.968, 198.254, 184.375))]),
    # Into the ground: a small dull blow, the grass round it, and the shaft again.
    "stab": (0.45, [[("21933", 139.800, 0.16, 0, 0, 80, 700, speed), ("sound-step-grass", 0.5 * step + 0.02, 0.22, 7, 0, 300, None, 1.2), ("sound-knock", 0.5 * n + 0.02, 0.30, 11, 0.010, 300, 4200, 1.6)]
                     for n, (step, speed) in enumerate(((1, 1.55), (4, 1.45), (6, 1.65)))]),
    # On a rock: stone on stone, and wood that rings.
    "clatter": (0.50, [[("sound-clack", 0.34 * n, 0.16, 0, 0, 300, None, 1.25), ("sound-knock", 0.5 * n + 0.02, 0.36, 3, 0.006, 300, 6000, 1.7), ("sound-clack", 0.34 * (n + 3), 0.10, 11, 0.115, 500, None, 1.4)] for n in range(3)]),
    # All of it flat on the ground, one end before the other.
    "pole": (0.55, [[("sound-knock", 0.5 * n + 0.02, 0.30, 0, 0, 160, 4200, 1.45), ("sound-knock", 0.5 * ((n + 1) % 3) + 0.02, 0.26, 4, 0.085, 200, 4200, 1.6), ("sound-step-grass", 0.5 * n + 1.02, 0.30, 9, 0.01, 300)] for n in range(2)]),
    # Into the sea, and what it has thrown up coming down again.
    "splash": (0.95, [[("sound-step-water", 0.7 * first + 0.02, 0.66, 0, 0, 110, None, 0.92), ("sound-step-water", 0.7 * second, 0.68, 6, 0.17, 400, None, 1.1)] for first, second in ((3, 5), (1, 4))]),
    # Into a deer. Dull, short, and no more than that.
    "struck": (0.35, [[("21933", 139.800, 0.16, 0, 0, 90, 650, speed), ("sound-cord", 0.6 * n + 0.05, 0.10, 12, 0.004, 400, 2400)] for n, speed in ((0, 1.75), (2, 1.6))]),
    # And a deer on the ground: its hindquarters, the rest of it, and the grass under it.
    "collapse": (0.90, [[("21933", 139.800, 0.20, 0, 0, 60, 460, 1.2), ("21933", 139.800, 0.20, 2, 0.16, 60, 520, 1.35), ("sound-step-grass", 0.52, 0.44, 8, 0.0, 200, None, 0.75), ("sound-step-grass", 2.52, 0.44, 8, 0.15, 200, None, 0.7)]]),
    # Out of the ground, or up from it, by somebody who has got hold of it: grit, a little grass, and the wood in their hand.
    "pull": (0.55, [[("sound-stone", 1.3 * n, 0.14, 4, 0, 300), ("sound-step-grass", 0.5 * step + 0.05, 0.36, 3, 0.05, 260, None, 0.85), ("42775", creak, 0.20, 7, 0.02, 260, 3000, 1.3)] for n, (step, creak) in enumerate(((3, 23.340), (7, 26.960)))]),
    # A spade into the ground: the cut, whoever leans on it, and what gives way as they lever it up again. Somebody dug by the River Suir, and
    # somebody else in the salt of a dry lake, which is as coarse as sand.
    "dig-earth": (0.80, [[("23154", t, 0.30, 0, 0, 200, 7500, 0.78), ("21933", 139.800, 0.18, 5, 0, 70, 480, speed), ("sound-step-grass", 0.5 * step + 0.03, 0.42, 16, 0.18, 300, 5200, 0.75, None, 0.14)]
                         for t, step, speed in ((25.347, 1, 1.30), (26.086, 4, 1.20), (29.668, 6, 1.38), (31.015, 2, 1.25), (44.903, 7, 1.34), (47.896, 5, 1.16))]),
    "dig-sand": (0.80, [[("58279", t, long, 0, 0, 240, 9000, 0.80), ("21933", 139.800, 0.18, 9, 0, 70, 380, speed), ("58279", after, 0.48, 17, 0.12, 400, 7000, 0.8, None, 0.16)]
                        for t, long, after, speed in ((3.560, 0.24, 0.42, 1.15), (15.205, 0.24, 2.10, 1.25), (23.688, 0.24, 8.30, 1.08), (41.672, 0.22, 10.90, 1.20), (43.505, 0.26, 43.74, 1.12), (48.930, 0.26, 37.35, 1.28))]),
    # And what was on it, where it comes down: clods one after another, and then the last crumbs.
    "load-earth": (0.80, [[("23154", t, 0.32, 0, 0, 340, 6500, 0.75, None, 0.03), ("21933", 139.800, 0.18, 5, 0.05, 70, 420, speed), ("21933", 139.800, 0.14, 10, 0.13, 90, 600, 1.4 * speed), ("58279", crumbs, 0.42, 13, 0.16, 600, 6000, 0.8, None, 0.08)]
                          for t, crumbs, speed in ((6.800, 13.44, 1.30), (14.800, 71.62, 1.18), (22.390, 0.58, 1.40), (39.870, 24.02, 1.24))]),
    "load-sand": (1.00, [[("58279", t, 0.80, 0, 0, 300, 8500, 0.85, None, 0.02), ("21933", 139.800, 0.18, 11, 0.03, 70, 350, speed)] for t, speed in ((0.262, 1.15), (1.840, 1.25), (7.885, 1.05), (37.115, 1.2))]),
    # Fat that drips into the flames: water on hot stones, and a fire that crackles faster than any does.
    "sizzle": (1.10, [[("sound-hiss", 0.30 + 0.75 * n, 1.00, 0, 0, 1500, None, 1, None, 0.24), ("sound-fire", t, 1.30, 2, 0.12, 1800, None, 1.7, None, 0.05)] for n, t in enumerate((1.45, 26.05, 45.00))]),
    # Teeth in meat with a crust on it, and a bit of it that comes off.
    "bite": (0.42, [[("sound-cord", 0.6 * n + 0.02, 0.20, 3, 0, 700, 4200, 0.9, None, 0.05), ("sound-step-leaves", 0.5 * step + 0.05, 0.16, 0, 0.06, 900, 6500, 1.25), ("21933", 139.800, 0.12, 8, 0.10, 110, 700, 1.9)]
                    for n, step in ((0, 2), (1, 4), (3, 6))]),
    # A float, and the stone under it, into the sea: pebbles, one after another into a lake where there was nothing else to be heard.
    "plop": (0.85, [[("54816", t, 0.70, 0, 0, 150, None, speed)] for t, speed in ((33.985, 1.0), (42.040, 1.15), (58.635, 1.1))]),
    # A fish that tries what is on the hook. Those are carp that were fed from a bridge, and whoever held the microphone had it right over the water: the small round sound is the
    # mouth of one of them.
    "nibble": (0.30, [[("71134", 39.232, 0.13, 0, 0, 250)], [("71134", 43.382, 0.09, 0, 0, 250, None, 1.1)], [("71134", 31.755, 0.13, 0, 0, 250, None, 1.25)]]),
    # And one that takes it down with it. The same, only slower and so deeper, and the hollow that it leaves in the water.
    "gulp": (0.85, [[("71134", mouth, 0.30, 0, 0, 120, None, 0.62), ("54816", stone, 0.50, 2, 0.08, 110, 1500, 0.9)] for mouth, stone in ((31.750, 42.040), (53.262, 58.635))]),
    # One that fights. A large one threw itself about in a pond, once; its tail is one of those carp, over and over and softer every time, and what goes on after that are all of them
    # at the same piece of bread, where nobody says anything.
    "thrash": (1.15, [[("48684", 166.92, 0.46, 0, 0, 200), ("48684", 166.86, 0.52, 5, 0.36, 250, None, 1.2), ("71134", bread, 0.95, 9, 0.18, 250)]
                      + [("71134", 24.082 + 0.066 * (n % 2), 0.11, 2 + 2.2 * n, at, 250, None, speed * (1 + 0.05 * (n % 3))) for n, at in enumerate(beats)]
                      for bread, speed, beats in ((49.92, 1.0, (0.01, 0.17, 0.33, 0.52, 0.71)), (73.30, 1.12, (0.02, 0.14, 0.31, 0.45, 0.66)), (142.72, 0.92, (0.0, 0.19, 0.36, 0.56, 0.74)))]),
    # One that breaks the water, or is back in it: flat on it, and the hollow behind that.
    "leap": (0.80, [[("71134", 24.082, 0.14, 0, 0, 200, None, speed), ("48684", 166.90, 0.50, 3, 0.01, 200, None, speed), ("54816", stone, 0.50, 5, 0.03, 120, 1500)]
                    for stone, speed in ((42.040, 1.0), (58.635, 1.15))]),
    # One in the air, at the end of a cord: its tail, from one side to the other as it is seen to go, no two times alike, and what drips off it.
    "flap": (0.80, [[piece for n, (at, down) in enumerate(zip(beats, (8, 3, 0, 2, 7))) for fast in (speed * (1, 0.94, 1.05, 0.97, 1.09)[n],)
                     for piece in (("71134", 24.085 + 0.066 * (n % 2), 0.07, down, at, 400, None, fast), ("sound-struck", 0.02, 0.09, down + 5, at, 220, 2000, 1.5 * fast))]
                    + [("54816", 42.40, 0.34, 12, 0.34, 900)] for speed, beats in ((1.2, (0.03, 0.15, 0.27, 0.40, 0.54)), (1.35, (0.02, 0.13, 0.26, 0.38, 0.53)))]),
    # A long thin stick that has to bend, and the cord that is tied to it: a tree did so, slower, in the wind.
    "creak": (0.55, [[("42775", t, long, 0, 0, 250, None, speed)] for t, long, speed in ((21.680, 0.62, 1.55), (27.560, 0.60, 1.60), (28.800, 0.62, 1.45))]),
    "light": (1.60, [[("475879", 0.0, 1.35), ("414767", 11.0, 1.40, 4, 0.15, 200)]]),
    "hiss": (3.40, [[("hot_stones", 0.42, 3.35, 0, 0, 200)]]),
    "gull": (4.60, [[("538016", 8.36, 4.40, 0, 0, 500, 6500)], [("538016", 14.42, 4.50, 0, 0, 500, 6500)]]),
    "owl": (5.00, [[("SpottedOwl", 0.30, 4.90, 0, 0, 300)]]),
    "tap": (0.16, [[("59319", 2.55, 0.14, 0, 0, 120)]]),
}

# A heart is lower than a phone can sound. Pushed until it bends, it has the
# overtones of something that low, and those a phone can; and less of what is
# below them leaves more room for them.
HEART = {"heart-one": ("249716", 0.0, 0.30), "heart-two": ("249716", 0.505, 0.18)}

# LUFS, and the most any sample may reach. A knock on rock is nearly all peak, and
# the short ones are cut this low so that it fits.
LEVEL, SHORT_LEVEL, PEAK = -23.0, -20.0, 10 ** (-2.0 / 20)


def read(source, key, start, seconds, channels=1, low=60, high=None):
    found = sorted(p for p in source.rglob("*") if key in p.name and p.is_file())
    if not found:
        sys.exit(f"no recording with {key} in its name in {source}")
    cut = f"highpass=f={low}:poles=2" + (f",lowpass=f={high}:poles=2" if high else "")
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(found[0]), "-af", cut, "-ac", str(channels), "-ar", str(RATE),
                          "-f", "f32le", "-"], capture_output=True, check=True).stdout
    sound = np.frombuffer(raw, np.float32).reshape(-1, channels).astype(float)
    piece = sound[int(start * RATE):int((start + seconds) * RATE)]
    if len(piece) < int(seconds * RATE) - RATE // 100:
        sys.exit(f"{found[0].name} ends before {start + seconds:.1f} s")
    return piece


def heard(sound):
    """The same sound, the way an ear weighs it (ITU-R BS.1770)."""
    for f, gain, q, shelf in ((1681.974, 3.99984, 0.70718, True), (38.1355, 0, 0.50033, False)):
        k = np.tan(np.pi * f / RATE)
        if shelf:
            v = 10 ** (gain / 20); w = v ** 0.49966
            b = [v + w * k / q + k * k, 2 * (k * k - v), v - w * k / q + k * k]
        else:
            b = [1, -2, 1]
        a = [1 + k / q + k * k, 2 * (k * k - 1), 1 - k / q + k * k]
        sound = lfilter(np.array(b) / (a[0] if shelf else 1), np.array(a) / a[0], sound, axis=0)
    return sound


def loudness(sound, window=0.4):
    """LUFS: everything within ten of the loudest parts, averaged."""
    n = max(int(window * RATE), 1); x = heard(sound)
    if len(x) < n: x = np.vstack([x, np.zeros((n - len(x), x.shape[1]))])
    power = np.array([(x[i:i + n] ** 2).mean(0).sum() for i in range(0, len(x) - n + 1, n // 4)])
    loud = power[power > power.mean() * 0.1]
    return -0.691 + 10 * np.log10(loud.mean() + 1e-12)


def played(sound, speed):
    """So much faster, and that much higher."""
    return np.interp(np.arange(0, len(sound) - 1, speed), np.arange(len(sound)), sound[:, 0])[:, None]


def without(hum, sound):
    """What is left of it when as much is taken away at every pitch as there is of that in the hum."""
    n, hop = 1024, 256; window = np.hanning(n + 1)[:-1]
    def cut(x): return np.array([np.fft.rfft(x[i:i + n, 0] * window) for i in range(0, len(x) - n + 1, hop)])
    much = np.sqrt((np.abs(cut(hum)) ** 2).mean(axis=0)); parts = cut(np.pad(sound, ((n, n), (0, 0))))
    parts *= np.clip(1 - 2.2 * much / np.maximum(np.abs(parts), 1e-9), 0.02, 1)
    left = np.zeros((len(sound) + 2 * n, 1))
    for i, part in enumerate(parts): left[i * hop:i * hop + n, 0] += np.fft.irfft(part, n) * window
    return left[n:-n] / 1.5


def fade(sound, into, out):
    n, m = int(into * RATE), int(out * RATE); sound = sound.copy()
    if n: sound[:n] *= np.sin(np.linspace(0, np.pi / 2, n))[:, None] ** 2
    if m: sound[-m:] *= np.cos(np.linspace(0, np.pi / 2, m))[:, None] ** 2
    return sound


def endless(sound, turning):
    """What comes after the end is laid over the beginning, one rising as the
    other falls, so that going round is only going on."""
    n = int(turning * RATE); t = np.linspace(0, np.pi / 2, n)[:, None]; body = sound[:-n].copy()
    body[:n] = body[:n] * np.sin(t) + sound[-n:] * np.cos(t)
    return body


def level(sound, wanted, window=0.4):
    """At one loudness, and never past the top: the few samples that would be are
    bent back rather than cut off. That makes it quieter again, so it is measured
    afterwards, and made up for, until it is as loud as it was meant to be."""
    knee = PEAK * 0.7; bent = sound
    for _ in range(30):
        short = wanted - loudness(bent, window)
        if abs(short) < 0.05: return bent
        sound = sound * 10 ** (short / 20); size = np.abs(sound)
        bent = np.where(size > knee, np.sign(sound) * (knee + (PEAK - knee) * np.tanh((size - knee) / (PEAK - knee))), sound)
    sys.exit(f"cannot be made {wanted} LUFS loud: {short:.1f} dB are missing")


def write(name, sound, out, bits):
    with tempfile.TemporaryDirectory() as room:
        plain, back = pathlib.Path(room) / "a.wav", pathlib.Path(room) / "b.wav"; path = out / f"sound-{name}.m4a"
        wavfile.write(plain, RATE, (np.clip(sound, -1, 1) * 32767).astype(np.int16))
        subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", str(bits), "-q", "127", "-s", "2", str(plain), str(path)], check=True)
        # A lossy file may begin late or end early, and a recording that goes
        # round would then stumble once every time.
        subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16", str(path), str(back)], check=True)
        kept = wavfile.read(back)[1].reshape(-1, sound.shape[1])
        if len(kept) != len(sound): sys.exit(f"{path.name}: {len(kept)} samples came back of {len(sound)}")
    print(f"{path.name:26s} {len(sound) / RATE:6.2f} s  {loudness(sound):6.1f} LUFS  peak {20 * np.log10(np.abs(sound).max()):5.1f} dB  {path.stat().st_size / 1024:5.0f} KB")


def main():
    source, out, only = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), set(sys.argv[3:])
    for name, (key, start, seconds, turning, channels, low) in ENDLESS.items():
        if only and name not in only: continue
        write(name, level(endless(read(source, key, start, seconds + turning, channels, low), turning), LEVEL), out, 112000 if channels == 2 else 72000)
    for name, (length, takes) in SHORT.items():
        if only and name not in only: continue
        room = int(length * RATE); laid = []
        for pieces in takes:
            take = np.zeros((room, 1))
            for piece in pieces:
                key, start, seconds, down, at, low, high, speed, quiet, rises = (*piece, *(0, 0, 60, None, 1, None, 0.004)[len(piece) - 3:])
                part = read(source, key, start, seconds, 1, low, high)
                if quiet is not None: part = without(read(source, key, quiet, 0.4, 1, low, high), part)
                part = fade(part, rises, min(seconds * 0.45, 0.6))
                if speed != 1: part = played(part, speed)
                part = part / np.sqrt((heard(part) ** 2).mean()) * 10 ** (-down / 20)
                i = int(at * RATE); part = part[:room - i]; take[i:i + len(part)] += part
            laid.append(level(take, SHORT_LEVEL, window=0.1))
        write(name, np.concatenate(laid), out, 96000)
    for name, (key, start, seconds) in HEART.items():
        if only and name not in only: continue
        beat = read(source, key, start, seconds, 1, 30); beat = between(110, np.tanh(beat / np.abs(beat).max() * 12), 900)
        write(name, level(fade(beat, 0.003, seconds * 0.5), SHORT_LEVEL, window=0.1), out, 96000)


def between(low, sound, high, q=0.7071):
    """What lies between those two, in hertz."""
    for f, way in ((low, -1), (high, 1)):
        w = 2 * np.pi * f / RATE; a = np.sin(w) / (2 * q); c = np.cos(w); b = (1 - way * c) / 2
        sound = lfilter(np.array([b, way - c, b]) / (1 + a), np.array([1 + a, -2 * c, 1 - a]) / (1 + a), sound, axis=0)
    return sound


if __name__ == "__main__":
    main()
