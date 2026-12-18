# Build the class backgrounds for the character and inspect windows.
# Takes <Class>Background.png or <Class>.png from a folder, fits each painting to
# the window, brings the set closer together in brightness and writes
# Media/Skins/Class<Class>.blp at 512. The paintings themselves are not changed.
# Usage: python Tools/class-backgrounds.py <folder with the paintings>
import os, subprocess, sys, tempfile
import numpy as np
from PIL import Image, ImageFilter

CLASSES = ['Druid', 'Hunter', 'Mage', 'Paladin', 'Priest', 'Rogue', 'Shaman', 'Warlock', 'Warrior']
TARGET = 58  # mean brightness, 0 to 255
PULL = 0.7   # how far each painting moves to it, so a dark cellar stays darker than a chapel

# Shares of the painting's width. The gear slots cover the outer SLOTS on each
# side, so what is painted there moves in by SHIFT, taken up before CALM_MIDDLE,
# where nothing moves and the character stands.
SLOTS = 0.103
SHIFT = 0.035
CALM_MIDDLE = 0.36
FOCUS = 0.0014
CONTRAST, COLOUR, VIGNETTE = 0.72, 0.78, 0.5
# The window is dark brown and grey with gold trim, so every painting is pulled
# this far to those colours, and keeps the rest of its own.
TINT = 0.45
TINT_LIGHT = [0, 22, 48, 90, 160, 255]
TINT_COLOURS = [[0, 0, 0], [31, 21, 13], [62, 46, 31], [118, 87, 54], [205, 157, 92], [255, 255, 235]]
# Brightness around the body, the same for every class: between dark and medium
# armour, so neither melts into it.
BODY_LIGHT = 62
FLOOR_LIGHT = 8
KNEE, GLARE = 140, 0.78  # light above KNEE behind the head keeps this share

def brightness(a):
    return float((a @ [0.2126, 0.7152, 0.0722]).mean())

# A gamma curve keeps black and white where they are, so nothing clips.
def even(a):
    start = brightness(a)
    goal = start + (TARGET - start) * PULL
    low, high = 0.4, 2.5
    for _ in range(30):
        gamma = (low + high) / 2
        if brightness(255 * (a / 255) ** gamma) > goal:
            low = gamma
        else:
            high = gamma
    return 255 * (a / 255) ** gamma, start, gamma

