# Facial binding

For paired shape controls, eye spacing, tilt and a reusable screen test, see [Cast a new adult face](AUDITION.md).

Make a new combination of the baked adult shapes in [adult.nim](adult.nim). No per-character vertex numbers, custom shader or offline bake are needed for this route.

```nim
import ./adult
let listener = newFace(FaceShape(hollow: -0.45, cheekbones:0.36, lip:0.25),
                       lidLift=[0.12'f32,0.09'f32])
for side in listener.role.anatomy.side:
  let opening=side.lidSection(side.eye[0])
  echo "Resting aperture in mm ", (opening.upper-opening.lower)*1000
```

See [the five-person test](binding.nim). The four principals follow a changing mark, blink and react at different times. A fifth character uses only the standard constructor. The neutral study fixes the cameras, expression, gaze and lighting and disables automatic motion. The existing [quiet hold](REFLEX.md) isolates involuntary activity.

See [Skin in still light](SKIN.md) for the shared skin finish, per-actor pigment and a fixed-light comparison.

See [Window test](WINDOW.md) for the fitted geometry below the lids, across the cheeks and around the nose and mouth.

## What follows the shape

- Each new rest cage carries two nine-point lid contours per eye and six samples per half of the upper and lower lip seam and vermilion borders. Side 0 is negative X. The positions are in head-local metres with positive Y up. Eye shading continues to use the posed lid margins.
- The average resting aperture above 65.5% of globe radius receives a small shared correction, capped at 15% of each eye's closure stroke. The closed position stays fixed. Pass `fitLids=false` at casting to preserve a deliberately wide resting expression. A small bounded depth correction fits each globe to its own resting lids.
- Two extra lip roll anchors measure separation at rest. For a gap over 2.05 mm, casting nudges the front surfaces together by at most 1.45 mm per lip, fading toward the border. The jaw and dental pivot stay in place. Pass `fitLips=false` for deliberately parted resting lips.
- Skin shaders using `dermalResponse`, `complexion` and `regionalSkin` read the fit from the shaded face. Rest coordinates anchor the lid creases, contact tint, cheek colour, lip moisture, nose and chin. The crease from the nose to the mouth follows the nasal wing, cheek and mouth corner. Expression and surface strain modify the response. A custom shader can ignore these helpers.
- The tissue solve in `addReaction` uses the actor's own cheek, jaw, chin, orbit and commissure locations. Mobility comes from surface projection, lateral taper and the sculpt's age blend. It is an artistic approximation of soft tissue. The age blend is a sculpt parameter in 0–1, independent of chronological age. The fit does not measure fat thickness or recover muscle fibres.
- Call `reshape` or `withLidLift` before casting. They build a fresh fit without mutating the original. The renderer borrows the read-only fit during shader evaluation. The character's UVs and skin texture remain independent of the landmarks.

## Asset paths

The optional `face-fit-v1` trailer in each .acting file stores the age blend and two rows of 33 welded control indices. Each row contains six upper seam, six lower seam, six upper border and six lower border points, then cheek centre, high cheek, low cheek, outer cheek, jaw, nasal wing, cheek fold, nose and chin. The optional `lip-rolls` row gives the upper and lower front roll indices. The importer converts the existing lid atlas indices to welded vertices. [The baker](bake_acting.py) maps from original HM08 indices after cropping. Older assets without the trailer keep the approximate placement. Unrelated imported topologies require their own anatomical correspondences.

The separate procedural portrait exposes its native mirror map and grid rows for the five-column lids and joined lip surface. The portrait fit uses these samples after identity transfer. The film skin path fits the same anchors in its skin coordinates. That mesh still has a joined seam and its own expression solver.

## Reproduce

From the source root with Nim 2.2, a C compiler, Embree 4, Open Image Denoise 2, Cairo and FFmpeg with libx264, run the following commands.

```sh
bash examples/outskirts/binding.sh study
# Reassemble an existing render
bash examples/outskirts/binding.sh study --cut
nim c -r -d:release --path:src -o:study/check-binding tests/sculpt/facialfit.nim
```

Use a fresh directory for the first command. Set WORKERS to control CPU parallelism. The render writes Cast-binding.mp4, Understudy.png, neutral PPM and linear frames in fixed/, and the motion frames in final/. The before row of the review sheet comes from the preceding engine version.
