"""The deer's bones, and the body of "Little Buck 2.0" hung on them.

The body is stood up the way the game has everything: feet on the ground at y = 0, looking along +z, +x on its left,
in metres. Then Blender works out how much each bone has to say at every point of the skin.
"""
import bpy                          # first: it brings bmesh and mathutils with it
import bmesh
import numpy as np
from mathutils import Vector
from scipy.spatial import cKDTree

import glb
import mesh

WITHERS = 0.92                      # how high the shoulder is
STRETCH = 0.07                      # how much longer the trunk is made, all of it between the last rib and the shoulder

# Every joint, read off drawings of the model from the side and from the front: name, parent, place.
# Those of the legs and ears are the left ones, and the right ones are their mirror image.
MIDDLE = (
    ("hips", None, (0, 0.800, -0.470)),
    ("loin", "hips", (0, 0.800, -0.310)),
    ("back", "loin", (0, 0.785, -0.150)),
    ("chest", "back", (0, 0.775, 0.010)),
    ("neck1", "chest", (0, 0.790, 0.135)),
    ("neck2", "neck1", (0, 0.905, 0.205)),
    ("neck3", "neck2", (0, 1.015, 0.262)),
    ("head", "neck3", (0, 1.120, 0.312)),
    ("jaw", "head", (0, 1.075, 0.350)),
    ("tail1", "hips", (0, 0.872, -0.592)),
    ("tail2", "tail1", (0, 0.884, -0.680)),
)
SIDES = (
    ("ear", "head", (0.058, 1.166, 0.300)),
    ("scapula", "chest", (0.062, 0.830, 0.062)),
    ("humerus", "scapula", (0.088, 0.632, 0.135)),
    ("radius", "humerus", (0.082, 0.530, 0.034)),
    ("fore", "radius", (0.075, 0.312, 0.043)),
    ("forepastern", "fore", (0.075, 0.078, 0.044)),
    ("forehoof", "forepastern", (0.075, 0.032, 0.068)),
    ("femur", "hips", (0.080, 0.765, -0.490)),
    ("tibia", "femur", (0.105, 0.560, -0.400)),
    ("hind", "tibia", (0.078, 0.368, -0.584)),
    ("hindpastern", "hind", (0.075, 0.082, -0.508)),
    ("hindhoof", "hindpastern", (0.075, 0.034, -0.488)),
)
# Where a bone ends that no other one goes on from.
TIPS = {
    "head": (0, 1.045, 0.515),
    "jaw": (0, 1.012, 0.490),
    "tail2": (0, 0.825, -0.788),
    "ear": (0.165, 1.245, 0.205),
    "forehoof": (0.075, 0.002, 0.108),
    "hindhoof": (0.075, 0.002, -0.445),
}
# Which one goes on where there is a choice.
ONWARDS = {
    "hips": "loin", "loin": "back", "back": "chest", "chest": "neck1",
    "neck1": "neck2", "neck2": "neck3", "neck3": "head", "tail1": "tail2",
}


def bones():
    """The names, the parents as numbers (-1 for the hips), and where every bone begins and ends."""
    found = [(name, parent, place, TIPS.get(name)) for name, parent, place in MIDDLE]
    for side, sign in (("L", 1), ("R", -1)):
        for name, parent, (x, y, z) in SIDES:
            above = parent if parent in ("head", "chest", "hips") else parent + side
            tip = TIPS.get(name)
            found.append((name + side, above, (x * sign, y, z), tip and (tip[0] * sign, *tip[1:])))
    names = [name for name, *_ in found]
    parents = [names.index(parent) if parent else -1 for _, parent, *_ in found]
    joints = [place for _, _, place, _ in found]
    ends = []
    for index, (name, _, _, tip) in enumerate(found):
        if tip is None:
            after = names.index(ONWARDS[name]) if name in ONWARDS else parents.index(index)
            tip = joints[after]
        ends.append(tip)
    return names, parents, lengthened(joints), lengthened(ends)


def lengthened(points):
    """The model's trunk is 0.87 of its height; a whitetail's is about as long as it is high. What is behind the
    shoulder moves back, smoothly."""
    points = np.array(points, float)
    z = points[:, 2]
    points[:, 2] = z - STRETCH * mesh.smooth(0.0, -0.36, z)
    return points


