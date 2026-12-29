"""Music Department renderer: MIDI -> Expressive SFZ (sfizz) / Per-Stem FluidSynth -> Mastered WAV."""

from __future__ import annotations

import json
import math
from pathlib import Path
import struct
import subprocess
import tempfile


DEPT_DIR = Path(__file__).resolve().parent

# Per-family stem EQ & depth staging profiles:
#   reverb_scale: multiplier on FluidSynth reverb level (close soloists vs far cathedral organ/choir)
#   sox_fx: surgical per-stem SoX EQ chain before summing onto the master bus
#   sfz_gain_db: relative balance trim for SFZ tracks so soloists & tutti sit naturally
STEM_PROFILES: dict[str, dict] = {
    "solo": {
        "reverb_scale": 0.65,
        "sfz_gain_db": "+1.5",
        "sox_fx": ["highpass", "60", "equalizer", "220", "1.3q", "+1.2", "equalizer", "3200", "1.4q", "+1.0"],
    },
    "guitar": {
        "reverb_scale": 0.70,
        "sfz_gain_db": "+1.0",
        "sox_fx": [
            "highpass", "72",
            "equalizer", "185", "1.2q", "+1.6",
            "equalizer", "380", "1.4q", "-1.6",
            "equalizer", "3600", "1.4q", "+1.8",
            "treble", "+1.2", "8500",
        ],
    },
    "strings": {
        "reverb_scale": 1.00,
        "sfz_gain_db": "-0.5",
        "sox_fx": ["highpass", "55", "equalizer", "260", "1.3q", "-2.5", "treble", "+1.6", "6500"],
    },
    "brass": {
        "reverb_scale": 1.05,
        "sfz_gain_db": "-1.0",
        "sox_fx": ["highpass", "50", "equalizer", "220", "1.2q", "-1.8", "equalizer", "1600", "1.4q", "+1.5"],
    },
    "choir_organ": {
        "reverb_scale": 1.25,
        "sfz_gain_db": "-2.0",
        "sox_fx": ["highpass", "38", "equalizer", "280", "1.2q", "-3.0", "treble", "+1.0", "5500"],
    },
    "perc_bells": {
        "reverb_scale": 0.90,
        "sfz_gain_db": "+0.5",
        "sox_fx": ["highpass", "35", "treble", "+2.0", "5500"],
    },
}


def _load_config() -> dict:
    with open(DEPT_DIR / "workstation.json", encoding="utf-8") as f:
        return json.loads(f.read().replace("~/", f"{Path.home()}/"))


def _encode_vlq(value: int) -> bytes:
    buf = [value & 0x7F]
    value >>= 7
    while value:
        buf.append((value & 0x7F) | 0x80)
        value >>= 7
    return bytes(reversed(buf))


def _read_vlq(data: bytes, pos: int) -> tuple[int, int]:
    val = 0
    while True:
        b = data[pos]
        pos += 1
        val = (val << 7) | (b & 0x7F)
        if not (b & 0x80):
            return val, pos


def _extract_track_name(chunk_body: bytes) -> str:
    """Scan an MTrk body for the first Meta 0x03 (Track Name) event."""
    idx = chunk_body.find(b"\xFF\x03")
    if idx == -1 or idx + 3 >= len(chunk_body):
        return ""
    pos = idx + 2
    length, pos = _read_vlq(chunk_body, pos)
    return chunk_body[pos : pos + length].decode("utf-8", errors="ignore").strip()


def _classify_stem(track_name: str) -> str:
    lower = track_name.lower()
    if any(k in lower for k in ("organ", "choir", "voice")):
        return "choir_organ"
    if any(k in lower for k in ("timpani", "bell", "celesta", "perc", "drum")):
        return "perc_bells"
    if any(k in lower for k in ("horn", "brass", "trumpet", "trombone", "tuba")):
        return "brass"
    if any(k in lower for k in ("guitar", "nylon")):
        return "guitar"
    if any(k in lower for k in ("solo", "piano", "harp", "cello")):
        return "solo"
    return "strings"


