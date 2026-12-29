"""Audio WAV reader — parses standard WAV files into float32 buffers.

Low-level binary parser for standard RIFF/WAVE files. Extracts PCM data 
into float32 arrays (-1.0 to 1.0) for synthesis and analysis.
"""
from __future__ import annotations

import struct
from dataclasses import dataclass
from pathlib import Path
from typing import Sequence


@dataclass(frozen=True)
class WavData:
    samples: Sequence[float]
    sample_rate: int
    channels: int
    bit_depth: int


def read_wav(path: str | Path) -> WavData:
    """
    Parses a 16-bit PCM WAV file and returns its data as float32 samples.
    """
    p = Path(path)
    if not p.exists():
        raise FileNotFoundError(f"WAV file not found: {p}")

    with open(p, "rb") as f:
        # 1. Header (RIFF)
        header = f.read(12)
        if header[0:4] != b"RIFF" or header[8:12] != b"WAVE":
            raise ValueError(f"Invalid WAV file (missing RIFF/WAVE header): {p}")

        # 2. Find chunks
        fmt_data = None
        pcm_samples = []
        sample_rate = 0
        channels = 0
        bit_depth = 0

        while True:
            chunk_header = f.read(8)
            if len(chunk_header) < 8:
                break
            
            chunk_id, chunk_size = struct.unpack("<4sI", chunk_header)
            
            if chunk_id == b"fmt ":
                fmt_data = f.read(chunk_size)
                # Parse fmt chunk (standard PCM)
                # wFormatTag(H), nChannels(H), nSamplesPerSec(I), nAvgBytesPerSec(I), nBlockAlign(H), wBitsPerSample(H)
                wFormatTag, channels, sample_rate, _, _, bit_depth = struct.unpack("<HHIIHH", fmt_data[:16])
                if wFormatTag != 1:
                    raise ValueError(f"Unsupported WAV format (tag {wFormatTag}); only PCM is supported.")
            elif chunk_id == b"data":
                if fmt_data is None:
                    raise ValueError("Found 'data' chunk before 'fmt ' chunk.")
                
                if bit_depth != 16:
                    raise ValueError(f"Unsupported bit depth: {bit_depth}. Only 16-bit PCM is supported.")

                # Read all frames
                num_samples = chunk_size // 2
                raw_data = f.read(chunk_size)
                # Unpack as signed short (16-bit)
                integers = struct.unpack(f"<{num_samples}h", raw_data)
                # Normalize to float32
                pcm_samples = [i / 32767.0 for i in integers]
            else:
                # Skip unknown chunks
                f.seek(chunk_size, 1)

        if not pcm_samples:
            raise ValueError(f"No audio data found in {p}")

        return WavData(
            samples=tuple(pcm_samples),
            sample_rate=sample_rate,
            channels=channels,
            bit_depth=bit_depth
        )
