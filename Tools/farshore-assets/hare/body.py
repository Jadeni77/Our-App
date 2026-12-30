"""The hare, out of the scan of a stuffed arctic hare in a museum.

There it sits on a base and looks to its left, and its hind legs lie against its flanks as if they were grown to them. It comes
off its base and looks straight ahead, and between each haunch and the flank there is a pocket, as there is under the fur of a
real one: without that it could not stretch its legs. All of it is in metres, x to its left, y up, z ahead.
"""
import numpy as np
from scipy.sparse import csr_matrix, diags, identity
from scipy.sparse.csgraph import connected_components, dijkstra
from scipy.sparse.linalg import spsolve

import relief                       # first: it brings Blender with it
import coat
import glb
import mesh
import packing
from bones import Boned, about_y, about_z
from mesh import smooth

HEADING, MIDDLE, GROUND = 55.626, -0.00275, -0.138      # degrees to straight ahead, how far to its left its middle is then, and where it stands


def scan(path):
    """The hare without its base: points, triangles, their places in the picture, and that."""
    file = glb.File(path)
    points, faces, uv = file.meshes()[0].points, file.meshes()[0].faces, file.meshes()[0].uv
    picture = np.asarray(file.pictures()[0]).astype(float)[..., :3]
    corners = uv[faces]
    points, faces, whole = mesh.weld(points, faces)
    corners = corners[whole]
    faces, corners = piece(faces, corners, len(points))
    faces, corners = off_its_base(points, faces, corners, picture)
    needed, faces = mesh.used(faces)
    points = points[needed] @ about_y(HEADING).T - (MIDDLE, GROUND, 0)
    return points, faces, corners, picture


def piece(faces, corners, count):
    """The largest piece of it."""
    own = mesh.labels(faces, count)[faces[:, 0]]
    largest = own == np.bincount(own).argmax()
    return faces[largest], corners[largest]


def beside(faces):
    """A matrix that says which triangles share an edge."""
    edge, whose = np.sort(mesh.edges(faces), 1), np.tile(np.arange(len(faces)), 3)
    order = np.lexsort((edge[:, 1], edge[:, 0]))
    edge, whose = edge[order], whose[order]
    same = (edge[1:] == edge[:-1]).all(1)
    one, other = whose[:-1][same], whose[1:][same]
    return csr_matrix((np.ones(2 * len(one)), (np.r_[one, other], np.r_[other, one])), shape=(len(faces),) * 2)


def off_its_base(points, faces, corners, picture):
    """The base is dark or brown, and low. What a triangle is counts for those round it as well, so that no single ones stay."""
    colour, middle, own = mesh.pick(picture, corners.mean(1)), points[faces].mean(1), mesh.across(points, faces)
    area = np.linalg.norm(own, axis=1)
    light, brown = colour.mean(1), colour[:, 0] / (colour[:, 2] + 1)
    sure = np.maximum(1 / (1 + np.exp((light - 80) / 9)), 1 / (1 + np.exp((1.27 - brown) / 0.05)))
    sure[middle[:, 1] > -0.092] = 0
    sure[own[:, 1] < -0.5 * area] *= 0.2
    sure[middle[:, 1] < -0.175] = 1
    next_to = beside(faces)
    spread = next_to @ diags(area)
    spread = diags(1 / np.asarray(spread.sum(1)).ravel().clip(1e-15)) @ spread
    base = sure
    for _ in range(60):
        base = 0.25 * sure + 0.75 * (spread @ base)
    base = (base > 0.5) | (middle[:, 1] < -0.135) & (light < 92)
    for what in (True, False):                              # one piece of each
        some = np.flatnonzero(base == what)
        own = connected_components(next_to[some][:, some], directed=False)[1]
        base[some[own != np.bincount(own).argmax()]] = not what
    return faces[~base], corners[~base]


# ---- Its head -------------------------------------------------------------------------------------------------------

# It has a frame of its own, found by laying its two halves over one another: where the middle of it is, and how it is turned to
# the left and tilted, in degrees.
SKULL, TURNED, TILTED = np.array((0.0106, 0.2838, 0.1376)), 38.65, 5.9
ATLAS = np.array((0, 0.2838, 0.1243))       # what it turns on, so that its middle comes to lie over that of the body
EAR = np.array((0.026, 0.330, 0.112)), np.array((0.072, 0.379, 0.068))      # where its left one begins and ends, then
LONGER = 0.3                                # those of an arctic hare are short, against the cold


