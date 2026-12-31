#!/usr/bin/env python3
"""Grok (xAI) text-to-speech client for the voice department.

Reads the API key from XAI_API_KEY, or from a gitignored local `.env` if the
variable is unset. Never logs the key. Tests mock the HTTP call.
"""
from __future__ import annotations

import json
import os
import re
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Callable

DEPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = DEPT_DIR.parents[1]

TTS_URL = "https://api.x.ai/v1/tts"
VOICES_URL = "https://api.x.ai/v1/tts/voices"
CUSTOM_VOICES_URL = "https://api.x.ai/v1/custom-voices"
MAX_TEXT_CHARS = 15_000
DEFAULT_VOICE = "eve"
REQUEST_TIMEOUT_SEC = 60.0

# Built-in Grok voices from the public TTS docs. Custom voice IDs are also valid.
BUILTIN_VOICES = frozenset({
    "ara", "eve", "leo", "rex", "sal",
    "carina", "zagan", "helix", "orion", "luna", "iris", "altair", "zenith",
    "perseus", "helios", "lux", "kepler", "rigel", "cosmo", "celeste", "ursa",
    "sirius", "lumen", "castor", "naksh", "atlas", "aurora", "liora",
})

# Starting map from the workstation's proven Gemini cast to Grok voices.
# Override per actor with `grokSpeaker`, or per run with `--voice-map`.
GEMINI_TO_GROK_VOICE = {
    "en-us-commercial-11": "ara",
    "en-us-tutor-8": "rex",
    "en-us-bodi": "leo",
    "en-us-rami": "rex",
    "callirrhoe": "ara",
    "en-us-concierge-1": "sal",
    "kore": "eve",
    "algenib": "leo",
    "orus": "rex",
}

_GEMINI_TAG_TO_GROK = {
    "sigh": "[sigh]",
    "chuckle": "[chuckle]",
    "laugh": "[laugh]",
    "gasp": "[inhale]",
    "cough": "[tsk]",
    "groan": "[sigh]",
    "grunt": "[sigh]",
    "breath": "[breath]",
    "throat-clearing": "[tsk]",
    "short pause": "[pause]",
    "long pause": "[long-pause]",
}

UrlOpen = Callable[..., Any]


class GrokTtsError(RuntimeError):
    """Raised when Grok TTS cannot render a line."""


def _parse_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return values
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, val = line.partition("=")
        key = key.strip()
        if key.startswith("export "):
            key = key[7:].strip()
        val = val.strip()
        if len(val) >= 2 and val[0] == val[-1] and val[0] in {'"', "'"}:
            val = val[1:-1]
        if key:
            values[key] = val
    return values


def load_local_env(extra_paths: list[Path] | None = None) -> None:
    """Fill unset environment variables from gitignored `.env` files.

    Existing process environment values win. Real keys must never be committed.
    """
    candidates = [
        Path.cwd() / ".env",
        REPO_ROOT / ".env",
        DEPT_DIR / ".env",
    ]
    if extra_paths:
        candidates.extend(extra_paths)
    seen: set[Path] = set()
    for path in candidates:
        try:
            resolved = path.resolve()
        except OSError:
            continue
        if resolved in seen or not path.is_file():
            continue
        seen.add(resolved)
        for key, val in _parse_env_file(path).items():
            if key and key not in os.environ and val:
                os.environ[key] = val


def xai_api_key() -> str:
    load_local_env()
    return (os.environ.get("XAI_API_KEY") or "").strip()


def missing_key_error() -> GrokTtsError:
    return GrokTtsError(
        "Grok TTS needs XAI_API_KEY. Export it in your shell, or put it in a "
        "gitignored .env file at the repo root (see .env.example). "
        "Never commit the key. Gemini stays the default until you select Grok."
    )


def require_api_key() -> str:
    key = xai_api_key()
    if not key:
        raise missing_key_error()
    return key


def normalize_provider(value: str | None) -> str:
    raw = (value or "").strip().lower()
    if raw in ("", "auto"):
        return "auto"
    if raw in ("gemini", "gemini_tts", "tbgeminitts"):
        return "gemini"
    if raw in ("grok", "grok_tts", "xai", "tbgroktts"):
        return "grok"
    raise GrokTtsError(
        f"Unknown voice provider {value!r}. Use auto, gemini, or grok."
    )


