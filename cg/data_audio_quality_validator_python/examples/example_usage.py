import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from src.audio_quality_validator import check_clipping, check_masking

# Mock analysis data
vo_analysis = {
    "duration_s": 5.0,
    "hop_s": 0.1,
    "loudness_db": [-40, -10, -8, -12, -45] * 10
}

bg_analysis = {
    "duration_s": 5.0,
    "hop_s": 0.1,
    "loudness_db": [-20, -15, -18, -22, -20] * 10
}

print("Running Clipping Audit...")
clipping = check_clipping(vo_analysis, threshold_db=-5.0)
for v in clipping:
    print(f"[{v.start_s:.1f}s] {v.message} (Severity: {v.severity:.2f})")

print("\nRunning Masking Audit...")
masking = check_masking(vo_analysis, bg_analysis, min_separation_db=15.0)
for v in masking:
    print(f"[{v.start_s:.1f}s - {v.end_s:.1f}s] {v.message}")
