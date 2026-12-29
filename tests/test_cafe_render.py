"""Exercise the real café wrapper, stopping before the shot scheduler renders."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


RUNNER = Path(__file__).resolve().parents[1] / "examples/cafe/quit.sh"


class CafeDelivery(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.take = Path(temp.name).resolve()
        inputs = self.take / ".work"
        (inputs / "voices").mkdir(parents=True)
        for name in ("voices/line.wav", "mix.wav", "timing.json"):
            (inputs / name).touch()
        # Freeze the compiler arguments with a tiny stand-in player. Return
        # a distinctive status at scheduling so a full edit never starts.
        for name, script in {
            "nim": """
for arg in "$@"; do
  case $arg in -o:*) player=${arg#-o:} ;; esac
done
printf '%s\\n' "$@" > "$player.flags"
printf '#!/bin/sh\\necho "[0,2]"\\n' > "$player"
chmod +x "$player"
""",
            "python3": """
test "$1" = -B && test "$2" = examples/cafe/quit_shots.py && test "$3" = --gpu || exit 1
echo "$4 $SCULPT_HERO $SCULPT_PIPELINE $SCULPT_RESIDENT"
exit 73
""",
        }.items():
            command = self.take / name
            command.write_text("#!/bin/bash\nset -eu\n" + script)
            command.chmod(0o755)

    def route(self, *args):
        result = subprocess.run(
            ["bash", RUNNER, self.take, *args], capture_output=True, text=True,
            env={"PATH": f"{self.take}:{os.environ['PATH']}"},
        )
        self.assertEqual(result.returncode, 73, result.stderr)
        return result.stdout.splitlines()[-1]

    def test_default_and_aliases_share_a_fused_snapshot(self):
        work = self.take / "ray-query/.work"
        for args in [(), ("--gpu", "0", "1"), ("--ray-query",)]:
            self.assertEqual(self.route(*args), f"{work} 1 1 1")
        flags = (work / "play.flags").read_text().splitlines()
        for flag in ("sculptRayQuery", "quitFilm", "quitUncertainty", "quitAdaptive", "quitHoldFocus"):
            self.assertIn("-d:" + flag, flags)
        for flag in ("sculptWavefront", "sculptCompactRays", "sculptGlOnly"):
            self.assertNotIn("-d:" + flag, flags)

    def test_hybrid_preview_and_legacy_resume(self):
        work = self.take / "gpu-preview/.work"
        self.assertEqual(self.route("--gpu-preview"), f"{work} 0 0 0")
        self.assertIn("-d:sculptGlOnly", (work / "play.flags").read_text())
        work.parent.rename(self.take / "gpu")
        self.assertEqual(self.route("--gpu"), f"{self.take}/gpu/.work 0 0 0")
        self.assertEqual(self.route(), f"{self.take}/ray-query/.work 1 1 1")
