#!/usr/bin/env python3
"""Linear-radiance and perceptual display metrics for LookDev photorealism gates.

Supports:
  - Raw linear float32 RGB dumps (.lin): magic b"LIN1" + int32 width + int32 height + float32[3*w*h]
  - Display images (.png, .ppm) via Pillow
  - Single-frame radiance/tonemap diagnostics
  - A/B comparison (RMSE, PSNR, CIE76 delta-E)
  - Sequence temporal flicker analysis (frame-to-frame RMSE & high-freq instability)
"""
from __future__ import annotations

import argparse
import json
import math
import re
import struct
import sys
from collections.abc import Iterable
from pathlib import Path

from PIL import Image


def load_lin(path: Path) -> tuple[int, int, list[tuple[float, float, float]]]:
    raw = path.read_bytes()
    if len(raw) < 12 or raw[:4] != b"LIN1":
        raise ValueError(f"Invalid LIN1 linear image: {path}")
    w, h = struct.unpack_from("<ii", raw, 4)
    expected = 12 + w * h * 12
    if len(raw) != expected:
        raise ValueError(f"Size mismatch in {path}: got {len(raw)}, expected {expected}")
    floats = struct.unpack_from(f"<{w * h * 3}f", raw, 12)
    pixels = [(floats[i], floats[i + 1], floats[i + 2]) for i in range(0, len(floats), 3)]
    return w, h, pixels


def load_display_rgb(path: Path) -> tuple[int, int, list[tuple[float, float, float]]]:
    img = Image.open(path).convert("RGB")
    w, h = img.size
    raw = img.tobytes()
    return w, h, [(raw[i] / 255.0, raw[i + 1] / 255.0, raw[i + 2] / 255.0) for i in range(0, len(raw), 3)]


def srgb_to_linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def rgb_to_lab(r: float, g: float, b: float) -> tuple[float, float, float]:
    rl, gl, bl = srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b)
    x = (0.4124564 * rl + 0.3575761 * gl + 0.1804375 * bl) / 0.95047
    y = (0.2126729 * rl + 0.7151522 * gl + 0.0721750 * bl) / 1.00000
    z = (0.0193339 * rl + 0.1191920 * gl + 0.9503041 * bl) / 1.08883

    def f(t: float) -> float:
        return t ** (1.0 / 3.0) if t > 0.008856 else 7.787 * t + 16.0 / 116.0

    fx, fy, fz = f(x), f(y), f(z)
    return 116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz)


def rgb_hue_deg(r: float, g: float, b: float) -> float | None:
    mx = max(r, g, b)
    mn = min(r, g, b)
    d = mx - mn
    if d < 1e-5:
        return None
    if mx == r:
        h = ((g - b) / d) % 6.0
    elif mx == g:
        h = (b - r) / d + 2.0
    else:
        h = (r - g) / d + 4.0
    return (h * 60.0) % 360.0


def angular_diff_deg(a: float, b: float) -> float:
    d = abs(a - b) % 360.0
    return min(d, 360.0 - d)


def percentile(sorted_vals: list[float], p: float) -> float:
    if not sorted_vals:
        return 0.0
    idx = min(len(sorted_vals) - 1, max(0, int(round((len(sorted_vals) - 1) * p))))
    return sorted_vals[idx]


def analyze_linear(path: Path) -> dict:
    w, h, pixels = load_lin(path)
    n = len(pixels)
    lums = []
    nonfinite = 0
    clip_1 = 0
    clip_10 = 0
    clip_19 = 0
    peak = 0.0
    for r, g, b in pixels:
        if not (math.isfinite(r) and math.isfinite(g) and math.isfinite(b)):
            nonfinite += 1
            continue
        mx = max(r, g, b)
        if mx > peak:
            peak = mx
        if mx >= 1.0:
            clip_1 += 1
        if mx >= 10.0:
            clip_10 += 1
        if mx >= 19.0:
            clip_19 += 1
        lums.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
    lums.sort()
    p05 = percentile(lums, 0.05)
    p50 = percentile(lums, 0.50)
    p95 = percentile(lums, 0.95)
    p99 = percentile(lums, 0.99)
    dr_stops = math.log2(max(p99, 1e-6) / max(p05, 1e-5)) if p99 > 0 else 0.0
    return {
        "width": w,
        "height": h,
        "pixels": n,
        "nonfinite": nonfinite,
        "lum_p01": round(percentile(lums, 0.01), 6),
        "lum_p05": round(p05, 6),
        "lum_p50": round(p50, 6),
        "lum_p95": round(p95, 6),
        "lum_p99": round(p99, 6),
        "peak_channel": round(peak, 6),
        "dynamic_range_stops": round(dr_stops, 3),
        "ge_1_pct": round(100.0 * clip_1 / max(1, n), 3),
        "ge_10_pct": round(100.0 * clip_10 / max(1, n), 3),
        "ge_19_pct": round(100.0 * clip_19 / max(1, n), 3),
    }


