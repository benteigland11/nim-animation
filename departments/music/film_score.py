"""Music Department Generative Film Score Pipeline (Lyria 4 + Multimodal Critic + EBU R128 Mastering).

Extends the Cartograph Music Department alongside MIDI/SFZ rendering (`render.py`)
for feature-film and VFX score production:
  1. Spotting sheet schema & feature-runtime coverage validation (`ScoreProject`, `CueSpec`).
  2. Flagship 48 kHz stereo generation, instrumental motif-reference conditioning,
     and multi-turn localized editing via `gemini-api music -m lyria-4`.
  3. Dual-layer QA: objective DSP auditing (`validate.audit_wav`) + multimodal
     listening critique (`gemini-api analyze -m gemini-4-neon`).
  4. Two-pass EBU R128 LUFS cinema mastering (`intimate` / `dramatic` / `climax`),
     ID3 tagging, cover-art embedding, and interactive `review.html` + `CRITIQUE_REPORT.md`.
"""

from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass, field
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from typing import Any, Sequence


DEPT_DIR = Path(__file__).resolve().parent
if str(DEPT_DIR) not in sys.path:
    sys.path.insert(0, str(DEPT_DIR))

from validate import AudioAudit, audit_wav  # noqa: E402


CRITIQUE_SCHEMA: dict[str, Any] = {
    "type": "object",
    "properties": {
        "overall_score": {"type": "number", "minimum": 1, "maximum": 10},
        "meter_adherence_score": {"type": "number", "minimum": 1, "maximum": 10},
        "perceived_meter": {"type": "string"},
        "instrumentation_score": {"type": "number", "minimum": 1, "maximum": 10},
        "unwanted_elements": {"type": "array", "items": {"type": "string"}},
        "mood_and_restraint_score": {"type": "number", "minimum": 1, "maximum": 10},
        "narrative_fit_score": {"type": "number", "minimum": 1, "maximum": 10},
        "ending_quality_score": {"type": "number", "minimum": 1, "maximum": 10},
        "verdict": {"type": "string", "enum": ["PASS", "EDIT", "REGENERATE"]},
        "strengths": {"type": "array", "items": {"type": "string"}},
        "issues": {"type": "array", "items": {"type": "string"}},
        "recommended_edit_prompt": {"type": "string"},
        "summary": {"type": "string"},
    },
    "required": [
        "overall_score",
        "meter_adherence_score",
        "perceived_meter",
        "instrumentation_score",
        "unwanted_elements",
        "mood_and_restraint_score",
        "narrative_fit_score",
        "ending_quality_score",
        "verdict",
        "strengths",
        "issues",
        "recommended_edit_prompt",
        "summary",
    ],
}


@dataclass
class CueSpec:
    number: int
    cue_id: str
    act: str
    title: str
    beat: str
    meter: str
    bpm: int
    key: str
    target_duration_s: int
    loudness_tier: str
    prompt: str
    is_core_anchor: bool = False
    motif_ref_cue: str | None = None
    seed_ref_file: str | None = None
    meter_rule: str = "odd_meter_only"
    allow_percussion: bool = False
    notes: str = ""


@dataclass
class ScoreProject:
    title: str
    subtitle: str
    film_runtime_min: int
    sonic_dna: str
    cues: list[CueSpec] = field(default_factory=list)
    album_artist: str = "Original Motion Picture Soundtrack"
    year: str = "2026"


def load_workstation_config() -> dict[str, Any]:
    with open(DEPT_DIR / "workstation.json", encoding="utf-8") as f:
        return json.loads(f.read().replace("~/", f"{Path.home()}/"))


def load_score_project(path: str | Path) -> ScoreProject:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    cues = [CueSpec(**c) for c in data.get("cues", [])]
    return ScoreProject(
        title=data["title"],
        subtitle=data.get("subtitle", ""),
        film_runtime_min=int(data.get("film_runtime_min", 90)),
        sonic_dna=data.get("sonic_dna", ""),
        cues=cues,
        album_artist=data.get("album_artist", "Original Motion Picture Soundtrack"),
        year=str(data.get("year", "2026")),
    )


def save_score_project(project: ScoreProject, path: str | Path) -> Path:
    p = Path(path)
    p.parent.mkdir(parents=True, exist_ok=True)
    payload = asdict(project)
    p.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    return p


def validate_spotting_sheet(project: ScoreProject) -> dict[str, Any]:
    cfg = load_workstation_config()
    valid_tiers = set(cfg.get("lufs_tiers", {"intimate", "dramatic", "climax"}).keys())
    errors: list[str] = []
    warnings: list[str] = []
    seen_ids: set[str] = set()
    seen_nums: set[int] = set()
    total_s = 0

    for idx, cue in enumerate(project.cues, start=1):
        if cue.number != idx:
            warnings.append(f"Cue {cue.cue_id} has number={cue.number}, expected sequential {idx}")
        if cue.number in seen_nums:
            errors.append(f"Duplicate cue number: {cue.number}")
        seen_nums.add(cue.number)
        if cue.cue_id in seen_ids:
            errors.append(f"Duplicate cue_id: {cue.cue_id}")
        if cue.motif_ref_cue and cue.motif_ref_cue not in seen_ids:
            errors.append(
                f"Cue {cue.cue_id} references motif_ref_cue={cue.motif_ref_cue!r} which has not appeared earlier"
            )
        seen_ids.add(cue.cue_id)
        if cue.loudness_tier not in valid_tiers:
            errors.append(f"Cue {cue.cue_id} invalid loudness_tier={cue.loudness_tier!r} (valid: {sorted(valid_tiers)})")
        if cue.target_duration_s < 45 or cue.target_duration_s > 300:
            warnings.append(f"Cue {cue.cue_id} target_duration_s={cue.target_duration_s} outside ideal Lyria 4 range (45-300s)")
        prompt_lower = cue.prompt.lower()
        for blocked_ref in (
            "johannsson", "jóhannsson", "richter", "frahm", "zimmer", "williams",
            "morricone", "sakamoto", "hisashi", "hisaishi", "interstellar", "arrival",
        ):
            if blocked_ref in prompt_lower:
                warnings.append(
                    f"Cue {cue.cue_id} prompt references named artist/title {blocked_ref!r}; "
                    "Lyria 4 blocks artist/IP imitation prompts — describe instrumentation and craft instead"
                )
        total_s += cue.target_duration_s

    total_min = round(total_s / 60.0, 2)
    coverage_pct = round((total_min / max(1.0, float(project.film_runtime_min))) * 100.0, 1)
    if coverage_pct < 35.0:
        warnings.append(f"Score coverage ({coverage_pct}% of {project.film_runtime_min} min) is light for a full feature score")

    return {
        "ok": len(errors) == 0,
        "cue_count": len(project.cues),
        "total_target_s": total_s,
        "total_target_min": total_min,
        "coverage_pct": coverage_pct,
        "errors": errors,
        "warnings": warnings,
    }


