"""The colours of the coat, and how high and how rough every point of it is.

Which colour lies where was read off photographs of whitetails and off the scan. The borders are ragged along the hair,
and the real hair's pattern goes on top. After that comes what the scan shows of the face, then the skull, the ears,
hooves, antlers and eyes.

There is one picture. It is painted for the buck, and the doe's skin has the same places in it.
"""
import numpy as np
from scipy.ndimage import distance_transform_edt, gaussian_filter, map_coordinates

import glb
import mesh

CLOUD = np.random.default_rng(11).standard_normal((64, 64, 64)).astype(np.float32)      # what all the noise is made of


def rgb(red, green, blue):
    return np.array([red, green, blue], np.float32)


WHITE = rgb(228, 221, 210)
LIGHT = rgb(0.3, 0.59, 0.11)        # how much each of the three has to do with how light a colour is


def smooth(start, end, x):
    return mesh.smooth(start, end, x, np.float32)


def mix(one, other, share):
    """The one colour, and as much of the other in it as `share` says for every point."""
    return one * (1 - share[:, None]) + other * share[:, None]


def noise(places, cell, seed):
    """Smooth noise in space, about -1 to 1."""
    return map_coordinates(CLOUD, (places / cell + seed * 17.31).T, order=1, mode="grid-wrap", prefilter=False)


def streaks(places, ways, cell, length, count, seed):
    """Noise drawn out along the hair."""
    total = np.zeros(len(places), np.float32)
    for step in (np.linspace(-0.5, 0.5, count) * length).tolist():
        total += noise(places + ways * step, cell, seed)
    return total / float(np.sqrt(count)) * 1.35


def paint(animal, hair, openness, scan, antler, scan_file):
    """The picture of the coat, and as pictures too how high and how rough every point is."""
    coat = Coat(animal, hair)
    scanned = colours_of(scan, scan_file)
    brown(coat)
    white(coat)
    tail(coat)
    glands(coat)
    strands(coat)
    face(coat, scanned)
    skull(coat)
    ear(coat, "L")
    ear(coat, "R")
    hooves(coat)
    antlers(coat, antler, scanned)
    eyes(coat)
    folds(coat, openness.share)
    return coat.pictures()


def colours_of(scan, scan_file):
    """A function that gives, for places near the scan, its colours where it is closest, and how far away that is."""
    surface = mesh.Surface(scan.points.astype(float), scan.faces)
    uv = scan.uv.astype(float)
    picture = np.asarray(glb.File(scan_file).pictures()[0])

    def scanned(places):
        triangle, shares, away = surface.closest(places)
        there = (uv[scan.faces[triangle]] * shares[..., None]).sum(1)
        return mesh.pick(picture, there).astype(np.float32), away
    return scanned


