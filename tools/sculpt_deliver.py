#!/usr/bin/env python3
"""Standardized BT.709 H.264 + 48 kHz AAC delivery encode and verification pipeline (`./sculpt deliver`)."""
from __future__ import annotations

import argparse
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from typing import Any

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SEQ_RE = re.compile(r"^(.*?)(\d+)\.(png|ppm)$", re.IGNORECASE)
IGNORED_NON_SEQUENCE = {"sheet.png", "preview.png", "diff.png", "contact_sheet.png"}
MOBILE_MAX_WIDTH = 1008
MOBILE_CRF = 19
THUMB_W = 168
THUMB_H = 72


@dataclass(frozen=True)
class FrameSequence:
    frames_dir: Path
    prefix: str
    ext: str
    pad_width: int
    pattern: str
    start_number: int
    frame_count: int
    files: tuple[Path, ...]


def even(value: float, minimum: int = 2) -> int:
    return max(minimum, int(round(value / 2.0)) * 2)


def resolve_path(raw: str) -> Path:
    p = Path(raw)
    if not p.is_absolute():
        cand = (Path.cwd() / p).resolve()
        if cand.exists() or not (ROOT / p).exists():
            return cand
        return (ROOT / p).resolve()
    return p.resolve()


def detect_sequence(frames_dir: Path, expected_frames: int | None = None) -> FrameSequence:
    if not frames_dir.is_dir():
        raise FileNotFoundError(f"Frames directory not found: {frames_dir}")

    groups: dict[tuple[str, str], list[tuple[int, str, Path]]] = {}
    for entry in sorted(frames_dir.iterdir()):
        if not entry.is_file():
            continue
        if entry.name.casefold() in IGNORED_NON_SEQUENCE:
            continue
        m = SEQ_RE.match(entry.name)
        if not m:
            continue
        prefix, digits, ext = m.group(1), m.group(2), m.group(3)
        groups.setdefault((prefix, ext), []).append((int(digits), digits, entry))

    if not groups:
        raise ValueError(
            f"No numbered .png or .ppm frame sequence found in {frames_dir} "
            "(expected e.g. 0000.png, frame_0000.png, or 0000.ppm)"
        )

    def rank_group(item: tuple[tuple[str, str], list[tuple[int, str, Path]]]) -> tuple[int, int, int]:
        (prefix, ext), items = item
        preferred_prefix = 2 if prefix in ("", "frame_") else (1 if prefix == "playblast_" else 0)
        preferred_ext = 1 if ext.lower() == "png" else 0
        return (len(items), preferred_prefix, preferred_ext)

    (prefix, ext), entries = max(groups.items(), key=rank_group)
    entries.sort(key=lambda t: t[0])

    by_index: dict[int, tuple[str, Path]] = {}
    for idx, digits, path in entries:
        by_index.setdefault(idx, (digits, path))

    indices = sorted(by_index)
    start_number = indices[0]
    frame_count = expected_frames if expected_frames is not None else len(indices)
    if frame_count <= 0:
        raise ValueError(f"Frame count must be positive, got {frame_count}")

    missing = [idx for idx in range(start_number, start_number + frame_count) if idx not in by_index]
    if missing:
        preview = ", ".join(str(x) for x in missing[:8])
        more = f" (+{len(missing) - 8} more)" if len(missing) > 8 else ""
        raise ValueError(
            f"Missing {len(missing)} frame(s) in {frames_dir} for range "
            f"{start_number}..{start_number + frame_count - 1}: {preview}{more}"
        )

    selected_digits = [by_index[idx][0] for idx in range(start_number, start_number + frame_count)]
    selected_files = tuple(by_index[idx][1] for idx in range(start_number, start_number + frame_count))
    digit_lengths = {len(d) for d in selected_digits}
    if len(digit_lengths) == 1:
        pad_width = next(iter(digit_lengths))
        pattern = f"{prefix}%0{pad_width}d.{ext}"
    else:
        pad_width = 0
        pattern = f"{prefix}%d.{ext}"

    return FrameSequence(
        frames_dir=frames_dir,
        prefix=prefix,
        ext=ext,
        pad_width=pad_width,
        pattern=pattern,
        start_number=start_number,
        frame_count=frame_count,
        files=selected_files,
    )


def probe_image_dims(frame_path: Path) -> tuple[int, int]:
    with Image.open(frame_path) as im:
        return int(im.width), int(im.height)


