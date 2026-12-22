"""Writes Media/Textures/DispelWash.tga, the white fade behind the dispel
highlight. The client tints it by dispel school, which replaces any gradient set
from Lua, so the fade has to be in the file. Run from the addon folder."""

from PIL import Image

WIDTH, HEIGHT, STRONGEST = 8, 64, 0.65

image = Image.new("RGBA", (WIDTH, HEIGHT))
for y in range(HEIGHT):
    alpha = round(255 * STRONGEST * y / (HEIGHT - 1))
    for x in range(WIDTH):
        image.putpixel((x, y), (255, 255, 255, alpha))
image.save("Media/Textures/DispelWash.tga")
