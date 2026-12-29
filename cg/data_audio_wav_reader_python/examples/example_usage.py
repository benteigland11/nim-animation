import os
import sys
import struct
from pathlib import Path

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))
from src.audio_wav_reader import read_wav

def main():
    # Example: Reading a WAV file
    # First, create a temporary WAV to read
    p = Path("example_input.wav")
    data_size = 200
    header = struct.pack(
        "<4sI4s4sIHHIIHH4sI",
        b"RIFF", 36 + data_size, b"WAVE",
        b"fmt ", 16, 1, 1, 44100, 88200, 2, 16,
        b"data", data_size
    )
    with open(p, "wb") as f:
        f.write(header)
        f.write(b"\x00" * data_size)
    
    try:
        data = read_wav(p)
        print(f"Read WAV: {p}")
        print(f"  Sample Rate: {data.sample_rate}Hz")
        print(f"  Channels: {data.channels}")
        print(f"  Samples: {len(data.samples)}")
    finally:
        if p.exists():
            p.unlink()

if __name__ == "__main__":
    main()
