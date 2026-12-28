"""Finds room in the picture for the antler, the skull caps and the eye, and puts buck and doe together: skin, antlers
and eyes, all with one picture and all hung on the bones."""
import numpy as np
from scipy.ndimage import binary_dilation
from scipy.signal import fftconvolve

import mesh
from antlers import BEAM, FOOT
from figure import rx, ry, rz

CAP = 90                            # the triangles of a dome where an antler was


class Room:
    """What is still free in the picture, looked at in half its size."""

    SIZE = 1024
    GAP = 3                         # points that stay free round everything

    def __init__(self, corners, uv):
        triangle, _ = mesh.lay(corners, uv, self.SIZE)
        self.taken = binary_dilation(triangle >= 0, iterations=4)
        self.taken[:3] = self.taken[-3:] = self.taken[:, :3] = self.taken[:, -3:] = True

    def place(self, shape, faces, scales, turns=(0.0,)):
        """Finds the first scale and turn at which a flat shape fits in somewhere, and takes that room.

        Gives the way from the shape's own measure into the picture.
        """
        for scale in scales:
            for turn in turns:
                c, s = np.cos(turn), np.sin(turn)
                turned = np.array([[c, -s], [s, c]]).T
                points = shape @ turned * scale
                low = points.min(0)
                points = points - low + self.GAP + 1
                wide, tall = np.ceil(points.max(0)).astype(int) + self.GAP + 2
                if max(wide, tall) >= self.SIZE:
                    continue
                needed = binary_dilation(covered(points, faces, max(wide, tall)), iterations=self.GAP)[:tall, :wide]
                # Every free place has 0 in this but for rounding, and that decides which one is taken. With another
                # version of scipy it can be another one: the picture still fits, but only the bodies of the same run.
                clash = fftconvolve(self.taken.astype(np.float32), needed[::-1, ::-1].astype(np.float32), mode="valid")
                y, x = np.unravel_index(clash.argmin(), clash.shape)
                if clash[y, x] < 0.5:
                    self.taken[y:y + tall, x:x + wide] |= needed
                    return lambda points: (points @ turned * scale - low + self.GAP + 1 + [x, y]) / self.SIZE
        raise ValueError("no room left in the picture")

    def disc(self, radius, shares):
        """A disc round the origin, as wide as one of these shares of the picture for each unit."""
        angle = np.linspace(0, 2 * np.pi, 25)[:-1]
        points = np.concatenate([[[0, 0]], np.stack([np.cos(angle), np.sin(angle)], 1) * radius])
        faces = np.array([[0, k + 1, (k + 1) % 24 + 1] for k in range(24)])
        return self.place(points, faces, [self.SIZE * share for share in shares])


def covered(points, faces, size):
    """Which points of a picture `size` across the triangles cover."""
    found = np.zeros((size, size), bool)
    for face in faces:
        a, b, c = points[face]
        steps = int(max(np.linalg.norm(b - a), np.linalg.norm(c - a), np.linalg.norm(c - b)) * 1.6) + 1
        i, j = np.meshgrid(np.arange(steps + 1), np.arange(steps + 1), indexing="ij")
        half = i + j <= steps
        u, v = (i[half] / steps)[:, None], (j[half] / steps)[:, None]
        column, row = (a[None] * (1 - u - v) + b[None] * u + c[None] * v).astype(int).clip(0, size - 1).T
        found[row, column] = True
    return found


def finished(buck, doe, antler):
    """Both animals as they are drawn.

    `parts` says at which triangle the skin, the antlers and the eyes begin, and how many each of them has, and `capped`
    which triangles of the skin are the skull caps.
    """
    uv, antler_uv, eye, capped = arranged(buck, antler)
    right, burr = seated(antler, buck.domes[buck.domes[:, 0] < 0][0])
    # The other one is the same mirrored, a little smaller and turned a little.
    middle = right[burr].mean(0) * [-1, 1, 1]
    lean = ry(np.radians(3.5)) @ rx(np.radians(-3)) @ rz(np.radians(-2))
    left = (right * [-1, 1, 1] - middle) @ lean.T * 0.97 + middle
    antlers = ((right, antler.faces, antler.corners), (left, antler.faces[:, ::-1], antler.corners[:, ::-1]))
    return (
        joined(buck, ruffled(buck), uv, antlers, antler_uv, eye, capped),
        joined(doe, doe.points, uv, (), antler_uv[:0], eye, capped))


