#!/usr/bin/env python3
"""Synthesize and mecha-vocalize fighting voices (grunts + combat comments) for Underdog.

Generates raw acted vocal takes via `gemini-api tts` (cached by content hash under
`examples/underdog/voices/raw/`), checks vocal register (F0) to guard against TTS
speaker glitches, and processes each cue through `departments/sound-design/mecha_voice.py`
into 48 kHz mono PCM WAVs under `examples/underdog/voices/processed/`.

Usage:
    python3 examples/underdog/build_fight_voices.py [--reprocess-only] [--only id1,id2]
"""
from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import sys
import time
from pathlib import Path

import numpy as np
import soundfile as sf

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(REPO / "departments/sound-design"))
from mecha_voice import mecha_vocalize  # noqa: E402

VOICES_DIR = HERE / "voices"
RAW_DIR = VOICES_DIR / "raw"
PROC_DIR = VOICES_DIR / "processed"

# Locked two-bot combat cast: starkly contrasted raw voices before mecha DSP.
CAST = {
    "bw": {"voice": "Algenib", "profile": "titan", "max_f0": 175.0},
    "gt": {"voice": "Orus", "profile": "scrapper", "max_f0": 200.0},
}

# 18 fighting cues: 5 sharp combat comments + 13 physical grunts/roars/impacts.
# Timing anchor expressions are resolved in examples/underdog/mix.py against cues.json.
CUES = [
    # --- Breakwater (40-tonne crimson semi-truck titan) ---
    {
        "id": "bw_slam_roar",
        "who": "bw",
        "kind": "grunt",
        "text": "Rraaagh!",
        "style": "ferocious guttural heavy battle roar slamming both fists down with massive brute strength, deep gravelly male voice",
        "is_roar": True,
        "extra_semitones": -0.8,
        "tempo": 0.94,
    },
    {
        "id": "bw_swing_grunt",
        "who": "bw",
        "kind": "grunt",
        "text": "Hraagh!",
        "style": "sharp explosive violent punch exertion grunt swinging hard, deep gravelly angry male fighter",
        "is_roar": True,
        "extra_semitones": -0.5,
        "tempo": 1.05,
    },
    {
        "id": "bw_stand_still",
        "who": "bw",
        "kind": "comment",
        "text": "Stand still!",
        "style": "furious growling deep gravelly male threat snarling in combat rage, short sharp bark",
        "is_roar": False,
        "extra_semitones": -0.4,
        "tempo": 1.02,
    },
    {
        "id": "bw_impact_groan",
        "who": "bw",
        "kind": "grunt",
        "text": "Uughh!",
        "style": "heavy staggered gut-punched impact groan, startled giant deep gravelly male taking a blow on his back",
        "is_roar": True,
        "extra_semitones": -0.6,
        "tempo": 1.04,
    },
    {
        "id": "bw_recoil_1",
        "who": "bw",
        "kind": "grunt",
        "text": "Ghhk!",
        "style": "very short sharp choked recoil grunt taking a hard punch to the neck, deep gravelly male",
        "is_roar": True,
        "extra_semitones": -0.3,
        "tempo": 1.12,
    },
    {
        "id": "bw_recoil_2",
        "who": "bw",
        "kind": "grunt",
        "text": "Aargh!",
        "style": "short angry pained impact grunt taking a second hard strike, deep gravelly male",
        "is_roar": True,
        "extra_semitones": -0.5,
        "tempo": 1.10,
    },
    {
        "id": "bw_gotcha",
        "who": "bw",
        "kind": "comment",
        "text": "Gotcha!",
        "style": "savage triumphant deep gravelly male snarl clamping both hands onto a slippery opponent",
        "is_roar": False,
        "extra_semitones": -0.5,
        "tempo": 1.06,
    },
    {
        "id": "bw_throw_roar",
        "who": "bw",
        "kind": "grunt",
        "text": "Rraaaaghh!",
        "style": "colossal maximum-effort overhead heave battle roar hurling a heavy opponent down the street, furious deep gravelly male",
        "is_roar": True,
        "extra_semitones": -1.0,
        "tempo": 0.92,
    },
    {
        "id": "bw_knee_agony",
        "who": "bw",
        "kind": "grunt",
        "text": "Gaaaaargh!",
        "style": "devastating raw screaming metallic agony roar as leg is violently torn off, collapsing deep gravelly giant male",
        "is_roar": True,
        "short_circuit": True,
        "extra_semitones": -1.1,
        "tempo": 0.88,
    },
    {
        "id": "bw_down_groan",
        "who": "bw",
        "kind": "grunt",
        "text": "Uuuugh...",
        "style": "weak defeated ragged low powering-down groan lying wrecked on the street, deep gravelly male",
        "is_roar": True,
        "extra_semitones": -1.4,
        "tempo": 0.88,
    },
    # --- GT / Underdog (nimble blue-and-white Ford GT scrapper) ---
    {
        "id": "gt_too_slow",
        "who": "gt",
        "kind": "comment",
        "text": "Too slow, big guy.",
        "style": "cocky crisp amused agile male fighter taunting a giant after dodging him, snappy pace",
        "is_roar": False,
        "extra_semitones": 0.0,
        "tempo": 1.06,
    },
    {
        "id": "gt_leap_grunt",
        "who": "gt",
        "kind": "grunt",
        "text": "Hup!",
        "style": "tight explosive quick athletic vaulting leap grunt, nimble fierce young male fighter",
        "is_roar": True,
        "extra_semitones": 0.2,
        "tempo": 1.12,
    },
    {
        "id": "gt_hit_1",
        "who": "gt",
        "kind": "grunt",
        "text": "Hah!",
        "style": "sharp quick crisp punch exertion grunt, fierce agile male fighter",
        "is_roar": True,
        "extra_semitones": 0.0,
        "tempo": 1.15,
    },
    {
        "id": "gt_hit_2",
        "who": "gt",
        "kind": "grunt",
        "text": "Hgh!",
        "style": "harder aggressive second strike exertion grunt, fierce intense agile male fighter",
        "is_roar": True,
        "extra_semitones": -0.2,
        "tempo": 1.14,
    },
    {
        "id": "gt_hit_3",
        "who": "gt",
        "kind": "grunt",
        "text": "Raagh!",
        "style": "all-out third heavy hammer-blow exertion yell, fierce agile male fighter",
        "is_roar": True,
        "extra_semitones": -0.4,
        "tempo": 1.08,
    },
    {
        "id": "gt_thrown_oof",
        "who": "gt",
        "kind": "grunt",
        "text": "Ghh—oof!",
        "style": "wind-knocked-out slamming hard onto concrete crash grunt, tough agile male fighter",
        "is_roar": True,
        "extra_semitones": -0.2,
        "tempo": 1.04,
    },
    {
        "id": "gt_my_turn",
        "who": "gt",
        "kind": "comment",
        "text": "My turn.",
        "style": "intense low determined gritty male combat growl locking onto target, sharp badass focus",
        "profile": "car_grille",
        "is_roar": False,
        "extra_semitones": -0.3,
        "tempo": 1.05,
    },
    {
        "id": "gt_stay_down",
        "who": "gt",
        "kind": "comment",
        "text": "Stay down.",
        "style": "cool calm slightly breathless badass victor male line standing over a defeated giant, quiet authority",
        "is_roar": False,
        "extra_semitones": -0.2,
        "tempo": 0.96,
    },
]


