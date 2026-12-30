#!/usr/bin/env python3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "theblack-don-live"))
import compose  # noqa: E402


def pixel_stats(image):
    opaque = [p for p in image.pixels if p[3] > 200]
    if not opaque:
        raise SystemExit("no opaque pixels")
    grayish = 0
    colorful = 0
    reds = 0
    for r, g, b, a in opaque:
        if abs(r - g) <= 8 and abs(g - b) <= 8 and abs(r - b) <= 8:
            grayish += 1
        else:
            colorful += 1
        if r > 180 and g < 80 and b < 80:
            reds += 1
    return {
        "opaque": len(opaque),
        "grayish": grayish,
        "colorful": colorful,
        "reds": reds,
        "gray_ratio": grayish / len(opaque),
    }


def main():
    src = Path(sys.argv[1])
    offline = Path(sys.argv[2])
    live = Path(sys.argv[3])
    compose.compose(src, offline, live, 64)
    off_img = compose.decode_png(offline.read_bytes())
    live_img = compose.decode_png(live.read_bytes())
    assert off_img.width == 64 and off_img.height == 64
    assert live_img.width == 64 and live_img.height == 64
    off = pixel_stats(off_img)
    on = pixel_stats(live_img)
    if off["gray_ratio"] < 0.95:
        raise SystemExit(f"offline icon is not grayed out: {off}")
    if on["colorful"] < 20:
        raise SystemExit(f"live icon is not in color: {on}")
    if on["reds"] < 20:
        raise SystemExit(f"live icon is missing the LIVE banner: {on}")
    if off["reds"] > 5:
        raise SystemExit(f"offline icon should not have a LIVE banner: {off}")
    print("offline", off)
    print("live", on)
    print("test_compose ok")


if __name__ == "__main__":
    main()
