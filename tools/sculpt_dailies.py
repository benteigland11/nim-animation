#!/usr/bin/env python3
"""Studio dailies burn-in and side-by-side / split-wipe MP4 comparison tool."""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from functools import cache
from pathlib import Path
from typing import Any

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]

# Cinema-dark studio palette (matching tools/sculpt_sheet.py)
BAR_BG = (16, 20, 23, 255)
SUB_BAR_BG = (22, 29, 33, 255)
BORDER_COLOR = (44, 56, 61, 255)
DIVIDER_BG = (10, 13, 15, 255)
TEXT_PRIMARY = (244, 241, 234, 255)
TEXT_MUTED = (159, 176, 182, 255)

BADGE_VERSION = {"bg": (15, 76, 110, 255), "border": (56, 189, 248, 255), "fg": (224, 242, 254, 255)}
BADGE_BEFORE = {"bg": (180, 83, 9, 255), "border": (245, 158, 11, 255), "fg": (255, 251, 235, 255)}
BADGE_AFTER = {"bg": (21, 128, 61, 255), "border": (34, 197, 94, 255), "fg": (236, 253, 245, 255)}
BADGE_NEUTRAL = {"bg": (34, 45, 51, 255), "border": (71, 88, 97, 255), "fg": (226, 232, 240, 255)}


@dataclass
class VideoInfo:
    path: Path
    width: int
    height: int
    fps_num: int
    fps_den: int
    fps: float
    nb_frames: int
    duration: float
    has_audio: bool
    audio_codec: str | None


def even(value: float, minimum: int = 2) -> int:
    return max(minimum, int(round(value / 2.0)) * 2)


@contextmanager
def quota_safe_tempdir(prefix: str = "sculpt-dailies-"):
    tmp = None
    try:
        candidate = tempfile.mkdtemp(prefix=prefix)
        probe = Path(candidate) / ".probe"
        probe.write_text("ok", encoding="utf-8")
        probe.unlink()
        tmp = candidate
    except OSError:
        if tmp:
            shutil.rmtree(tmp, ignore_errors=True)
        fallback_root = ROOT / "build/.tmp"
        fallback_root.mkdir(parents=True, exist_ok=True)
        tmp = tempfile.mkdtemp(prefix=prefix, dir=str(fallback_root))
    try:
        yield Path(tmp)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


@cache
def ffmpeg_has_drawtext() -> bool:
    try:
        proc = subprocess.run(
            ["ffmpeg", "-hide_banner", "-filters"],
            capture_output=True,
            text=True,
            check=False,
        )
        return bool(re.search(r"\bdrawtext\b", proc.stdout))
    except OSError:
        return False


def _parse_rate(rate_str: str) -> tuple[int, int, float]:
    if "/" in rate_str:
        num_s, den_s = rate_str.split("/", 1)
        num, den = int(num_s), int(den_s)
        if num > 0 and den > 0:
            return num, den, num / den
    val = float(rate_str) if rate_str else 24.0
    if val <= 0:
        return 24, 1, 24.0
    num = int(round(val * 1000))
    return num, 1000, num / 1000.0


