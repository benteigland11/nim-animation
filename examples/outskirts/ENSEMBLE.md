# Vale, Corin and Solt

For the [fitted sleeves and suit](../../evidence/tailoring/arm_chain/profiles/README.md), see `./sculpt show fit-profile` and `./sculpt show refit`. The walking wardrobe in [passage](passage.nim) uses `everydayKnit`, `softJacket` and `businessSuit`. Give a new actor the same draft with `fit businessSuit` inside `dress`, or apply `blueSolt.refit(softJacket)` to keep an existing costume’s fabric and support. The wearer still supplies the body measurements.

For the [earlier wardrobe recut](../../evidence/tailoring/arm_chain/recut/README.md), use `./sculpt show panel-fit`. A costume can specify independent side, front and back allowances with `panelCut`. Compare `stride_screen --panels 0` or `stride_screen --caps 0` with `FIT_CONTROL=panels` for Vale’s earlier recut and `FIT_CONTROL=1` for his original pullover.

For a full 25-second performance, see [Last Light](../../evidence/last_light/README.md). Follow the [scene score](last_light.nim) from a reach through a loaded lift and turn. Use `carrySphere(closure)` with `dressWalker` and `sphereCenter` on the same drape sample for a round prop.

For a [body-only walk](../../evidence/tailoring/chin_to_chest/README.md), use `steadyBody` and `art.studyHuman(site,t,rig.free,role,rig.actingAt(t))`. Run `./sculpt show body-first` for the clay view and `./sculpt show thorax` for the moving chest and back sections. In `stride_screen`, set `FORM_STUDY=1 UPPER=1` and choose the default profile, `FRONT=1`, `OBLIQUE=1`, `REVERSE=1` or `BACK=1`. Only call `dressed` after reviewing the free take.

For the continuous chin, neck and torso surface, set the actor's nominal mid-neck circumference on the body grade with `grade.fitNeck(382)` in millimetres. See `./sculpt show neck-girth`. To inspect the joined triangle mesh directly, call `rig.free.studySkin(t,role,rig.actingAt(t))` from `sculpt/anatomyview`. Keep the original face UV layout for textured close-ups.

For [pectoral, deltoid and collarbone detail](../../evidence/tailoring/pectoral/README.md), set `UPPER=1` on `unified_study` for two simultaneous views of the planted lift without wardrobe simulation. Leave it unset to see the full figure and both fittings. The shoulder surface follows the arm tissue and pose at the requested shutter time. Run `./sculpt test body-first` to measure the finished skin as well as the underlying torso sections.

For [moving shoulder blades and clavicles](../../evidence/tailoring/girdle/README.md), the development walk uses `walkingIntent(loose, shoulderFollow=1.0)`. Use zero to hold the earlier shoulder mapping. [Girdle](girdle.nim) shows the two views and [the trace](girdle_trace.nim) reads the solved landmarks.

For [shoulder-led arm swing and hand follow-through](../../evidence/tailoring/arm_chain/README.md), import `sculpt/recovery` in development. The fitted walk uses `swingChain()` by default. Try `const stroll = walkingIntent(loose, chain=swingChain(elbowDelay=0.045, wristHz=3.6))`. The delay is in seconds before gait adjustment. On a planted gesture use `beat.followThrough(swingChain())` in the target passed to `driveSkeleton`. Read the solved wrist with `drivenBeat(t).swingingWrist(anchors, left=true)`. A held sphere uses its own socket. For a comparison with the earlier fitted motion, set `chain=SwingChain()`.

For [fitted shoulder and elbow motion](../../evidence/tailoring/arm_fit/README.md), `walkingIntent(loose)` uses the actor's two arm lengths and clearance at the ribs and hips. Set `fitArms=false` to replay the earlier angle mapping. To examine the underlying target, use `style.fitSwing(build, swingSample(phase))` before the muscle solve.

For [walking arms](../../evidence/tailoring/arm_motion/README.md), use `import sculpt/recovery` in development. `walkingIntent(loose)` drives the elbow and wrist from heel contact phase. Use `armFollow=0.0` for the previous swing with the same torso settings, or a fraction for a blend. `swingSample(phase, left=true)` reads the left reference in radians and arm lengths. See [the uninterrupted walk](arm_pass.nim).

For walking posture, compare [Weight shift](../../evidence/tailoring/upperbody/README.md). In a development build, `walkingIntent(loose, mobility=1.0)` uses the fitted hip and rib movement. Change `mobility` to zero to isolate the old posture at the same cadence and effort. `stridePosture` samples the reference curves in turns from a right heel strike.

For a shove while one foot is already in the air, see [Crossing](crossing.nim) and its [side-by-side replay](../../evidence/tailoring/dynwalk/README.md). Use `import sculpt/recovery` in development. A constant `walkingIntent(loose, afterRecovery=true)` waits for the recovery and regroup. Omit `afterRecovery` to start from rest. Pass the intent to `dynamicWalk`, sample `recoveryBeat` and replay with the same `recoveryMotors` and mechanical timestep. Stop at `lost` if the controlled model runs out of support.

For a recovery step followed by a continuous walk, see [Regain](regain.nim) and the [three gait comparison](../../evidence/tailoring/regain/README.md).

