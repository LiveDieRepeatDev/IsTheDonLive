#!/usr/bin/env python3
"""Build offline and live bar icons from a Twitch profile PNG.

Uses only the Python standard library. Reads a PNG, writes:
  - a grayed-out circular avatar (offline)
  - a color circular avatar with a Twitch-style LIVE banner (live)
"""

from __future__ import annotations

import argparse
import struct
import sys
import zlib
from pathlib import Path

PNG_SIG = b"\x89PNG\r\n\x1a\n"
LIVE_RED = (233, 25, 22, 255)
LIVE_WHITE = (255, 255, 255, 255)

# 5x7 glyphs for the LIVE banner.
GLYPHS = {
    "L": [
        "10000",
        "10000",
        "10000",
        "10000",
        "10000",
        "10000",
        "11111",
    ],
    "I": [
        "11111",
        "00100",
        "00100",
        "00100",
        "00100",
        "00100",
        "11111",
    ],
    "V": [
        "10001",
        "10001",
        "10001",
        "10001",
        "01010",
        "01010",
        "00100",
    ],
    "E": [
        "11111",
        "10000",
        "10000",
        "11110",
        "10000",
        "10000",
        "11111",
    ],
}


class Image:
    def __init__(self, width: int, height: int, pixels: list[tuple[int, int, int, int]]):
        self.width = width
        self.height = height
        self.pixels = pixels

    def get(self, x: int, y: int) -> tuple[int, int, int, int]:
        return self.pixels[y * self.width + x]

    def set(self, x: int, y: int, color: tuple[int, int, int, int]) -> None:
        self.pixels[y * self.width + x] = color


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def decode_png(data: bytes) -> Image:
    if data[:8] != PNG_SIG:
        raise ValueError("not a PNG")
    pos = 8
    width = height = bit_depth = color_type = interlace = None
    palette: list[tuple[int, int, int]] = []
    transparency: bytes | None = None
    idat = bytearray()
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos : pos + 4])[0]
        ctype = data[pos + 4 : pos + 8]
        chunk = data[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            width, height, bit_depth, color_type, _comp, _filt, interlace = struct.unpack(
                ">IIBBBBB", chunk
            )
        elif ctype == b"PLTE":
            palette = [tuple(chunk[i : i + 3]) for i in range(0, len(chunk), 3)]  # type: ignore[misc]
        elif ctype == b"tRNS":
            transparency = chunk
        elif ctype == b"IDAT":
            idat.extend(chunk)
        elif ctype == b"IEND":
            break
    if width is None or height is None or bit_depth is None or color_type is None:
        raise ValueError("PNG missing IHDR")
    if bit_depth != 8:
        raise ValueError(f"unsupported bit depth {bit_depth}")
    if interlace:
        raise ValueError("interlaced PNG is not supported")

    raw = zlib.decompress(bytes(idat))
    if color_type == 0:
        bpp = 1
    elif color_type == 2:
        bpp = 3
    elif color_type == 3:
        bpp = 1
    elif color_type == 4:
        bpp = 2
    elif color_type == 6:
        bpp = 4
    else:
        raise ValueError(f"unsupported color type {color_type}")

    stride = width * bpp
    expected = (stride + 1) * height
    if len(raw) < expected:
        raise ValueError("truncated PNG image data")

    rows: list[bytearray] = []
    prev = bytearray(stride)
    offset = 0
    for _ in range(height):
        filter_type = raw[offset]
        scan = bytearray(raw[offset + 1 : offset + 1 + stride])
        offset += 1 + stride
        if filter_type == 1:
            for i in range(stride):
                left = scan[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + left) & 255
        elif filter_type == 2:
            for i in range(stride):
                scan[i] = (scan[i] + prev[i]) & 255
        elif filter_type == 3:
            for i in range(stride):
                left = scan[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + ((left + prev[i]) // 2)) & 255
        elif filter_type == 4:
            for i in range(stride):
                left = scan[i - bpp] if i >= bpp else 0
                up = prev[i]
                ul = prev[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + _paeth(left, up, ul)) & 255
        elif filter_type != 0:
            raise ValueError(f"unsupported PNG filter {filter_type}")
        rows.append(scan)
        prev = scan

    pixels: list[tuple[int, int, int, int]] = []
    for y in range(height):
        row = rows[y]
        for x in range(width):
            i = x * bpp
            if color_type == 0:
                g = row[i]
                pixels.append((g, g, g, 255))
            elif color_type == 2:
                pixels.append((row[i], row[i + 1], row[i + 2], 255))
            elif color_type == 3:
                idx = row[i]
                r, g, b = palette[idx]
                a = 255
                if transparency is not None and idx < len(transparency):
                    a = transparency[idx]
                pixels.append((r, g, b, a))
            elif color_type == 4:
                g = row[i]
                pixels.append((g, g, g, row[i + 1]))
            else:
                pixels.append((row[i], row[i + 1], row[i + 2], row[i + 3]))
    return Image(width, height, pixels)


def encode_png(image: Image) -> bytes:
    raw = bytearray()
    for y in range(image.height):
        raw.append(0)
        for x in range(image.width):
            raw.extend(image.get(x, y))
    compressed = zlib.compress(bytes(raw), 9)

    def chunk(tag: bytes, payload: bytes) -> bytes:
        crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", image.width, image.height, 8, 6, 0, 0, 0)
    return PNG_SIG + chunk(b"IHDR", ihdr) + chunk(b"IDAT", compressed) + chunk(b"IEND", b"")


def resize(image: Image, size: int) -> Image:
    out = Image(size, size, [(0, 0, 0, 0)] * (size * size))
    if image.width == size and image.height == size:
        out.pixels = list(image.pixels)
        return out
    for y in range(size):
        src_y = (y + 0.5) * image.height / size - 0.5
        y0 = max(0, min(image.height - 1, int(src_y)))
        y1 = max(0, min(image.height - 1, y0 + 1))
        fy = src_y - y0
        if fy < 0:
            fy = 0.0
        for x in range(size):
            src_x = (x + 0.5) * image.width / size - 0.5
            x0 = max(0, min(image.width - 1, int(src_x)))
            x1 = max(0, min(image.width - 1, x0 + 1))
            fx = src_x - x0
            if fx < 0:
                fx = 0.0
            c00 = image.get(x0, y0)
            c10 = image.get(x1, y0)
            c01 = image.get(x0, y1)
            c11 = image.get(x1, y1)
            mixed = []
            for i in range(4):
                top = c00[i] * (1 - fx) + c10[i] * fx
                bot = c01[i] * (1 - fx) + c11[i] * fx
                mixed.append(int(round(top * (1 - fy) + bot * fy)))
            out.set(x, y, (mixed[0], mixed[1], mixed[2], mixed[3]))
    return out


def apply_circle(image: Image) -> Image:
    cx = (image.width - 1) / 2.0
    cy = (image.height - 1) / 2.0
    radius = min(image.width, image.height) / 2.0 - 0.5
    out = Image(image.width, image.height, list(image.pixels))
    for y in range(image.height):
        for x in range(image.width):
            dx = x - cx
            dy = y - cy
            dist = (dx * dx + dy * dy) ** 0.5
            r, g, b, a = out.get(x, y)
            if dist >= radius + 0.6:
                out.set(x, y, (r, g, b, 0))
            elif dist > radius - 0.6:
                fade = max(0.0, min(1.0, (radius + 0.6 - dist) / 1.2))
                out.set(x, y, (r, g, b, int(round(a * fade))))
    return out


def grayscale(image: Image, dim: float = 0.82) -> Image:
    out = Image(image.width, image.height, [(0, 0, 0, 0)] * (image.width * image.height))
    for y in range(image.height):
        for x in range(image.width):
            r, g, b, a = image.get(x, y)
            luma = int(round((0.299 * r + 0.587 * g + 0.114 * b) * dim))
            luma = max(0, min(255, luma))
            out.set(x, y, (luma, luma, luma, a))
    return out


def _blend(dst: tuple[int, int, int, int], src: tuple[int, int, int, int]) -> tuple[int, int, int, int]:
    sr, sg, sb, sa = src
    if sa <= 0:
        return dst
    if sa >= 255:
        return src
    dr, dg, db, da = dst
    alpha = sa / 255.0
    out_a = sa + int(round(da * (1 - alpha)))
    if out_a <= 0:
        return (0, 0, 0, 0)
    r = int(round((sr * sa + dr * da * (1 - alpha)) / out_a))
    g = int(round((sg * sa + dg * da * (1 - alpha)) / out_a))
    b = int(round((sb * sa + db * da * (1 - alpha)) / out_a))
    return (r, g, b, out_a)


def draw_live_banner(image: Image) -> Image:
    out = Image(image.width, image.height, list(image.pixels))
    size = image.width
    scale = 2 if size >= 56 else 1
    glyph_w = 5 * scale
    glyph_h = 7 * scale
    gap = scale
    text_w = 4 * glyph_w + 3 * gap
    pad_x = 2 * scale
    pad_y = scale
    banner_w = text_w + pad_x * 2
    banner_h = glyph_h + pad_y * 2
    x0 = (size - banner_w) // 2
    y0 = size - banner_h - max(1, size // 32)
    radius = max(1, scale)

    def in_round_rect(x: int, y: int) -> bool:
        if x < x0 or y < y0 or x >= x0 + banner_w or y >= y0 + banner_h:
            return False
        lx = x - x0
        ly = y - y0
        if radius <= lx < banner_w - radius or radius <= ly < banner_h - radius:
            return True
        cx = x0 + radius if lx < radius else x0 + banner_w - 1 - radius
        cy = y0 + radius if ly < radius else y0 + banner_h - 1 - radius
        return (x - cx) ** 2 + (y - cy) ** 2 <= radius * radius + 0.5

    for y in range(size):
        for x in range(size):
            if in_round_rect(x, y):
                out.set(x, y, _blend(out.get(x, y), LIVE_RED))

    text_x = x0 + pad_x
    text_y = y0 + pad_y
    for i, ch in enumerate("LIVE"):
        glyph = GLYPHS[ch]
        gx = text_x + i * (glyph_w + gap)
        for row, bits in enumerate(glyph):
            for col, bit in enumerate(bits):
                if bit != "1":
                    continue
                for dy in range(scale):
                    for dx in range(scale):
                        px = gx + col * scale + dx
                        py = text_y + row * scale + dy
                        if 0 <= px < size and 0 <= py < size:
                            out.set(px, py, LIVE_WHITE)
    return out


def compose(src: Path, offline_path: Path, live_path: Path, size: int) -> None:
    image = decode_png(src.read_bytes())
    square = resize(image, size)
    circled = apply_circle(square)
    offline = grayscale(circled)
    live = draw_live_banner(circled)
    offline_path.write_bytes(encode_png(offline))
    live_path.write_bytes(encode_png(live))


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--src", required=True)
    parser.add_argument("--offline", required=True)
    parser.add_argument("--live", required=True)
    parser.add_argument("--size", type=int, default=64)
    args = parser.parse_args(argv)
    if args.size < 24 or args.size > 256:
        print("size must be between 24 and 256", file=sys.stderr)
        return 2
    try:
        compose(Path(args.src), Path(args.offline), Path(args.live), args.size)
    except Exception as exc:  # noqa: BLE001 - CLI helper reports any failure
        print(f"compose failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
