"""Draw Media/Textures/Line.tga and LineVertical.tga, the UI's divider lines.

A line is white with round ends, a soft black outline and the fade from top to
bottom that the UI icons have (Tools/ui-icons.py), so the two match. The game
tints it. K.StyleLine in Core/Skins.lua stretches the middle and leaves the ends
alone, which is why the ends are drawn at the size they are shown at.

The ink is 5 px across, 3 of them white, and lies against the top edge of the
file (the left edge of the vertical one). The rest is empty, since a texture's
sides have to be powers of two.

Run: python Tools/rounded-line.py
"""
import os
from PIL import Image, ImageDraw

LONG, SHORT, INK = 32, 8, 5
UP = 16
SHADE = 0.55  # brightness at the foot, against 1 at the top
OUTLINE = 0.85


def draw():
    size = (LONG * UP, SHORT * UP)
    rim, ink = Image.new("L", size, 0), Image.new("L", size, 0)
    ImageDraw.Draw(rim).rounded_rectangle((0, 0, LONG * UP - 1, INK * UP - 1), INK * UP / 2, fill=round(255 * OUTLINE))
    ImageDraw.Draw(ink).rounded_rectangle((UP, UP, (LONG - 1) * UP - 1, (INK - 1) * UP - 1), (INK - 2) * UP / 2, fill=255)
    rim, ink = (layer.resize((LONG, SHORT), Image.BOX) for layer in (rim, ink))
    line = Image.new("RGBA", (LONG, SHORT), (0, 0, 0, 0))
    line.putalpha(rim)
    white = Image.new("RGBA", (LONG, SHORT))
    for y in range(SHORT):
        share = min(1, max(0, (y - 1) / (INK - 3)))
        v = round(255 * (1 - (1 - SHADE) * share))
        white.paste((v, v, v, 0), (0, y, LONG, y + 1))
    white.putalpha(ink)
    line.alpha_composite(white)
    return line


if __name__ == "__main__":
    folder = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Media", "Textures")
    line = draw()
    line.save(os.path.join(folder, "Line.tga"))
    line.transpose(Image.TRANSPOSE).save(os.path.join(folder, "LineVertical.tga"))