def estimate_f0(y: np.ndarray, sr: int) -> float:
    y = np.asarray(y, dtype=np.float64)
    if y.ndim > 1:
        y = y.mean(axis=1)
    win = max(64, int(0.04 * sr))
    hop = max(32, int(0.01 * sr))
    if len(y) < win:
        return 0.0
    lo, hi = max(1, int(sr / 360.0)), min(win - 1, int(sr / 65.0))
    f0s = []
    for s in range(0, len(y) - win, hop):
        seg = y[s : s + win]
        if float(np.sqrt(np.mean(seg * seg))) < 0.018:
            continue
        seg = seg - float(np.mean(seg))
        ac = np.correlate(seg, seg, mode="full")[win - 1 :]
        if ac[0] <= 1e-12:
            continue
        pk = lo + int(np.argmax(ac[lo:hi]))
        if ac[pk] / ac[0] > 0.42:
            f0s.append(float(sr) / float(pk))
    return float(np.median(f0s)) if f0s else 0.0


def cue_hash(c: dict) -> str:
    cast = CAST[c["who"]]
    payload = json.dumps(
        {"voice": cast["voice"], "text": c["text"], "style": c["style"]},
        sort_keys=True,
    )
    return hashlib.sha256(payload.encode()).hexdigest()[:12]