For the effect of arm, trunk and leg momentum on foot placement, see [articulated recovery](../../evidence/tailoring/inertia/README.md).

For autonomous recovery after a shove, see [Steady](steady.nim) and the [cast and control comparison](../../evidence/tailoring/recovery/README.md).

For muscle-driven performance, see the [motor score and load study](../../evidence/tailoring/motor/README.md).

For the full-body studies, see [the anatomy compiler](../../HUMAN_ANATOMY_COMPILER_GOAL.md), [an editable anatomy plan](actor_plan.nim) and [the layer comparison](../../evidence/tailoring/human-compiler/README.md).

A silent acting study for *The Unasked*. The first two shots revisit the library exchange in Scene 26. The last imagines Solt watching a launch from the gantry. The object she follows stays off camera.

| Actor | Local frames at 24 fps | Performance |
|---|---:|---|
| Edrin Vale | 0–53 | He looks down, starts to answer, looks back at Corin for a moment, then swallows the rest. |
| Corin Dace | 0–71 | She checks his mouth, returns to his eyes and almost smiles on one side before nodding through a late blink. |
| Aven Solt | 0–53 | Her eyes open slightly before she raises her chin. Light builds across the face as she follows the ascent. |

See [Quiet eyes](REFLEX.md) for the shared involuntary eye and lip motion, per-actor controls and a fixed-camera comparison.

## Render

Use Nim 2.2, a C compiler, Embree 4, Open Image Denoise 2, Cairo 2 and FFmpeg with libx264. Run from the project or extracted source root. Use a fresh output directory. The script saves linear frames, PPMs and individual cuts alongside Ensemble.mp4. The default is 704 × 396 at 16 samples per pixel. Override WIDTH, SPP and WORKERS as needed. Choose a width divisible by 32 for the 16:9 edit.

```sh
# Two-shot library cut, 126 frames
LIBRARY_ONLY=1 bash examples/outskirts/ensemble.sh library
# Full trio
bash examples/outskirts/ensemble.sh take01
# Reassemble existing frames after a pick-up
bash examples/outskirts/ensemble.sh take01 --cut
```

For the three 720p portraits or a single frame, compile just the example. Its local NimScript adds the three score dependencies.

```sh
nim c -d:release --path:src -o:ensemble examples/outskirts/ensemble.nim
./ensemble stills 1280 36 16 professor 22
./ensemble stills 1280 36 16 archivist 31
./ensemble stills 1280 36 16 director 41
nim c -r -d:release --path:src tests/sculpt/subtext.nim
```

## Check an identity

[matchcast.nim](matchcast.nim) gives Vale and Corin the same neutral expression, gaze, coat, camera and light. Vale removes his spectacles. The last arguments are camera angles in degrees. The two defaults are straight on and 34 degrees around the head.

```sh
nim c -d:release --path:src -o:matchcast examples/outskirts/matchcast.nim
./matchcast proofs 520 22 12 0 34
```

Set age, head size and the male target weight in [cast.json](cast.json). Choose the individual cheek, jaw, nose and mouth targets in [portraits.json](portraits.json). The same neutral head now drives the wide mesh, fitted hair and facial rig. Run the default bake once to regenerate all three. The regression test compares every rest position and checks that one raised inner brow leaves the opposite brow in place.

The cast binding accepts `BrowStyle` offsets in millimetres. Height moves the whole eyebrow, arch changes the peak, and spread widens the inner hairs. Thickness sets the strand radius multiplier. Vale uses the `receding` groom with a thin forelock and short temples. His stubble and teeth follow the bind pose at the lip seam. The shader varies beard shadow and cheek colour independently of wrinkle strength.

## Fit another walking actor

Start with [Mira, Lena and Ines](womenswear.nim) and their [fittings](../../evidence/tailoring/wardrobe/figures/README.md). Use `./sculpt show fitted-cast` for the development import and test. The `measurements` block checks the standing landmarks, torso and gait at compile time. Use `modelBlock` for measurements read at runtime. A face, any compatible body block and a skin finish make a `walkingModel`.

```nim
import ./womenswear, ./collection

let who=Woman.lenaHart
let walk=who.model().walkModel(intentions[who],80)
let day=walk.fitOutfit(outfits[who])
let evening=walk.fitOutfit(fromRack("cardigan"))
let t=Tick(52*2000)
let site=root().child("lead",walk.human.motion(t).placement)
var art:Sculpture
art.addModel(site,evening,t)
```

Both looks share one unloaded performance. Choose a fitting before drawing the actor and use the same site for all shots at that tick. The example studio keeps the actor on a mark for inspection. Use the walk placement above for forward travel.

`figureShape(projection,spacing,drop,waistDelta,armScale)` controls added bust depth over the rib surface, centre spacing, drop from the shoulder, change to full waist depth in mm and a dimensionless upper-arm scale. Use `fittedTorso` with explicit hip breadth before `withFigure`. Tune seat depth and thigh circumference through `fitHips`. Garment ease belongs to the outfit. For loose hair, add `lengthMm` to a `shoulderLength` or `waistLength` groom. The supported range is 270–720 mm, with zero selecting the original cut length.

