#!/usr/bin/env python3
"""General-purpose Sculpt contact-sheet compositor for any aspect ratio and optional audit JSON."""
from __future__ import annotations

import argparse
import json
import math
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

from PIL import Image, ImageDraw, ImageFont

SUPPORTED_EXTS = {".png", ".ppm", ".jpg", ".jpeg", ".bmp", ".webp"}

# Cinema-dark visual palette
BG_COLOR = "#111517"
PANEL_BG = "#181f22"
MATTE_BG = "#0a0d0f"
BORDER_DEFAULT = "#2c383d"
TEXT_PRIMARY = "#f4f1ea"
TEXT_MUTED = "#9fb0b6"

STATUS_STYLES = {
    "PASS": {"bg": "#15803d", "fg": "#ecfdf5", "border": "#22c55e"},
    "WARN": {"bg": "#b45309", "fg": "#fffbeb", "border": "#f59e0b"},
    "FAIL": {"bg": "#b91c1c", "fg": "#fef2f2", "border": "#ef4444"},
    "BEFORE": {"bg": "#b45309", "fg": "#fffbeb", "border": "#f59e0b"},
    "AFTER": {"bg": "#15803d", "fg": "#ecfdf5", "border": "#22c55e"},
}


def natural_sort_key(path: Path) -> list[Any]:
    parts = re.split(r"(\d+)", path.name.casefold())
    return [int(p) if p.isdigit() else p for p in parts]


def collect_inputs(raw_inputs: list[str | Path]) -> list[Path]:
    """Resolve file paths and directories into a clean, ordered list of image frames."""
    files: list[Path] = []
    seen: set[Path] = set()

    for raw in raw_inputs:
        p = Path(raw)
        if p.is_dir():
            candidates = sorted(
                (c for c in p.iterdir() if c.is_file() and c.suffix.lower() in SUPPORTED_EXTS),
                key=natural_sort_key,
            )
            # If both .png and .ppm exist for the same stem in a directory, prefer .png
            png_stems = {c.stem for c in candidates if c.suffix.lower() == ".png"}
            for c in candidates:
                if c.suffix.lower() == ".ppm" and c.stem in png_stems:
                    continue
                resolved = c.resolve()
                if resolved not in seen:
                    seen.add(resolved)
                    files.append(c)
        elif p.is_file():
            if p.suffix.lower() not in SUPPORTED_EXTS:
                raise ValueError(f"Unsupported image format: {p}")
            resolved = p.resolve()
            if resolved not in seen:
                seen.add(resolved)
                files.append(p)
        else:
            raise FileNotFoundError(f"Input path does not exist: {p}")

    if not files:
        raise ValueError("No supported image frames (.png/.ppm/.jpg) found in inputs")
    return files