def _resolve_sfz_patch(track_name: str, cfg: dict, sfz_overrides: dict[str, str]) -> Path | None:
    lower = track_name.lower()
    for key, path_str in sfz_overrides.items():
        if key.lower() in lower:
            p = Path(path_str)
            if p.is_file():
                return p
    sfz_cfg = cfg.get("sfz_library", {})
    root = Path(sfz_cfg.get("root", ""))
    if not root.is_dir():
        return None
    for key, rel_path in sfz_cfg.get("patches", []):
        if key.lower() in lower:
            cand = Path(rel_path) if Path(rel_path).is_absolute() else (root / rel_path)
            if cand.is_file():
                return cand
    return None


def _sfz_uses_cc1_dynamics(sfz_patch: Path) -> bool:
    """Detect whether an SFZ patch uses CC1 (Mod Wheel) for dynamics instead of velocity."""
    try:
        head = sfz_patch.read_text(encoding="utf-8", errors="ignore")[:2500]
    except OSError:
        return False
    return ("gain_cc1" in head) or ("label_cc1=Dynamics" in head) or ("amp_veltrack=0" in head)


def _find_sibling_articulations(sfz_patch: Path) -> dict[str, Path]:
    """Discover sibling Staccato/Marcato SFZ patches next to a Sustain SFZ patch."""
    out: dict[str, Path] = {"sustain": sfz_patch}
    stem = sfz_patch.stem
    if stem.endswith(" Sustain"):
        prefix = stem[: -len(" Sustain")]
        stac = sfz_patch.with_name(f"{prefix} Staccato.sfz")
        marc = sfz_patch.with_name(f"{prefix} Marcato.sfz")
        if stac.is_file():
            out["staccato"] = stac
        if marc.is_file():
            out["marcato"] = marc
    return out


def _parse_smf_tracks(midi_path: Path) -> tuple[int, bytes, list[tuple[str, bytes]]] | None:
    """Parse an SMF Type 1 MIDI file into (tpq, tempo_chunk, [(track_name, chunk), ...])."""
    raw = midi_path.read_bytes()
    if len(raw) < 14 or raw[:4] != b"MThd":
        return None
    hdr_len = struct.unpack(">I", raw[4:8])[0]
    fmt, n_tracks, tpq = struct.unpack(">HHH", raw[8:14])
    if fmt != 1 or n_tracks < 2:
        return None

    pos = 8 + hdr_len
    chunks: list[bytes] = []
    for _ in range(n_tracks):
        if pos + 8 > len(raw) or raw[pos : pos + 4] != b"MTrk":
            break
        trk_len = struct.unpack(">I", raw[pos + 4 : pos + 8])[0]
        chunks.append(raw[pos : pos + 8 + trk_len])
        pos += 8 + trk_len

    if len(chunks) < 2:
        return None

    tempo_chunk = chunks[0]
    named = [(_extract_track_name(ch[8:]), ch) for ch in chunks[1:]]
    return tpq, tempo_chunk, named


def _parse_track_events(chunk: bytes) -> tuple[list[tuple[int, bytes]], list[tuple[int, int, int, int, int]]]:
    """Parse an MTrk chunk into (non_note_events, notes[(t0, t1, ch, pitch, vel)])."""
    body = chunk[8:]
    p = 0
    tick = 0
    running_status = 0
    non_note: list[tuple[int, bytes]] = []
    active: dict[tuple[int, int], tuple[int, int]] = {}
    notes: list[tuple[int, int, int, int, int]] = []

    while p < len(body):
        delta, p = _read_vlq(body, p)
        tick += delta
        if p >= len(body):
            break
        status = body[p]
        if status < 0x80:
            status = running_status
        else:
            p += 1
            if status < 0xF0:
                running_status = status

        if status == 0xFF:
            meta_type = body[p]
            p += 1
            mlen, p = _read_vlq(body, p)
            mdata = body[p : p + mlen]
            p += mlen
            if meta_type != 0x2F:
                non_note.append((tick, bytes([0xFF, meta_type]) + _encode_vlq(mlen) + mdata))
        elif status in (0xF0, 0xF7):
            slen, p = _read_vlq(body, p)
            p += slen
        else:
            cmd = status & 0xF0
            ch = status & 0x0F
            if cmd in (0xC0, 0xD0):
                d1 = body[p]
                p += 1
                non_note.append((tick, bytes([status, d1])))
            else:
                d1 = body[p]
                d2 = body[p + 1]
                p += 2
                if cmd == 0x90 and d2 > 0:
                    active[(ch, d1)] = (tick, d2)
                elif cmd == 0x80 or (cmd == 0x90 and d2 == 0):
                    started = active.pop((ch, d1), None)
                    if started is not None:
                        notes.append((started[0], tick, ch, d1, started[1]))
                else:
                    non_note.append((tick, bytes([status, d1, d2])))

    return non_note, notes


