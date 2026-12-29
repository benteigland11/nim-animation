from pathlib import Path
import sys
import unittest
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src/sculpt"))
from foley import Stage


class SpatialSound(unittest.TestCase):
    def test_propagated_texture(self):
        sheet = dict(samples=240, rate=48000, controls={
            "moving": [[0, 1, -1, 0.343], [96, 1, 0, 0.5145], [192, 1, 1, 0.686]]})
        stage = Stage(sheet)
        impulse = np.zeros(240)
        impulse[[0, 96]] = 1
        stage.texture("moving", impulse, lambda v: v, travel=True)
        # Zero pan at sample 96, travel time 72 samples.
        self.assertGreater(stage.mix.audio[0, 48], 0.7)
        self.assertEqual(stage.mix.audio[1, 48], 0)
        self.assertAlmostEqual(stage.mix.audio[0, 168], stage.mix.audio[1, 168])
        self.assertGreater(stage.mix.audio[1, 168], 0.3)

    def test_motion(self):
        stage = Stage(dict(samples=9, rate=48000, controls={"pass": [[0, 1, -1, 0], [8, 1, 1, 0]]}))
        stage.texture("pass", np.ones(9), lambda v: v)
        np.testing.assert_allclose(stage.mix.audio[:, [0, 4, 8]], [[1, .5, 0], [0, .5, 1]])

    def test_physical_time(self):
        hit = dict(id="tap", tick=1955, distance=0.686, pan=-1)
        stage = Stage(dict(samples=2400, rate=48000, impacts=[hit, hit]))
        stage.impacts("tap", lambda e, i: [1+i], reflections=[(0.343, 1, 0.8)])
        self.assertEqual([a["arrival"] for a in stage.arrivals], [2051, 2051])
        np.testing.assert_equal(np.nonzero(stage.mix.audio), [[0, 1], [2051, 2099]])
        self.assertAlmostEqual(stage.mix.audio[0,2051], 3*round(1/1.686,3))