def looking_ahead(points, faces):
    """Its head straight, and with ears as other hares have them."""
    inside, round_about = (points - SKULL) @ about_y(TURNED) @ about_z(TILTED), mesh.neighbours(faces, len(points))
    points = points.copy()
    # Between its ears there are two thorns that the scanner made up.
    top = (np.abs(inside[:, 0]) < 0.026) & (np.abs(inside[:, 2] + 0.012) < 0.016) & (inside[:, 1] > 0.052)
    for _ in range(60):
        points[top] = (round_about @ points)[top]
    # Its skull turns, its chest does not, and what is between them goes along as evenly as it can.
    away = far(points, faces, [inside[:, 2].argmax()])
    skull = (away < 0.112) | (inside[:, 1] > 0.030) & (inside[:, 2] > -0.120)
    neck = ~skull & (away < 0.23)
    share, stiff = skull.astype(float), (identity(len(points), format="csr") - round_about)[neck]
    share[neck] = spsolve(stiff[:, neck].tocsc(), -stiff[:, skull].sum(1))
    points = turned(turned(points - ATLAS, -TURNED * share, 0, 2), TILTED * share, 0, 1) + ATLAS
    # Only its left ear counts, because its right half goes.
    root, tip = EAR
    way = (tip - root) / np.linalg.norm(tip - root)
    beyond = ((points - root) @ way).clip(0) * smooth(0.030, 0.045, inside[:, 1]) * (inside[:, 0] > 0)
    return points + (LONGER * beyond)[:, None] * way


def turned(points, degrees, one, other):
    """Every point turned by its own angle, from the one way towards the other."""
    c, s = np.cos(np.radians(degrees)), np.sin(np.radians(degrees))
    points = points.copy()
    points[:, one], points[:, other] = c * points[:, one] + s * points[:, other], c * points[:, other] - s * points[:, one]
    return points


# ---- Its left half, twice -------------------------------------------------------------------------------------------

def halved(points, faces, *more):
    """Its left half, cut off down its middle. `more` is what else every point has."""
    points = points.copy()
    points[np.abs(points[:, 0]) < 0.0006, 0] = 0
    side = np.sign(points[:, 0]).astype(int)[faces]
    kept, cut = faces[(side >= 0).all(1) & (side > 0).any(1)], faces[(side > 0).any(1) & (side < 0).any(1)]
    number, new = {}, []

    def crossing(a, b):
        a, b = min(a, b), max(a, b)
        if (a, b) not in number:
            number[a, b] = len(points) + len(new)
            new.append((a, b, points[a, 0] / (points[a, 0] - points[b, 0])))
        return number[a, b]

    parts = []
    for face in cut:
        ring = []
        for a, b in zip(face, np.roll(face, -1)):
            ring += [a] if points[a, 0] >= 0 else []
            ring += [crossing(a, b)] if points[a, 0] * points[b, 0] < 0 else []
        parts += [(ring[0], ring[k], ring[k + 1]) for k in range(1, len(ring) - 1)]
    a, b, share = np.array(new).T
    a, b = a.astype(int), b.astype(int)
    points, *more = (np.concatenate([value, (value[a].T * (1 - share) + value[b].T * share).T]) for value in (points, *more))
    points[-len(new):, 0] = 0
    faces = np.concatenate([kept, parts])
    faces = piece(faces, faces, len(points))[0]
    need, faces = mesh.used(faces)
    return (points[need], faces, *(value[need] for value in more))


def mirrored(points, faces, *more):
    """The left half, and after that the same once more the other way round. Says for every point which one is its twin; those in
    the middle are their own."""
    beside = np.flatnonzero(points[:, 0] > 0)
    twin = np.arange(len(points))
    twin[beside] = len(points) + np.arange(len(beside))
    points, *more = (np.concatenate([value, value[beside]]) for value in (points, *more))
    points[len(twin):, 0] *= -1
    return (points, np.concatenate([faces, twin[faces][:, ::-1]]), *more, np.r_[twin, beside])


def without_a_crease(points, faces):
    """The half once more, even where the two of them meet."""
    whole, triangles, _ = mirrored(points, faces)
    middle, round_about = np.abs(whole[:, 0]) < 0.012, mesh.neighbours(triangles, len(whole))
    for _ in range(6):
        whole[middle] = (0.5 * whole + 0.5 * (round_about @ whole))[middle]
    points = whole[:len(points)]
    points[points[:, 0] < 0, 0] = 0
    return points


