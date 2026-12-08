#!/usr/bin/env python3
"""
Generates the DevPilot application icon set.

The mark is a stylised developer terminal prompt/heartbeat: a rounded
squircle with a gradient from violet to cyan, holding a ">" chevron and an
underscore cursor. It is rendered at high resolution with a 4x supersampled
anti-aliasing pass and assembled into a multi-resolution .ico file.

Requirements: Pillow (pip install pillow)
Usage:        python tools/generate_icons.py
"""
from __future__ import annotations

import os
from typing import List, Tuple

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_ICONS = os.path.join(ROOT, "assets", "icons")
OUT_ICO = os.path.join(ROOT, "windows", "runner", "resources", "app_icon.ico")

VIOLET = (124, 92, 255)
INDIGO = (92, 124, 255)
CYAN = (34, 211, 238)
DEEP = (12, 14, 22)


def _lerp(a: Tuple[int, int, int], b: Tuple[int, int, int], t: float) -> Tuple[int, int, int]:
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))  # type: ignore[return-value]


def _gradient(size: int, c0: Tuple[int, int, int], c1: Tuple[int, int, int], diagonal: bool = True) -> Image.Image:
    img = Image.new("RGB", (size, size))
    px = img.load()
    for y in range(size):
        for x in range(size):
            t = ((x + y) / (2.0 * (size - 1))) if diagonal else (y / (size - 1))
            px[x, y] = _lerp(c0, c1, t)
    return img


def _rounded_mask(size: int, radius_ratio: float) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(mask)
    r = int(size * radius_ratio)
    d.rounded_rectangle([0, 0, size - 1, size - 1], radius=r, fill=255)
    return mask


def build_icon(size: int = 1024, with_background: bool = True) -> Image.Image:
    s = size
    scale = 4  # supersampling factor
    S = s * scale

    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    if with_background:
        # Soft outer glow backdrop.
        glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        gd = ImageDraw.Draw(glow)
        pad = int(S * 0.045)
        gd.rounded_rectangle(
            [pad, pad, S - pad - 1, S - pad - 1],
            radius=int(S * 0.235),
            fill=(VIOLET[0], VIOLET[1], VIOLET[2], 40),
        )
        glow = glow.filter(__import__("PIL.ImageFilter", fromlist=["GaussianBlur"]).GaussianBlur(S * 0.02))
        canvas = Image.alpha_composite(canvas, glow)

        # Main squircle with a violet -> indigo -> cyan diagonal gradient.
        base = _gradient(S, VIOLET, CYAN).convert("RGBA")
        mask = _rounded_mask(S, 0.225)
        # Slight deepening at the bottom for depth.
        shade = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        sd = ImageDraw.Draw(shade)
        for i in range(0, S, 2):
            alpha = int(46 * (i / S) ** 2)
            sd.rectangle([0, i, S, i + 2], fill=(DEEP[0], DEEP[1], DEEP[2], alpha))
        squircle = Image.composite(base, Image.new("RGBA", (S, S), (0, 0, 0, 0)), mask)
        squircle = Image.alpha_composite(squircle, Image.composite(shade, Image.new("RGBA", (S, S), (0, 0, 0, 0)), mask))
        canvas = Image.alpha_composite(canvas, squircle)

    # Prompt chevron ">".
    d = ImageDraw.Draw(canvas)
    stroke = int(S * 0.085)
    x0, y0 = int(S * 0.30), int(S * 0.335)
    xm, ym = int(S * 0.47), int(S * 0.50)
    x1, y1 = int(S * 0.30), int(S * 0.665)
    white = (255, 255, 255, 255)
    d.line([(x0, y0), (xm, ym), (x1, y1)], fill=white, width=stroke, joint="curve")
    for (cx, cy) in ((x0, y0), (xm, ym), (x1, y1)):
        r = stroke // 2
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=white)

    # Underscore cursor.
    ux0, uy = int(S * 0.535), int(S * 0.665)
    ux1 = int(S * 0.715)
    d.line([(ux0, uy), (ux1, uy)], fill=white, width=stroke)
    r = stroke // 2
    d.ellipse([ux0 - r, uy - r, ux0 + r, uy + r], fill=white)
    d.ellipse([ux1 - r, uy - r, ux1 + r, uy + r], fill=white)

    # Accent dot (status indicator) in the upper-right.
    dot_r = int(S * 0.052)
    dcx, dcy = int(S * 0.735), int(S * 0.285)
    d.ellipse([dcx - dot_r, dcy - dot_r, dcx + dot_r, dcy + dot_r], fill=(255, 255, 255, 225))

    return canvas.resize((s, s), Image.LANCZOS)


def main() -> None:
    os.makedirs(OUT_ICONS, exist_ok=True)
    os.makedirs(os.path.dirname(OUT_ICO), exist_ok=True)

    master = build_icon(1024)
    master.save(os.path.join(OUT_ICONS, "app_icon.png"))

    # In-app logo (transparent background variant, useful inside the sidebar).
    master_transparent = build_icon(512, with_background=False)
    master_transparent.save(os.path.join(OUT_ICONS, "logo_mark.png"))

    # Small in-flight mark used by the window/splash.
    build_icon(256).save(os.path.join(OUT_ICONS, "app_icon_256.png"))
    build_icon(64).save(os.path.join(OUT_ICONS, "app_icon_64.png"))

    # Pillow derives every requested size from the base image, so the base must
    # be the largest frame; passing a small base silently produces a 16px-only
    # icon file, which looks broken in Explorer.
    sizes: List[int] = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    master.save(OUT_ICO, format="ICO", sizes=[(s, s) for s in sizes])
    print("Wrote", OUT_ICONS, "and", OUT_ICO)


if __name__ == "__main__":
    main()
