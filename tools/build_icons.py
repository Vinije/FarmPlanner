"""Exports the addon's icons from the full-size masters in tools/art to Media/.

WoW cannot load SVG or PNG and scales textures without smoothing, so each icon is exported (as an uncompressed
32-bit TGA) at about twice the size it is shown at: trimmed of empty margin and soft shadow, resized with
premultiplied alpha so there are no dark or white fringes.

Usage: python tools/build_icons.py     (needs Pillow)
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART = os.path.join(ROOT, "tools", "art")
MEDIA = os.path.join(ROOT, "Media")

# master (in tools/art) -> (output path under Media, size in pixels)
JOBS = {
    "Close": ("Icons/Close", 64),
    "Settings": ("Icons/Settings", 64),
    "History": ("Icons/History", 64),
    "Farm": ("Icons/Farm", 64),
    "Travel": ("Icons/Travel", 64),
    "Destination": ("Icons/Destination", 64),
    "Navigate": ("Icons/Navigate", 128),
    "MapPin": ("Icons/MapPin", 128),
    "MapPinSmall": ("Icons/MapPinSmall", 64),
    "MinimapLogo": ("MinimapLogo", 64),
    "Logo": ("Logo", 128),
}
FAINT = 40   # alpha below this is a soft shadow or noise, not part of the icon


def export(name, out, size):
    im = Image.open(os.path.join(ART, name + ".tga")).convert("RGBA")
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            if a < FAINT:
                px[x, y] = (0, 0, 0, 0)
    im = im.crop(im.getchannel("A").getbbox())
    side = max(im.size)
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    canvas.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    small = canvas.convert("RGBa").resize((size, size), Image.LANCZOS).convert("RGBA")
    path = os.path.join(MEDIA, out + ".tga")
    small.save(path, format="TGA", rle=False)
    print("%-12s %3d px  %s" % (name, size, os.path.relpath(path, ROOT)))


if __name__ == "__main__":
    for name, (out, size) in JOBS.items():
        export(name, out, size)