To see how hip shape transfers to trousers, run `./sculpt show seat-profile` and compare [the same steps on two actors](../../evidence/tailoring/wardrobe/shaping/README.md). The [seat study](seat_study.nim) uses `angle` for the body surface and `angle-cloth` for the dressed mesh. For a fitted pullover, use `./sculpt show princess-seams`. The womenswear example accepts independent `LOOK=princess` and `RESPONSE=1` switches. Change one at a time when checking the fit.

## Change a costume

For [seasonal clothing](../../evidence/tailoring/wardrobe/seasons/README.md), use `actor.dressed(fromRack("jersey/sand/trainers/clay@short/midThigh"))`. Run `./sculpt show seasons` for short sleeves, shorts, cropped trousers, trainers and a fitted knit cap.

For [two moving sleeve layers](../../evidence/tailoring/wardrobe/sleeves/README.md), specify `sleeves=shirtSleeve(ease=4, gap=4, cuff=10)` on a shirt. These dimensions are in mm. Inspect both layers with `./sculpt show sleeve-layers` and `SHIRT_ARMS=1` on a layered lookbook take.

For a [shirt under a jacket](../../evidence/tailoring/wardrobe/layers/README.md), use `actor.dressed(fromRack("field+rust/unbuttoned"))`. The two fabrics share the body clock and have separate particles. Choose a front state for the take with `restyle` and see `./sculpt show shirt-layer` or `./sculpt show layer-contact` for the mesh and contact checks.

For independent pieces, open the [fitting room](../../evidence/tailoring/wardrobe/mix/fitting.html) or use `./sculpt show separates`. The [rack guide](../../evidence/tailoring/wardrobe/mix/README.md) covers runtime selection, fit and fabric changes and consistent crowd costumes. In an Outskirts shot, `actor.dressed(fromRack("field/indigo/suede/navy"))` binds an existing walk to navy outerwear, jeans and tan shoes.

For a complete walking outfit, see the [six looks](../../evidence/tailoring/wardrobe/collection/README.md), [declarations](collection.nim) and [lookbook](lookbook.nim). Use `./sculpt show outfit` for the checked DSL. To compare two outfits, bind both to one free performance before rendering.

Use `patterns[flight].withCanvas(3,0,26).withTurnDown(fall=39,spread=60)` for the [open field collar](../../evidence/tailoring/wardrobe/collection/neck/README.md). The first call sets shoulder extension, padding and rear neckline drop in millimetres. The second sets nominal side depth in millimetres and full opening angle in degrees. Both `flight` and `uniform` support the folded collar. Applying a fit profile preserves it. See `./sculpt show turn-down`.

```nim
import sculpt/wardroberack
import ./collection, ./passage, ./principals

let actor = prepareActor(corinDace, manners[corinDace])
let work = actor.dressed(clayChore)
let evening = actor.dressed(graphiteSuit)
```

Both walkers share the actor’s skeleton and gait. Each solves its own trousers, torso, sleeves and collar. `look.onActor(who)` supplies just the upper costume to the older gesture and portrait paths. Use `dressed(look)` for the full set of details, leg pattern and shoe colour.

[Compare Corin’s three fittings](../../evidence/tailoring/wardrobe/corin.mp4) or [see the same suit on three actors](../../evidence/tailoring/wardrobe/README.md). Use `import sculpt/costume` and the [cast presets](ensemble.nim). The role is the actor ID from `principals`. For example, inside an Outskirts shot with those imports and `gestures` available, write

```nim
const choice = dress corinDace:
  wear ValeSuit
  fit tailored
  fabric charcoalWool
  physics responsive

let rig = rehearse(choice)
proc shot(t:Tick):Exposure =
  gestureShot(choice.wearer,t,rig.sampleDrape(t))
```

Only `wear` is required. Use `costumeFor(corinDace, ValeSuit)` for the original tweed. The other available garments are `CorinJacket` and `SoltUniform`. The default cast stays unchanged. Prepare one rig per take outside shutter sampling. Use `wardrobeRig(choice)` for the ensemble performance, or `choice.prepareDrape(builds, track)` with another actor enum, a matching array of body measurements and a torso track.

| Directive | Effect |
|---|---|
| `fit` | `tailored` keeps the pattern ease over the new body. `closeFit` subtracts 4, 6 and 4 mm per side at chest, waist and skirt. `relaxedFit` adds 6, 9 and 6 mm. The collar allowance changes by −1 or +1.5 mm, clamped to 0–5 mm. Chest, waist and skirt must stay within the pattern limits. |
| `fabric` | Omit to keep the garment’s cloth. `charcoalWool` and `midnightSerge` change the outer shell, lapels and sleeves. The shirt and tie retain their own finishes. |
| `physics` | `basic`, `contoured` or `responsive` select the shoulder support. Omit to inherit the preset. Sleeve simulation is controlled separately. |

Make a new preset with `garment(cut, pattern, cloth, support)`. A custom `suiting` takes a linear RGB dye, weave and optional mass, compliance and surface controls. Weight and flex multiply the cut’s mass and bending compliance for the shell, sleeves and jacket collar. Higher flex makes the cloth easier to bend. The multipliers are artistic controls.

