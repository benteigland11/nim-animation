"""Render a Sculpt cue sheet against a shot's own PCM sources. Units are metres and 48 kHz ticks."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "cg"))
from universal_audio_spatial_panner_python.src.audio_spatial_panner import SpatialPosition, calculate_stereo_gains
from universal_motion_foley_python.src.motion_foley import StereoBus, arrival, propagate


def gains(level, pan, distance):
    if not -1 <= pan <= 1 or not 0 <= distance < float("inf") or not 0 <= level < float("inf"):
        raise ValueError("Invalid sound key")
    p = calculate_stereo_gains(SpatialPosition(x=pan, distance=distance))
    return p["FL"] * level, p["FR"] * level


class Stage:
    """Direct paths, optional discrete reflections and moving emitters."""

    def __init__(self, sheet):
        if sheet["rate"] != 48000:
            raise ValueError("Expected 48 kHz")
        self.sheet = sheet
        self.mix = StereoBus(sheet["samples"])
        self.arrivals = []

    def impacts(self, name, source, reflections=()):
        """source(event, variation_index) returns mono or stereo PCM scaled by impulse.
        Each reflection is (additional path in metres, pan, gain).
        """
        events = [e for e in self.sheet["impacts"] if e["id"] == name]
        for i, e in enumerate(events):
            wave = source(e, i)
            for extra, pan, gain in [(0, e["pan"], 1), *reflections]:
                if extra < 0:
                    raise ValueError("Negative reflected path")
                d = e["distance"] + extra
                sample = arrival(e["tick"], d, self.sheet["rate"])
                self.mix.place(wave, sample, gains(gain, pan, d))
                if extra == 0:
                    self.arrivals.append(dict(id=name, tick=e["tick"], arrival=sample))

    def texture(self, name, sound, response, *, travel=False):
        """Apply pan and gain at emission. Optionally delay the modulated source by range."""
        track = self.sheet["controls"][name]
        keys = [(t, *gains(response(v), pan, d)) for t, v, pan, d in track]
        if not travel:
            self.mix.follow(sound, 0, keys)
            return
        source = StereoBus(self.sheet["samples"])
        source.follow(sound, 0, keys)
        path = [(t, d) for t, _, _, d in track]
        self.mix.place(propagate(source.audio, path, self.sheet["rate"]), 0)
