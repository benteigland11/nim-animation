#!/usr/bin/env python3
"""Cartograph Voice Department — Acoustic Scene Mixer, Sidechain Score Bed & Headless Audio QA.

Reads `<scene>_aligned.json` from `tts_bridge.py`, places every actor in stereo field & acoustic space
(`canteen_back_table`, `brick_study`, `downtown_glass`, `cabin_comms`, `dry_studio`) with organic
room tone and natural turn-taking overlaps, optionally ducks a film score underscore beneath dialogue,
masters to EBU R128 -16 LUFS, and runs headless audio QA.
"""
from __future__ import annotations
import argparse, json, subprocess
from pathlib import Path
import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfiltfilt, fftconvolve

DEPT_DIR = Path(__file__).resolve().parent
SR = 48000


def make_room_ir(sr: int, decay_ms: float, wet: float, seed: int = 42) -> tuple[np.ndarray, np.ndarray]:
    """Generate a subtle, natural close-mic room IR normalized by true L2 energy (never RMS/mean)."""
    rng = np.random.default_rng(seed)
    # Keep film dialogue room tails tight and warm (no cavernous slapback)
    eff_decay_ms = min(float(decay_ms), 220.0)
    n = max(512, int(sr * (eff_decay_ms / 1000.0) * 1.8))
    t = np.arange(n) / sr
    tau = max(0.025, (eff_decay_ms / 1000.0) / 3.5)
    # Smooth onset + warm exponential decay (no discrete single-sample slapback spikes)
    onset = np.clip(t / 0.012, 0.0, 1.0)
    env = onset * np.exp(-t / tau)
    ir_l = rng.standard_normal(n) * env
    ir_r = rng.standard_normal(n) * env
    # Warm wood/brick high-frequency absorption above 2.6 kHz, remove sub-120 Hz mud
    sos_lp = butter(2, 2600.0, btype="lowpass", fs=sr, output="sos")
    sos_hp = butter(2, 120.0, btype="highpass", fs=sr, output="sos")
    ir_l = sosfiltfilt(sos_hp, sosfiltfilt(sos_lp, ir_l))
    ir_r = sosfiltfilt(sos_hp, sosfiltfilt(sos_lp, ir_r))
    # Clear direct arrival window (first 6 ms)
    ir_l[: int(sr * 0.006)] = 0.0
    ir_r[: int(sr * 0.006)] = 0.0
    # True L2 energy normalization per channel so `wet` directly equals linear wet/dry RMS gain!
    # e.g. wet=0.06 -> ~ -24 dB subtle close-mic room air (zero audible echo)
    l2_l = float(np.sqrt(np.sum(ir_l ** 2))) + 1e-12
    l2_r = float(np.sqrt(np.sum(ir_r ** 2))) + 1e-12
    gain = float(np.clip(wet, 0.0, 0.25)) * 0.65
    ir_l = (ir_l / l2_l) * gain
    ir_r = (ir_r / l2_r) * gain
    return ir_l, ir_r


def make_room_tone(n: int, sr: int, level_db: float, seed: int = 7) -> np.ndarray:
    """Warm, unobtrusive studio/canteen pink room tone (never sterile digital zero)."""
    rng = np.random.default_rng(seed)
    w = rng.standard_normal((n, 2))
    # Pink-ish gentle low-frequency rolloff (40..1800 Hz)
    sos_lp = butter(2, 900.0, btype="lowpass", fs=sr, output="sos")
    sos_hp = butter(2, 45.0, btype="highpass", fs=sr, output="sos")
    out = np.zeros_like(w)
    for ch in range(2):
        x = sosfiltfilt(sos_hp, sosfiltfilt(sos_lp, w[:, ch]))
        x /= (np.sqrt(np.mean(x ** 2)) + 1e-12)
        out[:, ch] = x * (10.0 ** (level_db / 20.0))
    return out


