"""The game's lettering: one open-licensed serif, cut down to what the game says.

    python type.py <NotoSerifSC[wght].ttf> <Resources folder>

Reads every character the strings catalogue uses and writes the two weights the
interface is set in with those and nothing else, which is a hundredth of the
size. Run it again whenever a string gains a character the font does not have;
`TypefaceTests` fails until you do.

Needs `fonttools`. The font is Google's Noto Serif SC, from
github.com/google/fonts/tree/main/ofl/notoserifsc, under the SIL Open Font
License 1.1. A cut-down copy is a changed copy, so it carries a name of its own.
"""
import json
import pathlib
import sys

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

source, resources = sys.argv[1], pathlib.Path(sys.argv[2])
catalogue = json.loads((resources / "Localizable.xcstrings").read_text(encoding="utf-8"))
said = {chr(c) for c in range(0x20, 0x7F)} | set("…—–‘’“”·©")
for string in catalogue["strings"].values():
    for language in string["localizations"].values():
        said |= set(language["stringUnit"]["value"])

for style, weight in (("Light", 300), ("Medium", 500)):
    font = TTFont(source)
    options = subset.Options()
    options.layout_features = ["kern", "liga", "mark", "mkmk"]
    options.name_IDs = [0, 13, 14]
    options.notdef_outline = True
    cutter = subset.Subsetter(options)
    cutter.populate(unicodes=[ord(c) for c in said])
    cutter.subset(font)
    font = instancer.instantiateVariableFont(font, {"wght": weight})
    for id, text in ((1, "Farshore Serif " + style), (2, "Regular"), (3, "Farshore Serif " + style), (4, "Farshore Serif " + style),
                     (6, "FarshoreSerif-" + style), (16, "Farshore Serif"), (17, style)):
        font["name"].setName(text, id, 3, 1, 0x409)
        font["name"].setName(text, id, 1, 0, 0)
    font["OS/2"].usWeightClass = weight
    out = resources / f"FarshoreSerif-{style}.ttf"
    font.save(out)
    print(out.name, len(font.getGlyphOrder()), "glyphs,", out.stat().st_size // 1024, "KB")
