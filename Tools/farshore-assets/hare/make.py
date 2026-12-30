"""Makes the hare, once sitting and once with its legs free, out of the scan of one in a museum.

    python make.py <folder with the GLB file> <Resources folder>

Writes `hare-sits.body` and `hare-runs.body` (skeleton, skin near and far, and everything that it does) with the picture of
each, `hare-sits.jpg` and `hare-runs.jpg`.

Wants in the first folder, from Sketchfab and CC BY 4.0:

    arctichare.glb    "Arctic Hare" of the Carnegie Museum of Natural History, a scan

The one in the museum sits, and its legs are one piece with its body. So the one that runs has only its head. The rest of
it is built from measurements, and is painted with the same fur.

See also Resources/ASSETS.md. What the other animals need as well is in `../deer`: how a mesh is read and changed, how it bends, and
how the file for the game is written.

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

import body
import moves
import packing
import rounding
import running


def write(path, contents):
    with open(path, "wb") as file:
        file.write(contents)
    print(f"{os.path.basename(path)}: {len(contents) // 1024} KB", flush=True)


def jpeg(picture):
    file = io.BytesIO()
    Image.fromarray(picture).save(file, "JPEG", quality=90, subsampling=0)
    return file.getvalue()


def sitting(hare):
    """Name, number of frames, seconds, whether it goes round and round, metres in a second, and what it is."""
    yield "sit", 90, 6.0, True, 0, partial(moves.sit, hare, body.ENDS)


def moving(hare):
    ends = running.ENDS
    yield "crouch", 2, 1.0, True, 0, lambda p: moves.crouch(hare, ends)
    yield "nibble", 75, 3.0, True, 0, partial(moves.nibble, hare, ends)
    yield "listen", 90, 6.0, True, 0, partial(moves.up, hare, ends)
    yield "lie", 40, 2.0, True, 0, partial(moves.flat, hare, ends)
    yield "hop", 40, moves.HOP_SECONDS, True, moves.HOP_METRES / moves.HOP_SECONDS, partial(moves.hop, hare, ends)
    yield "run", 48, moves.RUN_SECONDS, True, moves.RUN_METRES / moves.RUN_SECONDS, partial(moves.run, hare, ends)
    yield "fall", 24, 0.7, False, 0, partial(moves.fall, hare, ends)
    yield "held", 2, 1.0, True, 0, partial(moves.held, hare, ends)


def skin(hare):
    return hare.points, hare.faces, hare.uv, hare.weights


def main(source, resources):
    (near, far, picture), whole, scan = body.hare(os.path.join(source, "arctichare.glb"))
    write(os.path.join(resources, "hare-sits.body"), packing.file(near, skin(near), skin(far), sitting(near)))
    write(os.path.join(resources, "hare-sits.jpg"), jpeg(picture))
    ball = near.posed(*moves.sit(near, body.ENDS, 0)), near.faces
    near, far, picture = running.hare(whole, scan)
    goes = rounding.rounded(near, *moves.crouch(near, running.ENDS), *ball)
    round = goes, rounding.followed(near, goes, far)
    write(os.path.join(resources, "hare-runs.body"), packing.file(near, skin(near), skin(far), moving(near), other=round))
    write(os.path.join(resources, "hare-runs.jpg"), jpeg(picture))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