def resolve_run_provider(cli_provider: str | None = None) -> str:
    if cli_provider:
        return normalize_provider(cli_provider)
    return normalize_provider(os.environ.get("VOICE_TTS_PROVIDER"))


def resolve_backend(declared: str, run_provider: str) -> str:
    """Honor local Qwen/F5 backends. Remap frontier TTS only when the run asks."""
    backend = (declared or "").strip() or "qwen_clone_anchored"
    if backend not in ("gemini_tts", "grok_tts"):
        return backend
    if run_provider == "grok":
        return "grok_tts"
    if run_provider == "gemini":
        return "gemini_tts"
    return backend


def grok_language(language: str) -> str:
    raw = (language or "en").strip()
    low = raw.lower()
    if low in ("english", "en", "en-us", "en_us"):
        return "en"
    if low in ("en-gb", "en_gb"):
        return "en"
    if "-" in raw:
        return raw
    return low or "en"


def gemini_text_to_grok(text: str) -> str:
    """Turn Gemini `<sigh>` / `<short pause>` tags into Grok `[sigh]` / `[pause]` tags."""
    def repl(match: re.Match[str]) -> str:
        inner = re.sub(r"\s+", " ", match.group(1).strip().lower())
        return _GEMINI_TAG_TO_GROK.get(inner, match.group(0))

    converted = re.sub(r"<([^>]+)>", repl, text or "")
    return re.sub(r"\s+", " ", converted).strip()


def apply_grok_direction(text: str, whisper: bool = False, pace: float = 1.0) -> str:
    directed = gemini_text_to_grok(text)
    if whisper and directed and "<whisper>" not in directed.lower():
        directed = f"<whisper>{directed}</whisper>"
    if pace < 0.90 and directed and "<slow>" not in directed.lower():
        directed = f"<slow>{directed}</slow>"
    return directed


def is_builtin_grok_voice(voice_id: str) -> bool:
    return (voice_id or "").strip().lower() in BUILTIN_VOICES


def pick_grok_voice(actor: dict[str, Any], voice_map: dict[str, str] | None = None) -> str:
    """Choose a Grok voice_id for an actor.

    Order: run `--voice-map`, actor `grokSpeaker`, actor `customSpeaker` if it is
    already a Grok voice, mapped Gemini `customSpeaker`, then gender fallback.
    """
    actor_id = str(actor.get("id") or "").strip()
    grok_speaker = str(actor.get("grokSpeaker") or "").strip()
    custom = str(actor.get("customSpeaker") or "").strip()
    mapping = voice_map or {}

    for key in (actor_id, actor_id.upper(), actor_id.lower(), custom, custom.lower()):
        if key and key in mapping and str(mapping[key]).strip():
            return str(mapping[key]).strip()

    if grok_speaker:
        return grok_speaker
    if custom and is_builtin_grok_voice(custom):
        return custom.lower()
    mapped = GEMINI_TO_GROK_VOICE.get(custom.lower())
    if mapped:
        return mapped

    gender = str(actor.get("gender") or "").strip().lower()
    if gender == "female":
        return "ara"
    if gender == "male":
        return "rex"
    return DEFAULT_VOICE


def load_voice_map(path: Path | None) -> dict[str, str]:
    if path is None:
        return {}
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise GrokTtsError(f"Voice map {path} must be a JSON object of actor or Gemini voice -> Grok voice_id")
    out: dict[str, str] = {}
    for key, val in data.items():
        if str(key).strip() and str(val).strip():
            out[str(key).strip()] = str(val).strip()
    return out


def _redact(text: str, key: str) -> str:
    if key and key in text:
        return text.replace(key, "[redacted]")
    return text


def _http_json_or_bytes(
    url: str,
    *,
    method: str,
    key: str,
    body: dict[str, Any] | None = None,
    urlopen: UrlOpen | None = None,
    timeout: float = REQUEST_TIMEOUT_SEC,
) -> tuple[int, bytes, str]:
    opener = urlopen or urllib.request.urlopen
    headers = {
        "Authorization": f"Bearer {key}",
        "Accept": "*/*",
    }
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with opener(req, timeout=timeout) as resp:
            payload = resp.read()
            status = int(getattr(resp, "status", 200) or 200)
            content_type = ""
            headers_obj = getattr(resp, "headers", None)
            if headers_obj is not None:
                content_type = str(headers_obj.get("Content-Type") or "")
            return status, payload, content_type
    except urllib.error.HTTPError as err:
        payload = err.read() if hasattr(err, "read") else b""
        return int(err.code), payload, str(err.headers.get("Content-Type") if err.headers else "")
    except urllib.error.URLError as err:
        raise GrokTtsError(f"Grok TTS network error: {err.reason}") from err


