"""Fills in the picture fields of src/weapons.txt: size, scale and where the attachments go.
usage: python measure_icons.py <icons.bin>   (from build/dump_icons.exe; needs pillow)"""
import re, struct, sys
from pathlib import Path
from PIL import Image

# Real length in mm by place in the weapon list: pistols, revolvers, SMGs, shotguns, rifles, snipers, machine guns.
CLASSES = [(9, 205), (14, 250), (22, 480), (34, 900), (46, 900), (51, 1150), (53, 1100)]
SHORT = {"Wortham WCR1": 170, "Wortham W-10": 300, "Vom Feuer VF5C": 330, "Zhang Wu Type 9": 380, "F&S Gorse 425": 620,
         "Girardi Verro": 620, "M&K Shortstraw": 620, "Shrewsbury Hobo": 620, "Kozlov Hind": 620}  # shorter than their class
# Where along the gun the light goes, if at the usual place a magazine or a guard is in the way.
LIGHT = {"Girardi ES18": 0.95, "Wortham WCR1": 0.9, "Wortham W-10": 0.86, "AdB PD-90": 0.95, "Vom Feuer VF5C": 0.9,
         "Kozlov Hind": 0.82, "Deever Tech DSG": 0.72, "Scorpio Nipper .38": 0.85}
SCOPED = {"Fairview FF-50", "Fairview FF-SR", "F&S Laird 350", "Shrewsbury SM-69", "Shrewsbury SMS-01"}


def points(im, index, name):
    """Lua fields for one gun icon, all in its own pixels; nothing for launchers and melee."""
    length = next((mm for end, mm in CLASSES if index < end), None)
    if not length: return ""
    length = SHORT.get(name, length)
    w, h = im.size
    solid = im.getchannel("A").point(lambda v: 255 * (v > 200))
    x0, _, x1, _ = solid.getbbox()
    rows = lambda a, b: solid.crop((int(a), 0, max(int(a) + 1, int(b)), h)).getbbox()
    tip = rows(x1 - max(3, w * 0.015), x1)
    mm = (x1 - x0) / length
    pistol = length <= 250
    tx, lx = (0.34, 0.80) if pistol else (0.42, 0.74)
    lx = LIGHT.get(name, lx)
    tx, lx = x0 + (x1 - x0) * tx, x0 + (x1 - x0) * lx
    top = rows(tx - 30 * mm, tx + 30 * mm)[1]
    low = rows(lx - 30 * mm, lx + 30 * mm)[3]
    if pistol:  # under the barrel, not under the trigger guard
        low = min(rows(x, x + 1)[3] for x in range(int(x0 + (x1 - x0) * 0.8), int(x0 + (x1 - x0) * 0.96)))
    # A pistol's slide is taller than its barrel, which sits near the top of it.
    my = tip[1] + (tip[3] - tip[1]) * (0.4 if pistol else 0.5)
    if pistol: mm *= 0.7  # its attachments are smaller
    return (f", mm = {mm:.3f}, muzzle = {{ {x1 - 2}, {my:.0f} }}, top = {{ {tx:.0f}, {top} }}, low = {{ {lx:.0f}, {low} }}"
            + (", scoped = true" if name in SCOPED else ""))


def load(path):
    """Item code -> full-size picture."""
    data = Path(path).read_bytes()
    count = struct.unpack_from("<I", data)[0]
    start = 4 + 32 * count + 1024 * 920 * 4
    icons = {}
    for i in range(count):
        item, _, _, _, _, w, h, at = struct.unpack_from("<8I", data, 4 + 32 * i)
        icons[item] = Image.frombytes("RGBA", (w, h), data[start + at * 4:start + (at + w * h) * 4])
    return icons


if __name__ == "__main__":
    icons = load(sys.argv[1])
    table = Path(__file__).parent.parent / "src" / "weapons.txt"
    rows = []
    for i, line in enumerate(table.read_text(encoding="utf8").splitlines()):
        item, name = re.match(r'    \[(0x\w+)\] = \{ name = "([^"]*)"', line).groups()
        im = icons.get(int(item, 16))
        size = f", w = {im.width}, h = {im.height}" + points(im, i, name) if im else ""
        rows.append(f'    [{item}] = {{ name = "{name}"{size} }},')
    table.write_text("\n".join(rows) + "\n", encoding="utf8", newline="\n")
    print(len(rows), "weapons,", len(icons), "pictures")
