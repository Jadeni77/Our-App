"""The same hare for when it moves. The one in the scan sits, and its legs, its belly and its flanks are one skin: it cannot stretch
them. So here its head goes on to a body that is made up: a slender trunk and four legs that are free of it."""
import bpy
import numpy as np

from scipy.interpolate import PchipInterpolator
from scipy.spatial import cKDTree

import mesh
from body import BONES, ENDS as SEATED_ENDS, JOINTS as SEATED, finished, halved, within
from mesh import smooth

# As it stands there: where its bones begin, on its left. Its legs are as long as those of the one that sits; its back is longer,
# because that one has it rolled up.
JOINTS = dict(hips=(0, 0.235, -0.150), loin=(0, 0.255, -0.067), chest=(0, 0.250, 0.028), neck=(0, 0.250, 0.128), head=(0, 0.292, 0.172),
              tail=(0, 0.232, -0.200), earL=(0.024, 0.326, 0.186),
              thighL=(0.040, 0.215, -0.140), shinL=(0.058, 0.135, -0.068), footL=(0.052, 0.062, -0.193), toesL=(0.054, 0.014, -0.078),
              bladeL=(0.034, 0.262, 0.070), armL=(0.042, 0.185, 0.112), foreL=(0.042, 0.130, 0.050), pawL=(0.038, 0.032, 0.066))
EAR = np.array((0.026, 0.330, 0.112)), np.array((0.072, 0.379, 0.068))      # where the left ear of the one that sits begins, and where it goes
ENDS = dict(toesL=(0.055, 0.007, -0.043), pawL=(0.038, 0.007, 0.104), tail=(0, 0.262, -0.236),
            earL=SEATED_ENDS["earL"] + np.subtract(JOINTS["head"], SEATED["head"]))
for table in (JOINTS, ENDS):
    table.update({name[:-1] + "R": np.array(at) * (-1, 1, 1) for name, at in table.items() if name[-1] == "L"})
# Its trunk from its rump to its neck: how far ahead, how high its middle is, and how far it reaches to the sides, up and down.
TRUNK = ((-0.214, 0.216, 0.010, 0.010, 0.010), (-0.206, 0.215, 0.028, 0.028, 0.030), (-0.190, 0.212, 0.043, 0.042, 0.046), (-0.160, 0.208, 0.055, 0.058, 0.058),
         (-0.120, 0.206, 0.060, 0.066, 0.064), (-0.075, 0.205, 0.057, 0.067, 0.058), (-0.030, 0.202, 0.054, 0.066, 0.056), (0.020, 0.197, 0.055, 0.066, 0.062),
         (0.065, 0.194, 0.056, 0.069, 0.067), (0.105, 0.201, 0.051, 0.066, 0.064), (0.135, 0.222, 0.044, 0.055, 0.056), (0.160, 0.248, 0.039, 0.044, 0.048),
         # And on into its head, to its chin: the one that sits has none of its jaw to be seen from below.
         (0.180, 0.264, 0.037, 0.038, 0.037), (0.200, 0.270, 0.034, 0.032, 0.028), (0.220, 0.267, 0.028, 0.024, 0.019), (0.238, 0.262, 0.019, 0.014, 0.014),
         (0.247, 0.260, 0.006, 0.005, 0.006))
# Its legs, bone by bone: how far along that, how thick it is from side to side and from its front to its back, and how far its middle
# is in front of the bone.
LIMBS = dict(
    thigh=((-0.30, 0.012, 0.016, -0.014), (-0.12, 0.026, 0.042, -0.014), (0.15, 0.030, 0.054, -0.012), (0.45, 0.029, 0.050, -0.010), (0.75, 0.024, 0.037, -0.006),
           (1.00, 0.019, 0.026, 0.0), (1.12, 0.010, 0.013, 0.0)),
    shin=((-0.12, 0.012, 0.013, 0.0), (0.0, 0.019, 0.023, 0.0), (0.22, 0.019, 0.027, -0.005), (0.50, 0.014, 0.018, -0.004), (0.80, 0.0095, 0.012, -0.001), (1.0, 0.009, 0.011, 0.0),
          (1.07, 0.005, 0.006, 0.0)),
    foot=((-0.09, 0.006, 0.006, 0.0), (0.0, 0.0105, 0.0115, 0.0), (0.4, 0.0105, 0.0095, 0.0), (0.8, 0.0125, 0.0095, 0.0), (1.0, 0.0130, 0.0095, 0.0)),
    toes=((-0.2, 0.0120, 0.0095, 0.0), (0.3, 0.0130, 0.0090, 0.0), (0.8, 0.0105, 0.0070, 0.0), (1.1, 0.0050, 0.0040, 0.0)),
    blade=((0.30, 0.006, 0.014, 0.0), (0.45, 0.014, 0.026, 0.0), (0.7, 0.018, 0.034, 0.0), (1.0, 0.020, 0.030, 0.0), (1.2, 0.012, 0.016, 0.0)),
    arm=((-0.2, 0.012, 0.016, 0.0), (0.0, 0.021, 0.028, 0.0), (0.5, 0.019, 0.028, 0.004), (1.0, 0.014, 0.018, 0.0), (1.15, 0.008, 0.010, 0.0)),
    fore=((-0.1, 0.008, 0.009, 0.0), (0.0, 0.0135, 0.0165, 0.0), (0.3, 0.0125, 0.0145, 0.0), (0.7, 0.0095, 0.0105, 0.0), (1.0, 0.0095, 0.0100, 0.0)),
    paw=((-0.2, 0.0090, 0.0090, 0.0), (0.3, 0.0110, 0.0095, 0.0), (0.8, 0.0100, 0.0080, 0.0), (1.1, 0.0050, 0.0045, 0.0)))
