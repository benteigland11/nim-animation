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
                    self.assertIn("runSceneCli(", src)
                    self.assertIn("sculpt/[compose, scene_cli]", src)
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

    def test_examples_browse_domain_and_search(self) -> None:
        all_examples = json.loads(run_sculpt("examples", "--json").stdout)
        self.assertGreaterEqual(len(all_examples), 25)
        for entry in all_examples:
            self.assertIn("example", entry)
            self.assertIn("path", entry)
            self.assertIn("domains", entry)
            self.assertIn("summary", entry)
            self.assertIn("style", entry)
            self.assertTrue((ROOT / entry["path"]).is_file(), f"Missing example file: {entry['path']}")
            if entry["guide"] is not None:
                self.assertTrue((ROOT / entry["guide"]).is_file(), f"Missing guide file: {entry['guide']}")

        text_out = run_sculpt("examples").stdout
        self.assertIn("breakwater", text_out)
        self.assertIn("examples/breakwater/film.nim", text_out)

        phys_examples = json.loads(run_sculpt("examples", "--domain", "physics", "--json").stdout)
        self.assertGreater(len(phys_examples), 5)
        self.assertLess(len(phys_examples), len(all_examples))
        self.assertTrue(all("physics" in e["domains"] for e in phys_examples))

        cloth_hits = json.loads(run_sculpt("examples", "cloth", "wind", "--json").stdout)
        self.assertTrue(cloth_hits)
        self.assertEqual(cloth_hits[0]["example"], "ridge-crosswind")

        cloth_text = run_sculpt("examples", "cloth", "wind").stdout
        self.assertIn("ridge-crosswind", cloth_text)
        self.assertIn("examples/ridge/crosswind.nim", cloth_text)

        limited = json.loads(run_sculpt("examples", "--limit", "2", "--json").stdout)
        self.assertEqual(len(limited), 2)
        run_sculpt("examples", "--limit", "0", expected_status=2)

    def test_find_shows_reference_examples_in_text_only(self) -> None:
        text_out = run_sculpt("find", "cloth", "wind").stdout
        self.assertIn("Reference examples (run './sculpt examples' to browse all):", text_out)
        self.assertIn("ridge-crosswind", text_out)

        json_hits = json.loads(run_sculpt("find", "cloth", "wind", "--json").stdout)
        self.assertIsInstance(json_hits, list)
        self.assertTrue(json_hits)
        for item in json_hits:
            self.assertIn("topic", item)
            self.assertIn("import", item)
            self.assertIn("definitions", item)
            self.assertNotIn("summary", item)

    def test_studio_subcommands_help_and_scout_flags(self) -> None:
        tt_help = run_sculpt("turntable", "--help").stdout
        for flag in ("--rigs", "--angles", "--width", "--height", "--spp", "--meter", "--out", "--json"):
            self.assertIn(flag, tt_help)

        comp_help = run_sculpt("comp", "--help").stdout
        for flag in (
            "--out", "--out-lin", "--preset", "--exposure", "--contrast",
            "--saturation", "--sky-gain", "--fog-density", "--fog-start",
            "--bloom", "--vignette", "--meter", "--json",
        ):
            self.assertIn(flag, comp_help)

        scout_help = run_sculpt("scout", "--help").stdout
        self.assertIn("--playblast", scout_help)
        self.assertIn("--arcs", scout_help)

        dailies_help = run_sculpt("dailies", "--help").stdout
        for flag in ("--out", "--wipe", "--mode", "--shot", "--version", "--lens", "--before-label", "--after-label", "--title", "--json"):
            self.assertIn(flag, dailies_help)

    def test_dailies_burnin_and_wipe_mp4(self) -> None:
        def assert_clean_decode(mp4_path: Path) -> None:
            proc = subprocess.run(
                ["ffmpeg", "-v", "error", "-xerror", "-i", str(mp4_path), "-f", "null", "-"],
                cwd=ROOT,
                capture_output=True,
                text=True,
            )
            self.assertEqual(proc.returncode, 0, f"Decode failed for {mp4_path}: {proc.stderr}")
            self.assertEqual(proc.stderr.strip(), "", f"Unexpected ffmpeg errors: {proc.stderr}")

        with tempfile.TemporaryDirectory(prefix="sculpt-dailies-test-") as tmp:
            tdir = Path(tmp)
            before_mp4 = tdir / "before_v1.mp4"
            after_mp4 = tdir / "after_v2.mp4"

            for dest, color, with_audio in (
                (before_mp4, "0x3a4a5e", False),
                (after_mp4, "0x246b48", True),
            ):
                cmd = [
                    "ffmpeg", "-y", "-v", "error",
                    "-f", "lavfi", "-i", f"color=c={color}:s=320x180:r=24:d=0.5",
                ]
                if with_audio:
                    cmd.extend(["-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=0.5"])
                cmd.extend(["-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p"])
                if with_audio:
                    cmd.extend(["-c:a", "aac", "-shortest"])
                cmd.append(str(dest))
                proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
                self.assertEqual(proc.returncode, 0, proc.stderr)

            burnin_mp4 = tdir / "burnin.mp4"
            b_res = run_sculpt(
                "dailies", str(after_mp4),
                "--out", str(burnin_mp4),
                "--shot", "TEST_SH010",
                "--version", "v02",
                "--lens", "35mm",
                "--notes", "Burn-in QA",
                "--json",
            )
            b_data = json.loads(b_res.stdout)
            self.assertTrue(b_data["ok"])
            self.assertEqual(b_data["mode"], "burnin")
            self.assertEqual(b_data["frames"], 12)
            self.assertTrue(b_data["hasAudio"])
            self.assertTrue(burnin_mp4.is_file())
            assert_clean_decode(burnin_mp4)

            side_mp4 = tdir / "wipe_side.mp4"
            s_res = run_sculpt(
                "dailies",
                "--wipe", str(before_mp4), str(after_mp4),
                "--mode", "side",
                "--out", str(side_mp4),
                "--before-label", "v1",
                "--after-label", "v2",
                "--title", "Side Compare Test",
                "--json",
            )
            s_data = json.loads(s_res.stdout)
            self.assertTrue(s_data["ok"])
            self.assertEqual(s_data["mode"], "wipe-side")
            self.assertEqual(s_data["frames"], 12)
            self.assertTrue(s_data["hasAudio"])
            self.assertGreater(s_data["width"], 640)
            self.assertTrue(side_mp4.is_file())
            assert_clean_decode(side_mp4)

            split_mp4 = tdir / "wipe_split.mp4"
            w_res = run_sculpt(
                "dailies",
                "--wipe", str(before_mp4), str(after_mp4),
                "--mode", "split",
                "--out", str(split_mp4),
                "--before-label", "v1",
                "--after-label", "v2",
                "--title", "Split Wipe Test",
                "--json",
            )
            w_data = json.loads(w_res.stdout)
            self.assertTrue(w_data["ok"])
            self.assertEqual(w_data["mode"], "wipe-split")
            self.assertEqual(w_data["frames"], 12)
            self.assertTrue(w_data["hasAudio"])
            self.assertEqual(w_data["width"], 320)
            self.assertTrue(split_mp4.is_file())
            assert_clean_decode(split_mp4)

            # Verify Pillow fallback path (when drawtext is absent)
            fallback_mp4 = tdir / "burnin_pillow.mp4"
            fb_proc = subprocess.run(
                [
                    sys.executable, str(ROOT / "tools/sculpt_dailies.py"),
                    str(before_mp4), "--out", str(fallback_mp4),
                    "--shot", "FALLBACK_SH010", "--version", "v01",
                    "--no-drawtext", "--json",
                ],
                cwd=ROOT,
                capture_output=True,
                text=True,
            )
            self.assertEqual(fb_proc.returncode, 0, fb_proc.stderr)
            fb_data = json.loads(fb_proc.stdout)
            self.assertTrue(fb_data["ok"])
            self.assertFalse(fb_data["usedDrawtext"])
            self.assertEqual(fb_data["frames"], 12)
            assert_clean_decode(fallback_mp4)

        alpine_wipe = ROOT / "build/alpine_helipad/Alpine-Helipad-H145-v1-vs-v2-wipe.mp4"
        if alpine_wipe.is_file():
            assert_clean_decode(alpine_wipe)

    def test_deliver_encode_and_verify(self) -> None:
        import numpy as np
        import soundfile as sf

        deliver_help = run_sculpt("deliver", "--help").stdout
        for flag in ("--out", "--audio", "--fps", "--frames", "--crf", "--preset", "--mobile", "--check-motion", "--clean-frames", "--json"):
            self.assertIn(flag, deliver_help)

        with tempfile.TemporaryDirectory(prefix="sculpt-deliver-test-") as tmp:
            tdir = Path(tmp)
            frames_dir = tdir / "frames"
            frames_dir.mkdir()

            # 6 unique 1280x720 frames with a moving high-contrast panel (tests mobile scaling <= 1008 px + uniqueness + luminance)
            for idx in range(6):
                arr = np.zeros((720, 1280, 3), dtype=np.uint8)
                arr[:, :, 0] = 34 + idx * 8
                arr[:, :, 1] = 48 + idx * 6
                arr[:, :, 2] = 68 + idx * 5
                x0 = 140 + idx * 145
                arr[160:540, x0 : x0 + 220, 0] = 220
                arr[160:540, x0 : x0 + 220, 1] = 175
                arr[160:540, x0 : x0 + 220, 2] = 95
                Image.fromarray(arr, mode="RGB").save(frames_dir / f"{idx:04d}.png")

            # Valid 48 kHz stereo broadband WAV (0.5s >= 0.45s LUFS gate, anti-synth safe, zero-click fade)
            sr = 48000
            n_samples = sr // 2
            rng = np.random.default_rng(42)
            noise_l = rng.standard_normal(n_samples).astype(np.float32)
            noise_r = rng.standard_normal(n_samples).astype(np.float32)
            # Gentle 3-tap smoothing so spectrum is warm broadband (passes tonality & centroid QA)
            kernel = np.array([0.25, 0.5, 0.25], dtype=np.float32)
            sig_l = np.convolve(noise_l, kernel, mode="same")
            sig_r = np.convolve(noise_r, kernel, mode="same")
            env = np.ones(n_samples, dtype=np.float32)
            fade = 1200
            ramp = 0.5 * (1.0 - np.cos(np.linspace(0.0, np.pi, fade, dtype=np.float32)))
            env[:fade] = ramp
            env[-fade:] = ramp[::-1]
            stereo = np.stack([sig_l * env, sig_r * env], axis=1)
            stereo -= np.mean(stereo, axis=0, keepdims=True)
            stereo *= 0.45 / float(np.max(np.abs(stereo)))
            wav_path = tdir / "mix.wav"
            sf.write(str(wav_path), stereo, sr, subtype="PCM_16")

            master_mp4 = tdir / "master.mp4"
            mobile_mp4 = tdir / "mobile.mp4"
            res = run_sculpt(
                "deliver", str(frames_dir),
                "--out", str(master_mp4),
                "--audio", str(wav_path),
                "--fps", "24",
                "--crf", "18",
                "--preset", "ultrafast",
                "--mobile", str(mobile_mp4),
                "--check-motion",
                "--json",
            )
            data = json.loads(res.stdout)
            self.assertTrue(data["ok"], data)
            self.assertTrue(master_mp4.is_file())
            self.assertTrue(mobile_mp4.is_file())
            self.assertEqual(data["frames"], 6)
            self.assertEqual(data["unique_frames"], 6)
            self.assertEqual(data["blocked_frames"], [])
            self.assertEqual(data["decode_errors"], 0)
            self.assertEqual(data["master"]["color_space"], "bt709")
            self.assertEqual(data["master"]["color_transfer"], "bt709")
            self.assertEqual(data["master"]["color_primaries"], "bt709")
            self.assertEqual(data["master"]["pix_fmt"], "yuv420p")
            self.assertEqual(data["master"]["width"], 1280)
            self.assertEqual(data["master"]["height"], 720)
            self.assertLessEqual(data["mobile_report"]["width"], 1008)
            self.assertEqual(data["mobile_report"]["width"] % 2, 0)
            self.assertEqual(data["mobile_report"]["height"] % 2, 0)
            self.assertEqual(data["mobile_report"]["frames"], 6)
            self.assertTrue(data["audio_qa"]["passed"])


if __name__ == "__main__":
    unittest.main()
