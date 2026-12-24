# Third-party assets in FarshoreKit

F9 permits licensed and CC0 assets and requires **consistent provenance**.
Every third-party file is listed here with its source and licence. A file not
listed here does not ship.

Few sources, on purpose: **Poly Haven** for everything that grows, lies about or
is walked on, **Microsoft Rocketbox** for the people, and **Noto** for the
lettering. One scanned library for the whole island is what keeps it from looking
like a pile of other people's games.

None of these files is the original. Each is made from the originals by the
scripts in `Tools/farshore-assets`, which cut them down to what a phone can
draw; the licence is that of what they were made from.

## The island

| File | Made from | Licence |
|---|---|---|
| `ground-sand.jpg`, `ground-sand-n.jpg` | Poly Haven — `dense_sand` | CC0 |
| `ground-grass.jpg`, `ground-grass-n.jpg` | Poly Haven — `forrest_ground_01` | CC0 |
| `ground-soil.jpg`, `ground-soil-n.jpg` | Poly Haven — `brown_mud_leaves_01` | CC0 |
| `ground-rock.jpg`, `ground-rock-n.jpg` | Poly Haven — `rock_boulder_dry` | CC0 |
| `plants.mesh` | Poly Haven — every model in the two rows below | CC0 |
| `plants-leaves.png`, `plants-far.png`, `wood.jpg`, `wood-n.jpg` | Poly Haven — `island_tree_02`, `tree_small_02`, `searsia_lucida`, `fern_02`, `grass_medium_02`, `shrub_sorrel_01`, `shrub_03`, `dry_branches_medium_01`, `lambis_shell` | CC0 |
| `stone.jpg`, `stone-n.jpg` | Poly Haven — `rock_moss_set_01`, `stone_fire_pit`, `dead_tree_trunk_02` | CC0 |

Any of them is at `https://polyhaven.com/a/<name>`.

## The people

| File | Made from | Licence |
|---|---|---|
| `person-f.body`, `person-f-*.jpg`, `person-f-opacity.png` | Microsoft Rocketbox — `Female_Adult_04`, and the motion clips `people.py` names | MIT |
| `person-m.body`, `person-m-*.jpg`, `person-m-opacity.png` | Microsoft Rocketbox — `Male_Adult_05`, and the motion clips `people.py` names | MIT |
| `Rocketbox-LICENSE.txt` | `https://github.com/microsoft/Microsoft-Rocketbox` | the licence itself |

**MIT asks that its notice go wherever the work goes**, so the licence ships in
the app beside the files it covers. Do not remove it while either person is here.

## The lettering

| File | Made from | Licence |
|---|---|---|
| `FarshoreSerif-Light.ttf`, `FarshoreSerif-Medium.ttf` | Google — Noto Serif SC, the variable font at `https://github.com/google/fonts/tree/main/ofl/notoserifsc` | SIL Open Font License 1.1 |
| `NotoSerif-LICENSE.txt` | the `OFL.txt` beside it | the licence itself |

**The Open Font License asks for the same**, and for one thing more: a changed
copy may not go by a name its owners have reserved. These hold only the
characters the game says, so they are changed copies, and are called Farshore
Serif. The font file's own notice reads "(c) 2017-2024 Adobe"; the licence
file's is Google's.

## Made here

`farshore-02.png`, `farshore-02-cover.png` and `farshore-02.things` are the
island — its shape, what covers it and what stands on it — drawn by `island.py`.
`noise.png` and `ripples.png` are arithmetic, by `textures.py`, and `frost.png`
is ice, grown by `frost.py`. Nobody else's work is in any of the six.

## Making them again

The scripts read the originals from a folder of downloads that is not in the
repository, and each says at the top what it wants there.

| Script | Writes | Needs |
|---|---|---|
| `island.py` | the island | nothing |
| `textures.py` | the ground, `noise.png`, `ripples.png` | Poly Haven textures, 1k JPG |
| `plants.py` | `plants*`, `wood*`, `stone*` | Poly Haven models, 1k glTF; Blender's Python module (`bpy`) |
| `people.py` | `person-*` | Rocketbox FBX and TGA; `bpy` |
| `type.py` | `FarshoreSerif-*` | the font; `fonttools`. **Again whenever a string gains a new character** |
| `frost.py` | `frost.png` | nothing |

Redrawing the island moves its trees, and the food and water find their own
places among them again, so an island people have already played on should be
left alone.
