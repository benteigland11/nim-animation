#!/usr/bin/env python3
"""Sub-second non-destructive linear AOV compositor & color grader for nim_animation.

Reads an AovBundle directory (`aov_manifest.json` + `beauty.lin` + optional `depth.lin`
/ `albedo.lin`) and applies exact parity grading with `src/sculpt/aov_comp.nim`:
  - Sky-mask gain (`depth >= farSkyDepthM` or `<= 0`)
  - Depth-based Beer-Lambert aerial haze (`fog_density`, `fog_start`, `fog_color`)
  - Photographic exposure stops (`2^exposure`)
  - ASC CDL lift / gamma / gain (`pow(max(0, c * gain + lift), 1 / gamma)`)
  - Linear 18%-grey pivot contrast & Rec.709 saturation
  - Radial optical vignette
  - Multi-scale quarter-resolution separable Gaussian HDR bloom
  - Filmic AgX (or legacy ACES) display transform + exact IEC 61966-2-1 sRGB PNG export
  - Optional LookDev radiometric metering via `departments/lookdev/metrics.py`
"""
from __future__ import annotations

import argparse
import json
import math
import os
import struct
import subprocess
import sys
import tempfile
import time
from dataclasses import asdict, dataclass
from pathlib import Path

import numpy as np
from PIL import Image

DEFAULT_FAR_SKY_DEPTH_M = 1_000_000.0
VECTOR_BLUR_TILE_SIZE = 16
VECTOR_BLUR_MAX_PX = 64.0
VECTOR_BLUR_TAPS = 19


@dataclass
class CompGrade:
    exposure_stops: float = 0.0
    lift: tuple[float, float, float] = (0.0, 0.0, 0.0)
    gamma: tuple[float, float, float] = (1.0, 1.0, 1.0)
    gain: tuple[float, float, float] = (1.0, 1.0, 1.0)
    contrast: float = 1.0
    saturation: float = 1.0
    sky_gain: tuple[float, float, float] = (1.0, 1.0, 1.0)
    fog_color: tuple[float, float, float] = (0.55, 0.62, 0.72)
    fog_start_m: float = 12.0
    fog_density: float = 0.0
    bloom_strength: float = 0.04
    bloom_threshold: float = 1.2
    anamorphic_streak: float = 0.0
    streak_threshold: float = 2.5
    streak_tint: tuple[float, float, float] = (0.62, 0.78, 1.15)
    chroma_aberration: float = 0.0
    vignette: float = 0.15
    use_agx: bool = True
    diffuse_gain: tuple[float, float, float] = (1.0, 1.0, 1.0)
    specular_gain: tuple[float, float, float] = (1.0, 1.0, 1.0)
    emission_gain: tuple[float, float, float] = (1.0, 1.0, 1.0)
    vector_blur_shutter: float = 0.0
    isolate_prefix: str = ""
    isolate_gain: tuple[float, float, float] = (1.0, 1.0, 1.0)


PRESETS: dict[str, CompGrade] = {
    "neutral": CompGrade(),
    "dusk": CompGrade(
        exposure_stops=-0.35,
        lift=(-0.008, -0.004, 0.012),
        gamma=(0.96, 0.98, 1.04),
        gain=(1.06, 0.95, 0.88),
        contrast=1.12,
        saturation=1.08,
        sky_gain=(0.45, 0.55, 0.82),
        fog_color=(0.14, 0.20, 0.34),
        fog_start_m=8.0,
        fog_density=0.018,
        bloom_strength=0.08,
        bloom_threshold=1.0,
        vignette=0.26,
        use_agx=True,
    ),
    "cinema": CompGrade(
        exposure_stops=0.10,
        lift=(-0.012, -0.008, -0.003),
        gamma=(0.95, 0.97, 1.01),
        gain=(1.12, 1.05, 0.94),
        contrast=1.22,
        saturation=1.14,
        sky_gain=(0.82, 0.88, 0.98),
        fog_color=(0.42, 0.48, 0.58),
        fog_start_m=14.0,
        fog_density=0.006,
        bloom_strength=0.07,
        bloom_threshold=1.1,
        vignette=0.28,
        use_agx=True,
    ),
    "alpine": CompGrade(
        exposure_stops=0.15,
        lift=(0.0, 0.002, 0.005),
        gamma=(1.02, 1.02, 1.00),
        gain=(1.02, 1.04, 1.08),
        contrast=1.06,
        saturation=1.10,
        sky_gain=(0.90, 0.98, 1.14),
        fog_color=(0.62, 0.72, 0.88),
        fog_start_m=16.0,
        fog_density=0.008,
        bloom_strength=0.03,
        bloom_threshold=1.35,
        vignette=0.10,
        use_agx=True,
    ),
}


def parse_vec3(spec: str) -> tuple[float, float, float]:
    parts = [p.strip() for p in spec.split(",")]
    if len(parts) == 1:
        val = float(parts[0])
        if not math.isfinite(val):
            raise argparse.ArgumentTypeError(f"Non-finite value: {spec}")
        return (val, val, val)
    if len(parts) != 3:
        raise argparse.ArgumentTypeError(f"Expected R,G,B triple (got {spec!r})")
    vals = tuple(float(p) for p in parts)
    if not all(math.isfinite(v) for v in vals):
        raise argparse.ArgumentTypeError(f"Non-finite Vec3: {spec}")
    return vals  # type: ignore[return-value]


def load_lin1(path: Path) -> tuple[int, int, np.ndarray]:
    raw = path.read_bytes()
    if len(raw) < 12 or raw[:4] != b"LIN1":
        raise ValueError(f"Invalid LIN1 header: {path}")
    w, h = struct.unpack_from("<ii", raw, 4)
    expected = 12 + w * h * 12
    if w <= 0 or h <= 0 or len(raw) != expected:
        raise ValueError(f"LIN1 size mismatch in {path}: got {len(raw)}, expected {expected}")
    arr = np.frombuffer(raw, dtype="<f4", offset=12).reshape((h, w, 3)).astype(np.float32, copy=True)
    return w, h, arr