def probe_video(path: Path) -> VideoInfo:
    if not path.is_file():
        raise FileNotFoundError(f"Video file not found: {path}")
    proc = subprocess.run(
        [
            "ffprobe",
            "-v", "error",
            "-show_streams",
            "-show_format",
            "-of", "json",
            str(path),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        raise ValueError(f"ffprobe failed for {path}: {proc.stderr.strip() or proc.stdout.strip()}")
    data = json.loads(proc.stdout)
    streams = data.get("streams", [])
    vstream = next((s for s in streams if s.get("codec_type") == "video"), None)
    if vstream is None:
        raise ValueError(f"No video stream found in {path}")
    astream = next((s for s in streams if s.get("codec_type") == "audio"), None)

    width = int(vstream["width"])
    height = int(vstream["height"])
    fps_str = vstream.get("avg_frame_rate") or vstream.get("r_frame_rate") or "24/1"
    if fps_str in ("0/0", "N/A"):
        fps_str = vstream.get("r_frame_rate") or "24/1"
    fps_num, fps_den, fps = _parse_rate(fps_str)

    duration = 0.0
    for cand in (vstream.get("duration"), data.get("format", {}).get("duration")):
        if cand and cand != "N/A":
            try:
                duration = float(cand)
                if duration > 0:
                    break
            except ValueError:
                pass

    nb_frames = 0
    raw_nb = vstream.get("nb_frames")
    if raw_nb and raw_nb != "N/A":
        try:
            nb_frames = int(raw_nb)
        except ValueError:
            nb_frames = 0
    if nb_frames <= 0 and duration > 0:
        nb_frames = max(1, int(round(duration * fps)))
    if nb_frames <= 0:
        nb_frames = 1
    if duration <= 0:
        duration = nb_frames / fps

    return VideoInfo(
        path=path.resolve(),
        width=width,
        height=height,
        fps_num=fps_num,
        fps_den=fps_den,
        fps=fps,
        nb_frames=nb_frames,
        duration=duration,
        has_audio=astream is not None,
        audio_codec=astream.get("codec_name") if astream else None,
    )


def _find_static_font(patterns: list[str], fallbacks: list[str]) -> Path | None:
    for fam in patterns:
        try:
            face = subprocess.check_output(
                ["fc-match", "-f", "%{file}", fam],
                text=True,
                stderr=subprocess.DEVNULL,
            ).strip()
            if face and Path(face).is_file() and "[" not in face and "]" not in face:
                return Path(face)
        except (OSError, subprocess.SubprocessError):
            pass
    for fb in fallbacks:
        p = Path(fb)
        if p.is_file():
            return p
    return None


@cache
def resolve_sans_font(bold: bool = False) -> Path | None:
    if bold:
        return _find_static_font(
            ["DejaVu Sans:bold", "Liberation Sans:bold", "sans-serif:bold"],
            [
                "/usr/share/fonts/dejavu-sans-fonts/DejaVuSans-Bold.ttf",
                "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
                "/usr/share/fonts/liberation-sans-fonts/LiberationSans-Bold.ttf",
            ],
        )
    return _find_static_font(
        ["DejaVu Sans:regular", "Liberation Sans:regular", "sans-serif"],
        [
            "/usr/share/fonts/dejavu-sans-fonts/DejaVuSans.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
            "/usr/share/fonts/liberation-sans-fonts/LiberationSans-Regular.ttf",
        ],
    )


@cache
def resolve_mono_font(bold: bool = True) -> Path | None:
    if bold:
        return _find_static_font(
            ["DejaVu Sans Mono:bold", "JetBrains Mono:bold", "Liberation Mono:bold", "DejaVu Sans:bold"],
            [
                "/usr/share/fonts/dejavu-sans-mono-fonts/DejaVuSansMono-Bold.ttf",
                "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf",
                "/usr/share/fonts/jetbrains-mono-fonts/JetBrainsMono-Bold.ttf",
                "/usr/share/fonts/dejavu-sans-fonts/DejaVuSans-Bold.ttf",
                "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
            ],
        )
    return _find_static_font(
        ["DejaVu Sans Mono:regular", "JetBrains Mono:regular", "Liberation Mono:regular", "DejaVu Sans"],
        [
            "/usr/share/fonts/dejavu-sans-mono-fonts/DejaVuSansMono.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
            "/usr/share/fonts/dejavu-sans-fonts/DejaVuSans.ttf",
        ],
    )


def load_pil_font(kind: str, size: int, bold: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    path = resolve_mono_font(bold=bold) if kind == "mono" else resolve_sans_font(bold=bold)
    if path is not None:
        try:
            return ImageFont.truetype(str(path), max(8, size))
        except OSError:
            pass
    return ImageFont.load_default()


def _text_size(draw: ImageDraw.ImageDraw, text: str, font: Any) -> tuple[int, int]:
    bbox = draw.textbbox((0, 0), text, font=font)
    return bbox[2] - bbox[0], bbox[3] - bbox[1]


def _truncate_text(draw: ImageDraw.ImageDraw, text: str, font: Any, max_w: int) -> str:
    if max_w <= 20:
        return ""
    if _text_size(draw, text, font)[0] <= max_w:
        return text
    ell = "..."
    lo, hi = 0, len(text)
    while lo < hi:
        mid = (lo + hi + 1) // 2
        if _text_size(draw, text[:mid] + ell, font)[0] <= max_w:
            lo = mid
        else:
            hi = mid - 1
    return (text[:lo].rstrip() + ell) if lo > 0 else ell


def _draw_pill(
    draw: ImageDraw.ImageDraw,
    x: int,
    cy: int,
    label: str,
    font: Any,
    style: dict[str, tuple[int, int, int, int]],
    pad_x: int = 8,
    pad_y: int = 3,
) -> int:
    tw, th = _text_size(draw, label, font)
    pw = tw + 2 * pad_x
    ph = th + 2 * pad_y
    y0 = cy - ph // 2
    y1 = y0 + ph
    radius = max(3, min(7, ph // 3))
    draw.rounded_rectangle([x, y0, x + pw, y1], radius=radius, fill=style["bg"], outline=style["border"], width=1)
    draw.text((x + pad_x, cy), label, font=font, fill=style["fg"], anchor="lm")
    return x + pw


def _infer_version(path: Path) -> str:
    m = re.search(r"[-_](v\d+(?:\.\d+)?)\b", path.stem, re.IGNORECASE)
    if m:
        return m.group(1).lower()
    return "v01"


def _fmt_fps(fps: float) -> str:
    if abs(fps - round(fps)) < 0.01:
        return f"{int(round(fps))}fps"
    return f"{fps:.2f}fps"


def _format_counter(frame_idx: int, total_frames: int, fps: float) -> str:
    cs = int(math.floor(frame_idx * 100.0 / max(fps, 1e-3) + 0.5))
    mins = cs // 6000
    secs = (cs // 100) % 60
    rem = cs % 100
    return f"f{frame_idx:04d}/{total_frames:04d}  {mins:02d}:{secs:02d}.{rem:02d}"


def _drawtext_counter_expr(total_frames: int, fps: float) -> str:
    # Compute integer centiseconds from frame index `n` to guarantee rollover-free MM:SS.cc
    fps_s = f"{fps:.6f}".rstrip("0").rstrip(".")
    cs = f"floor(n*100/{fps_s}+0.5)"
    mins = f"floor(({cs})/6000)"
    secs = f"mod(floor(({cs})/100),60)"
    cent = f"mod(({cs}),100)"
    return (
        f"f%{{eif\\:n\\:d\\:4}}/{total_frames:04d}  "
        f"%{{eif\\:{mins}\\:d\\:2}}\\:%{{eif\\:{secs}\\:d\\:2}}.%{{eif\\:{cent}\\:d\\:2}}"
    )


def _stage_font_file(tmp_dir: Path) -> Path | None:
    src = resolve_mono_font(bold=True) or resolve_sans_font(bold=True)
    if src is None or not src.is_file():
        return None
    dst = tmp_dir / f"counter_font{src.suffix.lower() or '.ttf'}"
    try:
        os.symlink(src, dst)
    except OSError:
        shutil.copyfile(src, dst)
    return dst


def _build_burnin_chrome(
    out_w: int,
    out_h: int,
    top_h: int,
    bot_h: int,
    shot: str,
    version: str,
    lens: str | None,
    notes: str | None,
    spec_text: str,
    counter_reserve_w: int,
    path: Path,
) -> None:
    img = Image.new("RGBA", (out_w, out_h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    # Top and bottom cinema bars
    draw.rectangle([0, 0, out_w, top_h], fill=BAR_BG)
    draw.line([(0, top_h - 1), (out_w, top_h - 1)], fill=BORDER_COLOR, width=1)

    bot_y0 = out_h - bot_h
    draw.rectangle([0, bot_y0, out_w, out_h], fill=BAR_BG)
    draw.line([(0, bot_y0), (out_w, bot_y0)], fill=BORDER_COLOR, width=1)

    pad_x = max(10, int(round(out_w * 0.014)))
    top_cy = top_h // 2
    bot_cy = bot_y0 + bot_h // 2

    title_size = max(11, min(22, int(round(top_h * 0.44))))
    badge_size = max(10, min(16, int(round(top_h * 0.34))))
    meta_size = max(9, min(15, int(round(bot_h * 0.40))))

    font_title = load_pil_font("sans", title_size, bold=True)
    font_badge = load_pil_font("mono", badge_size, bold=True)
    font_meta = load_pil_font("mono", meta_size, bold=False)
    font_meta_b = load_pil_font("sans", meta_size, bold=True)

    # Top left: DAILIES badge + version pill + shot name
    cx = pad_x
    cx = _draw_pill(draw, cx, top_cy, version, font_badge, BADGE_VERSION, pad_x=max(6, pad_x // 2), pad_y=max(2, top_h // 14))
    cx += max(8, pad_x // 2)
    avail_title = out_w - cx - counter_reserve_w - pad_x
    shot_txt = _truncate_text(draw, shot, font_title, avail_title)
    if shot_txt:
        draw.text((cx, top_cy), shot_txt, font=font_title, fill=TEXT_PRIMARY, anchor="lm")

    # Bottom right: technical spec
    spec_w, _ = _text_size(draw, spec_text, font_meta)
    spec_x = max(pad_x, out_w - pad_x - spec_w)
    draw.text((spec_x, bot_cy), spec_text, font=font_meta, fill=TEXT_MUTED, anchor="lm")

    # Bottom left: lens & notes
    left_parts: list[str] = []
    if lens:
        left_parts.append(f"LENS {lens}")
    if notes:
        left_parts.append(notes)
    if not left_parts:
        left_parts.append("STUDIO DAILIES")
    left_txt = "   ·   ".join(left_parts)
    avail_bot = spec_x - pad_x * 2
    left_txt = _truncate_text(draw, left_txt, font_meta_b, avail_bot)
    if left_txt:
        draw.text((pad_x, bot_cy), left_txt, font=font_meta_b, fill=TEXT_PRIMARY, anchor="lm")

    img.save(path)


def _build_side_chrome(
    out_w: int,
    out_h: int,
    panel_w: int,
    gap: int,
    top_h: int,
    badge_h: int,
    bot_h: int,
    title: str,
    before_label: str,
    after_label: str,
    before_name: str,
    after_name: str,
    notes: str | None,
    spec_text: str,
    counter_reserve_w: int,
    path: Path,
) -> None:
    img = Image.new("RGBA", (out_w, out_h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    # Top title bar
    draw.rectangle([0, 0, out_w, top_h], fill=BAR_BG)
    draw.line([(0, top_h - 1), (out_w, top_h - 1)], fill=BORDER_COLOR, width=1)

    # Sub-header panel strip
    sub_y0 = top_h
    sub_y1 = top_h + badge_h
    draw.rectangle([0, sub_y0, out_w, sub_y1], fill=SUB_BAR_BG)
    draw.line([(0, sub_y1 - 1), (out_w, sub_y1 - 1)], fill=BORDER_COLOR, width=1)

    # Center vertical divider spanning sub-bar + panels
    bot_y0 = out_h - bot_h
    div_x0 = panel_w
    draw.rectangle([div_x0, sub_y0, div_x0 + gap, bot_y0], fill=DIVIDER_BG)
    draw.line([(div_x0 + gap // 2, sub_y0), (div_x0 + gap // 2, bot_y0)], fill=BORDER_COLOR, width=1)

    # Bottom footer bar
    draw.rectangle([0, bot_y0, out_w, out_h], fill=BAR_BG)
    draw.line([(0, bot_y0), (out_w, bot_y0)], fill=BORDER_COLOR, width=1)

    pad_x = max(10, int(round(panel_w * 0.015)))
    top_cy = top_h // 2
    sub_cy = sub_y0 + badge_h // 2
    bot_cy = bot_y0 + bot_h // 2

    title_size = max(12, min(22, int(round(top_h * 0.44))))
    badge_size = max(10, min(15, int(round(badge_h * 0.42))))
    label_size = max(10, min(16, int(round(badge_h * 0.45))))
    meta_size = max(9, min(14, int(round(bot_h * 0.42))))

    font_title = load_pil_font("sans", title_size, bold=True)
    font_badge = load_pil_font("mono", badge_size, bold=True)
    font_label = load_pil_font("sans", label_size, bold=True)
    font_meta = load_pil_font("mono", meta_size, bold=False)

    # Top title
    avail_title = out_w - pad_x * 2 - counter_reserve_w
    t_txt = _truncate_text(draw, title, font_title, avail_title)
    if t_txt:
        draw.text((pad_x, top_cy), t_txt, font=font_title, fill=TEXT_PRIMARY, anchor="lm")

    # Left panel badge: BEFORE (amber)
    lx = pad_x
    lx = _draw_pill(draw, lx, sub_cy, "BEFORE", font_badge, BADGE_BEFORE, pad_x=8, pad_y=max(2, badge_h // 10))
    lx += 8
    l_label = _truncate_text(draw, before_label, font_label, panel_w - lx - pad_x)
    if l_label:
        draw.text((lx, sub_cy), l_label, font=font_label, fill=TEXT_PRIMARY, anchor="lm")
    bw, _ = _text_size(draw, before_name, font_meta)
    l_end = lx + (_text_size(draw, l_label, font_label)[0] if l_label else 0) + 12
    if l_end + bw + pad_x < panel_w:
        draw.text((panel_w - pad_x - bw, sub_cy), before_name, font=font_meta, fill=TEXT_MUTED, anchor="lm")

    # Right panel badge: AFTER (green)
    rx0 = panel_w + gap
    rx = rx0 + pad_x
    rx = _draw_pill(draw, rx, sub_cy, "AFTER", font_badge, BADGE_AFTER, pad_x=8, pad_y=max(2, badge_h // 10))
    rx += 8
    r_label = _truncate_text(draw, after_label, font_label, out_w - rx - pad_x)
    if r_label:
        draw.text((rx, sub_cy), r_label, font=font_label, fill=TEXT_PRIMARY, anchor="lm")
    aw, _ = _text_size(draw, after_name, font_meta)
    r_end = rx + (_text_size(draw, r_label, font_label)[0] if r_label else 0) + 12
    if r_end + aw + pad_x < out_w:
        draw.text((out_w - pad_x - aw, sub_cy), after_name, font=font_meta, fill=TEXT_MUTED, anchor="lm")

    # Bottom footer
    spec_w, _ = _text_size(draw, spec_text, font_meta)
    spec_x = max(pad_x, out_w - pad_x - spec_w)
    draw.text((spec_x, bot_cy), spec_text, font=font_meta, fill=TEXT_MUTED, anchor="lm")
    left_foot = f"SIDE-BY-SIDE COMPARE   ·   {notes}" if notes else "SIDE-BY-SIDE COMPARE   ·   DAILIES REVIEW"
    left_foot = _truncate_text(draw, left_foot, font_meta, spec_x - pad_x * 2)
    if left_foot:
        draw.text((pad_x, bot_cy), left_foot, font=font_meta, fill=TEXT_PRIMARY, anchor="lm")

    img.save(path)


def _build_split_chrome(
    out_w: int,
    out_h: int,
    top_h: int,
    badge_h: int,
    bot_h: int,
    title: str,
    before_label: str,
    after_label: str,
    notes: str | None,
    spec_text: str,
    counter_reserve_w: int,
    path: Path,
) -> None:
    img = Image.new("RGBA", (out_w, out_h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    # Top title bar
    draw.rectangle([0, 0, out_w, top_h], fill=BAR_BG)
    draw.line([(0, top_h - 1), (out_w, top_h - 1)], fill=BORDER_COLOR, width=1)

    # Sub-header split legend bar
    sub_y0 = top_h
    sub_y1 = top_h + badge_h
    draw.rectangle([0, sub_y0, out_w, sub_y1], fill=SUB_BAR_BG)
    draw.line([(0, sub_y1 - 1), (out_w, sub_y1 - 1)], fill=BORDER_COLOR, width=1)

    # Bottom footer bar
    bot_y0 = out_h - bot_h
    draw.rectangle([0, bot_y0, out_w, out_h], fill=BAR_BG)
    draw.line([(0, bot_y0), (out_w, bot_y0)], fill=BORDER_COLOR, width=1)

    pad_x = max(10, int(round(out_w * 0.015)))
    top_cy = top_h // 2
    sub_cy = sub_y0 + badge_h // 2
    bot_cy = bot_y0 + bot_h // 2

    title_size = max(11, min(22, int(round(top_h * 0.44))))
    badge_size = max(9, min(15, int(round(badge_h * 0.42))))
    label_size = max(9, min(16, int(round(badge_h * 0.44))))
    meta_size = max(9, min(14, int(round(bot_h * 0.42))))

    font_title = load_pil_font("sans", title_size, bold=True)
    font_badge = load_pil_font("mono", badge_size, bold=True)
    font_label = load_pil_font("sans", label_size, bold=True)
    font_meta = load_pil_font("mono", meta_size, bold=False)

    # Top title
    avail_title = out_w - pad_x * 2 - counter_reserve_w
    t_txt = _truncate_text(draw, title, font_title, avail_title)
    if t_txt:
        draw.text((pad_x, top_cy), t_txt, font=font_title, fill=TEXT_PRIMARY, anchor="lm")

    # Sub-header left: BEFORE (amber)
    half_w = out_w // 2
    lx = pad_x
    lx = _draw_pill(draw, lx, sub_cy, "< BEFORE", font_badge, BADGE_BEFORE, pad_x=7, pad_y=max(2, badge_h // 10))
    lx += 8
    l_label = _truncate_text(draw, before_label, font_label, max(20, half_w - lx - 48))
    if l_label:
        draw.text((lx, sub_cy), l_label, font=font_label, fill=TEXT_PRIMARY, anchor="lm")

    # Sub-header center tag (only if wide enough)
    if out_w >= 640:
        center_tag = "SPLIT WIPE"
        cw, _ = _text_size(draw, center_tag, font_badge)
        _draw_pill(draw, (out_w - cw) // 2 - 7, sub_cy, center_tag, font_badge, BADGE_NEUTRAL, pad_x=7, pad_y=max(2, badge_h // 12))

    # Sub-header right: AFTER (green)
    after_pill = "AFTER >"
    pw_txt, _ = _text_size(draw, after_pill, font_badge)
    pill_w = pw_txt + 14
    pill_x = out_w - pad_x - pill_w
    _draw_pill(draw, pill_x, sub_cy, after_pill, font_badge, BADGE_AFTER, pad_x=7, pad_y=max(2, badge_h // 10))
    r_max = max(20, pill_x - half_w - 52)
    r_label = _truncate_text(draw, after_label, font_label, r_max)
    if r_label:
        rw, _ = _text_size(draw, r_label, font_label)
        draw.text((pill_x - 8 - rw, sub_cy), r_label, font=font_label, fill=TEXT_PRIMARY, anchor="lm")

    # Bottom footer
    spec_w, _ = _text_size(draw, spec_text, font_meta)
    spec_x = max(pad_x, out_w - pad_x - spec_w)
    draw.text((spec_x, bot_cy), spec_text, font=font_meta, fill=TEXT_MUTED, anchor="lm")
    left_foot = f"ANIMATED SPLIT WIPE   ·   {notes}" if notes else "ANIMATED SPLIT WIPE   ·   BEFORE (LEFT) / AFTER (RIGHT)"
    left_foot = _truncate_text(draw, left_foot, font_meta, spec_x - pad_x * 2)
    if left_foot:
        draw.text((pad_x, bot_cy), left_foot, font=font_meta, fill=TEXT_PRIMARY, anchor="lm")

    img.save(path)


def _create_split_assets(panel_w: int, panel_h: int, mask_path: Path, bar_path: Path) -> None:
    # 2*W x H grayscale mask: left W pixels = 0 (show BEFORE), right W pixels = 255 (show AFTER)
    mask = Image.new("L", (panel_w * 2, panel_h), 0)
    mask_draw = ImageDraw.Draw(mask)
    mask_draw.rectangle([panel_w, 0, panel_w * 2, panel_h], fill=255)
    mask.save(mask_path)

    # 5px vertical wipe divider: dark | amber (before) | crisp white | green (after) | dark
    bar = Image.new("RGBA", (5, panel_h), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bar)
    bd.line([(0, 0), (0, panel_h)], fill=(10, 13, 15, 220))
    bd.line([(1, 0), (1, panel_h)], fill=(245, 158, 11, 235))
    bd.line([(2, 0), (2, panel_h)], fill=(255, 255, 255, 255))
    bd.line([(3, 0), (3, panel_h)], fill=(34, 197, 94, 235))
    bd.line([(4, 0), (4, panel_h)], fill=(10, 13, 15, 220))
    bar.save(bar_path)


def _generate_counter_strip_bytes(
    strip_w: int,
    strip_h: int,
    nb_frames: int,
    fps: float,
    font_size: int,
    pad_right: int,
):
    font = load_pil_font("mono", font_size, bold=True)
    cy = strip_h // 2
    for n in range(nb_frames):
        im = Image.new("RGBA", (strip_w, strip_h), (0, 0, 0, 0))
        dr = ImageDraw.Draw(im)
        txt = _format_counter(n, nb_frames, fps)
        tw, _ = _text_size(dr, txt, font)
        dr.text((max(0, strip_w - pad_right - tw), cy), txt, font=font, fill=TEXT_PRIMARY, anchor="lm")
        yield im.tobytes()


def _run_ffmpeg_encode(
    cmd: list[str],
    pipe_frames: Any = None,
) -> None:
    if pipe_frames is None:
        proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if proc.returncode != 0:
            raise ValueError(f"ffmpeg failed ({proc.returncode}): {proc.stderr.strip() or proc.stdout.strip()}")
        return

    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    assert proc.stdin is not None
    try:
        for chunk in pipe_frames:
            proc.stdin.write(chunk)
        proc.stdin.close()
    except BrokenPipeError:
        pass
    _, err_b = proc.communicate()
    if proc.returncode != 0:
        raise ValueError(f"ffmpeg failed ({proc.returncode}): {err_b.decode('utf-8', errors='replace').strip()}")


def _encode_args(
    audio_input_idx: int | None,
    audio_codec: str | None,
    nb_frames: int,
    fps: float,
    audio_duration: float = 0.0,
) -> list[str]:
    args: list[str] = [
        "-c:v", "libx264",
        "-preset", "medium",
        "-crf", "17",
        "-pix_fmt", "yuv420p",
        "-colorspace", "bt709",
        "-color_primaries", "bt709",
        "-color_trc", "bt709",
        "-color_range", "tv",
        "-frames:v", str(nb_frames),
        "-movflags", "+faststart",
    ]
    if audio_input_idx is not None:
        args.extend(["-map", f"{audio_input_idx}:a:0"])
        if audio_codec == "aac":
            args.extend(["-c:a", "copy"])
        else:
            args.extend(["-c:a", "aac", "-b:a", "192k", "-ar", "48000"])
        vid_dur = nb_frames / max(fps, 1e-3)
        if audio_duration > vid_dur + 0.1:
            args.extend(["-t", f"{vid_dur:.6f}"])
    else:
        args.append("-an")
    return args


def render_burnin(
    input_path: Path,
    out_path: Path,
    shot: str | None = None,
    version: str | None = None,
    lens: str | None = None,
    notes: str | None = None,
    force_pillow_counter: bool = False,
) -> dict[str, Any]:
    info = probe_video(input_path)
    vid_w = even(info.width)
    vid_h = even(info.height)
    top_h = even(max(28, min(52, int(round(vid_h * 0.064)))))
    bot_h = even(max(24, min(40, int(round(vid_h * 0.048)))))
    out_w = vid_w
    out_h = vid_h + top_h + bot_h

    shot_label = shot or info.path.stem
    ver_label = version or _infer_version(info.path)
    spec_text = f"{vid_w}x{vid_h} · {_fmt_fps(info.fps)} · BT.709"

    pad_right = max(10, int(round(out_w * 0.014)))
    counter_font_size = max(10, min(18, int(round(top_h * 0.38))))
    sample_counter = _format_counter(info.nb_frames, info.nb_frames, info.fps)
    probe_img = Image.new("RGBA", (16, 16))
    probe_draw = ImageDraw.Draw(probe_img)
    counter_w, _ = _text_size(probe_draw, sample_counter, load_pil_font("mono", counter_font_size, bold=True))
    counter_strip_w = even(min(out_w, counter_w + pad_right * 2 + 12))

    use_drawtext = (not force_pillow_counter) and ffmpeg_has_drawtext()
    out_path.parent.mkdir(parents=True, exist_ok=True)

    with quota_safe_tempdir(prefix="sculpt-burnin-") as tmp:
        chrome_png = tmp / "chrome.png"
        _build_burnin_chrome(
            out_w=out_w,
            out_h=out_h,
            top_h=top_h,
            bot_h=bot_h,
            shot=shot_label,
            version=ver_label,
            lens=lens,
            notes=notes,
            spec_text=spec_text,
            counter_reserve_w=counter_strip_w,
            path=chrome_png,
        )

        font_arg = ""
        if use_drawtext:
            staged_font = _stage_font_file(tmp)
            if staged_font is not None:
                font_arg = f"fontfile={staged_font.as_posix()}:"

        cmd = [
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(info.path),
            "-i", str(chrome_png),
        ]
        pipe_gen = None
        if not use_drawtext:
            cmd.extend([
                "-f", "rawvideo",
                "-pix_fmt", "rgba",
                "-s", f"{counter_strip_w}x{top_h}",
                "-r", f"{info.fps_num}/{info.fps_den}",
                "-i", "pipe:0",
            ])
            pipe_gen = _generate_counter_strip_bytes(
                counter_strip_w, top_h, info.nb_frames, info.fps, counter_font_size, pad_right
            )

        scale_stage = f"scale={vid_w}:{vid_h}:flags=lanczos," if (vid_w != info.width or vid_h != info.height) else ""
        fc_parts = [
            f"[0:v]{scale_stage}pad={out_w}:{out_h}:0:{top_h}:color=0x101417,setsar=1[padded]",
            "[padded][1:v]overlay=0:0:format=auto[with_chrome]",
        ]
        if use_drawtext:
            expr = _drawtext_counter_expr(info.nb_frames, info.fps)
            fc_parts.append(
                f"[with_chrome]drawtext={font_arg}text='{expr}':"
                f"fontsize={counter_font_size}:fontcolor=0xf4f1ea:"
                f"x=w-tw-{pad_right}:y=({top_h}-th)/2[vout]"
            )
        else:
            fc_parts.append(
                f"[with_chrome][2:v]overlay=x={out_w - counter_strip_w}:y=0:shortest=1:format=auto[vout]"
            )

        cmd.extend(["-filter_complex", ";".join(fc_parts), "-map", "[vout]"])
        cmd.extend(_encode_args(0 if info.has_audio else None, info.audio_codec, info.nb_frames, info.fps, info.duration))
        cmd.append(str(out_path))
        _run_ffmpeg_encode(cmd, pipe_frames=pipe_gen)

    out_info = probe_video(out_path)
    return {
        "ok": True,
        "mode": "burnin",
        "out": str(out_path.resolve()),
        "width": out_info.width,
        "height": out_info.height,
        "fps": round(out_info.fps, 3),
        "frames": out_info.nb_frames,
        "duration": round(out_info.duration, 3),
        "hasAudio": out_info.has_audio,
        "usedDrawtext": use_drawtext,
        "inputs": [str(info.path)],
    }


def render_wipe(
    before_path: Path,
    after_path: Path,
    out_path: Path,
    mode: str = "side",
    before_label: str = "v1",
    after_label: str = "v2",
    title: str | None = None,
    notes: str | None = None,
    force_pillow_counter: bool = False,
) -> dict[str, Any]:
    if mode not in ("side", "split"):
        raise ValueError(f"Unsupported wipe mode: {mode!r} (expected 'side' or 'split')")

    before_info = probe_video(before_path)
    after_info = probe_video(after_path)

    # Target panel dimensions from after (cap side-by-side panel width at 1280 for smooth HD/QHD playback)
    target_w = even(after_info.width)
    target_h = even(after_info.height)
    if mode == "side" and target_w > 1280:
        scale_ratio = 1280.0 / target_w
        target_w = 1280
        target_h = even(target_h * scale_ratio)

    fps_num, fps_den, fps = after_info.fps_num, after_info.fps_den, after_info.fps
    nb_frames = min(before_info.nb_frames, after_info.nb_frames)
    if nb_frames <= 0:
        nb_frames = max(1, after_info.nb_frames)

    top_h = even(max(30, min(52, int(round(target_h * 0.066)))))
    badge_h = even(max(24, min(36, int(round(target_h * 0.048)))))
    bot_h = even(max(24, min(34, int(round(target_h * 0.044)))))
    gap = 4 if mode == "side" else 0

    out_w = (target_w * 2 + gap) if mode == "side" else target_w
    out_h = top_h + badge_h + target_h + bot_h

    header_title = title or f"{after_info.path.stem} — Dailies Comparison"
    audio_idx: int | None = None
    audio_codec: str | None = None
    audio_dur = 0.0
    audio_tag = "NONE"
    if after_info.has_audio:
        audio_idx = 1
        audio_codec = after_info.audio_codec
        audio_dur = after_info.duration
        audio_tag = "AFTER"
    elif before_info.has_audio:
        audio_idx = 0
        audio_codec = before_info.audio_codec
        audio_dur = before_info.duration
        audio_tag = "BEFORE"

    dim_tag = f"2x{target_w}x{target_h}" if mode == "side" else f"{target_w}x{target_h}"
    spec_text = f"{dim_tag} · {_fmt_fps(fps)} · BT.709 · AUDIO: {audio_tag}"

    pad_right = max(10, int(round(target_w * 0.015)))
    counter_font_size = max(10, min(18, int(round(top_h * 0.38))))
    sample_counter = _format_counter(nb_frames, nb_frames, fps)
    probe_img = Image.new("RGBA", (16, 16))
    probe_draw = ImageDraw.Draw(probe_img)
    counter_w, _ = _text_size(probe_draw, sample_counter, load_pil_font("mono", counter_font_size, bold=True))
    counter_strip_w = even(min(out_w, counter_w + pad_right * 2 + 12))

    use_drawtext = (not force_pillow_counter) and ffmpeg_has_drawtext()
    out_path.parent.mkdir(parents=True, exist_ok=True)

    with quota_safe_tempdir(prefix="sculpt-wipe-") as tmp:
        chrome_png = tmp / "chrome.png"
        if mode == "side":
            _build_side_chrome(
                out_w=out_w,
                out_h=out_h,
                panel_w=target_w,
                gap=gap,
                top_h=top_h,
                badge_h=badge_h,
                bot_h=bot_h,
                title=header_title,
                before_label=before_label,
                after_label=after_label,
                before_name=before_info.path.name,
                after_name=after_info.path.name,
                notes=notes,
                spec_text=spec_text,
                counter_reserve_w=counter_strip_w,
                path=chrome_png,
            )
        else:
            _build_split_chrome(
                out_w=out_w,
                out_h=out_h,
                top_h=top_h,
                badge_h=badge_h,
                bot_h=bot_h,
                title=header_title,
                before_label=before_label,
                after_label=after_label,
                notes=notes,
                spec_text=spec_text,
                counter_reserve_w=counter_strip_w,
                path=chrome_png,
            )

        font_arg = ""
        if use_drawtext:
            staged_font = _stage_font_file(tmp)
            if staged_font is not None:
                font_arg = f"fontfile={staged_font.as_posix()}:"

        cmd = [
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(before_info.path),
            "-i", str(after_info.path),
            "-i", str(chrome_png),
        ]

        next_input = 3
        mask_idx = bar_idx = counter_idx = None
        if mode == "split":
            mask_png = tmp / "split_mask.png"
            bar_png = tmp / "wipe_bar.png"
            _create_split_assets(target_w, target_h, mask_png, bar_png)
            cmd.extend(["-i", str(mask_png), "-i", str(bar_png)])
            mask_idx = next_input
            bar_idx = next_input + 1
            next_input += 2

        pipe_gen = None
        if not use_drawtext:
            cmd.extend([
                "-f", "rawvideo",
                "-pix_fmt", "rgba",
                "-s", f"{counter_strip_w}x{top_h}",
                "-r", f"{fps_num}/{fps_den}",
                "-i", "pipe:0",
            ])
            counter_idx = next_input
            pipe_gen = _generate_counter_strip_bytes(
                counter_strip_w, top_h, nb_frames, fps, counter_font_size, pad_right
            )

        norm_b = (
            f"[0:v]fps={fps_num}/{fps_den},"
            f"scale={target_w}:{target_h}:force_original_aspect_ratio=decrease:flags=lanczos,"
            f"pad={target_w}:{target_h}:(ow-iw)/2:(oh-ih)/2:color=0x0a0d0f,"
            f"setsar=1,setpts=PTS-STARTPTS[b]"
        )
        norm_a = (
            f"[1:v]fps={fps_num}/{fps_den},"
            f"scale={target_w}:{target_h}:force_original_aspect_ratio=decrease:flags=lanczos,"
            f"pad={target_w}:{target_h}:(ow-iw)/2:(oh-ih)/2:color=0x0a0d0f,"
            f"setsar=1,setpts=PTS-STARTPTS[a]"
        )
        video_y = top_h + badge_h

        fc_parts = [norm_b, norm_a]
        if mode == "side":
            fc_parts.extend([
                f"[b]pad={target_w + gap}:{target_h}:0:0:color=0x0a0d0f[bpad]",
                "[bpad][a]hstack=inputs=2:shortest=1[stacked]",
                f"[stacked]pad={out_w}:{out_h}:0:{video_y}:color=0x101417,setsar=1[canvas]",
                "[canvas][2:v]overlay=0:0:format=auto[with_chrome]",
            ])
        else:
            # Sweep wipe line smoothly left-to-right from 8% to 92% (50% at mid-frame)
            denom = max(1, nb_frames - 1)
            wipe_x = f"floor({target_w}*(0.08+0.84*min(1,n/{denom})))"
            fc_parts.extend([
                f"[{mask_idx}:v]loop=loop=-1:size=1:start=0,fps={fps_num}/{fps_den},format=gray,"
                f"crop=w={target_w}:h={target_h}:x='{target_w}-{wipe_x}':y=0,setpts=PTS-STARTPTS[wmask]",
                "[a]format=rgba[a_rgba]",
                "[a_rgba][wmask]alphamerge[a_masked]",
                "[b][a_masked]overlay=0:0:shortest=1:format=auto[split_vid]",
                f"[split_vid][{bar_idx}:v]overlay=x='{wipe_x}-2':y=0:eof_action=repeat:format=auto[split_bar]",
                f"[split_bar]pad={out_w}:{out_h}:0:{video_y}:color=0x101417,setsar=1[canvas]",
                "[canvas][2:v]overlay=0:0:format=auto[with_chrome]",
            ])

        if use_drawtext:
            expr = _drawtext_counter_expr(nb_frames, fps)
            fc_parts.append(
                f"[with_chrome]drawtext={font_arg}text='{expr}':"
                f"fontsize={counter_font_size}:fontcolor=0xf4f1ea:"
                f"x=w-tw-{pad_right}:y=({top_h}-th)/2[vout]"
            )
        else:
            fc_parts.append(
                f"[with_chrome][{counter_idx}:v]overlay=x={out_w - counter_strip_w}:y=0:shortest=1:format=auto[vout]"
            )

        cmd.extend(["-filter_complex", ";".join(fc_parts), "-map", "[vout]"])
        cmd.extend(_encode_args(audio_idx, audio_codec, nb_frames, fps, audio_dur))
        cmd.append(str(out_path))
        _run_ffmpeg_encode(cmd, pipe_frames=pipe_gen)

    out_info = probe_video(out_path)
    return {
        "ok": True,
        "mode": f"wipe-{mode}",
        "out": str(out_path.resolve()),
        "width": out_info.width,
        "height": out_info.height,
        "fps": round(out_info.fps, 3),
        "frames": out_info.nb_frames,
        "duration": round(out_info.duration, 3),
        "hasAudio": out_info.has_audio,
        "audioSource": audio_tag.lower(),
        "usedDrawtext": use_drawtext,
        "inputs": [str(before_info.path), str(after_info.path)],
    }


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="sculpt_dailies.py",
        description="Render studio dailies burn-in MP4s or side-by-side / animated split-wipe comparisons.",
    )
    parser.add_argument("input", nargs="?", default=None, help="Input MP4 for single-shot dailies burn-in")
    parser.add_argument("--out", required=True, help="Output MP4 path")
    parser.add_argument("--wipe", nargs=2, metavar=("BEFORE", "AFTER"), default=None,
                        help="Compare BEFORE and AFTER MP4s side-by-side or with an animated split wipe")
    parser.add_argument("--mode", choices=["side", "split"], default="side",
                        help="Comparison mode for --wipe (default: side)")
    parser.add_argument("--shot", default=None, help="Shot name for burn-in header (default: input stem)")
    parser.add_argument("--version", default=None, help="Version badge for burn-in header (e.g. v02)")
    parser.add_argument("--lens", default=None, help="Lens annotation for burn-in footer (e.g. 35mm)")
    parser.add_argument("--notes", default=None, help="Optional reviewer notes for footer bar")
    parser.add_argument("--before-label", default="v1", help="Badge subtitle for BEFORE panel (default: v1)")
    parser.add_argument("--after-label", default="v2", help="Badge subtitle for AFTER panel (default: v2)")
    parser.add_argument("--title", default=None, help="Title banner for --wipe comparison")
    parser.add_argument("--no-drawtext", action="store_true", help="Force Pillow per-frame counter fallback")
    parser.add_argument("--json", action="store_true", help="Emit JSON summary to stdout")
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.wipe and args.input:
        parser.error("Pass either positional <input.mp4> or --wipe <before.mp4> <after.mp4>, not both")
    if not args.wipe and not args.input:
        parser.error("Provide <input.mp4> or --wipe <before.mp4> <after.mp4>")

    out_path = Path(args.out)
    if args.wipe:
        summary = render_wipe(
            before_path=Path(args.wipe[0]),
            after_path=Path(args.wipe[1]),
            out_path=out_path,
            mode=args.mode,
            before_label=args.before_label,
            after_label=args.after_label,
            title=args.title,
            notes=args.notes,
            force_pillow_counter=args.no_drawtext,
        )
    else:
        summary = render_burnin(
            input_path=Path(args.input),
            out_path=out_path,
            shot=args.shot,
            version=args.version,
            lens=args.lens,
            notes=args.notes,
            force_pillow_counter=args.no_drawtext,
        )

    if args.json:
        print(json.dumps(summary, ensure_ascii=False, indent=2))
    else:
        audio_s = "audio" if summary["hasAudio"] else "no-audio"
        print(
            f"[PASS] dailies ({summary['mode']}): {summary['out']} "
            f"({summary['width']}x{summary['height']}, {summary['frames']}f @ {summary['fps']}fps, {audio_s})"
        )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError) as err:
        print(f"sculpt_dailies: {err}", file=sys.stderr)
        sys.exit(1)