def standing(path):
    """The skin and the eyes of the model, on their feet and looking ahead."""
    meshes = {found.name.split("_")[0]: found for found in glb.File(path).meshes()}
    skin, eyes = meshes["Deer-lowP"], meshes["Eyes"]
    ground = skin.points[:, [0, 2]]
    centre = ground.mean(0)
    forwards, left, middle = facing(ground - centre, skin.points[:, 1])

    def turned(points):
        flat = points[:, [0, 2]] - centre
        return np.stack([flat @ left - middle, points[:, 1], flat @ forwards], 1)

    points = turned(skin.points)
    x, y, z = points.T
    hooves = z[y < 0.15]
    shoulder = hooves[hooves > hooves.mean()].mean()        # it is right over the fore feet
    back = (np.abs(x) < 0.12) & (y < 6) & (y > 3) & (np.abs(z - shoulder) < 0.25)
    scale = WITHERS / y[back].max()
    lowest = min(y.min(), 0)
    placed = []
    for part in (skin, eyes):
        points = (turned(part.points) - [0, lowest, 0]) * scale
        normals = np.stack([part.normals[:, [0, 2]] @ left, part.normals[:, 1], part.normals[:, [0, 2]] @ forwards], 1)
        faces = part.faces
        if (mesh.across(points, faces) * normals[faces[:, 0]]).sum() < 0:
            faces = faces[:, ::-1]
        placed.append(part._replace(points=points, faces=faces))
    return placed


def facing(ground, height):
    """Which way the body looks, which way is its left, and how far aside its middle is, all seen from above."""
    long = np.linalg.svd(ground, full_matrices=False)[2][0]
    best = None
    for angle in np.radians(np.arange(-8, 8.01, 0.25)):     # exactly along it is where it is its own mirror image
        c, s = np.cos(angle), np.sin(angle)
        forwards = np.array([long[0] * c - long[1] * s, long[0] * s + long[1] * c])
        left = np.array([forwards[1], -forwards[0]])
        aside = ground @ left
        for middle in np.linspace(-0.15, 0.15, 13):
            points = np.stack([aside - middle, height, ground @ forwards], 1)
            points = points[points[:, 1] < 4.6]             # without the head and the antlers
            error = cKDTree(points).query((points * [-1, 1, 1])[::3])[0].mean()
            if best is None or error < best[0]:
                best = error, forwards, left, middle
    _, forwards, left, middle = best
    if (ground @ forwards)[height > 5.4].mean() < 0:        # the head is in front
        return -forwards, -left, -middle
    return forwards, left, middle


def rig(path):
    """The body with one round of smoothing, and for every point of it how much each bone holds it."""
    skin, eyes = standing(path)
    names, parents, joints, ends = bones()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    points = lengthened(skin.points)
    welded, faces, whole = mesh.weld(points, skin.faces)
    ob = mesh.into_blender(welded, faces)
    mesh.paint(ob, skin.uv[skin.faces[whole]])
    # Two triangles that make a flat face become one before it is smoothed.
    pairs = bmesh.new()
    pairs.from_mesh(ob.data)
    bmesh.ops.join_triangles(
        pairs, faces=pairs.faces[:], cmp_uvs=True, cmp_seam=False, angle_face_threshold=0.7, angle_shape_threshold=0.9)
    pairs.to_mesh(ob.data)
    pairs.free()
    mesh.change(ob, "SUBSURF", levels=1, render_levels=1, uv_smooth="PRESERVE_BOUNDARIES")
    weights = heat(ob, names, parents, joints, ends)
    points, faces, corners, uv = mesh.out_of_blender(ob)
    return dict(
        points=points, faces=faces, corners=corners, uv=uv, weights=weights,
        names=np.array(names), parents=np.array(parents), joints=joints, ends=ends,
        eyes=lengthened(eyes.points), eye_faces=eyes.faces)


def heat(ob, names, parents, joints, ends):
    """Blender's "heat" weights, worked out along the bones."""
    frame = bpy.data.objects.new("bones", bpy.data.armatures.new("bones"))
    bpy.context.collection.objects.link(frame)
    bpy.context.view_layer.objects.active = frame
    bpy.ops.object.mode_set(mode="EDIT")
    made = [frame.data.edit_bones.new(name) for name in names]
    for bone, parent, joint, end in zip(made, parents, joints, ends):
        bone.head, bone.tail = Vector(joint), Vector(end)
        if parent >= 0:
            bone.parent = made[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    ob.select_set(True)
    frame.select_set(True)
    bpy.context.view_layer.objects.active = frame
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    return mesh.weights(ob, names)