def write_lin1(path: Path, rgb: np.ndarray) -> None:
    h, w, c = rgb.shape
    if c != 3:
        raise ValueError(f"Expected (H, W, 3) array, got {rgb.shape}")
    clean = np.ascontiguousarray(rgb, dtype="<f4")
    if not np.all(np.isfinite(clean)):
        raise ValueError(f"Non-finite linear values cannot be written to {path}")
    path.parent.mkdir(parents=True, exist_ok=True)
    header = b"LIN1" + struct.pack("<ii", w, h)
    tmp_path = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    try:
        with tmp_path.open("wb") as fh:
            fh.write(header)
            fh.write(clean.tobytes())
        os.replace(tmp_path, path)
    finally:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)


def load_int32_plane(path: Path, expected_w: int, expected_h: int) -> np.ndarray:
    raw = path.read_bytes()
    expected = expected_w * expected_h * 4
    if len(raw) != expected:
        raise ValueError(f"pieceId plane size mismatch in {path}: got {len(raw)}, expected {expected}")
    return np.frombuffer(raw, dtype="<i4").reshape((expected_h, expected_w)).astype(np.int32, copy=True)


def load_crypto_bin(path: Path, expected_w: int, expected_h: int) -> tuple[np.ndarray, np.ndarray]:
    raw = path.read_bytes()
    if len(raw) < 16 or raw[:4] != b"CRP1":
        raise ValueError(f"Invalid CRP1 header: {path}")
    w, h, ranks = struct.unpack_from("<iii", raw, 4)
    n = w * h
    expected = 16 + n * ranks * 8
    if w != expected_w or h != expected_h or ranks != 3 or len(raw) != expected:
        raise ValueError(f"CRP1 size/dim mismatch in {path}: got {(w, h, ranks)} len={len(raw)}")
    ids = np.frombuffer(raw, dtype="<i4", count=n * 3, offset=16).reshape((h, w, 3)).astype(np.int32, copy=True)
    wts = (
        np.frombuffer(raw, dtype="<f4", count=n * 3, offset=16 + n * 12)
        .reshape((h, w, 3))
        .astype(np.float32, copy=True)
    )
    if not np.all(np.isfinite(wts)):
        raise ValueError(f"Non-finite Cryptomatte weights in {path}")
    return ids, wts


def extract_piece_mask(
    h: int,
    w: int,
    name_prefix: str,
    id_manifest: dict[int, str] | None,
    crypto_ids: np.ndarray | None,
    crypto_weights: np.ndarray | None,
    piece_id: np.ndarray | None,
) -> np.ndarray:
    """Anti-aliased per-pixel Cryptomatte mask in [0, 1] matching `aov_comp.extractPieceMask`."""
    mask = np.zeros((h, w), dtype=np.float32)
    if not name_prefix or not id_manifest:
        return mask
    norm_prefix = name_prefix.lstrip("/")
    if not norm_prefix:
        return mask
    matching = [
        pid
        for pid, pname in id_manifest.items()
        if pname.lstrip("/") == norm_prefix or pname.lstrip("/").startswith(norm_prefix)
    ]
    if not matching:
        return mask
    match_arr = np.array(matching, dtype=np.int32)
    if crypto_ids is not None and crypto_weights is not None:
        hits = np.isin(crypto_ids, match_arr)
        valid_w = np.where(np.isfinite(crypto_weights) & (crypto_weights > 0.0), crypto_weights, np.float32(0.0))
        mask = np.clip(np.where(hits, valid_w, np.float32(0.0)).sum(axis=-1, dtype=np.float32), np.float32(0.0), np.float32(1.0))
    elif piece_id is not None:
        mask = np.isin(piece_id, match_arr).astype(np.float32)
    return mask