def analyze_display(path: Path, lin_path: Path | None = None) -> dict:
    w, h, pixels = load_display_rgb(path)
    n = len(pixels)
    sat_sum = 0.0
    clip_white = 0
    clip_black = 0
    lums = [0.2126 * r + 0.7152 * g + 0.0722 * b for (r, g, b) in pixels]
    for r, g, b in pixels:
        mx, mn = max(r, g, b), min(r, g, b)
        sat_sum += (mx - mn) / mx if mx > 1e-5 else 0.0
        if mx >= 254.5 / 255.0:
            clip_white += 1
        if mx <= 0.5 / 255.0:
            clip_black += 1

    # Spatial high-frequency energy estimate (2D Laplacian mean abs value)
    lap_sum = 0.0
    lap_cnt = 0
    for y in range(1, h - 1):
        row = y * w
        for x in range(1, w - 1):
            c = lums[row + x]
            nb = 0.25 * (
                lums[row + x - 1]
                + lums[row + x + 1]
                + lums[row - w + x]
                + lums[row + w + x]
            )
            lap_sum += abs(c - nb)
            lap_cnt += 1

    out = {
        "width": w,
        "height": h,
        "mean_saturation": round(sat_sum / max(1, n), 5),
        "clipped_white_pct": round(100.0 * clip_white / max(1, n), 3),
        "clipped_black_pct": round(100.0 * clip_black / max(1, n), 3),
        "spatial_hf_laplacian": round(lap_sum / max(1, lap_cnt), 6),
    }

    # Measure tonemap highlight hue skew against linear HDR if provided
    if lin_path is not None and lin_path.exists():
        lw, lh, lin_px = load_lin(lin_path)
        if lw == w and lh == h:
            skews = []
            for (lr, lg, lb), (dr, dg, db) in zip(lin_px, pixels):
                if max(lr, lg, lb) >= 1.5 and (max(lr, lg, lb) - min(lr, lg, lb)) > 0.2:
                    h_lin = rgb_hue_deg(lr, lg, lb)
                    h_disp = rgb_hue_deg(dr, dg, db)
                    if h_lin is not None and h_disp is not None:
                        skews.append(angular_diff_deg(h_lin, h_disp))
            if skews:
                skews.sort()
                out["highlight_hue_skew_count"] = len(skews)
                out["highlight_hue_skew_p50_deg"] = round(percentile(skews, 0.50), 3)
                out["highlight_hue_skew_p95_deg"] = round(percentile(skews, 0.95), 3)
            else:
                out["highlight_hue_skew_count"] = 0
                out["highlight_hue_skew_p50_deg"] = 0.0
                out["highlight_hue_skew_p95_deg"] = 0.0
    return out


