"""Build Media/Textures/ButtonBlue.tga, the stone button.

Tools/art/button-red.png and button-blue.png each hold four states, 260 pixels
apart: disabled, pressed, normal and the hover glow. The sheet is 256 x 256
with one state per 64 pixel row, in that order. Every row is cut from the same
place around its button, so the states line up when the game swaps them. The
glow is painted lower in its row than the buttons are, so its cut is lower too.

The addon uses the blue one. Name the colors to build others.

    python Tools/button-art.py [blue] [red]
"""

import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CENTER_X = 471.5
CENTERS_Y = [130, 390, 650, 887]
CUT_W, CUT_H = 1040, 260  # the button itself is 900 x 216 of this
CELL_W, CELL_H = 256, 64


def main():
	for color in [name.capitalize() for name in sys.argv[1:]] or ["Blue"]:
		source = Image.open(os.path.join(ROOT, "Tools", "art", "button-%s.png" % color.lower())).convert("RGBA")
		# Room around the art, since the cuts reach past its left edge.
		padded = Image.new("RGBA", (1424, 1424), (0, 0, 0, 0))
		padded.paste(source, (200, 200))
		sheet = Image.new("RGBA", (CELL_W, CELL_H * 4), (0, 0, 0, 0))
		for row, center in enumerate(CENTERS_Y):
			left, top = round(CENTER_X - CUT_W / 2) + 200, center - CUT_H // 2 + 200
			cut = padded.crop((left, top, left + CUT_W, top + CUT_H))
			if row == 3:
				# Keep the bottom of the button above out of the glow's cut.
				cut.paste((0, 0, 0, 0), (0, 0, CUT_W, 800 - (center - CUT_H // 2)))
			sheet.paste(cut.resize((CELL_W, CELL_H), Image.Resampling.LANCZOS), (0, row * CELL_H))
		out = os.path.join(ROOT, "Media", "Textures", "Button%s.tga" % color)
		sheet.save(out, compression=None)
		print("wrote", out)


if __name__ == "__main__":
	main()
