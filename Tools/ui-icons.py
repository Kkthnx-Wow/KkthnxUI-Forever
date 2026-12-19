"""Build Media/Textures/UIIcons.tga from the painted UI icon sheet.

The sheet is white icons on transparency in six rows. Each icon is found by
its columns of ink within a row, trimmed, centred in a 32 px square (26 px of
art, 3 px margin for the outline) and packed into a 256x256 atlas, eight to a row, in the
order of NAMES. 32 px is close to the 12 to 24 px the icons draw at, and the
game does not mipmap UI art, so a larger cell would shimmer when scaled down.

Each icon gets a soft black outline, so it reads on dark panels and light
fills alike. The outline is black in the file, and the game tints by
multiplying, so it stays dark whatever colour the icon is drawn in. It is
drawn at four times the size and scaled down, which keeps it soft.

The art itself fades from white at the top of each icon to SHADE at its foot,
the same step as the config's panels (K.Gradients.panel in Core/Skins.lua). It
is in the file rather than set in game, so every tint keeps it, and so do the
icons drawn inside text.

Run: python Tools/ui-icons.py
"""
import os
import sys
from PIL import Image, ImageFilter

NAMES = [
    ["arrow-up", "arrow-down", "arrow-left", "arrow-right"],
    ["triangle-up", "triangle-down", "triangle-left", "triangle-right"],
    ["chevron-up", "chevron-down", "chevron-left", "chevron-right"],
    ["double-up", "double-down", "double-left", "double-right"],
    ["grip-wide", "grip-tall", "grip-ribbed-wide", "grip-ribbed-tall", "grip-flat-wide", "grip-flat-tall"],
    ["lock", "reset", "gear", "warning"],
]
CELL, ART, COLS, SIZE = 32, 26, 8, 256
UP = 4  # outline work is done at this multiple of the cell size
SHADE = 0.55  # brightness at the foot of an icon, against 1 at the top
OUTLINE = 0.85  # how dark the rim is at its strongest
NOISE = 24  # alpha below this is compression dust, not ink


def runs(flags, gap):
    """Index ranges where flags are set, joining runs closer than gap."""
    out, start, last = [], None, None
    for i, f in enumerate(flags):
        if f:
            if start is None:
                start = i
            elif i - last > gap:
                out.append((start, last))
                start = i
            last = i
    if start is not None:
        out.append((start, last))
    return out


def main(path, dest):
    sheet = Image.open(path).convert("RGBA")
    alpha = sheet.getchannel("A").point(lambda a: 0 if a < NOISE else a)
    w, h = alpha.size
    px = alpha.load()
    rows = runs([any(px[x, y] for x in range(w)) for y in range(h)], 12)
    assert len(rows) == len(NAMES), "expected %d rows, found %d" % (len(NAMES), len(rows))
    atlas = Image.new("RGBA", (SIZE, SIZE), (255, 255, 255, 0))
    index = []
    n = 0
    for (y0, y1), names in zip(rows, NAMES):
        cols = runs([any(px[x, y] for y in range(y0, y1 + 1)) for x in range(w)], 30)
        assert len(cols) == len(names), "row %s: expected %d icons, found %d" % (names[0], len(names), len(cols))
        for (x0, x1), name in zip(cols, names):
            icon = alpha.crop((x0, y0, x1 + 1, y1 + 1))
            box = icon.getbbox()
            icon = icon.crop(box)
            big, art = CELL * UP, ART * UP
            scale = art / max(icon.size)
            size = (max(1, round(icon.size[0] * scale)), max(1, round(icon.size[1] * scale)))
            icon = icon.resize(size, Image.LANCZOS)
            mask = Image.new("L", (big, big), 0)
            mask.paste(icon, ((big - size[0]) // 2, (big - size[1]) // 2))
            # About 1.25 px of rim at the final size, then a half-pixel blur.
            rim = mask.filter(ImageFilter.MaxFilter(2 * 5 + 1)).filter(ImageFilter.GaussianBlur(2))
            rim = rim.point(lambda a: round(a * OUTLINE))
            layer = Image.new("RGBA", (big, big), (0, 0, 0, 0))
            layer.putalpha(rim)
            white = Image.new("RGBA", (big, big), (255, 255, 255, 0))
            top = (big - size[1]) // 2
            for y in range(size[1]):
                v = round(255 * (1 - (1 - SHADE) * y / max(1, size[1] - 1)))
                white.paste((v, v, v, 0), (0, top + y, big, top + y + 1))
            white.putalpha(mask)
            layer.alpha_composite(white)
            white = layer.resize((CELL, CELL), Image.LANCZOS)
            cx, cy = (n % COLS) * CELL, (n // COLS) * CELL
            atlas.paste(white, (cx, cy))
            index.append((name, cx, cy))
            n += 1
    atlas.save(dest)
    for name, cx, cy in index:
        print('\t["%s"] = { %d, %d },' % (name, cx // CELL, cy // CELL))


if __name__ == "__main__":
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    main(
        sys.argv[1] if len(sys.argv) > 1 else os.path.join(root, "Tools", "art", "ui-icons.png"),
        sys.argv[2] if len(sys.argv) > 2 else os.path.join(root, "Media", "Textures", "UIIcons.tga"),
    )
