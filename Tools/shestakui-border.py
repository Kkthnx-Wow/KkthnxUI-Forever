"""Draws the ShestakUI border style and the one with a shadow
(Media/Border/ShestakUI and Media/Border/ShestakUI_Shadow).

Modelled on the look of ShestakUI's frames: a one pixel line between two black
ones, with square corners. Drawn here from scratch. The line is
white so quality and class colours show at full strength, and Core/Border.lua
rests it at ShestakUI's grey.

A cell is 16 px of art, written at two texels each, and draws at size 16,
offset -5: one unit to one art pixel. The frame's own edge is 11 px in, so the
line runs just outside it with a black line on either side. The shadow starts
where the outer black line ends and only goes outwards, so it never darkens an
icon.

Run Tools/minimap-corners.py afterwards, its pieces are cut from this art.

    python Tools/shestakui-border.py
"""
from pathlib import Path
from shutil import copy

import numpy as np
from PIL import Image

BORDER = Path(__file__).resolve().parent.parent / "Media/Border"
N = 16
LINE = 10  # art pixel of the line, counted from the outside of the cell
# How dark the shadow is at the line, and how many units it takes to fade out.
# Light enough that the black line stands apart from it, also on dark ground. At
# the usual gap of 6 next to nothing of it is left at the line of the next button.
DARK, REACH = 110, 5


def strip(value):
	"""Eight cells, value(distance) giving a pixel by how far in from outside it is."""
	step = np.arange(N)
	x, y = np.meshgrid(step, step)
	right, down = N - 1 - x, N - 1 - y
	# Left, right, top, bottom (the last two lie on their side), then the corners.
	cells = [x, right, x, right]
	cells += [np.minimum(a, b) for a, b in ((x, y), (right, y), (x, down), (right, down))]
	return value(np.concatenate(cells, 1))


def shadow():
	"""Eight cells at two texels a unit: how dark it is outside the black line."""
	out = np.maximum(LINE - 1 - (np.arange(2 * N) + 0.5) / 2, 0)
	x, y = np.meshgrid(out, out)
	right, down = x[:, ::-1], y[::-1]
	# Measured to the corner point, so the shadow goes around it in a curve.
	cells = [x, right, x, right]
	cells += [np.hypot(a, b) for a, b in ((x, y), (right, y), (x, down), (right, down))]
	away = np.concatenate(cells, 1)
	# Nothing at a distance of 0, that is the line and everything inside it.
	return np.where(away > 0, DARK * np.clip(1 - away / REACH, 0, 1) ** 2, 0)


def save(style, name, light, alpha, under=0):
	pixels = np.stack([light, light, light, alpha], -1)
	pixels = np.repeat(np.repeat(pixels, 2, 0), 2, 1)
	pixels[..., 3] = np.maximum(pixels[..., 3], under)
	folder = BORDER / style
	folder.mkdir(exist_ok=True)
	Image.fromarray(pixels.astype("uint8")).save(folder / name, compression="tga_rle")


def main():
	away = strip(lambda depth: np.abs(depth - LINE))
	for style, under in (("ShestakUI", 0), ("ShestakUI_Shadow", shadow().round())):
		save(style, "Border.tga", np.where(away == 0, 255, 0), np.where(away <= 1, 255, 0), under)
		# The same line with a short halo, drawn over the border on hover.
		save(style, "Highlight.tga", np.full_like(away, 255), np.choose(np.minimum(away, 3), (200, 75, 20, 0)))
		for name in ("ButtonHighlight.tga", "ButtonPushed.tga"):
			copy(BORDER / "KkthnxUI" / name, BORDER / style / name)


if __name__ == "__main__":
	main()
