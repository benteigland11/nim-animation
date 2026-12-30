# Sound Design Department (Workstation Workshop)

How this workstation designs, synthesizes, masters, validates, and auditions game SFX and tactile audio banks.

## Standard SFX Creation Workflow
Follow this 5-step process for every new sound effect or rig soundtrack:

1. **Choose the right physical path (never guess from memory):**
   - **Pure procedural Nim physics** for continuous, parameter-driven acoustics where sample-splicing breaks down (combustion engines, wind/fluids, variable-delay Doppler pass-bys, thrusters, clean glass/bell modal tones) -> `universal-engine-acoustics-nim` or dedicated physical waveguide/modal widgets.
   - **Hybrid real-foley + Nim physics** for chaotic multi-material hardware and foley (metal latches, doors, ratchets, hydraulics, footsteps, cloth, debris) -> `universal-foley-sampler-nim` driving real recorded dry atoms.
2. **Curate & slice clean dry 48 kHz foley atoms (Hybrid path):**
   - Gather CC0 / Public Domain recordings (or mic recordings), convert to 48 kHz mono 16-bit PCM WAV, high-pass DC rumble (~35 Hz), trim to tight hits or clean loops with raised-cosine fades, normalize to `-1.5 dBFS`, and catalog under `foley_lib/<category>/` with a `manifest.json`.
3. **Drive declaratively or from 3D physics in Nim (`-d:release`):**
   - For hand-directed beats, use compile-time checked Nim macros (`foleyCueSheet`, `defineEngine`/`driveSequence`, `defineMech`/`transformSequence`) with varispeed pitching, LP/HP tone shaping, and stereo pan.
   - For 3D articulated rigs, feed measured 48 kHz joint speeds / contact ticks (e.g. `motors.json`) into `synthesizeRigFromAtoms` so unlatches, granular velocity-tracked textures, and end-stop locks re-sync automatically whenever animation timing changes.
4. **Glue into one physical acoustic space:**
   - Apply a physical space layer (`applyAcousticSpace` early reflections for rooms/bays, or `renderTracksidePass` Doppler + ground reflection + valley echo for exteriors) plus `applyEdgeFades` so rapid cuts and shifts stay continuous with zero dry dropouts.
5. **Measure, QA-audit, audition, and compound:**
   - Compare spectra, band balance, and 20 ms transient envelopes against real reference recordings (never ship by guesswork).
   - Pass `validate.py` (`audit_sfx`: sample rate, peak, LUFS, DC offset, edge clicks, tonality, loop seams), audition locally, and check reusable atoms/widgets back into Cartograph (`cg_checkin` / `cg_dept checkin`).

## Golden Rules
1. **No toy bare-sine sweeps, rubbery pitch-drop locks, or raw white noise.** Use the right physical approach for each sound class:
   - **Hybrid Real-Foley + Nim Physics (preferred for chaotic multi-material hardware & foley):** Start from real recorded dry 48 kHz foley atoms (`foley_lib/mech/`) and drive them with native Nim varispeed, overlap-add granular velocity tracking, stereo panning, and room reflections (`universal-foley-sampler-nim`).
   - **Pure Procedural Physical Modeling (for continuous parameter-driven acoustics):** Use real-reference calibrated waveguides, per-cylinder blowdown pulses, variable-delay Doppler, and ground reflections for combustion engines, wind, fluids, and thrusters (`universal-engine-acoustics-nim`, `universal-transform-acoustics-nim`).
   - **Physical Coupling / Space:** Short chassis/concrete-bay early-reflection tails glue rapid mechanical clicks and gearshifts naturally without abrupt dry dropouts.
2. **Calibrate Against Real Recordings (Never From Memory).** Measure real reference spectra, 20 ms transient envelopes, and band distributions before signing off on a new sound model.
3. **Author Round-Robin Variations.** Any repeated interaction (footsteps, latches, ratchets, metal clangs, collisions) ships with 3+ subtle physical variations (atom pool + micro-varispeed + grain seed) so motion never sounds robotic.
4. **Seamless Loops Only.** Continuous loops must be phase/energy crossfaded and pass loop-seam discontinuity checks in `validate.py`.
5. **Always Validate & Audition.** Every exported WAV (48 kHz, 16-bit PCM) passes `validate.py` (no clipping, DC offset, edge clicks, or loop seams) and is reviewed in `review.html` via `serve.py`.

