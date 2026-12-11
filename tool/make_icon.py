#!/usr/bin/env python3
"""Draws the Easy CHD app icon and saves it as PNG and ICO files.

Only the Python standard library is used (no Pillow), and the drawing is
deterministic: every run produces the same pixels.

Usage, from the repository root:

    python3 -I tool/make_icon.py [OUTPUT_FOLDER]     (default: assets/icon)

It writes:

    easy_chd.png       512 x 512, for the README and web pages
    easy_chd_256.png   256 x 256, for the Linux AppImage and desktop menus
    app_icon.ico       16, 24, 32, 48, 64, 128 and 256 px, for the Windows .exe
                       (tool/setup_platforms.sh copies it into windows/)

The design: a dark rounded square holding a teal disc (outer ring, a lighter
hub and a centre hole) with two chevrons pointing at it, a hint of
"squeezing it smaller". At 32 px and below only a bigger disc with its hole
is drawn, so the tiny icons stay clean.

Edges are smoothed by supersampling: each pixel is the average of
SS x SS sample points.
"""

import struct
import sys
import zlib
from pathlib import Path

SS = 4  # samples per pixel along each axis (4 x 4 = 16 per pixel)

# Colours (red, green, blue).
BG_TOP = (0x2B, 0x34, 0x45)     # background gradient, top...
BG_BOTTOM = (0x15, 0x1A, 0x23)  # ...and bottom
TEAL = (0x26, 0xC6, 0xB9)       # the disc
SHINE = (0x4A, 0xD4, 0xC8)      # the disc's light reflection (big icons only)
HUB = (0x9C, 0xEB, 0xE2)        # the clear ring around the centre hole
CHEVRON = (0xE6, 0xF4, 0xF2)    # the two arrows

# Sizes, as fractions of the icon's width. Going out from the centre the disc
# is: hole (background shows through), hub, a thin gap, then the teal ring.
LARGE = dict(inset=0.035, corner=0.20, hole=0.065, hub=0.105, gap=0.120,
             disc=0.270, details=True)
# At 32 px and below: a bigger disc, no hub, no shine and no chevrons.
SMALL = dict(inset=0.000, corner=0.20, hole=0.110, hub=0.110, gap=0.110,
             disc=0.420, details=False)


def in_rounded_square(x, y, inset, radius):
    """Is (x, y) inside the square [inset, 1 - inset] with rounded corners?"""
    # Fold the point into one quadrant, measured from the corner circle's centre.
    qx = abs(x - 0.5) - (0.5 - inset - radius)
    qy = abs(y - 0.5) - (0.5 - inset - radius)
    if qx <= 0 or qy <= 0:
        return max(qx, qy) <= radius  # along a straight edge
    return qx * qx + qy * qy <= radius * radius  # in a rounded corner


def near_segment(x, y, ax, ay, bx, by, half_width):
    """Is (x, y) within half_width of the line segment from a to b?"""
    dx, dy = bx - ax, by - ay
    t = ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)
    t = max(0.0, min(1.0, t))
    ex, ey = ax + t * dx - x, ay + t * dy - y
    return ex * ex + ey * ey <= half_width * half_width


def in_chevrons(x, y):
    """The two arrows: ">" left of the disc and "<" right of it."""
    if x > 0.5:
        x = 1.0 - x  # the right arrow is the left one mirrored
    w = 0.024  # half of the stroke width
    return (near_segment(x, y, 0.100, 0.420, 0.160, 0.500, w)
            or near_segment(x, y, 0.160, 0.500, 0.100, 0.580, w))


def sample(x, y, shape):
    """The colour at point (x, y) (0..1, y pointing down), or None if empty."""
    if not in_rounded_square(x, y, shape["inset"], shape["corner"]):
        return None  # transparent outside the rounded square

    dx, dy = x - 0.5, y - 0.5
    r = (dx * dx + dy * dy) ** 0.5  # distance from the centre
    if shape["hole"] < r <= shape["hub"]:
        return HUB
    if shape["gap"] < r <= shape["disc"]:
        # Two opposite light wedges along the top-left/bottom-right diagonal.
        if shape["details"] and abs(dx - dy) < 0.3 * r:
            return SHINE
        return TEAL
    if shape["details"] and in_chevrons(x, y):
        return CHEVRON

    # Background: a vertical gradient from BG_TOP to BG_BOTTOM.
    return tuple(top + (bottom - top) * y for top, bottom in zip(BG_TOP, BG_BOTTOM))


def render(size):
    """Draws the icon at size x size pixels and returns its RGBA bytes."""
    shape = SMALL if size <= 32 else LARGE
    samples = SS * SS
    pixels = bytearray()
    for py in range(size):
        for px in range(size):
            red = green = blue = covered = 0
            for sy in range(SS):
                y = (py + (sy + 0.5) / SS) / size
                for sx in range(SS):
                    colour = sample((px + (sx + 0.5) / SS) / size, y, shape)
                    if colour is not None:
                        red += colour[0]
                        green += colour[1]
                        blue += colour[2]
                        covered += 1
            if covered == 0:
                pixels += b"\0\0\0\0"
            else:
                # Average colour of the covered samples; alpha = how many were covered.
                pixels += bytes((round(red / covered), round(green / covered),
                                 round(blue / covered), round(255 * covered / samples)))
    return bytes(pixels)


def png(size, rgba):
    """Wraps RGBA bytes in a minimal PNG file (no metadata, so it's reproducible)."""
    def chunk(kind, data):
        crc = zlib.crc32(kind + data)
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", crc)

    stride = size * 4
    # Every row starts with filter type 0 ("None").
    raw = b"".join(b"\0" + rgba[row * stride:(row + 1) * stride] for row in range(size))
    header = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)  # 8-bit RGBA
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def ico(images):
    """Builds a .ico file from (size, png_bytes) pairs (PNG entries, Vista+)."""
    out = struct.pack("<HHH", 0, 1, len(images))  # ICONDIR: reserved, type 1 = icon, count
    offset = 6 + 16 * len(images)                  # image data starts after the entries
    for size, data in images:
        # ICONDIRENTRY: width, height (0 means 256), colours, reserved,
        # colour planes, bits per pixel, data size, data offset.
        out += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32,
                           len(data), offset)
        offset += len(data)
    return out + b"".join(data for _, data in images)


def main():
    root = Path(__file__).resolve().parent.parent
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "assets" / "icon"
    folder.mkdir(parents=True, exist_ok=True)

    pngs = {size: png(size, render(size)) for size in (16, 24, 32, 48, 64, 128, 256, 512)}
    outputs = {
        "easy_chd.png": pngs[512],
        "easy_chd_256.png": pngs[256],
        "app_icon.ico": ico([(s, pngs[s]) for s in (16, 24, 32, 48, 64, 128, 256)]),
    }
    for name, data in outputs.items():
        (folder / name).write_bytes(data)
        print(f"wrote {folder / name} ({len(data)} bytes)")


if __name__ == "__main__":
    main()
