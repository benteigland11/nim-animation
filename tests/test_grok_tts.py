"""Grok TTS provider tests. HTTP is mocked; these never call the real API."""
from __future__ import annotations

import io
import json
import os
import sys
import tempfile
import unittest
import wave
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "departments/voice"))

import grok_tts  # noqa: E402


def _tiny_wav_bytes(sr: int = 48000, n: int = 480) -> bytes:
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(b"\x00\x00" * n)
    return buf.getvalue()


class FakeResponse:
    def __init__(self, payload: bytes, status: int = 200, content_type: str = "audio/wav"):
        self._payload = payload
        self.status = status
        self.headers = {"Content-Type": content_type}

    def read(self) -> bytes:
        return self._payload

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class GrokTtsTests(unittest.TestCase):
    def setUp(self):
        self._old_key = os.environ.get("XAI_API_KEY")
        self._old_provider = os.environ.get("VOICE_TTS_PROVIDER")
        os.environ["XAI_API_KEY"] = "test-key-not-real"
        os.environ.pop("VOICE_TTS_PROVIDER", None)

    def tearDown(self):
        if self._old_key is None:
            os.environ.pop("XAI_API_KEY", None)
        else:
            os.environ["XAI_API_KEY"] = self._old_key
        if self._old_provider is None:
            os.environ.pop("VOICE_TTS_PROVIDER", None)
        else:
            os.environ["VOICE_TTS_PROVIDER"] = self._old_provider

    def test_gemini_text_maps_to_grok_tags(self):
        src = "Please, <short pause> please. <sigh> <chuckle> <long pause>"
        out = grok_tts.gemini_text_to_grok(src)
        self.assertIn("[pause]", out)
        self.assertIn("[sigh]", out)
        self.assertIn("[chuckle]", out)
        self.assertIn("[long-pause]", out)
        self.assertNotIn("<sigh>", out)

    def test_whisper_and_slow_wrap(self):
        out = grok_tts.apply_grok_direction("Stay quiet.", whisper=True, pace=0.86)
        self.assertTrue(out.startswith("<slow>"))
        self.assertIn("<whisper>Stay quiet.</whisper>", out)

    def test_default_provider_keeps_gemini(self):
        self.assertEqual(grok_tts.resolve_run_provider(None), "auto")
        self.assertEqual(grok_tts.resolve_backend("gemini_tts", "auto"), "gemini_tts")
        self.assertEqual(grok_tts.resolve_backend("qwen_custom", "grok"), "qwen_custom")

    def test_explicit_run_provider_remaps_frontier_lines(self):
        self.assertEqual(grok_tts.resolve_backend("gemini_tts", "grok"), "grok_tts")
        self.assertEqual(grok_tts.resolve_backend("grok_tts", "gemini"), "gemini_tts")
        self.assertEqual(grok_tts.resolve_backend("grok_tts", "auto"), "grok_tts")

    def test_voice_map_prefers_actor_then_gemini_id(self):
        actor = {
            "id": "CORIN",
            "gender": "female",
            "customSpeaker": "en-us-commercial-11",
            "grokSpeaker": "luna",
        }
        self.assertEqual(grok_tts.pick_grok_voice(actor), "luna")
        self.assertEqual(grok_tts.pick_grok_voice(actor, {"CORIN": "ara"}), "ara")
        actor["grokSpeaker"] = ""
        self.assertEqual(grok_tts.pick_grok_voice(actor), "ara")
        actor["customSpeaker"] = "rex"
        self.assertEqual(grok_tts.pick_grok_voice(actor), "rex")

    def test_missing_key_error_is_clear_and_hides_nothing_secret(self):
        os.environ.pop("XAI_API_KEY", None)
        with patch.object(grok_tts, "load_local_env", lambda extra_paths=None: None):
            with self.assertRaises(grok_tts.GrokTtsError) as ctx:
                grok_tts.require_api_key()
        msg = str(ctx.exception)
        self.assertIn("XAI_API_KEY", msg)
        self.assertIn(".env", msg)
        self.assertNotIn("test-key-not-real", msg)

    def test_synthesize_posts_expected_json_and_never_uses_models_endpoint(self):
        captured = {}

        def fake_urlopen(req, timeout=0):
            captured["url"] = req.full_url
            captured["method"] = req.get_method()
            captured["auth"] = req.get_header("Authorization")
            captured["body"] = json.loads(req.data.decode("utf-8"))
            return FakeResponse(_tiny_wav_bytes())

        audio = grok_tts.synthesize(
            "Hello [pause] there.", "ara", language="English", speed=0.9, urlopen=fake_urlopen
        )
        self.assertTrue(audio.startswith(b"RIFF"))
        self.assertEqual(captured["url"], "https://api.x.ai/v1/tts")
        self.assertEqual(captured["method"], "POST")
        self.assertEqual(captured["auth"], "Bearer test-key-not-real")
        self.assertEqual(captured["body"]["voice_id"], "ara")
        self.assertEqual(captured["body"]["language"], "en")
        self.assertEqual(captured["body"]["output_format"]["codec"], "wav")
        self.assertEqual(captured["body"]["speed"], 0.9)
        self.assertNotIn("/v1/models", captured["url"])

    def test_http_401_does_not_echo_the_key(self):
        def fake_urlopen(req, timeout=0):
            raise HTTPError(
                req.full_url, 401, "unauthorized", hdrs=None,
                fp=io.BytesIO(b'{"error":"bad key test-key-not-real"}'),
            )

        with self.assertRaises(grok_tts.GrokTtsError) as ctx:
            grok_tts.synthesize("Hi", "eve", urlopen=fake_urlopen, retries=1)
        msg = str(ctx.exception)
        self.assertIn("XAI_API_KEY", msg)
        self.assertNotIn("test-key-not-real", msg)

    def test_list_voices_uses_tts_voices_endpoint(self):
        urls = []

        def fake_urlopen(req, timeout=0):
            urls.append(req.full_url)
            if req.full_url.endswith("/custom-voices"):
                return FakeResponse(b'{"voices":[]}', content_type="application/json")
            return FakeResponse(
                b'{"voices":[{"voice_id":"eve","name":"Eve"}]}',
                content_type="application/json",
            )

        voices = grok_tts.list_voices(urlopen=fake_urlopen)
        self.assertEqual(voices[0]["voice_id"], "eve")
        self.assertEqual(urls[0], "https://api.x.ai/v1/tts/voices")
        self.assertTrue(all("/v1/models" not in u for u in urls))

    def test_load_local_env_reads_gitignored_file_without_overriding(self):
        with tempfile.TemporaryDirectory() as tmp:
            env_path = Path(tmp) / ".env"
            env_path.write_text("XAI_API_KEY=from-file\nVOICE_TTS_PROVIDER=grok\n", encoding="utf-8")
            os.environ["XAI_API_KEY"] = "already-set"
            grok_tts.load_local_env(extra_paths=[env_path])
            self.assertEqual(os.environ["XAI_API_KEY"], "already-set")
            self.assertEqual(os.environ.get("VOICE_TTS_PROVIDER"), "grok")

    def test_doctor_reports_providers_without_printing_the_key(self):
        import doctor
        buf = io.StringIO()
        with patch("sys.stdout", buf), patch.object(sys, "argv", ["doctor.py"]):
            doctor.main()
        out = buf.getvalue()
        self.assertIn("provider gemini", out)
        self.assertIn("provider grok", out)
        self.assertIn("XAI_API_KEY is set (value hidden)", out)
        self.assertNotIn("test-key-not-real", out)
        self.assertIn("frontier TTS default: gemini", out)