TAIL = (-0.5, 0.007, 0.007, 0.0), (0.0, 0.016, 0.013, 0.0), (0.5, 0.019, 0.015, 0.0), (0.9, 0.012, 0.010, 0.0), (1.1, 0.004, 0.004, 0.0)
AFTER = dict(thigh="shin", shin="foot", foot="toes", blade="arm", arm="fore", fore="paw")
JAW = 0.195                     # from there on what is ahead is its head
ROUND = 20                      # points round a limb
CELL = 0.0028                   # what lies in one another becomes one skin of cells as wide as this


def tube(rings):
    """A closed skin over rings of points."""
    many, count = len(rings), len(rings[0])
    points = np.concatenate([*rings, [np.mean(rings[0], 0)], [np.mean(rings[-1], 0)]])
    k, j = np.meshgrid(np.arange(many - 1), np.arange(count), indexing="ij")
    a, b, c, d = k * count + j, k * count + (j + 1) % count, (k + 1) * count + (j + 1) % count, (k + 1) * count + j
    j = np.arange(count)
    last = (many - 1) * count
    return points, np.concatenate([np.stack([a, b, c], -1).reshape(-1, 3), np.stack([a, c, d], -1).reshape(-1, 3),
                                   np.stack([(j + 1) % count, j, np.full(count, many * count)], -1),
                                   np.stack([last + j, last + (j + 1) % count, np.full(count, many * count + 1)], -1)])


def finely(stations, step):
    """The same row with more in between, without corners."""
    stations = np.array(stations, float)
    at = np.linspace(stations[0, 0], stations[-1, 0], int((stations[-1, 0] - stations[0, 0]) / step) + 2)
    return np.concatenate([at[:, None], PchipInterpolator(stations[:, 0], stations[:, 1:])(at)], 1)


def trunk():
    a = np.linspace(0, 2 * np.pi, 36, endpoint=False)
    rings = []
    for z, middle, wide, up, down in finely(TRUNK, 0.008):
        high = np.where(np.sin(a) > 0, up, down)
        rings.append(np.stack([wide * np.cos(a), middle + high * np.sin(a), np.full(len(a), z)], 1))
    return tube(rings)


def limb(start, end, stations):
    """One bone with what is on it."""
    start, end = np.array(start), np.array(end)
    way = (end - start) / np.linalg.norm(end - start)
    aside = np.array((1.0, 0, 0)) - way[0] * way
    aside /= np.linalg.norm(aside)
    front = np.cross(aside, way)
    front *= np.sign(front[2] if abs(front[2]) > 0.3 else front[1])
    a = np.linspace(0, 2 * np.pi, ROUND, endpoint=False)
    rings = [start + (end - start) * at + front * shift + aside * wide * np.cos(a)[:, None] + front * deep * np.sin(a)[:, None]
             for at, wide, deep, shift in finely(stations, 0.08)]
    points, faces = tube(rings)
    return (points, faces) if np.cross(aside, front) @ way > 0 else (points, faces[:, ::-1])


def merged(parts):
    """One skin round all of them."""
    starts = np.cumsum([0] + [len(points) for points, _ in parts])
    points, faces = np.concatenate([points for points, _ in parts]), np.concatenate([faces + start for (_, faces), start in zip(parts, starts)])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = mesh.into_blender(points, faces)
    mesh.change(ob, "REMESH", mode="VOXEL", voxel_size=CELL)
    mesh.paint(ob, np.zeros((sum(len(face.vertices) for face in ob.data.polygons), 2)))
    return mesh.out_of_blender(ob)[:2]


# What of the one that sits is its head, from the side, z and y: from its chin along the crease behind its cheek, under its ear and
# round the back of that. The rest goes round it at a distance.
HEAD = np.array(((0.183, 0.2465), (0.165, 0.2510), (0.152, 0.2600), (0.142, 0.2745), (0.133, 0.2935), (0.121, 0.3040), (0.102, 0.3050), (0.090, 0.3110),
                 (0.078, 0.3300), (0.030, 0.3600), (0.030, 0.4500), (0.260, 0.4500), (0.260, 0.2465)))