class Coat:
    """The picture while it is painted. Every list has a row for each point of the picture that lies on the deer."""

    def __init__(self, animal, hair):
        self.animal = animal
        self.names = animal.names.tolist()
        self.painted = hair.triangle >= 0
        self.triangle = hair.triangle[self.painted]
        self.shares = hair.shares[self.painted]
        self.corners = animal.faces[self.triangle]
        self.detail = hair.pattern[self.painted].astype(np.float32)

        # Where it is and which way the skin faces. `outward` is away from the middle of the body.
        self.place = self.there(animal.points)
        self.x, self.y, self.z = self.place.T
        self.facing = self.there(mesh.normals(animal.points, animal.faces))
        self.facing /= np.linalg.norm(self.facing, axis=1, keepdims=True)
        self.outward = self.facing[:, 0] * np.sign(self.x)
        self.up = self.facing[:, 1]
        self.ahead = self.facing[:, 2]

        # Strands along the hair, large soft patches, and what makes the borders ragged.
        way = self.there(hair.ways)
        way /= np.linalg.norm(way, axis=1, keepdims=True).clip(1e-6)
        self.long = streaks(self.place, way, 0.0032, 0.026, 9, 1)
        self.fine = streaks(self.place, way, 0.0017, 0.014, 7, 2)
        self.soft = noise(self.place, 0.045, 3) * 0.6 + noise(self.place, 0.11, 4) * 0.5
        self.ragged = 0.55 * self.long + 0.35 * noise(self.place, 0.012, 5)

        # What of the body it belongs to, and how much.
        self.weights = animal.weights / animal.weights.sum(1, keepdims=True)
        self.head = self.held("head", "jaw")
        self.ears = self.held("earL", "earR")
        self.neck = self.held("neck1", "neck2", "neck3")
        self.trunk = self.held("hips", "loin", "back", "chest", "scapulaL", "scapulaR")
        self.tail = self.held("tail1", "tail2")
        self.arm = self.held("humerusL", "humerusR")
        self.fore = self.held(
            "radiusL", "radiusR", "foreL", "foreR", "forepasternL", "forepasternR", "forehoofL", "forehoofR")
        self.thigh = self.held("femurL", "femurR", "tibiaL", "tibiaR")
        self.hind = self.held("hindL", "hindR", "hindpasternL", "hindpasternR", "hindhoofL", "hindhoofR")
        (_, skin), (antlers, both), (eyes, _) = animal.parts.tolist()
        self.skin = self.triangle < skin
        self.antler = (self.triangle >= antlers) & (self.triangle < antlers + both)
        self.eye = self.triangle >= eyes
        self.hoof = self._on_a_hoof()[self.triangle]

    def _on_a_hoof(self):
        """The triangles of those pieces of the layout that are large and close to the ground."""
        points, faces = self.animal.points, self.animal.faces
        piece = mesh.pieces(faces, self.animal.corners, self.animal.uv)
        found = np.zeros(len(faces), bool)
        for k in np.unique(piece):
            own = piece == k
            if own.sum() > 300 and points[faces[own]].mean((0, 1))[1] < 0.05:
                found |= own
        return found

    def there(self, values):
        """What lies at every point, out of what the corners of its triangle have."""
        values = np.asarray(values, np.float32).reshape(len(self.animal.points), -1)
        return (values[self.corners] * self.shares[..., None]).sum(1)

    def held(self, *bones):
        """How much those bones together hold every point."""
        return self.there(self.weights[:, [self.names.index(bone) for bone in bones]].sum(1))[:, 0]

    def joint(self, bone):
        return self.animal.joints[self.names.index(bone)].tolist()

    def lay(self, colour, share):
        """Paints over what is there."""
        self.colour = mix(self.colour, colour, share)

    def blurred(self, values, some, width):
        """What some of the points have, run into each other in the picture. All around them it is 0."""
        picture = np.zeros(self.painted.shape + values.shape[1:], np.float32)
        row, column = (index[some] for index in np.nonzero(self.painted))
        picture[row, column] = values
        if values.ndim == 1:
            return gaussian_filter(picture, width)[row, column]
        return np.stack([gaussian_filter(picture[..., k], width)[row, column] for k in range(values.shape[1])], -1)

    def pictures(self):
        """The colours run on beyond the edge of every piece, so that no black shows at the seams."""
        row, column = distance_transform_edt(~self.painted, return_distances=False, return_indices=True)

        def filled(values):
            picture = np.zeros(self.painted.shape + values.shape[1:], np.float32)
            picture[self.painted] = values
            return picture[row, column]

        return dict(
            colour=filled(self.colour).clip(0, 255).astype(np.uint8),
            height=filled(self.height).astype(np.float16), rough=filled(self.rough).astype(np.float16))


# ---- the body --------------------------------------------------------------------------------------------------------

