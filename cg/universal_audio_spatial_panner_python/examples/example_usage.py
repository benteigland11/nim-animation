import os
import sys

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))
from src.audio_spatial_panner import SpatialPosition, get_gains, get_distance_filter

def main():
    # Example: A sound moving away from the listener
    # 1. Close and to the left
    pos_near = SpatialPosition(x=-0.5, distance=0.0)
    gains_near = get_gains(pos_near, layout="stereo")
    
    # 2. Far away and to the left
    pos_far = SpatialPosition(x=-0.5, distance=2.0)
    gains_far = get_gains(pos_far, layout="stereo")
    filter_far = get_distance_filter(2.0)
    
    print("Spatial Distance Comparison (Stereo):")
    print(f"  NEAR: {gains_near} (Crisp)")
    print(f"  FAR:  {gains_far} (Muffled @ {filter_far}Hz)")

if __name__ == "__main__":
    main()
