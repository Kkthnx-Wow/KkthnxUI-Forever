"""Draws the Filigree border style (Media/Border/KkthnxUI_Filigree).

A thin patina line with a dark outline. In each corner it widens into a small
ornament, gold along the top and bottom and steel blue down the sides. Drawn
here from scratch.

A cell is 16 units of art at two texels each and draws at size 16, offset -5. The
lines lie on whole units. The ornaments use the single texels, which a screen
with two pixels to a unit shows and one with a single pixel averages evenly.

The art has colours of its own, so Core/Border.lua takes them out while a border
is tinted (item quality, class colour).

Run Tools/minimap-corners.py afterwards, its piece is cut from this art.

    python Tools/filigree-border.py
"""
from pathlib import Path
from shutil import copy

import numpy as np
from PIL import Image

BORDER = Path(__file__).resolve().parent.parent / "Media/Border"
STYLE = "KkthnxUI_Filigree"
N, LINE = 16, 10  # units in a cell, and where the line starts from its outside
FINE = 4  # samples to a texel, each way
REACH = 24  # how far the corner is worked out, past the cell, so the glow has its neighbours

PATINA = np.array([146, 176, 164.0])
DARK = np.array([20, 17, 36.0])
GOLD = np.array([[148, 92, 44], [222, 172, 88], [255, 236, 176.0]])
STEEL = np.array([[84, 92, 142], [132, 160, 212], [206, 226, 246.0]])


def ramp(colors, tone):
	return np.stack([np.interp(tone, (0, 0.5, 1), colors[:, i]) for i in range(3)], -1)


def inside(u, v):
	"""The shape, u and v counted from the outer edge of the two lines."""
	line = ((u < 1) | (v < 1)) & (u >= 0) & (v >= 0)
	wedge = (u >= 0) & (v >= 0) & (u + v < 6.6)
	return (line | wedge) & (u + v >= 2)


def corner(down):
	"""One corner as seen at the top left, or at the bottom left turned over."""
	count = REACH * 2 * FINE
	at = (np.arange(count) + 0.5) / (2 * FINE) - LINE
	u, v = np.meshgrid(at, at)
	shape = inside(u, v)
	# Dark outside, bright on the inner edge, a faint twist, and light from above.
	tone = 0.22 + 0.15 * (u + v - 2) + 0.12 * np.sin(2 * np.pi * (u - v) / 3) + (-0.05 if down else 0.1)
	color = np.where((u > v)[..., None], ramp(GOLD, tone), ramp(STEEL, tone))
	# The ornament runs out into the line.
	fade = np.clip((np.maximum(u, v) - 4.4) / 1.4, 0, 1)[..., None]
	color = color * (1 - fade) + PATINA * fade
	cover = shape.reshape(REACH * 2, FINE, REACH * 2, FINE).mean((1, 3))
	color = (color * shape[..., None]).reshape(REACH * 2, FINE, REACH * 2, FINE, 3).sum((1, 3))
	color /= np.maximum(cover * FINE * FINE, 1e-6)[..., None]
	# Distance from every texel to the shape, in units.
	ys, xs = np.nonzero(cover >= 0.5)
	grid = np.arange(REACH * 2)
	gx, gy = np.meshgrid(grid, grid)
	away = np.sqrt(((gx[..., None] - xs) ** 2 + (gy[..., None] - ys) ** 2).min(-1)) / 2
	return color, cover, away


def paint(color, cover, away):
	shade = np.interp(away, (0, 1, 1.5, 2, 2.5, 3.5), (235, 235, 120, 90, 40, 0)) / 255
	alpha = cover + (1 - cover) * shade
	mixed = color * cover[..., None] + DARK * ((1 - cover) * shade)[..., None]
	border = np.dstack([mixed / np.maximum(alpha, 1e-6)[..., None], alpha * 255])
	halo = np.interp(away, (0, 0.5, 1, 1.5, 2, 2.5), (255, 110, 80, 25, 12, 0))
	glow = np.dstack([np.full(away.shape + (3,), 255.0), np.maximum(cover * 255, halo)])
	return border, glow


def main():
	top, bottom = paint(*corner(False)), paint(*corner(True))
	cell = N * 2
	folder = BORDER / STYLE
	folder.mkdir(exist_ok=True)
	for name, high, low in zip(("Border", "Highlight"), top, bottom):
		# Well past the ornament the line is plain, which makes the four edges. The
		# top and bottom cells lie on their side, so they are the same art.
		edge = np.repeat(high[-1:, :cell], cell, 0)
		high, low = high[:cell, :cell], low[:cell, :cell]
		cells = [edge, edge[:, ::-1], edge, edge[:, ::-1], high, high[:, ::-1], low[::-1], low[::-1, ::-1]]
		sheet = np.concatenate(cells, 1).round().clip(0, 255).astype("uint8")
		Image.fromarray(sheet).save(folder / f"{name}.tga", compression="tga_rle")
	for name in ("ButtonHighlight.tga", "ButtonPushed.tga"):
		copy(BORDER / "KkthnxUI" / name, folder / name)


if __name__ == "__main__":
	main()