def brown(coat):
    """Grey-brown on the flanks, dark along the spine, warmer and lighter low down and on the legs."""
    y, ragged, legs = coat.y, coat.ragged, np.maximum(coat.fore, coat.hind)
    low = smooth(0.70, 0.57, y + 0.012 * ragged + 0.02 * coat.soft)
    low = low * smooth(0.1, 0.5, coat.trunk + coat.thigh + coat.arm)
    spine = smooth(0.45, 1.0, coat.up + 0.10 * ragged + 0.10 * coat.soft) * (1 - 0.6 * coat.head)
    lower = smooth(0.62, 0.42, y + 0.015 * ragged)
    lower = lower * np.maximum(legs, np.maximum(coat.arm, coat.thigh) * 0.8).clip(0, 1)
    coat.colour = rgb(124, 101, 79)
    coat.lay(rgb(146, 119, 90), low * 0.85)
    coat.lay(rgb(112, 93, 75), (coat.neck * 0.8).clip(0, 1))
    coat.lay(rgb(84, 68, 55), spine * 0.85 * (1 - coat.fore - coat.hind).clip(0, 1))
    coat.lay(rgb(146, 113, 80), lower)
    # The front of the fore legs is a little darker, and all four are paler towards the hooves.
    coat.lay(rgb(120, 90, 64), smooth(0.35, 0.95, coat.ahead + 0.2 * ragged) * coat.fore * 0.55)
    coat.lay(rgb(164, 134, 100), smooth(0.30, 0.06, y) * legs * 0.55)
    # The chest between the fore legs is dark.
    chest = smooth(0.25, 0.8, coat.ahead + 0.15 * ragged) * smooth(0.50, 0.60, y) * smooth(0.80, 0.66, y)
    coat.lay(rgb(88, 70, 56), chest * smooth(0.3, 0.8, coat.trunk + coat.neck) * 0.8)


def white(coat):
    """The belly, the armpits, the inside of the legs, and the rump beside the tail."""
    y, z, ragged = coat.y, coat.z, coat.ragged
    edge = 0.16 * ragged + 0.05 * coat.soft
    # From the side hardly any of the belly's white is to be seen: it begins where the skin faces the ground, and comes up
    # only at the groin and behind the elbows.
    higher = 0.24 * np.maximum(smooth(-0.32, -0.50, z), smooth(-0.14, 0.02, z))
    belly = smooth(0.60, 0.86, -coat.up + edge + higher) * smooth(-0.62, -0.50, z) * smooth(0.075, 0.01, z + 0.02 * ragged)
    belly = belly * smooth(0.40, 0.8, coat.trunk + coat.thigh + coat.arm) * smooth(0.47, 0.50, y)
    hind = smooth(0.22, 0.55, -coat.outward + edge) * (coat.thigh + 0.9 * coat.hind).clip(0, 1)
    hind = hind * smooth(0.36, 0.46, y + 0.03 * ragged)
    fore = smooth(0.25, 0.6, -coat.outward + edge) * (coat.fore + coat.arm).clip(0, 1)
    fore = fore * smooth(0.27, 0.42, y + 0.03 * ragged) * 0.92
    rump = smooth(0.55, 0.85, -coat.ahead + edge) * smooth(0.098, 0.055, np.abs(coat.x) + 0.012 * ragged)
    rump = rump * smooth(0.50, 0.58, y) * smooth(0.850, 0.800, y + 0.008 * ragged) * (1 - coat.tail).clip(0, 1)
    coat.white = np.maximum.reduce([belly, hind, fore, rump])
    coat.lay(WHITE, coat.white * 0.95)
    # Pale where the flanks turn under.
    pale = smooth(-0.30, 0.34, -coat.up + 0.10 * ragged + 0.10 * coat.soft) * smooth(0.35, 0.8, coat.trunk)
    coat.lay(rgb(172, 146, 114), pale * smooth(0.70, 0.60, y) * (1 - coat.white) * 0.62)


def tail(coat):
    """Brown above, white at the edges and all of it below."""
    root = coat.joint("tail1")[2]
    tip = float(coat.animal.ends[coat.names.index("tail2")][2])
    along = ((coat.z - root) / (tip - root)).clip(0, 1)
    own = smooth(0.35, 0.75, coat.tail)
    above = smooth(0.22, 0.50, coat.up + 0.16 * coat.ragged) * smooth(1.02, 0.86, along + 0.05 * coat.ragged)
    coat.lay(WHITE, own)
    coat.lay(rgb(104, 78, 56) * (1 - 0.42 * smooth(0.25, 0.8, along))[:, None], own * above)
    coat.white = np.maximum(coat.white * (1 - own), own * (1 - above))