def _extract_track_pan(non_note: list[tuple[int, bytes]]) -> int:
    """Return the first MIDI CC10 pan value (0..127, center=64) found on a track."""
    for _t, data in non_note:
        if len(data) == 3 and (data[0] & 0xF0) == 0xB0 and data[1] == 10:
            return int(data[2])
    return 64


def _pan_sox_remix(pan_0_127: int, width: float = 0.72) -> list[str]:
    """Build a stereo-preserving constant-power SoX remix pan effect from MIDI CC10.

    *width* (0..1) controls how strongly tracks separate across the stereo field
    so natural concert-hall stereo width is preserved without hard-mono collapse.
    """
    norm = (max(0, min(127, pan_0_127)) - 64.0) / 63.0  # -1.0 (L) .. +1.0 (R)
    if abs(norm) < 0.04:
        return []
    scaled = norm * max(0.0, min(1.0, width))
    angle = (scaled + 1.0) * (math.pi / 4.0)  # 0 .. pi/2
    l_gain = math.cos(angle) * math.sqrt(2.0)
    r_gain = math.sin(angle) * math.sqrt(2.0)
    # Subtle cross-feed keeps acoustic hall ambience natural in both ears
    l_main = max(0.25, min(1.35, l_gain))
    r_main = max(0.25, min(1.35, r_gain))
    return ["remix", f"1v{l_main:.3f},2v{0.12 * l_main:.3f}", f"2v{r_main:.3f},1v{0.12 * r_main:.3f}"]


def _build_track_chunk(
    non_note: list[tuple[int, bytes]],
    notes: list[tuple[int, int, int, int, int]],
    drive_cc1_from_velocity: bool = False,
) -> bytes:
    """Serialize events into an MTrk chunk with continuous mid-note CC1 hairpins."""
    events: list[tuple[int, int, bytes]] = []  # (tick, order, bytes)
    cc11_curve: list[tuple[int, int]] = [(0, 110)]
    ch_hint = notes[0][2] if notes else 0

    for t, data in non_note:
        if len(data) == 3 and (data[0] & 0xF0) == 0xB0:
            ctrl = data[1]
            if drive_cc1_from_velocity and ctrl == 1:
                # Strip CC1=0 vibrato dips that would mute CC1-dynamics SFZ patches
                continue
            if ctrl == 11:
                cc11_curve.append((t, data[2]))
        events.append((t, 0, data))

    cc11_curve.sort(key=lambda x: x[0])

    def _cc11_at(t_query: int) -> int:
        val = 110
        for tc, vc in cc11_curve:
            if tc > t_query:
                break
            val = vc
        return val

    # Emit note events + Note-On CC1 dynamics
    for t0, t1, ch, pitch, vel in notes:
        if drive_cc1_from_velocity:
            expr = _cc11_at(t0)
            cc1 = max(28, min(127, int(round(vel * (expr / 112.0)))))
            events.append((t0, 1, bytes([0xB0 | ch, 1, cc1])))
        events.append((t0, 2, bytes([0x90 | ch, pitch, vel])))
        events.append((max(t0 + 1, t1), 0, bytes([0x80 | ch, pitch, 0])))

    # Mirror mid-note CC11 hairpin ramps continuously onto CC1 while notes are sounding!
    if drive_cc1_from_velocity and notes and len(cc11_curve) > 1:
        for tc, expr in cc11_curve:
            active_vels = [vel for t0, t1, _ch, _p, vel in notes if t0 < tc < t1]
            if active_vels:
                ref_vel = max(active_vels)
                cc1 = max(24, min(127, int(round(ref_vel * (expr / 112.0)))))
                events.append((tc, 1, bytes([0xB0 | ch_hint, 1, cc1])))

    events.sort(key=lambda e: (e[0], e[1]))
    body = bytearray()
    prev = 0
    for t, _ord, data in events:
        body.extend(_encode_vlq(max(0, t - prev)))
        body.extend(data)
        prev = t
    body.extend(b"\x00\xFF\x2F\x00")
    return b"MTrk" + struct.pack(">I", len(body)) + bytes(body)


