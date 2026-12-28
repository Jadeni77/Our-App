"""Makes the white-tailed deer, a buck and a doe, out of two models of other deer.

    python make.py <folder with the two GLB files> <work folder> <Resources folder>

Writes `deer-buck.body` and `deer-doe.body` (skeleton, skin near and far, and
every way they stand, move and fall), `deer.jpg`, the coat of both, and
`deer-n.jpg`, its relief, with how rough it is where blue would be.

Wants in the first folder, both from Sketchfab and both CC BY 4.0:

    littlebuck.glb  "Little Buck 2.0" by TheCaitasaurus: the body
    deerhead.glb    "Mounted Deer by Leonard Dunalp" by Andre Bond Sr., a scan:
                    the head, the antlers, and what the coat looks like

How they walk, trot and gallop is measured from Eadweard Muybridge, Animal
Locomotion, 1887 (public domain): the goat that walks, the fallow deer that
trots, the Virginia deer that gallops. The numbers are in `plates.py`. See also
Resources/ASSETS.md.

Every step keeps what it makes in the work folder. What is there already and is
not older than what it was made from is used again, so a run that was stopped
can go on. After a change to these scripts start with an empty work folder.

Needs Blender as a module (`bpy`), numpy, scipy and pillow, and takes about a
minute. The four files in Resources were made with bpy 5.0.1, numpy 1.26.4,
scipy 1.17.1 and pillow 13.0.0. With those they come out the same to the last
byte. All four belong together: do not mix those of different runs.
"""
import io
import os
import shutil
import sys
import time
from types import SimpleNamespace

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))      # python -I leaves it out
os.environ["OMP_NUM_THREADS"] = "1"             # a sum that several threads share can end in other last digits

import numpy as np
from PIL import Image

import antlers
import bodyfile
import coat
import fur
import head
import layout
import paces
import poses
import relief
import shape
import skeleton


def jpeg(picture, quality):
    file = io.BytesIO()
    Image.fromarray(picture).save(file, "JPEG", quality=quality, subsampling=0)
    return file.getvalue()


def pictures(animal, hair, painted, body_file):
    return jpeg(painted.colour, 90), jpeg(relief.relief(animal, hair, painted, body_file), 88)


# What each step makes, out of what, and how: with a dictionary of arrays for an .npz, and with bytes for anything else.
STEPS = (
    (("body.npz",), ("littlebuck.glb",), skeleton.rig),
    (("scan.npz",), ("deerhead.glb",), head.scan),
    (("wrapped.npz",), ("body.npz", "scan.npz"), head.wrap),
    (("antler.npz",), ("scan.npz",), antlers.antler),
    (("buck-shape.npz", "doe-shape.npz"), ("wrapped.npz",), shape.animals),
    (("buck.npz", "doe.npz"), ("buck-shape.npz", "doe-shape.npz", "antler.npz"), layout.finished),
    (("fur.npz",), ("scan.npz", "deerhead.glb"), fur.samples),
    (("hair.npz",), ("buck.npz", "fur.npz"), fur.lay),
    (("open.npz",), ("buck.npz",), relief.openness),
    (("coat.npz",), ("buck.npz", "hair.npz", "open.npz", "scan.npz", "antler.npz", "deerhead.glb"), coat.paint),
    (("deer.jpg", "deer-n.jpg"), ("buck.npz", "hair.npz", "coat.npz", "littlebuck.glb"), pictures),
    (("strides.npz",), ("buck.npz",), paces.strides),
    (("buck-rest.npz",), ("buck.npz",), poses.settle),
    (("doe-rest.npz",), ("doe.npz",), poses.settle),
    (("deer-buck.body",), ("buck.npz", "strides.npz", "buck-rest.npz"), bodyfile.body),
    (("deer-doe.body",), ("doe.npz", "strides.npz", "doe-rest.npz"), bodyfile.body),
)


def read(path):
    """The arrays of an .npz. Of a .glb only where it is."""
    if path.endswith(".glb"):
        return path
    with np.load(path) as file:
        return SimpleNamespace(**file)


def write(path, result):
    """Under another name first, so that a run that is stopped here leaves no half a file."""
    with open(path + ".new", "wb") as file:
        if isinstance(result, dict):
            np.savez(file, **result)
        else:
            file.write(result)
    os.replace(path + ".new", path)


def main(source, work, resources):
    os.makedirs(work, exist_ok=True)
    begun = time.time()
    for made, needed, how in STEPS:
        targets = [os.path.join(work, name) for name in made]
        given = [os.path.join(source if name.endswith(".glb") else work, name) for name in needed]
        since = max(os.path.getmtime(path) for path in given)
        if all(os.path.exists(path) and os.path.getmtime(path) >= since for path in targets):
            print(f"  {', '.join(made)}: there already", flush=True)
            continue
        start = time.time()
        results = how(*(read(path) for path in given))
        for path, result in zip(targets, results if isinstance(results, tuple) else (results,)):
            write(path, result)
        print(f"  {', '.join(made)}: {time.time() - start:.0f} s", flush=True)
    for name in ("deer-buck.body", "deer-doe.body", "deer.jpg", "deer-n.jpg"):
        shutil.copyfile(os.path.join(work, name), os.path.join(resources, name))
        print(f"{name}: {os.path.getsize(os.path.join(resources, name)) // 1024} KB")
    print(f"{time.time() - begun:.0f} s")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