def load_font(family: str, size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    try:
        face = subprocess.check_output(
            ["fc-match", "-f", "%{file}", family],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        if face and Path(face).is_file():
            return ImageFont.truetype(face, size)
    except (OSError, subprocess.SubprocessError):
        pass
    for fallback in (
        "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
        "/usr/share/fonts/dejavu-sans-mono-fonts/DejaVuSansMono.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        "/usr/share/fonts/dejavu-sans-fonts/DejaVuSans.ttf",
    ):
        if Path(fallback).is_file():
            try:
                return ImageFont.truetype(fallback, size)
            except OSError:
                continue
    return ImageFont.load_default()


def extract_frame_number(path: Path) -> int | None:
    nums = re.findall(r"\d+", path.stem)
    return int(nums[-1]) if nums else None


def normalize_status(entry: dict[str, Any]) -> str | None:
    raw = entry.get("status") or entry.get("severity") or entry.get("result")
    if isinstance(raw, str):
        up = raw.strip().upper()
        if up in ("PASS", "OK", "PASSED"):
            return "PASS"
        if up in ("WARN", "WARNING", "WARNINGS"):
            return "WARN"
        if up in ("FAIL", "FAILED", "ERROR", "ERRORS"):
            return "FAIL"

    errors = entry.get("errors") or []
    warnings = entry.get("warnings") or []
    issues = entry.get("issues") or []
    if isinstance(errors, list) and errors:
        return "FAIL"
    err_count = entry.get("errorCount")
    warn_count = entry.get("warnCount")
    if isinstance(err_count, int) and err_count > 0:
        return "FAIL"
    ok = entry.get("ok")
    if ok is None:
        ok = entry.get("passed")
    if ok is False:
        return "FAIL"
    if isinstance(warn_count, int) and warn_count > 0:
        return "WARN"
    if isinstance(warnings, list) and warnings:
        return "WARN"
    if isinstance(issues, list) and issues:
        has_err = any(
            isinstance(i, dict) and str(i.get("severity", "")).upper() in ("ERROR", "FAIL")
            for i in issues
        )
        if has_err:
            return "FAIL"
        has_warn = any(
            (isinstance(i, str) and i.strip()) or
            (isinstance(i, dict) and str(i.get("severity", "WARN")).upper() not in ("INFO", "OK", "PASS"))
            for i in issues
        )
        if has_warn:
            return "WARN"
        return "PASS"
    if ok is True:
        return "PASS"
    return "PASS" if ("pieceCount" in entry or "framing" in entry) else None


def extract_hints(entry: dict[str, Any]) -> list[str]:
    hints: list[str] = []
    for key in ("errors", "warnings", "issues", "hints"):
        val = entry.get(key)
        if isinstance(val, list):
            for item in val:
                if isinstance(item, str) and item.strip():
                    hints.append(item.strip())
                elif isinstance(item, dict):
                    sev = str(item.get("severity", "")).upper()
                    if sev == "INFO" and key == "issues":
                        continue
                    code = item.get("code")
                    msg = item.get("message") or item.get("detail") or item.get("kind") or item.get("check")
                    if code and msg:
                        hints.append(f"{code}: {msg}".strip())
                    elif msg:
                        hints.append(str(msg).strip())
                    elif code:
                        hints.append(str(code).strip())
    if not hints:
        for key in ("hint", "summary", "note", "message"):
            val = entry.get(key)
            if isinstance(val, str) and val.strip():
                hints.append(val.strip())
                break
    return hints


def parse_audit(audit_path: Path | None) -> tuple[dict[str, Any] | None, list[dict[str, Any]], dict[str, dict[str, Any]]]:
    """Return (overall_info, ordered_frame_entries, keyed_frame_entries)."""
    if audit_path is None:
        return None, [], {}
    data = json.loads(audit_path.read_text(encoding="utf-8"))
    if isinstance(data, list):
        # Allow a bare list of frame/check dicts
        ordered = [e for e in data if isinstance(e, dict)]
        statuses = [normalize_status(e) for e in ordered]
        overall_status = "FAIL" if "FAIL" in statuses else ("WARN" if "WARN" in statuses else "PASS")
        overall = {"status": overall_status, "hints": []}
        keyed = _index_frame_entries(ordered)
        return overall, ordered, keyed

    if not isinstance(data, dict):
        raise ValueError(f"Expected JSON object or list in {audit_path}")

    overall_status = normalize_status(data)
    overall_hints = extract_hints(data)

    raw_frames = data.get("frames") or data.get("checks") or data.get("shots") or []
    ordered: list[dict[str, Any]] = []
    keyed: dict[str, dict[str, Any]] = {}

    if isinstance(raw_frames, dict):
        for k, v in raw_frames.items():
            if isinstance(v, dict):
                entry = dict(v)
                entry.setdefault("key", str(k))
                ordered.append(entry)
                keyed[str(k)] = entry
                keyed[Path(str(k)).name] = entry
                keyed[Path(str(k)).stem] = entry
    elif isinstance(raw_frames, list):
        ordered = [e for e in raw_frames if isinstance(e, dict)]
        keyed = _index_frame_entries(ordered)

    if overall_status is None:
        statuses = [normalize_status(e) for e in ordered]
        if "FAIL" in statuses:
            overall_status = "FAIL"
        elif "WARN" in statuses:
            overall_status = "WARN"
        elif statuses:
            overall_status = "PASS"
        else:
            overall_status = "PASS"

    overall = {"status": overall_status, "hints": overall_hints, "summary": data.get("summary", "")}
    return overall, ordered, keyed


def _index_frame_entries(entries: list[dict[str, Any]]) -> dict[str, dict[str, Any]]:
    keyed: dict[str, dict[str, Any]] = {}
    for e in entries:
        for field in ("file", "filename", "path", "name", "label", "key"):
            val = e.get(field)
            if isinstance(val, str) and val:
                keyed[val] = e
                keyed[Path(val).name] = e
                keyed[Path(val).stem] = e
        for field in ("frame", "frameIndex", "index"):
            val = e.get(field)
            if isinstance(val, int):
                keyed[f"frame:{val}"] = e
                keyed[str(val)] = e
    return keyed


def match_frame_audit(
    path: Path,
    idx: int,
    ordered: list[dict[str, Any]],
    keyed: dict[str, dict[str, Any]],
) -> dict[str, Any] | None:
    for candidate in (str(path), path.name, path.stem):
        if candidate in keyed:
            return keyed[candidate]
    frame_num = extract_frame_number(path)
    if frame_num is not None:
        for candidate in (f"frame:{frame_num}", str(frame_num)):
            if candidate in keyed:
                return keyed[candidate]
    if idx < len(ordered):
        return ordered[idx]
    return None


def auto_columns(count: int) -> int:
    if count <= 3:
        return max(1, count)
    if count == 4:
        return 2
    if count <= 9:
        return 3
    if count <= 16:
        return 4
    return min(6, math.ceil(math.sqrt(count)))


def truncate_text(draw: ImageDraw.ImageDraw, text: str, font: Any, max_width: int) -> str:
    if max_width <= 20:
        return ""
    if draw.textlength(text, font=font) <= max_width:
        return text
    ellipsis = "..."
    lo, hi = 0, len(text)
    while lo < hi:
        mid = (lo + hi + 1) // 2
        if draw.textlength(text[:mid] + ellipsis, font=font) <= max_width:
            lo = mid
        else:
            hi = mid - 1
    return text[:lo] + ellipsis


def draw_badge(
    draw: ImageDraw.ImageDraw,
    right_x: int,
    center_y: int,
    status: str,
    font: Any,
    label: str | None = None,
) -> int:
    """Draw a crisp pill badge aligned to right_x and return its left x coordinate."""
    text = label if label is not None else status
    style = STATUS_STYLES.get(status, STATUS_STYLES["PASS"])
    tw = int(math.ceil(draw.textlength(text, font=font)))
    pad_x = 9
    bh = 22
    bw = tw + pad_x * 2
    x0 = right_x - bw
    y0 = center_y - bh // 2
    draw.rounded_rectangle((x0, y0, right_x, y0 + bh), radius=6, fill=style["bg"])
    draw.text((x0 + pad_x, center_y), text, anchor="lm", font=font, fill=style["fg"])
    return x0


def build_contact_sheet(
    inputs: list[str | Path],
    out_path: str | Path,
    title: str = "Sculpt Contact Sheet",
    cols: int | None = None,
    audit_path: str | Path | None = None,
    cell_width: int = 480,
) -> dict[str, Any]:
    """Compose labeled contact sheet PNG from images of any aspect ratio."""
    frame_paths = collect_inputs(inputs)
    overall_audit, ordered_audit, keyed_audit = parse_audit(Path(audit_path) if audit_path else None)

    # Probe image dimensions to determine cell aspect ratio cleanly
    sizes: list[tuple[int, int]] = []
    for p in frame_paths:
        with Image.open(p) as im:
            sizes.append(im.size)

    # Use median aspect ratio so uniform sequences match 1:1 with zero bars,
    # and mixed sequences letterbox neatly without distortion.
    ratios = sorted(h / max(1, w) for w, h in sizes)
    ref_ratio = ratios[len(ratios) // 2]
    cell_w = max(160, int(cell_width))
    cell_h = max(90, int(round(cell_w * ref_ratio)))

    columns = max(1, int(cols)) if cols else auto_columns(len(frame_paths))
    columns = min(columns, len(frame_paths))
    rows = math.ceil(len(frame_paths) / columns)

    gap = 18
    pad = 22
    header_h = 84 if (overall_audit and overall_audit.get("hints")) else 66
    cell_top_h = 34
    cell_bot_h = 30 if audit_path else 24
    cell_total_h = cell_top_h + cell_h + cell_bot_h

    sheet_w = pad * 2 + columns * cell_w + (columns - 1) * gap
    sheet_h = pad + header_h + rows * cell_total_h + (rows - 1) * gap + pad

    canvas = Image.new("RGB", (sheet_w, sheet_h), BG_COLOR)
    draw = ImageDraw.Draw(canvas)

    title_font = load_font("DejaVu Sans:style=Bold", 24)
    meta_font = load_font("DejaVu Sans Mono", 13)
    cell_font = load_font("DejaVu Sans Mono:style=Bold", 13)
    badge_font = load_font("DejaVu Sans:style=Bold", 12)
    hint_font = load_font("DejaVu Sans Mono", 12)

    # Top header banner
    draw.text((pad, pad), title, font=title_font, fill=TEXT_PRIMARY)
    first_w, first_h = sizes[0]
    aspect_str = f"{first_w}x{first_h}" if len(set(sizes)) == 1 else f"mixed ({len(set(sizes))} sizes)"
    meta_text = f"{len(frame_paths)} frame{'s' if len(frame_paths) != 1 else ''}  |  {aspect_str}  |  {columns}x{rows} grid"
    draw.text((pad, pad + 34), meta_text, font=meta_font, fill=TEXT_MUTED)

    if overall_audit:
        ov_status = overall_audit["status"]
        draw_badge(draw, sheet_w - pad, pad + 16, ov_status, badge_font, label=f"AUDIT: {ov_status}")
        if overall_audit.get("hints"):
            top_hint = "  |  ".join(overall_audit["hints"][:2])
            clipped = truncate_text(draw, top_hint, hint_font, sheet_w - pad * 2)
            hint_color = STATUS_STYLES.get(ov_status, STATUS_STYLES["PASS"])["border"]
            draw.text((pad, pad + 56), clipped, font=hint_font, fill=hint_color)

    draw.line((pad, pad + header_h - 8, sheet_w - pad, pad + header_h - 8), fill=BORDER_DEFAULT, width=1)

    frame_summaries: list[dict[str, Any]] = []
    for idx, fpath in enumerate(frame_paths):
        row = idx // columns
        col = idx % columns
        x0 = pad + col * (cell_w + gap)
        y0 = pad + header_h + row * (cell_total_h + gap)

        audit_entry = match_frame_audit(fpath, idx, ordered_audit, keyed_audit) if overall_audit else None
        status = normalize_status(audit_entry) if audit_entry else (overall_audit["status"] if overall_audit else None)
        hints = extract_hints(audit_entry) if audit_entry else []

        border_col = STATUS_STYLES[status]["border"] if status in ("WARN", "FAIL") else BORDER_DEFAULT
        border_w = 2 if status in ("WARN", "FAIL") else 1

        # Cell card container
        draw.rounded_rectangle(
            (x0, y0, x0 + cell_w, y0 + cell_total_h),
            radius=6,
            fill=PANEL_BG,
            outline=border_col,
            width=border_w,
        )

        # Cell header bar
        badge_left = x0 + cell_w - 8
        if status:
            badge_left = draw_badge(draw, x0 + cell_w - 8, y0 + cell_top_h // 2, status, badge_font) - 8
        label_max_w = max(40, badge_left - (x0 + 10))
        label_str = truncate_text(draw, f"#{idx + 1:02d}  {fpath.name}", cell_font, label_max_w)
        draw.text((x0 + 10, y0 + cell_top_h // 2), label_str, anchor="lm", font=cell_font, fill=TEXT_PRIMARY)

        # Frame thumbnail (exact aspect preserved via letterbox if needed)
        img_y0 = y0 + cell_top_h
        draw.rectangle((x0 + 1, img_y0, x0 + cell_w - 1, img_y0 + cell_h), fill=MATTE_BG)
        with Image.open(fpath) as raw_im:
            im = raw_im.convert("RGB")
            iw, ih = im.size
            scale = min(cell_w / max(1, iw), cell_h / max(1, ih))
            tw = max(1, int(round(iw * scale)))
            th = max(1, int(round(ih * scale)))
            resized = im.resize((tw, th), Image.Resampling.LANCZOS)
            px = x0 + (cell_w - tw) // 2
            py = img_y0 + (cell_h - th) // 2
            canvas.paste(resized, (px, py))

        # Cell footer line (audit hint or resolution)
        foot_y = img_y0 + cell_h + cell_bot_h // 2
        if hints:
            foot_text = truncate_text(draw, " ; ".join(hints[:2]), hint_font, cell_w - 20)
            foot_col = STATUS_STYLES.get(status or "WARN", STATUS_STYLES["WARN"])["border"]
        else:
            iw, ih = sizes[idx]
            foot_text = f"{iw}x{ih}" + ("  |  OK" if status == "PASS" else "")
            foot_col = TEXT_MUTED
        draw.text((x0 + 10, foot_y), foot_text, anchor="lm", font=hint_font, fill=foot_col)

        frame_summaries.append({
            "index": idx,
            "file": str(fpath),
            "size": [sizes[idx][0], sizes[idx][1]],
            "status": status,
            "hints": hints,
        })

    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out)
    return {
        "out": str(out),
        "width": sheet_w,
        "height": sheet_h,
        "cols": columns,
        "rows": rows,
        "frameCount": len(frame_paths),
        "overallStatus": overall_audit["status"] if overall_audit else None,
        "frames": frame_summaries,
    }


def compute_pair_diff_stats(before_path: Path, after_path: Path) -> dict[str, Any]:
    """Compute lightweight 8-bit RMSE / PSNR between two images (resizing after to match if needed)."""
    with Image.open(before_path) as im_a, Image.open(after_path) as im_b:
        a = im_a.convert("RGB")
        b = im_b.convert("RGB")
        same_size = a.size == b.size
        if not same_size:
            b = b.resize(a.size, Image.Resampling.LANCZOS)
        # Sample on a capped grid (<= 160k px) so compare sheets stay sub-50 ms even for 4K frames.
        w, h = a.size
        if w * h > 160_000:
            scale = math.sqrt(160_000 / max(1, w * h))
            sw = max(1, int(round(w * scale)))
            sh = max(1, int(round(h * scale)))
            a = a.resize((sw, sh), Image.Resampling.BILINEAR)
            b = b.resize((sw, sh), Image.Resampling.BILINEAR)
        ba = a.tobytes()
        bb = b.tobytes()
        n = len(ba)
        sq = 0
        max_abs = 0
        for ca, cb in zip(ba, bb):
            d = abs(ca - cb)
            sq += d * d
            if d > max_abs:
                max_abs = d
        rmse_8bit = math.sqrt(sq / max(1, n))
        psnr_db = 99.9 if rmse_8bit < 1e-6 else 20.0 * math.log10(255.0 / rmse_8bit)
        return {
            "sameSize": same_size,
            "rmse_8bit": round(rmse_8bit, 3),
            "max_abs_8bit": int(max_abs),
            "psnr_db": round(psnr_db, 2),
        }


def build_compare_sheet(
    before_path: str | Path,
    after_path: str | Path,
    out_path: str | Path,
    title: str = "Before / After Visual Diff",
    cell_width: int = 560,
    audit_path: str | Path | None = None,
    footer: str | None = None,
) -> dict[str, Any]:
    """Compose a crisp side-by-side BEFORE | AFTER visual regression PNG with amber/green badges."""
    p_before = Path(before_path)
    p_after = Path(after_path)
    for label, p in (("before", p_before), ("after", p_after)):
        if not p.is_file():
            raise FileNotFoundError(f"Compare {label} image does not exist: {p}")
        if p.suffix.lower() not in SUPPORTED_EXTS:
            raise ValueError(f"Unsupported {label} image format: {p}")

    overall_audit, _, _ = parse_audit(Path(audit_path) if audit_path else None)
    diff_stats = compute_pair_diff_stats(p_before, p_after)

    sizes: list[tuple[int, int]] = []
    for p in (p_before, p_after):
        with Image.open(p) as im:
            sizes.append(im.size)

    ref_ratio = max(sizes[0][1] / max(1, sizes[0][0]), sizes[1][1] / max(1, sizes[1][0]))
    cell_w = max(200, int(cell_width))
    cell_h = max(112, int(round(cell_w * ref_ratio)))

    gap = 20
    pad = 22
    header_h = 66
    cell_top_h = 36
    cell_bot_h = 26
    cell_total_h = cell_top_h + cell_h + cell_bot_h
    footer_h = 44

    sheet_w = pad * 2 + cell_w * 2 + gap
    sheet_h = pad + header_h + cell_total_h + 14 + footer_h + pad

    canvas = Image.new("RGB", (sheet_w, sheet_h), BG_COLOR)
    draw = ImageDraw.Draw(canvas)

    title_font = load_font("DejaVu Sans:style=Bold", 24)
    meta_font = load_font("DejaVu Sans Mono", 13)
    cell_font = load_font("DejaVu Sans Mono:style=Bold", 13)
    badge_font = load_font("DejaVu Sans:style=Bold", 12)
    hint_font = load_font("DejaVu Sans Mono", 12)

    # Header
    draw.text((pad, pad), title, font=title_font, fill=TEXT_PRIMARY)
    meta_text = (
        f"BEFORE: {p_before.name} ({sizes[0][0]}x{sizes[0][1]})  ->  "
        f"AFTER: {p_after.name} ({sizes[1][0]}x{sizes[1][1]})"
    )
    draw.text((pad, pad + 34), truncate_text(draw, meta_text, meta_font, sheet_w - pad * 2 - 140),
              font=meta_font, fill=TEXT_MUTED)
    if overall_audit:
        ov_status = overall_audit["status"]
        draw_badge(draw, sheet_w - pad, pad + 16, ov_status, badge_font, label=f"AUDIT: {ov_status}")
    else:
        draw_badge(draw, sheet_w - pad, pad + 16, "AFTER", badge_font, label="DIFF")
    draw.line((pad, pad + header_h - 8, sheet_w - pad, pad + header_h - 8), fill=BORDER_DEFAULT, width=1)

    cards = [
        ("BEFORE", p_before, sizes[0], STATUS_STYLES["BEFORE"]),
        ("AFTER", p_after, sizes[1], STATUS_STYLES["AFTER"]),
    ]
    frame_summaries: list[dict[str, Any]] = []
    for idx, (tag, fpath, (iw, ih), style) in enumerate(cards):
        x0 = pad + idx * (cell_w + gap)
        y0 = pad + header_h

        draw.rounded_rectangle(
            (x0, y0, x0 + cell_w, y0 + cell_total_h),
            radius=6,
            fill=PANEL_BG,
            outline=style["border"],
            width=2,
        )

        # Crisp BEFORE (amber) / AFTER (green) pill badge + filename
        badge_left = draw_badge(draw, x0 + cell_w - 10, y0 + cell_top_h // 2, tag, badge_font, label=tag) - 10
        label_max_w = max(40, badge_left - (x0 + 12))
        label_str = truncate_text(draw, fpath.name, cell_font, label_max_w)
        draw.text((x0 + 12, y0 + cell_top_h // 2), label_str, anchor="lm", font=cell_font, fill=TEXT_PRIMARY)

        img_y0 = y0 + cell_top_h
        draw.rectangle((x0 + 2, img_y0, x0 + cell_w - 2, img_y0 + cell_h), fill=MATTE_BG)
        with Image.open(fpath) as raw_im:
            im = raw_im.convert("RGB")
            scale = min(cell_w / max(1, iw), cell_h / max(1, ih))
            tw = max(1, int(round(iw * scale)))
            th = max(1, int(round(ih * scale)))
            resized = im.resize((tw, th), Image.Resampling.LANCZOS)
            px = x0 + (cell_w - tw) // 2
            py = img_y0 + (cell_h - th) // 2
            canvas.paste(resized, (px, py))

        foot_y = img_y0 + cell_h + cell_bot_h // 2
        foot_str = f"{tag}  |  {iw}x{ih}"
        draw.text((x0 + 12, foot_y), foot_str, anchor="lm", font=hint_font, fill=TEXT_MUTED)

        frame_summaries.append({
            "index": idx,
            "label": tag,
            "file": str(fpath),
            "size": [iw, ih],
            "status": tag,
            "hints": [],
        })

    # Metrics footer bar
    fy0 = pad + header_h + cell_total_h + 14
    draw.rounded_rectangle(
        (pad, fy0, sheet_w - pad, fy0 + footer_h),
        radius=6,
        fill=PANEL_BG,
        outline=BORDER_DEFAULT,
        width=1,
    )
    size_note = "matched" if diff_stats["sameSize"] else "resized-to-compare"
    default_metrics = (
        f"DELTA METRICS ({size_note}):  RMSE {diff_stats['rmse_8bit']:.2f}/255  |  "
        f"PSNR {diff_stats['psnr_db']:.2f} dB  |  Max |Δ| {diff_stats['max_abs_8bit']}/255"
    )
    footer_parts = [default_metrics]
    if footer:
        footer_parts.append(footer.strip())
    elif overall_audit and overall_audit.get("hints"):
        footer_parts.append(" | ".join(overall_audit["hints"][:2]))
    footer_text = truncate_text(draw, "   ||   ".join(footer_parts), meta_font, sheet_w - pad * 2 - 24)
    draw.text((pad + 12, fy0 + footer_h // 2), footer_text, anchor="lm", font=meta_font, fill=TEXT_PRIMARY)

    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out)
    return {
        "mode": "compare",
        "out": str(out),
        "width": sheet_w,
        "height": sheet_h,
        "cols": 2,
        "rows": 1,
        "frameCount": 2,
        "overallStatus": overall_audit["status"] if overall_audit else None,
        "before": {"file": str(p_before), "size": [sizes[0][0], sizes[0][1]]},
        "after": {"file": str(p_after), "size": [sizes[1][0], sizes[1][1]]},
        "diff": diff_stats,
        "footer": footer or default_metrics,
        "frames": frame_summaries,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="sculpt_sheet.py",
        description=__doc__,
    )
    parser.add_argument("inputs", nargs="*", help="Image files (.png/.ppm/.jpg) or directories of frames")
    parser.add_argument("--compare", nargs=2, metavar=("BEFORE", "AFTER"), default=None,
                        help="Render a side-by-side BEFORE | AFTER visual regression comparison")
    parser.add_argument("--out", required=True, help="Output contact-sheet PNG path")
    parser.add_argument("--title", default=None, help="Header title on the sheet")
    parser.add_argument("--footer", default=None, help="Optional extra metrics footer note (for --compare)")
    parser.add_argument("--cols", type=int, default=None, help="Grid column count (auto if omitted)")
    parser.add_argument("--cell-width", type=int, default=480, help="Thumbnail width in pixels (default: 480)")
    parser.add_argument("--audit", default=None, help="Optional preflight audit.json for PASS/WARN/FAIL badges")
    parser.add_argument("--json", action="store_true", help="Print JSON summary to stdout")
    args = parser.parse_args(argv)

    if args.compare:
        summary = build_compare_sheet(
            before_path=args.compare[0],
            after_path=args.compare[1],
            out_path=args.out,
            title=args.title or "Before / After Visual Diff",
            cell_width=args.cell_width,
            audit_path=args.audit,
            footer=args.footer,
        )
    else:
        if not args.inputs:
            parser.error("Provide input frame files/directories or --compare BEFORE AFTER")
        summary = build_contact_sheet(
            inputs=args.inputs,
            out_path=args.out,
            title=args.title or "Sculpt Contact Sheet",
            cols=args.cols,
            audit_path=args.audit,
            cell_width=args.cell_width,
        )
    if args.json:
        print(json.dumps(summary, ensure_ascii=False, indent=2))
    else:
        badge = f" [{summary['overallStatus']}]" if summary.get("overallStatus") else ""
        if summary.get("mode") == "compare":
            d = summary["diff"]
            print(
                f"Saved before/after diff: {summary['out']} "
                f"({summary['width']}x{summary['height']}, RMSE {d['rmse_8bit']:.2f}/255, "
                f"PSNR {d['psnr_db']:.2f} dB){badge}"
            )
        else:
            print(
                f"Saved contact sheet: {summary['out']} "
                f"({summary['frameCount']} frames, {summary['cols']}x{summary['rows']}, "
                f"{summary['width']}x{summary['height']}){badge}"
            )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, json.JSONDecodeError) as err:
        sys.exit(f"sculpt_sheet: {err}")