class GrokBridgeTests(unittest.TestCase):
    def test_render_manifest_can_select_grok_without_calling_gemini(self):
        try:
            import numpy as np
            import soundfile as sf
            import tts_bridge
        except ImportError as err:
            self.skipTest(f"tts_bridge deps missing: {err}")

        wav = _tiny_wav_bytes()
        manifest = {
            "sceneName": "grokSwitch",
            "space": "dry_studio",
            "actors": [{
                "id": "CORIN",
                "gender": "female",
                "register": "alto",
                "language": "English",
                "backend": "gemini_tts",
                "customSpeaker": "en-us-commercial-11",
                "grokSpeaker": "ara",
                "pan": 0.0,
                "proximity": 0.8,
            }],
            "beats": [{
                "actorId": "CORIN",
                "text": "Hello there.",
                "ttsText": "Hello there.",
                "geminiText": "Hello there.",
                "style": "warm",
                "compiledPrompt": "warm alto",
                "pauseAfterMs": 200,
            }],
        }

        with tempfile.TemporaryDirectory() as tmp:
            man_p = Path(tmp) / "manifest.json"
            man_p.write_text(json.dumps(manifest), encoding="utf-8")
            out_dir = Path(tmp) / "out"

            def fake_synth(text, voice, language="en", speed=None):
                self.assertEqual(voice, "ara")
                self.assertIn("Hello there.", text)
                return wav

            with patch.dict(os.environ, {"XAI_API_KEY": "test-key-not-real"}, clear=False), \
                 patch.object(tts_bridge, "grok_synthesize", fake_synth), \
                 patch.object(tts_bridge.NeuralVoiceEngine, "render_gemini_tts", side_effect=AssertionError("gemini should not run")):
                aligned = tts_bridge.render_manifest(
                    man_p, out_dir, device="none", skip_align=True, provider="grok"
                )
            doc = json.loads(aligned.read_text())
            self.assertEqual(len(doc["beats"]), 1)
            wav_path = Path(doc["beats"][0]["wavPath"])
            self.assertTrue(wav_path.exists())
            data, sr = sf.read(wav_path)
            self.assertEqual(sr, 48000)
            self.assertGreater(len(np.asarray(data)), 0)

    def test_default_gemini_backend_stays_gemini(self):
        self.assertEqual(grok_tts.resolve_backend("gemini_tts", grok_tts.resolve_run_provider(None)), "gemini_tts")

    def test_auto_provider_still_calls_gemini_for_gemini_cast(self):
        try:
            import tts_bridge
        except ImportError as err:
            self.skipTest(f"tts_bridge deps missing: {err}")

        manifest = {
            "sceneName": "geminiDefault",
            "actors": [{
                "id": "CORIN",
                "gender": "female",
                "language": "English",
                "backend": "gemini_tts",
                "customSpeaker": "en-us-commercial-11",
                "pan": 0.0,
                "proximity": 0.8,
            }],
            "beats": [{
                "actorId": "CORIN",
                "text": "Hello there.",
                "geminiText": "Hello there.",
                "compiledPrompt": "warm alto",
                "style": "warm",
            }],
        }
        with tempfile.TemporaryDirectory() as tmp:
            man_p = Path(tmp) / "manifest.json"
            man_p.write_text(json.dumps(manifest), encoding="utf-8")
            out_dir = Path(tmp) / "out"
            called = {"gemini": 0}

            def fake_gemini(engine, text, voice, style="", language="en-US", tmp_dir=None, tag="gem"):
                import numpy as np
                called["gemini"] += 1
                self.assertEqual(voice, "en-us-commercial-11")
                return np.zeros(480, dtype=np.float64), 48000

            with patch.object(tts_bridge.NeuralVoiceEngine, "render_gemini_tts", fake_gemini), \
                 patch.object(tts_bridge, "grok_synthesize", side_effect=AssertionError("grok should not run")):
                tts_bridge.render_manifest(man_p, out_dir, device="none", skip_align=True)
            self.assertEqual(called["gemini"], 1)


if __name__ == "__main__":
    unittest.main()
