"""The route picture for Discord: the activity's track in the main zone,
glowing in Heatline's colours on a dark ground, with the zone's name, a
scale bar and the logo. Drawn at 2x and scaled down for smooth lines."""
from __future__ import annotations

import io
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

from .activities import T

ASSETS = Path(__file__).resolve().parent.parent / "assets"
W, H = 1000, 560
S = 2  # supersampling

EMBER = [(0.00, (115, 13, 140)), (0.30, (242, 26, 38)), (0.60, (255, 115, 13)),
         (0.85, (255, 217, 64)), (1.00, (255, 255, 230))]
ACCENT = (255, 106, 43)
BG = (11, 13, 16)


def _font(name: str, size: int):
    try:
        return ImageFont.truetype(str(ASSETS / name), size * S)
    except OSError:
        return ImageFont.load_default()


def _heat(t: float):
    t = max(0.0, min(1.0, t))
    for (a, ca), (b, cb) in zip(EMBER, EMBER[1:]):
        if t <= b:
            f = (t - a) / (b - a)
            return tuple(int(ca[i] + (cb[i] - ca[i]) * f) for i in range(3))
    return EMBER[-1][1]


def main_zone(act: dict):
    zones = act.get("zones") or {}
    if zones:
        return max(zones.items(), key=lambda kv: (kv[1], -kv[0]))[0]
    segs = act.get("segs") or []
    return segs[0]["map"] if segs else None


def _nice_step(span_yards: float) -> float:
    for step in (10, 25, 50, 100, 250, 500, 1000, 2500, 5000):
        if span_yards / step <= 8:
            return step
    return 10000


