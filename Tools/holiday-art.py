"""Build the December decorations for the options window from the source art.

  python Tools/holiday-art.py Tools/art/holiday-snowman.webp Tools/art/holiday-lights.webp Tools/art/holiday-gamemenu.png

Writes Media/Holiday/:
  Snowman.tga      the snowman on his snow ledge, cropped and shrunk near the
                   size the window draws him (no mipmaps in the UI).
  Wire.tga         the light string's main wire, 1024 wide so it can repeat
                   across any window width.
  Bulbs.tga        what hangs below the wire: each bulb on its loop, dimmed.
  BulbsLit.tga     the bulbs alone at full brightness with their halo. Faded
                   in and out over the dim ones, out of step, they twinkle.
  GameMenu.tga     the snow scene for the top of the game menu: 384 x 192 of
                   art, its bottom edge on row 192, in the top-left corner of a
                   512 x 256 file (with the third image).
The window draws the bulbs one by one from these strips, using the column
ranges this script prints, so it can leave out a bulb that would cover a button.
"""
import sys
from collections import deque
from PIL import Image
import numpy as np

OUT = "Media/Holiday/"
snow_src, lights_src = sys.argv[1], sys.argv[2]

def save(arr, name):
    Image.fromarray((np.clip(arr, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(OUT + name, compression=None)

# Snowman: crop to the art, shrink to 256 wide, pad to 256x128.
snow = Image.open(snow_src).convert("RGBA")
snow = snow.crop(snow.split()[3].point(lambda v: 255 if v > 8 else 0).getbbox())
h = round(snow.height * 256 / snow.width)
snow = snow.resize((256, h), Image.LANCZOS)
canvas = Image.new("RGBA", (256, 128), (0, 0, 0, 0))
canvas.paste(snow, (0, 128 - h))  # art sits on the bottom edge
canvas.save(OUT + "Snowman.tga", compression=None)
print("snowman art height", h, "of 128")

# Lights: the strip rows, shrunk to 1024 wide, padded to 64 tall.
src = Image.open(lights_src).convert("RGBA")
bbox = src.split()[3].point(lambda v: 255 if v > 8 else 0).getbbox()
strip = src.crop((0, bbox[1], src.width, bbox[3]))
h = round(strip.height * 1024 / strip.width)
strip = strip.resize((1024, h), Image.LANCZOS)
pad = Image.new("RGBA", (1024, 64), (0, 0, 0, 0))
pad.paste(strip, (0, 0))
img = np.asarray(pad).astype(float) / 255
rgb, a = img[..., :3], img[..., 3]
mx, mn = rgb.max(-1), rgb.min(-1)
sat = (mx - mn) / (mx + 1e-6)

# Bulb cores: bright, saturated, solid.
core = (a > 0.5) & (sat > 0.35) & (mx > 0.55)
H, W = core.shape
label = np.zeros((H, W), int)
bulbs = []
for y in range(H):
    for x in range(W):
        if core[y, x] and not label[y, x]:
            n = len(bulbs) + 1
            q = deque([(y, x)]); label[y, x] = n; pts = []
            while q:
                cy, cx = q.popleft(); pts.append((cy, cx))
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        ny, nx = cy + dy, (cx + dx)
                        if 0 <= ny < H and 0 <= nx < W and core[ny, nx] and not label[ny, nx]:
                            label[ny, nx] = n; q.append((ny, nx))
            bulbs.append(pts)
# Berries are small red dots, bulbs are not.
big = [p for p in bulbs if len(p) >= 25]
centres = sorted((np.mean([q[1] for q in p]), np.mean([q[0] for q in p])) for p in big)
print("bulbs found", len(centres), "(dropped", len(bulbs) - len(big), "small spots)")

# Each pixel belongs to the bulb whose center is nearest, within a halo radius,
# when it is colored light (core or glow), not the dark wire and leaves.
RADIUS = 18  # covers the whole halo; bulbs are about 40 px apart
# The art also puts a soft shadow round each bulb, dark and see-through, so
# any see-through pixel near a bulb counts as its halo as well.
lit = ((a > 0.03) & (sat > 0.25) & (mx > 0.35)) | ((a > 0.01) & (a < 0.6))
yy, xx = np.mgrid[0:H, 0:W]
owner = np.full((H, W), -1)
best = np.full((H, W), 1e9)
for i, (cx, cy) in enumerate(centres):
    d = np.hypot(xx - cx, (yy - cy) * 0.8)
    take = lit & (d < RADIUS) & (d < best)
    owner[take] = i; best[take] = d[take]
bulbmask = owner >= 0

# Base strand: the solid glass of each bulb at 65% brightness, its halo faded
# to a trace. Darkening the halo instead leaves a dark ring round every bulb.
base = img.copy()
glass = bulbmask & (a > 0.85)
halo = bulbmask & ~glass
base[glass, :3] *= 0.65
base[halo, 3] *= 0.12
lit = np.zeros_like(img)
lit[bulbmask] = img[bulbmask]

# The main wire runs above row HANG. Below it every bulb hangs on its own loop.
# Cut where the loops are thinnest between two bulbs, each bulb has a band of
# columns that can be left out without a loose end.
HANG = 15
wire = base.copy()
wire[HANG:] = 0
hanging = base.copy()
hanging[:HANG] = 0
weight = hanging[..., 3].sum(0)
xs = [c[0] for c in centres]
cuts = [0]
for left, right in zip(xs, xs[1:]):
    lo, hi = int(left) + 6, int(right) - 6
    cuts.append(lo + int(np.argmin(weight[lo:hi])))
cuts.append(W)
print("hanging alpha at the strip ends:", round(float(weight[:3].sum()), 2), round(float(weight[-3:].sum()), 2))
save(wire, "Wire.tga")
save(hanging, "Bulbs.tga")
save(lit, "BulbsLit.tga")
print("-- Paste into Config/GUI/Holiday.lua: left, right and centre of each bulb.")
print("local BULBS = {")
for i, c in enumerate(centres):
    print("\t{ %d, %d, %d }," % (cuts[i], cuts[i + 1], round(c[0])))
print("}")

# Game menu scene: crop to the art, shrink to 384 wide, pad to 384 x 192 with
# the art on the bottom edge. Report where the flat underside of the snow
# ledge falls, counted up from the bottom, so the menu can sit on it.
if len(sys.argv) > 3:
    scene = Image.open(sys.argv[3]).convert("RGBA")
    scene = scene.crop(scene.split()[3].point(lambda v: 255 if v > 8 else 0).getbbox())
    alpha = np.asarray(scene)[..., 3]
    middle = alpha[:, scene.width // 4 : 3 * scene.width // 4] > 128
    full = [y for y in range(scene.height) if middle[y].mean() > 0.9]
    underside = scene.height - 1 - max(full)
    h = round(scene.height * 384 / scene.width)
    scene = scene.resize((384, h), Image.LANCZOS)
    # A 512 x 256 file (sides a power of 2) holding the 384 x 192 art in its
    # top-left corner; the menu draws only that corner.
    canvas = Image.new("RGBA", (512, 256), (0, 0, 0, 0))
    canvas.paste(scene, (0, 192 - h))
    canvas.save(OUT + "GameMenu.tga", compression=None)
    print("game menu art height", h, "of 192; ledge underside", round(underside * h / alpha.shape[0], 1), "px above the bottom")
