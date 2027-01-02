# Third-party assets in FarshoreKit

F9 permits licensed and CC0 assets and requires **consistent provenance**.
Every third-party file is listed here with its source and licence. A file not
listed here does not ship.

Few sources, on purpose: **Poly Haven** for everything that grows, lies about or
is walked on, but for the leaves of one plant from **ambientCG**, **Microsoft Rocketbox** for the people, two works each from **Sketchfab**
for the deer and the gulls and one each for the crabs, the hares and the fish, **Freesound** for most of what is heard,
and **Noto** for the lettering. One scanned library for the whole
island is what keeps it from looking like a pile of other people's games.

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
| `ground-earth.jpg`, `ground-earth-n.jpg` | Poly Haven — `farm_soil` | CC0 |
| `plants.mesh` | Poly Haven — every model in the two rows below | CC0 |
| `plants-leaves.png`, `plants-far.png`, `wood.jpg`, `wood-n.jpg` | Poly Haven — `island_tree_02`, `tree_small_02`, `searsia_lucida`, `fern_02`, `grass_medium_02`, `shrub_sorrel_01`, `shrub_03`, `dry_branches_medium_01`, `lambis_shell`, and for the inside of a tree `oak_veneer_02` and `rough_wood` | CC0 |
| `stone.jpg`, `stone-n.jpg` | Poly Haven — `rock_moss_set_01`, `stone_fire_pit`, `dead_tree_trunk_02` | CC0 |

| `root.mesh`, `root.jpg`, `root-n.jpg` | Poly Haven — `sweet_potato` | CC0 |

Any of them is at `https://polyhaven.com/a/<name>`.

| File | Made from | Licence |
|---|---|---|
| `crop-leaves.png`, the leaves of the sweet potatoes | ambientCG — `LeafSet023`, at `https://ambientcg.com/a/LeafSet023`; the yellow ones are the same, painted by `crops.py` | CC0 |

## The people

| File | Made from | Licence |
|---|---|---|
| `person-f.body`, `person-f-*.jpg`, `person-f-opacity.png` | Microsoft Rocketbox — `Female_Adult_04`, her boots with wider toes and solid heels, and the motion clips `people.py` names | MIT |
| `person-m.body`, `person-m-*.jpg`, `person-m-opacity.png` | Microsoft Rocketbox — `Male_Adult_05`, and the motion clips `people.py` names | MIT |
| the strokes of an axe in `person-f.body` and `person-m.body` | Carnegie Mellon University — Graphics Lab Motion Capture Database, subject 80, trial 71, as the BVH that Bruce Hahne made of it: `80_71.bvh`, at `https://github.com/una-dinosauria/cmu-mocap` | free for any use, with thanks |
| how they lie asleep in the same two files | the same database, subject 114, trial 2: `114_02.bvh`, at the same place | the same |
| how they throw a spear in the same two files | the same database, subject 111, trial 33: `111_33.bvh`, at the same place | the same |
| how they dig in the same two files | the same database, subject 79, trial 4: `79_04.bvh`, at the same place | the same |
| how they swing out a rod in the same two files, but for their arms | the same database, subject 80, trial 12: `80_12.bvh`, at the same place | the same |
| `sack.jpg`, `sack-n.jpg`, for what they carry stones in and the straps | Poly Haven — `hessian_380` | CC0 |
| `Rocketbox-LICENSE.txt` | `https://github.com/microsoft/Microsoft-Rocketbox` | the licence itself |

**MIT asks that its notice go wherever the work goes**, so the licence ships in
the app beside the files it covers. Do not remove it while either person is here.

**Carnegie Mellon asks for two sentences**, and they are on the credits page: The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217.
What was recorded may go into anything that is sold, and may not be sold as it is.

## The animals

