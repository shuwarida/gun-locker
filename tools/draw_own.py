"""Draws the mod's own pictures (attachments, signs, the arrow) -> src/own_pictures.txt.
usage: python draw_own.py [picture.png to look at]   (needs pillow)
The game has no pictures of attachments, so they are drawn in the style of its gun icons.
A script cannot read picture files, hence pixels as text: one character is one pixel of the
sprite's own palette, "!" and a character is a run of that many clear pixels."""
import math, sys
from pathlib import Path
from PIL import Image, ImageDraw

CHARS = [chr(c) for c in range(0x23, 0x7F) if chr(c) != "\\"]  # no quotes, "!" or backslash


def draw_parts():
    """Sizes in mm as in GUN_PARTS of src/window.luau; 0.8 px per mm, drawn at 8x."""
    out = {}
    edge, lit, rim = (8, 8, 12), (128, 138, 128), (150, 96, 150)

    def part(name, w, h, *shapes):
        k = 6.4; im = Image.new("RGBA", (round(w * k), round(h * k))); pen = ImageDraw.Draw(im)
        box = lambda r, d=0: [r[0] * k + d, r[1] * k + d, r[2] * k - d, r[3] * k - d]
        for r, *_ in shapes: pen.rounded_rectangle(box(r), 4 * k, fill=edge)
        for r, tone in shapes:
            a, b, c, d = (round(v) for v in box(r, 2.6 * k))
            if c - a < 2 or d - b < 2: continue
            face = Image.new("RGB", (1, d - b)); n = d - b
            for y in range(n):
                f = 1.25 - 0.75 * y / n
                face.putpixel((0, y), lit if y < 1.3 * k else rim if y > n - 1.3 * k else tuple(int(v * f) for v in tone))
            mask = Image.new("L", (c - a, n)); ImageDraw.Draw(mask).rounded_rectangle((0, 0, c - a, n), 2 * k, fill=255)
            im.paste(face.resize((c - a, n)), (a, b), mask)
        out[name] = im.resize((round(w * 0.8), round(h * 0.8)), Image.LANCZOS)

    dark, steel, glass = (52, 52, 62), (84, 84, 96), (70, 120, 150)
    part("silencer", 180, 40, ((0, 6, 22, 34), steel), ((14, 0, 180, 40), dark))
    part("muzzle", 60, 34, ((0, 5, 60, 29), steel), ((14, 0, 26, 34), dark), ((32, 0, 44, 34), dark), ((48, 0, 60, 34), dark))
    part("light", 95, 40, ((10, 0, 60, 14), steel), ((0, 10, 70, 36), dark), ((62, 6, 88, 40), dark), ((84, 9, 95, 37), glass))
    part("grip", 40, 95, ((0, 0, 40, 14), steel), ((7, 8, 33, 95), dark))
    part("optic", 75, 62, ((4, 46, 71, 62), steel), ((0, 4, 75, 50), dark), ((64, 9, 75, 45), glass))
    part("scope", 290, 78, ((80, 50, 108, 78), steel), ((180, 50, 208, 78), steel), ((50, 18, 225, 48), dark),
         ((128, 0, 158, 24), steel), ((0, 10, 62, 56), dark), ((212, 6, 284, 60), dark), ((278, 10, 290, 56), glass))
    return out


def sign(*shapes):
    """White on clear, on a 96-unit square."""
    im = Image.new("L", (384, 384))
    d = ImageDraw.Draw(im)
    for kind, pts in shapes:
        getattr(d, kind)([v * 4 for v in pts], fill=255)
    white = Image.new("RGBA", im.size, (255, 255, 255, 0))
    white.putalpha(im)
    return white.resize((32, 32), Image.LANCZOS)


def arrow():
    im = Image.new("RGBA", (96, 128))
    d = ImageDraw.Draw(im)
    pts = [(8, 6), (8, 100), (31, 79), (47, 116), (63, 109), (47, 73), (78, 72)]
    d.polygon(pts, fill=(249, 249, 249, 255))
    d.line(pts + pts[:2], fill=(20, 16, 28, 255), width=7, joint="curve")
    return im.resize((24, 32), Image.LANCZOS)


def packed(im):
    im = im.quantize(len(CHARS) - 1, Image.Quantize.FASTOCTREE).convert("RGBA")
    raw = im.tobytes()
    px = [raw[i:i + 4] if raw[i + 3] > 8 else None for i in range(0, len(raw), 4)]
    colors = {c: CHARS[i] for i, c in enumerate(dict.fromkeys(p for p in px if p))}
    text, run = [], 0
    for p in px + [b""]:  # the last one ends a run
        if p is None:
            run += 1
            if run < len(CHARS):
                continue
        if run:
            text.append("!" + CHARS[run - 1])
            run = 0
        if p:
            text.append(colors[p])
    return "".join(c.hex().upper() for c in colors), "".join(text)


pictures = draw_parts()
pictures["mag"] = sign(("polygon", (30, 4, 70, 4, 72, 40, 84, 84, 46, 94, 32, 48)))
star = [(46 if i % 2 == 0 else 19, i * math.pi / 5) for i in range(10)]
pictures["unique"] = sign(("polygon", [v for r, a in star for v in (48 + r * math.sin(a), 51 - r * math.cos(a))]))
pictures["fav"] = sign(("ellipse", (6, 12, 52, 58)), ("ellipse", (44, 12, 90, 58)), ("polygon", (11, 48, 85, 48, 48, 90)))
pictures["arrow"] = arrow()

x, lines, sheet = 0, [], Image.new("RGBA", (1024, 104))  # the free rows of the canvas, see game_icons.hpp
for name, im in pictures.items():
    im.thumbnail((240, 70), Image.LANCZOS)
    assert x + im.width <= sheet.width
    sheet.paste(im, (x, 0))
    palette, text = packed(im)
    lines.append(f'    {{ "{name}", {x}, 0, {im.width}, {im.height}, "{palette}", "{text}" }},')
    x += im.width + 2
(Path(__file__).parent.parent / "src" / "own_pictures.txt").write_text("\n".join(lines) + "\n", encoding="ascii", newline="\n")
if len(sys.argv) > 1:
    sheet.save(sys.argv[1])
print(len(lines), "pictures")
