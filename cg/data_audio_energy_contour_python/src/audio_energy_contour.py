from __future__ import annotations

import math
from collections.abc import Sequence


def block_rms_means(samples: Sequence[float], block_size: int) -> list[float]:
    """Compute RMS for consecutive blocks; omit an incomplete trailing block."""
    if block_size <= 0:
        raise ValueError("block_size must be positive")
    means = []
    for start in range(0, len(samples) - block_size + 1, block_size):
        block = samples[start : start + block_size]
        means.append(math.sqrt(sum(float(value) ** 2 for value in block) / block_size))
    return means


def three_part_energy(means: Sequence[float]) -> tuple[float, float, float]:
    """Return average energy in equal-count opening, middle and closing thirds."""
    if len(means) < 3:
        raise ValueError("at least three block values are required")
    third = len(means) // 3
    parts = (means[:third], means[third : 2 * third], means[-third:])
    return tuple(sum(part) / len(part) for part in parts)


def middle_peaks(energy: Sequence[float], *, minimum_margin: float = 0.0) -> bool:
    """Whether middle energy exceeds both flanks by at least the margin."""
    if len(energy) != 3:
        raise ValueError("energy must contain opening, middle and closing values")
    if minimum_margin < 0:
        raise ValueError("minimum_margin must be non-negative")
    return energy[1] - max(energy[0], energy[2]) > minimum_margin