| File | Made from | Licence |
|---|---|---|
| `deer-buck.body`, `deer-doe.body`, `deer.jpg`, `deer-n.jpg` | the body, and its share of the relief: "Little Buck 2.0" by TheCaitasaurus, at `https://sketchfab.com/3d-models/little-buck-20-339b8902625e4f458882aeb764ecfb0c`; the head, the antlers, the hair and the colours of the face: "Mounted Deer by Leonard Dunalp" by Andre Bond Sr., at `https://sketchfab.com/3d-models/mounted-deer-by-leonard-dunalp-cc7dfa9255384129814b563f27b9722d` | CC BY 4.0 |
| how they walk, trot and run, in the same two bodies | Eadweard Muybridge — *Animal Locomotion*, 1887: the goat that walks, the fallow deer that trots and the Virginia deer that gallops, as the Wellcome Collection has them | public domain |
| `gull-stands.body`, `gull-stands.jpg` | "Herring Gull" by Innovation Studio, at `https://sketchfab.com/3d-models/herring-gull-cb1b6006dbb64f5ba321abf27e0f97f9`: a scan of the stuffed one in the educational collection of the Carnegie Museum of Natural History | CC BY 4.0 |
| `gull-flies.body`, `gull-flies.jpg` | "seagull v1" by Julian Johnson-Mortimer, at `https://sketchfab.com/3d-models/seagull-v1-f3fa166ff6bd4ffe8133f6f6eed74d64` | CC BY 4.0 |
| `crab.body`, `crab.jpg` | "Европейский зелёный краб \| Carcinus maenas" by the State Darwin Museum in Moscow (darwinmuseum.ru), at `https://sketchfab.com/3d-models/carcinus-maenas-36fcdd98f9df46fb80750a8faeb5ea3d`: a scan of one in its collection. In the game it is a fifth larger and redder | CC0 |
| `hare-sits.body`, `hare-sits.jpg`, `hare-runs.body`, `hare-runs.jpg` | "Arctic Hare" by Innovation Studio, at `https://sketchfab.com/3d-models/arctic-hare-48caf8a64509421b9d8845e8b95bdac1`: a scan of the stuffed one in the educational collection of the Carnegie Museum of Natural History. It sits, so the body and the legs of the one that runs are made here, and only its head is that of the scan. In the game its coat is a brown one | CC BY 4.0 |
| `fish.mesh`, `fish.jpg` | "CC0 スズキ Japanese Seabass, L. japonicus" by ffish.asia / floraZia.com, at `https://sketchfab.com/3d-models/cc0-japanese-seabass-l-japonicus-7460e749039547a783a85f612cca3ceb`: a scan of a real one. In the game it is less than half a metre long | CC0 |
| `Animals-LICENSE.txt` | written here | what the five works that are CC BY ask to have said |

**CC BY asks for who made it, where it is, its licence, and that it was
changed.** The app says so on the page of licences, and names all of them in the
credits. Do not take that away while there is a deer, a gull or a hare on the island.

## The sound

