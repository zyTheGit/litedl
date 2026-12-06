"""LiteDL launcher icon generator.

Renders the master artwork (1024px) and exports the Android mipmap PNG set
(legacy square + round variants for API 24-25) and a preview board.

Run:  python tools/gen_app_icon.py
"""

from __future__ import annotations

import os
from PIL import Image, ImageDraw

OUT_RES = os.path.join("android", "app", "src", "main", "res")
PREVIEW = os.path.join("build", "icon_preview.png")

MASTER = 1024
SS = 4  # supersampling factor for anti-aliased edges

# Brand palette (mirrors AppColors.accent / dark canvas).
GRAD_TOP = (46, 108, 255)     # #2E6CFF
GRAD_BOTTOM = (13, 54, 184)   # #0D36B8
GLYPH = (255, 255, 255)


def _lerp(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))  # type: ignore[return-value]


def _diagonal_gradient(size: int) -> Image.Image:
    """Top-left -> bottom-right linear gradient."""
    img = Image.new("RGB", (size, size))
    px = img.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * (size - 1))
            px[x, y] = _lerp(GRAD_TOP, GRAD_BOTTOM, t)
    return img


def _glyph_paths(size: int) -> tuple[int, list[tuple[float, float, float, float, float]]]:
    """Glyph geometry in master pixels: (shaft width, [bar/line segments]).

    Layout inside a centred 512px box: download arrow (shaft + chevron) over a
    rounded baseline that reads as the 'landing tray'.
    """
    s = size / 1024.0
    stroke = 110 * s
    cx = 512 * s

    segments = [
        # shaft
        (cx, 222 * s, cx, 618 * s, stroke),
        # chevron left arm
        (cx, 630 * s, (512 - 156) * s, 474 * s, stroke),
        # chevron right arm
        (cx, 630 * s, (512 + 156) * s, 474 * s, stroke),
        # baseline tray
        ((512 - 206) * s, 798 * s, (512 + 206) * s, 798 * s, stroke),
    ]
    return int(round(stroke)), segments


def render_glyph_layer(size: int) -> Image.Image:
    """White glyph on transparent canvas."""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    stroke, segments = _glyph_paths(size)
    for x1, y1, x2, y2, w in segments:
        draw.line((x1, y1, x2, y2), fill=GLYPH + (255,), width=int(round(w)))
    # Round caps: ImageDraw.line has no cap style, so stamp circles at the ends.
    for x1, y1, x2, y2, w in segments:
        r = w / 2
        for cx, cy in ((x1, y1), (x2, y2)):
            draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=GLYPH + (255,))
    return layer


def render_icon(size: int, shape: str) -> Image.Image:
    """shape: 'squircle' (legacy) or 'circle' (round)."""
    big = size * SS
    bg = _diagonal_gradient(big).convert("RGBA")

    mask = Image.new("L", (big, big), 0)
    mdraw = ImageDraw.Draw(mask)
    if shape == "circle":
        mdraw.ellipse((0, 0, big - 1, big - 1), fill=255)
    else:
        mdraw.rounded_rectangle((0, 0, big - 1, big - 1), radius=int(big * 0.228), fill=255)

    bg.putalpha(mask)
    glyph = render_glyph_layer(big)
    out = Image.alpha_composite(bg, glyph)
    return out.resize((size, size), Image.LANCZOS)


def main() -> None:
    densities = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}

    os.makedirs(PREVIEW.rsplit("\\", 1)[0] or "build", exist_ok=True)

    for name, px in densities.items():
        folder = os.path.join(OUT_RES, f"mipmap-{name}")
        os.makedirs(folder, exist_ok=True)
        render_icon(px, "squircle").save(os.path.join(folder, "ic_launcher.png"), optimize=True)
        render_icon(px, "circle").save(os.path.join(folder, "ic_launcher_round.png"), optimize=True)

    # Preview board: 512 squircle, 192 squircle, 192 circle, 144 circle, 72, 48.
    board = Image.new("RGB", (1024, 512), (246, 247, 248))
    x = 24
    for size, shape in ((512, "squircle"), (192, "squircle"), (144, "circle"), (96, "circle"), (48, "squircle")):
        tile = render_icon(size, shape)
        board.paste(tile, (x, 24 + (512 - 48 - size) // 2), tile)
        x += size + 28
    board.save(PREVIEW)

    print("icons written; preview ->", PREVIEW)


if __name__ == "__main__":
    main()