def _error_detail(payload: bytes, key: str) -> str:
    text = payload.decode("utf-8", errors="replace").strip()
    text = _redact(text, key)
    if len(text) > 400:
        text = text[:400] + "..."
    return text or "empty response"


def list_voices(*, urlopen: UrlOpen | None = None, include_custom: bool = True) -> list[dict[str, Any]]:
    key = require_api_key()
    status, payload, _ = _http_json_or_bytes(VOICES_URL, method="GET", key=key, urlopen=urlopen)
    if status != 200:
        raise GrokTtsError(f"Grok voice list failed ({status}): {_error_detail(payload, key)}")
    try:
        doc = json.loads(payload.decode("utf-8"))
    except json.JSONDecodeError as err:
        raise GrokTtsError("Grok voice list returned non-JSON") from err
    voices = list(doc.get("voices") or [])
    if include_custom:
        c_status, c_payload, _ = _http_json_or_bytes(
            CUSTOM_VOICES_URL, method="GET", key=key, urlopen=urlopen
        )
        if c_status == 200:
            try:
                custom_doc = json.loads(c_payload.decode("utf-8"))
                custom = custom_doc.get("voices") or custom_doc.get("custom_voices") or []
                if isinstance(custom, list):
                    voices.extend(custom)
            except json.JSONDecodeError:
                pass
    return voices


def synthesize(
    text: str,
    voice_id: str,
    *,
    language: str = "en",
    speed: float | None = None,
    urlopen: UrlOpen | None = None,
    retries: int = 3,
) -> bytes:
    """POST /v1/tts and return audio bytes (WAV 48 kHz when the API honors the request)."""
    key = require_api_key()
    spoken = (text or "").strip()
    if not spoken:
        raise GrokTtsError("Grok TTS text is empty")
    if len(spoken) > MAX_TEXT_CHARS:
        raise GrokTtsError(
            f"Grok TTS text is {len(spoken)} characters; the maximum is {MAX_TEXT_CHARS}"
        )
    body: dict[str, Any] = {
        "text": spoken,
        "voice_id": (voice_id or DEFAULT_VOICE).strip() or DEFAULT_VOICE,
        "language": grok_language(language),
        "output_format": {"codec": "wav", "sample_rate": 48000},
    }
    if speed is not None and abs(float(speed) - 1.0) > 0.015:
        body["speed"] = max(0.7, min(1.5, float(speed)))

    last_error = "Grok TTS failed"
    for attempt in range(max(1, retries)):
        status, payload, content_type = _http_json_or_bytes(
            TTS_URL, method="POST", key=key, body=body, urlopen=urlopen
        )
        if status == 200 and payload:
            if "json" in content_type.lower() or payload[:1] in (b"{", b"["):
                raise GrokTtsError(f"Grok TTS returned JSON instead of audio: {_error_detail(payload, key)}")
            return payload
        detail = _error_detail(payload, key)
        last_error = f"Grok TTS failed ({status}): {detail}"
        if status in (401, 403):
            raise GrokTtsError(
                "Grok TTS rejected XAI_API_KEY (HTTP "
                f"{status}). Check that the key is set locally and is allowed to call /v1/tts."
            )
        if status == 404:
            raise GrokTtsError(
                f"Grok TTS does not know voice_id {body['voice_id']!r}. "
                "List voices with GET https://api.x.ai/v1/tts/voices."
            )
        if status in (429, 500, 503) and attempt + 1 < retries:
            time.sleep(0.4 * (2 ** attempt))
            continue
        raise GrokTtsError(last_error)
    raise GrokTtsError(last_error)


def main(argv: list[str] | None = None) -> int:
    import argparse
    ap = argparse.ArgumentParser(description="List Grok TTS voices (does not synthesize audio)")
    ap.add_argument("command", nargs="?", default="voices", choices=["voices"])
    args = ap.parse_args(argv)
    if args.command == "voices":
        try:
            voices = list_voices()
        except GrokTtsError as err:
            print(f"ERROR: {err}")
            return 1
        for voice in voices:
            vid = voice.get("voice_id") or voice.get("id") or ""
            name = voice.get("name") or ""
            print(f"{vid}\t{name}".rstrip())
        return 0
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
