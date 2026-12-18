"""Draw the flakes that fall in the options window in December.

  python Tools/snow-art.py

Writes Media/Holiday/Snow1.tga (a soft round flake), Snow2.tga and Snow3.tga
(two six-armed crystals). 32 px, near the size the window draws them, since
the UI has no mipmaps. White, so the window sets how strong each one is.

Also SnowPile.tga, 256 x 16, the snow that settles on the panels: it repeats
sideways, and SnowPileEnd.tga, 32 x 16, is its left end sloping down to the edge.
"""
import math
from PIL import Image, ImageDraw

SIZE, SCALE = 32, 16
BIG = SIZE * SCALE
MID = BIG / 2

def save(alpha, name):
    alpha = alpha.resize((SIZE, SIZE), Image.LANCZOS)
    image = Image.new("RGBA", (SIZE, SIZE), (255, 255, 255, 0))
    image.putalpha(alpha)
    image.save("Media/Holiday/" + name, compression=None)

def soft():
    alpha = Image.new("L", (BIG, BIG))
    px = alpha.load()
    for y in range(BIG):
        for x in range(BIG):
            d = math.hypot(x - MID + 0.5, y - MID + 0.5) / (MID * 0.92)
            px[x, y] = round(255 * (1 - d * d) ** 1.6) if d < 1 else 0
    return alpha

def crystal(reach, barbs, plate):
    alpha = Image.new("L", (BIG, BIG))
    draw = ImageDraw.Draw(alpha)
    width = round(2.3 * SCALE)
    def line(x0, y0, x1, y1):
        draw.line((x0, y0, x1, y1), fill=255, width=width)
        for x, y in ((x0, y0), (x1, y1)):
            draw.ellipse((x - width / 2, y - width / 2, x + width / 2, y + width / 2), fill=255)
    for arm in range(6):
        a = math.radians(arm * 60 - 90)
        line(MID, MID, MID + math.cos(a) * reach * MID, MID + math.sin(a) * reach * MID)
        for at, length in barbs:
            x, y = MID + math.cos(a) * at * MID, MID + math.sin(a) * at * MID
            for side in (-1, 1):
                b = a + side * math.radians(55)
                line(x, y, x + math.cos(b) * length * MID, y + math.sin(b) * length * MID)
    if plate:
        points = [(MID + math.cos(math.radians(i * 60 - 90)) * plate * MID, MID + math.sin(math.radians(i * 60 - 90)) * plate * MID) for i in range(6)]
        draw.polygon(points, fill=255)
    return alpha

# Waves that fit the width a whole number of times, so the strip repeats. The
# odd ones start at 0, so the snow is as high halfway along as at the ends and
# the window can stop there too. Lowest about 0.3 of the height, never bare.
PILE_W, PILE_H, PILE_END = 256, 16, 32
WAVES = ((2, 0.13, 0.4), (3, 0.1, 0), (5, 0.07, math.pi), (11, 0.025, 0))

def pile_top(x):
    return 0.65 + sum(a * math.sin(2 * math.pi * n * x / PILE_W + p) for n, a, p in WAVES)

def pile(width, left, taper, name):
    image = Image.new("RGBA", (width * 4, PILE_H * 4), (255, 255, 255, 0))
    px = image.load()
    for x in range(width * 4):
        at = x / 4 + left
        top = pile_top(at % PILE_W) * (math.sin(min(1, x / 4 / width) * math.pi / 2) ** 0.7 if taper else 1) * PILE_H * 4
        for y in range(PILE_H * 4):
            up = PILE_H * 4 - y
            if up <= top:
                # Lit on top, blue in the shade below.
                lit = min(1, up / max(top, 1)) ** 1.3
                px[x, y] = (round(168 + 80 * lit), round(190 + 62 * lit), round(220 + 35 * lit), 255)
            else:
                px[x, y] = (248, 252, 255, 0)
    image.resize((width, PILE_H), Image.BOX).save("Media/Holiday/" + name, compression=None)

pile(PILE_W, 0, False, "SnowPile.tga")
pile(PILE_END, PILE_W - PILE_END, True, "SnowPileEnd.tga")
save(soft(), "Snow1.tga")
save(crystal(0.86, ((0.5, 0.32),), 0), "Snow2.tga")
save(crystal(0.86, ((0.62, 0.2),), 0.3), "Snow3.tga")
