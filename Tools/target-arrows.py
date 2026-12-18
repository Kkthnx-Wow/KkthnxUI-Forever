"""Build Media/Textures/TargetArrows.tga, the arrows beside the targeted nameplate.

Tools/art/target-arrows.png holds one shape per 160 pixel square, white on
black, pointing right. The sheet is 256 x 256: the shapes on the top row and
their shadows on the three below, one row for each size in SHADOW_SIZES. The
plate's glow keeps its width whatever the arrow's size, so a single shadow would
come out too wide on a big arrow. All of it is plain white, the game colours it.

The shadow follows the arrow's outline and fades like the glow K.CreateShadow
puts round a nameplate, measured from a screenshot of one (FADE).
Modules/Nameplates/TargetArrows.lua reads the cells in the order of STYLES.

    python Tools/target-arrows.py
"""

import os

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "Tools", "art", "target-arrows.png")
OUT = os.path.join(ROOT, "Media", "Textures", "TargetArrows.tga")

STYLES = ["Chevrons", "Barbed", "Solid"]
SQUARE = 160
CELL = 64
SHAPE = 36  # height of the shape in its cell
SHADOW_SIZES = [15, 20, 26]  # arrow heights in game
FINE = 4  # worked out this many times larger, then shrunk
# Game pixels from the edge, and how strong the plate's glow is there.
FADE = [(0, 0.75), (0.5, 0.70), (1.5, 0.42), (2.5, 0.25), (3.5, 0.13), (4.3, 0)]


def shape_mask(art):
	art = art.crop(art.point(lambda v: 255 if v > 100 else 0).getbbox())
	height = SHAPE * FINE
	width = round(art.width * height / art.height)
	art = np.asarray(art.resize((width, height), Image.Resampling.LANCZOS), dtype=np.float64)
	# The painted halves differ by a pixel here and there, which shows at this size.
	art = (art + art[::-1]) / 2
	art = np.clip((art - 127.5) * 3 + 127.5, 0, 255)
	cell = np.zeros((CELL * FINE, CELL * FINE))
	y, x = (cell.shape[0] - height) // 2, (cell.shape[1] - width) // 2
	cell[y : y + height, x : x + width] = art
	return cell


def shadow_mask(shape, size):
	inside = shape > 127
	edge = inside & ~(
		np.roll(inside, 1, 0) & np.roll(inside, -1, 0) & np.roll(inside, 1, 1) & np.roll(inside, -1, 1)
	)
	ey, ex = np.nonzero(edge)
	out = np.empty(shape.shape)
	columns = np.arange(shape.shape[1])[:, None]
	for row in range(shape.shape[0]):
		out[row] = np.sqrt(((columns - ex) ** 2 + (row - ey) ** 2).min(1))
	distance = out / FINE / (SHAPE / size)
	distance[inside] = 0
	return 255 * np.interp(distance, *zip(*FADE))


def main():
	source = Image.open(SOURCE).convert("L")
	alpha = Image.new("L", (256, 256), 0)
	for i, name in enumerate(STYLES):
		shape = shape_mask(source.crop((i * SQUARE, 0, (i + 1) * SQUARE, SQUARE)))
		for row, mask in enumerate([shape] + [shadow_mask(shape, size) for size in SHADOW_SIZES]):
			cell = Image.fromarray(np.rint(mask).astype(np.uint8)).resize((CELL, CELL), Image.Resampling.BOX)
			alpha.paste(cell, (i * CELL, row * CELL))
		box = alpha.crop((i * CELL, 0, (i + 1) * CELL, CELL)).point(lambda v: 255 if v > 40 else 0).getbbox()
		print("%-9s %d x %d in its cell" % (name, box[2] - box[0], box[3] - box[1]))
	white = Image.new("L", alpha.size, 255)
	Image.merge("RGBA", (white, white, white, alpha)).save(OUT, compression=None)
	print("wrote", OUT)


if __name__ == "__main__":
	main()
