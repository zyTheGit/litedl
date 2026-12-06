"""LiteDL launcher icon generator (Concept A: Optical Viewfinder + Play/Download Fusion).

Maps the visible 72x72 crop ([18..90] of the 108x108 Adaptive Icon canvas) onto
each target icon size with 4x supersampling, exporting Android mipmap PNGs
(legacy square + round variants for API 24-25), mirrored assets/icons PNGs,
and build/icon_preview.png.

Run:  uv run --with pillow python tools/gen_app_icon.py
"""

from __future__ import annotations

import math
import os
from PIL import Image, ImageDraw

OUT_RES = os.path.join("android", "app", "src", "main", "res")
OUT_ASSETS = os.path.join("assets", "icons")
PREVIEW = os.path.join("build", "icon_preview.png")

SS = 4  # supersampling factor for anti-aliased edges

# Concept A palette
BG_TOP_LEFT = (23, 35, 54)      # #172336
BG_BOTTOM_RIGHT = (9, 13, 20)   # #090D14
GLOW_COLOR = (37, 99, 235)      # #2563EB (0.24 peak alpha)
BRACKET_COLOR = (76, 141, 255)  # #4C8DFF
WHITE = (255, 255, 255)
ARROW_COLOR = (21, 94, 239)     # #155EEF


def _vp_to_px(vx: float, vy: float, size: int) -> tuple[float, float]:
    """Map Adaptive Icon visible crop [18..90] -> [0..size]."""
    return ((vx - 18.0) / 72.0 * size, (vy - 18.0) / 72.0 * size)


def _vp_scale(v: float, size: int) -> float:
    return v / 72.0 * size


def _sample_quad(
    p0: tuple[float, float],
    p1: tuple[float, float],
    p2: tuple[float, float],
    steps: int = 16,
) -> list[tuple[float, float]]:
    pts: list[tuple[float, float]] = []
    for i in range(steps + 1):
        t = i / steps
        u = 1.0 - t
        x = u * u * p0[0] + 2 * u * t * p1[0] + t * t * p2[0]
        y = u * u * p0[1] + 2 * u * t * p1[1] + t * t * p2[1]
        pts.append((x, y))
    return pts


def _draw_round_polyline(
    draw: ImageDraw.ImageDraw,
    pts: list[tuple[float, float]],
    width: float,
    color: tuple[int, int, int, int],
) -> None:
    r = width / 2.0
    for i in range(len(pts) - 1):
        draw.line((pts[i], pts[i + 1]), fill=color, width=max(1, int(round(width))))
    for x, y in pts:
        draw.ellipse((x - r, y - r, x + r, y + r), fill=color)


def _render_background(big: int) -> Image.Image:
    """Deep optical diagonal gradient + radial cobalt ambient glow."""
    img = Image.new("RGBA", (big, big))
    px = img.load()
    cx, cy = _vp_to_px(54.0, 52.0, big)
    rad = _vp_scale(46.0, big)
    denom = 2.0 * (big - 1)

    for y in range(big):
        for x in range(big):
            t = (x + y) / denom
            r = BG_TOP_LEFT[0] + (BG_BOTTOM_RIGHT[0] - BG_TOP_LEFT[0]) * t
            g = BG_TOP_LEFT[1] + (BG_BOTTOM_RIGHT[1] - BG_TOP_LEFT[1]) * t
            b = BG_TOP_LEFT[2] + (BG_BOTTOM_RIGHT[2] - BG_TOP_LEFT[2]) * t

            dist = math.hypot(x - cx, y - cy)
            if dist < rad:
                alpha = 0.24 * (1.0 - dist / rad)
                r = r * (1.0 - alpha) + GLOW_COLOR[0] * alpha
                g = g * (1.0 - alpha) + GLOW_COLOR[1] * alpha
                b = b * (1.0 - alpha) + GLOW_COLOR[2] * alpha

            px[x, y] = (int(round(r)), int(round(g)), int(round(b)), 255)
    return img