def synth_raw(c: dict, out_wav: Path, force: bool = False) -> bool:
    """Returns True if an API request was made (for rate-limit pacing)."""
    if out_wav.exists() and not force:
        return False
    cast = CAST[c["who"]]
    check_f0 = (c.get("kind") == "comment")
    best_y, best_sr, best_f0 = None, 24000, 999.0
    cur_style = c["style"]
    max_tries = 2 if check_f0 else 1
    attempt = 0
    while attempt < max_tries:
        tmp_wav = out_wav.with_suffix(f".try{attempt}.wav")
        cmd = [
            "gemini-api", "tts", c["text"],
            "--voice", cast["voice"],
            "--language", "en-US",
            "--style", cur_style,
            "--out", str(tmp_wav),
        ]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0:
            err = res.stderr.strip() or res.stdout.strip()
            if "429" in err or "rate_limit" in err or "too_many_requests" in err:
                print(f"  [429] {c['id']:16s} rate-limited; waiting 25s before retry...", flush=True)
                time.sleep(25.0)
                continue
            raise RuntimeError(f"gemini-api tts failed on {c['id']}: {err}")
        actual = Path(res.stdout.strip().splitlines()[-1]) if res.stdout.strip() else tmp_wav
        y, sr = sf.read(actual, dtype="float64")
        if y.ndim > 1:
            y = y.mean(axis=1)
        f0 = estimate_f0(y, sr)
        dur = len(y) / sr
        ok = (not check_f0) or (f0 == 0.0) or (f0 <= cast["max_f0"])
        note = "" if ok else f" [HIGH F0={f0:.0f}Hz > {cast['max_f0']:.0f}Hz]"
        print(f"  [TTS] {c['id']:16s} try {attempt+1}: dur={dur:.2f}s f0={f0:.0f}Hz{note}", flush=True)
        if actual.exists():
            actual.unlink(missing_ok=True)
        if tmp_wav.exists():
            tmp_wav.unlink(missing_ok=True)
        if best_y is None or (ok and best_f0 > cast["max_f0"]) or (f0 < best_f0 and not ok):
            best_y, best_sr, best_f0 = y, sr, f0
        attempt += 1
        if ok:
            break
        cur_style = f"deep low baritone male voice, {cur_style}"
        time.sleep(6.8)
    sf.write(out_wav, best_y, best_sr, subtype="PCM_16")
    return True


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--tts-only", action="store_true", help="Only synthesize/cache raw Gemini TTS takes")
    ap.add_argument("--reprocess-only", action="store_true", help="Skip TTS and re-run mecha DSP on cached raw takes")
    ap.add_argument("--force-tts", action="store_true", help="Re-synthesize raw TTS even if cached")
    ap.add_argument("--only", default="", help="Comma-separated cue IDs to process")
    args = ap.parse_args()

    RAW_DIR.mkdir(parents=True, exist_ok=True)
    PROC_DIR.mkdir(parents=True, exist_ok=True)
    only_set = {s.strip() for s in args.only.split(",") if s.strip()}

    manifest = []
    for idx, c in enumerate(CUES):
        if only_set and c["id"] not in only_set:
            continue
        h = cue_hash(c)
        raw_wav = RAW_DIR / f"{c['id']}_{h}.wav"
        if not args.reprocess_only:
            did_api = synth_raw(c, raw_wav, force=args.force_tts)
            if did_api:
                time.sleep(6.6)
        if args.tts_only:
            continue
        if not raw_wav.exists():
            raise FileNotFoundError(f"Missing raw take {raw_wav} (run without --reprocess-only first)")
        raw_y, raw_sr = sf.read(raw_wav, dtype="float64")
        prof = c.get("profile") or CAST[c["who"]]["profile"]
        proc_y, proc_sr = mecha_vocalize(
            raw_y,
            raw_sr,
            prof,
            is_roar=bool(c.get("is_roar", False)),
            short_circuit=bool(c.get("short_circuit", False)),
            tempo=float(c.get("tempo", 1.0)),
            extra_semitones=float(c.get("extra_semitones", 0.0)),
            seed=700 + idx * 31,
        )
        proc_wav = PROC_DIR / f"{c['id']}.wav"
        sf.write(proc_wav, proc_y, proc_sr, subtype="PCM_24")
        dur = len(proc_y) / proc_sr
        print(f"  [MECHA] {c['id']:16s} ({prof:10s}) -> {dur:.2f}s  '{c['text']}'", flush=True)
        manifest.append({
            "id": c["id"],
            "who": c["who"],
            "kind": c["kind"],
            "profile": prof,
            "text": c["text"],
            "raw": str(raw_wav.relative_to(HERE)),
            "processed": str(proc_wav.relative_to(HERE)),
            "duration_s": round(dur, 4),
        })

    if not only_set and not args.tts_only:
        (VOICES_DIR / "manifest.json").write_text(json.dumps({"cues": manifest}, indent=2) + "\n")
        print(f"\nWrote {len(manifest)} processed Transformer cues -> {PROC_DIR}")


if __name__ == "__main__":
    main()
