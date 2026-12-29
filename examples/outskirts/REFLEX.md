# Quiet eyes

[Four-person setup](holds.nim). Vale and Corin occupy the top row, Solt and Tovin the bottom. Every performer holds a single expression and a single target for three seconds. Head, camera and lights stay fixed. The comparison plays each actor in turn, with the disabled render on the left and the automatic movement on the right. It enlarges both sides equally for inspection.

## Directing the actors

The defaults run in `addReaction`, `addCastHead`, `addPerformance` and `addHumanHead`. Compose the shot at its actual scene tick. A manually constructed `Sculpture` needs its `tick` set too. Sampling the same tick always gives the same performance, even during a shutter sample or an out-of-order render.

```nim
# Optional. Set once at casting, before rendering the take.
actor.rhythm = faceRhythm(seed=37, eyes=0.8, mouth=0.42)
# For a calibration frame only, before adding any heads
shot.art.stillFaces = true
```

Use either setting independently. Cast objects are shared references. For separately directed copies, supply a different `rhythm` to each constructor. Both gains range from 0 to 2, with 1 as the default. Seed zero derives timing from neutral geometry. The simpler procedural head uses metrics, iris colour and the head name. Give twins different explicit seeds. To match a performance across a remodel, keep the same nonzero seed and time origin.

Both eyes make small corrections toward one mark. Brief partial closures, lower lid tension and lip pressure have separate timing. One mouth corner leads and the cheek moves with it. Author full blinks and intentional expressions as usual. Strong closures suppress automatic eye cues. Speech, seals, pursing and smiles progressively suppress the mouth pass. No automatic jaw, phoneme or tooth animation is generated. The raw `perform(expression())` mesh remains available for fitting. These timings are adjustable artistic defaults.

## Rebuild

From the source root, use Nim 2.2, a C compiler, Embree 4, Open Image Denoise 2, Cairo and FFmpeg with libx264.

```sh
bash examples/outskirts/holds.sh study
# Reassemble an existing study
bash examples/outskirts/holds.sh study --cut
# Run the clock, dialogue and geometry tests
nim c -r -d:release --path:src -o:study/reflex tests/sculpt/reflex.nim
```

The script requires a new output directory for a fresh render. Defaults are 352 × 264 per face at 17 samples per pixel. Override WIDTH (multiple of 8), SPP and WORKERS as needed. It checks that the frozen frames match one second apart, then writes Quiet-eyes.mp4 and Quiet-eyes-comparison.mp4.