# ---- The pockets and the soles --------------------------------------------------------------------------------------

# Down the front of its left haunch, where that meets the flank, and in under its leg.
CREASE = (0.100, 0.232, -0.045), (0.088, 0.112, -0.030), (0.078, 0.082, -0.042)
# The line along which the pocket ends inside of it: from its upper end to beside the heel.
DEEP = np.array([(0.090, 0.220, -0.055), (0.052, 0.185, -0.088), (0.044, 0.130, -0.104), (0.040, 0.056, -0.084)])
HEEL = 0.046, 0.040, -0.100                 # where the edge of the haunch is there
ROWS = 5


def grooves(points, faces):
    """How hollow it is at every point: 1 in a deep crease."""
    round_about, way, even = mesh.neighbours(faces, len(points)), mesh.normals(points, faces), points
    for _ in range(4):
        even = 0.5 * even + 0.5 * (round_about @ even)
    hollow = ((round_about @ even - even) * way).sum(1)
    hollow = round_about @ (round_about @ hollow)
    return hollow / np.percentile(hollow, 95)


def crease(points, faces, ring):
    """The points of the crease, from its upper end to the hole under the leg. A way along a groove is short."""
    edge = np.unique(np.sort(mesh.edges(faces), 1), axis=0)
    ends = np.concatenate([edge, edge[:, ::-1]]).T
    long = np.tile(np.linalg.norm(points[edge[:, 0]] - points[edge[:, 1]], axis=1), 2)
    hollow = grooves(points, faces)[ends].mean(0)
    graph = csr_matrix((long * (0.12 + np.exp(-2.2 * np.clip(hollow, -0.5, 2))), ends), shape=(len(points),) * 2)
    stops = [np.linalg.norm(points - at, axis=1).argmin() for at in CREASE]
    inner = ring[(points[ring, 0] < 0.075) & (-0.075 < points[ring, 2]) & (points[ring, 2] < 0)]
    whole = [stops[0]]
    for start, end in zip(stops, stops[1:] + [None]):
        far, before = dijkstra(graph, indices=start, return_predecessors=True)
        end = inner[far[inner].argmin()] if end is None else end
        way = [end]
        while way[-1] != start:
            way.append(before[way[-1]])
        whole += way[-2::-1]
    return np.array(whole)


def behind(faces, way, points):
    """Which triangles beside that way of points are on the side of the haunch, which is behind it."""
    along = {frozenset(pair) for pair in zip(way, way[1:])}
    near = np.flatnonzero(np.isin(faces, way[1:]).any(1))
    known = {}
    for face in near:
        for pair in (frozenset(faces[face, [k, (k + 1) % 3]]) for k in range(3)):
            if pair not in along:
                known.setdefault(pair, []).append(face)
    number = {face: k for k, face in enumerate(near)}
    pairs = np.array([(number[both[0]], number[both[1]]) for both in known.values() if len(both) == 2]).T
    own = connected_components(csr_matrix((np.ones(len(pairs[0])), pairs), shape=(len(near),) * 2), directed=False)[1]
    sizes = np.bincount(own)
    one, other = np.argsort(sizes)[-2:]
    assert sizes[one] + sizes[other] == len(near), sizes
    back = min((one, other), key=lambda k: points[faces[near[own == k]]][..., 2].mean())
    return near[own == back]


def zipped(one, other, points):
    """The triangles between two lines of points that begin next to each other and end next to each other."""
    found, i, j = [], 0, 0
    while i < len(one) - 1 or j < len(other) - 1:
        here = np.linalg.norm(points[one[min(i + 1, len(one) - 1)]] - points[other[j]]) if i < len(one) - 1 else np.inf
        there = np.linalg.norm(points[one[i]] - points[other[min(j + 1, len(other) - 1)]]) if j < len(other) - 1 else np.inf
        if here <= there:
            found.append((one[i], one[i + 1], other[j]))
            i += 1
        else:
            found.append((one[i], other[j + 1], other[j]))
            j += 1
    return [face for face in found if len(set(face)) == 3]