def _render_single_midi_fluidsynth(
    fluidsynth_bin: str,
    sf2: str,
    midi_p: Path,
    raw_wav: Path,
    preset_cfg: dict,
    reverb_scale: float = 1.0,
) -> None:
    fluid_level = min(1.0, max(0.05, float(preset_cfg["fluid_level"]) * reverb_scale))
    subprocess.run(
        [
            fluidsynth_bin,
            "-ni",
            "-T", "wav",
            "-O", "float",
            "-F", str(raw_wav),
            "-r", str(preset_cfg["sample_rate"]),
            "-g", str(preset_cfg["gain"]),
            "-R", "1",
            "-C", "1",
            "-o", f"synth.reverb.room-size={preset_cfg['fluid_room']}",
            "-o", f"synth.reverb.damp={preset_cfg['fluid_damp']}",
            "-o", f"synth.reverb.width={preset_cfg['fluid_width']}",
            "-o", f"synth.reverb.level={fluid_level:.3f}",
            sf2,
            str(midi_p),
        ],
        check=True,
        capture_output=True,
        text=True,
    )


def _render_single_track_sfizz(
    sfizz_bin: str,
    sfz_patch: Path,
    midi_p: Path,
    raw_wav: Path,
    sample_rate: int,
) -> None:
    subprocess.run(
        [
            sfizz_bin,
            "--sfz", str(sfz_patch),
            "--midi", str(midi_p),
            "--wav", str(raw_wav),
            "-s", str(sample_rate),
            "-q", "2",
            "-p", "128",
        ],
        check=True,
        capture_output=True,
        text=True,
    )


