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
import copy
import io
import os
import sys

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


# So much larger than the one in the museum: from where the camera of the game is that one is hard to see. Its shell is 22 cm
# wide then. The largest there are have one of about 30.
LARGER = 1.2


def grown(crab):
    crab = copy.copy(crab)
    crab.points, crab.joints = crab.points * LARGER, crab.joints * LARGER
    return crab


def movements(crab):
    """Name, number of frames, seconds, whether it goes round and round, metres in a second, and what it is. All of it is worked
    out for the one in the museum, and a larger one bends in the same way."""
    def larger(movement):
        def moved(p):
            pose, move = movement(crab, p)
            return pose, move * LARGER
        return moved
    yield "stand", 72, 6.0, True, 0, larger(moves.stand)
    yield "run", 30, moves.STEP_SECONDS, True, moves.STRIDE * LARGER / moves.STEP_SECONDS, larger(moves.run)
    yield "feed", 100, moves.FEED_SECONDS, False, 0, larger(moves.feed)
    yield "threat", 40, 2.0, True, 0, larger(moves.threat)
    yield "held", 24, 0.8, True, 0, larger(moves.held)


def skin(crab):
    return crab.points, crab.faces, crab.uv, crab.weights


def main(source, resources):
    near, far, picture = shell.crab(os.path.join(source, "crab.glb"))
    picture = shell.shaded(picture, near, *moves.stand(near, 0))
    big = grown(near)
    write(os.path.join(resources, "crab.body"), packing.file(big, skin(big), skin(grown(far)), movements(near)))
    file = io.BytesIO()
    Image.fromarray(picture).save(file, "JPEG", quality=90, subsampling=0)
    write(os.path.join(resources, "crab.jpg"), file.getvalue())


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