def facing(faces, more):
    """`more` the way round that fits the triangles that they are joined to."""
    known, more = {tuple(pair) for pair in mesh.edges(faces)}, np.array(more)
    same = sum(tuple(pair) in known for pair in mesh.edges(more))
    turned = sum(tuple(pair) in known for pair in mesh.edges(more[:, ::-1]))
    return more if same <= turned else more[:, ::-1]


def evened(points, ring, rounds=6):
    """The rim of a hole is jagged, because it is made of whole triangles."""
    for _ in range(rounds):
        points[ring] = 0.5 * points[ring] + 0.25 * (points[np.roll(ring, 1)] + points[np.roll(ring, -1)])


def shut(points, faces, from_where):
    """Its left half closed. Also says how deep in the pocket every point is: below 0 on the side of the flank, above it on that
    of the haunch, 1 at its bottom, and 0 outside; and where in the scan it looks like that."""
    points, faces = points.copy(), faces.copy()
    hind, fore = sorted((np.array(ring) for ring in mesh.rings(faces) if len(ring) > 20 and points[ring, 0].mean() > 0), key=lambda ring: points[ring, 2].mean())
    # The sole of its forefoot, from its toes back.
    evened(points, fore)
    fore = np.roll(fore, -points[fore, 2].argmax())
    heel = points[fore, 2].argmin()
    faces = np.concatenate([faces, facing(faces, zipped(fore[:heel + 1], np.r_[fore[0], fore[:heel - 1:-1]], points))])

    evened(points, hind)
    way = crease(points, faces, hind)
    for _ in range(8):                                      # it goes from point to point, so it is jagged
        points[way[1:-1]] = 0.5 * points[way[1:-1]] + 0.25 * (points[way[:-2]] + points[way[2:]])
    back = behind(faces, way, points)
    # The haunch gets points of its own along the crease. Only at the upper end the two stay joined.
    count, deep = len(way) - 1, np.zeros(len(points))
    own = np.arange(len(points), len(points) + count)
    points, deep = np.concatenate([points, points[way[1:]]]), np.concatenate([deep, np.zeros(count)])
    renamed = np.arange(len(points))
    renamed[way[1:]] = own
    faces[back] = renamed[faces[back]]
    # From the crease inward there are rows of points, and the last one belongs to both.
    share = np.linspace(0, 1, len(way))
    part = np.cumsum(np.r_[0, np.linalg.norm(np.diff(DEEP, axis=0), axis=1)])
    line = np.stack([np.interp(share, part / part[-1], DEEP[:, k]) for k in range(3)], 1)
    line[0] = points[way[0]]
    rows = []
    for first, out, sign in ((way, 0.006, -1), (np.r_[way[0], own], -0.008, 1)):
        rows.append([first])
        for k in range(1, ROWS):
            in_it = k / ROWS
            row = points[first] * (1 - in_it) + line * in_it
            row[:, 0] += out * np.sin(np.pi * in_it) * smooth(0, 0.3, share)
            rows[-1].append(np.r_[way[0], np.arange(len(points), len(points) + count)])
            points, deep = np.concatenate([points, row[1:]]), np.concatenate([deep, np.full(count, sign * in_it)])
    last = np.r_[way[0], np.arange(len(points), len(points) + count)]
    points, deep = np.concatenate([points, line[1:]]), np.concatenate([deep, np.ones(count)])
    from_where = np.concatenate([from_where, np.tile(from_where[way[1:]], (2 * ROWS, 1))])
    for some in rows:
        strip = []
        for one, other in zip(some, some[1:] + [last]):
            strip += [(one[k], one[k + 1], other[k]) for k in range(count)] + [(one[k + 1], other[k + 1], other[k]) for k in range(count)]
        faces = np.concatenate([faces, facing(faces, [face for face in strip if len(set(face)) == 3])])
    # What is still open under it: round the sole, along the edge of the haunch to the heel, and in between the legs.
    ring = max((np.array(one) for one in mesh.rings(faces) if last[-1] in one), key=len)
    ring = np.roll(ring, -int(np.flatnonzero(ring == last[-1])[0]))
    heel = 1 + np.linalg.norm(points[ring[1:]] - HEEL, axis=1).argmin()
    rump, foot = sorted((ring[:heel + 1], np.r_[ring[heel:], ring[0]]), key=lambda half: points[half, 2].max())
    lid = [(rump[k], rump[k + 1], last[-1]) for k in range(len(rump) - 1) if last[-1] not in rump[k:k + 2]]
    faces = np.concatenate([faces, facing(faces, lid)])
    toes = points[foot, 2].argmax()
    faces = np.concatenate([faces, facing(faces, zipped(foot[toes:], foot[toes::-1], points))])
    return points, faces, deep, from_where