def compare_display(a_path: Path, b_path: Path) -> dict:
    wa, ha, pa = load_display_rgb(a_path)
    wb, hb, pb = load_display_rgb(b_path)
    if (wa, ha) != (wb, hb):
        raise ValueError(f"Dimension mismatch: {(wa, ha)} vs {(wb, hb)}")
    sq = 0.0
    max_abs = 0.0
    de_sum = 0.0
    de_list = []
    # Stride Lab sampling on huge images only if > 2M px; here benchmark images are <= 1M px.
    step = max(1, len(pa) // 250000)
    for idx, (ca, cb) in enumerate(zip(pa, pb)):
        for k in range(3):
            d = abs(ca[k] - cb[k])
            sq += d * d
            if d > max_abs:
                max_abs = d
        if idx % step == 0:
            la = rgb_to_lab(*ca)
            lb = rgb_to_lab(*cb)
            de = math.sqrt(
                (la[0] - lb[0]) ** 2 + (la[1] - lb[1]) ** 2 + (la[2] - lb[2]) ** 2
            )
            de_sum += de
            de_list.append(de)
    rmse = math.sqrt(sq / (len(pa) * 3))
    psnr = 99.9 if rmse < 1e-9 else 20.0 * math.log10(1.0 / rmse)
    de_list.sort()
    return {
        "width": wa,
        "height": ha,
        "rmse_01": round(rmse, 6),
        "rmse_8bit": round(rmse * 255.0, 4),
        "max_abs_8bit": round(max_abs * 255.0, 3),
        "psnr_db": round(psnr, 3),
        "delta_e76_mean": round(de_sum / max(1, len(de_list)), 4),
        "delta_e76_p95": round(percentile(de_list, 0.95), 4),
    }


def _extract_frame_number(path: Path, fallback_idx: int) -> int:
    m = re.search(r"(\d+)$", path.stem)
    return int(m.group(1)) if m else fallback_idx


def _parse_cut_frames(spec: str) -> set[int]:
    if not spec or not spec.strip():
        return set()
    cuts: set[int] = set()
    for token in spec.split(","):
        tok = token.strip()
        if not tok:
            continue
        cuts.add(int(tok))
    return cuts


def _crosses_cut(f0: int, f1: int, cuts: set[int]) -> bool:
    if not cuts:
        return False
    lo, hi = (f0, f1) if f0 <= f1 else (f1, f0)
    return any(lo < c <= hi for c in cuts)


def analyze_sequence(paths: list[Path], cut_frames: set[int] | Iterable[int] = ()) -> dict:
    if len(paths) < 2:
        raise ValueError("Need at least 2 frames for temporal sequence analysis")
    cuts = set(cut_frames) if cut_frames else set()
    frame_nums = [_extract_frame_number(p, idx) for idx, p in enumerate(paths)]
    frames = [load_display_rgb(p) for p in paths]
    w, h, _ = frames[0]
    pair_rmses = []
    highfreq_flickers = []
    skipped_pairs = 0
    skipped_triplets = 0
    for i in range(len(frames) - 1):
        if _crosses_cut(frame_nums[i], frame_nums[i + 1], cuts):
            skipped_pairs += 1
            continue
        _, _, a = frames[i]
        _, _, b = frames[i + 1]
        sq = 0.0
        # Also measure 2nd-order temporal jitter if 3+ frames exist
        for ca, cb in zip(a, b):
            for k in range(3):
                d = ca[k] - cb[k]
                sq += d * d
        pair_rmses.append(math.sqrt(sq / (len(a) * 3)) * 255.0)
    for i in range(1, len(frames) - 1):
        if _crosses_cut(frame_nums[i - 1], frame_nums[i], cuts) or _crosses_cut(
            frame_nums[i], frame_nums[i + 1], cuts
        ):
            skipped_triplets += 1
            continue
        _, _, prev_f = frames[i - 1]
        _, _, cur_f = frames[i]
        _, _, next_f = frames[i + 1]
        sq = 0.0
        for cp, cc, cn in zip(prev_f, cur_f, next_f):
            for k in range(3):
                # Deviation from linear temporal midpoint isolates high-frequency boiling/flicker
                # from smooth real camera/object motion!
                d = cc[k] - 0.5 * (cp[k] + cn[k])
                sq += d * d
        highfreq_flickers.append(math.sqrt(sq / (len(cur_f) * 3)) * 255.0)
    return {
        "frames": len(paths),
        "width": w,
        "height": h,
        "pair_rmse_8bit_mean": round(sum(pair_rmses) / len(pair_rmses), 4)
        if pair_rmses
        else 0.0,
        "pair_rmse_8bit_max": round(max(pair_rmses), 4) if pair_rmses else 0.0,
        "temporal_boil_8bit_mean": round(
            sum(highfreq_flickers) / len(highfreq_flickers), 4
        )
        if highfreq_flickers
        else 0.0,
        "temporal_boil_8bit_max": round(max(highfreq_flickers), 4)
        if highfreq_flickers
        else 0.0,
        "cut_frames": sorted(cuts),
        "skipped_cut_pairs": skipped_pairs,
        "skipped_cut_triplets": skipped_triplets,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="LookDev linear & perceptual metrics")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_frame = sub.add_parser("frame", help="Analyze one frame (display + optional linear)")
    p_frame.add_argument("display", type=Path)
    p_frame.add_argument("--linear", type=Path, default=None)

    p_cmp = sub.add_parser("compare", help="Compare two display images A vs B")
    p_cmp.add_argument("a", type=Path)
    p_cmp.add_argument("b", type=Path)

    p_seq = sub.add_parser("sequence", help="Measure temporal flicker across frames")
    p_seq.add_argument("frames", nargs="+", type=Path)
    p_seq.add_argument(
        "--cut-frames",
        type=str,
        default="",
        help="Comma-separated frame indices where camera cuts occur (e.g. 30,60); pairs/triplets crossing cuts are excluded",
    )

    args = ap.parse_args()
    if args.cmd == "frame":
        res = {"display": analyze_display(args.display, args.linear)}
        if args.linear is not None and args.linear.exists():
            res["linear"] = analyze_linear(args.linear)
    elif args.cmd == "compare":
        res = compare_display(args.a, args.b)
    else:
        res = analyze_sequence(sorted(args.frames), cut_frames=_parse_cut_frames(args.cut_frames))
    print(json.dumps(res, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
