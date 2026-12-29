"""What the file of a deer has in it: its skin near and far, and every way that it stands, moves and falls."""
from functools import partial

import bpy

import mesh
import paces
import packing
import poses
from figure import Figure
from packing import joined, lighter

SLIDING = ("neck1", "neck2", "neck3", "head")       # the bones whose joints move while it grazes
MIDDLE = (0, 0, 0.244)      # so far forward its place in the game is halfway between its fore and hind hooves: it turns there


def body(animal, strides, rest):
    """The bytes of the file."""
    figure = Figure(animal)
    return packing.file(figure, *skins(figure), movements(figure, strides, rest), SLIDING, MIDDLE)


def skins(figure):
    """The skin to be seen from near and the one from far away: points, faces, uv of every corner, and weights."""
    def part(first, count):
        needed, faces = mesh.used(figure.faces[first:first + count])
        return figure.points[needed], faces, figure.uv[first:first + count], figure.weights[needed]

    skin, antlers, eyes = (part(first, count) for first, count in figure.parts)
    antlers = [antlers] if len(antlers[1]) else []
    bpy.ops.wm.read_factory_settings(use_empty=True)
    near = joined([skin, *antlers, lighter(*eyes, 0.36)])
    far = joined([lighter(*skin, 0.20), *(lighter(*both, 0.36) for both in antlers), lighter(*eyes, 0.08)])
    return near, far


def movements(figure, strides, rest):
    """Name, number of frames, seconds, whether it goes round and round, metres in a second, and what it is."""
    yield "stand", 96, 8.0, True, 0, partial(poses.stand, figure)
    yield "alert", 50, 5.0, True, 0, partial(poses.alert, figure)
    yield "graze", 90, 6.0, True, 0, poses.grazing(figure)
    yield "walk", 32, paces.SECONDS, True, paces.STRIDE / paces.SECONDS, paces.pace(figure, "walk", strides)
    for name, frames in (("trot", 24), ("canter", 24), ("flight", 28)):
        fast = paces.FAST[name]
        yield name, frames, fast.seconds, True, fast.stride / fast.seconds, paces.pace(figure, name, strides)
    yield "fall", 52, poses.FALL_SECONDS, False, 0, poses.falling(figure, rest.values)
