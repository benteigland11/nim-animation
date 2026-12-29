"""Runnable example for universal-midi-orchestration-linter-python."""

from __future__ import annotations

from pathlib import Path
import struct
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from src.midi_orchestration_linter import lint_midi_file


def _write_demo_midi(path: Path) -> Path:
    tempo = b"\x00\xFF\x51\x03" + struct.pack(">I", 500_000)[1:] + b"\x00\xFF\x2F\x00"
    name = b"Solo Cello"
    trk = (
        b"\x00\xFF\x03" + bytes([len(name)]) + name
        + b"\x00\x90\x32\x50\x83\x60\x80\x32\x00\x00\xFF\x2F\x00"
    )
    hdr = b"MThd" + struct.pack(">IHHH", 6, 1, 2, 480)
    path.write_bytes(hdr + b"MTrk" + struct.pack(">I", len(tempo)) + tempo + b"MTrk" + struct.pack(">I", len(trk)) + trk)
    return path


def main() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        mid = _write_demo_midi(Path(tmp) / "demo.mid")
        audit = lint_midi_file(mid)
        print(f"ok={audit.ok}, duration={audit.duration_s}s, tracks={len(audit.tracks)}, issues={len(audit.issues)}")


if __name__ == "__main__":
    main()