Declare a `const` table with `castWardrobe(choiceA, choiceB, choiceC)` to check for missing or duplicate roles at compile time. The table is indexed by actor ID, independent of the order of the arguments. See [gestures.nim](gestures.nim) for the three-actor example. The presets cover the upper body. Retargeting an unrelated skeleton still needs a compatible body block and motion track.

## Fit collars to a performance

[Compare necks in motion and three cuts on the same actor](../../evidence/tailoring/neck-fit/README.md). Set the profile once on the performer before binding the cast, hair and clothing. The first two values are the fractions of cast width and depth retained near the neck root. The third adds trapezius flare per side in millimetres. See [the three cast profiles](principals.nim).

```nim
const profile = neckShape(0.94, 0.81, 6)
let actorHead = vale.withNeck(profile)
const custom = withCollarEase(ValeSuit.pattern, 2.5)
```

The garment carries the allowance. The standard pattern has 2 mm at each side, tapering to 30% at the button and nape. This changes the cloth rest shape and seam guides. It does not prescribe a fixed air gap. Use `fit closeFit` inside `dress` to take in the entire suit, or `withCollarEase` to change just the collar. To compare the full cast, run `WIDTH=440 SPP=10 bash examples/outskirts/gestures.sh /tmp/close --suits --fit=closeFit` and repeat with a fresh directory and `--fit=relaxedFit`.

Both `rehearse(choice)` and `wardrobeRig(choice)` fit the shirt and jacket to the chosen performer. For a custom take, import `sculpt/[tailoring,subtext]` and use the same actor, head track and collar transform that drive `addReaction`. After preparing the drape and before sampling the shot, call

```nim
rig.fitCollars(actor.role, acting, Tick(frameCount * 2000))  # 24 fps
let bands = rig.sampleCollars(Tick(52537))
echo bands.report.metrics.maxPenetration
```

The `acting` callback returns an `ActingPose` at an absolute tick. Its crown places the actor’s neutral head at eye level. Each take starts with the first pose as the pattern reference. Allow a relaxed first pose for a relaxed collar. The solver warms up for 0.3 seconds. Use `rig.sampleDrape(t)` for drawing. Its `collars` field carries the same samples as the independent inspection call above. Omitting `fitCollars` on a custom rig retains the procedural neckline for actors without a compatible neck mesh.

Use `./sculpt test collars` to check layer contact, independent head motion, rounded edges, fabric transfer and rewind. The [audit](collar_check.nim) measures the final trims against the posed head at every film frame.

### Simulate the shirt points and tie

[Watch the independent cloth motion](../../evidence/tailoring/neckwear/README.md). A tweed cut fitted with `fitCollars` gets two shirt points and a tie automatically on every wearer. Pass a checked material profile for a lighter or more flexible tie.

```nim
const linenAndSilk = neckwearCloth(pointGrams=2.2, bladeGrams=18,
                                  knotGrams=8, flex=0.003, friction=0.26)
rig.fitCollars(actor.role, acting, Tick(frameCount * 2000), neckwear=linenAndSilk)
let sample = rig.sampleDrape(Tick(42000))
if sample.neckwear != nil:
  echo sample.neckwear.knot, sample.neckwear.report.metrics.maxPenetration
```

The mass is per point and per exposed blade. The knot weight is distributed across the top of the blade. Higher `flex` increases bending compliance. The points are sewn to the shirt stand, with a soft stay under each fold. The lower blade can slip where it enters the closed coat. Use `sampleDrape` to advance these parts. The cheaper `sampleCollars` only reads the two collar bands.

The grid offsets in `sample.neckwear` are in metres relative to the moving pattern in collar coordinates. The right grid starts at the inner edge and the left grid starts at the lapel so both have outward normals. The [motion audit](neckwear_check.nim) shows how to read the tips, blade centre and knot, then check the actual triangles against the shirt. Use `./sculpt test neckwear` for a stop and release, a knot mass comparison and a reverse seek.

## Direct the shoulders

[See the latest fitting](../../evidence/tailoring/shoulder-support/README.md) and [the earlier three gestures](../../evidence/tailoring/ease/README.md) or rebuild them with `bash examples/outskirts/gestures.sh /tmp/gesture-review`. Run `./sculpt test shoulders` to check the clavicle arc, sleeve displacement, clearance, stretch and rewind.

Use a checked `performance` score to time the accents. The two shoulders are anatomical right and left, in that order. Each `shoulderPose` gives elevation and forward rotation in radians, independent of the upper arm. This example raises only the right shoulder.

```nim
const ask = Stance(shoulders:[shoulderPose(0.21,0.08),ShoulderPose()])
let pose = base.bodyAccent(weight,ask)
let offset = pose.shoulderTravel(TorsoBuild.regular,left=false)
```

The offset is local travel in metres before torso rotation. It already drives the body surface, arm joint and garment. For a strong turn set `armSupport=true` on a copy of `fittingSleeves` to rotate the support inside the fitted sleeve cap. The visible seam still follows the coat. See [Interruptions](gestures.nim) for how to share the same stance and timing between the head, wardrobe and wrist target.

### Fit a moving armhole

Use `easedCut` to set the armhole travel, folded underarm allowance and play in the upper chest stay, all in millimetres. Their ranges are 1–22, 0–32 and 2–24 respectively. The template checks a static cutting table. Use `withShoulderEase` for measurements available at runtime.

