"""The builder must never hand back an old program. Changes each kind of file a build reads."""
from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import sculpt_build

MAIN = '''import part
type Pair = tuple[a, b: int]
let p: Pair = (scale(3), 1)
echo "main ", p.a + p.b, " ", twice(5), " ", words, " ", kind(1.0)
'''
PART = '''import std/[macros, strutils]
const words* = staticRead("words.txt").strip
func scale*(x: int): int = x * 10
macro twice*(x: untyped): untyped = quote do: `x` * 2
func kind*[T](x: T): string = "first"
'''


class NeverStale(unittest.TestCase):
    def follow(self, quick):
        with tempfile.TemporaryDirectory(prefix="sculpt-build-") as tmp:
            here = Path(tmp)
            (here / "src").mkdir()
            files = {"main.nim": MAIN, "part.nim": PART, "words.txt": "one"}

            hows = []

            def look():
                for name, text in files.items():
                    if not (here / name).exists() or (here / name).read_text() != text:
                        (here / name).write_text(text)
                done = sculpt_build.build(here / "main.nim", ["--warnings:off"], quick=quick,
                                          caches=here / "caches", root=here)
                hows.append(done.how)
                if not done.ok:
                    return done, ""
                return done, subprocess.run([str(done.binary)], capture_output=True, text=True).stdout.strip()

            self.assertEqual(look()[1], "main 31 10 one first")
            again, said = look()
            self.assertEqual(said, "main 31 10 one first")
            self.assertLess(again.seconds, 1.5, "nothing changed, so nothing should be built")
            for name, old, new, expected in (
                    ("main.nim", "scale(3)", "scale(4)", "main 41 10 one first"),
                    ("part.nim", "x * 10", "x * 20", "main 81 10 one first"),
                    ("part.nim", "`x` * 2", "`x` * 3", "main 81 15 one first"),
                    ("part.nim", '"first"', '"second"', "main 81 15 one second"),
                    ("words.txt", "one", "two", "main 81 15 two second")):
                files[name] = files[name].replace(old, new)
                self.assertEqual(look()[1], expected, f"after changing {old} in {name}")
            good = files["main.nim"]
            files["main.nim"] = good.replace("scale(4)", "scale(nosuch)")
            wrong, _ = look()
            self.assertFalse(wrong.ok)
            self.assertIn("undeclared identifier: 'nosuch'", wrong.output)
            files["main.nim"] = good
            self.assertEqual(look()[1], "main 81 15 two second")
            return hows

    def test_quick_and_ordinary(self):
        with ThreadPoolExecutor(2) as pool:
            how = list(pool.map(self.follow, (True, False)))
        # The mistake is the one build the ordinary compiler answers for.
        if sculpt_build.QUICK:
            self.assertEqual([h for h in how[0] if h != "quick"], ["ordinary"])
        self.assertEqual(set(how[1]), {"ordinary"})

    @unittest.skipUnless(sculpt_build.QUICK, "no incremental compiler here")
    def test_rests_after_breaking(self):
        """An incremental compiler that breaks costs one slow build, not every build."""
        with tempfile.TemporaryDirectory(prefix="sculpt-build-") as tmp:
            here = Path(tmp)
            (here / "main.nim").write_text('echo "hello"\n')
            tried, real = [], subprocess.run

            def run(command, **more):
                tried.append(command[1])
                if command[1] == "ic":
                    return subprocess.CompletedProcess(command, 1, "", "SIGSEGV")
                return real(command, **more)
            try:
                sculpt_build.subprocess.run = run
                for _ in range(2):
                    done = sculpt_build.build(here / "main.nim", quick=True, caches=here / "caches", root=here)
                    self.assertTrue(done.ok, done.output)
            finally:
                sculpt_build.subprocess.run = real
            self.assertEqual(tried, ["ic", "c", "c"])


if __name__ == "__main__":
    unittest.main()
