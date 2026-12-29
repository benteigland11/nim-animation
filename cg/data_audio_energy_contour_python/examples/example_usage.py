"""
Example usage of Audio Energy Contour.

This file must run and exit cleanly with no user input, no network calls,
and no external services or API keys. Use fake/hardcoded data to demonstrate the API.
The widget's own declared dependencies are fine - the validator installs them first.
"""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..'))
from src.audio_energy_contour import block_rms_means, middle_peaks, three_part_energy

samples = [0.1, 0.2] * 9 + [0.8, 1.0] * 9 + [0.2, 0.1] * 9
blocks = block_rms_means(samples, 2)
energy = three_part_energy(blocks)
print(f"opening/middle/closing={energy}; middle_peaks={middle_peaks(energy, minimum_margin=0.1)}")
