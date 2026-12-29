"""Sample-addressed physical sound events and linearly interpolated gain curves.

Buffers are channel-first, stereo, floating point. All timestamps are absolute
integer samples. Negative source offsets and nonzero edit windows are legal.
"""
import operator
import numpy as np


def arrival(sample: int, metres: float, rate: int, speed: float = 343.0) -> int:
    """Nearest sample of first arrival in a homogeneous medium (m/s)."""
    sample, rate = operator.index(sample), operator.index(rate)
    if rate <= 0 or not np.isfinite([metres, speed]).all() or metres < 0 or speed <= 0:
        raise ValueError("Expected nonnegative distance and positive speed and rate")
    return sample + round(metres * rate / speed)


def propagate(signal, keys, rate, speed=343.0):
    """Variable path delay for one subsonic, band-limited moving emitter.

    Keys are (emission sample, path length) pairs. Hold range beyond the
    last key. Invert the arrival map to sample both channels at the same
    emission time. The result retains the input shape and timeline.
    """
    source = np.asarray(signal, dtype=float)
    rows = np.atleast_2d(source)
    if source.ndim not in (1, 2) or rows.shape[0] not in (1, 2) or not rows.shape[1]:
        raise ValueError("Expected mono or channel-first stereo PCM")
    curve = np.asarray(keys, dtype=float)
    if curve.ndim != 2 or curve.shape[1] != 2 or not len(curve):
        raise ValueError("Expected emission times and distances")
    if not np.isfinite(curve).all() or not np.isfinite(source).all():
        raise ValueError("Nonfinite propagation inputs")
    ticks, metres = curve.T
    if not (np.diff(ticks) > 0).all() or (metres < 0).any() or (ticks != np.floor(ticks)).any():
        raise ValueError("Expected increasing integer ticks and nonnegative ranges")
    if operator.index(rate) <= 0 or not np.isfinite(speed) or speed <= 0:
        raise ValueError("Invalid propagation rate")
    delay = metres * (rate / speed)
    if (np.abs(np.diff(delay)) >= np.diff(ticks)).any():
        raise ValueError("Radial speed must be subsonic")
    samples = np.arange(rows.shape[1])
    # Interpolate delay at reception, preserving constant travel before/after keys.
    emission = samples - np.interp(samples, ticks + delay, delay)
    # Interpolate across the silent sample before the source. A distance
    # that rounds to 48.00000000000001 must not drop the first transient.
    grid = np.arange(-1, rows.shape[1])
    return np.stack([np.interp(emission, grid, np.r_[0., row]) for row in rows]).reshape(source.shape)


class StereoBus:
    """A bounded mix window. No implicit resampling, limiting or normalization."""

    def __init__(self, count: int, start: int = 0):
        if count <= 0:
            raise ValueError("Empty mix window")
        self.start = operator.index(start)
        self.audio = np.zeros((2, operator.index(count)), dtype=np.float64)

    def place(self, signal, sample: int, gains=(1., 1.)):
        """Mix a mono/stereo source starting at sample, with left/right gains."""
        self._mix(signal, sample, np.asarray(gains, dtype=float), None)

    def follow(self, signal, sample: int, keys):
        """Apply absolute (sample, left, right) keys. Hold values outside keys."""
        curve = np.asarray(keys, dtype=float)
        if curve.ndim != 2 or curve.shape[1] != 3 or not len(curve):
            raise ValueError("Expected (sample, left, right) keys")
        times = curve[:, 0]
        if not np.isfinite(curve).all() or not (times == np.floor(times)).all() or not (np.diff(times) > 0).all():
            raise ValueError("Expected finite controls with strictly increasing integer samples")
        self._mix(signal, sample, None, curve)

    def _mix(self, signal, sample, gains, curve):
        source = np.atleast_2d(np.asarray(signal, dtype=float))
        if source.ndim != 2 or source.shape[0] not in (1, 2) or not np.isfinite(source).all():
            raise ValueError("Expected finite mono or stereo samples")
        if gains is not None and (gains.shape != (2,) or not np.isfinite(gains).all()):
            raise ValueError("Expected two finite gains")
        offset = operator.index(sample) - self.start
        lo, hi = max(0, offset), min(self.audio.shape[1], offset + source.shape[1])
        if lo >= hi:
            return
        if curve is not None:
            ticks = self.start + np.arange(lo, hi)
            envelope = np.stack([np.interp(ticks, curve[:, 0], curve[:, i]) for i in (1, 2)])
        else:
            envelope = gains[:, None]
        self.audio[:, lo:hi] += source[:, lo-offset:hi-offset] * envelope