def _bin(name: str) -> str:
    cfg = load_workstation_config()
    cand = cfg.get("binaries", {}).get(name, "")
    if cand and Path(cand).is_file():
        return cand
    found = shutil.which(name)
    if found:
        return found
    raise FileNotFoundError(f"Required binary not found: {name}")


def probe_duration(audio_path: str | Path) -> float:
    ffprobe = shutil.which("ffprobe") or "/usr/bin/ffprobe"
    res = subprocess.run(
        [
            ffprobe,
            "-v", "error",
            "-show_entries", "format=duration",
            "-of", "default=noprint_wrappers=1:nokey=1",
            str(audio_path),
        ],
        check=True,
        capture_output=True,
        text=True,
    )
    return float(res.stdout.strip())


def upload_audio_reference(audio_path: str | Path, cache_path: str | Path | None = None) -> tuple[str, str]:
    """Upload a purely instrumental audio reference to the Gemini Files API.

    Returns (file_uri, mime_type). Reuses cached URI if the file path + mtime match.
    """
    p = Path(audio_path).resolve()
    if not p.is_file():
        raise FileNotFoundError(f"Audio reference not found: {p}")

    mime = "audio/wav" if p.suffix.lower() == ".wav" else "audio/mp3"
    cache_file = Path(cache_path) if cache_path else None
    cache: dict[str, Any] = {}
    if cache_file and cache_file.is_file():
        try:
            cache = json.loads(cache_file.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            cache = {}

    key = f"{p}:{int(p.stat().st_mtime)}:{p.stat().st_size}"
    if key in cache and cache[key].get("uri"):
        return str(cache[key]["uri"]), str(cache[key].get("mime_type", mime))

    gemini_bin = _bin("gemini-api")
    res = subprocess.run(
        [gemini_bin, "files", "upload", str(p), "--wait"],
        check=True,
        capture_output=True,
        text=True,
    )
    uri = res.stdout.strip().splitlines()[-1].strip()
    if not uri.startswith("files/") and "files/" in uri:
        uri = "files/" + uri.split("files/", 1)[1].strip()

    if cache_file:
        cache[key] = {"uri": uri, "mime_type": mime, "path": str(p)}
        cache_file.parent.mkdir(parents=True, exist_ok=True)
        cache_file.write_text(json.dumps(cache, indent=2) + "\n", encoding="utf-8")
    return uri, mime


def _compose_lyria_prompt(cue: CueSpec, sonic_dna: str = "", has_ref_audio: bool = False) -> str:
    mins = cue.target_duration_s // 60
    secs = cue.target_duration_s % 60
    dur_str = f"{mins} minutes {secs} seconds" if secs else f"{mins} minutes"
    perc_clause = (
        "Very soft, subtle brushed snare whisper only; otherwise purely acoustic chamber strings and felt piano."
        if cue.allow_percussion
        else "Purely acoustic unpercussed chamber instrumentation (strings, felt piano, muted brass, bowed glass only)."
    )
    if cue.meter_rule == "odd_meter_only":
        if "7/8" in cue.meter:
            meter_clause = (
                "Strictly asymmetrical 7/8 time signature counting 1-2, 1-2, 1-2-3 "
                "(seven uneven eighth notes per bar, repeating a clear limping 2+2+3 lilt throughout)."
            )
        elif "5/4" in cue.meter:
            meter_clause = (
                "Strictly asymmetrical 5/4 time signature counting 1-2-3, 1-2 "
                "(five uneven beats per bar with an unmistakable 3+2 walking pulse throughout)."
            )
        elif "11/8" in cue.meter:
            meter_clause = (
                "Strictly asymmetrical 11/8 time signature counting 1-2-3, 1-2-3, 1-2-3, 1-2 "
                "(eleven uneven eighth notes per bar with a slow suspended 3+3+3+2 lilt throughout)."
            )
        else:
            meter_clause = f"Strictly asymmetrical {cue.meter} odd time signature throughout."
    elif cue.meter_rule == "transition_7_8_to_4_4":
        meter_clause = (
            "Begin in fragile, asymmetrical 7/8 time counting 1-2, 1-2, 1-2-3 for the first 50 seconds, "
            "then gently and emotionally resolve into a warm, steady, grounded 4/4 pulse for the climax and finale."
        )
    else:
        meter_clause = "Maintain a warm, steady, grounded 4/4 pulse throughout."

    ref_clause = (
        " Weave a recognizable melodic and timbral reprise of the attached instrumental reference motif, "
        "adapting it seamlessly into this cue's key, meter, and orchestration."
        if has_ref_audio
        else ""
    )
    return (
        f"Approximately {dur_str} long ({cue.target_duration_s} seconds). "
        f"Purely instrumental acoustic film score. "
        f"{meter_clause} {perc_clause} "
        f"{cue.prompt}{ref_clause} "
        f"Begin softly and conclude with a natural, lingering acoustic decay."
    )


def generate_cue(
    cue: CueSpec,
    out_path: str | Path,
    *,
    sonic_dna: str = "",
    ref_audio_path: str | Path | None = None,
    ref_cache_path: str | Path | None = None,
    previous_interaction_id: str | None = None,
    edit_instruction: str | None = None,
    model: str = "lyria-4",
    output_wav: bool = True,
) -> dict[str, Any]:
    """Generate or multi-turn edit a cue with Lyria 4 via `gemini-api music`."""
    gemini_bin = _bin("gemini-api")
    out_p = Path(out_path)
    out_p.parent.mkdir(parents=True, exist_ok=True)

    mime_out = "audio/wav" if output_wav else "audio/mpeg"
    body: dict[str, Any] = {
        "response_format": {"type": "audio", "mime_type": mime_out}
    }

    used_ref_uri: str | None = None
    prompt_used: str

    if previous_interaction_id and edit_instruction:
        prompt_used = (
            f"Purely instrumental film score edit (no vocals, no singing): {edit_instruction}"
        )
        body["previous_interaction_id"] = previous_interaction_id
        cmd = [
            gemini_bin,
            "music",
            prompt_used,
            "-m", model,
            "--body", json.dumps(body),
            "--out", str(out_p),
            "-o", "json",
        ]
    elif ref_audio_path is not None:
        used_ref_uri, ref_mime = upload_audio_reference(ref_audio_path, cache_path=ref_cache_path)
        prompt_used = _compose_lyria_prompt(cue, sonic_dna=sonic_dna, has_ref_audio=True)
        body["input"] = [
            {"type": "text", "text": prompt_used},
            {"type": "audio", "uri": used_ref_uri, "mime_type": ref_mime},
        ]
        cmd = [
            gemini_bin,
            "music",
            "-m", model,
            "--body", json.dumps(body),
            "--out", str(out_p),
            "-o", "json",
        ]
    else:
        prompt_used = _compose_lyria_prompt(cue, sonic_dna=sonic_dna, has_ref_audio=False)
        cmd = [
            gemini_bin,
            "music",
            prompt_used,
            "-m", model,
            "--body", json.dumps(body),
            "--out", str(out_p),
            "-o", "json",
        ]

    res = subprocess.run(cmd, capture_output=True, text=True, timeout=600)
    if res.returncode != 0:
        raise RuntimeError(
            f"gemini-api music failed (exit {res.returncode}):\nSTDERR:\n{res.stderr}\nSTDOUT:\n{res.stdout}"
        )
    raw_out = res.stdout.strip()
    meta: dict[str, Any] = {}
    try:
        meta = json.loads(raw_out)
    except json.JSONDecodeError:
        meta = {"raw_stdout": raw_out, "path": str(out_p)}

    actual_path = Path(meta.get("path") or out_p)
    if actual_path != out_p and actual_path.is_file():
        shutil.move(str(actual_path), str(out_p))
        actual_path = out_p

    dur_s = probe_duration(actual_path) if actual_path.is_file() else 0.0
    record = {
        "cue_id": cue.cue_id,
        "number": cue.number,
        "title": cue.title,
        "model": model,
        "path": str(actual_path),
        "duration_s": round(dur_s, 2),
        "size_bytes": actual_path.stat().st_size if actual_path.is_file() else 0,
        "response_id": meta.get("response_id", ""),
        "status": meta.get("status", "completed"),
        "mime_type": meta.get("mime_type", mime_out),
        "ref_audio_uri": used_ref_uri,
        "previous_interaction_id": previous_interaction_id,
        "prompt_used": prompt_used,
    }
    return record


def _ensure_wav_for_audit(audio_path: Path, tmp_dir: Path) -> Path:
    if audio_path.suffix.lower() == ".wav":
        # Check if 16-bit PCM; convert cleanly to 16-bit stereo 48kHz WAV for audio_wav_reader
        out_wav = tmp_dir / "audit_16bit.wav"
        ffmpeg = _bin("ffmpeg")
        subprocess.run(
            [ffmpeg, "-y", "-i", str(audio_path), "-c:a", "pcm_s16le", str(out_wav)],
            check=True,
            capture_output=True,
            text=True,
        )
        return out_wav
    out_wav = tmp_dir / "audit.wav"
    ffmpeg = _bin("ffmpeg")
    subprocess.run(
        [ffmpeg, "-y", "-i", str(audio_path), "-ar", "48000", "-ac", "2", "-c:a", "pcm_s16le", str(out_wav)],
        check=True,
        capture_output=True,
        text=True,
    )
    return out_wav


def _ensure_compact_mp3_for_analyze(audio_path: Path, tmp_dir: Path) -> Path:
    if audio_path.suffix.lower() == ".mp3" and audio_path.stat().st_size <= 12 * 1024 * 1024:
        return audio_path
    out_mp3 = tmp_dir / "critic_input.mp3"
    ffmpeg = _bin("ffmpeg")
    subprocess.run(
        [ffmpeg, "-y", "-i", str(audio_path), "-b:a", "128k", "-ar", "44100", str(out_mp3)],
        check=True,
        capture_output=True,
        text=True,
    )
    return out_mp3


def critique_cue(
    cue: CueSpec,
    audio_path: str | Path,
    *,
    sonic_dna: str = "",
    critic_model: str = "gemini-4-neon",
    pass_threshold: float = 8.0,
) -> dict[str, Any]:
    """Run objective DSP audit + Gemini 4 Neon multimodal listening critique on *audio_path*."""
    p = Path(audio_path)
    if not p.is_file():
        raise FileNotFoundError(f"Audio file not found for critique: {p}")

    with tempfile.TemporaryDirectory(prefix="cg_score_critic_") as tmp_str:
        tmp_dir = Path(tmp_str)
        audit_target = _ensure_wav_for_audit(p, tmp_dir)
        dsp: AudioAudit = audit_wav(audit_target)

        mp3_for_ai = _ensure_compact_mp3_for_analyze(p, tmp_dir)
        gemini_bin = _bin("gemini-api")

        question = (
            "You are a senior Hollywood film-score music supervisor and conductor (in the lineage of "
            "Jóhann Jóhannsson, Max Richter, and Nils Frahm). Listen carefully to this entire audio cue "
            "from start to finish and critique it rigorously against its Spotting Sheet specification.\n\n"
            f"GLOBAL SONIC DNA:\n{sonic_dna}\n\n"
            f"CUE SPECIFICATION:\n"
            f"- Track {cue.number:02d}: {cue.title} ({cue.act})\n"
            f"- Story Beat: {cue.beat}\n"
            f"- Required Meter: {cue.meter} (Rule: {cue.meter_rule})\n"
            f"- Target Tempo: ~{cue.bpm} BPM | Key/Mode: {cue.key}\n"
            f"- Target Duration: ~{cue.target_duration_s}s (Actual: {dsp.duration_s:.1f}s)\n"
            f"- Percussion Allowed: {'subtle brushed percussion only' if cue.allow_percussion else 'STRICTLY NONE (no drums)'}\n"
            f"- Vocals Allowed: STRICTLY NONE (purely instrumental)\n"
            f"- Intended Palette & Direction: {cue.prompt}\n\n"
            "GRADING RUBRIC:\n"
            "1. meter_adherence_score (1-10): Honor BOTH halves of the Global Sonic DNA — an off-kilter odd meter "
            "(7/8, 5/4, 11/8) OR a slow, suspended, unhurried non-human resting pulse (~50-58 BPM) with NO pop/rock backbeat. "
            "Score 9-10 for unmistakable true odd meter (7/8, 5/4, 11/8) or transcendent floating suspension; "
            "score 7-8 for a restrained, unhurried slow non-human resting pulse or subtle asymmetrical phrasing that avoids any steady pop/backbeat groove; "
            "score <= 5 only if it feels like an obvious straight-ahead pop/march 4/4 groove (or if Cue 17 fails to resolve into steady warm 4/4).\n"
            "2. instrumentation_score (1-10): Authentic close-mic felt piano, expressive solo cello, warm muted brass, bowed glass/harmonics, and restrained strings. "
            "List ANY unwanted elements (vocals, singing, spoken count-in, drum kit, percussion when forbidden, cheesy synth arps, loud trailer braams).\n"
            "3. mood_and_restraint_score (1-10): Intimate, academic, Dorian/Lydian melancholic-wonder restraint — never bombastic space-opera or sentimental pop.\n"
            "4. narrative_fit_score (1-10): Does the emotional arc serve the exact story beat?\n"
            "5. ending_quality_score (1-10): Clean, musical resolution/decay without abrupt cutoff or awkward silence?\n"
            "6. verdict:\n"
            f"   - PASS if overall_score >= {pass_threshold} and NO critical defects (zero vocals, zero forbidden percussion, strong restraint, clean ending).\n"
            "   - REGENERATE if it has vocals/speech, forbidden drums/percussion, bombastic/cheesy genre drift, or broken/abrupt audio.\n"
            "   - EDIT only for positive musical refinements (e.g. softer ending decay, warmer solo cello) — NEVER phrase edits with negative drum/vocal lists.\n"
            "Provide a concise POSITIVE-ONLY instrumentation/mood prompt tip in recommended_edit_prompt if not PASS (avoid naming forbidden instruments like 'drums' or 'vocals')."
        )

        body = {
            "response_format": {
                "type": "text",
                "mime_type": "application/json",
                "schema": CRITIQUE_SCHEMA,
            },
            "store": False,
        }
        res = subprocess.run(
            [
                gemini_bin,
                "generate",
                question,
                "-i", str(mp3_for_ai),
                "-m", critic_model,
                "--stream=false",
                "--body", json.dumps(body),
                "--jq",
                '[.steps[]? | select(.type=="model_output") | .content[]? | select(.type=="text") | .text] | join("")',
            ],
            capture_output=True,
            text=True,
            timeout=300,
        )
        if res.returncode != 0:
            raise RuntimeError(
                f"gemini-api generate (critic) failed (exit {res.returncode}):\nSTDERR:\n{res.stderr}\nSTDOUT:\n{res.stdout}"
            )
        ai_text = res.stdout.strip()
        ai_critique = json.loads(ai_text)

    # Combine objective DSP gates with multimodal listening verdict
    dsp_violations = [
        {
            "kind": v.kind.value if hasattr(v.kind, "value") else str(v.kind),
            "start_s": round(v.start_s, 2),
            "end_s": round(v.end_s, 2),
            "message": v.message,
        }
        for v in dsp.violations
    ]
    dsp_summary = {
        "duration_s": round(dsp.duration_s, 2),
        "sample_rate": dsp.sample_rate,
        "channels": dsp.channels,
        "peak_dbfs": round(dsp.peak_dbfs, 2),
        "dynamic_range_db": round(dsp.dynamic_range_db, 2),
        "mud_ratio_db": round(dsp.mud_ratio_db, 2),
        "energy_parts": [round(x, 4) for x in dsp.energy_parts],
        "peaks_in_middle": dsp.peaks_in_middle,
        "violations": dsp_violations,
    }

    # Enforce hard safety checks on top of AI critique
    unwanted_lower = " ".join(ai_critique.get("unwanted_elements", [])).lower()
    has_vocals = any(k in unwanted_lower for k in ("vocal", "singing", "lyric", "voice", "spoken", "count-in", "choir words"))
    has_forbidden_perc = (not cue.allow_percussion) and any(
        k in unwanted_lower for k in ("drum", "snare", "kick", "hi-hat", "cymbal", "percussion", "shaker", "tom")
    )
    effective_verdict = ai_critique["verdict"]
    if has_vocals or has_forbidden_perc:
        effective_verdict = "REGENERATE"
    elif dsp.duration_s < max(45.0, cue.target_duration_s * 0.45):
        effective_verdict = "REGENERATE"
        ai_critique.setdefault("issues", []).append(
            f"Track too short ({dsp.duration_s:.1f}s vs target {cue.target_duration_s}s)"
        )
    elif ai_critique["overall_score"] < pass_threshold and effective_verdict == "PASS":
        effective_verdict = "REGENERATE"

    return {
        "cue_id": cue.cue_id,
        "number": cue.number,
        "title": cue.title,
        "audio_path": str(p),
        "dsp": dsp_summary,
        "critic_model": critic_model,
        "critique": ai_critique,
        "effective_verdict": effective_verdict,
    }


def _extract_loudnorm_json(stderr_text: str) -> dict[str, str] | None:
    matches = re.findall(r"\{[^{}]*\"input_i\"[^{}]*\}", stderr_text, flags=re.DOTALL)
    if not matches:
        return None
    try:
        return json.loads(matches[-1])
    except json.JSONDecodeError:
        return None


def master_cue(
    raw_audio: str | Path,
    out_wav: str | Path,
    out_mp3: str | Path,
    cue: CueSpec,
    *,
    album_title: str,
    album_artist: str = "Original Motion Picture Soundtrack",
    year: str = "2026",
    total_tracks: int = 18,
    cover_jpg: str | Path | None = None,
) -> dict[str, Any]:
    """Two-pass EBU R128 cinema mastering -> 48kHz 16-bit WAV + 320kbps tagged MP3."""
    cfg = load_workstation_config()
    ffmpeg = _bin("ffmpeg")
    lufs_tiers = cfg.get("lufs_tiers", {})
    lt = lufs_tiers.get(cue.loudness_tier, {"i": -17.0, "tp": -1.5, "lra": 14.0})

    raw_p = Path(raw_audio)
    wav_p = Path(out_wav)
    mp3_p = Path(out_mp3)
    wav_p.parent.mkdir(parents=True, exist_ok=True)
    mp3_p.parent.mkdir(parents=True, exist_ok=True)

    dur_s = probe_duration(raw_p)
    fade_out_start = max(0.5, dur_s - 2.2)
    pre_chain = (
        f"highpass=f=28,"
        f"afade=t=in:st=0:d=0.06,"
        f"afade=t=out:st={fade_out_start:.3f}:d=2.2"
    )

    # Pass 1: measure true integrated LUFS & LRA
    measure_filter = f"{pre_chain},loudnorm=I={lt['i']}:TP={lt['tp']}:LRA={lt['lra']}:print_format=json"
    p1 = subprocess.run(
        [ffmpeg, "-y", "-i", str(raw_p), "-af", measure_filter, "-f", "null", "-"],
        check=True,
        capture_output=True,
        text=True,
    )
    stats = _extract_loudnorm_json(p1.stderr)

    # Pass 2: linear EBU R128 mastering (preserving natural film-score microdynamics!)
    if stats:
        master_filter = (
            f"{pre_chain},"
            f"loudnorm=I={lt['i']}:TP={lt['tp']}:LRA={lt['lra']}:linear=true:"
            f"measured_I={stats['input_i']}:measured_LRA={stats['input_lra']}:"
            f"measured_TP={stats['input_tp']}:measured_thresh={stats['input_thresh']}:"
            f"offset={stats['target_offset']}"
        )
    else:
        master_filter = f"{pre_chain},loudnorm=I={lt['i']}:TP={lt['tp']}:LRA={lt['lra']}:linear=true"

    subprocess.run(
        [
            ffmpeg, "-y",
            "-i", str(raw_p),
            "-af", master_filter,
            "-ar", "48000",
            "-ac", "2",
            "-c:a", "pcm_s16le",
            str(wav_p),
        ],
        check=True,
        capture_output=True,
        text=True,
    )

    # Encode 320 kbps CBR MP3 with full ID3v2.3 tags + optional embedded album cover
    mp3_cmd = [ffmpeg, "-y", "-i", str(wav_p)]
    if cover_jpg and Path(cover_jpg).is_file():
        mp3_cmd.extend(["-i", str(cover_jpg), "-map", "0:a", "-map", "1:v", "-c:v", "mjpeg", "-disposition:v:0", "attached_pic"])
    else:
        mp3_cmd.extend(["-map", "0:a"])

    comment = f"{cue.act} | {cue.meter}, ~{cue.bpm} BPM, {cue.key} | {cue.beat}"
    mp3_cmd.extend([
        "-c:a", "libmp3lame",
        "-b:a", "320k",
        "-ar", "48000",
        "-id3v2_version", "3",
        "-metadata", f"title={cue.title}",
        "-metadata", f"artist={album_artist}",
        "-metadata", f"album={album_title}",
        "-metadata", f"track={cue.number}/{total_tracks}",
        "-metadata", f"genre=Film Score",
        "-metadata", f"date={year}",
        "-metadata", f"comment={comment}",
        str(mp3_p),
    ])
    subprocess.run(mp3_cmd, check=True, capture_output=True, text=True)

    post_audit = audit_wav(wav_p)
    return {
        "cue_id": cue.cue_id,
        "number": cue.number,
        "title": cue.title,
        "wav_path": str(wav_p),
        "mp3_path": str(mp3_p),
        "duration_s": round(post_audit.duration_s, 2),
        "target_lufs": lt["i"],
        "peak_dbfs": round(post_audit.peak_dbfs, 2),
        "dynamic_range_db": round(post_audit.dynamic_range_db, 2),
        "mud_ratio_db": round(post_audit.mud_ratio_db, 2),
        "violations": [v.message for v in post_audit.violations],
    }


def produce_cue(
    project: ScoreProject,
    cue: CueSpec,
    work_dir: str | Path,
    *,
    ref_audio_path: str | Path | None = None,
    max_attempts: int = 3,
    pass_threshold: float = 8.0,
    model: str = "lyria-4",
    critic_model: str = "gemini-4-neon",
    output_wav: bool = True,
) -> dict[str, Any]:
    """Full generate -> multimodal critique -> iterative edit/regenerate loop for one cue."""
    wdir = Path(work_dir)
    raw_dir = wdir / "raw"
    crit_dir = wdir / "critiques"
    raw_dir.mkdir(parents=True, exist_ok=True)
    crit_dir.mkdir(parents=True, exist_ok=True)
    ref_cache = wdir / "ref_upload_cache.json"

    ext = "wav" if output_wav else "mp3"
    history: list[dict[str, Any]] = []
    best_record: dict[str, Any] | None = None
    best_score = -1.0

    prev_interaction_id: str | None = None
    next_edit_instruction: str | None = None
    regen_prompt_override: str | None = None

    for attempt in range(1, max_attempts + 1):
        out_audio = raw_dir / f"{cue.number:02d}_{cue.cue_id}_v{attempt}.{ext}"

        cue_for_attempt = cue
        if regen_prompt_override:
            cue_for_attempt = CueSpec(**{**asdict(cue), "prompt": f"{cue.prompt} {regen_prompt_override}"})

        gen_rec = generate_cue(
            cue_for_attempt,
            out_audio,
            sonic_dna=project.sonic_dna,
            ref_audio_path=ref_audio_path if not (prev_interaction_id and next_edit_instruction) else None,
            ref_cache_path=ref_cache,
            previous_interaction_id=prev_interaction_id if next_edit_instruction else None,
            edit_instruction=next_edit_instruction,
            model=model,
            output_wav=output_wav,
        )

        crit_rec = critique_cue(
            cue,
            out_audio,
            sonic_dna=project.sonic_dna,
            critic_model=critic_model,
            pass_threshold=pass_threshold,
        )

        score = float(crit_rec["critique"]["overall_score"])
        verdict = crit_rec["effective_verdict"]
        entry = {
            "attempt": attempt,
            "generation": gen_rec,
            "critique": crit_rec,
        }
        history.append(entry)

        # Track best clean take (strongly prefer takes with zero vocals/forbidden percussion)
        unwanted_l = " ".join(crit_rec["critique"].get("unwanted_elements", [])).lower()
        clean_penalty = 0.0
        if any(k in unwanted_l for k in ("vocal", "singing", "spoken", "count-in")):
            clean_penalty += 5.0
        if (not cue.allow_percussion) and any(k in unwanted_l for k in ("drum", "snare", "kick", "percussion", "cymbal")):
            clean_penalty += 3.0
        rank_score = score - clean_penalty

        if rank_score > best_score:
            best_score = rank_score
            best_record = entry

        if verdict == "PASS":
            break

        rec_edit = crit_rec["critique"].get("recommended_edit_prompt", "").strip()
        # Only use multi-turn EDIT when the take is already clean of vocals/forbidden percussion
        if verdict == "EDIT" and clean_penalty == 0.0 and gen_rec.get("response_id") and rec_edit:
            prev_interaction_id = gen_rec["response_id"]
            next_edit_instruction = rec_edit
            regen_prompt_override = None
        else:
            prev_interaction_id = None
            next_edit_instruction = None
            regen_prompt_override = (
                rec_edit
                if (rec_edit and not any(w in rec_edit.lower() for w in ("drum", "vocal", "4/4")))
                else "Focus strictly on intimate close-mic felt piano, expressive solo cello, and restrained chamber warmth."
            )

    assert best_record is not None
    # Symlink/copy winning take to canonical raw/<NN>_<cue_id>.<ext>
    selected_src = Path(best_record["generation"]["path"])
    canonical_raw = raw_dir / f"{cue.number:02d}_{cue.cue_id}.{ext}"
    shutil.copy2(selected_src, canonical_raw)

    summary = {
        "cue_id": cue.cue_id,
        "number": cue.number,
        "title": cue.title,
        "attempts": len(history),
        "selected_attempt": best_record["attempt"],
        "selected_path": str(canonical_raw),
        "selected_score": best_record["critique"]["critique"]["overall_score"],
        "selected_verdict": best_record["critique"]["effective_verdict"],
        "selected_interaction_id": best_record["generation"].get("response_id", ""),
        "history": history,
    }
    report_path = crit_dir / f"{cue.number:02d}_{cue.cue_id}.critique.json"
    report_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    return summary


def build_album_deliverables(
    project: ScoreProject,
    mastered_records: Sequence[dict[str, Any]],
    critique_summaries: Sequence[dict[str, Any]],
    out_dir: str | Path,
    cover_jpg: str | Path | None = None,
) -> dict[str, Path]:
    """Generate CRITIQUE_REPORT.md, SONGBOOK.md, and interactive review.html."""
    from review import ReviewTrack, build_review  # noqa: E402

    out_p = Path(out_dir)
    out_p.mkdir(parents=True, exist_ok=True)

    crit_by_id = {c["cue_id"]: c for c in critique_summaries}
    mast_by_id = {m["cue_id"]: m for m in mastered_records}

    # Copy cover into out_dir if present
    cover_name: str | None = None
    if cover_jpg and Path(cover_jpg).is_file():
        dst_cover = out_p / Path(cover_jpg).name
        if dst_cover.resolve() != Path(cover_jpg).resolve():
            shutil.copy2(cover_jpg, dst_cover)
        cover_name = dst_cover.name

    # Build CRITIQUE_REPORT.md
    total_s = sum(m["duration_s"] for m in mastered_records)
    lines = [
        f"# {project.title} — Score Critique & Mastering Report",
        "",
        f"- **Film Runtime:** {project.film_runtime_min} min",
        f"- **Total Score Duration:** {int(total_s // 60)}m {int(total_s % 60):02d}s ({len(mastered_records)} cues, {total_s / (project.film_runtime_min * 60.0) * 100:.1f}% coverage)",
        f"- **Master Format:** 48 kHz / 16-bit Stereo WAV & 320 kbps ID3-tagged MP3 (Two-Pass EBU R128 LUFS)",
        "",
        "| # | Cue | Act | Meter / BPM / Key | Dur | Tier (LUFS) | DR (dB) | Critic Score | Meter | Restraint | Verdict | Takes |",
        "|---:|---|---|---|---:|---:|---:|---:|---:|---:|---|---:|",
    ]
    review_tracks: list[ReviewTrack] = []
    for cue in project.cues:
        m = mast_by_id.get(cue.cue_id)
        if not m:
            continue
        c = crit_by_id.get(cue.cue_id)
        cs = c["history"][c["selected_attempt"] - 1]["critique"]["critique"] if c else {}
        dur_fmt = f"{int(m['duration_s'] // 60)}:{int(m['duration_s'] % 60):02d}"
        lines.append(
            f"| {cue.number:02d} | **{cue.title}** | {cue.act} | {cue.meter} · {cue.bpm} BPM · {cue.key} | "
            f"{dur_fmt} | {cue.loudness_tier} ({m['target_lufs']}) | {m['dynamic_range_db']:.1f} | "
            f"{cs.get('overall_score', '-')}/10 | {cs.get('meter_adherence_score', '-')}/10 | "
            f"{cs.get('mood_and_restraint_score', '-')}/10 | {c.get('selected_verdict', '-') if c else '-'} | "
            f"{c.get('attempts', 1) if c else 1} |"
        )
        audit = audit_wav(m["wav_path"])
        # For review.html audio_src, prefer MP3 if located in out_dir for fast streaming, else WAV
        wav_in_out = out_p / Path(m["wav_path"]).name
        mp3_in_out = out_p / Path(m["mp3_path"]).name
        audio_ref = mp3_in_out if mp3_in_out.is_file() else (wav_in_out if wav_in_out.is_file() else Path(m["wav_path"]))
        audit_for_ui = AudioAudit(
            wav_path=audio_ref,
            sample_rate=audit.sample_rate,
            channels=audit.channels,
            duration_s=audit.duration_s,
            peak_linear=audit.peak_linear,
            peak_dbfs=audit.peak_dbfs,
            rms_blocks=audit.rms_blocks,
            energy_parts=audit.energy_parts,
            peaks_in_middle=audit.peaks_in_middle,
            violations=audit.violations,
            dynamic_range_db=audit.dynamic_range_db,
            mud_ratio_db=audit.mud_ratio_db,
        )
        review_tracks.append(
            ReviewTrack(
                title=f"{cue.number:02d}. {cue.title}",
                concept=f"{cue.act} — {cue.beat} ({cue.meter}, ~{cue.bpm} BPM, {cue.key})",
                preset=f"lyria4_{cue.loudness_tier}",
                audit=audit_for_ui,
                loudness_tier=cue.loudness_tier,
            )
        )

    lines.extend(["", "## Per-Cue Critic Notes", ""])
    for cue in project.cues:
        c = crit_by_id.get(cue.cue_id)
        if not c:
            continue
        sel = c["history"][c["selected_attempt"] - 1]["critique"]
        cr = sel["critique"]
        lines.append(f"### {cue.number:02d}. {cue.title} ({cue.act})")
        lines.append(f"- **Perceived Meter:** {cr.get('perceived_meter', '')}")
        lines.append(f"- **Summary:** {cr.get('summary', '')}")
        if cr.get("strengths"):
            lines.append(f"- **Strengths:** {'; '.join(cr['strengths'])}")
        if cr.get("issues"):
            lines.append(f"- **Notes / Minor Caveats:** {'; '.join(cr['issues'])}")
        lines.append("")

    critique_md = out_p / "CRITIQUE_REPORT.md"
    critique_md.write_text("\n".join(lines), encoding="utf-8")

    songbook_md, review_html = build_review(
        review_tracks,
        out_dir=out_p,
        title=project.title,
        score_mode=True,
        default_mode="score",
        album_kicker="",
        album_subtitle=project.subtitle,
        cover_image_url=cover_name,
    )
    return {
        "critique_report": critique_md,
        "songbook": songbook_md,
        "review_html": review_html,
    }


def build_suite(
    project: ScoreProject,
    mastered_records: Sequence[dict[str, Any]],
    out_mp3: str | Path,
    out_timestamps_md: str | Path,
    *,
    cover_jpg: str | Path | None = None,
    cue_gap_s: float = 1.5,
    act_gap_s: float = 3.5,
) -> dict[str, Any]:
    """Assemble all mastered cues into a single continuous Full Soundtrack Suite MP3 + chapter timestamps."""
    ffmpeg = _bin("ffmpeg")
    mast_by_id = {m["cue_id"]: m for m in mastered_records}
    ordered = [(cue, mast_by_id[cue.cue_id]) for cue in project.cues if cue.cue_id in mast_by_id]
    if not ordered:
        raise ValueError("No mastered tracks available to build suite")

    out_p = Path(out_mp3)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    ts_p = Path(out_timestamps_md)
    ts_p.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="cg_score_suite_") as tmp_str:
        tmp_dir = Path(tmp_str)
        gap_cue_wav = tmp_dir / "gap_cue.wav"
        gap_act_wav = tmp_dir / "gap_act.wav"
        for dur, gpath in ((cue_gap_s, gap_cue_wav), (act_gap_s, gap_act_wav)):
            subprocess.run(
                [
                    ffmpeg, "-y",
                    "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo",
                    "-t", f"{dur:.3f}",
                    "-c:a", "pcm_s16le",
                    str(gpath),
                ],
                check=True,
                capture_output=True,
                text=True,
            )

        concat_lines: list[str] = []
        chapters: list[dict[str, Any]] = []
        cursor_s = 0.0
        for idx, (cue, rec) in enumerate(ordered):
            wav_p = Path(rec["wav_path"]).resolve()
            dur_s = float(rec["duration_s"])
            chapters.append({
                "number": cue.number,
                "title": cue.title,
                "act": cue.act,
                "meter": cue.meter,
                "bpm": cue.bpm,
                "key": cue.key,
                "start_s": round(cursor_s, 2),
                "duration_s": round(dur_s, 2),
                "is_core_anchor": cue.is_core_anchor,
            })
            concat_lines.append(f"file '{wav_p.as_posix()}'")
            cursor_s += dur_s
            if idx < len(ordered) - 1:
                next_act = ordered[idx + 1][0].act
                is_act_break = next_act != cue.act
                gap_file = gap_act_wav if is_act_break else gap_cue_wav
                concat_lines.append(f"file '{gap_file.as_posix()}'")
                cursor_s += act_gap_s if is_act_break else cue_gap_s

        concat_txt = tmp_dir / "concat.txt"
        concat_txt.write_text("\n".join(concat_lines) + "\n", encoding="utf-8")

        cmd = [ffmpeg, "-y", "-f", "concat", "-safe", "0", "-i", str(concat_txt)]
        if cover_jpg and Path(cover_jpg).is_file():
            cmd.extend([
                "-i", str(cover_jpg),
                "-map", "0:a", "-map", "1:v",
                "-c:v", "mjpeg", "-disposition:v:0", "attached_pic",
            ])
        else:
            cmd.extend(["-map", "0:a"])
        cmd.extend([
            "-c:a", "libmp3lame",
            "-b:a", "320k",
            "-ar", "48000",
            "-id3v2_version", "3",
            "-metadata", f"title={project.title} — Complete Soundtrack Suite",
            "-metadata", f"artist={project.album_artist}",
            "-metadata", f"album={project.title}",
            "-metadata", "genre=Film Score",
            "-metadata", f"date={project.year}",
            str(out_p),
        ])
        subprocess.run(cmd, check=True, capture_output=True, text=True)

    def _fmt_ts(sec: float) -> str:
        m = int(sec // 60)
        s = int(sec % 60)
        return f"{m:02d}:{s:02d}"

    md_lines = [
        f"# {project.title} — Complete Soundtrack Suite Timestamps",
        "",
        f"- **File:** `{out_p.name}`",
        f"- **Total Suite Runtime:** {_fmt_ts(cursor_s)} ({len(chapters)} cues across 3 Acts + End Credits)",
        f"- **Pacing:** {cue_gap_s:.1f}s breath between cues · {act_gap_s:.1f}s theatrical pause between Acts",
        "",
        "| Timestamp | # | Cue | Act | Meter / BPM / Key | Dur |",
        "|---:|---:|---|---|---|---:|",
    ]
    for ch in chapters:
        star = " ★" if ch["is_core_anchor"] else ""
        md_lines.append(
            f"| `{_fmt_ts(ch['start_s'])}` | {ch['number']:02d} | **{ch['title']}**{star} | {ch['act']} | "
            f"{ch['meter']} · {ch['bpm']} BPM · {ch['key']} | {_fmt_ts(ch['duration_s'])} |"
        )
    ts_p.write_text("\n".join(md_lines) + "\n", encoding="utf-8")
    return {
        "suite_mp3": str(out_p),
        "timestamps_md": str(ts_p),
        "total_duration_s": round(cursor_s, 2),
        "size_mb": round(out_p.stat().st_size / (1024 * 1024), 2),
        "cue_count": len(chapters),
    }


def _find_cue(project: ScoreProject, cue_id: str) -> CueSpec:
    for c in project.cues:
        if c.cue_id == cue_id or str(c.number) == cue_id or f"{c.number:02d}" == cue_id:
            return c
    raise KeyError(f"Cue not found in spotting sheet: {cue_id!r}")


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Cartograph Music Department — Generative Film Score Pipeline")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_val = sub.add_parser("validate-sheet", help="Validate a score spotting sheet JSON")
    p_val.add_argument("sheet", help="Path to spotting_sheet.json")

    p_crit = sub.add_parser("critique", help="Critique an existing audio file against a cue spec")
    p_crit.add_argument("sheet", help="Path to spotting_sheet.json")
    p_crit.add_argument("--cue", required=True, help="Cue ID or number")
    p_crit.add_argument("--audio", required=True, help="Path to audio file")
    p_crit.add_argument("--critic-model", default="gemini-4-neon")
    p_crit.add_argument("--save-work-dir", default=None, help="Optional work_dir to save canonical raw + critique JSON")

    p_prod = sub.add_parser("produce", help="Generate + critique + iteratively refine one or more cues")
    p_prod.add_argument("sheet", help="Path to spotting_sheet.json")
    p_prod.add_argument("--work-dir", required=True, help="Score working directory")
    p_prod.add_argument("--cues", nargs="+", required=True, help="Cue IDs or numbers to produce")
    p_prod.add_argument("--max-attempts", type=int, default=3)
    p_prod.add_argument("--pass-threshold", type=float, default=8.0)
    p_prod.add_argument("--model", default="lyria-4")
    p_prod.add_argument("--critic-model", default="gemini-4-neon")
    p_prod.add_argument("--mp3", action="store_true", help="Generate MP3 instead of WAV from Lyria 4")

    p_mast = sub.add_parser("master", help="Master produced cues into WAV + tagged MP3")
    p_mast.add_argument("sheet", help="Path to spotting_sheet.json")
    p_mast.add_argument("--work-dir", required=True)
    p_mast.add_argument("--out-dir", required=True)
    p_mast.add_argument("--cover", default=None)
    p_mast.add_argument("--cues", nargs="*", default=None, help="Optional subset of cue IDs")

    p_pkg = sub.add_parser("package", help="Build CRITIQUE_REPORT.md, SONGBOOK.md, and review.html")
    p_pkg.add_argument("sheet", help="Path to spotting_sheet.json")
    p_pkg.add_argument("--work-dir", required=True)
    p_pkg.add_argument("--out-dir", required=True)
    p_pkg.add_argument("--cover", default=None)

    p_suite = sub.add_parser("suite", help="Assemble all mastered cues into one continuous Full Soundtrack Suite MP3")
    p_suite.add_argument("sheet", help="Path to spotting_sheet.json")
    p_suite.add_argument("--work-dir", required=True)
    p_suite.add_argument("--out-mp3", required=True)
    p_suite.add_argument("--out-timestamps", required=True)
    p_suite.add_argument("--cover", default=None)

    args = parser.parse_args(argv)

    if args.cmd == "validate-sheet":
        proj = load_score_project(args.sheet)
        res = validate_spotting_sheet(proj)
        print(json.dumps(res, indent=2))
        return 0 if res["ok"] else 1

    if args.cmd == "critique":
        proj = load_score_project(args.sheet)
        cue = _find_cue(proj, args.cue)
        crit = critique_cue(cue, args.audio, sonic_dna=proj.sonic_dna, critic_model=args.critic_model)
        if args.save_work_dir:
            wdir = Path(args.save_work_dir)
            raw_dir = wdir / "raw"
            crit_dir = wdir / "critiques"
            raw_dir.mkdir(parents=True, exist_ok=True)
            crit_dir.mkdir(parents=True, exist_ok=True)
            src = Path(args.audio)
            canonical = raw_dir / f"{cue.number:02d}_{cue.cue_id}{src.suffix}"
            if src.resolve() != canonical.resolve():
                shutil.copy2(src, canonical)
            summary = {
                "cue_id": cue.cue_id,
                "number": cue.number,
                "title": cue.title,
                "attempts": 1,
                "selected_attempt": 1,
                "selected_path": str(canonical),
                "selected_score": crit["critique"]["overall_score"],
                "selected_verdict": crit["effective_verdict"],
                "selected_interaction_id": "",
                "history": [{"attempt": 1, "generation": {"path": str(src), "duration_s": crit["dsp"]["duration_s"]}, "critique": crit}],
            }
            (crit_dir / f"{cue.number:02d}_{cue.cue_id}.critique.json").write_text(
                json.dumps(summary, indent=2) + "\n", encoding="utf-8"
            )
        print(json.dumps(crit, indent=2))
        return 0

    if args.cmd == "produce":
        proj = load_score_project(args.sheet)
        wdir = Path(args.work_dir)
        results = []
        for cid in args.cues:
            cue = _find_cue(proj, cid)
            ref_path: Path | None = None
            if cue.motif_ref_cue:
                ref_cue = _find_cue(proj, cue.motif_ref_cue)
                for ext in ("wav", "mp3"):
                    cand = wdir / "raw" / f"{ref_cue.number:02d}_{ref_cue.cue_id}.{ext}"
                    if cand.is_file():
                        ref_path = cand
                        break
            if ref_path is None and cue.seed_ref_file:
                cand_seed = Path(cue.seed_ref_file)
                if not cand_seed.is_absolute():
                    cand_seed = wdir / cand_seed
                if cand_seed.is_file():
                    ref_path = cand_seed
            res = produce_cue(
                proj,
                cue,
                wdir,
                ref_audio_path=ref_path,
                max_attempts=args.max_attempts,
                pass_threshold=args.pass_threshold,
                model=args.model,
                critic_model=args.critic_model,
                output_wav=not args.mp3,
            )
            results.append({
                "cue_id": res["cue_id"],
                "title": res["title"],
                "attempts": res["attempts"],
                "score": res["selected_score"],
                "verdict": res["selected_verdict"],
                "path": res["selected_path"],
            })
        print(json.dumps(results, indent=2))
        return 0

    if args.cmd == "master":
        proj = load_score_project(args.sheet)
        wdir = Path(args.work_dir)
        out_dir = Path(args.out_dir)
        wav_dir = out_dir / "wav"
        wav_dir.mkdir(parents=True, exist_ok=True)
        selected = [_find_cue(proj, c) for c in args.cues] if args.cues else proj.cues
        mastered = []
        for cue in selected:
            raw_cand: Path | None = None
            for ext in ("wav", "mp3"):
                cand = wdir / "raw" / f"{cue.number:02d}_{cue.cue_id}.{ext}"
                if cand.is_file():
                    raw_cand = cand
                    break
            if raw_cand is None:
                raise FileNotFoundError(f"Missing produced raw audio for cue {cue.cue_id} in {wdir / 'raw'}")
            slug = f"{cue.number:02d}_{cue.cue_id}"
            m = master_cue(
                raw_cand,
                wav_dir / f"{slug}.wav",
                out_dir / f"{slug}.mp3",
                cue,
                album_title=proj.title,
                album_artist=proj.album_artist,
                year=proj.year,
                total_tracks=len(proj.cues),
                cover_jpg=args.cover,
            )
            mastered.append(m)
        manifest = wdir / "mastered_manifest.json"
        manifest.write_text(json.dumps(mastered, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(mastered, indent=2))
        return 0

    if args.cmd == "package":
        proj = load_score_project(args.sheet)
        wdir = Path(args.work_dir)
        out_dir = Path(args.out_dir)
        mastered = json.loads((wdir / "mastered_manifest.json").read_text(encoding="utf-8"))
        crits = []
        for cue in proj.cues:
            cp = wdir / "critiques" / f"{cue.number:02d}_{cue.cue_id}.critique.json"
            if cp.is_file():
                crits.append(json.loads(cp.read_text(encoding="utf-8")))
        paths = build_album_deliverables(proj, mastered, crits, out_dir, cover_jpg=args.cover)
        print(json.dumps({k: str(v) for k, v in paths.items()}, indent=2))
        return 0

    if args.cmd == "suite":
        proj = load_score_project(args.sheet)
        wdir = Path(args.work_dir)
        mastered = json.loads((wdir / "mastered_manifest.json").read_text(encoding="utf-8"))
        res = build_suite(
            proj,
            mastered,
            out_mp3=args.out_mp3,
            out_timestamps_md=args.out_timestamps,
            cover_jpg=args.cover,
        )
        print(json.dumps(res, indent=2))
        return 0

    return 1


if __name__ == "__main__":
    raise SystemExit(main())