```nim
const coat = easedCut(patterns[shawl], travel=6, gusset=17, stay=6)
let rig = prepareDrape(shawl, TorsoBuild.regular, track, sleevePhysics=true, pattern=coat)
let frame = rig.sampleDrape(at)
```

The coat neckline follows the collar mount while the outer cloth slides near the shoulder. Pass the same stance and body build to `carry` so each clavicle lifts its side of the neck and the fitted bands follow the moving skin. The hanging sleeve rotates about its socket. On tweed and shawl cuts the exposed shirt front has its own cloth particles in `frame.shirtFront`. Both layers use the moving body as support. The lapels cover the transition between them. Other cuts leave this sequence empty. The original patterns keep the pinned armhole and a shirt attached to the coat.

Rebuild the earlier fit in a separate folder with `bash examples/outskirts/gestures.sh /tmp/gesture-original --original`. Use the same frame indices to check both the held poses and the release.

### Fit a suit over moving shoulders

Use `canvassed` to extend the shoulder line, set the pad depth and lower the rear collar in millimetres. The ranges are 1–23, 0–12 and 0–34. The template checks the cutting table at compile time. For measured values at runtime use `withCanvas`.

```nim
const base = cutPattern(23,24,26,3.03,5.85,0.61,9.0)
const coat = canvassed(easedCut(base,6,11,5),extension=16,pad=4,neckDrop=25)
let rig = prepareDrape(tweed,TorsoBuild.compact,track,sleevePhysics=true,
                       pattern=coat,support=ShoulderSupport.responsive)
```

`basic` preserves the earlier torso. `contoured` adds the posed muscle contours and keeps the support rigid. `responsive` adds inertia and reciprocal cloth contact. `DrapeFrame.shoulderYield` stores the right and left displacements in metres in the parent frame. Use the same control choice for the entire take.

Vale wears this coat in the ensemble and the gesture study. Use `--previous` for the earlier sliding cut, `--original` for the pinned cut and `--orbit` to review the shoulder from a moving camera. See the [matched renders and response curves](../../evidence/tailoring/shoulder-support/README.md).

## Direct the walk

[Compare loose, proper and slouchy walks](../../evidence/tailoring/gaits/README.md) on the same actor. Give `prepareWalk` a checked `manner=gait(loose)` to keep the cloth and leg simulation on the same stride as the face and arms. Try `gait(posture=slouchy, arms=loose, steps=proper, rhythm=loose)` for a mixed performance. Run `./sculpt show gait` for the declarations. The `company` render mode uses the mixed wardrobe and gives each actor a different gait.

## Check the wardrobe

For [sundresses, wrap dresses and blouses](../../evidence/tailoring/wardrobe/summer/README.md), try `./sculpt show bodice` and `./sculpt test bodice`. Select `walk.fitOutfit(SummerStyle.jade.summerLook)` or call `cutTop` on an existing plain pullover outfit, skirt combination or dress. Check the armholes in profile and through the arm swing. The wrap and ties are bound to the simulated garment.

For [everyday skirts and dresses](../../evidence/tailoring/wardrobe/daywear/README.md), use `./sculpt show daywear` and the [walking fittings](womenswear.nim). Bind `walk.fitOutfit(DayStyle.terrace.daytime)` for a pleated skirt or `walk.fitOutfit(DayStyle.seaGlass.daytime)` for a flared dress. Keep the same walk to compare fabrics. Run `./sculpt test daywear` for hand and leg clearance at selected frames.

[Watch the west hall walk](../../evidence/tailoring/balance/README.md) in mixed clothes or matched suits. Set `STREET_CLOTHES=1` for Vale's pullover and Corin's shawl jacket. The same variable selects the wardrobe for `passage_check` and `arm_study`. Set `FIXED_CAMERA=1` for a stationary profile shot.

For a foot that reaches too early, try `balance=strideBalance(transfer=1, follow=0.9, delay=1)` in a constant `walkStyle`. Transfer blends the measured hip motion, follow blends the rib cage response, and delay shifts the free ankle through swing while keeping heel and toe contact times. All three default to one. Use zero on all three for the previous motion. [Compare the curves](../../evidence/tailoring/balance/compare.mp4) at the instant the ankle passes under the pelvis.

Run `bash examples/outskirts/passage.sh build/west-hall` for the moving group camera and Solt’s profile. Change the `walkStyle` constants in [passage.nim](passage.nim) to vary the actors’ stride, arm swing and posture. Thigh, shin and eye rise are local metres. The four values in `torsoGrade` are shoulder and chest width increments per side, upper arm extension and added length below the shoulders, all in millimetres. Pass the same grade to `wardrobeTake` and any `reachSpan` or `reachToward` calls.

Use `shoe=footRoll(lead=0.51, width=0.116, landing=0.255, push=0.735)` on a `walkStyle` to change the heel lead in steps, track width in metres and the two shoe angles in radians. The defaults are in `relaxedRoll`. A constant style validates the parameters at compile time. The ankle follows a circular arc about the heel, then the toe. The two pivots can be tested separately with `heelDown` and `toeDown`. For an arm accent use `ArmPose.flexion` to bend the elbow without adding an inward draw at the wrist. The [profile comparison](../../evidence/tailoring/gait/compare.mp4) shows the effect of changing gait on the right knee.

