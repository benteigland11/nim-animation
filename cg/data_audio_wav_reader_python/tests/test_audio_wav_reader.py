import pytest
import struct
from pathlib import Path
from src.audio_wav_reader import read_wav

def create_mock_wav(path: Path, samples: list[int], sr: int = 44100, channels: int = 1):
    data_size = len(samples) * 2
    header = struct.pack(
        "<4sI4s4sIHHIIHH4sI",
        b"RIFF", 36 + data_size, b"WAVE",
        b"fmt ", 16, 1, channels, sr, sr * channels * 2, channels * 2, 16,
        b"data", data_size
    )
    with open(path, "wb") as f:
        f.write(header)
        f.write(struct.pack(f"<{len(samples)}h", *samples))

def test_read_wav_valid(tmp_path):
    p = tmp_path / "test.wav"
    # Create 4 samples: 0, max, min, 0
    create_mock_wav(p, [0, 32767, -32767, 0], sr=44100, channels=1)
    
    data = read_wav(p)
    assert data.sample_rate == 44100
    assert data.channels == 1
    assert data.bit_depth == 16
    assert len(data.samples) == 4
    assert data.samples[0] == 0.0
    assert data.samples[1] == pytest.approx(1.0)
    assert data.samples[2] == pytest.approx(-1.0)

def test_read_wav_missing():
    with pytest.raises(FileNotFoundError):
        read_wav("non_existent.wav")

def test_invalid_header(tmp_path):
    p = tmp_path / "bad.wav"
    p.write_bytes(b"NOT_A_WAV_FILE")
    with pytest.raises(ValueError, match="Invalid WAV file"):
        read_wav(p)
