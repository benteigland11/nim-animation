# Cast a new adult face

[Mira Sen](mira.nim) and [Nell Arvo](nell.nim) are screen tests outside the screenplay. Copy `nell.nim` and its matching `.nims` file to a new name beside [adult.nim](adult.nim). Give the actor a new identifier in the declaration and the screen test. For example, a complete new file could be

```nim
import ./adult

let courier* = newFace(faceDesign(
  shape=FaceShape(jaw: -0.32, cheekbones:0.44, noseTip: -0.21),
  structure=FacialStructure(mouthWidth:0.45, bridge:0.33, lobes: -0.24),
  pattern=SkinPattern(seed:466, freckles:0.61, flush:0.22),
  spacingMm=2, tiltDeg=1.8, maturity=0.47,
  style=sidePart, hair=vec3(0.04,0.018,0.012)), femaleAdult)

when isMainModule:
  import ./screen_test
  courier.renderAudition()
```

A shot only needs to import the actor and call `art.addCastHead(mount,courier,pose,mark)`. The crown is the origin, +Y is up, +Z is forward and the gaze target is in world space. Cast once, outside shutter sampling. The screen test runs only when compiling the actor as the entry point.

For a new haircut or a different look on an existing performer, see [The salon](SALON.md).

## Check the result

From the repository root, run these commands with either actor's name.

```sh
nim c -d:release -o:/tmp/nell examples/outskirts/nell.nim
/tmp/nell /tmp/nell-test 700 24 16 wide
/tmp/nell /tmp/nell-test 800 24 16 lights
/tmp/nell /tmp/nell-test 520 12 16 take 0 7 14 30 44 59
./sculpt test new-person
```

Arguments are directory, width, samples per pixel, workers, mode and optional frame numbers. Inspect the hairline and silhouette in the wide portrait and the eyes and mouth under [three lights](SKIN.md). The selected frames cover rest, blink, turn, smile, release and settle in the [cheek study](CHEEKS.md). Omit the frame numbers for all 60 frames at 24 fps. To encode a full take, run

```sh
ffmpeg -framerate 24 -i /tmp/nell-test/frame-%04d.ppm -frames:v 60 -c:v libx264 -crf 13 -pix_fmt yuv420p /tmp/nell-test/take.mp4
```

## Separate identity from styling

[Proportions](proportions.nim) applies Mira's proportions, neutral proportions and Nell's proportions to both adult foundations. In each row, the same recipe supplies the haircut, iris, brows, atlas and lighting. The program varies only `structure`. It accepts the same arguments as the individual screen tests.

```sh
nim c -d:release -o:/tmp/proportions examples/outskirts/proportions.nim
/tmp/proportions /tmp/shape-test 500 16 16 wide
```

All 16 fields of `FacialStructure` accept −1 to +1. Omitted fields stay at zero. Each direction has its own sculpt. Start with small weights and inspect a smile and a blink before combining extremes.

| Region | Controls |
| --- | --- |
| Silhouette | `breadth`, `temples`, `fullness`, `chinLength`, `aging` |
| Profile | `noseLength`, `bridge` |
| Mouth | `mouthWidth`, `corners`, `cupid`, `bowWidth`, `upperHeight`, `lowerHeight`, `philtrum` |
| Ears | `earFlare`, `lobes` |

Positive `corners` raises the resting corners. Positive `aging` shifts the adult rest geometry toward the older target. The shader and tissue use `maturity` independently. The caster protects the eyelid contours, refits landmarks and estimates dental arch width from the mouth corners. Check speech for unusual combinations.

`SkinPattern` takes a stable unsigned seed, `freckles` and `weathering` from 0 to 1, and `flush` from −1 to +1. Keep the seed constant across shots. The shader resamples the cheek and forehead atlas, then places detail in rest space. Skin still shares the foundation’s underlying atlas. Omit both `pattern` and `structure` for the earlier look.

## What the engine supplies

- `newFace(faceDesign(...), femaleAdult)` and the default `originalAdult` both use 17 paired shape controls. Negative weights select independently sculpted opposites. The older `newFace(FaceShape(...))` keeps mirrored displacements for shot continuity.
- `spacingMm` changes total eye separation by −5 to +8 mm. Positive `tiltDeg` raises the outer corners, with a range of ±6°. The deformation carries the pivots, lids and expression endpoints together. The engine refits the [anatomy](BINDING.md), lip contact, tissue, eyes and hair on the resulting head.
- `maturity` blends adult tissue and surface properties from 0 to 1. Use `tint` and `undertone` to grade the shared pigment atlas.
- The [Nim template](../../src/sculpt/casting.nim) checks the static design and specializes the skin shader. For runtime parameters use `castDesign(basis, design, skin)` with your own material. That path validates the design and uses the supplied shader as-is. Valid individual weights can still make implausible combinations.

## Asset provenance

Both adult foundations use MakeHuman HM08 geometry and expression targets from the local CC0 MPFB2 library. The second uses the young_asian_female diffuse map. The baked assets ship beside the examples. A new actor needs no external asset preparation. To regenerate the second foundation and the extra targets for the original, use Pillow and the same library snapshot.

```sh
python3 examples/outskirts/bake_acting.py /path/to/mpfb2 --female-basis
python3 examples/outskirts/bake_acting.py /path/to/mpfb2 --opposites
python3 examples/outskirts/bake_acting.py /path/to/mpfb2 --structure
```
