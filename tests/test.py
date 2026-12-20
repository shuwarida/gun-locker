"""Runs build/gun_locker.luau against a fake game and draws its window.
usage: python test.py <luau.exe> <folder for pictures> [icons.bin]   (needs pillow)
icons.bin is from build/dump_icons.exe; without it the guns are plain boxes."""
import re, struct, subprocess, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
here = Path(__file__).parent


def draw(out, name, lines):
    size = (3440, 1440) if name == "wide" else (1920, 1080)
    im = Image.new("RGBA", size, (120, 90, 110, 255)); clip = None
    for line in lines:
        k, *a = line.split("\t")
        if k == "clip": x, y, w, h = map(float, a); clip = (int(x), int(y), int(x + w), int(y + h)); continue
        if k == "unclip": clip = None; continue
        # Each shape is a layer of its own size: full-screen layers made the pictures slow.
        if k in ("rect", "line"):
            x, y, w, h, *c = map(float, a); c = tuple(int(v * 255) for v in c); at = (int(x), int(y))
            lay = Image.new("RGBA", (max(1, int(x + w) - at[0]), max(1, int(y + h) - at[1]))); d = ImageDraw.Draw(lay); b = (0, 0, lay.width - 1, lay.height - 1)
            d.rectangle(b, fill=c) if k == "rect" else d.rectangle(b, outline=c)
        elif k == "canvas":  # drawn through the clip rectangle set just before it
            sheet = Image.open(out / a[0]); x, y, w, h, al, *tint = map(float, a[1:]); kx, ky = w / sheet.width, h / sheet.height; c = clip
            at = c[:2]; box = (max(0, (c[0] - x) / kx), max(0, (c[1] - y) / ky), (c[2] - x) / kx, (c[3] - y) / ky)
            lay = sheet.resize((max(1, c[2] - c[0]), max(1, c[3] - c[1])), Image.BILINEAR, box)
            lay = Image.merge("RGBA", [c.point(lambda v, m=m: int(v * m)) for c, m in zip(lay.split(), [*tint, al])])
        else:
            f, s = a[6].split("@"); f = ImageFont.truetype(str(here.parent / "art" / Path(f).name), int(s)); at = (int(float(a[0])), int(float(a[1])))
            lay = Image.new("RGBA", (int(f.getlength(a[2])) + 4, int(s) * 2)); ImageDraw.Draw(lay).text((0, 0), a[2], font=f, fill=tuple(int(float(v) * 255) for v in a[3:6]))
        x0, y0, x1, y1 = clip or (0, 0, *size)
        cut = (max(x0, at[0]), max(y0, at[1]), min(x1, at[0] + lay.width), min(y1, at[1] + lay.height))
        if cut[0] < cut[2] and cut[1] < cut[3]: im.alpha_composite(lay.crop((cut[0] - at[0], cut[1] - at[1], cut[2] - at[0], cut[3] - at[1])), cut[:2])
    im.convert("RGB").save(out / f"{name}.png")


def fake_icons(path):
    """What the plugin would answer, as Luau code: ICONS and the memory behind it."""
    if path:
        data = Path(path).read_bytes()
        count = struct.unpack_from("<I", data)[0]
        rows = [struct.unpack_from("<8I", data, 4 + 32 * i) for i in range(count)]
        start = 4 + 32 * count
        atlas, full = data[start:start + 1024 * 920 * 4], data[start + 1024 * 920 * 4:]
    else:
        sheet, rows, full = Image.new("RGBA", (1024, 920)), [], b"\xa0\xb0\xc0\xff" * (300 * 150)
        for i, item in enumerate(re.findall(r"\[(0x\w+)\] = .* w = ", (here.parent / "src" / "weapons.txt").read_text(encoding="utf8"))):
            x, y = i % 5 * 180, i // 5 * 45
            sheet.paste((160, 176, 192, 255), (x, y, x + 120, y + 40))
            rows.append((int(item, 16), x, y, 120, 40, 300, 100, 0))
        atlas = sheet.tobytes()
    def text(b):  # as it is, only what would end the string is escaped
        for c in b"\\\"\n\r\0":
            b = b.replace(bytes([c]), b"\\%03d" % c)
        return b'buffer.fromstring("' + b + b'")'
    return (b"G.mem[0x10000000] = " + text(atlas) + b"\nG.mem[0x20000000] = " + text(full) + ("\n"
            f'local ICONS = {{ atlas = "10000000", full = "0000000020000000", entries = "30000000", count = {len(rows)} }}\n'
            "G.mem[0x30000000] = ").encode() + text(b"".join(struct.pack("<8I", *r) for r in rows)) + b"\n")


if __name__ == "__main__":
    out = Path(sys.argv[2])
    out.mkdir(exist_ok=True)
    t = out / "test_all.luau"
    read = lambda p: p.read_bytes()
    t.write_bytes(read(here / "test_head.luau") + fake_icons(sys.argv[3] if len(sys.argv) > 3 else None)
        + read(here.parent / "build" / "gun_locker.luau") + read(here / "test_tail.luau"))
    r = subprocess.run([sys.argv[1], str(t)], capture_output=True, encoding="utf8", timeout=120)
    shots, shot, sheets, failed = {}, None, {}, bool(r.returncode)
    for line in r.stdout.splitlines():
        if line.startswith("CANVAS "):
            _, id, w, h, px = line.split(" ")
            sheets[id] = name = f"sheet{id}-{len(shots)}.png"
            Image.frombytes("RGBA", (int(w), int(h)), bytes.fromhex(px)).save(out / name)
        elif line.startswith("SHOT "): shot = shots[line[5:]] = []
        elif line == "END" and shot is not None: shot = None
        elif shot is not None: shot.append(re.sub(r"^canvas\t(\d+)", lambda m: "canvas\t" + sheets[m[1]], line))
        else:
            print(line)
            failed = failed or line.startswith("FAIL")
    with ProcessPoolExecutor(4) as pool:
        for job in [pool.submit(draw, out, n, l) for n, l in shots.items()]: job.result()
    print(r.stderr[-1500:])
    sys.exit(failed)