def apply_tile_max_vector_blur_linear(
    img: np.ndarray,
    velocity: np.ndarray | None,
    depth: np.ndarray | None,
    far_sky_depth_m: float,
    shutter: float,
) -> np.ndarray:
    """McGuire/Guertin depth-aware Tile-Max (16x16) + Neighbor-Max VectorBlur matching `aov_comp.nim`."""
    h, w, _ = img.shape
    if shutter <= 0.0 or velocity is None or w <= 1 or h <= 1:
        return img

    sh = np.float32(shutter)
    vx = np.where(np.isfinite(velocity[..., 0]), velocity[..., 0] * sh, np.float32(0.0)).astype(np.float32)
    vy = np.where(np.isfinite(velocity[..., 1]), velocity[..., 1] * sh, np.float32(0.0)).astype(np.float32)
    spd = np.hypot(vx, vy).astype(np.float32)
    over = spd > np.float32(VECTOR_BLUR_MAX_PX)
    if np.any(over):
        scale = np.float32(VECTOR_BLUR_MAX_PX) / np.where(over, spd, np.float32(1.0))
        vx = np.where(over, vx * scale, vx)
        vy = np.where(over, vy * scale, vy)
        spd = np.minimum(spd, np.float32(VECTOR_BLUR_MAX_PX))

    global_max = float(spd.max()) if spd.size > 0 else 0.0
    if global_max <= 0.5:
        return img

    ts = VECTOR_BLUR_TILE_SIZE
    tw = (w + ts - 1) // ts
    th = (h + ts - 1) // ts
    pad_h = th * ts - h
    pad_w = tw * ts - w

    spd2 = vx * vx + vy * vy
    if pad_h > 0 or pad_w > 0:
        vx_p = np.pad(vx, ((0, pad_h), (0, pad_w)), mode="constant", constant_values=np.float32(0.0))
        vy_p = np.pad(vy, ((0, pad_h), (0, pad_w)), mode="constant", constant_values=np.float32(0.0))
        s2_p = np.pad(spd2, ((0, pad_h), (0, pad_w)), mode="constant", constant_values=np.float32(-1.0))
    else:
        vx_p, vy_p, s2_p = vx, vy, spd2

    vx_t = vx_p.reshape((th, ts, tw, ts)).transpose((0, 2, 1, 3)).reshape((th, tw, ts * ts))
    vy_t = vy_p.reshape((th, ts, tw, ts)).transpose((0, 2, 1, 3)).reshape((th, tw, ts * ts))
    s2_t = s2_p.reshape((th, ts, tw, ts)).transpose((0, 2, 1, 3)).reshape((th, tw, ts * ts))
    best_idx = np.argmax(s2_t, axis=-1)
    gy, gx = np.indices((th, tw))
    tile_vx = vx_t[gy, gx, best_idx]
    tile_vy = vy_t[gy, gx, best_idx]
    tile_s2 = np.maximum(s2_t[gy, gx, best_idx], np.float32(0.0))

    dilate_r = max(1, min(2, int(math.ceil(0.5 * global_max / float(ts)))))
    nb_vx = np.zeros((th, tw), dtype=np.float32)
    nb_vy = np.zeros((th, tw), dtype=np.float32)
    nb_s2 = np.full((th, tw), np.float32(-1.0), dtype=np.float32)
    for dy in range(-dilate_r, dilate_r + 1):
        y0_src = max(0, dy)
        y1_src = min(th, th + dy)
        y0_dst = max(0, -dy)
        y1_dst = min(th, th - dy)
        for dx in range(-dilate_r, dilate_r + 1):
            x0_src = max(0, dx)
            x1_src = min(tw, tw + dx)
            x0_dst = max(0, -dx)
            x1_dst = min(tw, tw - dx)
            cand_s2 = tile_s2[y0_src:y1_src, x0_src:x1_src]
            better = cand_s2 > nb_s2[y0_dst:y1_dst, x0_dst:x1_dst]
            nb_s2[y0_dst:y1_dst, x0_dst:x1_dst] = np.where(better, cand_s2, nb_s2[y0_dst:y1_dst, x0_dst:x1_dst])
            nb_vx[y0_dst:y1_dst, x0_dst:x1_dst] = np.where(
                better, tile_vx[y0_src:y1_src, x0_src:x1_src], nb_vx[y0_dst:y1_dst, x0_dst:x1_dst]
            )
            nb_vy[y0_dst:y1_dst, x0_dst:x1_dst] = np.where(
                better, tile_vy[y0_src:y1_src, x0_src:x1_src], nb_vy[y0_dst:y1_dst, x0_dst:x1_dst]
            )

    py = np.arange(h, dtype=np.int32) // ts
    px = np.arange(w, dtype=np.int32) // ts
    dom_vx = nb_vx[py[:, None], px[None, :]]
    dom_vy = nb_vy[py[:, None], px[None, :]]
    dom_spd = np.hypot(dom_vx, dom_vy).astype(np.float32)

    active = dom_spd > np.float32(0.5)
    if not np.any(active):
        return img

    if depth is not None:
        z_buf = np.where(np.isfinite(depth) & (depth > 0.0), depth, np.float32(far_sky_depth_m)).astype(np.float32)
    else:
        z_buf = np.ones((h, w), dtype=np.float32)

    ay, ax = np.nonzero(active)
    ax_f = ax.astype(np.float32)
    ay_f = ay.astype(np.float32)
    c_x = img[ay, ax]
    z_x = z_buf[ay, ax]
    vx_x = vx[ay, ax]
    vy_x = vy[ay, ax]
    spd_x = spd[ay, ax]
    vd_x = dom_vx[ay, ax]
    vd_y = dom_vy[ay, ax]
    dom_s = dom_spd[ay, ax]

    use_split = (spd_x > np.float32(0.5)) & (
        np.abs(vx_x * vd_x + vy_x * vd_y) < np.float32(0.85) * spd_x * dom_s
    )

    acc = np.zeros_like(c_x, dtype=np.float32)
    inv_taps = np.float32(1.0 / float(VECTOR_BLUR_TAPS))
    w_max = np.int32(w - 1)
    h_max = np.int32(h - 1)

    for k in range(VECTOR_BLUR_TAPS):
        t = np.float32(-0.5 + (float(k) + 0.5) / float(VECTOR_BLUR_TAPS))
        if (k & 1) == 1:
            ux = np.where(use_split, vx_x, vd_x)
            uy = np.where(use_split, vy_x, vd_y)
        else:
            ux = vd_x
            uy = vd_y
        off_x = t * ux
        off_y = t * uy
        dist = np.hypot(off_x, off_y).astype(np.float32)
        sx = np.clip(np.floor(ax_f + off_x + np.float32(0.5)).astype(np.int32), np.int32(0), w_max)
        sy = np.clip(np.floor(ay_f + off_y + np.float32(0.5)).astype(np.int32), np.int32(0), h_max)

        z_y = z_buf[sy, sx]
        vx_y = vx[sy, sx]
        vy_y = vy[sy, sx]
        spd_y = spd[sy, sx]

        soft_z = np.maximum(np.float32(0.05), np.float32(0.02) * np.minimum(z_x, z_y))
        f = np.clip(np.float32(1.0) - (z_y - z_x) / soft_z, np.float32(0.0), np.float32(1.0))
        b = np.clip(np.float32(1.0) - (z_x - z_y) / soft_z, np.float32(0.0), np.float32(1.0))

        cyl_y = np.where(
            spd_y > np.float32(0.5),
            np.clip(
                np.float32(1.0) - np.maximum(np.float32(0.0), dist - np.float32(0.5) * spd_y) * np.float32(2.0),
                np.float32(0.0),
                np.float32(1.0),
            ),
            np.float32(0.0),
        )
        cyl_x = np.where(
            spd_x > np.float32(0.5),
            np.clip(
                np.float32(1.0) - np.maximum(np.float32(0.0), dist - np.float32(0.5) * spd_x) * np.float32(2.0),
                np.float32(0.0),
                np.float32(1.0),
            ),
            np.float32(0.0),
        )

        denom_y = spd_y * dist
        align_y = np.where(
            (spd_y > np.float32(0.5)) & (dist > np.float32(1e-4)),
            np.clip(
                (np.abs(vx_y * off_x + vy_y * off_y) / np.where(denom_y > np.float32(1e-6), denom_y, np.float32(1.0)) - np.float32(0.5))
                * np.float32(2.0),
                np.float32(0.0),
                np.float32(1.0),
            ),
            np.float32(1.0),
        )
        denom_x = spd_x * dist
        align_x = np.where(
            (spd_x > np.float32(0.5)) & (dist > np.float32(1e-4)),
            np.clip(
                (np.abs(vx_x * off_x + vy_x * off_y) / np.where(denom_x > np.float32(1e-6), denom_x, np.float32(1.0)) - np.float32(0.5))
                * np.float32(2.0),
                np.float32(0.0),
                np.float32(1.0),
            ),
            np.float32(1.0),
        )

        alpha = np.maximum(f * (cyl_y * align_y), b * (cyl_x * align_x))
        c_y = img[sy, sx]
        acc += c_x + (c_y - c_x) * alpha[:, None]

    out = img.copy()
    out[ay, ax] = acc * inv_taps
    return out