## Contents
- `workstation.json` — Local binary paths (`sox`, `ffmpeg`), Python DSP stack (`pedalboard`, `scipy`, `soundfile`, `pyloudnorm`), loudness tiers, and chassis/environment IR profiles.
- `doctor.py` — Run `python3 departments/sound-design/doctor.py` to verify all binaries and Python DSP libraries.
- `foley_sources_cc0.json` + `ingest_cc0.py` + `FOLEY_SOURCES.md` — Reproducible, programmatically license-verified **CC0 / Public Domain** real-microphone dry foley pack builder (fetches into gitignored `foley_lib/cc0/` and indexes optional local studio packs like Sonniss GDC in `foley_lib/local/`).
- `foley_lib/catalog.json` — Master index of all **55 QA-audited 48 kHz dry foley atoms** (CC0 / Public Domain / CC BY-SA) organized into 4 packs:
  - `foley_lib/mech/` (26 atoms) — Steel wrench ratchets, metal clangs, dropped bolts, hydraulic motor/relays, heavy door/latch slams, compressed-air pneumatics, industrial compressor startup, chain drive.
  - `foley_lib/cafe/` (15 atoms) — Water/coffee pours, espresso steam, wooden door closes, chair creaks, wood knocks/taps, cup clinks, register bell click, cloth rustle/brush.
  - `foley_lib/outdoors/` (6 atoms) — Woodland rain, rain on window, campfire crackle, thunder rumble, dry wood & crisp gravel footsteps.
  - `foley_lib/scifi/` (8 atoms) — Commuter rail hum, pneumatic airlock door close, bowed metal drones (singing bowls), deep hull gong, distant campus bell, console switch clicks, warning alarm.
- `dsp.py` — Physical-modeling modal resonator bank, granular regolith/mechanical texture generators, chassis/crustal IR generator, `pedalboard` studio mastering chain, and seamless loop builder.
- `mecha_voice.py` — Reusable Cybertronian / Transformer robotic vocalizer DSP engine (`mecha_vocalize`, profiles: `titan`, `scrapper`, `car_grille`, optional `short_circuit` power-fail stutter) combining `ffmpeg` `rubberband` formant-controlled pitch shaping, sub-octave chest growl, multi-tap steel cavity resonators, gentle metallic ring-mod, and syllable-gated `foley_lib` servo articulation.
- `validate.py` — Headless Game SFX QA sniffer (sample rate, true peak, LUFS, DC offset, spectral balance, edge clicks, loop-seam continuity).
- `clarity.py` — Measures whether sounds stand clear of each other or the mix is a wall of noise (span, busy, clear hits, bare clicks).
- `review.py` — Interactive HTML **SFX Audition & Cue Sheet Bench** (`review.html` + `CUESHEET.md`) with waveforms, round-robin auditioning, loop playback, QA badges, and a live Web Audio **Geophone Distance / Low-Pass Simulator**.
- `serve.py` — Range-capable local HTTP server (`206 Partial Content`) for instant browser playback.

## Companion Nim Cartograph Widgets
- `universal-sound-story-nim` — Narrative sound design, multi-layer recipe & mix compiler (`soundMix`, `soundRecipe`, `soundStory` macros; BS.1770 active/integrated LUFS, independent hero mastering, spectral sidechain carving, pre-impact breaths, peak-only lookahead limiting, editorial contrast linting, and clarity telemetry; integrated via `src/sculpt/soundmix.nim`).
- `universal-physical-foley-nim` — 100% copyright-free, zero-sample 48 kHz physical foley synthesizer (`defineModalBody` macro + ceramic, porcelain, crystal, wood, bell, Minnaert liquid pour, rain, thunder, storm wind, bistro room murmur, forged steel, latch, hydraulic, pneumatic, sand skid, and servo sweep generators).
- `universal-foley-sampler-nim` — Native 48 kHz WAV atom loader, cubic Hermite varispeed, overlap-add granular velocity tracking, `foleyCueSheet` macro, and `synthesizeRigFromAtoms` physics bridge.
- `universal-engine-acoustics-nim` — Real-calibrated multi-cylinder physical exhaust waveguide + Doppler pass-by engine (`defineEngine` + `driveSequence` macros).
- `universal-transform-acoustics-nim` — Pure procedural damped steel hardware & articulated rig acoustics (`defineMech` + `transformSequence` macros).
