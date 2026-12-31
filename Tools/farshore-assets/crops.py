"""Sweet potatoes: their leaves, and what grows in the ground.

    python crops.py <models dir> <Resources>

The leaves are photographs of six heart-shaped ones, each with its stalk. Here every one of them is stood up in a
field of its own, stalk down, and there is a second sheet of the same six as they are when they get old: yellow, and
brown at the edge. Along the bottom of both runs a strip of what the vines are made of.

The root is a scan of a stubby one. It is made longer and thinner at the ends, as most of them are.

Needs Blender as a module (`bpy`), numpy, scipy and pillow. The sources and their licences are in Resources/ASSETS.md.
"""
import json, os, sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plants import bleed, load, simplify, unit

# How large a sheet is, how many leaves are beside each other and below each other, and how high the strip is.
SIDE, ACROSS, DOWN, STRIP = 768, 3, 2, 36
# How long a root is and how thick, in metres.
LONG, THICK = 0.165, 0.066


def to_light(c): return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
def to_picture(c): return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.clip(c, 0, None) ** (1 / 2.4) - 0.055)


def leaves(folder, out):
    from PIL import Image
    from scipy import ndimage
    name = os.path.join(folder, "LeafSet023", "LeafSet023_2K-JPG_")
    colour, there = Image.open(name + "Color.jpg").convert("RGB"), Image.open(name + "Opacity.jpg").convert("L")
    wide, high = colour.size
    cell = (SIDE // ACROSS, (SIDE - STRIP) // DOWN)
    fresh, places = Image.new("RGBA", (SIDE, SIDE)), []
    for n in range(6):
        left, top = n % 2 * wide // 2, n // 2 * high // 3
        box = (left, top, left + wide // 2, top + high // 3)
        leaf = colour.crop(box); leaf.putalpha(there.crop(box))
        # Its stalk is on the left and its tip on the right. Turned so that the one is straight below the other.
        a = np.asarray(leaf)[..., 3] > 128; ys, xs = np.nonzero(a)
        stalk, tip = np.array([xs.min(), ys[xs <= xs.min() + 6].mean()]), np.array([xs.max(), ys[xs >= xs.max() - 6].mean()])
        long, way = np.linalg.norm(tip - stalk), (tip - stalk) / np.linalg.norm(tip - stalk)
        # As large as fits, with two pixels round it.
        side = np.array([way[1], -way[0]]); aside = (np.stack([xs, ys], 1) - stalk) @ side
        size = min((cell[1] - 6) / long, (cell[0] / 2 - 3) / np.abs(aside).max())
        foot = np.array([cell[0] / 2, 3 + (cell[1] - 6 + long * size) / 2])
        # What pixel of the photograph goes to one of the field: up there is along the leaf here, and to the right there is to its right.
        m = np.array([[-side[0], -way[0]], [-side[1], -way[1]]]) / size; at = stalk - m @ foot
        # Its edge is smoother if it is made smaller in two steps.
        big = leaf.transform((cell[0] * 2, cell[1] * 2), Image.Transform.AFFINE, (*(m[0] / 2), at[0], *(m[1] / 2), at[1]), Image.Resampling.BICUBIC).resize(cell, Image.Resampling.LANCZOS)
        spot = (n % ACROSS * cell[0], n // ACROSS * cell[1]); fresh.paste(big, spot)
        solid = np.asarray(big)[..., 3] > 128; rows = np.nonzero(solid.any(1))[0]; wides = solid.sum(1)
        # Where the stalk goes over into the leaf, and how far out that goes: for whoever bends it.
        joint = max(y for y in rows if wides[y] > cell[0] * 0.16)
        places.append(dict(foot=[float((spot[0] + foot[0]) / SIDE), float((spot[1] + rows.max()) / SIDE)], joint=float((spot[1] + joint) / SIDE), tip=float((spot[1] + rows.min()) / SIDE),
                           half=float(max(np.nonzero(solid.any(0))[0].max() - foot[0], foot[0] - np.nonzero(solid.any(0))[0].min()) / SIDE)))
    c = np.asarray(fresh).astype(np.float64) / 255; rgb, alpha = to_light(c[..., :3]), c[..., 3]
    # They were photographed with the light coming through them. In a field they are as dark as everything else that grows on the island.
    green = rgb * [0.36, 0.35, 0.55]
    rng = np.random.default_rng(23)
    def patches(size):
        noise = ndimage.gaussian_filter(rng.standard_normal((SIDE, SIDE)), size, mode="wrap"); return (noise - noise.min()) / np.ptp(noise)
    # From the edge inward, and between the veins before them.
    inside = ndimage.distance_transform_edt(alpha > 0.5) / (cell[0] / 2)
    light = (rgb @ [0.25, 0.65, 0.10]); vein = np.clip((light - ndimage.gaussian_filter(light, 6)) / 0.05, 0, 1)
    # No two of them are as far gone. Some of it stays green along the veins, and it dries up from the edge, but not all round.
    far = np.zeros((SIDE, SIDE))
    for n, much in enumerate((0.95, 0.55, 0.80, 0.70, 1.05, 0.45)):
        far[n // ACROSS * cell[1]:(n // ACROSS + 1) * cell[1], n % ACROSS * cell[0]:(n % ACROSS + 1) * cell[0]] = much
    gone = np.clip(far + (patches(30) - 0.5) * 1.5 + (patches(8) - 0.5) * 0.7 - inside * 0.35 - vein * 0.35, 0, 1)
    brown = np.clip((0.55 - inside * 5) * 2 * np.clip(patches(26) * 3.4 - 1.5, 0, 1) + (patches(9) - 0.70) * 5, 0, 1) * (0.55 + 0.45 * gone)
    shade = (light / light[alpha > 0.5].mean())[..., None]
    old = green * (1 - gone[..., None]) + shade * [0.42, 0.30, 0.035] * gone[..., None]
    old = old * (1 - brown[..., None]) + shade * [0.13, 0.066, 0.024] * brown[..., None]
    # Vine: green, reddish on one side, with fibres along it.
    across = np.linspace(-1, 1, STRIP)[:, None]; fibre = ndimage.gaussian_filter(rng.standard_normal((STRIP, SIDE)), (0.7, 22), mode="wrap"); fibre /= np.abs(fibre).max()
    red = np.clip(across * 0.6 + 0.35 + fibre * 0.5, 0, 1)[..., None]
    vine = (np.array([0.075, 0.125, 0.028]) * (1 - red) + np.array([0.130, 0.050, 0.040]) * red) * (1 + 0.35 * fibre[..., None])
    sheets = []
    for painted, dry in ((green, 0.0), (old, 0.65)):
        painted, whole = painted.copy(), alpha.copy()
        painted[-STRIP:] = vine * (1 - dry) + np.array([0.20, 0.13, 0.06]) * (1 + 0.3 * fibre[..., None]) * dry; whole[-STRIP:] = 1
        sheets.append(bleed(Image.fromarray((np.dstack([np.clip(to_picture(painted), 0, 1), whole]) * 255 + 0.5).astype(np.uint8), "RGBA")))
    both = Image.new("RGBA", (SIDE, SIDE * 2)); [both.paste(s, (0, SIDE * n)) for n, s in enumerate(sheets)]
    both.save(os.path.join(out, "crop-leaves.png"), optimize=True)
    print("leaves:", *(json.dumps({k: [round(x, 4) for x in v] if isinstance(v, list) else round(v, 4) for k, v in p.items()}) for p in places), sep="\n  ")


def root(folder, out):
    from PIL import Image
    source = os.path.join(folder, "sweet_potato", "textures", "sweet_potato_")
    colour = Image.open(source + "diff_1k.jpg").convert("RGB").resize((512, 512), Image.Resampling.LANCZOS)
    c = to_light(np.asarray(colour).astype(np.float64) / 255)
    # Redder, and a little lighter than it lay in the shop: dug up it is to be seen against dark earth.
    Image.fromarray((np.clip(to_picture(c * [1.45, 1.02, 1.05]), 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(out, "root.jpg"), quality=86)
    shape = np.asarray(Image.open(source + "nor_gl_1k.jpg").convert("RGB").resize((512, 512), Image.Resampling.LANCZOS)).copy()
    shape[..., 2] = np.asarray(Image.open(source + "arm_1k.jpg").convert("RGB").getchannel(1).resize((512, 512)))
    Image.fromarray(shape).save(os.path.join(out, "root-n.jpg"), quality=88, subsampling=0)

    q = next(iter(load(folder, "sweet_potato").values())); v = q["v"].astype(np.float64)
    # Blender's z is up and the root stands on its end. Here it lies along z, as a stick does.
    v = np.stack([v[:, 0], v[:, 1], v[:, 2]], 1); v -= (v.min(0) + v.max(0)) / 2; half = np.abs(v).max(0); along = v[:, 2] / half[2]
    thin = 1 - 0.42 * np.abs(along) ** 2.4; bend = 0.10 * THICK * np.sin(along * 1.9 + 0.4)
    v = np.stack([v[:, 0] / half[0] * THICK / 2 * thin + bend, v[:, 1] / half[1] * THICK / 2 * thin, along * LONG / 2], 1).astype(np.float32)
    table, blob = [], bytearray()
    for name, target in (("root", 900), ("root-mid", 160)):
        m = simplify(v, q["tri"], q["uv"], target); P, N, UV, I = m["p"], unit(m["n"]), m["uv"] * [1, -1] + [0, 1], m["i"]
        low, high = P.min(0), P.max(0)
        rec = np.zeros(len(P), dtype=[("p", "<u2", 3), ("n", "i1", 3), ("l", "u1"), ("uv", "<i2", 2), ("s", "u1", 2)])
        rec["p"], rec["n"], rec["uv"] = np.round((P - low) / (high - low) * 65535), np.round(np.clip(N, -1, 1) * 127), np.round(UV * 4096); rec["s"][:, 0] = 255
        table.append(dict(name=name, at=len(blob), vertices=len(P), indices=len(I), low=low.tolist(), high=high.tolist()))
        blob.extend(rec.tobytes()); blob.extend(I.astype("<u2").tobytes()); blob.extend(b"\0" * (-len(blob) % 4))
        print(name, len(P), "points", len(I) // 3, "triangles", np.round(high - low, 3))
    head = json.dumps(table, separators=(",", ":")).encode(); head += b" " * (-len(head) % 4)
    with open(os.path.join(out, "root.mesh"), "wb") as fh: fh.write(b"FSM1" + len(head).to_bytes(4, "little") + head + bytes(blob))


if __name__ == "__main__":
    leaves(*sys.argv[1:3]); root(*sys.argv[1:3])
