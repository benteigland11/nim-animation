import pytest
from src.audio_quality_validator import (
    check_clipping, check_masking, check_abrupt_jumps, check_dead_air, ViolationKind
)

def test_check_clipping():
    analysis = {
        "duration_s": 1.0,
        "hop_s": 0.1,
        "loudness_db": [-10, -5, 0.5, -2, -1, 0.1, -10]
    }
    # 0.5 at 0.2s, 0.1 at 0.5s. Distance 0.3s. 
    # Merge gap is 0.1s, so they should NOT merge if we use a strict gap.
    violations = check_clipping(analysis, threshold_db=-0.5)
    assert len(violations) == 2
    assert violations[0].kind == ViolationKind.CLIPPING
    assert violations[0].start_s == pytest.approx(0.2)
    assert violations[1].start_s == pytest.approx(0.5)

def test_check_masking():
    primary = {
        "hop_s": 0.1,
        "loudness_db": [-10, -10, -10]
    }
    secondary = {
        "hop_s": 0.1,
        "loudness_db": [-30, -12, -30] # Gap is 20, 2, 20
    }
    violations = check_masking(primary, secondary, min_separation_db=15)
    assert len(violations) == 1
    assert violations[0].start_s == pytest.approx(0.1)

def test_check_abrupt_jumps():
    analysis = {
        "hop_s": 0.01,
        "loudness_db": [-40] * 10 + [-10] * 10 # Jump at index 10
    }
    violations = check_abrupt_jumps(analysis, threshold_db=20)
    assert len(violations) == 1
    assert violations[0].kind == ViolationKind.ABRUPT_JUMP

def test_check_dead_air():
    analysis = {
        "silences": [{"start": 1.0, "end": 5.0}]
    }
    violations = check_dead_air(analysis, max_duration_s=2.0)
    assert len(violations) == 1
    assert violations[0].kind == ViolationKind.DEAD_AIR
    assert violations[0].metadata["duration_s"] == 4.0
