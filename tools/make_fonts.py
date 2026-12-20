"""Makes art/text.ttf and art/bold.ttf. usage: python make_fonts.py <SofiaSansCondensed[wght].ttf>   (needs fonttools) VISE loads only U+0020..U+00FF of a font."""
import sys
from pathlib import Path
from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

out = Path(__file__).parent.parent / "art"
for weight, name in ((500, "text.ttf"), (700, "bold.ttf")):
    f = instantiateVariableFont(TTFont(sys.argv[1]), {"wght": weight})
    keep = [*range(0x20, 0x7F), 0xD7]  # and the multiplication sign
    options = subset.Options()
    options.layout_features = []
    options.name_IDs = [1, 2, 4, 6, 13, 14]
    s = subset.Subsetter(options)
    s.populate(unicodes=keep)
    s.subset(f)
    for n in f["name"].names:
        if n.nameID in (1, 4, 6):
            n.string = "GunLockerCondensed"
    f.save(out / name)
