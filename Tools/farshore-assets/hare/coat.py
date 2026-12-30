"""The coat of the hare. The one in the museum has its white one for the winter. Here it has the brown one for the summer; out of
the scan comes how its hair lies."""
import numpy as np
from scipy.ndimage import distance_transform_edt

import mesh
from mesh import smooth

SIZE = 512
# Red, green and blue, as a picture has them. On a sunny beach the game shows everything that is much lighter as plain white.
BACK, FLANK, RUMP, BREAST, BELLY = (108, 80, 54), (146, 108, 70), (122, 97, 73), (150, 106, 68), (190, 180, 163)
FACE, CHEEK, RING, EAR, INNER, TIP = (128, 97, 67), (162, 135, 102), (188, 167, 137), (118, 91, 65), (150, 122, 102), (34, 29, 26)
FOOT, TOP, IRIS, PUPIL = (150, 113, 75), (50, 42, 36), (98, 62, 30), (14, 11, 10)
EYE = np.array((0.0245, 0.3005, 0.1635))
STRAND = 0.0018, 0.0080         # how wide and how long a tuft of its hair is


def noise(places, seed):
    """From 0 to 1, soft, with about one bump in every unit of `places`."""
    low = np.floor(places).astype(int)
    part = places - low
    part = part * part * (3 - 2 * part)
    found = np.zeros(len(places))
    for corner in range(8):
        step = np.array([(corner >> k) & 1 for k in range(3)])
        at = low + step
        mixed = (at[:, 0] * 73856093 ^ at[:, 1] * 19349663 ^ at[:, 2] * 83492791 ^ seed * 2654435761) & 0xFFFFFFFF
        mixed = (mixed ^ (mixed >> 13)) * 1274126177 & 0xFFFFFFFF
        found += ((mixed ^ (mixed >> 16)) & 0xFFFF) / 65535 * np.prod(np.where(step, part, 1 - part), axis=1)
    return found


def hair(places, seed):
    """Tufts of hair that lie backwards and down, light and dark: from -1 to 1."""
    way = np.array((0.25, -0.55, -0.80))
    way /= np.linalg.norm(way)
    aside = np.cross(way, (1, 0, 0))
    aside /= np.linalg.norm(aside)
    return 2 * noise(places @ np.stack([way / STRAND[1], aside / STRAND[0], np.cross(way, aside) / STRAND[0]], 1), seed) - 1


def mixed(colours, wanted, share):
    return colours + (np.array(wanted, float) - colours) * np.asarray(share)[:, None]


def coloured(places, outwards, held, grain, ear):
    """What colour the hair has there. `held` says how much a bone holds of it, and `ear` how far it is up its ear, from 0 to 1."""
    x, y, z = places.T
    across, up, ahead = outwards.T
    colours = np.tile(np.array(FLANK, float), (len(places), 1))
    colours = mixed(colours, BACK, smooth(0.05, 0.75, up + 0.35 * (noise(places / 0.03, 3) - 0.5)))
    colours = mixed(colours, RUMP, smooth(0.3, 0.9, -ahead) * smooth(0.04, 0.10, y))
    colours = mixed(colours, BREAST, smooth(0.2, 0.8, ahead) * smooth(0.02, 0.07, z))
    colours = mixed(colours, FOOT, np.clip(held("foot", "toes", "paw", "fore"), 0, 1) * 0.8)
    under = np.maximum(smooth(-0.35, -0.75, up), smooth(0.075, 0.035, y) * smooth(0.055, 0.035, x) * (1 - held("paw", "toes")))
    colours = mixed(colours, BELLY, under)
    # Its face: paler round its eye and on its cheek, white under its chin.
    head = held("head")
    colours = mixed(colours, FACE, head * smooth(-0.5, 0.0, up))
    colours = mixed(colours, CHEEK, head * 0.8 * smooth(0.030, 0.012, np.linalg.norm(places - (0.034, 0.268, 0.158), axis=1)))
    eye = np.linalg.norm(places - places[np.linalg.norm(places - EYE, axis=1).argmin()], axis=1)
    colours = mixed(colours, RING, 0.7 * smooth(0.0140, 0.0090, eye))
    # Its ears: dark tips, and their hollows bare.
    own = held("ear")
    colours = mixed(colours, EAR, own)
    colours = mixed(colours, INNER, own * smooth(0.0, 0.5, outwards @ (0.75, -0.1, 0.55)))
    colours = mixed(colours, TIP, own * smooth(0.72, 0.82, ear))
    tail = held("tail")
    colours = mixed(colours, BELLY, smooth(0.15, 0.5, tail))
    colours = mixed(colours, TOP, smooth(0.15, 0.5, tail) * smooth(0.45, 0.75, up))
    # Every hair is dark, has a pale band and is dark again at its tip. On its white parts they are all white.
    pale = np.clip(under + 0.6 * own + 0.5 * head, 0, 1)
    ticks = 0.55 * hair(places, 1) + 0.45 * hair(places * 1.9, 2)
    colours *= np.exp((0.62 - 0.40 * pale) * ticks + 0.9 * np.log(grain.clip(0.5, 1.5)))[:, None]
    colours = mixed(colours, PUPIL, smooth(0.0088, 0.0078, eye))
    return mixed(colours, IRIS, smooth(0.0072, 0.0064, eye) * smooth(0.0046, 0.0054, eye))


def painted(points, seated, faces, uv, weights, names, ear, fine, scan, light):
    """The picture. `seated` is where each of its points is on the one that sits. `fine` is the half with all its triangles and where in the scan each of its points looks like that; `scan` has its
    points, triangles, their places in its picture, and that; `light` is how much of it gets to every point."""
    triangle, share = mesh.lay(np.arange(faces.size).reshape(-1, 3), uv.reshape(-1, 2), SIZE)
    hit = triangle >= 0
    corners, share = faces[triangle[hit]], share[hit][..., None]

    def there(values):
        return (values[corners] * share).sum(1)

    outwards = there(mesh.normals(points, faces))
    outwards /= np.linalg.norm(outwards, axis=1, keepdims=True).clip(1e-9)
    grain = lying(there(seated), fine, scan)
    kept = there(weights)
    root, tip = ear
    colours = coloured(there(seated), outwards, lambda *own: kept[:, [k for k, name in enumerate(names) if name.rstrip("LR") in own]].sum(1),
                       grain, (there(seated) - root) @ (tip - root) / ((tip - root) @ (tip - root)))
    out = np.zeros((SIZE, SIZE, 3))
    out[hit] = colours * (0.30 + 0.70 * there(light[:, None]))
    nearest = distance_transform_edt(~hit, return_distances=False, return_indices=True)
    return np.round(out[tuple(nearest)].clip(0, 255)).astype(np.uint8)


def lying(places, fine, scan):
    """How light the hair is there in the scan, against what is round it."""
    points, faces, corners, picture = scan
    on, part, _ = mesh.Surface(fine[0], fine[1]).closest(places)
    source = (fine[2][fine[1][on]] * part[..., None]).sum(1)
    on, part, _ = mesh.Surface(points, faces).closest(source)
    own = mesh.pick(picture, (corners[on] * part[..., None]).sum(1)).mean(1)
    even, round_about = np.zeros(len(points)), mesh.neighbours(faces, len(points))
    even[faces.ravel()] = mesh.pick(picture, corners.reshape(-1, 2)).mean(1)
    for _ in range(12):
        even = 0.4 * even + 0.6 * (round_about @ even)
    return (own + 12) / ((even[faces[on]] * part).sum(1) + 12)