For a late arm swing, try `carriage=armCarriage(lead=0.06, lag=0.08, room=30, hang=0.55)` in a constant `walkStyle`. The compiler checks the ranges. Lead and lag are fractions of a full stride. Lead advances the upper arm ahead of opposite heel strike. Lag delays the forearm relative to the upper arm. Room adds millimetres of lateral travel at the cuff. Hang blends the wrist toward vertical. Measure the final palm after the thigh guard using [arm_study.nim](arm_study.nim). The [comparison](../../evidence/tailoring/arm-swing/compare.mp4) shows both peak timing and hand tilt.

Use `./sculpt show leg-tissue` for the [lower-body simulation](../../src/sculpt/legtissue.nim). Feed `legPerformance` a pure function returning the +Z gait from `walkBeat`. Include pre-roll for the tissue to settle. The track must cover one 200-tick velocity sample before the start and the first solve at or beyond the end. For runtime bounds use `bakeLegs`. Both return a take you can sample repeatedly in any order. Pass `take.sampleLegs(t)` to `addStride` in the same local frame. Omit the sample to keep a rigid control. The example uses a frame moving at constant velocity. Include changes of root velocity in the joint positions if you animate acceleration.

For a crouch, sidestep, wave or lunge, see [In place](../../evidence/tailoring/actions/README.md) and `./sculpt show planted-action`. Set sole positions with `soleMark`, transfer the weight before lifting a foot and feed the two marks to `plantedBeat`. Set `pelvisMix` separately from `leftLoad` when the hips need to move toward a landing before the shoe takes weight.

For [hip and thigh fitting](../../evidence/tailoring/hip-fit/README.md), give each grade a seat depth and an upper thigh circumference with `fitHips`. Pass `style.fittedLegs` to the tissue bake. To catch a pinch in a crouch or lunge, use `body.thighSection(false,100)` for the right leg 100 mm from the hip. Compare several distances over the entire motion. See `./sculpt show thigh-section`.

Use `./sculpt show lower-body` to inspect tissue under the trousers. At a single tick, call `lowerBody(beat,frame,take.sampleLegs(t))`. Its `.surface` runs from the waist to both ankles. Call `.trouserShell` on the same object for a matched outer surface. Both have the same vertex indices. For the published shot use `addStride`, which preserves the garment UVs and the separate seat and leg names. The [layer study](../../evidence/tailoring/muscle/README.md) shows how to check the fit and compare motion with the same bones held on the same paths.

After rendering the walk, run `bash examples/outskirts/leg_study.sh build/west-hall` to compare Solt’s new performance with the previous profile and see a [map of garment movement](leg_study.nim) at the same joint angles.

[Compare the new shoulders and coat patterns](../../evidence/tailoring/set-in/README.md). The set-in sleeve follows a loop on the moving garment from the crown to the underarm. Changing the pattern keeps the measured body and wrist path. Pass a pattern when preparing the simulation. The drape frame carries it into `dressTorso`. For an untracked fitting, pass it directly to `dressTorso`.

```nim
const overcoat = cutPattern(chest=27, waist=30, skirt=32,
  crown=2.89, underarm=5.96, scye=0.78, roll=12.0)
let rig = prepareDrape(tweed, TorsoBuild.compact, track,
  sleevePhysics=true, pattern=overcoat)
```

Chest, waist and skirt give extra width per side in mm. The skirt value is the base hem allowance before any shawl flare. Crown and underarm are stations down the coat from the neck at 0 to the hem at 11. Scye controls the angle in radians from the side towards the front and rear of the armhole. Roll gives the extra height of the lapel in mm. Use `coatPattern` with runtime measurements in the same order. Both paths check the ranges in [tailoring](../../src/sculpt/tailoring.nim). Check the fit on the intended body and repeat the contact audit after changing a pattern.

[Watch the fixed-camera comparison](../../evidence/tailoring/refit/compare.mp4) or [inspect the stills](../../evidence/tailoring/refit/fit.jpg). The previous tailoring pass is on top. The lower row has measured proportions, torso acting and sleeve inertia. The earlier [mantle comparison](../../evidence/tailoring/comparison.jpg) shows the first replacement of the cropped shoulders.

[The fitting stage](fitting.nim) samples the same performances as the close-ups. Its default stills include linear images for regrading. To pick other views, append one or more `actor:frame:degrees` arguments. Actors 0, 1 and 2 are Vale, Corin and Solt. Stay within about 30 degrees of centre to keep the softboxes clear of the frame.

```sh
nim c -d:release --path:src -o:fitting examples/outskirts/fitting.nim
./fitting stills 800 14 12
./fitting stills 800 14 12 0:22:27 1:69:14 2:0:0
./fitting motion 360 7 10 locked
ffmpeg -framerate 24 -i motion/0_%04d.ppm -framerate 24 -i motion/1_%04d.ppm \
  -framerate 24 -i motion/2_%04d.ppm -filter_complex hstack=inputs=3 \
  -c:v libx264 -preset slow -crf 12 -pix_fmt yuv420p -movflags +faststart fitting.mp4
./sculpt test tailoring
```

