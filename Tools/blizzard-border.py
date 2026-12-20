"""Draws the Blizzard border style (Media/Border/Blizzard).

After the look of the game's tooltips: a silver line that catches the light along
the top, with round corners and a soft shadow on both sides in place of black
lines. Drawn here from scratch, nothing is taken from the game's own art.

A cell is 16 px of art, written at two texels each, and draws at size 16,
offset -4: one unit to one art pixel. The frame's own edge is 12 px in, so the
line runs just outside it, and the curve passes over the frame's corner pixel, so
a square icon does not stick out of it.

Run Tools/minimap-corners.py afterwards, its piece is cut from this art.

    python Tools/blizzard-border.py
"""
from pathlib import Path
from shutil import copy

import numpy as np
from PIL import Image

BORDER = Path(__file__).resolve().parent.parent / "Media/Border"
N = 16
LINE = 11  # art pixel of the line, counted from the outside of the cell
RADIUS = 3
TOP, SIDE, BOTTOM = 245, 165, 155
# Strength by distance from the line in pixels.
SHADOW = (150, 150, 60, 15, 0)
GLOW = (255, 90, 20, 0, 0)


def cells():
	"""For all eight cells: distance to the line, and how far it faces up (1) or down (-1)."""
	step = np.arange(N, dtype=float)
	x, y = np.meshgrid(step, step)
	far = N - 1
	flat = np.zeros_like(x)
	# Left, right, top, bottom. The last two lie on their side.
	out = [(np.abs(x - LINE), flat), (np.abs(far - x - LINE), flat), (np.abs(x - LINE), flat + 1), (np.abs(far - x - LINE), flat - 1)]
	for a, b, way in ((x, y, 1), (far - x, y, 1), (x, far - y, -1), (far - x, far - y, -1)):
		# Around the middle of the curve. Beyond it the line is straight.
		dx, dy = np.maximum(LINE + RADIUS - a, 0), np.maximum(LINE + RADIUS - b, 0)
		length = np.hypot(dx, dy)
		inside = np.minimum(a, b) - LINE
		away = np.where(length > 0, np.abs(length - RADIUS), np.abs(inside))
		out.append((away, way * np.where(length > 0, dy / np.maximum(length, 1e-6), 0)))
	return (np.concatenate(part, 1) for part in zip(*out))


def save(name, light, alpha):
	pixels = np.stack([light, light, light, alpha], -1).round()
	pixels = np.repeat(np.repeat(pixels, 2, 0), 2, 1)
	folder = BORDER / "Blizzard"
	folder.mkdir(exist_ok=True)
	Image.fromarray(pixels.astype("uint8")).save(folder / name, compression="tga_rle")


def main():
	away, up = cells()
	steps = np.arange(len(SHADOW))
	light = SIDE + np.where(up > 0, TOP - SIDE, SIDE - BOTTOM) * up
	# Full on the pixels the curve runs through, a trace on those it only touches.
	line = np.clip((0.7 - away) / 0.4, 0, 1)
	shadow = np.interp(away, steps, SHADOW) / 255
	alpha = line + (1 - line) * shadow
	save("Border.tga", np.where(line > 0, light * line / np.maximum(alpha, 1e-6), 0), 255 * alpha)
	save("Highlight.tga", np.full_like(away, 255), np.interp(away, steps, GLOW))
	for name in ("ButtonHighlight.tga", "ButtonPushed.tga"):
		copy(BORDER / "KkthnxUI" / name, BORDER / "Blizzard" / name)


if __name__ == "__main__":
	main()
