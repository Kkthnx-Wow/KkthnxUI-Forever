"""Build the art of the About page: the donation icons and the logo's santa hat.

  python Tools/about-art.py

Media/Textures/DonateIcons.tga  128 x 32, one 32 pixel cell each for PayPal, Buy
    Me a Coffee and Ko-fi. Tools/art/donate-icons.png has them in white. Each part
    gets its brand's colour, lighter at the top and darker at the foot like the UI
    icons, and a soft dark rim.
Media/Holiday/SantaHat.tga      64 x 64, the hat of Tools/art/santa-hat.png along the
    top edge, 64 wide. It is turned by HAT_TURN, which levels the underside of its
    white band, so it lies flat on the K.

Both are near the size they are drawn at, since the game makes no mipmaps.
"""

import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART = os.path.join(ROOT, "Tools", "art")
CELL, SHAPE, UP = 32, 28, 8
HAT_TURN = -12

# Top and foot colour of each part. PayPal's own navy is lost on a dark panel, so
# the front letter is its brighter blue.
PAYPAL_FRONT, PAYPAL_BACK = ((47, 151, 255), (0, 84, 200)), ((140, 222, 255), (40, 160, 225))
COFFEE = ((255, 232, 64), (240, 170, 0))
KOFI_CUP, KOFI_HEART = ((255, 255, 255), (196, 206, 220)), ((255, 122, 112), (232, 48, 48))


def gradient(mask, colors):
	"""The mask filled from the first colour at its top to the second at its foot."""
	box = mask.getbbox()
	steps = np.clip((np.arange(mask.height) - box[1]) / (box[3] - box[1]), 0, 1)[:, None, None]
	fill = np.array(colors[0]) * (1 - steps) + np.array(colors[1]) * steps
	fill = np.repeat(fill, mask.width, 1).round().astype(np.uint8)
	out = Image.fromarray(fill, "RGB").convert("RGBA")
	out.putalpha(mask)
	return out


def flood(mask, point):
	"""Split a mask at a point: what joins up with it, and the rest."""
	solid = mask.point(lambda v: 255 if v > 127 else 0)
	ImageDraw.floodfill(solid, point, 128)
	part = solid.point(lambda v: 255 if v == 128 else 0).filter(ImageFilter.MaxFilter(5))
	part, whole = np.asarray(part), np.asarray(mask)
	return (Image.fromarray(np.where(part > 0, whole, 0).astype(np.uint8)), Image.fromarray(np.where(part > 0, 0, whole).astype(np.uint8)))


def icon(sheet, box, paint):
	alpha = sheet.crop(box).getchannel("A").point(lambda v: 0 if v < 24 else v)
	alpha = alpha.crop(alpha.getbbox())
	layers = paint(alpha)
	scale = SHAPE * UP / max(alpha.size)
	size = round(alpha.width * scale), round(alpha.height * scale)
	art = Image.new("RGBA", alpha.size, (0, 0, 0, 0))
	for layer in layers:
		art.alpha_composite(layer)
	big = Image.new("RGBA", (CELL * UP, CELL * UP), (0, 0, 0, 0))
	big.paste(art.resize(size, Image.LANCZOS), ((big.width - size[0]) // 2, (big.height - size[1]) // 2))
	rim = big.getchannel("A").filter(ImageFilter.MaxFilter(2 * UP + 1)).filter(ImageFilter.GaussianBlur(UP / 2))
	out = Image.new("RGBA", big.size, (0, 0, 0, 0))
	out.putalpha(rim.point(lambda v: round(v * 0.7)))
	out.alpha_composite(big)
	return out.resize((CELL, CELL), Image.LANCZOS)


def paypal(alpha):
	front, back = flood(alpha, (round(alpha.width * 0.15), round(alpha.height * 0.8)))
	return gradient(back, PAYPAL_BACK), gradient(front, PAYPAL_FRONT)


def coffee(alpha):
	return (gradient(alpha, COFFEE),)


def kofi(alpha):
	# The heart is a hole in the cup, so it is filled from its middle.
	solid = alpha.point(lambda v: 255 if v > 127 else 0)
	ImageDraw.floodfill(solid, (round(alpha.width * 0.36), round(alpha.height * 0.5)), 128)
	heart = solid.point(lambda v: 255 if v == 128 else 0).filter(ImageFilter.MaxFilter(5))
	return gradient(heart, KOFI_HEART), gradient(alpha, KOFI_CUP)


def bleed(image):
	"""Carry the edge colours out into the clear pixels. Left black, they darken the
	outline when the game blends neighbouring pixels."""
	art = np.asarray(image).astype(float)
	color, known = art[..., :3].copy(), art[..., 3] > 0
	for _ in range(3):
		total, count = np.zeros(color.shape), np.zeros(known.shape)
		for y, x in ((0, 1), (0, -1), (1, 0), (-1, 0)):
			near = np.roll(known, (y, x), (0, 1))
			total += np.roll(color, (y, x), (0, 1)) * near[..., None]
			count += near
		grow = ~known & (count > 0)
		color[grow] = total[grow] / count[grow][:, None]
		known |= grow
	return Image.fromarray(np.dstack([color, art[..., 3]]).round().astype(np.uint8), "RGBA")


def main():
	sheet = Image.open(os.path.join(ART, "donate-icons.png")).convert("RGBA")
	out = Image.new("RGBA", (CELL * 4, CELL), (0, 0, 0, 0))
	for i, (box, paint) in enumerate([((90, 150, 370, 410), paypal), ((470, 150, 690, 415), coffee), ((780, 190, 1060, 385), kofi)]):
		out.paste(icon(sheet, box, paint), (i * CELL, 0))
	out.save(os.path.join(ROOT, "Media", "Textures", "DonateIcons.tga"), compression=None)

	hat = Image.open(os.path.join(ART, "santa-hat.png")).convert("RGBA").rotate(HAT_TURN, Image.BICUBIC, expand=True)
	hat = hat.crop(hat.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox())
	height = round(hat.height * 64 / hat.width)
	cell = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
	cell.paste(hat.resize((64, height), Image.LANCZOS), (0, 0))
	bleed(cell).save(os.path.join(ROOT, "Media", "Holiday", "SantaHat.tga"), compression=None)
	print("the hat is 64 x %d" % height)


if __name__ == "__main__":
	main()
