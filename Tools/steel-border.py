"""Draws the Steel border style (Media/Border/KkthnxUI_Steel).

A flat warm grey band, two units wide, with corners cut at 45 degrees and an even
shadow on both sides, the longer one inside. Drawn here by formula.

A cell is 16 units of art at two texels each and draws at size 16, offset -4. The
band lies on whole units, its inner side on the frame's edge. The cut runs over
the corner of the frame, so a square icon does not stick out of it. The art is
light, so quality and class colours show well, and Core/Border.lua rests it at a
darker grey.

Run Tools/minimap-corners.py afterwards, its piece is cut from this art.

    python Tools/steel-border.py
"""
from pathlib import Path
from shutil import copy

import numpy as np
from PIL import Image

BORDER = Path(__file__).resolve().parent.parent / "Media/Border"
N, BAND = 16, 10  # units in a cell, and where the band starts from its outside
WIDE, CUT = 2, 4.75
LIGHT = 200  # Core/Border.lua brings it down to the grey at rest
# How dark the shadow starts at the band, and how many units it takes to fade out.
OUTSIDE, INSIDE = (205, 2.5), (180, 3.75)
FINE = 8  # samples to a texel, each way


def main():
	count = N * 2 * FINE
	at = (np.arange(count) + 0.5) / (2 * FINE) - BAND
	u, v = np.meshgrid(at, at)
	# How far inside the outer edge: the nearest of the two sides and the cut.
	corner = np.minimum(np.minimum(u, v), (u + v - CUT) / np.sqrt(2))

	def art(depth):
		band = (depth >= 0) & (depth < WIDE)
		light = np.where(band, LIGHT, 0)
		outside = np.interp(-depth, (0, OUTSIDE[1]), (OUTSIDE[0], 0))
		within = np.interp(depth - WIDE, (0, INSIDE[1]), (INSIDE[0], 0))
		shade = np.where(depth < 0, outside, within)
		halo = np.interp(np.maximum(-depth, depth - WIDE), (0, 1, 2, 3), (140, 50, 10, 0))

		def texels(values):
			return values.reshape(N * 2, FINE, N * 2, FINE).mean((1, 3))

		alpha = texels(np.where(band, 255, shade))
		# Light weighed by how solid it is, or the rim of the cut would be too dark.
		light = texels(light * 255.0) / np.maximum(alpha, 1e-6)
		white = np.full_like(alpha, 255)
		return np.dstack([light] * 3 + [alpha]), np.dstack([white] * 3 + [texels(np.where(band, 255, halo))])

	folder = BORDER / "KkthnxUI_Steel"
	folder.mkdir(exist_ok=True)
	for name, edge, cell in zip(("Border", "Highlight"), art(u), art(corner)):
		# The top and bottom cells lie on their side, so they are the same art.
		cells = [edge, edge[:, ::-1], edge, edge[:, ::-1], cell, cell[:, ::-1], cell[::-1], cell[::-1, ::-1]]
		sheet = np.concatenate(cells, 1).round().clip(0, 255).astype("uint8")
		Image.fromarray(sheet).save(folder / f"{name}.tga", compression="tga_rle")
	for name in ("ButtonHighlight.tga", "ButtonPushed.tga"):
		copy(BORDER / "KkthnxUI" / name, folder / name)


if __name__ == "__main__":
	main()