def arranged(skin, antler):
    """Where in the picture skin, antler and eye are; of the eye the middle and how far it is from there to its edge. And
    which triangles are the skull caps."""
    corners, uv = skin.corners, skin.uv.copy()
    piece = mesh.pieces(skin.faces, corners, uv)
    caps = [k for k in np.unique(piece) if (piece == k).sum() == CAP]
    room = Room(corners[~np.isin(piece, caps)], uv)
    # Points to a metre in half the picture: at best there are ten to a centimetre in the whole one.
    sizes = [Room.SIZE / 2 * share for share in (0.98, 0.92, 0.86, 0.80, 0.74, 0.68, 0.62, 0.56)]
    antler_uv = antler.uv * [1, -1]
    antler_uv = room.place(antler_uv, antler.corners, sizes, np.radians(np.arange(0, 360, 15)))(antler_uv)
    for cap in caps:
        own = np.unique(corners[piece == cap])
        middle = (uv[own].min(0) + uv[own].max(0)) / 2
        uv[own] = room.disc(0.030, (0.9, 0.7, 0.55, 0.45, 0.35))(uv[own] - middle)
    pupil, edge = room.disc(1.0, (0.035, 0.030, 0.025, 0.02))(np.array([[0, 0], [1.0, 0]]))
    return uv, antler_uv, np.array([*pupil, edge[0] - pupil[0]]), np.isin(piece, caps)


def seated(antler, dome):
    """The antler set down on the skull: the middle of its burr a little below the middle of the skull cap."""
    burr = (antler.points - FOOT) @ BEAM < 0.007
    middle, up = dome[:3], dome[3:6]
    return antler.points + (middle - 0.0075 * up - antler.points[burr].mean(0)), burr


def ruffled(buck):
    """The hair round the burrs stands up against them."""
    points = buck.points
    held = buck.weights.sum(1)
    head, ears = (buck.weights[:, np.isin(buck.names, own)].sum(1) / held for own in ("head", ("earL", "earR")))
    middle, up = np.split(buck.domes[buck.domes[:, 0] < 0][0][:6], 2)
    for side in ([1, 1, 1], [-1, 1, 1]):
        way = points - middle * side
        height = way @ (up * side)
        away = np.linalg.norm(way - np.outer(height, up * side), axis=1)
        ring = np.exp(-((away - 0.021) / 0.0085) ** 2) * (np.abs(height) < 0.03)
        share = ring * (head > 0.3) * (1 - np.clip(2 * ears, 0, 1))
        points = points + (0.0055 * share)[:, None] * (up * side)
    return points


def joined(skin, points, uv, antlers, antler_uv, eye, capped):
    """One mesh out of skin, antlers and eyes. Antlers and eyes hang on the head alone."""
    head = (skin.names == "head").astype(float)
    faces, corners, weights = [skin.faces], [skin.corners], [skin.weights]
    points, uv = [points], [uv, antler_uv, looking(skin.eyes, eye)]
    first_uv = len(uv[0])
    for own_points, own_faces, own_corners in (*antlers, (skin.eyes, skin.eye_faces, skin.eye_faces + len(antler_uv))):
        faces.append(own_faces + sum(map(len, points)))
        corners.append(own_corners + first_uv)
        weights.append(np.repeat(head[None], len(own_points), 0))
        points.append(own_points)
    counts = [len(faces[0]), sum(map(len, faces[1:-1])), len(faces[-1])]
    return dict(
        points=np.concatenate(points), faces=np.concatenate(faces),
        corners=np.concatenate(corners), uv=np.concatenate(uv), weights=np.concatenate(weights),
        names=skin.names, parents=skin.parents, joints=skin.joints, ends=skin.ends,
        domes=skin.domes, parts=np.stack([np.cumsum([0] + counts[:-1]), counts], 1), eye=eye, capped=capped)


def looking(eyes, eye):
    """The places of the eyes in the picture. The pupil is where they look: aside, a little down, and ahead."""
    uv = np.zeros((len(eyes), 2))
    for sign in (1, -1):
        own = eyes[:, 0] * sign > 0
        ahead = np.array([sign * 0.86, -0.02, 0.50])
        ahead /= np.linalg.norm(ahead)
        up = np.array([0, 1.0, 0]) - ahead * ahead[1]
        up /= np.linalg.norm(up)
        way = eyes[own] - 0.5 * (eyes[own].min(0) + eyes[own].max(0))
        angle = np.arccos((way @ ahead / np.linalg.norm(way, axis=1).max()).clip(-1, 1)) / np.pi * 2
        aside = np.stack([way @ np.cross(up, ahead), -(way @ up)], 1)
        aside /= np.linalg.norm(aside, axis=1, keepdims=True).clip(1e-9)
        uv[own] = eye[:2] + aside * (angle.clip(0, 1) * eye[2] * 0.98)[:, None]
    return uv
