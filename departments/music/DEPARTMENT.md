# Music Department (Workstation Workshop)

How this workstation composes, renders, audits, and reviews music.

## Golden Rule
**Do NOT fall back to toy pure-Python sawtooth/sine oscillators when composing full pieces.**
This workstation has `sfizz_render`, `fluidsynth`, `sox`, `ffmpeg`, `lilypond`, the **Sonatina Symphonic Orchestra** SFZ library (`~/.local/share/sfz/sso`), and the 206 MB `MuseScore_General.sf2` orchestral SoundFont (with `FluidR3_GM.sf2` as fallback). Compose multi-track MIDI (with expressive velocity, panning, CC11 swells, CC64 sustain, and CC1 vibrato) and render through `render.py`.

## Contents
- `workstation.json` - Local binary paths, SoundFont/SFZ paths (Sonatina Symphonic Orchestra + FreePats Spanish Classical Guitar), and acoustic presets (`cathedral`, `concert_hall`, `chamber`, `subway_platform`).
- `doctor.py` - Run `python3 .cartograph/departments/music/doctor.py` to verify all binaries and SoundFonts are ready.
- `plan.py` - Stage-1 Score Blueprint & "Pause & Think" critique workbench (`review_blueprint`: arrangement grid, pairwise pattern-compatibility checks, register/subdivision collision detection, macro pacing critique, and bar-by-bar harmonic grid compilation before MIDI generation).
- `ir_gen.py` - Procedural stereo Impulse Response (IR) generator for physical acoustic spaces (e.g., `empty_subway_tunnel` diffused tiled-station reflections & tunnel decay for `ffmpeg afir` convolution).
- `render.py` - Expressive per-track SFZ (`sfizz_render` with automatic CC1 dynamics translation & multi-articulation Staccato/Marcato/Sustain routing), stereo IR convolution (`ffmpeg afir`), optional `room_tone_wav` location bedding, and per-stem FluidSynth renderer with surgical SoX EQ.
- `validate.py` - Symbolic MIDI orchestration linter (`audit_midi_score`: playable ranges, minor-2nd clashes, lagged downbeats, mechanical 2-pitch seesaw ostinatos, CC1 safety) + headless audio QA sniffer (`audit_wav`: peak dBFS, 3-part energy, `dynamic_range_db`, `mud_ratio_db`, clipping, abrupt jumps, dead air).
- `review.py` - Tunable interactive HTML Review UI with **Score Mode** (centered streaming-style album player card) and **Studio Bench** (mirrored waveform scrubber, vertical volume-scaled bars, live orchestral stage animation, Program Notes) + `SONGBOOK.md`.
- `film_score.py` - Feature-film & VFX Generative Score Production pipeline (`lyria-4` 48 kHz stereo generation, instrumental motif-reference conditioning, multi-turn editing via `previous_interaction_id`, dual-layer DSP `validate.audit_wav` + `gemini-4-neon`/`gemini-helium` multimodal listening critique, two-pass EBU R128 LUFS album mastering, ID3/cover-art tagging, continuous Full Soundtrack Suite assembly + `SUITE_TIMESTAMPS.md`, and `CRITIQUE_REPORT.md` + `review.html` packaging).
  - *Empirical Lyria 4 Craft Rules:* Never reference real composer names or movie titles in prompts (`prohibited_content` block — describe instrumentation & acoustics instead). Avoid negative-list tokens (`"no drums"`, `"avoid 4/4"`, `"pulsing analog"`) which cause token bleed; use positive acoustic instrumentation phrasing and explicit rhythmic counting syllables (`"counting 1-2-3, 1-2"`). For mathematically guaranteed strict `7/8` or `11/8` meters, use `render.py` SFZ orchestration.
- `stage.py` - Extracts per-instrument MIDI performance events and maps them onto the semicircular orchestral stage visualizer.
- `serve.py` - Range-capable local HTTP server (`206 Partial Content` / `Accept-Ranges: bytes`) so browser `<audio>` scrubbing works instantaneously. Always use `python3 .cartograph/departments/music/serve.py --directory out` instead of `python3 -m http.server`.

## Recommended Cartograph Widgets (`.cartograph/library/`)
Install into `cg/` as needed:
- `data-audio-wav-reader-python`
- `data-audio-energy-contour-python`
- `data-audio-quality-validator-python`
- `data-ensemble-piece-composer-python`
- `data-ensemble-midi-performance-python`
- `data-ensemble-lilypond-score-python`
- `frontend-playlist-doc-renderer-python`
- `frontend-waveform-player-python`
- `frontend-album-score-player-python`
- `frontend-ensemble-stage-visualizer-python`
- `backend-range-static-server-python`
- `universal-expressive-midi-builder-python`
- `universal-fingerstyle-guitar-python`
- `universal-guitar-playmap-video-python`
- `universal-longform-score-arranger-python`
- `universal-midi-orchestration-linter-python`
- `universal-score-blueprint-python`
- `universal-voice-leading-engine-python`
- `universal-timeline-region-resolver-python`
- `universal-stereo-bus-limiter-python`