def with_a_tail(points):
    """The scan has none: it hung down against the base. So the skin over its root is drawn out into a tuft."""
    root, end = np.array(JOINTS["tail"]), np.array(ENDS["tail"])
    way = end - root
    beside = np.linalg.norm((points - root) - ((points - root) @ way / (way @ way))[:, None] * way, axis=1)
    share = np.sqrt((1 - (beside / TUFT) ** 2).clip(0)) * (points[:, 2] < root[2] + 0.03)
    return points + share[:, None] * way


# ---- The bones ------------------------------------------------------------------------------------------------------

BONES = dict(hips=None, loin="hips", chest="loin", neck="chest", head="neck", tail="hips",
             earL="head", earR="head", thighL="hips", shinL="thighL", footL="shinL", toesL="footL",
             thighR="hips", shinR="thighR", footR="shinR", toesR="footR",
             bladeL="chest", armL="bladeL", foreL="armL", pawL="foreL", bladeR="chest", armR="bladeR", foreR="armR", pawR="foreR")
# Where each of them begins, and where the last one of a limb ends. Those on its right are where those on its left are, mirrored.
JOINTS = dict(hips=(0, 0.200, -0.112), loin=(0, 0.250, -0.072), chest=(0, 0.262, -0.008), neck=(0, 0.258, 0.070), head=(0, 0.296, 0.100),
              tail=(0, 0.104, -0.164), earL=(0.024, 0.330, 0.114),
              thighL=(0.046, 0.160, -0.105), shinL=(0.088, 0.146, -0.006), footL=(0.066, 0.044, -0.112), toesL=(0.087, 0.016, 0.012),
              bladeL=(0.045, 0.235, 0.055), armL=(0.058, 0.160, 0.105), foreL=(0.054, 0.098, 0.046), pawL=(0.033, 0.024, 0.108))
ENDS = dict(toesL=(0.096, 0.008, 0.046), pawL=(0.030, -0.004, 0.158), earL=EAR[1] + LONGER * (EAR[1] - EAR[0]), head=(0, 0.262, 0.208), tail=(0, 0.128, -0.196))
for table in (JOINTS, ENDS):
    table.update({name[:-1] + "R": np.array(at) * (-1, 1, 1) for name, at in table.items() if name[-1] == "L"})
TUFT = 0.024
# Its left haunch from the side, z and y, well inside of its edges.
HAUNCH = np.array([(-0.020, 0.212), (0.004, 0.192), (0.010, 0.166), (-0.004, 0.142), (-0.040, 0.112), (-0.052, 0.080), (-0.095, 0.062),
                   (-0.125, 0.095), (-0.115, 0.155), (-0.070, 0.200)])


def within(outline, x, y):
    inside = np.zeros(len(x), bool)
    for (ax, ay), (bx, by) in zip(outline, np.roll(outline, -1, 0)):
        over = (ay > y) != (by > y)
        inside[over] ^= x[over] < (bx - ax) * (y[over] - ay) / (by - ay) + ax
    return inside


def far(points, faces, seeds, hollow=None, heavy=0.0):
    """How far it is along the skin from the nearest of those points. Where that is `hollow` it is farther, if `heavy` says so."""
    edge = np.unique(np.sort(mesh.edges(faces), 1), axis=0)
    long = np.linalg.norm(points[edge[:, 0]] - points[edge[:, 1]], axis=1)
    if hollow is not None:
        long = long * (1 + heavy * np.clip(hollow, 0, 2)[edge].mean(1))
    graph = csr_matrix((np.tile(long, 2), np.concatenate([edge, edge[:, ::-1]]).T), shape=(len(points),) * 2)
    return dijkstra(graph, indices=seeds, min_only=True)


def along(points, start, end):
    """How far from the line between two places, and how far along it from 0 to 1."""
    start, end = np.asarray(start, float), np.asarray(end, float)
    share = np.clip((points - start) @ (end - start) / ((end - start) @ (end - start)), 0, 1)
    return np.linalg.norm(points - (start + share[:, None] * (end - start)), axis=1), share


