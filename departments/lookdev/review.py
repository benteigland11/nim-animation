#!/usr/bin/env python3
"""Contact-sheet and A/B visual review generator for the LookDev Department."""
from __future__ import annotations

import argparse
import math
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFont


def load_font(size: int = 16):
    for candidate in (
        "/usr/share/fonts/liberation-sans/LiberationSans-Regular.ttf",
        "/usr/share/fonts/liberation-mono/LiberationMono-Regular.ttf",
        "/usr/share/fonts/dejavu-sans-fonts/DejaVuSans.ttf",
    ):
        if Path(candidate).exists():
            try:
                return ImageFont.truetype(candidate, size)
            except Exception:
                pass
    return ImageFont.load_default()


def build_contact_sheet(
    items: list[tuple[str, Path]],
    out_path: Path,
    cols: int = 2,
    tile_w: int = 576,
    header: str = "",
) -> Path:
    if not items:
        raise ValueError("No images provided for contact sheet")
    font = load_font(15)
    title_font = load_font(18)
    loaded = []
    max_tile_h = 0
    for label, path in items:
        im = Image.open(path).convert("RGB")
        scale = tile_w / im.width
        th = max(1, int(round(im.height * scale)))
        im = im.resize((tile_w, th), Image.Resampling.LANCZOS)
        max_tile_h = max(max_tile_h, th)
        loaded.append((label, im))

    pad = 12
    label_h = 26
    header_h = 36 if header else 0
    rows = math.ceil(len(loaded) / cols)
    canvas_w = pad + cols * (tile_w + pad)
    canvas_h = header_h + pad + rows * (max_tile_h + label_h + pad)

    canvas = Image.new("RGB", (canvas_w, canvas_h), (18, 19, 22))
    draw = ImageDraw.Draw(canvas)
    if header:
        draw.text((pad, 9), header, fill=(235, 236, 240), font=title_font)

    for idx, (label, im) in enumerate(loaded):
        r = idx // cols
        c = idx % cols
        x = pad + c * (tile_w + pad)
        y = header_h + pad + r * (max_tile_h + label_h + pad)
        draw.rectangle([x - 1, y - 1, x + tile_w, y + max_tile_h + label_h], outline=(48, 52, 60))
        y_off = (max_tile_h - im.height) // 2
        canvas.paste(im, (x, y + y_off))
        draw.rectangle([x, y + max_tile_h, x + tile_w, y + max_tile_h + label_h], fill=(28, 30, 35))
        draw.text((x + 8, y + max_tile_h + 5), label, fill=(224, 226, 232), font=font)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path)
    return out_path


def build_ab_compare(
    a_path: Path,
    b_path: Path,
    out_path: Path,
    label_a: str = "Before (A)",
    label_b: str = "After (B)",
    gain: float = 4.0,
) -> Path:
    ia = Image.open(a_path).convert("RGB")
    ib = Image.open(b_path).convert("RGB")
    if ia.size != ib.size:
        ib = ib.resize(ia.size, Image.Resampling.LANCZOS)
    diff = ImageChops.difference(ia, ib)
    diff = diff.point(lambda v: min(255, int(round(v * gain))))

    pad = 12
    label_h = 26
    w, h = ia.size
    font = load_font(15)
    canvas = Image.new("RGB", (pad * 4 + w * 3, pad * 2 + h + label_h), (18, 19, 22))
    draw = ImageDraw.Draw(canvas)
    panels = [
        (label_a, ia),
        (label_b, ib),
        (f"|A - B| x{gain:g}", diff),
    ]
    for i, (lbl, im) in enumerate(panels):
        x = pad + i * (w + pad)
        y = pad
        canvas.paste(im, (x, y))
        draw.rectangle([x, y + h, x + w, y + h + label_h], fill=(28, 30, 35))
        draw.text((x + 8, y + h + 5), lbl, fill=(228, 230, 236), font=font)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path)
    return out_path


def main() -> int:
    ap = argparse.ArgumentParser(description="LookDev visual review sheet builder")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_sheet = sub.add_parser("sheet", help="Create labeled contact sheet")
    p_sheet.add_argument("--out", required=True, type=Path)
    p_sheet.add_argument("--cols", type=int, default=2)
    p_sheet.add_argument("--tile-width", type=int, default=576)
    p_sheet.add_argument("--header", default="")
    p_sheet.add_argument("pairs", nargs="+", help="label=path entries")

    p_ab = sub.add_parser("ab", help="Create A / B / |A-B| comparison strip")
    p_ab.add_argument("a", type=Path)
    p_ab.add_argument("b", type=Path)
    p_ab.add_argument("--out", required=True, type=Path)
    p_ab.add_argument("--label-a", default="Before")
    p_ab.add_argument("--label-b", default="After")
    p_ab.add_argument("--gain", type=float, default=4.0)

    args = ap.parse_args()
    if args.cmd == "sheet":
        items = []
        for entry in args.pairs:
            if "=" in entry:
                lbl, p = entry.split("=", 1)
            else:
                p = entry
                lbl = Path(p).stem
            items.append((lbl, Path(p)))
        build_contact_sheet(items, args.out, cols=args.cols, tile_w=args.tile_width, header=args.header)
    else:
        build_ab_compare(args.a, args.b, args.out, args.label_a, args.label_b, args.gain)
    print(f"Wrote {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