| File | Made from | Licence |
|---|---|---|
| `sound-surf.m4a` | Freesound 510236 — felix.blume | CC0 |
| `sound-wind.m4a` | Freesound 205109 — floft | CC0 |
| `sound-birds.m4a` | Freesound 573080 — squashy555 | CC0 |
| `sound-crickets.m4a` | Freesound 210540 — Sclolex | CC0 |
| `sound-spring.m4a` | Freesound 550756 — chrov_ | CC0 |
| `sound-fire.m4a` | Freesound 414767 — samarobryn | CC0 |
| `sound-step-sand.m4a` | Freesound 564893 — Nox_Sound | CC0 |
| `sound-step-grass.m4a` | Freesound 556042 — Nox_Sound | CC0 |
| `sound-step-rock.m4a` | Freesound 558472 — Nox_Sound | CC0 |
| `sound-step-leaves.m4a` | Freesound 119765 — spenceomatic | CC0 |
| `sound-step-water.m4a` | Freesound 342932 — ryansitz | CC0 |
| `sound-pick.m4a` | Freesound 437356 — giddster, Freesound 552006 — ZoshP | CC0 |
| `sound-drink.m4a` | Freesound 390006 — morganveilleux, Freesound 422263 — seenms | CC0 |
| `sound-stick.m4a` | Freesound 59319 — vibe_crc, Freesound 119765 — spenceomatic | CC0 |
| `sound-feed.m4a` | Freesound 59319 — vibe_crc, Freesound 475879 — EpicSoundEffects, Freesound 414767 — samarobryn | CC0 |
| `sound-wood.m4a` | Freesound 59319 — vibe_crc, Freesound 552006 — ZoshP | CC0 |
| `sound-stone.m4a` | Freesound 556002 — Nox_Sound, Freesound 558472 — Nox_Sound | CC0 |
| `sound-clack.m4a` | Freesound 556002 — Nox_Sound, Freesound 558472 — Nox_Sound | CC0 |
| `sound-light.m4a` | Freesound 475879 — EpicSoundEffects, Freesound 414767 — samarobryn | CC0 |
| `sound-chop.m4a` | Radio Aporee `aporee_47547_54025` — martinpufin, Radio Aporee `aporee_54309_62127` — Peter Cusack | public domain |
| `sound-crack.m4a` | Radio Aporee `aporee_54309_62127` — Peter Cusack, Radio Aporee `aporee_42775_48770` — alas23/sala, Internet Archive `Designers-Choice-Collection-Wood` — Nicholas A. Judy | public domain, CC0 |
| `sound-crown.m4a` | Radio Aporee `aporee_21933_25483` — Matthes, Freesound 437356 — giddster, Freesound 552006 — ZoshP | public domain, CC0 |
| `sound-thud.m4a` | Radio Aporee `aporee_21933_25483` — Matthes, Radio Aporee `aporee_54309_62127` — Peter Cusack, Freesound 59319 — vibe_crc | public domain, CC0 |
| `sound-log.m4a` | Freesound 59319 — vibe_crc, Radio Aporee `aporee_54309_62127` — Peter Cusack, Freesound 119765 — spenceomatic | public domain, CC0 |
| `sound-ram.m4a` | Radio Aporee `aporee_21933_25483` — Matthes, Freesound 59319 — vibe_crc, Freesound 119765 — spenceomatic, Freesound 556002 — Nox_Sound | public domain, CC0 |
| `sound-knock.m4a` | Freesound 59319 — vibe_crc | CC0 |
| `sound-cord.m4a` | Freesound 437356 — giddster, Radio Aporee `aporee_42775_48770` — alas23/sala | public domain, CC0 |
| `sound-snort.m4a` | Radio Aporee `aporee_33770_38848` — soma611 | public domain |
| `sound-hooves.m4a` | Radio Aporee `aporee_21933_25483` — Matthes, Freesound 556042 — Nox_Sound | public domain, CC0 |
| `sound-sizzle.m4a` | Wikimedia Commons — `Water_vaporizing_on_hot_stones.ogg`, by natalie, Freesound 414767 — samarobryn | public domain, CC0 |
| `sound-bite.m4a` | Freesound 437356 — giddster, Radio Aporee `aporee_42775_48770` — alas23/sala, Freesound 119765 — spenceomatic, Radio Aporee `aporee_21933_25483` — Matthes | public domain, CC0 |
| `sound-swish.m4a` | Freesound 205109 — floft | CC0 |
| `sound-thunk.m4a` | Radio Aporee `aporee_47547_54025` — martinpufin, Radio Aporee `aporee_54309_62127` — Peter Cusack, Freesound 59319 — vibe_crc | public domain, CC0 |
| `sound-stab.m4a` | Radio Aporee `aporee_21933_25483` — Matthes, Freesound 556042 — Nox_Sound, Freesound 59319 — vibe_crc | public domain, CC0 |
| `sound-clatter.m4a` | Freesound 556002 — Nox_Sound, Freesound 558472 — Nox_Sound, Freesound 59319 — vibe_crc | CC0 |
| `sound-pole.m4a` | Freesound 59319 — vibe_crc, Freesound 556042 — Nox_Sound | CC0 |
| `sound-splash.m4a` | Freesound 342932 — ryansitz | CC0 |
| `sound-struck.m4a` | Radio Aporee `aporee_21933_25483` — Matthes, Freesound 437356 — giddster, Radio Aporee `aporee_42775_48770` — alas23/sala | public domain, CC0 |
| `sound-collapse.m4a` | Radio Aporee `aporee_21933_25483` — Matthes, Freesound 556042 — Nox_Sound | public domain, CC0 |
| `sound-pull.m4a` | Freesound 556002 — Nox_Sound, Freesound 556042 — Nox_Sound, Radio Aporee `aporee_42775_48770` — alas23/sala | public domain, CC0 |
| `sound-dig-earth.m4a` | Radio Aporee `aporee_23154_26915` — Sounding Lines, Radio Aporee `aporee_21933_25483` — Matthes, Freesound 556042 — Nox_Sound | public domain, CC0 |
| `sound-dig-sand.m4a` | Radio Aporee `aporee_58279_66850` — dlee, Radio Aporee `aporee_21933_25483` — Matthes | public domain |
| `sound-load-earth.m4a` | Radio Aporee `aporee_23154_26915` — Sounding Lines, Radio Aporee `aporee_58279_66850` — dlee, Radio Aporee `aporee_21933_25483` — Matthes | public domain |
| `sound-load-sand.m4a` | Radio Aporee `aporee_58279_66850` — dlee, Radio Aporee `aporee_21933_25483` — Matthes | public domain |
| `sound-plop.m4a` | Radio Aporee `aporee_54816_62678` — nataliatsouloucha | public domain |
| `sound-nibble.m4a` | Radio Aporee `aporee_71134_82962` — thomasmartinnutt | public domain |
| `sound-gulp.m4a` | Radio Aporee `aporee_71134_82962` — thomasmartinnutt, Radio Aporee `aporee_54816_62678` — nataliatsouloucha | public domain |
| `sound-thrash.m4a` | Radio Aporee `aporee_48684_55417` — dymrec, Radio Aporee `aporee_71134_82962` — thomasmartinnutt | public domain |
| `sound-leap.m4a` | Radio Aporee `aporee_71134_82962` — thomasmartinnutt, Radio Aporee `aporee_48684_55417` — dymrec, Radio Aporee `aporee_54816_62678` — nataliatsouloucha | public domain |
| `sound-flap.m4a` | Radio Aporee `aporee_71134_82962` — thomasmartinnutt, Radio Aporee `aporee_21933_25483` — Matthes, Freesound 437356 — giddster, Radio Aporee `aporee_42775_48770` — alas23/sala, Radio Aporee `aporee_54816_62678` — nataliatsouloucha | public domain, CC0 |
| `sound-creak.m4a` | Radio Aporee `aporee_42775_48770` — alas23/sala | public domain |
| `sound-tap.m4a` | Freesound 59319 — vibe_crc | CC0 |
| `sound-gull.m4a` | Freesound 538016 — Canardo55 | CC0 |
| `sound-wings.m4a` | Freesound 205109 — floft | CC0 |
| `sound-heart-one.m4a`, `sound-heart-two.m4a` | Freesound 249716 — daandraait | CC0 |
| `sound-hiss.m4a` | Wikimedia Commons — `Water_vaporizing_on_hot_stones.ogg`, by natalie | public domain |
| `sound-owl.m4a` | National Park Service — "Spotted Owl", in the gallery at `https://www.nps.gov/subjects/sound/gallery.htm` | public domain |

