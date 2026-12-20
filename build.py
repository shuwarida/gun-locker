"""Puts the mod together in build/: gun_locker.luau and, if build.cmd has made the plugin, the release archive.
usage: python build.py   (needs pillow)"""
import json, re, zipfile
from pathlib import Path
from PIL import ImageFont

here = Path(__file__).parent
out = here / "build"


def joaat(text):
    h = 0
    for c in text.lower():
        h = (h + ord(c)) & 0xFFFFFFFF
        h = (h + (h << 10)) & 0xFFFFFFFF
        h ^= h >> 6
    h = (h + (h << 3)) & 0xFFFFFFFF
    h ^= h >> 11
    return (h + (h << 15)) & 0xFFFFFFFF


assert joaat("INPUT_ATTACK") == 0x07CE1E61
read = lambda name: (here / "src" / name).read_text(encoding="utf8")
code = read("model.luau") + read("window.luau")
code = code.replace("@@WEAPONS@@", read("weapons.txt").rstrip())
code = code.replace("@@PARTS@@", read("parts.txt").rstrip())
code = code.replace("@@OWN@@", read("own_pictures.txt").rstrip())
code = code.replace("@@LOOK@@", "0x%08X, 0x%08X" % (joaat("INPUT_LOOK_LR"), joaat("INPUT_LOOK_UD")))



def widths(font):
    """Of the characters the mod can show, in 1/1000 of the font's size."""
    font = ImageFont.truetype(str(here / "art" / font), 1000)
    shown = sorted({*map(chr, range(32, 127)), *(c for c in code if ord(c) > 126)})
    return "{ " + ", ".join(f"[{json.dumps(c, ensure_ascii=False)}] = {round(font.getlength(c))}" for c in shown) + " },"


code = code.replace("@@VICEHOOK@@", read("vicehook.luau").rstrip())
code = code.replace("@@WIDTHS@@", widths("text.ttf") + "\n" + widths("bold.ttf"))
out.mkdir(exist_ok=True)
(out / "gun_locker.luau").write_text(code, encoding="utf8", newline="\n")
print("gun_locker.luau", len(code.encode()) // 1024, "KB of 256")

plugin = out / "gun-locker.asi"
if plugin.exists():
    version = re.search(r'"gun-locker", "([\d.]+)"', (here / "plugin" / "plugin.cpp").read_text(encoding="utf8"))[1]
    # AmericasLauncher unpacks plugins/ and scripts/ next to the runner and skips licenses/ and *.md.
    files = {"plugins/gun-locker.asi": plugin, "scripts/gun_locker.luau": out / "gun_locker.luau",
             "README.md": here / "README.md", "LICENSE": here / "LICENSE"}
    files |= {f"licenses/{p.name}": p for p in sorted((here / "licenses").iterdir())}
    archive = out / f"gun-locker-{version}.zip"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
        for name, path in files.items():
            z.write(path, name)
    print(archive.name, archive.stat().st_size // 1024, "KB")