def head_of(points, faces, joint):
    """The head of the one that sits, closed at its neck, and where that is here."""
    faces = faces[within(HEAD, points[:, 2], points[:, 1])[faces].all(1)]
    own = mesh.labels(faces, len(points))[faces[:, 0]]
    need, faces = mesh.used(faces[own == np.bincount(own).argmax()])
    points = points[need].copy()
    for ring in mesh.rings(faces):
        if len(ring) > 2:
            for _ in range(10):                             # it is jagged, because it is made of whole triangles
                points[ring] = 0.5 * points[ring] + 0.25 * (points[np.roll(ring, 1)] + points[np.roll(ring, -1)])
            points = np.concatenate([points, [points[ring].mean(0)]])
            faces = np.concatenate([faces, [(ring[k], ring[k - 1], len(points) - 1) for k in range(len(ring))]])
    return points + np.subtract(JOINTS["head"], joint), faces


def evened(points, faces, share, rounds):
    """Softer, and hardly any thinner."""
    near = mesh.neighbours(faces, len(points))
    for _ in range(rounds):
        for much in (0.6, -0.31):
            points = points + much * share[:, None] * (near @ points - points)
    return points


def hare(seated, source):
    """The hare that moves, out of the fine skin of the one that sits: near, far and its picture."""
    skin, faces, held = body(*seated, SEATED["head"], list(BONES))
    skin, faces, held = halved(skin, faces, held)
    return finished(skin, faces, held, JOINTS, source)


def body(points, faces, joint, names):
    """The skin of the whole of it, out of the one that sits, and how much every bone holds of each point. `joint` is where the head
    of that one begins."""
    parts = dict(trunk=trunk(), head=head_of(points, faces, joint), tail=limb(JOINTS["tail"], ENDS["tail"], TAIL))
    for name, stations in LIMBS.items():
        own, triangles = limb(JOINTS[name + "L"], JOINTS[AFTER[name] + "L"] if name in AFTER else ENDS[name + "L"], stations)
        parts[name + "L"], parts[name + "R"] = (own, triangles), (own * (-1, 1, 1), triangles[:, ::-1])
    skin, faces = merged(list(parts.values()))
    own = mesh.labels(faces, len(skin))
    need, faces = mesh.used(faces[own[faces[:, 0]] == np.bincount(own).argmax()])          # not what is hollow inside of it
    skin = skin[need]
    whose = np.concatenate([np.full(len(part[0]), k) for k, part in enumerate(parts.values())])
    part = whose[cKDTree(np.concatenate([part[0] for part in parts.values()])).query(skin)[1]]
    part = np.array(list(parts))[part]

    held, z = np.zeros((len(skin), len(names))), skin[:, 2]
    for name in names:
        if name in ("hips", "loin", "chest", "neck"):
            begins, ends = {"hips": (-1, JOINTS["loin"][2]), "loin": (JOINTS["loin"][2], JOINTS["chest"][2]), "chest": (JOINTS["chest"][2], JOINTS["neck"][2]), "neck": (JOINTS["neck"][2], JAW)}[name]
            held[:, names.index(name)] = (part == "trunk") * (smooth(begins - 0.03, begins + 0.03, z) - smooth(ends - 0.03, ends + 0.03, z))
        elif name in parts:
            held[:, names.index(name)] = part == name
    held[:, names.index("head")] += (part == "trunk") * smooth(JAW - 0.03, JAW + 0.03, z)
    ear = np.array(EAR[0]) + np.subtract(JOINTS["head"], joint)
    for side, sign in (("L", 1), ("R", -1)):
        up = (skin * (sign, 1, 1) - ear) @ ((EAR[1] - EAR[0]) / np.linalg.norm(EAR[1] - EAR[0]))
        share = (part == "head") * smooth(0.0, 0.03, up) * (skin[:, 0] * sign > 0) * smooth(0.0, 0.01, skin[:, 1] - ear[1] + 0.012)
        held[:, names.index("ear" + side)] = share
        held[:, names.index("head")] -= share
    near = mesh.neighbours(faces, len(skin))
    broad = np.isin(part, ["trunk", "thighL", "thighR", "bladeL", "bladeR", "armL", "armR"]) * 1.0
    for _ in range(30):
        broad = 0.5 * broad + 0.5 * (near @ broad)
    for k in range(48):
        more = near @ held
        held = held + 0.6 * (1.0 if k < 10 else broad[:, None]) * (more - held)
    soft = np.where(part == "head", 0.0, 1.0)
    for _ in range(12):
        soft = 0.5 * soft + 0.5 * (near @ soft)
    return evened(evened(skin, faces, soft, 14), faces, np.full(len(skin), 0.5), 2), faces, held / held.sum(1, keepdims=True)