Both modes render the first 54 frames of the three performances as PPMs. Use `locked` to check motion with the cameras fixed or `motion` for a slow camera arc. Append a zero-based frame number to resume rendering.

[The torso](../../src/sculpt/tailoring.nim) uses eye-level coordinates in metres with +Z forward. The body block and coat cut are independent. Choose a `TorsoBuild` to retain proportions when changing costumes. Omit it to use the house fit for that cut. Sleeves, facings, lapels and closures follow the same absolute-time breath and brace values as the head rig. The shader samples undeformed cloth coordinates so the weave stays on the garment. For a reach, pass `sleeves=false` and supply the arm paths and wrist cuffs as in [the reading room](readingroom.nim). Use `coatCloth(cut)` for matching fabric and put rest positions into `mesh.varying`.

[The ensemble](ensemble.nim) drives `Stance` and two `ArmPose` values in radians. Arm 0 is the actor’s right. Apply the translation from `stance.shift` to the head and collar together, once. The spine then absorbs the rotation down to the waist. `settleSleeves` samples the previous 0.8 seconds of the stance track at 120 Hz using the XPBD solver. Three tethered particles per arm drive fabric over the elbow. Sampling a frame starts a fresh solve, so shutter samples can be requested in any order.

### Drape the coat over a moving body

The three performances and the fitting stage share a drape simulation through `dressPlayer`. [Watch the fixed cameras and the instrumented turn](../../evidence/tailoring/drape/README.md). For another performance, create a rig once per actor and take. A track returns the fitted body's local collar transform, stance, breath and brace at any scene tick. Use an explicit identity transform when the collar stays still.

```nim
import sculpt/tailoring

func track(t:Tick):TorsoPose =
  let u=ease(0,24000,int64(t).float32)
  TorsoPose(collar:identity[Local,Local](),stance:Stance(turn:0.16*u),breath:0.6*u)

let rig=prepareDrape(uniform,TorsoBuild.regular,track)
proc dress(art:var Sculpture,t:Tick) =
  let p=track(t)
  art.dressTorso(root(),uniform,p.breath,p.brace,p.collar,
    build=TorsoBuild.regular,stance=p.stance,drape=rig.sampleDrape(t))
```

Use the same track pose and build for sampling and dressing. [The cast](ensemble.nim) enables both simulated sleeves. With sleeve physics off, `settleSleeves` provides a lighter delayed elbow response. Use only one of these effects per take. A bare `dressTorso` call still produces a directly posed costume for stills and shots without a motion track. Keep separate cursors for parallel renders. Negative samples hold the settled opening pose. Each solver step spans 100 ticks at 48 kHz, independent of film frame rate.

The torso has its own moving cross sections for the shoulder girdle, rib cage, waist and hips. A wrapped 40 × 23 grid carries the neutral cut's rest lengths. The neckline and three points at each armhole are stitched to the pose. The rest move under gravity with stretch, bending and [sliding body contact](../sculpt/DYNAMICS.md#moving-body-contact). The solver warms up for 0.8 seconds. The render surface, closures, seams and facings use the same interpolated displacement. The fine folds and yarn coordinates remain in pattern space.

### Reach across a coat

[Solt smooths her uniform](../../evidence/tailoring/torque/README.md). [The example](reach.nim) includes a full performance, a close view with response curves, a displacement map and a control with external contact switched off. Rebuild with `bash examples/outskirts/reach.sh /tmp/solt-reach`. The review encodes need NumPy, Matplotlib and FFmpeg with drawtext. Run `./sculpt test finger-torque` for the joint solver and sleeve comparison. Run `./sculpt test finger-response` and `./sculpt test coat-contact` for the coupled and prescribed paths.

