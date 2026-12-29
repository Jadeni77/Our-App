"""Makes the herring gull, once standing and once with its wings open, out of two models of gulls.

    python make.py <folder with the two GLB files> <Resources folder>

Writes `gull-stands.body` and `gull-flies.body` (skeleton, skin near and far, and every way it stands, walks and flies)
with the picture of each, `gull-stands.jpg` and `gull-flies.jpg`.

Wants in the first folder, both from Sketchfab and both CC BY 4.0:

    gull.glb        "Herring Gull" of the Carnegie Museum of Natural History, a scan: the one that stands
    gullwings.glb   "seagull v1" by Julian Johnson-Mortimer: the one that flies

See also Resources/ASSETS.md. What the deer needs as well is in `../deer`: how a mesh is read and changed, and how the
file for the game is written.

Needs Blender as a module (`bpy`), numpy, scipy and pillow, and takes a few seconds. The four files in Resources were made
with bpy 5.0.1, numpy 1.26.4, scipy 1.17.1 and pillow 13.0.0. With those they come out the same to the last byte.
"""
import io
import os
import sys
from functools import partial

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, "..", "deer")]             # python -I leaves them out
os.environ["OMP_NUM_THREADS"] = "1"             # a sum that several threads share can end in other last digits

from PIL import Image

import flying
import moves
import packing
import standing


def write(path, contents):
    with open(path, "wb") as file:
        file.write(contents)
    print(f"{os.path.basename(path)}: {len(contents) // 1024} KB", flush=True)


def jpeg(picture):
    file = io.BytesIO()
    Image.fromarray(picture).save(file, "JPEG", quality=90, subsampling=0)
    return file.getvalue()


def on_the_ground(bird):
    """Name, number of frames, seconds, whether it goes round and round, metres in a second, and what it is."""
    yield "stand", 96, 8.0, True, 0, partial(moves.stand, bird)
    yield "alert", 60, 4.0, True, 0, partial(moves.alert, bird)
    yield "walk", 28, moves.STEP_SECONDS, True, moves.STRIDE / moves.STEP_SECONDS, partial(moves.walk, bird)
    yield "peck", 72, 2.8, False, 0, partial(moves.peck, bird)
    yield "call", 132, moves.CALL_SECONDS, False, 0, partial(moves.call, bird)
    yield "spring", 16, 0.36, False, 0, partial(moves.spring, bird)


def in_the_air(bird):
    yield "flap", 20, 0.36, True, 0, partial(moves.flap, bird)
    yield "climb", 20, 0.26, True, 0, partial(moves.climb, bird)
    yield "glide", 60, 6.0, True, 0, partial(moves.glide, bird)
    yield "brake", 20, 0.28, True, 0, partial(moves.brake, bird)
    yield "spread", 10, 0.20, False, 0, partial(moves.spread, bird)


def skin(bird):
    return bird.points, bird.faces, bird.uv, bird.weights


def main(source, resources):
    near, far, picture = standing.standing(os.path.join(source, "gull.glb"))
    write(os.path.join(resources, "gull-stands.body"), packing.file(near, skin(near), skin(far), on_the_ground(near)))
    write(os.path.join(resources, "gull-stands.jpg"), jpeg(picture))
    near, far, picture = flying.flying(os.path.join(source, "gullwings.glb"))
    write(os.path.join(resources, "gull-flies.body"), packing.file(near, skin(near), skin(far), in_the_air(near)))
    write(os.path.join(resources, "gull-flies.jpg"), jpeg(picture))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