def apply_bloom_linear(img: np.ndarray, strength: float, threshold: float) -> np.ndarray:
    """Fast 1/4-res multi-scale separable Gaussian HDR bloom matching `aov_comp.nim`."""
    if strength <= 0.0:
        return img
    h, w, _ = img.shape
    a = (w + 3) // 4
    b = (h + 3) // 4

    excess = np.maximum(img - np.float32(threshold), np.float32(0.0))
    pad_h = b * 4 - h
    pad_w = a * 4 - w
    if pad_h > 0 or pad_w > 0:
        excess = np.pad(excess, ((0, pad_h), (0, pad_w), (0, 0)), mode="constant")
    light = excess.reshape((b, 4, a, 4, 3)).sum(axis=(1, 3), dtype=np.float32) * np.float32(1.0 / 16.0)

    px = np.arange(w, dtype=np.int32)
    py = np.arange(h, dtype=np.int32)
    x0 = px // 4
    y0 = py // 4
    x1 = np.minimum(a - 1, x0 + 1)
    y1 = np.minimum(b - 1, y0 + 1)
    tx = ((px % 4).astype(np.float32) * np.float32(0.25))[None, :, None]
    ty = ((py % 4).astype(np.float32) * np.float32(0.25))[:, None, None]

    out = img.copy()
    for radius in (1, 3, 8):
        ks = np.arange(-2 * radius, 2 * radius + 1, dtype=np.float32)
        taps = np.exp(-0.5 * (ks / float(radius)) ** 2).astype(np.float32)
        taps /= taps.sum()
        half = 2 * radius

        # Horizontal separable pass with edge clamp
        padded_x = np.pad(light, ((0, 0), (half, half), (0, 0)), mode="edge")
        tmp = np.zeros_like(light)
        for idx, weight in enumerate(taps):
            tmp += padded_x[:, idx : idx + a, :] * weight

        # Vertical separable pass with edge clamp
        padded_y = np.pad(tmp, ((half, half), (0, 0), (0, 0)), mode="edge")
        light = np.zeros_like(tmp)
        for idx, weight in enumerate(taps):
            light += padded_y[idx : idx + b, :, :] * weight

        # Bilinear upsample matching Nim pixel coordinates
        row0 = light[y0][:, x0] * (np.float32(1.0) - tx) + light[y0][:, x1] * tx
        row1 = light[y1][:, x0] * (np.float32(1.0) - tx) + light[y1][:, x1] * tx
        glow = row0 * (np.float32(1.0) - ty) + row1 * ty
        out += glow * np.float32(strength)

    return out


def apply_anamorphic_streak_linear(
    img: np.ndarray,
    strength: float,
    threshold: float = 2.5,
    tint: tuple[float, float, float] = (0.62, 0.78, 1.15),
    core_span: float = 0.035,
    wing_span: float = 0.12,
) -> np.ndarray:
    """Linear-HDR two-scale horizontal anamorphic streak flare matching `optical_print.nim`."""
    if strength <= 0.0:
        return img
    h, w, _ = img.shape
    excess = np.maximum(img - np.float32(threshold), np.float32(0.0))
    if not np.any(excess > 0.0):
        return img

    core_len = max(8.0, float(w) * max(core_span, 0.001))
    wing_len = max(22.0, float(w) * max(wing_span, 0.001))
    decay_c = np.float32(math.exp(-1.0 / core_len))
    decay_w = np.float32(math.exp(-1.0 / wing_len))
    norm_c = np.float32((1.0 - float(decay_c)) / (1.0 + float(decay_c)) * 0.55)
    norm_w = np.float32((1.0 - float(decay_w)) / (1.0 + float(decay_w)) * 0.45)

    fwd_c = np.empty_like(excess)
    fwd_w = np.empty_like(excess)
    fc = np.zeros((h, 3), dtype=np.float32)
    fw = np.zeros((h, 3), dtype=np.float32)
    for x in range(w):
        s = excess[:, x, :]
        fc = fc * decay_c + s
        fw = fw * decay_w + s
        fwd_c[:, x, :] = fc
        fwd_w[:, x, :] = fw

    streak = np.empty_like(excess)
    bc = np.zeros((h, 3), dtype=np.float32)
    bw = np.zeros((h, 3), dtype=np.float32)
    for x in range(w - 1, -1, -1):
        s = excess[:, x, :]
        streak[:, x, :] = (fwd_c[:, x, :] + bc) * norm_c + (fwd_w[:, x, :] + bw) * norm_w
        bc = (bc + s) * decay_c
        bw = (bw + s) * decay_w

    # 3-tap vertical smoothing [0.25, 0.5, 0.25]
    up = np.concatenate((streak[:1, :, :], streak[:-1, :, :]), axis=0)
    dn = np.concatenate((streak[1:, :, :], streak[-1:, :, :]), axis=0)
    smooth = streak * np.float32(0.5) + (up + dn) * np.float32(0.25)

    tint_arr = np.array(tint, dtype=np.float32)
    if np.all(tint_arr == 0.0):
        tint_arr = np.array((0.62, 0.78, 1.15), dtype=np.float32)
    return img + smooth * (np.float32(strength) * tint_arr[None, None, :])


def _sample_channel_bilinear(src: np.ndarray, fx: np.ndarray, fy: np.ndarray, ch: int) -> np.ndarray:
    h, w, _ = src.shape
    cx = np.clip(fx, np.float32(0.0), np.float32(w - 1))
    cy = np.clip(fy, np.float32(0.0), np.float32(h - 1))
    x0 = np.floor(cx).astype(np.int32)
    y0 = np.floor(cy).astype(np.int32)
    x1 = np.minimum(w - 1, x0 + 1)
    y1 = np.minimum(h - 1, y0 + 1)
    tx = cx - x0.astype(np.float32)
    ty = cy - y0.astype(np.float32)
    plane = src[:, :, ch]
    top = plane[y0, x0] * (np.float32(1.0) - tx) + plane[y0, x1] * tx
    bot = plane[y1, x0] * (np.float32(1.0) - tx) + plane[y1, x1] * tx
    return top * (np.float32(1.0) - ty) + bot * ty


