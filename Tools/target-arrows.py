"""Build Media/Textures/TargetArrows.tga, the arrows beside the targeted nameplate.

Tools/art/target-arrows.png holds one shape per 160 pixel square, white on black
or on nothing, pointing right. The sheet is 512 x 512: three rows of shapes, then
three of their shadows, one row for each size in SIZES. All of it is plain white,
and the game colors it.

The shapes differ only in their edges. The game makes no mipmaps, so a hard edge
shrunk to 20 pixels turns to steps. Each row is softened by one game pixel at its
size, which is what a smooth edge needs.

The shadow follows the arrow's outline and is gone within 3 game pixels (FADE),
enough to lift the gold off bright ground. A black line or a wide shadow makes the
arrow look heavier than the target's plate. It keeps its width whatever the
arrow's size, so each size has a shadow of its own.
Modules/Nameplates/TargetArrows.lua reads the cells in the order of STYLES.

    python Tools/target-arrows.py
"""

import os

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "Tools", "art", "target-arrows.png")
OUT = os.path.join(ROOT, "Media", "Textures", "TargetArrows.tga")

STYLES = ["Chevrons", "Barbed", "Solid", "Spearheads", "Winged", "Daggers", "Framed"]
SQUARE = 160
CELL = 64
SHAPE = 36  # height of the shape in its cell
WIDEST = 46  # a longer shape, the dagger, is made smaller to leave room for its shadow
SIZES = [15, 20, 26]  # arrow heights in game
FINE = 4  # worked out this many times larger, then shrunk
# Game pixels from the edge, and how dark the shadow is there.
FADE = [(0, 0.7), (0.5, 0.55), (1.2, 0.3), (2, 0.12), (3, 0)]


def shape_mask(art):
	art = art.crop(art.point(lambda v: 255 if v > 100 else 0).getbbox())
	scale = min(SHAPE * FINE / art.height, WIDEST * FINE / art.width)
	# Even, so the shape stands exactly in the middle of its cell.
	width, height = round(art.width * scale), round(art.height * scale / 2) * 2
	art = np.asarray(art.resize((width, height), Image.Resampling.LANCZOS), dtype=np.float64)
	# The painted halves differ by a pixel here and there, which shows at this size.
	art = (art + art[::-1]) / 2
	art = np.clip((art - 127.5) * 3 + 127.5, 0, 255)
	cell = np.zeros((CELL * FINE, CELL * FINE))
	y, x = (cell.shape[0] - height) // 2, (cell.shape[1] - width) // 2
	cell[y : y + height, x : x + width] = art
	return cell


def soften(shape, size):
	width = round(SHAPE / size * FINE)
	kernel = np.ones(width) / width
	for axis in (0, 1):
		shape = np.apply_along_axis(np.convolve, axis, shape, kernel, "same")
	# An even kernel lands half a step to one side, so it is evened out.
	return (shape + shape[::-1]) / 2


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
	# On black, whether the sheet has a black background or a clear one.
	painted = Image.open(SOURCE).convert("RGBA")
	source = Image.new("RGBA", painted.size, (0, 0, 0, 255))
	source.alpha_composite(painted)
	source = source.convert("L")
	alpha = Image.new("L", (512, 512), 0)
	for i, name in enumerate(STYLES):
		shape = shape_mask(source.crop((i * SQUARE, 0, (i + 1) * SQUARE, SQUARE)))
		for row, mask in enumerate([soften(shape, size) for size in SIZES] + [shadow_mask(shape, size) for size in SIZES]):
			cell = Image.fromarray(np.rint(mask).astype(np.uint8)).resize((CELL, CELL), Image.Resampling.BOX)
			alpha.paste(cell, (i * CELL, row * CELL))
		box = alpha.crop((i * CELL, 0, (i + 1) * CELL, CELL)).point(lambda v: 255 if v > 127 else 0).getbbox()
		print("%-10s %d x %d in its cell" % (name, box[2] - box[0], box[3] - box[1]))
	white = Image.new("L", alpha.size, 255)
	Image.merge("RGBA", (white, white, white, alpha)).save(OUT, compression=None)
	print("wrote", OUT)


if __name__ == "__main__":
	main()