def make_cafe_foley(n: int, sr: int, seed: int = 108) -> np.ndarray:
    """Subtle, grounded distant cafe atmosphere: soft porcelain cup clinks and faint steam wand."""
    rng = np.random.default_rng(seed)
    out = np.zeros((n, 2), dtype=np.float64)
    total_sec = n / sr
    # Sparse soft porcelain cup/saucer clinks far off-axis (never competing with center dialogue)
    t_cur = 1.8
    while t_cur < total_sec - 2.0:
        pan = float(rng.choice([-0.72, -0.58, 0.62, 0.76]))
        ang = (pan + 1.0) * (np.pi / 4.0)
        gL, gR = np.cos(ang), np.sin(ang)
        pitch = rng.uniform(0.85, 1.15)
        for off_s, amp in [(0.0, 1.0), (rng.uniform(0.055, 0.11), 0.52)]:
            dur = 0.28
            m = int(sr * dur)
            tt = np.arange(m) / sr
            hit = np.zeros(m, dtype=np.float64)
            for freq, w, dec in [(410, 0.55, 0.018), (1420, 0.40, 0.042), (2290, 0.28, 0.058), (3920, 0.14, 0.036)]:
                hit += w * np.sin(2.0 * np.pi * (freq * pitch) * tt) * np.exp(-tt / dec)
            hit *= 0.0055 * amp
            i0 = int(round((t_cur + off_s) * sr))
            i1 = min(n, i0 + m)
            if i1 > i0:
                out[i0:i1, 0] += hit[: i1 - i0] * gL
                out[i0:i1, 1] += hit[: i1 - i0] * gR
        t_cur += rng.uniform(7.5, 13.5)

    # Very faint distant espresso steam wand bursts (every ~18-24s, far off-axis)
    t_st = 4.2
    while t_st < total_sec - 4.0:
        sec = rng.uniform(1.3, 2.0)
        m = int(sr * sec)
        tt = np.arange(m) / sr
        env = np.minimum(1.0, tt / 0.18) * np.clip((sec - tt) / 0.55, 0.0, 1.0)
        w = rng.standard_normal(m)
        sos_air = butter(2, [1400.0, 5200.0], btype="bandpass", fs=sr, output="sos")
        sos_milk = butter(2, [500.0, 1350.0], btype="bandpass", fs=sr, output="sos")
        steam = env * (sosfiltfilt(sos_air, w) * 0.0016 + sosfiltfilt(sos_milk, w) * 0.0022)
        pan = float(rng.choice([-0.78, 0.74]))
        ang = (pan + 1.0) * (np.pi / 4.0)
        i0 = int(round(t_st * sr))
        i1 = min(n, i0 + m)
        if i1 > i0:
            out[i0:i1, 0] += steam[: i1 - i0] * np.cos(ang)
            out[i0:i1, 1] += steam[: i1 - i0] * np.sin(ang)
        t_st += rng.uniform(18.0, 26.0)
    return out


def eq_voice(y: np.ndarray, sr: int, hp_hz: float, lp_hz: float, warmth_db: float) -> np.ndarray:
    x = np.asarray(y, dtype=np.float64)
    if hp_hz > 25.0:
        sos_hp = butter(2, hp_hz, btype="highpass", fs=sr, output="sos")
        x = sosfiltfilt(sos_hp, x)
    if lp_hz < sr * 0.45:
        sos_lp = butter(2, lp_hz, btype="lowpass", fs=sr, output="sos")
        x = sosfiltfilt(sos_lp, x)
    if abs(warmth_db) > 0.1:
        # Subtle warm chest shelf below 260 Hz
        sos_low = butter(1, 260.0, btype="lowpass", fs=sr, output="sos")
        low = sosfiltfilt(sos_low, x)
        g = (10.0 ** (warmth_db / 20.0)) - 1.0
        x = x + g * low
    return x


def load_score_stereo(score_path: Path, start_sec: float, duration_sec: float, sr: int = SR) -> np.ndarray:
    tmp_wav = score_path.parent / f"._tmp_score_slice_{sr}.wav"
    # Keep temp inside /tmp-free scratch via out_dir if caller passes absolute path; use pipe instead!
    cmd = [
        "ffmpeg", "-y", "-loglevel", "error",
        "-ss", f"{start_sec:.3f}", "-t", f"{duration_sec + 2.0:.3f}",
        "-i", str(score_path), "-ac", "2", "-ar", str(sr), "-f", "f32le", "pipe:1",
    ]
    res = subprocess.run(cmd, capture_output=True, check=True)
    arr = np.frombuffer(res.stdout, dtype=np.float32).astype(np.float64)
    n_frames = len(arr) // 2
    st = arr[: n_frames * 2].reshape(n_frames, 2)
    need = int(round(duration_sec * sr))
    if len(st) < need:
        st = np.pad(st, ((0, need - len(st)), (0, 0)))
    return st[:need]