def apply_chroma_aberration_linear(img: np.ndarray, corner_shift_px: float) -> np.ndarray:
    """Radial edge-weighted lateral chromatic aberration matching `aov_comp.nim`."""
    h, w, _ = img.shape
    if corner_shift_px <= 0.0 or w <= 1 or h <= 1:
        return img
    cx = np.float32((w - 1) * 0.5)
    cy = np.float32((h - 1) * 0.5)
    max_r = np.float32(max(1.0, math.hypot(float(cx), float(cy))))
    inv_max_r2 = np.float32(1.0 / (float(max_r) * float(max_r)))

    xs = np.arange(w, dtype=np.float32)[None, :]
    ys = np.arange(h, dtype=np.float32)[:, None]
    dx = xs - cx
    dy = ys - cy
    r = np.sqrt(dx * dx + dy * dy)
    scale = np.float32(corner_shift_px) * r * inv_max_r2
    sx = dx * scale
    sy = dy * scale

    out = img.copy()
    out[:, :, 0] = _sample_channel_bilinear(img, xs - sx, ys - sy, 0)
    out[:, :, 2] = _sample_channel_bilinear(img, xs + sx, ys + sy, 2)
    return out


def agx_tonemap(
    rgb: np.ndarray,
    contrast: float = 1.28,
    saturation: float = 1.28,
    exposure_scale: float = 1.48,
) -> np.ndarray:
    """Exact vectorized parity with `spectral_optics_lib.agxTonemap`."""
    exp_gain = np.float32(max(0.05, exposure_scale))
    c = np.maximum(rgb, np.float32(0.0)) * exp_gain
    r, g, b = c[..., 0], c[..., 1], c[..., 2]

    v0 = np.float32(0.842479062253094) * r + np.float32(0.0784335999999992) * g + np.float32(0.0792237451477643) * b
    v1 = np.float32(0.0423282422610123) * r + np.float32(0.878468636469772) * g + np.float32(0.0791661274605434) * b
    v2 = np.float32(0.0423756549057051) * r + np.float32(0.0784336) * g + np.float32(0.879142973793104) * b
    v = np.stack((v0, v1, v2), axis=-1)

    min_ev = np.float32(-12.47393)
    max_ev = np.float32(4.026069)
    inv_range = np.float32(1.0 / (4.026069 - (-12.47393)))

    ev = np.clip(np.log2(np.maximum(v, np.float32(1e-10))), min_ev, max_ev)
    x = np.clip((ev - min_ev) * inv_range, np.float32(0.0), np.float32(1.0))

    x2 = x * x
    x4 = x2 * x2
    v = (
        np.float32(15.5) * x4 * x2
        - np.float32(40.14) * x4 * x
        + np.float32(31.96) * x4
        - np.float32(6.868) * x2 * x
        + np.float32(0.4298) * x2
        + np.float32(0.1191) * x
        - np.float32(0.00232)
    )

    o0 = np.float32(1.19687900512017) * v[..., 0] - np.float32(0.0980208811401368) * v[..., 1] - np.float32(0.0990297440797205) * v[..., 2]
    o1 = np.float32(-0.0528968517574562) * v[..., 0] + np.float32(1.15190312990417) * v[..., 1] - np.float32(0.0989611768448433) * v[..., 2]
    o2 = np.float32(-0.0529716355144438) * v[..., 0] - np.float32(0.0980434501171241) * v[..., 1] + np.float32(1.15107367264116) * v[..., 2]
    out = np.stack((o0, o1, o2), axis=-1)

    if contrast != 1.0 or saturation != 1.0:
        out = np.power(np.clip(out, np.float32(0.0), np.float32(1.0)), np.float32(max(0.2, contrast)))
        luma = (
            np.float32(0.2126) * out[..., 0]
            + np.float32(0.7152) * out[..., 1]
            + np.float32(0.0722) * out[..., 2]
        )[..., None]
        out = luma + np.float32(saturation) * (out - luma)

    out = np.clip(out, np.float32(0.0), np.float32(1.0))
    return np.power(out, np.float32(2.2))


def legacy_aces_tonemap(rgb: np.ndarray) -> np.ndarray:
    v = np.maximum(rgb, np.float32(0.0))
    return np.clip(
        v * (np.float32(2.51) * v + np.float32(0.03))
        / (v * (np.float32(2.43) * v + np.float32(0.59)) + np.float32(0.14)),
        np.float32(0.0),
        np.float32(1.0),
    )


def linear_to_srgb_u8(display_linear: np.ndarray) -> np.ndarray:
    c = np.clip(np.nan_to_num(display_linear, nan=0.0, posinf=1.0, neginf=0.0), 0.0, 1.0).astype(np.float64)
    srgb = np.where(c <= 0.0031308, 12.92 * c, 1.055 * np.power(np.maximum(c, 1e-12), 1.0 / 2.4) - 0.055)
    q = np.floor(255.0 * srgb + 0.5)
    return np.clip(q, 0.0, 255.0).astype(np.uint8)