def chain(points, bends):
    """How the bones of a limb share it. `bends`: where one ends, which way it goes on there, and over how much of that way
    they change over."""
    beyond = [np.ones(len(points))] + [smooth(-wide, wide, (points - at) @ (np.array(way, float) / np.linalg.norm(way))) for at, way, wide in bends]
    held = np.cumprod(beyond + [np.zeros(len(points))], 0)
    return (held[:-1] - held[1:]).T


def weights(points, faces, deep):
    """How much every bone holds of each point."""
    names, held = list(BONES), np.zeros((len(points), len(BONES)))
    x, y, z = points.T
    outer, hollow = deep == 0, grooves(points, faces)
    skin = faces[outer[faces].all(1)]

    trunk = chain(points, [(JOINTS["loin"], (0, 0.35, 0.94), 0.034), (JOINTS["chest"], (0, 0.10, 1.0), 0.036), (JOINTS["neck"], (0, 0.80, 0.60), 0.030)])
    # Its head, from its nose back. Behind its jaw and under its chin there is a crease.
    nose = np.linalg.norm(points - ENDS["head"], axis=1).argmin()
    head = (1 - smooth(0.115, 0.150, far(points, skin, [nose], hollow, 1.5))) * smooth(0.225, 0.245, y)
    left = 1 - head
    for k, name in enumerate(("hips", "loin", "chest", "neck")):
        held[:, names.index(name)] = trunk[:, k] * left
    held[:, names.index("head")] = head

    def limb(share, bones, bends):
        """That much of what others hold there now is held by those bones."""
        held[:] *= 1 - share[:, None]
        for name, part in zip(bones, chain(points, bends).T):
            held[:, names.index(name)] += share * part

    for side in "LR":
        flip = 1 if side == "L" else -1
        tip = np.linalg.norm(points - ENDS["ear" + side], axis=1).argmin()
        limb(1 - smooth(0.080, 0.112, far(points, skin, [tip])), ["ear" + side], [])

        # A foreleg is free below its elbow. Above that it is under the skin of the chest.
        lines = [JOINTS[name + side] for name in ("blade", "arm", "fore", "paw")] + [ENDS["paw" + side]]
        near = np.stack([along(points, start, end)[0] for start, end in zip(lines, lines[1:])], 1)
        room = np.array([0.030, 0.030, 0.026, 0.040])
        fore = 1 - smooth(1.0, 2.0, (near / room).min(1))
        fore *= smooth(0.004, 0.016, x * flip)           # nothing of the breast bone
        fore *= np.maximum(smooth(-0.006, 0.030, z - 0.30 * (0.10 - y)), 1 - smooth(0.02, 0.035, y))
        limb(fore, [name + side for name in ("blade", "arm", "fore", "paw")],
             [(JOINTS["arm" + side], (0, -0.9, 0.1), 0.022), (JOINTS["fore" + side], (0, -1, 0.05), 0.022), (JOINTS["paw" + side], (0, -0.6, 0.8), 0.014)])

        # A hind leg: its haunch and its foot, and as far round them as the skin gives way.
        foot = along(points, JOINTS["foot" + side], JOINTS["toes" + side]), along(points, JOINTS["toes" + side], ENDS["toes" + side])
        own = outer & (x * flip > 0.070) & within(HAUNCH, z, y)
        own |= outer & (np.minimum(foot[0][0], foot[1][0]) < 0.020) & (foot[0][1] > 0.45) & (y < 0.055)
        hind = 1 - smooth(0.004, 0.050, far(points, skin, np.flatnonzero(own)))
        mine = x * flip > 0
        hind = np.where(outer, hind, np.where(deep > 0, 1 - smooth(0.45, 1.0, deep), 0) * mine)
        hind[~outer & mine] = np.where(deep[~outer & mine] < 0, 0, hind[~outer & mine])
        knee, heel, toes = (np.array(JOINTS[name + side]) for name in ("shin", "foot", "toes"))
        limb(hind, [name + side for name in ("thigh", "shin", "foot", "toes")],
             [(knee, (0, -0.94, 0.34), 0.024), (heel, (0, -0.885, 0.468), 0.012), (toes, toes - heel, 0.012)])
    tail = 1 - smooth(0.006, 0.030, along(points, JOINTS["tail"], ENDS["tail"])[0])
    limb(np.where(outer, tail, 0), ["tail"], [])
    return held / held.sum(1, keepdims=True)


# ---- Fewer triangles ------------------------------------------------------------------------------------------------