def master_lufs(in_wav: Path, out_wav: Path, out_mp3: Path, target_lufs: float = -16.0, tp: float = -1.5):
    """Constant-gain linear mastering + transparent peak limiter (ZERO dynamic noise-floor pumping in silences)."""
    y, sr = sf.read(in_wav)
    y = np.asarray(y, dtype=np.float64)
    mono = np.mean(y, axis=1) if y.ndim > 1 else y
    win = max(1, int(sr * 0.03))
    env = np.convolve(np.abs(mono), np.ones(win) / win, mode="same")
    pk = float(np.max(env)) + 1e-12
    active = mono[env > 0.06 * pk]
    if len(active) < int(sr * 0.1):
        active = mono
    act_rms_db = 20.0 * np.log10(float(np.sqrt(np.mean(active ** 2))) + 1e-12)
    # Target active dialogue RMS near target_lufs - 1.5 dB with one fixed linear gain (no AGC pumping!)
    gain_db = float(np.clip((target_lufs - 1.5) - act_rms_db, -12.0, 12.0))
    y_g = y * (10.0 ** (gain_db / 20.0))
    lim_lin = 10.0 ** (tp / 20.0)
    # Gentle transparent soft-knee peak guard only if transients exceed true peak ceiling
    mx = float(np.max(np.abs(y_g)))
    if mx > lim_lin:
        y_g = np.tanh(y_g / lim_lin) * lim_lin
    sf.write(out_wav, np.clip(y_g, -0.99, 0.99), sr, subtype="PCM_16")
    subprocess.run([
        "ffmpeg", "-y", "-loglevel", "error", "-i", str(out_wav),
        "-codec:a", "libmp3lame", "-b:a", "256k", str(out_mp3),
    ], check=True)


def audit_wav(wav_path: Path) -> dict[str, float]:
    y, sr = sf.read(wav_path)
    y = np.asarray(y, dtype=np.float64)
    if y.ndim == 1:
        y = np.stack([y, y], axis=1)
    peak = float(np.max(np.abs(y)))
    peak_dbfs = 20.0 * np.log10(max(peak, 1e-12))
    rms = float(np.sqrt(np.mean(y ** 2)))
    rms_dbfs = 20.0 * np.log10(max(rms, 1e-12))
    clipped = int(np.sum(np.abs(y) >= 0.995))
    return {
        "durationSec": round(len(y) / sr, 2),
        "peakDbfs": round(peak_dbfs, 2),
        "rmsDbfs": round(rms_dbfs, 2),
        "clippedSamples": clipped,
    }