def render_midi_to_wav(
    midi_path: str | Path,
    out_wav: str | Path,
    preset: str = "cathedral",
    soundfont: str | None = None,
    loudness_tier: str | None = None,
    mix_stems: bool = True,
    sf2_overrides: dict[str, str] | None = None,
    sfz_overrides: dict[str, str] | None = None,
    engine: str = "auto",
    sustain_pre_delay_s: float = 0.0,
    room_tone_wav: str | Path | None = None,
    room_tone_db: float = -26.0,
) -> Path:
    """Render *midi_path* to a mastered 16-bit stereo WAV using *preset*.

    When rendering via native SFZ (``sfizz_render``), automatically:
      1. Translates note velocities + CC11 swells into CC1 dynamics curves for
         CC1-controlled SFZ patches (e.g., Sonatina Performance strings/brass).
      2. Routes short/accented notes to sibling ``Staccato.sfz`` / ``Marcato.sfz``
         patches when present alongside a ``Sustain.sfz`` patch.
      3. Applies per-family SoX EQ and depth balance before mastering.
    """
    cfg = _load_config()
    presets = cfg["presets"]
    if preset not in presets:
        raise ValueError(f"Unknown preset '{preset}'. Available: {sorted(presets)}")
    p = presets[preset]

    norm_db = str(p["norm_db"])
    if loudness_tier is not None:
        tiers = cfg.get("loudness_tiers", {})
        if loudness_tier not in tiers:
            raise ValueError(f"Unknown loudness_tier '{loudness_tier}'. Available: {sorted(tiers)}")
        norm_db = str(tiers[loudness_tier])

    default_sf2 = soundfont or cfg["soundfonts"]["default"]
    if not Path(default_sf2).is_file():
        default_sf2 = cfg["soundfonts"]["fallback"]
    overrides_sf2 = sf2_overrides or {}
    overrides_sfz = sfz_overrides or {}

    fluidsynth_bin = cfg["binaries"]["fluidsynth"]
    sfizz_bin = cfg["binaries"].get("sfizz_render", "")
    sox_bin = cfg["binaries"]["sox"]
    sfz_root = Path(cfg.get("sfz_library", {}).get("root", ""))
    can_sfz = bool(sfizz_bin) and Path(sfizz_bin).is_file() and (sfz_root.is_dir() or bool(overrides_sfz))
    use_sfz = (engine == "sfz" and bool(sfizz_bin) and Path(sfizz_bin).is_file()) or (engine == "auto" and can_sfz)

    midi_p = Path(midi_path)
    out_p = Path(out_wav)
    out_p.parent.mkdir(parents=True, exist_ok=True)

    parsed = _parse_smf_tracks(midi_p) if mix_stems else None

    with tempfile.TemporaryDirectory(prefix="cg_music_stems_") as tmp_str:
        tmp_dir = Path(tmp_str)
        bus_raw = tmp_dir / "bus_raw.wav"

        if parsed is not None and use_sfz:
            tpq, tempo_chunk, named_tracks = parsed
            processed: list[Path] = []
            # Thresholds in ticks for automatic multi-articulation splitting
            stac_max_ticks = int(tpq * 0.48)
            marc_max_ticks = int(tpq * 0.95)

            for idx, (trk_name, trk_chunk) in enumerate(named_tracks):
                stem_name = _classify_stem(trk_name)
                prof = STEM_PROFILES.get(stem_name, STEM_PROFILES["strings"])
                sfz_patch = _resolve_sfz_patch(trk_name, cfg, overrides_sfz)

                if sfz_patch is not None:
                    non_note, notes = _parse_track_events(trk_chunk)
                    if not notes:
                        continue
                    artics = _find_sibling_articulations(sfz_patch)
                    buckets: dict[str, list[tuple[int, int, int, int, int]]] = {}
                    for n in notes:
                        dur = n[1] - n[0]
                        vel = n[4]
                        if "staccato" in artics and dur <= stac_max_ticks:
                            buckets.setdefault("staccato", []).append(n)
                        elif "marcato" in artics and dur <= marc_max_ticks and vel >= 88:
                            buckets.setdefault("marcato", []).append(n)
                        else:
                            buckets.setdefault("sustain", []).append(n)

                    sub_wavs: list[Path] = []
                    for art_key, art_notes in buckets.items():
                        patch = artics[art_key]
                        cc1_dyn = _sfz_uses_cc1_dynamics(patch)
                        sub_chunk = _build_track_chunk(non_note, art_notes, drive_cc1_from_velocity=cc1_dyn)
                        sub_mid = tmp_dir / f"trk_{idx:02d}_{art_key}.mid"
                        hdr = b"MThd" + struct.pack(">IHHH", 6, 1, 2, tpq)
                        sub_mid.write_bytes(hdr + tempo_chunk + sub_chunk)

                        sub_raw = tmp_dir / f"trk_{idx:02d}_{art_key}.raw.wav"
                        _render_single_track_sfizz(
                            sfizz_bin,
                            patch,
                            sub_mid,
                            sub_raw,
                            sample_rate=int(p["sample_rate"]),
                        )
                        # Apply negative track delay (pre-attack trim) to slow-bow/breath
                        # sustain SFZ patches so their swell locks dead-center with percussion.
                        if (
                            art_key == "sustain"
                            and sustain_pre_delay_s > 0
                            and stem_name in ("strings", "brass", "choir_organ", "solo")
                            and any(k in patch.stem.lower() for k in ("sustain", "legato", "chorus", "organ"))
                        ):
                            sub_aligned = tmp_dir / f"trk_{idx:02d}_{art_key}.aligned.wav"
                            subprocess.run(
                                [sox_bin, str(sub_raw), str(sub_aligned), "trim", f"{sustain_pre_delay_s:.4f}"],
                                check=True,
                                capture_output=True,
                                text=True,
                            )
                            sub_wavs.append(sub_aligned)
                        else:
                            sub_wavs.append(sub_raw)

                    trk_raw = tmp_dir / f"trk_{idx:02d}.raw.wav"
                    if len(sub_wavs) == 1:
                        trk_raw = sub_wavs[0]
                    else:
                        subprocess.run(
                            [sox_bin, "-m", *[str(w) for w in sub_wavs], "-b", "24", str(trk_raw)],
                            check=True,
                            capture_output=True,
                            text=True,
                        )
                    fx = ["gain", str(prof.get("sfz_gain_db", "0")), *prof["sox_fx"]]
                    # Stage-matched constant-power stereo panning from track CC10
                    pan_fx = _pan_sox_remix(_extract_track_pan(non_note))
                    if pan_fx:
                        fx.extend(pan_fx)
                else:
                    trk_mid = tmp_dir / f"trk_{idx:02d}.mid"
                    hdr = b"MThd" + struct.pack(">IHHH", 6, 1, 2, tpq)
                    trk_mid.write_bytes(hdr + tempo_chunk + trk_chunk)
                    trk_raw = tmp_dir / f"trk_{idx:02d}.raw.wav"
                    sf2 = overrides_sf2.get(stem_name, default_sf2)
                    _render_single_midi_fluidsynth(
                        fluidsynth_bin,
                        sf2,
                        trk_mid,
                        trk_raw,
                        p,
                        reverb_scale=float(prof["reverb_scale"]),
                    )
                    fx = list(prof["sox_fx"])

                trk_eq = tmp_dir / f"trk_{idx:02d}.eq.wav"
                subprocess.run(
                    [sox_bin, str(trk_raw), "-b", "24", str(trk_eq), *fx],
                    check=True,
                    capture_output=True,
                    text=True,
                )
                processed.append(trk_eq)

            if len(processed) == 1:
                bus_raw = processed[0]
            else:
                subprocess.run(
                    [sox_bin, "-m", *[str(s) for s in processed], "-b", "24", str(bus_raw), "gain", "-4"],
                    check=True,
                    capture_output=True,
                    text=True,
                )
        elif parsed is not None:
            tpq, tempo_chunk, named_tracks = parsed
            grouped: dict[str, list[bytes]] = {}
            for trk_name, trk_chunk in named_tracks:
                grouped.setdefault(_classify_stem(trk_name), []).append(trk_chunk)

            if len(grouped) >= 2:
                processed_stems: list[Path] = []
                for stem_name, trk_chunks in grouped.items():
                    prof = STEM_PROFILES.get(stem_name, STEM_PROFILES["strings"])
                    stem_mid = tmp_dir / f"{stem_name}.mid"
                    hdr = b"MThd" + struct.pack(">IHHH", 6, 1, len(trk_chunks) + 1, tpq)
                    stem_mid.write_bytes(hdr + tempo_chunk + b"".join(trk_chunks))

                    stem_raw = tmp_dir / f"{stem_name}.raw.wav"
                    stem_eq = tmp_dir / f"{stem_name}.eq.wav"
                    sf2 = overrides_sf2.get(stem_name, default_sf2)
                    _render_single_midi_fluidsynth(
                        fluidsynth_bin,
                        sf2,
                        stem_mid,
                        stem_raw,
                        p,
                        reverb_scale=float(prof["reverb_scale"]),
                    )
                    subprocess.run(
                        [sox_bin, str(stem_raw), str(stem_eq), *prof["sox_fx"]],
                        check=True,
                        capture_output=True,
                        text=True,
                    )
                    processed_stems.append(stem_eq)

                subprocess.run(
                    [sox_bin, "-m", *[str(s) for s in processed_stems], str(bus_raw), "gain", "-3"],
                    check=True,
                    capture_output=True,
                    text=True,
                )
            else:
                _render_single_midi_fluidsynth(fluidsynth_bin, default_sf2, midi_p, bus_raw, p, reverb_scale=1.0)
        else:
            _render_single_midi_fluidsynth(fluidsynth_bin, default_sf2, midi_p, bus_raw, p, reverb_scale=1.0)

        # Master bus: preset acoustic space reverb, initial headroom normalization,
        # trim trailing silence (<-52dB), and smooth 1.8s logarithmic fade-out + 0.4s pad.
        pre_lufs = tmp_dir / "pre_lufs.wav"
        lufs_tiers = cfg.get("lufs_tiers", {})
        ffmpeg_bin = cfg["binaries"].get("ffmpeg", "")
        use_lufs = (
            loudness_tier is not None
            and loudness_tier in lufs_tiers
            and bool(ffmpeg_bin)
            and Path(ffmpeg_bin).is_file()
        )
        sox_target = pre_lufs if use_lufs else out_p

        pre_fx = list(p.get("sox_pre_fx", []))
        post_fx = list(p.get("sox_post_fx", []))
        ir_profile = p.get("ir_profile")
        use_ir = bool(ir_profile) and bool(ffmpeg_bin) and Path(ffmpeg_bin).is_file()

        if use_ir:
            from ir_gen import generate_empty_subway_ir

            ir_wav = tmp_dir / f"ir_{ir_profile}.wav"
            generate_empty_subway_ir(ir_wav, sample_rate=int(p["sample_rate"]))
            # Pad bus_raw with 3.6s silence so the full underground tunnel tail rings out cleanly
            padded_bus = tmp_dir / "bus_padded.wav"
            subprocess.run(
                [sox_bin, str(bus_raw), "-b", "24", str(padded_bus), "gain", "-3", *pre_fx, "pad", "0", "3.6"],
                check=True,
                capture_output=True,
                text=True,
            )
            convolved_bus = tmp_dir / "bus_convolved.wav"
            ir_dry = float(p.get("ir_dry", 0.55))
            ir_wet = float(p.get("ir_wet", 0.65))
            subprocess.run(
                [
                    ffmpeg_bin,
                    "-y",
                    "-i", str(padded_bus),
                    "-i", str(ir_wav),
                    "-filter_complex",
                    (
                        f"[0:a]asplit=2[dry][toir];"
                        f"[toir][1:a]afir=dry=0:wet=10[wet];"
                        f"[dry]volume={ir_dry:.3f}[d];"
                        f"[wet]volume={ir_wet:.3f}[w];"
                        f"[d][w]amix=inputs=2:normalize=0:duration=first"
                    ),
                    "-ar", str(p["sample_rate"]),
                    "-c:a", "pcm_s24le",
                    str(convolved_bus),
                ],
                check=True,
                capture_output=True,
                text=True,
            )
            subprocess.run(
                [
                    sox_bin,
                    str(convolved_bus),
                    "-b", "24" if use_lufs else "16",
                    str(sox_target),
                    *post_fx,
                    "gain", "-n", norm_db,
                    "silence", "1", "0.02", "-60d",
                    "reverse",
                    "silence", "1", "0.10", "-68d",
                    "fade", "q", "2.6",
                    "reverse",
                    "fade", "t", "0.02",
                    "pad", "0", "0.6",
                ],
                check=True,
                capture_output=True,
                text=True,
            )
        else:
            subprocess.run(
                [
                    sox_bin,
                    str(bus_raw),
                    "-b", "24" if use_lufs else "16",
                    str(sox_target),
                    "gain", "-3",
                    *pre_fx,
                    "reverb", *p["sox_reverb"],
                    *post_fx,
                    "gain", "-n", norm_db,
                    "silence", "1", "0.02", "-60d",
                    "reverse",
                    "silence", "1", "0.10", "-68d",
                    "fade", "q", "2.6",
                    "reverse",
                    "fade", "t", "0.02",
                    "pad", "0", "0.6",
                ],
                check=True,
                capture_output=True,
                text=True,
            )

        # Optional location room-tone bed (e.g., subway platform ambience)
        if room_tone_wav is not None and Path(room_tone_wav).is_file():
            dur_res = subprocess.run(
                [sox_bin, "--i", "-D", str(sox_target)],
                check=True,
                capture_output=True,
                text=True,
            )
            dur_s = max(1.0, float(dur_res.stdout.strip()))
            bed_wav = tmp_dir / "room_bed.wav"
            mixed_wav = tmp_dir / "with_bed.wav"
            # Prepare matching stereo 44.1kHz room-tone bed trimmed/looped to exact track duration
            subprocess.run(
                [
                    sox_bin,
                    str(room_tone_wav),
                    "-r", str(p["sample_rate"]),
                    "-c", "2",
                    "-b", "24" if use_lufs else "16",
                    str(bed_wav),
                    "repeat", "8",
                    "trim", "0", f"{dur_s:.3f}",
                    "gain", f"{room_tone_db:+.1f}",
                    "fade", "t", "0.8", f"{dur_s:.3f}", "1.5",
                ],
                check=True,
                capture_output=True,
                text=True,
            )
            subprocess.run(
                [sox_bin, "-m", str(sox_target), str(bed_wav), "-b", "24" if use_lufs else "16", str(mixed_wav)],
                check=True,
                capture_output=True,
                text=True,
            )
            sox_target = mixed_wav
            if not use_lufs:
                subprocess.run(
                    [sox_bin, str(mixed_wav), "-b", "16", str(out_p)],
                    check=True,
                    capture_output=True,
                    text=True,
                )

        # True integrated LUFS album mastering (EBU R128) preserving orchestral LRA
        if use_lufs:
            lt = lufs_tiers[loudness_tier]
            subprocess.run(
                [
                    ffmpeg_bin,
                    "-y",
                    "-i", str(sox_target),
                    "-af", f"loudnorm=I={lt['i']}:TP={lt['tp']}:LRA={lt['lra']}:linear=true",
                    "-ar", str(p["sample_rate"]),
                    "-c:a", "pcm_s16le",
                    str(out_p),
                ],
                check=True,
                capture_output=True,
                text=True,
            )

    return out_p
