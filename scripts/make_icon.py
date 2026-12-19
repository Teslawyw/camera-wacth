#!/usr/bin/env python3
"""Generate the Camera Wacth icon + .icns with Pillow (no network needed)."""
from __future__ import annotations

import os
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Resources"
RESOURCES.mkdir(parents=True, exist_ok=True)


def create_icon() -> Path:
    size = 1024
    image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)

    # Main rounded square, near-black warm graphite.
    margin = 54
    rect = (margin, margin, size - margin, size - margin)
    radius = 226
    for y in range(margin, size - margin):
        t = (y - margin) / (size - 2 * margin)
        r = int(36 * (1 - t) + 15 * t)
        g = int(38 * (1 - t) + 18 * t)
        b = int(33 * (1 - t) + 16 * t)
        draw.line([(margin, y), (size - margin, y)], fill=(r, g, b, 255), width=1)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(rect, radius=radius, fill=255)
    image.putalpha(mask)

    overlay = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)

    # Soft amber glow behind the lens ring.
    glow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((222, 222, 802, 802), fill=(245, 189, 89, 36))
    glow = glow.filter(ImageFilter.GaussianBlur(80))
    image = Image.alpha_composite(image, Image.composite(glow, Image.new("RGBA", (size, size), (0, 0, 0, 0)), mask))

    center = size // 2
    # Outer and inner rings.
    od.ellipse((center - 300, center - 300, center + 300, center + 300), outline=(245, 189, 89, 255), width=44)
    od.ellipse((center - 368, center - 368, center + 368, center + 368), outline=(245, 189, 89, 71), width=10)
    od.ellipse((center - 208, center - 208, center + 208, center + 208), outline=(245, 189, 89, 132), width=12)
    od.ellipse((center - 86, center - 86, center + 86, center + 86), fill=(245, 189, 89, 255))

    # The red record dot with a dark rim.
    dot_center = (center + 236, center - 238)
    dot_radius = 72
    od.ellipse(
        (dot_center[0] - dot_radius - 24, dot_center[1] - dot_radius - 24,
         dot_center[0] + dot_radius + 24, dot_center[1] + dot_radius + 24),
        fill=(11, 13, 12, 255),
    )
    od.ellipse(
        (dot_center[0] - dot_radius, dot_center[1] - dot_radius,
         dot_center[0] + dot_radius, dot_center[1] + dot_radius),
        fill=(255, 124, 115, 255),
    )
    od.ellipse(
        (dot_center[0] - dot_radius + 19, dot_center[1] - dot_radius + 16,
         dot_center[0] - dot_radius + 51, dot_center[1] - dot_radius + 48),
        fill=(255, 204, 193, 165),
    )

    # A small tick mark to echo the monitor/telemetry instruments.
    for i, height in enumerate([30, 58, 96, 62, 38, 54, 26]):
        x = 292 + i * 20
        od.rounded_rectangle((x, 764 - height, x + 8, 764), radius=4, fill=(245, 189, 89, 110))

    image = Image.alpha_composite(image, overlay)
    inner_border = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ib = ImageDraw.Draw(inner_border)
    ib.rounded_rectangle((margin + 2, margin + 2, size - margin - 2, size - margin - 2), radius=radius - 2, outline=(255, 255, 255, 34), width=4)
    image = Image.alpha_composite(image, inner_border)
    image.putalpha(mask)

    out = RESOURCES / "AppIcon-1024.png"
    image.save(out)
    return out


def build_icns(png: Path) -> Path:
    sizes = [16, 32, 128, 256, 512]
    with tempfile.TemporaryDirectory(prefix="camerawacth-icon-") as tmp:
        iconset = Path(tmp) / "AppIcon.iconset"
        iconset.mkdir()
        base = Image.open(png).convert("RGBA")
        for s in sizes:
            base.resize((s, s), Image.Resampling.LANCZOS).save(iconset / f"icon_{s}x{s}.png")
            base.resize((s * 2, s * 2), Image.Resampling.LANCZOS).save(iconset / f"icon_{s}x{s}@2x.png")
        out = RESOURCES / "AppIcon.icns"
        subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(out)], check=True)
        return out


if __name__ == "__main__":
    icon = create_icon()
    icns = build_icns(icon)
    print(f"icon: {icon}\nicns: {icns}")