def ramp(x, start, end):
    t = np.clip((x - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)

def move_in(a):
    w = a.shape[1]
    x = (np.arange(w) + 0.5) / w
    side = np.minimum(x, 1 - x)
    from_side = np.interp(side, [0, SLOTS, CALM_MIDDLE, 0.5], [0, SLOTS - SHIFT, CALM_MIDDLE, 0.5])
    # Rounds the corners of the mapping, so the squeeze has no visible start.
    k = np.hanning(int(w * 0.08) | 1)
    k /= k.sum()
    pad = len(k) // 2
    moved = np.convolve(np.pad(from_side - side, pad, mode='edge'), k, mode='valid')
    moved *= ramp(side, 0, 0.03)
    source = np.where(x < 0.5, x + moved, x - moved) * w - 0.5
    source = np.clip(source, 0, w - 1.001)
    left = source.astype(int)
    part = (source - left)[None, :, None]
    return a[:, left] * (1 - part) + a[:, left + 1] * part

# Behind the slot columns: less detail, less colour, no bright spots.
def calm_sides(a):
    h, w, _ = a.shape
    x = (np.arange(w) + 0.5) / w
    amount = (1 - ramp(np.minimum(x, 1 - x), SLOTS * 0.75, SLOTS * 1.35))[None, :, None]
    soft = Image.fromarray(np.rint(a).clip(0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(w * 0.007))
    soft = np.asarray(soft, dtype=np.float64)
    grey = (soft @ [0.2126, 0.7152, 0.0722])[..., None]
    soft = grey + (soft - grey) * 0.75
    soft *= np.where(grey > 60, (60 + (grey - 60) * 0.4) / np.maximum(grey, 1), 1)
    return a + (soft - a) * amount * 0.8

# Behind the head: a moon or a lit window there pulls the eye off the character.
def calm_glare(a):
    h, w, _ = a.shape
    x = ((np.arange(w) + 0.5) / w - 0.5) / 0.26
    y = ((np.arange(h) + 0.5) / h - 0.2) / 0.34
    amount = (1 - ramp(np.sqrt(x[None] ** 2 + y[:, None] ** 2), 0.6, 1))[..., None]
    light = (a @ [0.2126, 0.7152, 0.0722])[..., None]
    held = np.where(light > KNEE, (KNEE + (light - KNEE) * GLARE) / np.maximum(light, 1), 1)
    return a * (1 + (held - 1) * amount)

# The scenery is a backdrop, so it steps back: softer focus, less colour, less
# contrast, darker away from the character. The light that is left sits behind the
# body and on the floor under it.
def step_back(a):
    h, w, _ = a.shape
    x = (np.arange(w) + 0.5) / w - 0.5
    y = (np.arange(h) + 0.5) / h
    x, y = x[None], y[:, None]
    image = Image.fromarray(np.rint(a).clip(0, 255).astype(np.uint8))
    soft = np.asarray(image.filter(ImageFilter.GaussianBlur(w * FOCUS)), dtype=np.float64)
    broad = np.asarray(image.filter(ImageFilter.GaussianBlur(w * 0.05)), dtype=np.float64)
    body = np.exp(-((x / 0.26) ** 2 + ((y - 0.53) / 0.4) ** 2) ** 1.5)[..., None]
    floor = np.exp(-((x / 0.3) ** 2 + ((y - 0.84) / 0.1) ** 2))[..., None]
    # Contrast is taken out against the light around each spot, most behind the body.
    a = broad + (soft - broad) * (CONTRAST - 0.2 * body)
    grey = (a @ [0.2126, 0.7152, 0.0722])[..., None]
    a = grey + (a - grey) * COLOUR
    far = ramp(np.sqrt((x / 0.62) ** 2 + ((y - 0.52) / 0.7) ** 2), 0.3, 1)[..., None]
    a = a * (1 - VIGNETTE * far)
    light = broad @ [0.2126, 0.7152, 0.0722]
    a = a * (1 + 0.85 * body * (BODY_LIGHT / np.maximum(light, 20)[..., None] - 1))
    return a * (1 + FLOOR_LIGHT / np.maximum(light, 20)[..., None] * floor)

def tint(a):
    light = a @ [0.2126, 0.7152, 0.0722]
    tone = np.stack([np.interp(light, TINT_LIGHT, channel) for channel in zip(*TINT_COLOURS)], -1)
    tone *= (light / np.maximum(tone @ [0.2126, 0.7152, 0.0722], 1))[..., None]
    return a + (tone - a) * TINT

def fit(image):
    a = np.asarray(image, dtype=np.float64)
    a, start, gamma = even(calm_glare(calm_sides(move_in(a))))
    image = Image.fromarray(np.rint(tint(step_back(a))).clip(0, 255).astype(np.uint8))
    return image.resize((512, 512), Image.Resampling.LANCZOS), start, gamma

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
folder = sys.argv[1]
sources = {}
for name in CLASSES:
    found = [p for p in (os.path.join(folder, name + end) for end in ('Background.png', '.png')) if os.path.isfile(p)]
    if not found:
        sys.exit('no painting for ' + name + ' in ' + folder)
    sources[name] = found[0]

with tempfile.TemporaryDirectory() as tmp:
    for name, path in sources.items():
        small, start, gamma = fit(Image.open(path).convert('RGB'))
        png = os.path.join(tmp, name + '.png')
        small.save(png)
        out = os.path.join(root, 'Media', 'Skins', 'Class' + name + '.blp')
        subprocess.run([sys.executable, os.path.join(root, 'Tools', 'png2blp.py'), png, out], check=True, stdout=subprocess.DEVNULL)
        print('%-8s brightness %.0f to %.0f, gamma %.2f' % (name, start, brightness(np.asarray(small, dtype=np.float64)), gamma))
