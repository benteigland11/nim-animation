# Voice Department (Workstation Workshop)

How this workstation casts, directs, renders, aligns, mixes, and audits realistic human film dialogue.

## Golden Rule
**Do NOT synthesize film dialogue with 1D Kelly-Lochbaum tubes or formant vocoders.**
Drive every casting bible, emotional beat, pronunciation override, timing overlap, and acoustic space declaratively from **Nim metaprogramming** (`cg/universal_voice_director_nim`), and route rendering to the best backend for the job:

### Tier 1 (Recommended for Acting Realism) — Frontier `gemini-3.8-flash-tts` (`tbGeminiTts`)
Already installed on this workstation via `gemini-api` CLI (`~/.local/bin/gemini-api`) and authenticated in the OS keyring (`gemini-api whoami` → `[keyring]`).
- **Access on this box:** `gemini-api` needs network + OS keyring access, so run `gemini-api` / `tts_bridge.py` for `tbGeminiTts` outside the sandbox (`--device none`, zero GPU init!).
- **Discover natural indie-film voices:**
  ```bash
  gemini-api voices list --language-code '["en-US"]' --search "indie film" --page-size 30
  ```
- **Proven cast on this workstation:** `CORIN = en-us-commercial-11` (63F resonant witty low), `TOVIN = en-us-tutor-8` (36M indie film), `VALE = en-us-bodi` (55M intimate low baritone).
- **Directing rules:** Put persona in `-v` (`customSpeaker`), short turn emotion in `style = "..."` (never repeat age/gender/accent in `style`), and use Nim inline cues (`[throat]`, `[sigh]`, `[inhale]`, `[chuckle]`, `[laugh]`, `[short]`, `[long]`) which compile to valid `<...>` Gemini tags with **zero** post-hoc `rubberband` DSP stretching.
- **Wordless performance:** a line may be nothing but a cue, such as `say Corin, "[sigh]"` (`tbGeminiTts` only). Record two or three readings of each and compare them. `[inhale]` alone often comes back as a snore, a groan or a stray word. Lead it into something (`"[inhale] Hoooo."`) and cut the breath out. `examples/make_a_wish/voice.nim` is a whole film of these. `src/sculpt/voicetake.nim` places them and drives the face.
- **Check takes by ear or blind:** `gemini-api analyze -i take.wav "What human sound is this? Is it natural? Any words?"` without naming the cue you asked for.
- **Rate limit:** 10 requests per minute on Tier 1. The bridge caches finished lines, so run it again after a pause.
- **Render command:**
  ```bash
  python3 -u departments/voice/tts_bridge.py <manifest.json> --out <out_dir> --device none
  python3 departments/voice/scene_mixer.py <out_dir>/<scene>_aligned.json --out <out_dir> --dry
  ```

### Tier 2 (100% Local Offline GPU) — Qwen3-TTS 1.7B / F5-TTS
Use local open-source neural TTS (`Qwen3-TTS-12Hz-1.7B-VoiceDesign`, `Qwen3-TTS-12Hz-1.7B-Base` voice cloning, `Qwen3-TTS-12Hz-1.7B-CustomVoice`, or `SWivid/F5-TTS`) running on this workstation's dual AMD RX 7900 ROCm GPUs.

## Two-Stage Film Casting & Directing Workflow
1. **Stage 1 — Casting Anchors (`VoiceDesign`):** Compile each actor's natural-language voice bible (`castVoice` macro in Nim) into cached studio casting anchors (`base`, plus optional mood anchors like `harder`, `quiet`, `warm`) using `Qwen/Qwen3-TTS-12Hz-1.7B-VoiceDesign`.
2. **Stage 2 — Scene Performance (`Base` Clone / `VoiceDesign` / `CustomVoice` / `F5-TTS`):**
   - `qwen_clone_anchored` *(recommended for multi-scene consistency)*: Clones the character's locked mood-matched `VoiceDesign` anchor via `Qwen/Qwen3-TTS-12Hz-1.7B-Base` (keeping voice identity 100% locked across 300+ lines while shifting emotional register per beat).
   - `qwen_voice_design`: Directs every line directly with `Qwen/Qwen3-TTS-12Hz-1.7B-VoiceDesign` using the compiled `[character bible] + [beat acting direction]` prompt.
   - `qwen_custom`: Uses `Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice` built-in speakers + per-line `instruct` prompt.
   - `f5_clone`: Zero-shot voice cloning via `SWivid/F5-TTS` against any 5–10s reference clip.
3. **Stage 3 — Verification & Animation Sync (`faster_whisper`):** Every rendered line is automatically transcribed with word-level timestamps to detect & retry any neural TTS skips/hallucinations and emit `<scene>_aligned.json` (exact word timings + 50 Hz speech RMS envelopes for Nim lip-sync, blinks, and foley).
4. **Stage 4 — Acoustic Scene Mixing (`scene_mixer.py`):** Places actors in stereo width & room space (`canteen_back_table`, `brick_study`, `downtown_glass`, `cabin_comms`, `dry_studio`), applies natural breath overlaps & pauses, adds optional sidechain-ducked score underscore, masters to `-16 LUFS`, and runs headless audio QA.

## Runtime Overlay Venv (`transformers==4.57.3`)
`qwen_tts 0.1.1` requires `transformers==4.57.3` (system `transformers 5.x` breaks Qwen3-TTS talker EOS/masking). Use a lightweight `--system-site-packages` overlay venv so system `torch+rocm`, `qwen_tts`, `f5_tts`, and `faster_whisper` are inherited untouched:
```bash
python3 -m venv --system-site-packages <venv_dir>
<venv_dir>/bin/pip install --no-deps transformers==4.57.3 accelerate==1.12.0 huggingface-hub==0.36.0
```
Always set `TMPDIR` to a local writable directory with sufficient quota when running ROCm PyTorch or `nim c`.

## Contents
- `workstation.json` — ROCm GPU device settings, local HuggingFace model IDs, and acoustic space presets.
- `doctor.py` — Run `python3 departments/voice/doctor.py` to verify ROCm PyTorch, `qwen_tts` (with NumPy 2.5 `librosa` compatibility shim), `f5_tts`, `faster_whisper`, `ffmpeg`, `nim`, and cached weights.
- `tts_bridge.py` — Executes a Nim-compiled `dialogueScene` JSON manifest through Qwen3-TTS / F5-TTS with content-hash caching (plus per-segment raw cache for instant pacing re-edits), `{written|spoken}` pronunciation-aware `faster_whisper` verification, surgical word-aligned `[pause]`/`[breath]`/`[split]`/`[rate]`/`[soft]`/`[lean]` pacing via formant-preserved `rubberband`, and post-pacing word-level alignment export.
- `scene_mixer.py` — Assembles per-line WAVs into a spatialized, room-toned, LUFS-mastered dialogue mix (both dry/room-acoustics and optional sidechain-ducked scored mix) with audio QA audit.

## Recommended Cartograph Widgets
- `universal-voice-director-nim` (`castVoice` & `dialogueScene` compile-time validated Nim directing DSL + alignment loader)
