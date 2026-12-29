# Compositional Craft (Music Department)

## Stage 0 — Plan, Pause & Critique Before Writing MIDI (`plan.py`)
Never jump straight into writing raw MIDI note loops. Treat composition like a **2-stage compiler**:
1. **Put the arrangement on paper first** as a declarative `ScoreBlueprint` (`departments/music/plan.py` / `universal-score-blueprint-python`): define sections, bar counts, tempo/meter, energy levels (`1–5`), bar-by-bar chord progressions, scale-degree `MotifSpec`s, and each instrument's `(role, pattern, register)`.
2. **Pause and run `review_blueprint(bp)`** before generating a single MIDI note:
   - Inspect the rendered **Arrangement Grid** and **Pause & Think Critique**.
   - Catch pattern incompatibilities on paper: `PATTERN_STYLE_CLASH` (e.g., `sparse_call` paired with `rapid_seesaw` or dense motors), `SUBDIVISION_COLLISION` (two competing plucked/percussive engines), `DUAL_FOREGROUND_CONFLICT`, `REGISTER_CROWDING`, `ENERGY_TEXTURE_MISMATCH`, and macro pacing issues (`SECTION_TRANSITION_WHIPLASH`, `MACRO_ENERGY_PLATEAU`, `MISSING_QUIET_BREATH`).
   - Revise the blueprint until `audit.ready_to_compose` is `True` (and address friction notes), then compile Stage 2 MIDI directly from `iter_blueprint_bars(bp)` and `project_motif_to_chord(...)`.

## Craft Rules (Stage 2 MIDI Realization)
What separates living orchestral music from "programmer MIDI":

1. **Start with a memorable 2-bar Motif (not chords).**
   - Give it a pickup (anacrusis), a recognizable leap + stepwise turn, and **real rests** so phrases breathe.
   - Develop the motif across the piece: naked solo statement -> call-and-response -> rhythmic fragmentation in sequence -> heroic augmentation in full Brass.
2. **Give every section a distinct role (no block-chord walls).**
   - Never have 5 sections attack identically on beat 1 of every bar.
   - Separate roles by register, rhythm, and articulation:
     - **Ostinato engine** (Pizzicato / Marcato low strings) provides rhythmic propulsion.
     - **Character solo** (Solo Cello, French Horn, Harp) introduces the theme naked.
     - **Counter-melody** answers in the melody's rests and sustained notes.
     - **Brass / Choir / Organ** hold back until they earn their entrance.
3. **Use rhythmic tension and harmonic surprise.**
   - Compound meter (`6/8` gallop) with **2-against-3 hemiola** cross-accents before climaxes.
   - Chromatic descending basslines (`D -> C# -> C -> B -> Bb -> A`) and deceptive cadences (`V -> VI`).
4. **Shape every phrase with expression.**
   - Use `universal-expressive-midi-builder-python` for arch-shaped phrase velocities, **CC11 Expression swells** on sustained voices, distinct articulations (`STACCATO` vs. `MARCATO` vs. `LEGATO`), deterministic micro-timing humanization, and tempo *ritardando* at final cadences.
   - Check `analyze_midi_texture(tracks)`: keep `block_chord_ratio < 0.35`.
   - **Never stagger heavy anchor voices (`Pipe Organ`, `Timpani`, `Brass`, `Contrabass`) by a 16th-note just to lower `block_chord_ratio`** — create rhythmic independence with real rests, contrasting subdivisions, and call-and-response instead. Always run `audit_midi_score(midi_path)` before finalizing to catch `LAGGED_DOWNBEAT`, `MECHANICAL_SEESAW`, `OUT_OF_RANGE`, and `MINOR_SECOND_CLASH` issues automatically.
   - **Avoid mechanical 2-pitch rapid seesaw motors (`MECHANICAL_SEESAW`):** Do not answer an expressive or sparse call with bouncy rapid 8th-note `A-B-A-B-A-B` alternating piano/pizzicato patterns (or repeated single-pitch machine-gunning) that break the stylistic mood. Prefer weighted chords, rising multi-pitch Harp/Piano arpeggios (`>= 3` distinct pitches), or sparse bell/harmonic pings; `audit_midi_score(midi_path)` flags `MECHANICAL_SEESAW` automatically whenever a pitched track locks into `>= 12` rapid notes (`IOI <= 0.35s`) of `<= 2` pitches per block.

