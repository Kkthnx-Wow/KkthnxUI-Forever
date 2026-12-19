"""Build the three bar sparks, Media/Textures/Spark_Small, _Medium and _Large.tga.

Tools/art/spark-*.png are 1024 x 1024 with one upright spark in the middle and
a faint haze of alpha over the rest. Each is cut to its spark, the haze is taken
off, and the edges fade to nothing so the cut never shows on a bar. The glow is
thinned out and lightened, since the game adds it to the bar: at full strength
gold on a gold bar burns out to a flat lemon yellow. The game makes no mipmaps,
so every texture is close to the size it is drawn at.

K.SetSpark in Core/Media.lua picks one by the height of the bar.

    python Tools/sparks.py
"""

import os

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CENTER_X, CENTER_Y = 512, 530
CUT_H = 980
HAZE = 10  # alpha at or under this is background
SPARKS = {
	# name: (width of the cut, texture size, alpha where the glow ends and the core
	# starts). The small core is thinner than a texel, so it starts lower or it
	# comes out dim.
	"small": (208, (16, 32), 0.45),
	"medium": (256, (32, 32), 0.75),
	"large": (400, (32, 64), 0.8),
}
GLOW = 0.6  # strength of the glow
GLOW_WHITE = 0.2  # how far the gold goes toward white


def fade(length, edge):
	"""1 in the middle, easing to 0 over the last part of each end."""
	t = np.clip(np.minimum(np.arange(length) + 0.5, length - np.arange(length) - 0.5) / edge, 0, 1)
	return t * t * (3 - 2 * t)


def main():
	for name, (cut_w, size, start) in SPARKS.items():
		source = Image.open(os.path.join(ROOT, "Tools", "art", "spark-%s.png" % name)).convert("RGBA")
		left, top = CENTER_X - cut_w // 2, CENTER_Y - CUT_H // 2
		art = np.asarray(source.crop((left, top, left + cut_w, top + CUT_H))).astype(np.float32)
		alpha = np.clip((art[..., 3] - HAZE) / (255 - HAZE), 0, 1)
		core = np.clip((alpha - start) / (1 - start), 0, 1) ** 2
		alpha = core + (1 - core) * alpha * GLOW
		art[..., :3] += (255 - art[..., :3]) * GLOW_WHITE
		alpha *= fade(cut_w, cut_w * 0.45)[None, :] * fade(CUT_H, CUT_H * 0.06)[:, None]
		# Resized with the colour weighted by alpha, or the hidden grey bleeds in.
		planes = [art[..., i] / 255 * alpha for i in range(3)] + [alpha]
		r, g, b, a = (np.asarray(Image.fromarray(p).resize(size, Image.Resampling.BOX)) for p in planes)
		safe = np.maximum(a, 1e-4)
		out = np.stack([np.where(a > 1e-3, c / safe, 1) for c in (r, g, b)] + [a], axis=-1)
		sheet = Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")
		path = os.path.join(ROOT, "Media", "Textures", "Spark_%s.tga" % name.capitalize())
		sheet.save(path, compression=None)
		print("wrote", path)


if __name__ == "__main__":
	main()