def glands(coat):
    """The dark tuft on the inside of the hock, the small white one on the outside of the shank, and the dew claws."""
    y, z, ragged = coat.y, coat.z, coat.ragged
    _, high, deep = coat.joint("hindL")
    hock = np.exp(-(((y - high - 0.004) / 0.026) ** 2 + ((z - deep - 0.004) / 0.022) ** 2) * 1.2)
    hock = hock * smooth(0.0, 0.4, -coat.outward) * coat.hind.clip(0, 1) * 1.2
    coat.lay(rgb(74, 46, 30), smooth(0.25, 0.7, hock + 0.12 * ragged))
    coat.white = coat.white * (1 - smooth(0.25, 0.7, hock))
    shank = np.exp(-(((y - 0.235) / 0.020) ** 2 + ((z + 0.632) / 0.011) ** 2))
    shank = shank * smooth(0.2, 0.6, coat.outward) * smooth(0.2, 0.6, coat.hind)
    coat.lay(rgb(214, 200, 180), smooth(0.35, 0.7, shank + 0.08 * ragged) * 0.85)
    for leg, bone in ((coat.fore, "forepasternL"), (coat.hind, "hindpasternL")):
        behind = smooth(-0.014, -0.022, z - coat.joint(bone)[2])
        claws = smooth(0.3, 0.6, leg) * np.exp(-((y - 0.058) / 0.0105) ** 2) * behind
        coat.lay(rgb(50, 43, 39), smooth(0.25, 0.6, claws))


def strands(coat):
    """The pattern of the real hair, and strands: both weaker where it is white and down the legs."""
    shin = (coat.fore + coat.hind + 0.35 * coat.thigh * smooth(0.56, 0.44, coat.y)).clip(0, 1)
    strength = np.where(coat.white > 0.5, 0.40, 1.0) * (1 - 0.60 * shin)
    coat.pattern = 1 + coat.detail * strength[:, None] * 1.12
    coat.line = (0.050 * coat.long + 0.040 * coat.fine) * (1 - 0.35 * coat.white) * (1 - 0.3 * shin)
    coat.colour = coat.colour * coat.pattern * (1 + coat.line + 0.045 * coat.soft * (1 - coat.white))[:, None]
    coat.height = coat.detail @ LIGHT * 3.0 * strength + 0.30 * coat.long + 0.22 * coat.fine
    coat.rough = np.full(len(coat.y), 0.86, np.float32)


# ---- the head --------------------------------------------------------------------------------------------------------

def face(coat, scanned):
    """The scan's own colours wherever its surface is close. Further off only its soft colour, which runs over into the
    coat."""
    near = coat.skin & (coat.y > 0.93) & (coat.z > 0.20) & (coat.ears < 0.6)
    place, ragged, ears = coat.place[near], coat.ragged[near], coat.ears[near]
    y, z = place[:, 1], place[:, 2]
    colour, away = scanned(place.astype(float))
    colour = colour * 1.16
    light = colour @ LIGHT
    cap = np.min([np.linalg.norm(place - dome[:3], axis=1) for dome in coat.animal.domes], 0)
    close = smooth(0.0075, 0.0035, away) * smooth(0.285, 0.335, z + 0.25 * (y - 1.10).clip(-0.2, 0) + 0.006 * ragged)
    close = close * (1 - smooth(0.12, 0.4, ears)) * smooth(0.016, 0.026, cap + 0.002 * ragged)
    on_nose, bumps, skin = nose(coat, near, light)
    colour = mix(colour, skin, on_nose)

    share = smooth(0.050, 0.030, away) * (1 - on_nose)
    around = coat.blurred(share, near, 9)
    soft = coat.blurred(colour * share[:, None], near, 9) / around.clip(1e-3)[:, None]
    far = smooth(0.02, 0.3, around) * smooth(0.945, 1.02, y + 0.35 * (z - 0.27) + 0.008 * ragged)
    far = far * (1 - smooth(0.1, 0.35, ears)) * smooth(0.012, 0.022, cap)
    far = far * smooth(-0.75, -0.05, coat.ahead[near] + 0.15 * ragged)
    strength = np.where(smooth(130, 185, soft @ LIGHT) > 0.5, 0.45, 1.0)
    soft = soft * 1.06 * (1 + coat.detail[near] * strength[:, None] * 1.05) * (1 + coat.line[near])[:, None]
    coat.colour[near] = mix(mix(coat.colour[near], soft, far), colour, close)
    coat.rough[near] = coat.rough[near] * (1 - on_nose * close) + 0.34 * on_nose * close

    even = coat.blurred(light, near, 7) / coat.blurred(np.ones(len(light)), near, 7).clip(1e-3)
    height = 3.0 * (light / even.clip(1) - 1) * (1 - 0.4 * on_nose) + 0.12 * coat.fine[near] + 0.35 * on_nose * bumps
    coat.height[near] = coat.height[near] * (1 - close) + close * height
    coat.left = np.zeros(len(coat.y), np.float32)           # how much of the painted coat is still seen round the face
    coat.left[near] = 1 - close