## Multi-Cue Soundtracks (Film / Album Scale)
1. **Build a shared Theme Book (`themes.py`) first:** define 2-3 unmistakable leitmotifs (intervals, rhythmic cells, harmonic family) shared across all cues.
2. **Contrast acoustic spaces and loudness tiers across cues:**
   - Intimate / solo cues: `preset="chamber"`, `loudness_tier="intimate"` (`-8.5 dBFS`).
   - Dramatic / rising cues: `preset="concert_hall"`, `loudness_tier="dramatic"` (`-4.0 dBFS`).
   - Climax / full tutti cues: `preset="cathedral"`, `loudness_tier="climax"` (`-1.5 dBFS`).
3. **Pass each cue's own `midi_path` to `ReviewTrack`** so the Live Performance stage switches ensembles automatically as the soundtrack advances from cue to cue.

## Long-Form Composition (2:30–5:00+ Pieces)
To compose full-length movements beyond 75 seconds without repetitive looping, harmonic drift, or orchestral clutter:
1. **Plan 4–5 spacious arcs (not 7+ jittery jumps)** with `universal-longform-score-arranger-python` (`FormSection`, `build_longform_plan`):
   - Give each movement **16–24 bars** to breathe (e.g., `Pulse & Theme -> Cumulative Build -> Hushed Solo Breath -> Unified Grand Climax -> Ritardando Coda`).
   - Let `LongFormPlan` compute bar cursors, piecewise tempo ramps (*ritardando*), and exact `SectionMarker` timestamps automatically.
2. **Enforce the One-Foreground-Melody Rule (no traffic jams):**
   - At every bar, assign **1 clear foreground melody**, **1 rhythmic motor**, and **1 sustained harmonic bed**. Never stack two unrelated melodies (e.g., Brass melody + competing Strings melody) on top of each other.
   - When a new section takes the melody (e.g., Strings taking over from French Horn), the previous soloist steps back into rest or quiet sustained harmony.
3. **Lock every transposition to the active harmony:**
   - Never apply raw chromatic `invert_notes` or chromatic `sequence_motif` over an unrelated bass progression — every melodic pitch must belong to the active bar's chord/scale. Always check `audit_midi_score(midi_path)` for `MINOR_SECOND_CLASH` warnings before finalizing.
4. **Earn the final climax with a Quiet Breath:**
   - Drop to a hushed `solo` or `chamber` valley (2–3 voices max) for 12–16 bars right before the final `tutti` climax so the piece breathes and achieves real macro dynamic contrast (`dynamic_range_db >= 8 dB` in `validate.py`).

## Solo Fingerstyle Guitar Craft (`universal-fingerstyle-guitar-python`)
Solo classical/nylon guitar carries a scene only when it sounds like a living human player, not a flat 1–2 dB MIDI pluck box:
1. **Model all 6 physical strings independently:** Use `FingerstyleGuitar` (1 MIDI track & channel per string `S6..S1`) so plucking a new note on string `s` naturally trims the previous ring on string `s` while adjacent open/fretted strings sustain (`let-ring`), and isolated per-string pitch-bend detuning (e.g., a drifting G string) stays on that string alone.
2. **Separate 3 voices on one guitar:** Give the **singing treble melody (`a`)** `+16..+22` velocity over the soft **inner arpeggio (`i`/`m`)**, and ground the **thumb bass (`p`)** at `+8..+12` so the listener hears melody + harmony + bass breathing independently.
3. **Breathe with phrase rubato & wide dynamics (`>= 8 dB`):** Vary section dynamics from hushed `pp` (`vel 42–52`) to passionate `mf/f` (`vel 86–104`), roll emotional chords (`20–40ms` finger stagger), and slow down gently at phrase ends and cadences (`GuitarTempoPoint` rubato).
4. **Render through `SpanishClassicalGuitar-Expressive.sfz`:** Velocity-mapped lowpass warmth (`fil_veltrack`) makes soft flesh-touch notes dark/intimate and strong melody plucks clear/present; keep `ampeg_release >= 1.4s` so released chords ring naturally rather than choking dead. Use `preset="subway_platform"` (diffused `empty_subway_tunnel` stereo IR convolution via `ir_gen.py` + `ffmpeg afir`) or `preset="chamber"` (close room).
5. **Avoid double-strokes & export 24fps Animation Playmaps:** When layering rolled chords under a top-string melody, roll only the lower 3 companion strings (backed by `FingerstyleGuitar`'s `min_repluck_ticks` guard). For 3D film/animation hand-sync, export frame-accurate JSON (`string`, `fret`, `lh_finger`, `rh_finger`, `chords`, `lead_cues`, `detunes`) and a synced 24fps MP4 fretboard/pluck/TAB reference video with `universal-guitar-playmap-video-python`.
