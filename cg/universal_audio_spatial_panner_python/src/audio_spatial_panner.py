"""Audio spatial panner — translates 3D coordinates into channel gains and distance filters.

Provides constant-power panning logic and physics-based distance 
attenuation for multiple speaker layouts (Stereo, 5.1).
Coordinates are normalized from -1.0 to 1.0.
X: -1.0 (Left) to 1.0 (Right)
Y: -1.0 (Front) to 1.0 (Back)
Z: -1.0 (Top) to 1.0 (Bottom)
Distance: 0.0 (Listener position) to 1.0+ (Infinite distance)
"""
from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Mapping


@dataclass(frozen=True)
class SpatialPosition:
    x: float = 0.0      # Left <-> Right
    y: float = -1.0     # Front <-> Back (Default to front)
    z: float = 0.0      # Top <-> Bottom
    distance: float = 0.0 # Distance from listener (0.0 to 1.0+)


def calculate_stereo_gains(pos: SpatialPosition) -> dict[str, float]:
    """Calculates constant-power gains for a stereo layout."""
    # Clamp x to [-1, 1]
    x = max(-1.0, min(1.0, pos.x))
    
    # Constant power panning law
    # angle in radians from 0 (left) to pi/2 (right)
    angle = (x + 1.0) * (math.pi / 4.0)
    
    # Distance attenuation (Inverse square law approximation)
    # Gain = 1 / (d + 1)
    dist_gain = 1.0 / (pos.distance + 1.0)
    
    return {
        "FL": round(math.cos(angle) * dist_gain, 3),
        "FR": round(math.sin(angle) * dist_gain, 3)
    }


def calculate_51_gains(pos: SpatialPosition) -> dict[str, float]:
    """Calculates gains for a 5.1 surround layout (FL, FR, FC, LFE, SL, SR)."""
    x = max(-1.0, min(1.0, pos.x))
    y = max(-1.0, min(1.0, pos.y))
    
    # Simple 2D Panning logic for 5.1
    # 1. Horizontal Panning (X)
    angle_x = (x + 1.0) * (math.pi / 4.0)
    gain_l = math.cos(angle_x)
    gain_r = math.sin(angle_x)
    
    # 2. Front/Back Panning (Y)
    angle_y = (y + 1.0) * (math.pi / 4.0)
    front_weight = math.cos(angle_y)
    rear_weight = math.sin(angle_y)
    
    # 3. Distance Attenuation
    dist_gain = 1.0 / (pos.distance + 1.0)
    
    # 4. Combine
    gains = {
        "FL": gain_l * front_weight * dist_gain,
        "FR": gain_r * front_weight * dist_gain,
        "FC": 0.0, 
        "LFE": 0.1 * dist_gain,
        "SL": gain_l * rear_weight * dist_gain,
        "SR": gain_r * rear_weight * dist_gain
    }
    
    # 5. Hard center bleed (if near center-front)
    if y < -0.5:
        center_weight = (1.0 - abs(x)) * (abs(y) - 0.5) * 2.0 * dist_gain
        gains["FC"] = max(0.0, center_weight)
        
    return {k: round(v, 3) for k, v in gains.items()}


def get_gains(pos: SpatialPosition, layout: str = "stereo") -> dict[str, float]:
    """Universal gain resolver for a given layout."""
    if layout == "5.1":
        return calculate_51_gains(pos)
    return calculate_stereo_gains(pos)


def get_distance_filter(distance: float, sample_rate: int = 44100) -> float:
    """
    Returns a recommended low-pass cutoff frequency in Hz based on distance.
    Simulates air absorption (high frequencies are absorbed faster than low).
    
    distance 0.0: 20,000Hz (no filtering)
    distance 1.0: ~5,000Hz (muffled)
    """
    if distance <= 0:
        return float(sample_rate // 2)
        
    # Exponential decay of high frequencies
    # f = 20000 * 0.2^d
    cutoff = 20000.0 * (0.2 ** distance)
    return max(200.0, round(cutoff, 1))
