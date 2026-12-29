# Dialogue inputs

These two edited rehearsal stems use the stock Marius (Vale, seed 37) and Alba (Corin, seed 230) voices in local Pocket TTS 1.0.3. The text comes from lines 215 and 218 of the V3 screenplay. The stems include timing, pitch and level edits and are the source for this render. Rebuilding the scene needs no speech model. The separate Nim procedural voice instrument does not read these assets.

The stems are mono PCM16 at 48 kHz. The timing sheet uses samples from the start of the line. Each pair in `anchors.json` gives the time in the scratch take and the corresponding time in the new take, in milliseconds. I estimated these landmarks from the recording and transcript. Interpolating the old phonemes between landmarks gives approximate alignment. Check consonants by ear and against the rendered mouth.

Run from the repository or source kit root.

```sh
python3 -B examples/performance/readings/prepare.py
python3 -B examples/performance/readings/prepare.py --folder another-take --output another-take/timing.json
```

The first command checks the bundled cues and the levels against the WAV files. The second reads replacement WAVs and anchors from another folder and writes a fresh sheet. It refuses to overwrite a file. Use `--scratch` to supply another transcript with word and phone times in 48 kHz ticks. The level curve samples a DC-corrected 25 ms RMS window every 10 ms, clipped at the ends.

For a different reading of this scene, keep the same stem lengths to preserve the frame budget, replace the files together in a copy of this folder and recompile. A different script needs matching line numbers, speaker names, stressed words and camera timing. Check the 360-frame assertion and the timing of the interruption after any edit.
