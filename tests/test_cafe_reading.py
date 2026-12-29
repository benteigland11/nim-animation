"""The review must follow the exact source and clock of the frozen player."""
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "examples/cafe/tell"))
import reading


class CafeReading(unittest.TestCase):
    def setUp(self):
        self.spec = dict(title="You Quit", inside=True, place="Café", time="morning",
                         fps=24, cuts=[0, 30, 72], lines=[4, 8], source='''\
screenplay("You Quit", 24):
  act "I":
    scene booth, "You Quit", cafe, voices:
      establish table
      Corin "You quit."
      afterLine 0.12:
        Tovin.looksAway()
        cutTo pastVale
      finish 72''')

    def test_timing_block_travels_with_camera(self):
        src, starts = reading.shot_sources(self.spec)
        self.assertEqual(starts, [3, 5])
        self.assertIn("afterLine 0.12:", src[starts[1]])
        # The earlier single-scene reading has one level of indentation.
        self.spec.update(source='''const film = scene("You Quit", cafe):
  establish table
  atFrame 30:
    close Corin''', lines=[2, 4])
        self.assertEqual(reading.shot_sources(self.spec)[1], [1, 2])

    def test_reject_stale_source(self):
        for bad in [dict(lines=[4]), dict(lines=[4, 99]), dict(lines=[8, 4]),
                    dict(cuts=[0, 30, 30]), dict(cuts=[1, 30, 72])]:
            with self.assertRaises(ValueError):
                reading.shot_sources(self.spec | bad)

    @patch.object(reading.subprocess, 'check_output')
    def test_reject_wrong_movie_clock(self, probe):
        for rate, count in [('25/1', 72), ('24/1', 73)]:
            probe.return_value = json.dumps({'streams': [dict(avg_frame_rate=rate, nb_frames=count)]})
            with self.assertRaisesRegex(ValueError, "different clocks"):
                reading.playback(self.spec, Path('.'), Path('movie.mp4'))