def apply_comp_grade(
    beauty: np.ndarray,
    depth: np.ndarray | None,
    far_sky_depth_m: float,
    grade: CompGrade,
    *,
    velocity: np.ndarray | None = None,
    diffuse: np.ndarray | None = None,
    specular: np.ndarray | None = None,
    emission: np.ndarray | None = None,
    crypto_ids: np.ndarray | None = None,
    crypto_weights: np.ndarray | None = None,
    piece_id: np.ndarray | None = None,
    id_manifest: dict[int, str] | None = None,
) -> tuple[np.ndarray, np.ndarray]:
    """Execute exact non-destructive comp/grade pipeline matching `aov_comp.nim`."""
    h, w, _ = beauty.shape
    has_lpe = diffuse is not None and specular is not None and emission is not None
    diff_gain = np.array(grade.diffuse_gain, dtype=np.float32)
    spec_gain = np.array(grade.specular_gain, dtype=np.float32)
    em_gain = np.array(grade.emission_gain, dtype=np.float32)
    apply_lpe = has_lpe and not (
        np.all(diff_gain == 1.0) and np.all(spec_gain == 1.0) and np.all(em_gain == 1.0)
    )

    if apply_lpe:
        d0 = np.where(np.isfinite(diffuse) & (diffuse > 0.0), diffuse, np.float32(0.0)).astype(np.float32)
        s0 = np.where(np.isfinite(specular) & (specular > 0.0), specular, np.float32(0.0)).astype(np.float32)
        e0 = np.where(np.isfinite(emission) & (emission > 0.0), emission, np.float32(0.0)).astype(np.float32)
        c = d0 * diff_gain[None, None, :] + s0 * spec_gain[None, None, :] + e0 * em_gain[None, None, :]
    else:
        c = np.where(np.isfinite(beauty) & (beauty > 0.0), beauty, 0.0).astype(np.float32, copy=True)

    # 1b. Cryptomatte piece isolation grade
    iso_gain = np.array(grade.isolate_gain, dtype=np.float32)
    if grade.isolate_prefix and not np.all(iso_gain == 1.0):
        mask = extract_piece_mask(h, w, grade.isolate_prefix, id_manifest, crypto_ids, crypto_weights, piece_id)
        if np.any(mask > 0.0):
            c *= np.float32(1.0) + (iso_gain[None, None, :] - np.float32(1.0)) * mask[..., None]

    # 1c. Sky-mask gain & depth-based Beer-Lambert aerial haze
    if depth is not None:
        is_sky = (~np.isfinite(depth)) | (depth <= 0.0) | (depth >= far_sky_depth_m)
        sky_gain = np.array(grade.sky_gain, dtype=np.float32)
        if np.any(is_sky) and not np.all(sky_gain == 1.0):
            c[is_sky] *= sky_gain
        if grade.fog_density > 0.0:
            geom = ~is_sky
            if np.any(geom):
                fog_dist = np.maximum(depth[geom] - np.float32(grade.fog_start_m), np.float32(0.0))
                trans = np.exp(np.float32(-grade.fog_density) * fog_dist)[:, None]
                fog_col = np.array(grade.fog_color, dtype=np.float32)[None, :]
                c[geom] = fog_col + (c[geom] - fog_col) * trans

    # 1d. Depth-Aware Tile-Max VectorBlur in linear HDR space
    if grade.vector_blur_shutter > 0.0 and velocity is not None:
        c = apply_tile_max_vector_blur_linear(c, velocity, depth, far_sky_depth_m, grade.vector_blur_shutter)

    # 2. Linear photographic exposure
    exp_mult = np.float32(2.0 ** grade.exposure_stops)
    if exp_mult != 1.0:
        c *= exp_mult

    # 3. ASC CDL lift/gamma/gain
    lift = np.array(grade.lift, dtype=np.float32)
    gamma = np.maximum(np.array(grade.gamma, dtype=np.float32), np.float32(0.05))
    gain = np.array(grade.gain, dtype=np.float32)
    if not (np.all(lift == 0.0) and np.all(gamma == 1.0) and np.all(gain == 1.0)):
        c = np.maximum(c * gain[None, None, :] + lift[None, None, :], np.float32(0.0))
        if not np.all(gamma == 1.0):
            inv_gamma = (np.float32(1.0) / gamma)[None, None, :]
            c = np.power(c, inv_gamma)

    # 4. Linear 18%-grey pivot contrast & Rec.709 saturation
    if grade.contrast != 1.0:
        pos = c > 0.0
        c = np.where(
            pos,
            np.float32(0.18) * np.power(np.maximum(c, np.float32(0.0)) * np.float32(1.0 / 0.18), np.float32(grade.contrast)),
            np.float32(0.0),
        )
    if grade.saturation != 1.0:
        lum = (
            np.float32(0.2126) * c[..., 0]
            + np.float32(0.7152) * c[..., 1]
            + np.float32(0.0722) * c[..., 2]
        )[..., None]
        c = np.maximum(lum + np.float32(grade.saturation) * (c - lum), np.float32(0.0))

    # 5. Radial optical vignette
    if grade.vignette > 0.0:
        u = ((np.arange(w, dtype=np.float32) + np.float32(0.5)) * np.float32(2.0 / w) - np.float32(1.0))[None, :]
        v = (np.float32(1.0) - (np.arange(h, dtype=np.float32) + np.float32(0.5)) * np.float32(2.0 / h))[:, None]
        r2 = np.clip(np.float32(0.58) * (u * u + v * v), np.float32(0.0), np.float32(1.0))
        vig = np.clip(np.float32(1.0) - np.float32(grade.vignette) * r2, np.float32(0.0), np.float32(1.0))
        c *= vig[..., None]

    # 6. Multi-scale HDR bloom in linear space
    if grade.bloom_strength > 0.0:
        c = apply_bloom_linear(c, grade.bloom_strength, grade.bloom_threshold)

    # 7. Linear-HDR anamorphic streak flare
    if grade.anamorphic_streak > 0.0:
        c = apply_anamorphic_streak_linear(c, grade.anamorphic_streak, grade.streak_threshold, grade.streak_tint)

    # 8. Subtle radial lateral chromatic aberration in linear HDR space
    if grade.chroma_aberration > 0.0:
        c = apply_chroma_aberration_linear(c, grade.chroma_aberration)

    graded_linear = np.maximum(np.nan_to_num(c, nan=0.0, posinf=0.0, neginf=0.0), np.float32(0.0))

    # 7. Filmic AgX (or legacy ACES) display transform + sRGB 8-bit encode
    display_linear = agx_tonemap(graded_linear) if grade.use_agx else legacy_aces_tonemap(graded_linear)
    srgb_u8 = linear_to_srgb_u8(display_linear)
    return graded_linear, srgb_u8