def nose(coat, near, light):
    """How much of these points is the nose, the small bumps on it, and its dark skin with the nostrils in it."""
    aside, y, z = np.abs(coat.x[near]), coat.y[near], coat.z[near]
    ragged = coat.ragged[near] * 0.0007
    share = smooth(0.5365, 0.5405, z - 1.30 * (y - 1.0535).clip(0, None) + ragged)
    share = share * smooth(-0.0012, 0.0018, y - (1.0205 + 0.0205 * (aside / 0.022) ** 1.6) + ragged)
    share = share * smooth(0.0305, 0.0280, aside)
    share = smooth(0.25, 0.75, coat.blurred(share, near, 1.6))
    bumps = noise(coat.place[near], 0.0016, 7)
    slit = ((aside - 0.0212) / 0.0066) ** 2 + ((y - 1.0535 - 0.25 * (aside - 0.0212)) / 0.0050) ** 2
    slit = np.exp(-(slit + ((z - 0.549) / 0.011) ** 2))
    skin = rgb(30, 27, 28) * (0.80 + 0.25 * (light / 110).clip(0.3, 1.6) + 0.10 * bumps)[:, None]
    skin = skin * (1 - 0.72 * slit.clip(0, 1))[:, None]
    return share, bumps, skin


def skull(coat):
    """Under the antlers, where the scan's own colours are not seen."""
    on = coat.skin & (coat.head > 0.4) & (coat.y > 1.12) & (coat.left > 0) & (coat.ears < 0.5)
    crown = rgb(112, 78, 54) * coat.pattern[on] * (1 + coat.line[on])[:, None]
    share = coat.left[on] * smooth(1.12, 1.16, coat.y[on]) * smooth(0.27, 0.33, coat.z[on])
    coat.colour[on] = mix(coat.colour[on], crown, share)


def ear(coat, side):
    """Outside grey-brown, darker at the tip and along the edge. Inside white hair, less of it in the middle, and dark
    at the root, the rim and the tip."""
    bone, held = coat.names.index("ear" + side), coat.held("ear" + side)
    on = coat.skin & (held > 0.25)
    ragged, pattern = coat.ragged[on], coat.pattern[on]

    # How far along the ear, and how far from its edge: 1 is half way across.
    root = coat.animal.joints[bone]
    way = coat.animal.ends[bone] - root
    length = np.linalg.norm(way)
    way = way / length
    opening = np.array([0.35 if side == "L" else -0.35, 0.05, 1.0])
    opening = opening - way * (opening @ way)
    opening /= np.linalg.norm(opening)
    place = coat.place[on] - root
    along = place @ way / length
    across = place @ np.cross(way, opening)
    steps = np.arange(0, 1.31, 0.05)
    first, last = np.zeros(len(steps)), np.zeros(len(steps))
    for k, step in enumerate(steps):
        there = across[np.abs(along - step) < 0.05]
        if len(there) > 30:
            first[k], last[k] = np.percentile(there, (1, 99))
    first, last = np.interp(along, steps, first), np.interp(along, steps, last)
    edge = ((across - first) / (last - first).clip(1e-4)).clip(0, 1)
    edge = np.minimum(edge, 1 - edge) * 2

    outside = rgb(104, 90, 77) * (1 - 0.42 * smooth(0.62, 1.0, along + 0.05 * ragged))[:, None]
    outside = outside * (1 - 0.30 * smooth(0.22, 0.0, edge + 0.05 * ragged))[:, None]
    hair = (0.15 + 0.85 * smooth(0.75, 0.25, edge + 0.18 * ragged)) * smooth(1.0, 0.75, along)
    inside = mix(rgb(168, 132, 108), rgb(226, 219, 209), hair * smooth(0.02, 0.20, along + 0.04 * ragged))
    inside = mix(inside, rgb(118, 92, 72), smooth(0.12, -0.02, along + 0.04 * ragged))
    inside = mix(inside, rgb(120, 86, 70), smooth(0.55, 0.9, edge) * smooth(0.45, 0.1, along) * 0.7)
    inside = mix(inside, rgb(64, 54, 48), smooth(0.10, 0.02, edge + 0.02 * ragged))
    inside = mix(inside, rgb(84, 72, 64), smooth(0.86, 1.0, along + 0.03 * ragged))

    inner = smooth(-0.15, 0.25, coat.facing[on] @ opening + 0.10 * ragged)
    colour = mix(outside * pattern, inside * (1 + 0.45 * (pattern - 1)), inner)
    colour = colour * (1 + 0.9 * coat.line[on] + 0.10 * inner * coat.long[on])[:, None]
    coat.colour[on] = mix(coat.colour[on], colour, smooth(0.15, 0.6, held[on]))


