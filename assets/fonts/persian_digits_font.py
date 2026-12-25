"""Builds assets/fonts/VazirmatnFa-*.ttf from the bundled Vazirmatn (SIL OFL 1.1, no reserved font name).

The same letters, but Latin (0-9), Arabic and Persian digits all draw the Persian shapes, and '%' draws the Persian
percent sign. AppTheme uses this family in Persian, so numbers look Persian wherever their text comes from.

It is one font with letters and digits on purpose. A digits-only font in front of the full one breaks words that hold a
zero-width non-joiner: the text engine cuts them between the two fonts at the wrong letter.

Only what Persian text needs is kept (about 60 KB a weight); anything else falls back to Vazirmatn itself.

Run from the repo root: python assets/fonts/persian_digits_font.py   (needs fontTools)
"""
from fontTools import subset
from fontTools.ttLib import TTFont

FAMILY = "VazirmatnFa"
WEIGHTS = ["Regular", "Medium", "SemiBold", "Bold", "ExtraBold", "Black"]
KEEP = [
    *range(0x20, 0x7F), *range(0xA0, 0x100), *range(0x600, 0x700), *range(0x200B, 0x2070),
    0x2190, 0x2191, 0x2192, 0x2193, 0x2212, 0x2248, 0x2260, 0x2264, 0x2265, 0xFDFC, 0xFEFF,
]

for weight in WEIGHTS:
    font = TTFont(f"assets/fonts/Vazirmatn-{weight}.ttf")
    known = font.getBestCmap()
    chars = {c: known[c] for c in KEEP if c in known}

    options = subset.Options()
    # No "tnum": the tabular Persian digits all take the width of the wide 3, which tears numbers apart.
    # No "locl": it would swap digit shapes by language, and Latin digits must match Persian ones everywhere.
    options.layout_features = ["ccmp", "rlig", "calt", "liga", "init", "medi", "fina", "isol", "kern", "mark", "mkmk", "curs"]
    options.name_IDs = [0, 13, 14]
    options.hinting = False
    options.notdef_outline = True
    maker = subset.Subsetter(options)
    maker.populate(unicodes=list(chars))
    maker.subset(font)

    names = dict(font.getBestCmap())
    for i in range(10):
        names[0x30 + i] = names[0x0660 + i] = names[0x06F0 + i]
    names[0x25] = names[0x066A]
    # The direction marks around amounts like '82.5 kg'. Vazirmatn has none, and without one the
    # text engine looks for them in other fonts, on the web even online.
    for mark in range(0x2066, 0x206A):
        names[mark] = names[0x200E]
    for table in font["cmap"].tables:
        table.cmap = dict(names)

    name = font["name"]
    for name_id, text in {
        1: f"{FAMILY} {weight}",
        2: "Regular",
        3: f"{FAMILY}-{weight};from Vazirmatn 33.003",
        4: f"{FAMILY} {weight}",
        6: f"{FAMILY}-{weight}",
    }.items():
        name.setName(text, name_id, 3, 1, 0x409)
    font.recalcTimestamp = False
    font.save(f"assets/fonts/{FAMILY}-{weight}.ttf")