def run_metrics(png_path: Path, lin_path: Path) -> dict:
    repo_root = Path(__file__).resolve().parent.parent
    metrics_script = repo_root / "departments" / "lookdev" / "metrics.py"
    if not metrics_script.exists():
        raise FileNotFoundError(f"LookDev metrics script not found at {metrics_script}")
    cmd = [sys.executable, str(metrics_script), "frame", str(png_path), "--linear", str(lin_path)]
    proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        raise RuntimeError(f"metrics.py failed (exit {proc.returncode}): {proc.stderr.strip()}")
    return json.loads(proc.stdout)


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        description="1-second non-destructive linear AOV comp & color grader for nim_animation"
    )
    ap.add_argument("aov_dir", type=Path, help="Directory containing aov_manifest.json and beauty.lin (+ depth.lin)")
    ap.add_argument("--out", type=Path, required=True, help="Output graded sRGB PNG path")
    ap.add_argument("--out-lin", type=Path, default=None, help="Optional output graded LIN1 linear file")
    ap.add_argument("--preset", choices=sorted(PRESETS.keys()), default="neutral", help="Baseline look preset")
    ap.add_argument("--exposure", type=float, default=None, help="Exposure shift in stops (default 0.0)")
    ap.add_argument("--lift", type=parse_vec3, default=None, help="ASC CDL lift R,G,B (default 0,0,0)")
    ap.add_argument("--gamma", type=parse_vec3, default=None, help="ASC CDL gamma R,G,B (default 1,1,1)")
    ap.add_argument("--gain", type=parse_vec3, default=None, help="ASC CDL gain R,G,B (default 1,1,1)")
    ap.add_argument("--contrast", type=float, default=None, help="Linear 18%%-grey contrast (default 1.0)")
    ap.add_argument("--saturation", type=float, default=None, help="Rec.709 saturation (default 1.0)")
    ap.add_argument("--sky-gain", type=parse_vec3, default=None, help="Sky-mask RGB gain R,G,B (default 1,1,1)")
    ap.add_argument("--fog-density", type=float, default=None, help="Beer-Lambert depth fog density (default 0.0)")
    ap.add_argument("--fog-start", type=float, default=None, help="Depth fog start distance in metres (default 12.0)")
    ap.add_argument("--fog-color", type=parse_vec3, default=None, help="Linear fog scatter RGB (default 0.55,0.62,0.72)")
    ap.add_argument("--bloom", type=float, default=None, help="Multi-scale HDR bloom strength (default 0.04)")
    ap.add_argument("--bloom-threshold", type=float, default=None, help="HDR bloom threshold (default 1.2)")
    ap.add_argument("--anamorphic-streak", type=float, default=None, help="Linear-HDR anamorphic streak flare strength (default 0.0)")
    ap.add_argument("--streak-threshold", type=float, default=None, help="Linear-HDR streak threshold (default 2.5)")
    ap.add_argument("--streak-tint", type=parse_vec3, default=None, help="Anamorphic streak RGB tint (default 0.62,0.78,1.15)")
    ap.add_argument("--chroma-aberration", type=float, default=None, help="Radial corner lateral chromatic aberration in px (default 0.0)")
    ap.add_argument("--vignette", type=float, default=None, help="Radial vignette strength (default 0.15)")
    ap.add_argument("--vector-blur", type=float, default=None, help="Depth-aware Tile-Max VectorBlur shutter scale (default 0.0; e.g. 0.5 = 180 deg)")
    ap.add_argument("--diffuse-gain", type=parse_vec3, default=None, help="Scene-linear LPE diffuse lobe RGB gain R,G,B (default 1,1,1)")
    ap.add_argument("--specular-gain", type=parse_vec3, default=None, help="Scene-linear LPE specular lobe RGB gain R,G,B (default 1,1,1)")
    ap.add_argument("--emission-gain", type=parse_vec3, default=None, help="Scene-linear LPE emission lobe RGB gain R,G,B (default 1,1,1)")
    ap.add_argument("--isolate-piece", type=str, default=None, help="Cryptomatte piece name prefix to isolate & grade")
    ap.add_argument("--isolate-gain", type=parse_vec3, default=None, help="Linear RGB gain for --isolate-piece mask R,G,B (default 1,1,1)")
    ap.add_argument("--no-agx", action="store_true", help="Use legacy ACES instead of AgX tone mapping")
    ap.add_argument("--meter", action="store_true", help="Run departments/lookdev/metrics.py on the graded output")
    ap.add_argument("--json", action="store_true", help="Print machine-readable JSON summary to stdout")
    return ap


