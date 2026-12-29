"""Makes the crab out of the scan of one in a museum.

    python make.py <folder with the GLB file> <Resources folder>

Writes `crab.body` (skeleton, skin near and far, and everything that it does) and its picture, `crab.jpg`.

Wants in the first folder, from Sketchfab and CC0:

    crab.glb    "Carcinus maenas" of the State Darwin Museum in Moscow, a scan

See also Resources/ASSETS.md. What the other animals need as well is in `../deer`: how a mesh is read and changed, how it bends, and
how the file for the game is written.

Needs Blender as a module (`bpy`), numpy, scipy and pillow, and takes a few seconds. The two files in Resources were made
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

import moves
import packing
import shell


def write(path, contents):
    with open(path, "wb") as file:
        file.write(contents)
    print(f"{os.path.basename(path)}: {len(contents) // 1024} KB", flush=True)


def movements(crab):
    """Name, number of frames, seconds, whether it goes round and round, metres in a second, and what it is."""
    yield "stand", 72, 6.0, True, 0, partial(moves.stand, crab)
    yield "run", 30, moves.STEP_SECONDS, True, moves.STRIDE / moves.STEP_SECONDS, partial(moves.run, crab)
    yield "feed", 100, moves.FEED_SECONDS, False, 0, partial(moves.feed, crab)
    yield "threat", 40, 2.0, True, 0, partial(moves.threat, crab)
    yield "held", 24, 0.8, True, 0, partial(moves.held, crab)


def skin(crab):
    return crab.points, crab.faces, crab.uv, crab.weights


def main(source, resources):
    near, far, picture = shell.crab(os.path.join(source, "crab.glb"))
    write(os.path.join(resources, "crab.body"), packing.file(near, skin(near), skin(far), movements(near)))
    file = io.BytesIO()
    Image.fromarray(picture).save(file, "JPEG", quality=90, subsampling=0)
    write(os.path.join(resources, "crab.jpg"), file.getvalue())


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
