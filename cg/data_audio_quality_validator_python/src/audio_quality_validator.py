"""Machine-readable audio quality validation logic.

Analyzes AudioAnalysis payloads and returns structured violations for
clipping, masking, abrupt jumps, and dead air.
"""
from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Mapping, Sequence


class ViolationKind(str, Enum):
    CLIPPING = "clipping"
    MASKING = "masking"
    ABRUPT_JUMP = "abrupt_jump"
    DEAD_AIR = "dead_air"


@dataclass(frozen=True)
class Violation:
    kind: ViolationKind
    start_s: float
    end_s: float
    message: str
    severity: float  # 0..1 (1.0 = most severe)
    metadata: dict[str, Any] = field(default_factory=dict)


def check_clipping(
    analysis: Mapping[str, Any],
    threshold_db: float = -0.5
) -> list[Violation]:
    """Flag timestamps where loudness exceeds a safety ceiling."""
    loudness = analysis.get("loudness_db", [])
    hop_s = float(analysis.get("hop_s", 0.01))
    
    violations = []
    for i, db in enumerate(loudness):
        if db >= threshold_db:
            t = i * hop_s
            violations.append(Violation(
                kind=ViolationKind.CLIPPING,
                start_s=t,
                end_s=t + hop_s,
                message=f"Signal peak at {db:.2f}dB exceeds safety threshold of {threshold_db}dB",
                severity=min(1.0, (db - threshold_db) / abs(threshold_db or 1.0)),
                metadata={"db": db}
            ))
    return _merge_violations(violations)


def check_abrupt_jumps(
    analysis: Mapping[str, Any],
    threshold_db: float = 20.0,
    window_s: float = 0.05
) -> list[Violation]:
    """Flag points where loudness changes too fast (harsh transitions)."""
    loudness = analysis.get("loudness_db", [])
    hop_s = float(analysis.get("hop_s", 0.01))
    
    violations = []
    # How many hops in our window
    window_size = max(1, int(window_s / hop_s))
    
    for i in range(window_size, len(loudness)):
        diff = abs(loudness[i] - loudness[i - window_size])
        if diff > threshold_db:
            t = i * hop_s
            violations.append(Violation(
                kind=ViolationKind.ABRUPT_JUMP,
                start_s=t - window_s,
                end_s=t,
                message=f"Abrupt volume jump of {diff:.2f}dB",
                severity=min(1.0, diff / 40.0),
                metadata={"delta_db": diff}
            ))
    return _merge_violations(violations)


def check_masking(
    primary: Mapping[str, Any],
    secondary: Mapping[str, Any],
    min_separation_db: float = 15.0
) -> list[Violation]:
    """Flag spans where secondary track is too loud compared to primary (unreadable)."""
    p_loud = primary.get("loudness_db", [])
    s_loud = secondary.get("loudness_db", [])
    hop_s = float(primary.get("hop_s", 0.01))
    
    # Ensure aligned lengths for the shorter track
    n = min(len(p_loud), len(s_loud))
    violations = []
    
    for i in range(n):
        # We only care about masking when the primary (VO) is active (e.g. > -40dB)
        if p_loud[i] > -40.0:
            diff = p_loud[i] - s_loud[i]
            if diff < min_separation_db:
                t = i * hop_s
                violations.append(Violation(
                    kind=ViolationKind.MASKING,
                    start_s=t,
                    end_s=t + hop_s,
                    message=f"Primary masked by secondary (diff {diff:.2f}dB < {min_separation_db}dB)",
                    severity=min(1.0, (min_separation_db - diff) / min_separation_db),
                    metadata={"primary_db": p_loud[i], "secondary_db": s_loud[i]}
                ))
    return _merge_violations(violations)


def check_dead_air(
    analysis: Mapping[str, Any],
    max_duration_s: float = 2.0
) -> list[Violation]:
    """Flag silence spans that exceed narrative limits."""
    silences = analysis.get("silences", [])
    violations = []
    
    for s in silences:
        dur = s["end"] - s["start"]
        if dur > max_duration_s:
            violations.append(Violation(
                kind=ViolationKind.DEAD_AIR,
                start_s=s["start"],
                end_s=s["end"],
                message=f"Dead air detected: {dur:.2f}s exceeds limit of {max_duration_s}s",
                severity=min(1.0, dur / 5.0),
                metadata={"duration_s": dur}
            ))
    return violations


def _merge_violations(violations: list[Violation]) -> list[Violation]:
    """Merge contiguous or overlapping violations of the same kind."""
    if not violations:
        return []
    
    # Sort by kind then start time
    sorted_v = sorted(violations, key=lambda x: (x.kind, x.start_s))
    merged = []
    
    curr = sorted_v[0]
    for nxt in sorted_v[1:]:
        # If same kind and overlapping/touching
        if nxt.kind == curr.kind and nxt.start_s <= curr.end_s + 0.1:
            # Merge
            curr = Violation(
                kind=curr.kind,
                start_s=curr.start_s,
                end_s=max(curr.end_s, nxt.end_s),
                message=curr.message,
                severity=max(curr.severity, nxt.severity),
                metadata=curr.metadata
            )
        else:
            merged.append(curr)
            curr = nxt
    merged.append(curr)
    return merged
