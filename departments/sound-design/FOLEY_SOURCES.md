# Copyright-Clean Real-Microphone Foley Packs

Real film sound design starts with **real microphones recording real objects** (not toy oscillators), then layers, varispeeds, band-carves, and mixes them declaratively in Nim (`src/sculpt/soundmix.nim`).

To keep this repository legally clean and free of binary bloat, fetched and third-party audio packs live in **gitignored local folders** under `departments/sound-design/foley_lib/`.

## 1. Automated Verified CC0 / Public Domain Pack (`foley_lib/cc0/`)

Run one command from the repository root to download, license-verify, slice, clean, and QA-audit **47 studio-recorded real-microphone 48 kHz dry foley atoms** (all strictly **CC0 1.0** or **Public Domain** from [BigSoundBank.com](https://bigsoundbank.com/) by Joseph SARDIN and Wikimedia Commons, programmatically verified before download):

```bash
python3 departments/sound-design/ingest_cc0.py
```

This creates (all gitignored):
- `departments/sound-design/foley_lib/cc0/{kitchen,room,weather,mech}/*.wav` — 48 kHz 16-bit mono dry atoms, DC-blocked, `-1.5 dBFS` normalized, `validate.py` audited.
- `departments/sound-design/foley_lib/cc0/catalog.json` — index for `loadCc0SoundBank()` and `bindFoleyCatalog`.
- `departments/sound-design/foley_lib/cc0/PROVENANCE.md` — exact source URLs, authors, verified licenses, and SHA-256 hashes.

Source list: [foley_sources_cc0.json](foley_sources_cc0.json).

## 2. Optional Studio / Commercial Royalty-Free Packs (`foley_lib/local/`)

Royalty-free commercial libraries (such as the annual **Sonniss GDC Game Audio Bundle** — hundreds of GB of free commercial 96 kHz studio field recordings, BOOM Library, Pro Sound Effects, or your own mic recordings) **cannot** be committed to a public repository, even when free to use in finished films.

To use them locally:
1. Drop any 48 kHz / 96 kHz WAV packs into `departments/sound-design/foley_lib/local/<pack>/`.
2. Index them into the same catalog format:
   ```bash
   python3 departments/sound-design/ingest_cc0.py --scan-local
   ```
3. Load them in Nim via `loadCc0SoundBank()` (which automatically overlays `foley_lib/local/` if present).

## 3. Recording Your Own Dry Foley (Zero Copyright Risk Forever)

For close-up tactile scenes (mugs, plates, glasses, switches, cloth, wooden floorboards), a 10-minute session with any close-mic recorder or phone in a quiet room beats every synthesizer on earth. Drop trimmed 48 kHz WAVs into `foley_lib/local/recorded/` and run `--scan-local`.
