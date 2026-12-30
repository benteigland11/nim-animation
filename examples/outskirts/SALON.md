# The salon

[Salon](salon.nim) uses one studio, a fitted pullover and five adult performers. The tied styles are framed in profile. The waist-length study uses a wider lens. All strands come from the Nim engine.

## Cast or restyle

In a module beside [adult.nim](adult.nim), import the actor and declare a cut.

```nim
import ./adult, ./mira

const curtain = groom:
  cut shoulderLength
  texture looseWaves
  part left
  density 0.84
  layers 0.65
  clumping 0.68
  frizz 0.27
  flyaways 0.05
  highlights chestnut
  motion natural
  seed 721

let alternate = miraSen.withHair(curtain)
let newcomer = newFace(faceDesign(haircut=curtain),femaleAdult)
```

Cast once outside the shutter callback. The `hair` field in a design still holds its linear RGB base colour. A `haircut` overrides the old style selector. Omitting it preserves the existing four looks. When restyling an existing actor, the new fibre material takes over highlight and grey placement. The source actor keeps its old hair and shader.

The macro lowers to a constant [hairPlan](../../src/sculpt/coiffure.nim). Use the same constructor directly for runtime designs, for example `hairPlan(chinBob, straight, fringe=0.85)`. The DSL accepts bare part, highlight and motion names. In ordinary Nim use qualified names like `HairPart.left`.

| Control | Meaning |
| --- | --- |
| cut | buzzCut, pixie, roundedCrop, chinBob, shoulderLength, waistLength, highBun, ponytail, braid, taperCut |
| texture | straight, looseWaves, ringlets, tightCoils. Affects free or cropped fibres. Bun and plait paths use their own winding geometry. |
| part | left, center or right, in crown coordinates. Most visible on loose cuts and pixie. |
| density | 0.12 to 1.5 times the supplied main fibre count. The underlayer and fine hairline add strands separately. |
| fringe | 0 to 1 on bob and loose long cuts. Controls how much of the front section falls above the brows. |
| layers, flyaways | 0 to 1. Vary lengths and scatter loose fibres around the main guides. |
| clumping | 0 to 1, default 0.68. Pull neighbouring loose locks toward a shared wave and landing point. In a braid this controls how tightly the fibres pack into each bundle. |
| frizz | 0 to 1, default 0.27. Vary individual strands around their guides, especially at the tips. This preserves the roots. |
| crossings | 5 to 24 on a braid, default 13. Each crossing brings the next outside bundle over the centre. Other cuts use zero. |
| recession, grey | 0 to 1. Change the root boundary and fraction of silver strands. |
| highlights | none, chestnut, honey or silver. Grouped by lock with darker roots. |
| seed | Unsigned 32-bit identifier. Keep fixed for repeatable strand placement. |
| motion | natural or fixed. Free sections respond to the head pose and optional load. Crops and pinned buns stay attached. |

## Fades, short curls and swept hair

Use `taper(...)` in place of the `cut` clause. Match the lengths to the hair before curling. A 35 mm forelock with tight coils occupies less space than the straight version.

```nim
import sculpt/casting
import ./tovin

const cropped = groom:
  taper(guardMm=1.8, crownMm=28, frontMm=35, fade=0.52, flow=brushedForward)
  texture tightCoils
  clumping 0.84
  recession 0.08
  flyaways 0.025

let alternate = tovinRell.withHair(cropped,29500)
```

For a runtime design, use `hairPlan(taperCut, tightCoils, profile=barberProfile(guardMm=2, crownMm=28, frontMm=35))`. The macro and constructor share validation. Use a guard between 0.5 and 18 mm. Crown and front lengths must each be at least the guard length, up to 95 and 118 mm respectively. Layering, edge softness and individual growth vary the actual lengths.

* Set `flow=curtains` with `part center` and `texture looseWaves` for a softer split fringe. A long front (104 mm), low fade and 17 mm guard keep a little weight over the ears.
* Raise `fade` from 0 to 1 to carry the short guard higher. The transition follows the head around the ears and down the back.
* Choose `parted`, `sweptBack` or `brushedForward` for the main flow. A signed `whorl` from −1 to 1 changes crown rotation. Zero removes the rotation.
* `grey` sets the overall fraction of silver hair. `templeGrey` in 0 to 1 adds local silver to the remaining hair at the temples.
* The close-cut fitter intersects radial samples with the performer's rest triangles. It uses the smooth scalp estimate where the mesh is open. The [filament iterator](../../cg/modeling_coiled_filament_nim/src/coiled_filament_lib.nim) generates steps of equal length as curl pitch varies. Short hair responds to wind along its own axis using the length from its attachment, so a raised forelock can move.

## Tied hair

```nim
const loosePlait = groom:
  cut braid
  crossings 9
  clumping 0.42
  flyaways 0.09
  frizz 0.48

let braided = miraSen.withHair(loosePlait)
```

The same six exchanges repeat along the length. `plaitSection(hank, travel)` gives a normalised offset for bundle 0, 1 or 2 at a continuous crossing number from 0 to 24. At half steps, two bundles share a lateral coordinate and have opposite depths. The third turns at the outside. The groom adds taper, twist and slack to these paths. For an unobstructed comparison use a rear three-quarter camera angle.