def _render_foreground(big: int) -> Image.Image:
    """Optical viewfinder + rounded white Play triangle + cobalt download arrow."""
    layer = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)

    bracket_w = _vp_scale(4.4, big)
    brackets = [
        [(30, 41), (30, 35), (30, 30), (35, 30), (41, 30)],
        [(67, 30), (73, 30), (78, 30), (78, 35), (78, 41)],
        [(30, 67), (30, 73), (30, 78), (35, 78), (41, 78)],
        [(78, 67), (78, 73), (78, 78), (73, 78), (67, 78)],
    ]
    for p_start, q0, q1, q2, p_end in brackets:
        pts_vp = [p_start] + _sample_quad(q0, q1, q2, steps=12) + [p_end]
        pts_px = [_vp_to_px(x, y, big) for x, y in pts_vp]
        _draw_round_polyline(draw, pts_px, bracket_w, BRACKET_COLOR + (255,))

    # Bottom white landing tray
    tray_pts = [_vp_to_px(47.5, 78.0, big), _vp_to_px(60.5, 78.0, big)]
    _draw_round_polyline(draw, tray_pts, bracket_w, WHITE + (255,))

    # Rounded white Play triangle
    play_vp = (
        _sample_quad((40.5, 41.0), (40.5, 37.4), (43.7, 39.1), steps=16)
        + _sample_quad((67.2, 51.3), (70.4, 53.0), (67.2, 54.7), steps=16)
        + _sample_quad((43.7, 66.9), (40.5, 68.6), (40.5, 65.0), steps=16)
    )
    play_px = [_vp_to_px(x, y, big) for x, y in play_vp]
    draw.polygon(play_px, fill=WHITE + (255,))

    # Signal Cobalt download arrow inside the Play triangle
    arrow_w = _vp_scale(3.6, big)
    shaft = [_vp_to_px(50.2, 45.5, big), _vp_to_px(50.2, 58.0, big)]
    chevron = [
        _vp_to_px(45.6, 53.6, big),
        _vp_to_px(50.2, 58.3, big),
        _vp_to_px(54.8, 53.6, big),
    ]
    _draw_round_polyline(draw, shaft, arrow_w, ARROW_COLOR + (255,))
    _draw_round_polyline(draw, chevron, arrow_w, ARROW_COLOR + (255,))

    return layer


def render_icon(size: int, shape: str) -> Image.Image:
    """shape: 'squircle' (legacy) or 'circle' (round)."""
    big = size * SS
    bg = _render_background(big)

    mask = Image.new("L", (big, big), 0)
    mdraw = ImageDraw.Draw(mask)
    if shape == "circle":
        mdraw.ellipse((0, 0, big - 1, big - 1), fill=255)
    else:
        mdraw.rounded_rectangle(
            (0, 0, big - 1, big - 1),
            radius=int(big * 0.228),
            fill=255,
        )

    bg.putalpha(mask)
    fg = _render_foreground(big)
    out = Image.alpha_composite(bg, fg)
    return out.resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    densities = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    os.makedirs(os.path.dirname(PREVIEW), exist_ok=True)

    for name, px in densities.items():
        sq = render_icon(px, "squircle")
        rd = render_icon(px, "circle")
        for root in (OUT_RES, OUT_ASSETS):
            folder = os.path.join(root, f"mipmap-{name}")
            os.makedirs(folder, exist_ok=True)
            sq.save(os.path.join(folder, "ic_launcher.png"), optimize=True)
            rd.save(os.path.join(folder, "ic_launcher_round.png"), optimize=True)

    board = Image.new("RGB", (1024, 512), (244, 246, 248))
    x = 24
    for size, shape in (
        (512, "squircle"),
        (192, "squircle"),
        (144, "circle"),
        (96, "circle"),
        (48, "squircle"),
    ):
        tile = render_icon(size, shape)
        board.paste(tile, (x, 24 + (512 - 48 - size) // 2), tile)
        x += size + 28
    board.save(PREVIEW)
    print("icons written; preview ->", PREVIEW)


if __name__ == "__main__":
    main()