def mix_scene(aligned_path: Path, out_dir: Path, score_override: Path | None = None,
              dry: bool = False, cafe_foley: bool = False):
    cfg = json.loads((DEPT_DIR / "workstation.json").read_text())
    doc = json.loads(aligned_path.read_text())
    space_name = "dry_studio" if dry else doc.get("space", "canteen_back_table")
    sp = cfg["spaces"].get(space_name, cfg["spaces"]["dry_studio"])

    beats = doc["beats"]
    lead_sec = 0.55
    tail_sec = 1.40

    # Compute exact timeline start/end for every beat (honoring pauseAfterMs & overlapMs!)
    cursor = lead_sec
    placements = []
    for b in beats:
        y, sr = sf.read(b["wavPath"])
        assert sr == SR
        if y.ndim > 1:
            y = np.mean(y, axis=1)
        ov = min(b.get("overlapMs", 0) / 1000.0, max(0.0, cursor - lead_sec))
        t0 = max(0.15, cursor - ov)
        t1 = t0 + len(y) / SR
        placements.append((t0, t1, y, b))
        cursor = t1 + b.get("pauseAfterMs", 350) / 1000.0

    total_sec = cursor + tail_sec
    n_tot = int(round(total_sec * SR))
    dry_bus = np.zeros((n_tot, 2), dtype=np.float64)
    wet_send = np.zeros((n_tot, 2), dtype=np.float64)
    speech_env = np.zeros(n_tot, dtype=np.float64)

    timeline_rows = []
    for t0, t1, y, b in placements:
        y_eq = eq_voice(y, SR, sp["hp_hz"], sp["lp_hz"], sp["warmth_db"])
        g_lin = 10.0 ** (float(b.get("gainDb", 0.0)) / 20.0)
        y_eq *= g_lin
        # Constant-power stereo pan (-1..+1, kept intimate +-0.45 for film dialogue!)
        pan = float(np.clip(b.get("pan", 0.0), -0.75, 0.75))
        ang = (pan + 1.0) * (np.pi / 4.0)
        gL, gR = np.cos(ang), np.sin(ang)
        prox = float(np.clip(b.get("proximity", 0.75), 0.15, 1.0))
        send_amt = 1.25 - 0.75 * prox  # closer actor -> drier, farther -> more room!

        i0 = int(round(t0 * SR))
        i1 = min(n_tot, i0 + len(y_eq))
        seg = y_eq[: i1 - i0]
        dry_bus[i0:i1, 0] += seg * gL
        dry_bus[i0:i1, 1] += seg * gR
        wet_send[i0:i1, 0] += seg * gL * send_amt
        wet_send[i0:i1, 1] += seg * gR * send_amt
        speech_env[i0:i1] = np.maximum(speech_env[i0:i1], np.abs(seg))
        timeline_rows.append({
            "lineId": b["lineId"], "actorId": b["actorId"],
            "startSec": round(t0, 2), "endSec": round(t1, 2),
            "matchScore": b["matchScore"], "text": b["text"],
        })

    # Convolve room IR only when reverb_wet > 0; add room tone only when > -90 dB
    wet_amt = float(sp.get("reverb_wet", 0.0))
    if wet_amt > 1e-4:
        ir_l, ir_r = make_room_ir(SR, sp["decay_ms"], wet_amt)
        rev_l = fftconvolve(wet_send[:, 0], ir_l, mode="full")[:n_tot]
        rev_r = fftconvolve(wet_send[:, 1], ir_r, mode="full")[:n_tot]
        dry_rms = float(np.sqrt(np.mean(dry_bus ** 2))) + 1e-12
        rev_rms = float(np.sqrt(np.mean(rev_l ** 2 + rev_r ** 2) * 0.5)) + 1e-12
        wet_dry_db = 20.0 * np.log10(rev_rms / dry_rms)
        print(f"  [ROOM] space={space_name} wet/dry={wet_dry_db:.1f} dB (target <= -20 dB for intimate dialogue)")
        dialogue_mix = dry_bus + np.stack([rev_l, rev_r], axis=1)
    else:
        print(f"  [ROOM] space={space_name} (pure dry studio, zero reverb)")
        dialogue_mix = dry_bus.copy()

    rt_db = float(sp.get("room_tone_db", -96.0))
    if rt_db > -90.0:
        dialogue_mix = dialogue_mix + make_room_tone(n_tot, SR, rt_db)
    if cafe_foley or sp.get("cafe_foley", False):
        dialogue_mix = dialogue_mix + make_cafe_foley(n_tot, SR, seed=108)

    # Gentle fade in/out on room tone edges
    nf = int(SR * 0.20)
    dialogue_mix[:nf] *= np.linspace(0.0, 1.0, nf)[:, None]
    dialogue_mix[-nf:] *= np.linspace(1.0, 0.0, nf)[:, None]

    scene_name = doc["sceneName"]
    raw_dial = out_dir / f"_{scene_name}_dialogue_raw.wav"
    dial_wav = out_dir / f"{scene_name}_dialogue.wav"
    dial_mp3 = out_dir / f"{scene_name}_dialogue.mp3"
    sf.write(raw_dial, np.clip(dialogue_mix, -0.98, 0.98), SR, subtype="PCM_16")
    master_lufs(raw_dial, dial_wav, dial_mp3, cfg["audio"]["target_lufs"], cfg["audio"]["true_peak_db"])
    raw_dial.unlink(missing_ok=True)
    qa_dial = audit_wav(dial_wav)
    print(f"  [MIX] Dialogue-only: {dial_mp3} | {qa_dial}")

    result = {"dialogueWav": str(dial_wav), "dialogueMp3": str(dial_mp3), "dialogueQa": qa_dial, "timeline": timeline_rows}

    # Optional scored mix (smoothly sidechain-ducked film underscore!)
    score_str = str(score_override) if score_override else doc.get("scoreTrack", "")
    if score_str:
        sp_path = Path(score_str)
        if not sp_path.is_absolute():
            sp_path = Path.cwd() / sp_path
        if sp_path.exists():
            enter_line = doc.get("scoreEnterLine", "")
            enter_sec = 0.0
            if enter_line:
                for row in timeline_rows:
                    if row["lineId"] == enter_line:
                        enter_sec = max(0.0, float(row["startSec"]) - 0.85)
                        break
            i_enter = min(n_tot, int(round(enter_sec * SR)))
            sc_len_sec = max(0.5, total_sec - enter_sec)
            sc_part = load_score_stereo(sp_path, doc.get("scoreStartSec", 0.0), sc_len_sec, SR)
            # Normalize score RMS to active dialogue RMS before applying ducking bed
            d_rms = float(np.sqrt(np.mean(dialogue_mix ** 2))) + 1e-12
            s_rms = float(np.sqrt(np.mean(sc_part ** 2))) + 1e-12
            sc_part = sc_part * (d_rms / s_rms)
            sc = np.zeros((n_tot, 2), dtype=np.float64)
            n_copy = min(n_tot - i_enter, len(sc_part))
            sc[i_enter : i_enter + n_copy] = sc_part[:n_copy]
            # Smooth 450 ms speech activity detector for cinematic sidechain ducking
            k_len = int(SR * 0.45)
            act = np.convolve(speech_env, np.ones(k_len) / k_len, mode="same")
            act_norm = np.clip(act / (np.percentile(act, 92) + 1e-9), 0.0, 1.0)
            duck_db = float(doc.get("scoreDuckDb", -17.0))
            # Rise gently (+4.5 dB) in breathing silences between lines, tuck cleanly under dialogue
            gain_db = (duck_db + 4.5) * (1.0 - act_norm) + duck_db * act_norm
            sc_ducked = sc * (10.0 ** (gain_db / 20.0))[:, None]
            # Smooth fade-in starting at score entry and 2.4s fade-out at scene tail
            fade_in_sec = float(doc.get("scoreFadeInSec", 2.0))
            fi = min(int(SR * fade_in_sec), max(1, (n_tot - i_enter) // 2))
            fo = min(int(SR * 2.4), max(1, (n_tot - i_enter) // 2))
            sc_ducked[i_enter : i_enter + fi] *= np.linspace(0.0, 1.0, fi)[:, None]
            sc_ducked[-fo:] *= np.linspace(1.0, 0.0, fo)[:, None]

            scored_mix = dialogue_mix + sc_ducked
            raw_sc = out_dir / f"_{scene_name}_scored_raw.wav"
            sc_wav = out_dir / f"{scene_name}_scored.wav"
            sc_mp3 = out_dir / f"{scene_name}_scored.mp3"
            sf.write(raw_sc, np.clip(scored_mix, -0.98, 0.98), SR, subtype="PCM_16")
            master_lufs(raw_sc, sc_wav, sc_mp3, cfg["audio"]["target_lufs"], cfg["audio"]["true_peak_db"])
            raw_sc.unlink(missing_ok=True)
            qa_sc = audit_wav(sc_wav)
            print(f"  [MIX] Scored scene : {sc_mp3} | {qa_sc}")
            result["scoredWav"] = str(sc_wav)
            result["scoredMp3"] = str(sc_mp3)
            result["scoredQa"] = qa_sc

    (out_dir / f"{scene_name}_mix_report.json").write_text(json.dumps(result, indent=2))
    print("\n--- SCENE TIMELINE ---")
    for r in timeline_rows:
        print(f"  {r['startSec']:5.1f}s - {r['endSec']:5.1f}s | {r['actorId']:6s} (match={r['matchScore']:.2f}) | {r['text']}")
    return result


def main():
    ap = argparse.ArgumentParser(description="Cartograph Voice Department Acoustic Scene Mixer")
    ap.add_argument("aligned", type=Path, help="Aligned scene JSON from tts_bridge.py")
    ap.add_argument("--out", type=Path, required=True, help="Output directory")
    ap.add_argument("--score", type=Path, default=None, help="Optional score track override")
    ap.add_argument("--dry", action="store_true", help="Force pure dry studio mix (zero reverb/room tone/foley)")
    ap.add_argument("--cafe-foley", action="store_true", help="Add subtle distant cafe porcelain clinks & steam wand")
    args = ap.parse_args()
    mix_scene(args.aligned, args.out, score_override=args.score, dry=args.dry, cafe_foley=args.cafe_foley)


if __name__ == "__main__":
    main()