Loose hair has two levels of guides. Neighbouring root regions share the wave and the direction over the collar. Smaller tufts and individual strands vary around that path. Keep the seed fixed while changing clumping or frizz to compare the same follicles. Crops use their own short growth model.

## Motion and contact

`addCastHead` and `addReaction` accept an optional `hairLoad`. For a steady wind pass `hairLoad(wind=vec3(3,0,0))` in world metres per second. For follow-through, pass `hairResponse(t, head, breeze, note.body.shoulderGuard())`. The head callback returns the actual crown mount, including the actor's parent transform. The wind callback returns a world-space velocity. Both must be defined over the preceding 98 steps at 120 Hz, including before the first frame. Sampling is independent of render order.

Three damped guides respond to head acceleration, drag and gravity. A second filter delays the response of the ends. The solver blends the two responses by drop below the attachment point. Each `Strand.freeSegments` count becomes a pivot-to-tip span in `Mesh.curveMotion`. A pinned bun can have mobile wisps. The strand solver rotates the free tangents and restores segment lengths after contact.

The shoulder guard approximates the collar and upper torso in crown space. For complex costumes, supply a signed distance callback, positive outside, and verify clearances separately. Contact checks vertices, so a thin obstacle can pass between samples. This model omits strand self-collision and full cloth coupling. Tight coils on very long hair can be expensive because the curve subdivision follows curl pitch.

## Render the comparisons

```sh
nim c -d:release -o:/tmp/salon examples/outskirts/salon.nim
/tmp/salon /tmp/mira 520 18 10 18200
ANGLE=-2.64 /tmp/salon /tmp/rear 500 18 8 18200 braid pony bun
ACTOR=nell /tmp/salon /tmp/nell 420 14 10 16200 coils bob waves bun
ACTOR=tovin HAIR_LIGHT=1 /tmp/salon /tmp/tovin 544 24 15 29500 original fade twist
ACTOR=tovin HAIR_LIGHT=1 CINEMATIC=1 /tmp/salon /tmp/tovin-fine 544 24 15 29500 twist
ACTOR=vale HAIR_LIGHT=1 CINEMATIC=1 /tmp/salon /tmp/vale-fine 544 24 15 29500 sweep
ACTOR=vale HAIR_LIGHT=1 /tmp/salon /tmp/vale 544 24 15 29500 original sweep brush
ACTOR=understudy HAIR_LIGHT=1 /tmp/salon /tmp/understudy 434 16 7 24500 crew temples
ACTOR=tovin HAIR_LIGHT=1 ANGLE=-0.14 MOVE=1 /tmp/salon /tmp/curls 360 11 13 22500 twist
ACTOR=vale HAIR_LIGHT=1 ANGLE=-0.14 MOVE=1 /tmp/salon /tmp/part 360 11 19 22500 sweep
ACTOR=tovin HAIR_LIGHT=1 ANGLE=-0.14 MOVE=1 STABLE=1 /tmp/salon /tmp/curls-stable 360 11 13 22500 twist
ACTOR=vale HAIR_LIGHT=1 ANGLE=-0.14 MOVE=1 STABLE=1 /tmp/salon /tmp/part-stable 360 11 19 22500 sweep
ffmpeg -framerate 24 -i /tmp/curls/twist-%04d.ppm -framerate 24 -i /tmp/part/sweep-%04d.ppm -filter_complex hstack=inputs=2 -c:v libx264 -crf 13 -pix_fmt yuv420p /tmp/barber.mp4
ANGLE=-0.06 MOVE=1 /tmp/salon /tmp/wind 432 14 16 16500 waves
ffmpeg -framerate 24 -i /tmp/wind/waves-%04d.ppm -frames:v 48 -c:v libx264 -crf 13 -pix_fmt yuv420p /tmp/wind.mp4
./sculpt test salon
```

`CINEMATIC=1` selects the shared [cinematic take](../sculpt/AUTHORING.md#preserve-fine-detail-in-a-close-up) for stills or motion. Keep the output width, samples, fibre count, pose and lighting fixed for comparisons. Both paths use OIDN. The cinematic take gives it four times as many pixels before downsampling.

`STABLE=1` selects the cinematic take and adds [motion history](../sculpt/AUTHORING.md#stabilize-fine-detail-in-motion) to each moving look. For a matched control, replace `STABLE=1` with `CINEMATIC=1` and write to a second directory. The opening frames should match exactly. Start from frame zero to retain the same history through the turn.

Arguments are output directory, width, samples per pixel, workers, main fibre count and optional look names. The look names are buzz, pixie, coils, bob, waves, ringlets, bun, pony, braid, long, fade, twist, sweep, brush, crew and temples. Explicitly select `original` for the actor's existing groom and original strand count. Use `HAIR_LIGHT=1` for a warm overhead strip and `ANGLE=-1.11` for the profile comparison. Use FIRST and LAST for a smaller range of the 48-frame test. Compare the opening, blink near frame 8, turn near frame 16 and final settle at frame 47.
