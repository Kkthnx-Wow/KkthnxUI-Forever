"""Cut the painted class icons out of Tools/art/class-icons.jpg into
Media/Textures/ClassIcons.tga.

The source is a 3 x 3 grid of unframed icons that touch each other, in the
order of SOURCE_ORDER. Each icon is cut a few pixels inside its tile (the JPEG
bleeds across the seams), scaled down to 64 x 64 and placed in a 256 x 256
sheet, alphabetical by class, row by row.
Modules/UnitFrames/Elements/Portrait.lua reads them in that order.

    python Tools/class-icons.py
"""

import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "Tools", "art", "class-icons.jpg")
OUT = os.path.join(ROOT, "Media", "Textures", "ClassIcons.tga")
SPANS = [(0, 341), (341, 683), (683, 1024)]  # the tiles, edge to edge
INSET = 4  # clears the JPEG bleed at the seams
# Where each class sits in the source, reading order.
SOURCE_ORDER = ["WARRIOR", "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK"]
SHEET_ORDER = sorted(SOURCE_ORDER)
# The game draws UI textures with no mipmaps, so shrinking a big icon on screen
# samples it unevenly and the painted detail turns jagged. Stored near the size
# a portrait is drawn at (about 60 pixels), it is barely scaled at all. 128 was
# tried and looked rougher in game.
ICON = 64
SHEET = 256


def main():
	src = Image.open(SOURCE).convert("RGB")
	sheet = Image.new("RGBA", (SHEET, SHEET), (0, 0, 0, 0))
	for i, cls in enumerate(SHEET_ORDER):
		src_i = SOURCE_ORDER.index(cls)
		x0, x1 = SPANS[src_i % 3]
		y0, y1 = SPANS[src_i // 3]
		icon = src.crop((x0 + INSET, y0 + INSET, x1 - INSET, y1 - INSET))
		icon = icon.resize((ICON, ICON), Image.Resampling.LANCZOS).convert("RGBA")
		sheet.paste(icon, ((i % 3) * ICON, (i // 3) * ICON))
	sheet.save(OUT, compression=None)
	print("wrote", OUT)


if __name__ == "__main__":
	main()
