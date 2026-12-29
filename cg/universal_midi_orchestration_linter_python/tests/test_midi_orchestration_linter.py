"""Tests for universal-midi-orchestration-linter-python."""

from __future__ import annotations

from pathlib import Path
import struct

from src.midi_orchestration_linter import lint_midi_file


def _vlq(v: int) -> bytes:
    buf = [v & 0x7F]
    v >>= 7
    while v:
        buf.append((v & 0x7F) | 0x80)
        v >>= 7
    return bytes(reversed(buf))


def _make_smf(path: Path, tracks: list[tuple[str, list[tuple[int, bytes]]]], tpq: int = 480) -> Path:
    tempo_body = b"\x00\xFF\x51\x03" + struct.pack(">I", 500_000)[1:] + b"\x00\xFF\x2F\x00"
    chunks = [b"MTrk" + struct.pack(">I", len(tempo_body)) + tempo_body]
    for name, events in tracks:
        nb = name.encode("ascii")
        evs = [(0, b"\xFF\x03" + _vlq(len(nb)) + nb)] + sorted(events, key=lambda x: x[0])
        body = bytearray()
        prev = 0
        for tick, data in evs:
            body.extend(_vlq(max(0, tick - prev)))
            body.extend(data)
            prev = tick
        body.extend(b"\x00\xFF\x2F\x00")
        chunks.append(b"MTrk" + struct.pack(">I", len(body)) + bytes(body))
    hdr = b"MThd" + struct.pack(">IHHH", 6, 1, len(chunks), tpq)
    path.write_bytes(hdr + b"".join(chunks))
    return path


def test_clean_orchestration_passes_without_issues(tmp_path: Path) -> None:
    mid = _make_smf(
        tmp_path / "clean.mid",
        [
            (
                "Solo Cello",
                [
                    (0, bytes([0x90, 50, 80])),
                    (480, bytes([0x80, 50, 0])),
                    (480, bytes([0x90, 53, 84])),
                    (960, bytes([0x80, 53, 0])),
                    (960, bytes([0x90, 57, 88])),
                    (1440, bytes([0x80, 57, 0])),
                ],
            ),
            (
                "French Horn",
                [
                    (0, bytes([0x91, 62, 78])),
                    (960, bytes([0x81, 62, 0])),
                ],
            ),
        ],
    )
    audit = lint_midi_file(mid)
    assert audit.ok
    assert len(audit.tracks) == 2
    assert len(audit.issues) == 0


def test_flags_out_of_range_and_cc1_zero_muting(tmp_path: Path) -> None:
    mid = _make_smf(
        tmp_path / "bad.mid",
        [
            (
                "French Horn",
                [
                    (0, bytes([0xB0, 1, 0])),
                    (0, bytes([0x90, 92, 90])),  # way above horn playable range
                    (960, bytes([0x80, 92, 0])),
                ],
            ),
        ],
    )
    audit = lint_midi_file(mid)
    codes = {i.code for i in audit.issues}
    assert "OUT_OF_RANGE" in codes
    assert "CC1_ZERO_MUTING" in codes


def test_flags_lagged_downbeat_on_anchor_track(tmp_path: Path) -> None:
    # Pipe Organ attacking 120 ticks (1/16th) after beat 1 on 4 consecutive bars
    evs: list[tuple[int, bytes]] = []
    for b in range(4):
        t0 = b * 1920 + 120
        evs.append((t0, bytes([0x90, 50, 90])))
        evs.append((t0 + 1440, bytes([0x80, 50, 0])))
    mid = _make_smf(tmp_path / "lagged.mid", [("Pipe Organ", evs)])
    audit = lint_midi_file(mid)
    codes = {i.code for i in audit.issues}
    assert "LAGGED_DOWNBEAT" in codes


def test_flags_mechanical_seesaw_across_barline_chord_change(tmp_path: Path) -> None:
    # Two bars of rapid 8th-note 2-pitch seesawing (D-A x4 then Bb-F x4 = 16 notes, IOI=0.25s)
    pattern = [50, 57] * 4 + [46, 53] * 4
    evs: list[tuple[int, bytes]] = []
    for idx, pitch in enumerate(pattern):
        t0 = idx * 240
        evs.append((t0, bytes([0x90, pitch, 78])))
        evs.append((t0 + 200, bytes([0x80, pitch, 0])))
    mid = _make_smf(tmp_path / "seesaw.mid", [("Grand Piano", evs)])
    audit = lint_midi_file(mid)
    codes = {i.code for i in audit.issues}
    assert "MECHANICAL_SEESAW" in codes


def test_varied_arpeggio_and_timpani_roll_do_not_flag_seesaw(tmp_path: Path) -> None:
    # Expressive 4-pitch rising harp arpeggio (16 fast 8th notes) + rapid timpani roll
    arp = [50, 53, 57, 62] * 4
    harp_evs: list[tuple[int, bytes]] = []
    timp_evs: list[tuple[int, bytes]] = []
    for idx, pitch in enumerate(arp):
        t0 = idx * 240
        harp_evs.append((t0, bytes([0x90, pitch, 72])))
        harp_evs.append((t0 + 200, bytes([0x80, pitch, 0])))
        timp_evs.append((t0, bytes([0x91, 50, 75])))
        timp_evs.append((t0 + 180, bytes([0x81, 50, 0])))
    mid = _make_smf(tmp_path / "clean_arp.mid", [("Concert Harp", harp_evs), ("Timpani", timp_evs)])
    audit = lint_midi_file(mid)
    codes = {i.code for i in audit.issues}
    assert "MECHANICAL_SEESAW" not in codes