1. Compile the body beats with the same `performance` macro used for the face. In [ensemble.nim](ensemble.nim), Solt's shoulder preparation leads the eye cue and the free arm counterbalances the rib cage on release. Change the timing in `posture`, then tune angles in `stanceAt`.
2. Supply the hand transform and elbow pole in collar space through a `HandTrack`. Local +Y points along the fingers, +Z faces the palm. Reflect X for the right hand. Keep the wrist reachable even after deflection. Call `prepareReach(hand.flesh, track)` with the open cast hand. Use `left=true` for the left arm.
3. Declare a `fingerPlan` from `sculpt/fingerdrive` as in [Solt's take](reach.nim). Give thumb, index, middle, ring and little their base, middle and tip flexion targets in degrees. The fourth value sets spread. The thumb accepts an additional twist. The macro checks names, omissions and duplicates. The plain equivalent is a `BendPlan` array of five `bendFinger` values. `driveHand` checks the endpoints against the limits compiled by `rig`. Use the same open pose and subdivision level for the hand and its motors.
4. Call `reach.actuate(driveHand(rest, plan, tension))`. The five values from `tension(t)` range from 0 for open to 1 for the authored bend. They set the targets for all 21 axes. Pass the reach and `cloth=tailoredSleeves` to `wardrobeRig`. For a direct call to `prepareDrape`, use `sleeveCloth=tailoredSleeves`. The lightweight `articulate` path still accepts five bend shapes. Set `sleevePhysics=true` to simulate sleeves without a hand. Use one playback cursor per actor. Set `contact=false` for the matched control.
5. Sample once per shutter tick. Pass that frame to `dressPlayer` or `dressTorso`. Assign `frame.tuckWrist(hand.flesh)` to a copy of the hand and mount it at `body.collar * frame.reachedHand`. The solved wrist drives the elbow, and the facing and both cuff bands follow the displaced rim.

The fitting grid has 16 columns and 23 rings. The finer cut uses 24 columns and 45 rings. Set `reserve=0` on a copy of `tailoredSleeves` to compare the same grid without retaining warp under compression. `sleeveProfile` reports travel from the support at each point. `jointTrace` returns torque and angular state at a tick without building the visible mesh. Check actual meshes as well as the contact pads. See [joint torque](../sculpt/DYNAMICS.md#joint-torque).

## Direct a new beat

[principals.nim](principals.nim) binds each performer once. [ensemble.nim](ensemble.nim) scores the muscles against named marks at compile time and samples them at absolute 48 kHz ticks. For a smaller shot in this directory, use the same controls directly.

```nim
import sculpt/[subtext,tailoring]
import ./principals

proc listen(art:var Sculpture,t:Tick,spoken:Expression) =
  let actor = castList[corinDace]
  let focus = shiftFocus(worldPoint(-0.18,-0.1,1),worldPoint(0.24,0,1.5),
    onset=0.32,lag=0.09,follow=0.61)
  let amount = beat(0.31,0.63,0.94,1.27,float32(int64(t))/48000)
  let face = spoken.accent(amount,(outerL,0.32'f32),(seal,-0.12'f32))
  let take = focus.directLook(actor.role,t,face)
  let body = take.body
  art.dressTorso(root(),shawl,body.response.breath,body.response.brace,body.collar)
  art.addReaction(root(),actor,body,take.mark,take.crown)
```

Aim in metres from the eye-level origin along +Z. The eyes change focus first. The head follows after the lag, taking a fraction of the angle. Set follow to zero for a glance. Signed accents preserve untouched weights and clamp the selected ones to 0–1. Full closure overrides lid lift. See [acting.nim](../../src/sculpt/acting.nim) for all 34 muscle names. An archived 14-channel performer supports the original subset. Query `role.supports(unit)` before adding new channels to older assets.

## Let a reaction settle

[The library sequence](ensemble.nim) separates the actor’s intentions in `blocking` from the tissue response in `direction`. Use `glance` for a temporary eye target while the head keeps following the main action. The onset, hold and one-way travel are in seconds. Set the two mouth corners independently in anatomical left and right order. Positive weights lift a corner. Negative weights pull it down.

```nim
import sculpt/subtext

func listening(role:Performer,t:Tick):ActingPose =
  let partner = worldPoint(-0.4,0.03,1.25)
  let focus = shiftFocus(partner,partner,0)
  func track(at:Tick):ActingPose =
    let seconds = float32(int64(at))/48000
    let nod = beat(0.57,0.79,0.82,1.24,seconds)
    let hint = beat(0.35,0.69,0.71,1.36,seconds)
    result = focus.directLook(role,at,expression(blink=blinkAt(seconds,0.66)),
      pitchOffset=0.084*nod)
    result = result.glance(at,worldPoint(-0.41,-0.06,1.25),0.08,0.18)
    result = result.mouthCorners(0.34*hint,0.09*hint)
  followThrough(track,role,t,softness=0.75)
```

Pass the returned body, mark and crown to `addReaction`. The track must be safe to sample before the first frame. Each evaluation samples the current pose and poses 40, 80 and 120 ms earlier. Changes in head velocity at the two cheeks drive a bounded local displacement. The cheek pads also follow changes in eyelid and mouth tension with a short delay. The central lip seal and eye margins stay outside the inertia field. This approximates soft tissue with weighted deformation. It does not simulate muscle anatomy. Use softness zero to check the raw pose.

Run `nim c -r -d:release --path:src tests/sculpt/followthrough.nim` to verify eye timing, asymmetric mouth geometry, braking response, closed blinks and replay of both takes out of order.

## Assets and limits

The meshes, expression deltas and pigment tiles are embedded. The local CC0 MakeHuman HM08 and MPFB2 data supply the base, movements and skin textures. For an optional rebake with Pillow, see [Quiet](QUIET.md) and use `python3 -B examples/outskirts/bake_acting.py /path/to/mpfb2 --solt` for Solt. Omit the flag for Vale and Corin. Use `--basis` separately for Tovin's base.

The cast shares regional roughness, soft corneal reflections and age detail in rest coordinates. Each character has an individual complexion, eyelid fit, iris tint and groom. The fine roots receive less light in Solt's silver hair. Hair moves with the skull and folds approximate soft tissue. The close-ups and fitting stage share their wardrobe.

For a [belly that sinks during a slouch](../../evidence/tailoring/abdomen/README.md), use a fitted hip breadth and inspect `frame.abdomen.totalRatio` alongside `frame.abdominalProfile()`. Positive depths in millimetres indicate an inward hollow. Use columns on either side of zero to check folds beside the fastening. See `./sculpt show abdomen`.
