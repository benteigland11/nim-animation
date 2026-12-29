import sys
import unittest
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from src.motion_foley import StereoBus, arrival, propagate


class Mixing(unittest.TestCase):
    def test_time_varying_paths(self):
        click = np.zeros(96)
        click[0] = 1
        self.assertAlmostEqual(propagate(click, [(0, 0.343)], 48000)[48], 1)
        self.assertAlmostEqual(propagate(click, [(0, 0.5)], 1, speed=1)[0], 0.5)
        x = np.arange(64, dtype=float)
        np.testing.assert_array_equal(propagate(x, [(0, 0)], 10), x)
        y = propagate([x, -x], [(0, 3), (40, 13)], 10, speed=10)
        # Arrival t = e + (3 + 0.25e) during recession.
        np.testing.assert_allclose(y[:, [3, 8, 28, 53, 60]], [[0, 4, 20, 40, 47], [0, -4, -20, -40, -47]])
        z = propagate(x, [(0, 20), (40, 10)], 10, speed=10)
        np.testing.assert_allclose(z[[0, 20, 23, 50]], [0, 0, 4, 40])
        for curve in [[], [(0, -1)], [(0, 3), (1, 2)], [(2, 0), (0, 0)], [(0, np.inf)]]:
            with self.assertRaises(ValueError):
                propagate(x, curve, 10, speed=10)

    def test_arrivals(self):
        self.assertEqual(arrival(71, 3.43, 48000), 551)
        self.assertEqual(arrival(-2, 0, 44100), -2)
        with self.assertRaises(ValueError):
            arrival(0, -1, 1)

    def test_overlap_and_tail(self):
        b = StereoBus(3)
        b.place([1, 2], -1, (0.5, 1))
        b.place([1, 2, 3, 4], 0)
        b.place([1], 3)
        np.testing.assert_equal(b.audio, [[2, 2, 3], [3, 2, 3]])

    def test_edit_is_slice(self):
        full, crop = StereoBus(10), StereoBus(4, 3)
        for bus in [full, crop]:
            bus.follow(np.ones((2, 8)), 1, [(2, 1, 0), (6, 0, 1)])
            bus.place([0.25, 0.75], 6)
        np.testing.assert_equal(full.audio[:, 3:7], crop.audio)
        np.testing.assert_equal(crop.audio[:, 1], [0.5, 0.5])

    def test_reject_invalid(self):
        b = StereoBus(2)
        for keys in [[], [(0, 1, 1), (0, 0, 1)], [(0.5, 0, 1)], [(0, 0, np.nan)]]:
            with self.assertRaises(ValueError):
                b.follow([1], 0, keys)
        with self.assertRaises(ValueError):
            b.place(np.ones((3, 4)), 0)
        with self.assertRaises(ValueError):
            b.place([np.inf], 0)
