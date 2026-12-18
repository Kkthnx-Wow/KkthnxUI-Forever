"""Draws the ShestakUI border style (Media/Border/ShestakUI).

Modelled on the look of ShestakUI's frames: a one pixel line between two black
ones, with square corners and no shadow. Drawn here from scratch. The line is
white so quality and class colours show at full strength, and Core/Border.lua
rests it at ShestakUI's grey.

A cell is 16 px of art, written at two texels each, and draws at size 16,
offset -5: one unit to one art pixel. The frame's own edge is 11 px in, so the
line runs just outside it with a black line on either side.

    python Tools/shestakui-border.py
"""
from pathlib import Path
from shutil import copy

import numpy as np
from PIL import Image

BORDER = Path(__file__).resolve().parent.parent / "Media/Border"
N = 16
LINE = 10  # art pixel of the line, counted from the outside of the cell


def strip(value):
	"""Eight cells, value(distance) giving a pixel by how far in from outside it is."""
	step = np.arange(N)
	x, y = np.meshgrid(step, step)
	right, down = N - 1 - x, N - 1 - y
	# Left, right, top, bottom (the last two lie on their side), then the corners.
	cells = [x, right, x, right]
	cells += [np.minimum(a, b) for a, b in ((x, y), (right, y), (x, down), (right, down))]
	return value(np.concatenate(cells, 1))


def save(name, light, alpha):
	pixels = np.stack([light, light, light, alpha], -1)
	pixels = np.repeat(np.repeat(pixels, 2, 0), 2, 1)
	folder = BORDER / "ShestakUI"
	folder.mkdir(exist_ok=True)
	Image.fromarray(pixels.astype("uint8")).save(folder / name, compression="tga_rle")


def main():
	away = strip(lambda depth: np.abs(depth - LINE))
	save("Border.tga", np.where(away == 0, 255, 0), np.where(away <= 1, 255, 0))
	# The same line with a short halo, drawn over the border on hover.
	save("Highlight.tga", np.full_like(away, 255), np.choose(np.minimum(away, 3), (200, 75, 20, 0)))
	for name in ("ButtonHighlight.tga", "ButtonPushed.tga", "ButtonChecked.tga"):
		copy(BORDER / "KkthnxUI" / name, BORDER / "ShestakUI" / name)


if __name__ == "__main__":
	main()