def reduced(points, faces, count):
    """The half with that many triangles, and a layout for its picture. Its middle stays in the middle."""
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = mesh.into_blender(points, faces)
    mesh.change(ob, "DECIMATE", ratio=count / len(faces))
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=np.radians(66), island_margin=0.006, area_weight=0.2)
    bpy.ops.object.mode_set(mode="OBJECT")
    points, faces, places, uv = mesh.out_of_blender(ob)
    keep = ~flaps(faces)
    return in_the_middle(points, faces), faces[keep], uv[places[keep]]


def flaps(faces):
    """Which triangles only hang on an edge that two others share already. There are a few where the skin was very fine."""
    sides = np.sort(np.stack([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]], 1), axis=2)
    _, which, many = np.unique(sides.reshape(-1, 2), axis=0, return_inverse=True, return_counts=True)
    many = np.sort(many[which.ravel()].reshape(-1, 3), axis=1)
    return (many[:, 1] == 1) & (many[:, 2] > 2)


def in_the_middle(points, faces):
    """The points of the cut are where it was again, after some of them were taken away."""
    points, cut = points.copy(), np.concatenate([ring for ring in mesh.rings(faces) if len(ring) > 20])
    points[cut, 0] = 0
    return points


def both_sides(points, faces, uv, held):
    """The whole animal out of its left half. Both sides have the same picture."""
    names = list(BONES)
    other = [names.index(name[:-1] + {"L": "R", "R": "L"}[name[-1]]) if name[-1] in "LR" else k for k, name in enumerate(names)]
    half = len(points)
    middle = points[:, 0] == 0
    held[middle] = (held[middle] + held[middle][:, other]) / 2
    points, faces, held, _ = mirrored(points, faces, held)
    held[half:] = held[half:][:, other]
    return points, faces, np.concatenate([uv, uv[:, ::-1]]), held


NEAR, FAR = 4200, 800


def hare(path):
    """The hare as it sits: what is seen of it from near by and from far off, and its picture. And the fine skin that they are made
    of, whole, with its triangles."""
    points, faces, corners, picture = scan(path)
    ahead = looking_ahead(points, faces)
    fine, triangles, deep, from_where = halved(*shut(ahead, faces, points))
    fine = without_a_crease(fine, triangles)
    whole, both, inside, _ = mirrored(fine, triangles, deep)
    whole = with_a_tail(whole)
    fine, held = whole[:len(fine)], weights(whole, both, inside)[:len(fine)]
    source = (fine, triangles, from_where), (points, faces, corners, picture)
    return finished(fine, triangles, held, JOINTS, source), (whole, both), source


def finished(fine, triangles, held, joints, source):
    """A hare out of its left half: near, far and its picture. `source` is where that comes from: the fine half of the one that sits,
    and the scan."""
    few, few_faces, uv = reduced(fine, triangles, NEAR // 2)
    on, part, _ = mesh.Surface(fine, triangles).closest(few)
    few_held = (held[triangles[on]] * part[..., None]).sum(1)
    here = np.array([joints[name] for name in BONES], float)
    near = Boned(*both_sides(few, few_faces, uv, few_held), BONES, list(here))
    light = open_to_it(near)[:len(few)]
    # Its colours are those of the same places on the one that sits.
    seated = few + few_held @ (np.array([JOINTS[name] for name in BONES], float) - here)
    colours = coat.painted(few, seated, few_faces, uv, few_held, list(BONES), (JOINTS["earL"], ENDS["earL"]), *source, light)
    fewer, faces, uv, held = packing.lighter(few, few_faces, uv, few_held, FAR / NEAR)
    return near, Boned(*both_sides(in_the_middle(fewer, faces), faces, uv, held), BONES, list(here)), colours


def open_to_it(animal):
    """How much of the light gets to every point while it sits in the grass like that. The game throws no shadows as small as those."""
    ground = np.array([(-1, 0, -1), (-1, 0, 1), (1, 0, 1), (1, 0, -1)], float)
    solid = np.concatenate([animal.points, ground]), np.concatenate([animal.faces, len(animal.points) + np.array([(0, 1, 2), (0, 2, 3)])])
    found, round_about = relief.light(animal.points, mesh.normals(animal.points, animal.faces), solid, 0.15, 0.002), mesh.neighbours(animal.faces, len(animal.points))
    return 0.5 * found + 0.5 * (round_about @ found)
