"""Draws Heatline's textures: media/Dot.tga (a soft white dot the heatmap
tints), media/Logo.tga (64 x 64) and media/icon-400.png (CurseForge).
    python3 tools/make_media.py
"""
import math
from PIL import Image, ImageDraw, ImageFilter

# A soft dot: white, alpha falling off like a gaussian
S = 64
dot = Image.new("RGBA", (S, S), (255, 255, 255, 0))
px = dot.load()
for y in range(S):
    for x in range(S):
        d = math.hypot(x + 0.5 - S / 2, y + 0.5 - S / 2) / (S / 2)
        a = math.exp(-(d * d) * 4.0) if d < 1 else 0
        a = max(0.0, a - 0.02) / 0.98
        px[x, y] = (255, 255, 255, int(round(a * 255)))
dot.save("media/Dot.tga")

STOPS = [(0.0, (115, 13, 140)), (0.3, (242, 26, 38)), (0.6, (255, 115, 13)),
         (0.85, (255, 217, 64)), (1.0, (255, 255, 230))]

def heat(t):
    for (a, ca), (b, cb) in zip(STOPS, STOPS[1:]):
        if t <= b:
            f = (t - a) / (b - a)
            return tuple(int(ca[i] + (cb[i] - ca[i]) * f) for i in range(3))
    return STOPS[-1][1]

def logo(size):
    k = 8  # draw big, shrink for smooth edges
    W = size * k
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, W - 1, W - 1], radius=W * 0.2, fill=(13, 14, 17, 255))
    # a winding trail, cold at the start, hot at the end
    pts = []
    n = 200
    for i in range(n + 1):
        t = i / n
        x = 0.16 + 0.68 * t
        y = 0.72 - 0.42 * t + 0.13 * math.sin(t * math.pi * 2.6)
        pts.append((x * W, y * W, t))
    glow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    g = ImageDraw.Draw(glow)
    for x, y, t in pts:
        r = W * (0.05 + 0.05 * t)
        c = heat(0.25 + 0.75 * t)
        g.ellipse([x - r, y - r, x + r, y + r], fill=c + (110,))
    glow = glow.filter(ImageFilter.GaussianBlur(W * 0.04))
    img.alpha_composite(glow)
    line = ImageDraw.Draw(img)
    for (x1, y1, t), (x2, y2, _) in zip(pts, pts[1:]):
        line.line([x1, y1, x2, y2], fill=heat(0.3 + 0.7 * t) + (255,), width=int(W * 0.045))
    x, y, _ = pts[-1]
    r = W * 0.07
    line.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 235, 255))
    # keep the rounded corners clean
    mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, W - 1, W - 1], radius=W * 0.2, fill=255)
    img.putalpha(Image.composite(img.getchannel("A"), mask, mask))
    return img.resize((size, size), Image.LANCZOS)

logo(64).save("media/Logo.tga")
logo(400).save("media/icon-400.png")
print("ok")