What has a number is at `https://freesound.org/s/<number>/`. What was cut up is
the preview that page plays, and not the file as it was handed in, which it gives
only to members. **Made again from the originals they would be better still.**
Radio Aporee is a map of the world in sound, and keeps its recordings at the
Internet Archive. What has a name is there, at `https://archive.org/details/<name>`.

CC0 asks for nothing. Everybody in the table is on the credits page all the same,
and `ProvenanceTests` sees to it.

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
repository, and each says at the top what it wants there. They are written in
Python, with `numpy`, `scipy` and `pillow`.

| Script | Writes | Needs besides |
|---|---|---|
| `island.py` | the island | `numba` |
| `textures.py` | the ground, `sack*`, `noise.png`, `ripples.png` | Poly Haven textures, 1k JPG |
| `plants.py` | `plants*`, `wood*`, `stone*` | Poly Haven models, 1k glTF, and two of its textures, `oak_veneer_02` and `rough_wood`, 1k JPG; Blender's Python module (`bpy`) |
| `crops.py` | `crop-leaves.png`, `root*` | the model, 1k glTF, and the leaves, 2k JPG |
| `people.py` | `person-*` | Rocketbox FBX and TGA, `79_04.bvh`, `80_12.bvh`, `80_71.bvh`, `111_33.bvh` and `114_02.bvh`; `bpy` |
| `deer/make.py` | `deer*` | the two models as GLB; `bpy`. **All four files of one run**: buck, doe and the pictures belong together |
| `gull/make.py` | `gull-*` | the two models as GLB; `bpy` |
| `crab/make.py` | `crab.*` | the model as GLB; `bpy` |
| `hare/make.py` | `hare-*` | the model as GLB; `bpy`. **All four files of one run**: the two bodies take turns, and one has to look like the other then |
| `fish/make.py` | `fish.*` | the model as GLB |
| `type.py` | `FarshoreSerif-*` | the font; `fonttools`. **Again whenever a string gains a new character** |
| `frost.py` | `frost.png` | nothing |
| `sound.py` | `sound-*` | the recordings; `ffmpeg` and macOS's `afconvert` |

Redrawing the island moves its trees, and the food and water find their own
places among them again, so an island people have already played on should be
left alone.