def main(argv: list[str] | None = None) -> int:
    t0 = time.perf_counter()
    ap = build_parser()
    args = ap.parse_args(argv)

    aov_dir: Path = args.aov_dir
    if not aov_dir.is_dir():
        ap.error(f"AOV directory does not exist: {aov_dir}")

    far_sky_depth_m = DEFAULT_FAR_SKY_DEPTH_M
    beauty_name = "beauty.lin"
    depth_name = "depth.lin"
    piece_id_name = "piece_id.i32"
    velocity_name = "velocity.lin"
    diffuse_name = "diffuse.lin"
    specular_name = "specular.lin"
    emission_name = "emission.lin"
    crypto_name = "crypto.bin"
    id_manifest: dict[int, str] = {}

    manifest_path = aov_dir / "aov_manifest.json"
    if manifest_path.exists():
        meta = json.loads(manifest_path.read_text(encoding="utf-8"))
        far_sky_depth_m = float(meta.get("farSkyDepthM", DEFAULT_FAR_SKY_DEPTH_M))
        files = meta.get("files", {})
        if isinstance(files, dict):
            beauty_name = str(files.get("beauty", beauty_name))
            depth_name = str(files.get("depth", depth_name))
            piece_id_name = str(files.get("pieceId", piece_id_name))
            velocity_name = str(files.get("velocity", velocity_name))
            diffuse_name = str(files.get("diffuse", diffuse_name))
            specular_name = str(files.get("specular", specular_name))
            emission_name = str(files.get("emission", emission_name))
            crypto_name = str(files.get("crypto", crypto_name))
        raw_manifest = meta.get("idManifest", {})
        if isinstance(raw_manifest, dict):
            for k, v in raw_manifest.items():
                if isinstance(v, str):
                    try:
                        id_manifest[int(k)] = v
                    except ValueError:
                        pass

    w, h, beauty = load_lin1(aov_dir / beauty_name)
    depth: np.ndarray | None = None
    depth_path = aov_dir / depth_name
    if depth_path.exists():
        dw, dh, depth_rgb = load_lin1(depth_path)
        if (dw, dh) != (w, h):
            raise ValueError(f"depth.lin dimensions {(dw, dh)} != beauty.lin {(w, h)}")
        depth = depth_rgb[..., 0]

    velocity: np.ndarray | None = None
    vel_path = aov_dir / velocity_name
    if vel_path.exists():
        vw, vh, vel_rgb = load_lin1(vel_path)
        if (vw, vh) != (w, h):
            raise ValueError(f"velocity.lin dimensions {(vw, vh)} != beauty.lin {(w, h)}")
        velocity = vel_rgb[..., :2]

    diffuse: np.ndarray | None = None
    specular: np.ndarray | None = None
    emission: np.ndarray | None = None
    diff_path = aov_dir / diffuse_name
    spec_path = aov_dir / specular_name
    em_path = aov_dir / emission_name
    if diff_path.exists() and spec_path.exists() and em_path.exists():
        dw, dh, diffuse = load_lin1(diff_path)
        sw, sh, specular = load_lin1(spec_path)
        ew, eh, emission = load_lin1(em_path)
        if (dw, dh) != (w, h) or (sw, sh) != (w, h) or (ew, eh) != (w, h):
            raise ValueError("LPE buffer dimensions do not match beauty.lin")

    crypto_ids: np.ndarray | None = None
    crypto_weights: np.ndarray | None = None
    crypto_path = aov_dir / crypto_name
    if crypto_path.exists():
        crypto_ids, crypto_weights = load_crypto_bin(crypto_path, w, h)

    piece_id: np.ndarray | None = None
    pid_path = aov_dir / piece_id_name
    if pid_path.exists():
        piece_id = load_int32_plane(pid_path, w, h)

    base = PRESETS[args.preset]
    grade = CompGrade(
        exposure_stops=base.exposure_stops if args.exposure is None else args.exposure,
        lift=base.lift if args.lift is None else args.lift,
        gamma=base.gamma if args.gamma is None else args.gamma,
        gain=base.gain if args.gain is None else args.gain,
        contrast=base.contrast if args.contrast is None else args.contrast,
        saturation=base.saturation if args.saturation is None else args.saturation,
        sky_gain=base.sky_gain if args.sky_gain is None else args.sky_gain,
        fog_color=base.fog_color if args.fog_color is None else args.fog_color,
        fog_start_m=base.fog_start_m if args.fog_start is None else args.fog_start,
        fog_density=base.fog_density if args.fog_density is None else args.fog_density,
        bloom_strength=base.bloom_strength if args.bloom is None else args.bloom,
        bloom_threshold=base.bloom_threshold if args.bloom_threshold is None else args.bloom_threshold,
        anamorphic_streak=base.anamorphic_streak if args.anamorphic_streak is None else args.anamorphic_streak,
        streak_threshold=base.streak_threshold if args.streak_threshold is None else args.streak_threshold,
        streak_tint=base.streak_tint if args.streak_tint is None else args.streak_tint,
        chroma_aberration=base.chroma_aberration if args.chroma_aberration is None else args.chroma_aberration,
        vignette=base.vignette if args.vignette is None else args.vignette,
        use_agx=not args.no_agx,
        diffuse_gain=base.diffuse_gain if args.diffuse_gain is None else args.diffuse_gain,
        specular_gain=base.specular_gain if args.specular_gain is None else args.specular_gain,
        emission_gain=base.emission_gain if args.emission_gain is None else args.emission_gain,
        vector_blur_shutter=base.vector_blur_shutter if args.vector_blur is None else args.vector_blur,
        isolate_prefix=base.isolate_prefix if args.isolate_piece is None else args.isolate_piece,
        isolate_gain=base.isolate_gain if args.isolate_gain is None else args.isolate_gain,
    )

    graded_linear, srgb_u8 = apply_comp_grade(
        beauty,
        depth,
        far_sky_depth_m,
        grade,
        velocity=velocity,
        diffuse=diffuse,
        specular=specular,
        emission=emission,
        crypto_ids=crypto_ids,
        crypto_weights=crypto_weights,
        piece_id=piece_id,
        id_manifest=id_manifest,
    )

    out_png: Path = args.out
    out_png.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(srgb_u8, mode="RGB").save(out_png, format="PNG")

    if args.out_lin is not None:
        write_lin1(args.out_lin, graded_linear)

    grade_elapsed_ms = (time.perf_counter() - t0) * 1000.0

    metrics: dict | None = None
    if args.meter:
        if args.out_lin is not None:
            metrics = run_metrics(out_png, args.out_lin)
        else:
            with tempfile.TemporaryDirectory(prefix="sculpt_comp_") as tmpdir:
                tmp_lin = Path(tmpdir) / "graded.lin"
                write_lin1(tmp_lin, graded_linear)
                metrics = run_metrics(out_png, tmp_lin)

    total_elapsed_ms = (time.perf_counter() - t0) * 1000.0

    payload: dict = {
        "ok": True,
        "aov_dir": str(aov_dir),
        "out": str(out_png),
        "out_lin": str(args.out_lin) if args.out_lin is not None else None,
        "width": w,
        "height": h,
        "preset": args.preset,
        "has_depth": depth is not None,
        "has_velocity": velocity is not None,
        "has_lpe": diffuse is not None and specular is not None and emission is not None,
        "has_crypto": crypto_ids is not None and crypto_weights is not None,
        "far_sky_depth_m": far_sky_depth_m,
        "grade": asdict(grade),
        "grade_ms": round(grade_elapsed_ms, 2),
        "elapsed_ms": round(total_elapsed_ms, 2),
    }
    if metrics is not None:
        payload["metrics"] = metrics

    if args.json:
        print(json.dumps(payload, indent=2))
    else:
        print(
            f"[sculpt_comp] {w}x{h} preset={args.preset} grade={grade_elapsed_ms:.1f}ms "
            f"-> {out_png}"
        )
        if args.out_lin is not None:
            print(f"[sculpt_comp] linear -> {args.out_lin}")
        if metrics is not None:
            lin_m = metrics.get("linear", {})
            disp_m = metrics.get("display", {})
            print(
                f"[sculpt_comp] meter: nonfinite={lin_m.get('nonfinite')} "
                f"p50={lin_m.get('lum_p50')} dr_stops={lin_m.get('dynamic_range_stops')} "
                f"clip_w={disp_m.get('clipped_white_pct')}% clip_b={disp_m.get('clipped_black_pct')}%"
            )
    return 0


if __name__ == "__main__":
    sys.exit(main())
