# Eyes in changing light

The [window test](WINDOW.md) keeps the light fixed during Corin's blink. This study isolates the effects of incident light and gaze on the same rig. It renders each actor three times at a fixed frame. Eye, hair and skin detail come from the actor and the engine.

## Rebuild

From the repository root, with the same dependencies as the window test, run

```sh
./sculpt show eyes
./sculpt test eyes
nim c -d:release --nimcache:/tmp/eye-cache -o:/tmp/study examples/outskirts/eye_study.nim
/tmp/study /tmp/iris 624 22 12 corinDace edrinVale
```

The numeric arguments set width, samples per pixel and workers. Omit the names to render the full cast in `principals.nim`. Compare each actor's PPM files at the same scale.

| Take | What changes | What to inspect |
| --- | --- | --- |
| `daylight` | Reference, looking at the lens | Upper lid shadow, window reflection and tapered lash tips |
| `dim` | Sun, panel and room return at 1/16 power, 16× camera exposure | Both pupils widen while the overall brightness stays similar. The outer iris boundary stays put. |
| `glance` | Move the eye mark toward camera left in daylight | The pigment moves with the globe. The reflection follows the curved surface. |

## Directing a performance

Use `addCastHead` normally. The projected eyes share a light reading. Each has its own stable pattern of iris fibres. The fitted eyelids carry the lashes, lower tear film and inner corners as they close. The separate procedural portrait rig also uses the light response and iris shader.

For a timed reaction, supply an `eyeShader` to `addPerformance` as in the [eye light test](../../tests/sculpt/eye_light.nim). An explicit shader owns the pupil and UVs and bypasses the automatic meter and per-eye seed. This example holds a fixed pupil diameter of about 4 mm with the soft finish.

```nim
import sculpt/ocular

func heldPupil(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  shadeEye(p, s, 0.8, softFilm)
```

## Fit the lid folds

`bindCast`, `castFace`, `newFace` and `castPortrait` use `naturalLids` by default. The profile is independent of the cheek and under-eye pad in [the tissue layer](WINDOW.md). Changing the fold profile leaves the eye shader, iris, gaze, tear line, lashes and resting aperture alone. For a different opening at rest, use `withLidLift` before binding.

The same profile works on a new identity or an existing cast member. Gains run from 0 to 1.5. Declaring a constant makes Nim check the range at compile time.

```nim
import ./adult
const soft = lidProfile(upper=0.75, lower=0.9)
let lead = newFace(FaceShape(underEye=0.3), lids=soft)
let control = lead.withLids(lidProfile(0,0))
let standard = control.withLids(naturalLids)
```

For a raw `Performer`, bind once with `let folds = role.bindLids()` and pass `lids=folds` to `perform` or `addPerformance` using the same subdivision level. A performer with no fitted landmarks keeps its original shape. Use level 2 or 3 on procedural portraits. At low resolution the lower lid can have too few vertices for both sides of the fold.

### Change all actors together

The `folds` table in [facialtissue.nim](../../src/sculpt/facialtissue.nim) declares the upper plate, overlying hood and lower roll. The `eachFold` template compiles the same declarations into two operations. At casting, `bindLids` locates the ridges and creases relative to the fitted rim, eye width, local opening and maturity. It balances their signed volume derivative on the neutral mesh and stores sparse offsets. At each pose, `applyLids` responds to closure, squint and widening on each side. Rebuild after changing the table. Existing rendered frames and compiled binaries stay unchanged.

The binding follows the mesh in material coordinates. It approximates soft tissue with normal offsets. It does not solve collisions or simulate muscle fibres.

### Compare the cast

The [lid study](lid_study.nim) fixes the gaze and light and turns off spontaneous motion. Every actor performs the same squint, release, blink and return over 60 frames at 24 fps. Compare frame 0 at rest, 19 in the squint, 40 at full closure, 42 reopening and 59 back at rest.

```sh
./sculpt show lid-folds
./sculpt test lid-folds
nim c -d:release --nimcache:/tmp/lid-cache -o:/tmp/lids examples/outskirts/lid_study.nim
for who in corin vale tovin solt understudy; do
  PLAIN_LIDS=1 /tmp/lids /tmp/control 624 22 12 "$who" 0
  /tmp/lids /tmp/fitted 624 22 12 "$who" 0
done
/tmp/lids /tmp/take 624 16 12 corin
ffmpeg -framerate 24 -i /tmp/take/corin-%04d.ppm -c:v libx264 -crf 13 -pix_fmt yuv420p /tmp/lids.mp4
```

## Model and limits

The meter faces forward in head space, 52 mm in front of the midpoint of the globes. A blink, saccade or exposure cut alone leaves the reading unchanged. The renderer estimates direct light using the sun centre, three samples per emitting triangle and available local lamps. Ambient return uses a forward sky sample. The visibility check treats glass as opaque.

`pupilResponse` maps the linear scene reading to a scale from 0.61 to 1.20 relative to a nominal 5 mm pupil. It estimates equilibrium in scene units. There is no adaptation delay or calibration in lux. Seeking to a frame gives the same result as playing up to it. The shader refracts the view ray to an iris plane, stretches fibre coordinates between the pupil and the outer ring, and approximates iris relief with directional shading. The corneal highlight comes from scene lights.
