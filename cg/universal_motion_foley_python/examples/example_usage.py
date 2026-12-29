import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from src.motion_foley import StereoBus, arrival

bus = StereoBus(100)
bus.place([0.5, -0.3], arrival(0, 0.343, 48000))
bus.follow([0.1]*100, 0, [(0, 0, 1), (99, 1, 0)])
print(bus.audio[:, 48])
