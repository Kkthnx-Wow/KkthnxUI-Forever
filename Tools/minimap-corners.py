"""Draws the corner piece of the minimap button collector for every border style
(Media/Border/<style>/Corner.tga).

The piece is cut out of the style's own Border.tga: the corner cell with a piece
of the two edges that meet there, so it lies exactly on the line of the border.
The line is brightened and left without color, since Core/Border.lua has the
color of each style. The soft shadow around the line is left out, since the
border under it already draws that.

Each file holds the four corners, two by two, in 64 px quarters. A quarter is
two border cells wide, so it draws at twice the border's size.

    python Tools/minimap-corners.py
"""
from pathlib import Path

import numpy as np
from PIL import Image

BORDER = Path(__file__).resolve().parent.parent / "Media/Border"
CELL = 32
ARM = 14.5  # length of an arm in game units
# Border size of each style in Core/Border.lua.
SIZES = {"KkthnxUI": 16, "KkthnxUI_Pixel": 12, "AzeriteUI": 16, "KkthnxUI_Blank": 16, "KkthnxUI_Rounded": 16, "ShestakUI": 16, "ShestakUI_Shadow": 16, "Blizzard": 16, "KkthnxUI_Filigree": 16, "KkthnxUI_Steel": 16}


def quarters(sheet):
	"""The four corners with their edges, each as the game puts them together."""
	cells = [sheet[:, i * CELL:(i + 1) * CELL] for i in range(8)]
	left, right, top, bottom, tl, tr, bl, br = cells
	# The top and bottom cells lie on their side, see UpdateTexCoords.
	top, bottom = (cell[::-1].transpose(1, 0, 2) for cell in (top, bottom))
	none = np.zeros((CELL, CELL, 4), sheet.dtype)

	def put(a, b, c, d):
		return np.vstack([np.hstack([a, b]), np.hstack([c, d])])

	return put(tl, top, left, none), put(top, tr, none, right), put(left, none, bl, bottom), put(none, right, bottom, br)


def corner(quarter, flip_x, flip_y, size):
	q = quarter[::-1 if flip_y else 1, ::-1 if flip_x else 1].astype(float)
	light, solid = q[..., :3].mean(-1), q[..., 3] >= 180
	line = solid & (light > 40)
	# How far along an arm a pixel is, from the outside of the line at the corner.
	first = np.argwhere(line[-12:].any(0))[0, 0]
	y, x = np.mgrid[0:2 * CELL, 0:2 * CELL]
	along = np.maximum(x, y) - first + 1
	end = round(ARM * CELL / size / 2) * 2
	outlined = (solid & ~line).sum() > 40
	shown = solid & (along <= end)
	# An outlined line is closed at its ends as well.
	line &= along <= end - (2 if outlined else 0)
	top = np.percentile(light[line], 95)
	value = np.where(line, 255 * (0.5 + 0.5 * np.clip(light / top, 0, 1)), 0 if outlined else 255)
	out = np.dstack([value, value, value, np.where(shown, 255, 0)])
	return out[::-1 if flip_y else 1, ::-1 if flip_x else 1]


def main():
	for style, size in SIZES.items():
		# Blank has no line, so its piece has the default style's shape. The line
		# of ShestakUI_Shadow is ShestakUI's, so its shadow can never pass for one.
		source = {"KkthnxUI_Blank": "KkthnxUI", "ShestakUI_Shadow": "ShestakUI"}.get(style, style)
		sheet = np.asarray(Image.open(BORDER / source / "Border.tga").convert("RGBA"))
		tl, tr, bl, br = quarters(sheet)
		tl, tr = corner(tl, False, False, size), corner(tr, True, False, size)
		bl, br = corner(bl, False, True, size), corner(br, True, True, size)
		art = np.vstack([np.hstack([tl, tr]), np.hstack([bl, br])])
		Image.fromarray(art.astype("uint8")).save(BORDER / style / "Corner.tga", compression="tga_rle")


if __name__ == "__main__":
	main()
