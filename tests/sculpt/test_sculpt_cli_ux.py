"""End-to-end tests for Sculpt LLM-first CLI UX (`brief`, `list --domain`, `new`, `inspect`, `sheet`, `audio-check`, `test` filename resolution)."""
from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SCULPT = str(ROOT / "sculpt")


def run_sculpt(*args: str, expected_status: int | None = 0) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(
        [sys.executable, SCULPT, *args],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if expected_status is not None and proc.returncode != expected_status:
        raise AssertionError(
            f"Command {' '.join(args)} exited {proc.returncode} (expected {expected_status})\n"
            f"STDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
        )
    return proc


class SculptCliUxTests(unittest.TestCase):
    def test_brief_all_and_domains(self) -> None:
        all_out = run_sculpt("brief").stdout
        all_lines = all_out.splitlines()
        self.assertLess(len(all_lines), 120, f"brief all too long ({len(all_lines)} lines)")
        for needle in (
            "import sculpt/compose",
            "secs(1.5)",
            "yawDeg(30)",
            "hexColor(",
            "paintMarkIVRed()",
            "surfaceNetwork",
            "trimmedOpeningPatch",
            "mech_kit",
            "emitCasework",
            "hkPressedShell",
            "auditMassHierarchy",
            "auditScene",
            "fmAgX",
            "raking key",
            "--light-sweep",
            "--compare",
            "5-Pass",
        ):
            self.assertIn(needle, all_out)

        geom_out = run_sculpt("brief", "--domain", "geometry").stdout
        self.assertLess(len(geom_out.splitlines()), 30)
        for needle in ("surfaceNetwork", "trimmedOpeningPatch", "circularArchFlank", "onSurface", "alongSeam", "inOpening", "mech_kit", "emitCasework", "hkPressedShell", "auditMassHierarchy"):
            self.assertIn(needle, geom_out)

        set_out = run_sculpt("brief", "--domain", "set").stdout
        self.assertLess(len(set_out.splitlines()), 30)
        self.assertIn("raking key", set_out)
        self.assertIn("stripSoftbox", set_out)

        cam_out = run_sculpt("brief", "--domain", "camera").stdout
        self.assertLess(len(cam_out.splitlines()), 30)
        self.assertIn("fmAgX", cam_out)
        self.assertIn("lateAfternoonCloudSky", cam_out)
        self.assertIn("./sculpt inspect", cam_out)

        ver_out = run_sculpt("brief", "--domain", "verify").stdout
        self.assertLess(len(ver_out.splitlines()), 30)
        for needle in ("5-Pass", "./sculpt scout", "--compare", "metrics.py"):
            self.assertIn(needle, ver_out)

    def test_list_domain_filter(self) -> None:
        all_topics = json.loads(run_sculpt("list", "--json").stdout)
        geom_topics = json.loads(run_sculpt("list", "--domain", "geometry", "--json").stdout)
        self.assertGreater(len(geom_topics), 5)
        self.assertLess(len(geom_topics), len(all_topics))
        geom_names = {t["topic"] for t in geom_topics}
        self.assertIn("surface-network", geom_names)
        self.assertIn("mech-kit", geom_names)
        self.assertIn("linear-palette", geom_names)

    def test_new_templates_compile_check(self) -> None:
        with tempfile.TemporaryDirectory(prefix="sculpt-new-test-") as tmp:
            cache_dir = Path(tmp) / "nimcache"
            for tpl in ("interior", "character", "transformer", "destruction", "outdoor"):
                with self.subTest(template=tpl):
                    dest = Path(tmp) / f"sculpt_new_{tpl}.nim"
                    run_sculpt("new", str(dest), "--template", tpl, "--force")
                    self.assertTrue(dest.is_file())
                    src = dest.read_text(encoding="utf-8")
                    self.assertIn("composeScene(", src)
                    self.assertIn("auditScene(", src)
                    self.assertIn("scoutScene(", src)
                    self.assertIn("scoutLightSweep(", src)
                    self.assertIn("fmAgX", src)
                    proc = subprocess.run(
                        [
                            "nim", "check", "--hints:off", "--path:src", "--path:.",
                            f"--nimcache:{cache_dir}", str(dest),
                        ],
                        cwd=ROOT,
                        capture_output=True,
                        text=True,
                    )
                    self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)

    def test_inspect_on_generated_scene(self) -> None:
        with tempfile.TemporaryDirectory(prefix="sculpt-inspect-test-") as tmp:
            dest = Path(tmp) / "inspect_interior.nim"
            run_sculpt("new", str(dest), "--template", "interior", "--force")
            args = ["inspect", str(dest), "--frames", "0,24", "--json"]
            wav = ROOT / "build/ford_gt_scene/apex_gt.wav"
            if wav.is_file():
                args.extend(["--audio", str(wav)])
            proc = run_sculpt(*args)
            data = json.loads(proc.stdout)
            self.assertTrue(data["compileOk"])
            self.assertTrue(data["ok"])
            self.assertIsInstance(data["audit"], dict)
            self.assertEqual(len(data["audit"]["frames"]), 2)
            if wav.is_file():
                self.assertTrue(data["audio"]["passed"])

    def test_sheet_any_aspect_and_audit_badges(self) -> None:
        with tempfile.TemporaryDirectory(prefix="sculpt-sheet-test-") as tmp:
            tdir = Path(tmp)
            # Create synthetic frames with different aspect ratios (16:9, 21:9, 1:1)
            f0 = tdir / "frame_0000.png"
            f1 = tdir / "frame_0024.png"
            f2 = tdir / "frame_0048.png"
            Image.new("RGB", (320, 180), (45, 70, 110)).save(f0)
            Image.new("RGB", (420, 180), (140, 60, 45)).save(f1)
            Image.new("RGB", (240, 240), (60, 115, 75)).save(f2)

            audit_json = tdir / "audit.json"
            audit_json.write_text(
                json.dumps({
                    "sceneName": "sheet_demo",
                    "ok": False,
                    "errorCount": 1,
                    "warnCount": 1,
                    "frames": [
                        {"frame": 0, "pieceCount": 8, "issues": []},
                        {
                            "frame": 24,
                            "pieceCount": 8,
                            "issues": [{"severity": "warn", "code": "FLAT_FRONTAL_KEY", "message": "Key near camera axis"}],
                        },
                        {
                            "frame": 48,
                            "pieceCount": 8,
                            "issues": [{"severity": "error", "code": "BELOW_FLOOR", "message": "Prop penetrates floor"}],
                        },
                    ],
                }),
                encoding="utf-8",
            )

            out_png = tdir / "contact_sheet.png"
            res = run_sculpt(
                "sheet", str(f0), str(f1), str(f2),
                "--out", str(out_png),
                "--title", "UX Sheet Test",
                "--cols", "3",
                "--audit", str(audit_json),
                "--json",
            )
            summary = json.loads(res.stdout)
            self.assertTrue(out_png.is_file())
            self.assertEqual(summary["frameCount"], 3)
            self.assertEqual(summary["cols"], 3)
            self.assertEqual(summary["overallStatus"], "FAIL")
            self.assertEqual([f["status"] for f in summary["frames"]], ["PASS", "WARN", "FAIL"])
            with Image.open(out_png) as im:
                self.assertGreater(im.width, 900)
                self.assertGreater(im.height, 250)

    def test_audio_check(self) -> None:
        wav = ROOT / "build/ford_gt_scene/apex_gt.wav"
        if not wav.is_file():
            self.skipTest("build/ford_gt_scene/apex_gt.wav not present")
        res = run_sculpt("audio-check", str(wav), "--json")
        data = json.loads(res.stdout)
        self.assertTrue(data["passed"])
        self.assertEqual(len(data["files"]), 1)
        self.assertEqual(data["files"][0]["sample_rate"], 48000)

    def test_sheet_compare_before_after(self) -> None:
        with tempfile.TemporaryDirectory(prefix="sculpt-compare-test-") as tmp:
            tdir = Path(tmp)
            before_png = tdir / "before_pass1.png"
            after_png = tdir / "after_pass2.png"
            Image.new("RGB", (480, 270), (65, 50, 48)).save(before_png)
            Image.new("RGB", (480, 270), (42, 95, 130)).save(after_png)

            diff_png = tdir / "visual_diff.png"
            res = run_sculpt(
                "sheet",
                "--compare", str(before_png), str(after_png),
                "--out", str(diff_png),
                "--title", "Pass 1 vs Pass 2 Lighting Fix",
                "--footer", "DR +2.1 stops | clipW 0.0%",
                "--json",
            )
            summary = json.loads(res.stdout)
            self.assertTrue(diff_png.is_file())
            self.assertEqual(summary["mode"], "compare")
            self.assertEqual(summary["cols"], 2)
            self.assertEqual(summary["frameCount"], 2)
            self.assertEqual([f["label"] for f in summary["frames"]], ["BEFORE", "AFTER"])
            self.assertTrue(summary["diff"]["sameSize"])
            self.assertGreater(summary["diff"]["rmse_8bit"], 10.0)
            with Image.open(diff_png) as im:
                self.assertGreater(im.width, 800)
                self.assertGreater(im.height, 250)

    def test_scout_with_meter_on_generated_scene(self) -> None:
        with tempfile.TemporaryDirectory(prefix="sculpt-scout-test-") as tmp:
            tdir = Path(tmp)
            dest = tdir / "scout_interior.nim"
            run_sculpt("new", str(dest), "--template", "interior", "--force")

            out_dir = tdir / "scout_out"
            res = run_sculpt(
                "scout", str(dest),
                "--frames", "0",
                "--width", "160",
                "--spp", "1",
                "--meter",
                "--out", str(out_dir),
                "--json",
            )
            data = json.loads(res.stdout)
            self.assertTrue(data["ok"])
            self.assertEqual(data["mode"], "scout")
            self.assertEqual(len(data["frames"]), 1)
            self.assertTrue(Path(data["frames"][0]).is_file())
            self.assertTrue(Path(data["sheet"]).is_file())
            self.assertTrue(Path(data["auditPath"]).is_file())
            self.assertIsNotNone(data["meterPath"])
            meter_path = Path(data["meterPath"])
            self.assertTrue(meter_path.is_file())
            meter_json = json.loads(meter_path.read_text(encoding="utf-8"))
            self.assertEqual(len(meter_json["frames"]), 1)
            mf = meter_json["frames"][0]
            self.assertIsNotNone(mf["dynamic_range_stops"])
            self.assertIsNotNone(mf["clipped_white_pct"])
            self.assertEqual(mf["nonfinite"], 0)
            self.assertIn("highlight_hue_skew_p95_deg", mf)
            with Image.open(data["sheet"]) as im:
                self.assertGreater(im.width, 300)
                self.assertGreater(im.height, 200)

            # Also verify --light-sweep mode renders 4 azimuths + sheet.png
            sweep_dir = tdir / "sweep_out"
            sres = run_sculpt(
                "scout", str(dest),
                "--light-sweep",
                "--frames", "0",
                "--width", "128",
                "--spp", "1",
                "--out", str(sweep_dir),
                "--json",
            )
            sdata = json.loads(sres.stdout)
            self.assertTrue(sdata["ok"])
            self.assertEqual(sdata["mode"], "light-sweep")
            self.assertEqual(len(sdata["frames"]), 4)
            self.assertTrue(Path(sdata["sheet"]).is_file())

    def test_filename_resolution_in_sculpt_test(self) -> None:
        # `palette_ergonomics` is tests/sculpt/palette_ergonomics.nim (topic name is `linear-palette`)
        res = run_sculpt("test", "palette_ergonomics")
        self.assertIn("palette_ergonomics.nim", res.stdout)


if __name__ == "__main__":
    unittest.main()