def render_route(act: dict, lang: str | None = None) -> bytes | None:
    """PNG bytes, or None when the activity has no track in its main zone."""
    mapID = main_zone(act)
    if mapID is None:
        return None
    mw, mh = (act.get("sizes") or {}).get(mapID, (1500.0, 1000.0))
    lines = []
    for seg in act.get("segs") or []:
        if seg["map"] != mapID:
            continue
        p = seg["p"]
        lines.append([(p[i] * mw, p[i + 1] * mh) for i in range(0, len(p) - 1, 2)])
    lines = [ln for ln in lines if len(ln) >= 2]
    if not lines:
        return None

    # what part of the zone to show: the track plus a margin, at the picture's ratio
    xs = [x for ln in lines for x, _ in ln]
    ys = [y for ln in lines for _, y in ln]
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    span_x = max(max(xs) - min(xs), 1.0)
    span_y = max(max(ys) - min(ys), 1.0)
    margin_top, margin_side, margin_bottom = 90, 60, 80
    aw, ah = W - 2 * margin_side, H - margin_top - margin_bottom
    scale = min(aw / span_x, ah / span_y)
    scale = min(scale, aw / 150.0)          # short tracks: at least 150 yards across
    ox = W / 2 - cx * scale
    oy = margin_top + ah / 2 - cy * scale

    def P(x, y):
        return ((ox + x * scale) * S, (oy + y * scale) * S)

    img = Image.new("RGB", (W * S, H * S), BG)
    # a warm glow in the middle
    glow = Image.new("L", (W * S, H * S), 0)
    gd = ImageDraw.Draw(glow)
    gd.ellipse([W * S * 0.15, H * S * 0.05, W * S * 0.85, H * S * 1.1], fill=60)
    glow = glow.filter(ImageFilter.GaussianBlur(120 * S))
    img = Image.composite(Image.new("RGB", img.size, (46, 26, 16)), img, glow)

    d = ImageDraw.Draw(img, "RGBA")
    # grid in yards
    view_w = W / scale
    step = _nice_step(view_w)
    x0 = math.floor((-ox / scale) / step) * step
    while ox + x0 * scale < W:
        X = (ox + x0 * scale) * S
        d.line([(X, 0), (X, H * S)], fill=(255, 255, 255, 10), width=S)
        x0 += step
    y0 = math.floor((-oy / scale) / step) * step
    while oy + y0 * scale < H:
        Y = (oy + y0 * scale) * S
        d.line([(0, Y), (W * S, Y)], fill=(255, 255, 255, 10), width=S)
        y0 += step

    # the track: a wide blurred glow, then the line coloured from start to finish
    total = sum(math.dist(a, b) for ln in lines for a, b in zip(ln, ln[1:])) or 1.0
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    for ln in lines:
        ld.line([P(x, y) for x, y in ln], fill=ACCENT + (150,), width=16 * S, joint="curve")
    layer = layer.filter(ImageFilter.GaussianBlur(9 * S))
    img.paste(layer, (0, 0), layer)
    d = ImageDraw.Draw(img, "RGBA")
    done = 0.0
    for ln in lines:
        for a, b in zip(ln, ln[1:]):
            seg_len = math.dist(a, b)
            t = 0.35 + 0.65 * (done + seg_len / 2) / total
            d.line([P(*a), P(*b)], fill=_heat(t), width=5 * S)
            r = 2.5 * S
            bx, by = P(*b)
            d.ellipse([bx - r, by - r, bx + r, by + r], fill=_heat(t))
            done += seg_len

    def dot(pt, color):
        x, y = P(*pt)
        r = 9 * S
        d.ellipse([x - r - 2 * S, y - r - 2 * S, x + r + 2 * S, y + r + 2 * S], fill=(10, 10, 12))
        d.ellipse([x - r, y - r, x + r, y + r], fill=color)
    dot(lines[0][0], (77, 255, 102))
    dot(lines[-1][-1], (255, 51, 51))

    # zone name, other zones
    big = _font("space-grotesk-latin-700-normal.woff", 30)
    small = _font("inter-latin-400-normal.woff", 15)
    label = _font("inter-latin-600-normal.woff", 14)
    zname = (act.get("names") or {}).get(mapID) or T("unknown_zone", lang)
    d.text((32 * S, 26 * S), zname, font=big, fill=(243, 217, 168))
    others = [m for m in (act.get("zones") or {}) if m != mapID]
    if others:
        names = [(act.get("names") or {}).get(m) for m in sorted(others, key=lambda m: -act["zones"][m])]
        names = [n for n in names if n][:3]
        text = ", ".join(names) if names else T("more_zones", lang).format(n=len(others))
        d.text((34 * S, 66 * S), "+ " + text if names else text, font=small, fill=(150, 156, 166))

    # scale bar
    meters = 10
    for m in (10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000):
        if m / 0.9144 * scale <= 220:
            meters = m
    yards_bar = meters / 0.9144
    bar_text = f"{meters // 1000} km" if meters >= 1000 else f"{meters} m"
    bx, by = 32 * S, (H - 34) * S
    bl = yards_bar * scale * S
    d.line([(bx, by), (bx + bl, by)], fill=(220, 223, 228, 220), width=2 * S)
    for x in (bx, bx + bl):
        d.line([(x, by - 6 * S), (x, by + 1 * S)], fill=(220, 223, 228, 220), width=2 * S)
    d.text((bx + bl + 10 * S, by - 11 * S), bar_text, font=label, fill=(200, 204, 210))

    # logo
    try:
        logo = Image.open(ASSETS / "logo.png").convert("RGBA").resize((30 * S, 30 * S), Image.LANCZOS)
        lx, ly = (W - 140) * S, (H - 48) * S
        img.paste(logo, (lx, ly), logo)
        d.text((lx + 38 * S, ly + 3 * S), "Heatline", font=_font("space-grotesk-latin-700-normal.woff", 18),
               fill=(238, 240, 244))
    except OSError:
        pass

    img = img.resize((W, H), Image.LANCZOS)
    out = io.BytesIO()
    img.save(out, "PNG", optimize=True)
    return out.getvalue()