def compute_mobile_dims(src_w: int, src_h: int, max_width: int = MOBILE_MAX_WIDTH) -> tuple[int, int]:
    target_w = even(min(src_w, max_width))
    scale = target_w / float(max(1, src_w))
    target_h = even(src_h * scale)
    return target_w, target_h


def run_audio_qa(audio_path: Path) -> tuple[bool, list[dict[str, Any]] | None, str | None]:
    validator = ROOT / "departments/sound-design/validate.py"
    if not validator.is_file():
        return True, None, "Sound Design validator not found; skipped"
    proc = subprocess.run(
        [sys.executable, str(validator), str(audio_path)],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    try:
        parsed = json.loads(proc.stdout)
    except json.JSONDecodeError:
        err = (proc.stderr or proc.stdout).strip()
        return False, None, f"Sound Design validate.py failed (exit {proc.returncode}): {err}"
    passed = proc.returncode == 0 and all(bool(item.get("passed", False)) for item in parsed)
    return passed, parsed, None


def encode_mp4(
    seq: FrameSequence,
    out_path: Path,
    fps: int,
    crf: int,
    preset: str,
    audio_path: Path | None = None,
    scale_dims: tuple[int, int] | None = None,
) -> Path:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    pending_path = out_path.with_name(f".{out_path.stem}.pending{out_path.suffix}")
    if pending_path.exists():
        pending_path.unlink()

    if scale_dims is not None:
        tw, th = even(scale_dims[0]), even(scale_dims[1])
        vf = (
            f"scale={tw}:{th}:out_color_matrix=bt709:out_range=tv:flags=lanczos,"
            "setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709:range=tv,setsar=1"
        )
    else:
        vf = (
            "scale=trunc(iw/2)*2:trunc(ih/2)*2:out_color_matrix=bt709:out_range=tv:flags=lanczos,"
            "setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709:range=tv,setsar=1"
        )

    cmd = [
        "ffmpeg", "-v", "error", "-xerror", "-y",
        "-framerate", str(fps),
        "-start_number", str(seq.start_number),
        "-i", str(seq.frames_dir / seq.pattern),
    ]
    if audio_path is not None:
        cmd.extend(["-i", str(audio_path)])

    cmd.extend([
        "-frames:v", str(seq.frame_count),
        "-vf", vf,
        "-c:v", "libx264",
        "-crf", str(crf),
        "-preset", str(preset),
        "-pix_fmt", "yuv420p",
        "-colorspace", "bt709",
        "-color_trc", "bt709",
        "-color_primaries", "bt709",
        "-movflags", "+faststart",
    ])
    if audio_path is not None:
        cmd.extend(["-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2", "-shortest"])
    else:
        cmd.append("-an")
    cmd.append(str(pending_path))

    proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        if pending_path.exists():
            pending_path.unlink()
        raise RuntimeError(f"ffmpeg encode failed for {out_path.name}: {proc.stderr.strip() or proc.stdout.strip()}")
    return pending_path


def verify_mp4(
    mp4_path: Path,
    expected_frames: int,
    fps: int,
    expect_audio: bool,
    check_motion: bool,
) -> dict[str, Any]:
    errors: list[str] = []

    # 1. Full zero-error decode verification
    dec = subprocess.run(
        ["ffmpeg", "-v", "error", "-xerror", "-i", str(mp4_path), "-f", "null", "-"],
        capture_output=True,
        text=True,
        check=False,
    )
    decode_errors = 0
    if dec.returncode != 0 or dec.stderr.strip():
        decode_errors = max(1, len([ln for ln in dec.stderr.splitlines() if ln.strip()]))
        errors.append(f"ffmpeg null decode reported errors: {dec.stderr.strip() or f'exit {dec.returncode}'}")

    # 2. ffprobe stream / frame / duration / BT.709 color checks
    probe_proc = subprocess.run(
        [
            "ffprobe", "-v", "error", "-count_frames",
            "-show_streams", "-show_format", "-of", "json", str(mp4_path),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if probe_proc.returncode != 0:
        raise RuntimeError(f"ffprobe failed on {mp4_path}: {probe_proc.stderr.strip()}")
    probe = json.loads(probe_proc.stdout)
    streams = probe.get("streams", [])
    vstream = next((s for s in streams if s.get("codec_type") == "video"), None)
    astream = next((s for s in streams if s.get("codec_type") == "audio"), None)

    if vstream is None:
        raise RuntimeError(f"No video stream found in {mp4_path}")

    width = int(vstream["width"])
    height = int(vstream["height"])
    nb_read_frames = int(vstream.get("nb_read_frames") or vstream.get("nb_frames") or 0)
    avg_fps = str(vstream.get("avg_frame_rate") or "")
    v_duration = float(vstream.get("duration") or probe.get("format", {}).get("duration") or 0.0)
    expected_duration = expected_frames / float(fps)

    if vstream.get("codec_name") != "h264":
        errors.append(f"Expected h264 video codec, got {vstream.get('codec_name')!r}")
    if vstream.get("pix_fmt") != "yuv420p":
        errors.append(f"Expected yuv420p pixel format, got {vstream.get('pix_fmt')!r}")
    if nb_read_frames != expected_frames:
        errors.append(f"Expected {expected_frames} decoded video frames, got {nb_read_frames}")
    if avg_fps != f"{fps}/1":
        errors.append(f"Expected avg_frame_rate {fps}/1, got {avg_fps!r}")
    if abs(v_duration - expected_duration) > 0.05:
        errors.append(f"Video duration {v_duration:.4f}s differs from expected {expected_duration:.4f}s")

    for tag in ("color_space", "color_transfer", "color_primaries"):
        if vstream.get(tag) != "bt709":
            errors.append(f"Expected {tag}=bt709, got {vstream.get(tag)!r}")

    audio_info: dict[str, Any] | None = None
    if expect_audio:
        if astream is None:
            errors.append("Expected 48 kHz stereo AAC audio stream, but none found")
        else:
            a_codec = astream.get("codec_name")
            a_sr = int(astream.get("sample_rate") or 0)
            a_ch = int(astream.get("channels") or 0)
            a_dur = float(astream.get("duration") or 0.0)
            if a_codec != "aac":
                errors.append(f"Expected aac audio codec, got {a_codec!r}")
            if a_sr != 48000:
                errors.append(f"Expected 48000 Hz audio sample rate, got {a_sr}")
            if a_ch != 2:
                errors.append(f"Expected 2 stereo audio channels, got {a_ch}")
            if a_dur <= 0.0:
                errors.append(f"Invalid audio duration: {a_dur}")

            pcm_proc = subprocess.run(
                [
                    "ffmpeg", "-v", "error", "-xerror", "-i", str(mp4_path),
                    "-vn", "-ar", "48000", "-ac", "2", "-f", "f32le", "-",
                ],
                capture_output=True,
                check=False,
            )
            if pcm_proc.returncode != 0:
                errors.append(f"Failed decoding muxed audio stream: {pcm_proc.stderr.decode(errors='replace').strip()}")
                audio_peak = None
            else:
                pcm = np.frombuffer(pcm_proc.stdout, dtype="<f4")
                audio_peak = float(np.max(np.abs(pcm))) if pcm.size else 0.0
                if not (0.0 < audio_peak < 1.0):
                    errors.append(f"Decoded audio peak {audio_peak:.4f} out of valid range (0, 1)")
            audio_info = {
                "codec": a_codec,
                "sample_rate": a_sr,
                "channels": a_ch,
                "duration": round(a_dur, 4),
                "peak": round(audio_peak, 4) if audio_peak is not None else None,
            }

    motion_info: dict[str, Any] | None = None
    if check_motion:
        raw_proc = subprocess.run(
            [
                "ffmpeg", "-v", "error", "-xerror", "-i", str(mp4_path),
                "-an", "-vf", f"scale={THUMB_W}:{THUMB_H},format=gray",
                "-f", "rawvideo", "-",
            ],
            capture_output=True,
            check=False,
        )
        if raw_proc.returncode != 0:
            errors.append(f"Motion check decode failed: {raw_proc.stderr.decode(errors='replace').strip()}")
        else:
            buf = raw_proc.stdout
            stride = THUMB_W * THUMB_H
            decoded_count = len(buf) // stride
            if len(buf) != expected_frames * stride:
                errors.append(
                    f"Motion check decoded {len(buf)} bytes ({decoded_count} frames), "
                    f"expected {expected_frames * stride} bytes ({expected_frames} frames)"
                )
            seen: dict[bytes, int] = {}
            duplicate_frames: list[int] = []
            blocked_frames: list[int] = []
            min_mean_luma = 255.0
            min_luma_span = 255

            for idx in range(decoded_count):
                tile_bytes = buf[idx * stride : (idx + 1) * stride]
                if tile_bytes in seen:
                    duplicate_frames.append(idx)
                else:
                    seen[tile_bytes] = idx
                tile = np.frombuffer(tile_bytes, dtype=np.uint8)
                mean_luma = float(np.mean(tile))
                min_luma = int(np.min(tile))
                max_luma = int(np.max(tile))
                span = max_luma - min_luma
                if mean_luma < min_mean_luma:
                    min_mean_luma = mean_luma
                if span < min_luma_span:
                    min_luma_span = span
                # Blocked-camera near-black luminance guard (catches lens stuck inside walls/barriers)
                if max_luma < 16 or (mean_luma < 4.0 and span < 20):
                    blocked_frames.append(idx)

            unique_frames = len(seen)
            if expected_frames > 1 and unique_frames != expected_frames:
                errors.append(
                    f"Motion check failed: only {unique_frames}/{expected_frames} unique decoded frames "
                    f"(duplicates at {duplicate_frames[:8]})"
                )
            if blocked_frames:
                errors.append(
                    f"Blocked/near-black camera detected on {len(blocked_frames)} frame(s): "
                    f"{blocked_frames[:8]}"
                )
            motion_info = {
                "decoded_frames": decoded_count,
                "unique_frames": unique_frames,
                "duplicate_frames": duplicate_frames,
                "blocked_frames": blocked_frames,
                "min_mean_luma": round(min_mean_luma, 2),
                "min_luma_span": min_luma_span,
            }

    return {
        "ok": len(errors) == 0,
        "path": str(mp4_path),
        "width": width,
        "height": height,
        "fps": fps,
        "frames": nb_read_frames,
        "duration": round(v_duration, 4),
        "size_bytes": mp4_path.stat().st_size,
        "color_space": vstream.get("color_space"),
        "color_transfer": vstream.get("color_transfer"),
        "color_primaries": vstream.get("color_primaries"),
        "pix_fmt": vstream.get("pix_fmt"),
        "decode_errors": decode_errors,
        "audio": audio_info,
        "motion": motion_info,
        "errors": errors,
    }


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="sculpt_deliver.py",
        description="Encode frame sequences to verified BT.709 H.264 MP4 + optional 48 kHz stereo AAC and mobile deliverable.",
    )
    p.add_argument("frames_dir", help="Directory containing numbered .png or .ppm frames")
    p.add_argument("--out", required=True, help="Output master MP4 path")
    p.add_argument("--audio", default=None, help="Optional 48 kHz WAV audio path to mux and validate")
    p.add_argument("--fps", type=int, default=24, help="Frame rate (default: 24)")
    p.add_argument("--frames", type=int, default=None, help="Optional frame count (default: all detected frames)")
    p.add_argument("--crf", type=int, default=15, help="Master x264 CRF quality (default: 15)")
    p.add_argument("--preset", default="slow", help="x264 encoding preset (default: slow)")
    p.add_argument("--mobile", default=None, help="Optional mobile MP4 path (<= 1008 px wide, even dims, crf 19)")
    p.add_argument("--check-motion", action="store_true",
                   help="Verify decoded frame uniqueness and blocked-camera near-black luminance guard")
    p.add_argument("--clean-frames", action="store_true",
                   help="Delete source sequence frame files after all encodes and checks pass")
    p.add_argument("--json", action="store_true", help="Print structured JSON delivery report")
    return p


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    if args.fps <= 0:
        parser.error("--fps must be positive")
    if args.frames is not None and args.frames <= 0:
        parser.error("--frames must be positive")

    frames_dir = resolve_path(args.frames_dir)
    out_path = resolve_path(args.out)
    audio_path = resolve_path(args.audio) if args.audio else None
    mobile_path = resolve_path(args.mobile) if args.mobile else None

    if audio_path is not None and not audio_path.is_file():
        raise FileNotFoundError(f"Audio WAV file not found: {audio_path}")

    seq = detect_sequence(frames_dir, expected_frames=args.frames)
    src_w, src_h = probe_image_dims(seq.files[0])

    errors: list[str] = []
    audio_qa_passed = True
    audio_qa_files = None
    if audio_path is not None:
        audio_qa_passed, audio_qa_files, qa_note = run_audio_qa(audio_path)
        if not audio_qa_passed:
            errors.append(qa_note or f"Audio QA failed for {audio_path.name}")

    master_pending = encode_mp4(
        seq=seq,
        out_path=out_path,
        fps=args.fps,
        crf=args.crf,
        preset=args.preset,
        audio_path=audio_path,
        scale_dims=None,
    )
    master_report = verify_mp4(
        mp4_path=master_pending,
        expected_frames=seq.frame_count,
        fps=args.fps,
        expect_audio=audio_path is not None,
        check_motion=args.check_motion,
    )
    if not master_report["ok"]:
        errors.extend(f"master: {e}" for e in master_report["errors"])

    mobile_pending: Path | None = None
    mobile_report: dict[str, Any] | None = None
    if mobile_path is not None:
        mob_dims = compute_mobile_dims(src_w, src_h, max_width=MOBILE_MAX_WIDTH)
        mobile_pending = encode_mp4(
            seq=seq,
            out_path=mobile_path,
            fps=args.fps,
            crf=MOBILE_CRF,
            preset=args.preset,
            audio_path=audio_path,
            scale_dims=mob_dims,
        )
        mobile_report = verify_mp4(
            mp4_path=mobile_pending,
            expected_frames=seq.frame_count,
            fps=args.fps,
            expect_audio=audio_path is not None,
            check_motion=args.check_motion,
        )
        if not mobile_report["ok"]:
            errors.extend(f"mobile: {e}" for e in mobile_report["errors"])

    ok = len(errors) == 0
    if ok:
        master_pending.replace(out_path)
        master_report["path"] = str(out_path)
        if mobile_pending is not None and mobile_path is not None and mobile_report is not None:
            mobile_pending.replace(mobile_path)
            mobile_report["path"] = str(mobile_path)
    else:
        if master_pending.exists():
            master_pending.unlink()
        if mobile_pending is not None and mobile_pending.exists():
            mobile_pending.unlink()

    cleaned_frames = 0
    if ok and args.clean_frames:
        for fp in seq.files:
            if fp.is_file():
                fp.unlink()
                cleaned_frames += 1

    motion_summary = master_report.get("motion") or {}
    payload: dict[str, Any] = {
        "ok": ok,
        "frames_dir": str(frames_dir),
        "pattern": seq.pattern,
        "start_number": seq.start_number,
        "frames": seq.frame_count,
        "fps": args.fps,
        "out": str(out_path),
        "mobile": str(mobile_path) if mobile_path else None,
        "audio": str(audio_path) if audio_path else None,
        "decode_errors": master_report["decode_errors"] + (mobile_report["decode_errors"] if mobile_report else 0),
        "unique_frames": motion_summary.get("unique_frames"),
        "blocked_frames": motion_summary.get("blocked_frames", []),
        "cleaned_frames": cleaned_frames,
        "master": master_report,
        "mobile_report": mobile_report,
        "audio_qa": {"passed": audio_qa_passed, "files": audio_qa_files} if audio_path else None,
        "errors": errors,
    }

    if args.json:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        tag = "PASS" if ok else "FAIL"
        print(
            f"[{tag}] deliver {out_path.name}: {seq.frame_count} frames @ {args.fps} fps "
            f"({master_report['width']}x{master_report['height']}, BT.709, decode_errors={payload['decode_errors']})"
        )
        if args.check_motion and motion_summary:
            print(
                f"  motion: {motion_summary['unique_frames']}/{seq.frame_count} unique frames, "
                f"min_luma_mean={motion_summary['min_mean_luma']}, min_span={motion_summary['min_luma_span']}"
            )
        if mobile_report:
            print(
                f"  mobile: {mobile_path} ({mobile_report['width']}x{mobile_report['height']}, "
                f"crf={MOBILE_CRF}, decode_errors={mobile_report['decode_errors']})"
            )
        if audio_path:
            print(f"  audio:  {audio_path.name} (QA={'PASS' if audio_qa_passed else 'FAIL'})")
        if cleaned_frames:
            print(f"  clean:  removed {cleaned_frames} source frame file(s)")
        for err in errors:
            print(f"  ERROR: {err}", file=sys.stderr)

    return 0 if ok else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError) as exc:
        sys.exit(f"sculpt_deliver: {exc}")
