"""Puts the art of the KkthnxUI and AzeriteUI borders on the pixel grid
(Media/Border), and the glow of the Blank style, which is KkthnxUI's.

The original art (Tools/art/<style>-border.png and -highlight.png) has cells of
32 px that were drawn 12 and 10 units wide. That is about 3 px of art to a pixel
on the screen, so a frame between two pixels got a thick line on one side and a
thin one on another. Here the original is sampled once, the way the game draws
it on a frame that sits exactly on the grid, and those pixels are the new art.

A cell is 16 px of art, those 12 or 10 and clear ones outside them, written at
two texels each. It draws at size 16 with the offset it always had: one unit to
one art pixel.

Run Tools/minimap-corners.py afterwards, its pieces are cut from this art.

    python Tools/border-grid.py
"""
from pathlib import Path
from shutil import copy

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
BORDER = ROOT / "Media/Border"
CELL, N = 32, 16
# How wide a cell of the original was drawn.
SHOWN = {"KkthnxUI": 12, "AzeriteUI": 10}


def sample(art, axis, shown):
	"""Bilinear, at the middle of each of the pixels a cell was shown in."""
	at = (np.arange(shown) + 0.5) * CELL / shown - 0.5
	first = at.astype(int)
	part = (at - first).reshape([-1 if i == axis else 1 for i in range(3)])
	return art.take(first, axis) * (1 - part) + art.take(first + 1, axis) * part


def bake(style, name):
	shown = SHOWN[style]
	source = f"{style}-{name}.png".lower()
	sheet = np.asarray(Image.open(ROOT / "Tools/art" / source).convert("RGBA")).astype(float)
	cells = []
	for i in range(8):
		cell = sample(sheet[:, i * CELL:(i + 1) * CELL], 1, shown)
		# Left, right, top, bottom (the last two lie on their side), then top left,
		# top right, bottom left, bottom right. The clear pixels go outside.
		beyond = i % 2 == 1
		below = i in (6, 7)
		if i < 4:
			cell = np.repeat(cell.mean(0, keepdims=True), N, 0)
			rows = (0, 0)
		else:
			cell = sample(cell, 0, shown)
			rows = (0, N - shown) if below else (N - shown, 0)
		columns = (0, N - shown) if beyond else (N - shown, 0)
		cells.append(np.pad(cell, (rows, columns, (0, 0))))
	art = np.repeat(np.repeat(np.concatenate(cells, 1), 2, 0), 2, 1)
	Image.fromarray(art.round().astype("uint8")).save(BORDER / style / f"{name}.tga", compression="tga_rle")


def main():
	for style in SHOWN:
		bake(style, "Border")
		bake(style, "Highlight")
	copy(BORDER / "KkthnxUI/Highlight.tga", BORDER / "KkthnxUI_Blank/Highlight.tga")


if __name__ == "__main__":
	main()
