# Turn a PNG into a BLP the game reads: DXT1, no alpha, full mip chain.
# A 256-colour BLP, with or without mipmaps, showed as plain green in game on
# Forever 1.60.1 (2026-12-13), the same art as DXT1 showed fine.
# Usage: python Tools/png2blp.py input.png Media/Skins/DressingRoomHunter.blp
import sys, struct
import numpy as np
from PIL import Image

def to565(c):
    c = np.clip(np.rint(c), 0, 255).astype(np.uint32)
    return ((c[..., 0] >> 3) << 11) | ((c[..., 1] >> 2) << 5) | (c[..., 2] >> 3)

def from565(v):
    r = ((v >> 11) & 31) * 255 / 31
    g = ((v >> 5) & 63) * 255 / 63
    b = (v & 31) * 255 / 31
    return np.stack([r, g, b], -1)

def dxt1(img):
    a = np.asarray(img, dtype=np.float64)
    h, w, _ = a.shape
    pw, ph = max(4, w), max(4, h)
    if (pw, ph) != (w, h):
        a = np.asarray(img.resize((pw, ph), Image.Resampling.NEAREST), dtype=np.float64)
    blocks = a.reshape(ph // 4, 4, pw // 4, 4, 3).transpose(0, 2, 1, 3, 4).reshape(-1, 16, 3)
    lo, hi = blocks.min(1), blocks.max(1)
    inset = (hi - lo) / 16
    lo, hi = lo + inset, hi - inset
    c0, c1 = to565(hi), to565(lo)
    # c0 > c1 selects the four colour mode; swap where needed, equal blocks stay solid.
    swap = c0 < c1
    c0, c1 = np.where(swap, c1, c0), np.where(swap, c0, c1)
    p0, p1 = from565(c0), from565(c1)
    pal = np.stack([p0, p1, (2 * p0 + p1) / 3, (p0 + 2 * p1) / 3], 1)
    d = ((blocks[:, :, None, :] - pal[:, None, :, :]) ** 2).sum(-1)
    idx = d.argmin(-1).astype(np.uint32)
    idx = np.where((c0 == c1)[:, None], 0, idx)
    bits = (idx << (2 * np.arange(16, dtype=np.uint32))).sum(1).astype(np.uint32)
    out = np.zeros((len(blocks), 8), np.uint8)
    out[:, 0:2] = c0.astype('<u2').view(np.uint8).reshape(-1, 2)
    out[:, 2:4] = c1.astype('<u2').view(np.uint8).reshape(-1, 2)
    out[:, 4:8] = bits.astype('<u4').view(np.uint8).reshape(-1, 4)
    return out.tobytes()

src, dst = sys.argv[1], sys.argv[2]
base = Image.open(src).convert('RGB')
w, h = base.size
levels, lw, lh = [], w, h
while True:
    levels.append(dxt1(base if (lw, lh) == (w, h) else base.resize((lw, lh), Image.Resampling.LANCZOS)))
    if lw == 1 and lh == 1:
        break
    lw, lh = max(1, lw // 2), max(1, lh // 2)
levels = levels[:16]

# type 1, encoding 2 (DXT), alpha depth 0, alpha encoding 0 (DXT1), has mips.
header = b'BLP2' + struct.pack('<I', 1) + bytes([2, 0, 0, 1]) + struct.pack('<II', w, h)
offset = len(header) + 128 + 1024
offs, sizes = [], []
for data in levels:
    offs.append(offset); sizes.append(len(data)); offset += len(data)
offs += [0] * (16 - len(offs)); sizes += [0] * (16 - len(sizes))
with open(dst, 'wb') as f:
    f.write(header + struct.pack('<16I', *offs) + struct.pack('<16I', *sizes) + bytes(1024) + b''.join(levels))
print(dst, len(levels), 'levels', offset, 'bytes')