# ---- hooves, antlers, eyes -------------------------------------------------------------------------------------------

def hooves(coat):
    """Dark horn below, and hair above its edge."""
    on = coat.hoof
    hair = smooth(0.040, 0.056, coat.y[on] + 0.004 * coat.ragged[on])
    coat.colour[on] = mix(rgb(46, 41, 38), rgb(108, 86, 64), hair) * (1 + 0.05 * coat.fine[on])[:, None]
    coat.rough[on] = 0.55
    coat.height[on] *= 0.3


def antlers(coat, antler, scanned):
    """The scan's own colours. The left antler is the right one mirrored, with its corners the other way round."""
    on, count = coat.antler, len(antler.faces)
    triangle = coat.triangle[on] - coat.animal.parts[1][0]
    shares = coat.shares[on]
    left = triangle >= count
    triangle = np.where(left, triangle - count, triangle)
    shares = np.where(left[:, None], shares[:, ::-1], shares)
    colour, _ = scanned((antler.points[antler.faces[triangle]] * shares[..., None]).sum(1))
    colour = colour * 1.12
    light = colour @ LIGHT
    even = coat.blurred(light, on, 9) / coat.blurred(np.ones(len(light)), on, 9).clip(1e-3)
    coat.colour[on] = colour
    coat.rough[on] = 0.52
    coat.height[on] = 2.2 * (light / even.clip(1) - 1)


def eyes(coat):
    """A dark brown iris with rays in it, a wide pupil, and dark skin all round."""
    on, size = coat.eye, len(coat.painted)
    row, column = (index[on] for index in np.nonzero(coat.painted))
    x, y, radius = coat.animal.eye
    aside = ((column + 0.5) / size - x) / radius
    down = ((row + 0.5) / size - y) / radius
    away, angle = np.hypot(aside, down), np.arctan2(down, aside)
    rays = 0.5 + 0.5 * np.sin(angle * 46 + 3 * np.sin(angle * 7))
    iris = rgb(46, 29, 19) * (0.72 + 0.45 * rays * smooth(0.1, 0.5, away))[:, None]
    iris = mix(iris, rgb(20, 13, 10), smooth(0.42, 0.58, away))
    colour = mix(rgb(44, 34, 30), iris, smooth(0.62, 0.54, away))
    pupil = smooth(1.12, 0.86, np.hypot(aside / 0.46, down / 0.27))
    coat.colour[on] = mix(colour, rgb(6, 6, 9), pupil)
    coat.rough[on] = 0.06
    coat.height[on] = 0


def folds(coat, openness):
    """Soft shading where the skin is less open to the light."""
    share = 0.62 + 0.38 * coat.there(openness)[:, 0].clip(0, 1) ** 0.8
    share[coat.eye | coat.antler] = 1
    coat.colour = coat.colour * share[:, None]
