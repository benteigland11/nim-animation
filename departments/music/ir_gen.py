"""Procedural stereo Impulse Response (IR) generator for physical acoustic spaces.

Generates smooth, diffuse stereo WAV impulse responses for ``ffmpeg afir`` convolution
without external audio downloads (e.g., an empty tiled underground subway station).
"""

from __future__ import annotations

import math
from pathlib import Path
import random
import struct
import wave


def generate_empty_subway_ir(
    out_wav: str | Path,
    sample_rate: int = 44100,
    duration_s: float = 2.4,
    seed: int = 106,
) -> Path:
    """Synthesize a smooth, realistic stereo IR of an empty tiled underground subway platform.

    Models glazed ceramic tiles, low ceiling, concrete platform, and long tunnel tail
    using diffused micro-clusters (avoiding sharp comb-filter stutter on soft plucks)
    feeding seamlessly into a warm, slightly bright underground tunnel decay (RT60 ~ 1.9s).
    """
    n = int(round(sample_rate * duration_s))
    left = [0.0] * n
    right = [0.0] * n
    rng = random.Random(seed)

    # 1. Diffused early reflection clusters (each bounce is a soft 3ms micro-burst,
    #    never a single-sample spike, so delicate nylon plucks stay smooth & natural)
    early_clusters = [
        (11.0, 0.16, 0.85, 0.65),   # close tiled wall
        (18.5, 0.15, 0.68, 0.86),   # low tiled ceiling
        (27.0, 0.13, 0.80, 0.72),   # concrete floor & bench
        (38.0, 0.12, 0.62, 0.84),   # steel column scatter
        (52.0, 0.11, 0.82, 0.64),   # opposite track tiled wall
        (68.0, 0.09, 0.66, 0.80),   # tunnel overhang
    ]
    burst_len = int(0.0035 * sample_rate)
    for d_ms, gain, pl, pr in early_clusters:
        start = int(round((d_ms / 1000.0) * sample_rate))
        for k in range(burst_len):
            idx = start + k
            if 1 <= idx < n:
                win = math.sin(math.pi * (k / float(max(1, burst_len - 1))))
                left[idx] += rng.gauss(0.0, 1.0) * win * gain * pl * 0.22
                right[idx] += rng.gauss(0.0, 1.0) * win * gain * pr * 0.22

    # 2. Seamless diffuse underground tunnel tail (starts smoothly at 14ms, RT60 ~ 1.9s)
    lp_l = 0.0
    lp_r = 0.0
    hp_l = 0.0
    hp_r = 0.0
    prev_in_l = 0.0
    prev_in_r = 0.0

    start_tail = int(0.014 * sample_rate)
    for i in range(start_tail, n):
        t = i / float(sample_rate)
        # Smooth fade-in from 14ms to 65ms
        env_in = min(1.0, (t - 0.014) / 0.051)
        # Dual-slope decay: concrete tunnel body + bright glazed-tile upper-mid sheen
        decay_body = math.exp(-3.20 * t)
        decay_tile = math.exp(-4.80 * t)

        wn_l = rng.gauss(0.0, 1.0)
        wn_r = rng.gauss(0.0, 1.0)

        # Gentle frequency-dependent damping (tiled walls stay livelier than plush halls)
        alpha_lp = 0.24 + 0.20 * math.exp(-2.2 * t)
        lp_l += alpha_lp * (wn_l - lp_l)
        lp_r += alpha_lp * (wn_r - lp_r)

        # Clean high-pass above ~110Hz so bass strings never muddy the tunnel
        hp_l = 0.984 * (hp_l + lp_l - prev_in_l)
        hp_r = 0.984 * (hp_r + lp_r - prev_in_r)
        prev_in_l = lp_l
        prev_in_r = lp_r

        # Smooth fade-out on the last 120ms so IR tail hits zero cleanly
        env_out = 1.0 if i < (n - int(0.12 * sample_rate)) else max(0.0, (n - i) / float(0.12 * sample_rate))

        left[i] += env_in * env_out * (0.14 * hp_l * decay_body + 0.032 * wn_l * decay_tile)
        right[i] += env_in * env_out * (0.14 * hp_r * decay_body + 0.032 * wn_r * decay_tile)

    # Normalize RMS-consistently (peak -4 dBFS)
    peak = max(max(abs(x) for x in left), max(abs(x) for x in right), 1e-9)
    scale = 0.63 / peak

    out = Path(out_wav)
    out.parent.mkdir(parents=True, exist_ok=True)
    frames = bytearray()
    for l_val, r_val in zip(left, right):
        il = max(-32767, min(32767, int(round(l_val * scale * 32767.0))))
        ir = max(-32767, min(32767, int(round(r_val * scale * 32767.0))))
        frames.extend(struct.pack("<hh", il, ir))

    with wave.open(str(out), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(bytes(frames))
    return out
