# Vale's office

## At the gate

[Watch the call](../../evidence/office/at-the-gate.mp4) · [Review frames](../../evidence/office/at-the-gate.jpg) · [Checks](../../evidence/office/at-the-gate.txt)

In this alternate take Corin phones Vale about the car. His right hand keeps the phone at his ear as his left picks up the cup. The camera moves to the phone side when she asks whether to turn the visitors away. The original silent edit below is still the default.

From the repository root, with the office GPU toolchain installed, run the following command with a fresh output path.

```sh
bash examples/office/call.sh build/office/gate-take
```

This builds the development player, runs `SCULPT_LOAD=call` on the 7900 XTX by default, mixes sound at 48 kHz, and checks the MP4 before removing intermediate frames. The [saved performances](../../evidence/office/gate-voices/reading.json) include word windows for the five mono recordings. The full take needs about 2 GB for temporary images. For one close-up use `SCULPT_LOAD=call build/office/gate-take/player build/office/call-single proof 630` with the same GPU and library settings. The included caption track uses italics for Corin.

### Put an actor on the phone

Use the normal stage binding and select a free hand before rehearsing.

```nim
let connected = binding.onPhone()  # right ear, or left=true
let actor = scene.rehearseStage(lead, connected, first, duration)
art.playStage("lead", actor, now)
```

The [handset](../../src/sculpt/handset.nim) uses the ear landmark from the glasses fitting, even on a bare face. It fits a rigid phone and finger pose once, presses the pads against the case and solves the wrist from each speaking head pose. The arm and sleeve are baked with that target. This supports an ongoing call. Start and stop the rehearsal within the connected interval. Answering, hanging up and changing hands would each require a separate transition. Use `./sculpt test handset` to check wrist drift, occupied-hand rejection, listening, speech and the dressed grip.

### Direct the exchange

The [voice script](call_voices.nim) sets the cast, words, delivery and pauses. [Alignment](call_score.py) uses eSpeak for phonemes and the recorded word times for placement. [The take](call_take.nim) feeds both voices to the stage reading before rehearsal, starts at the turn from the shelves and holds the window beat to the end of the recording. For these recordings the frame interval is 417 through 714 inclusive at 24 fps. [The sound pass](call_foley.nim) triggers footsteps and fabric from the rendered contact sheet. [The mix](call_mix.py) filters only the distant caller through the receiver and applies the study acoustics to Vale.

## At the window

[Watch the eight-second cut](../../evidence/office/turnover.mp4) · [Compare the collars](../../evidence/office/turnover-compare.jpg) · [Edit and contacts](../../evidence/office/turnover-edit.json) · [Checks](../../evidence/office/turnover-checks.txt)

This silent excerpt opens on Vale turning away from the shelves. Give him time to notice the cup, take it as he passes and settle at the window. Leave `SCULPT_LOAD` unset for this edit and use `clip 417 609`. The named camera studies still isolate one view.

| Frames at 24 fps | Lens | Direction |
| --- | --- | --- |
| 417–472 | 34 mm | Follow the turn from the shelves. Keep the desk in the foreground. |
| 473–493 | 43 mm | Cut before contact and follow the rising cup. Focus on the ceramic as it clears the journals. |
| 494–539 | 24 mm | Track beside the desk. Let the lamp pass through the foreground and reveal the window. |
| 540–608 | 73 mm | Ease closer as Vale stops. Hold his eyeline toward the drive. |

In the [screenplay](morning.nim), `approachLead` brings the first cut forward 1.5 seconds into the previous walk. The insert still runs from 370 ms before the grip to 520 ms after it. `windowHold` gives Vale 2.18 seconds at the glass before the reverse. This leaves the later three seconds of silence intact. The [player](player.nim) uses those intervals for the camera moves. Check the [probe](probe.nim) after changing the blocking.

The [earlier five-second cut](../../evidence/office/morning-light.mp4) ran from frame 453 through 572. Compare [the four views](../../evidence/office/morning-light.jpg) and [the earlier checks](../../evidence/office/morning-light.txt) at the same scene frames. The camera travel has changed slightly.

### Reuse the set

```nim
import world/api

let room = root().child("study", identity[Local, Local]())
art.addReadingRoom(room, doorX=0.57)
art.addWritingDesk(room.child("writing", moveBy(-0.57, 0, 0.48)), top=0.771)
art.addBookshelfUnit(room.child("records", moveBy(-1.16, 0, 2.12) *
  yaw(radians(3.14159))), widthM=1.1, archive=true)
```

The desk mount sits on the floor. `top` is the height of the wood in metres. Add 5 mm for the leather pad. The office player derives that height from the mug's grip centre and checks the undersides of the stack and volume at compile time.

`firedBond()` and `walkedOak()` use world coordinates for fixed, axis-aligned rooms. Brick courses continue across separate pieces around the opening. The diagonal direction of the sun matters here. Keep opaque light panels out of the window and sight the trees from the hand insert as well as the wide shot.

## Reach while walking

[Compare the bend at full and half speed](../../evidence/office/hinge-compare.mp4) · [Front](../../evidence/office/hinge-front.mp4) · [Side](../../evidence/office/hinge-side.mp4) · [Motion checks](../../evidence/office/hinge-checks.txt)

Keep the direction in [morning.nim](morning.nim) short.

```nim
Vale.takesAlong broth, destination, manner=manner, around=bend
```

At rehearsal, `takesAlong` samples the walk at the grip cue. It fits the bend to the shoulder, arm span and wrist position around the mug, leaving some elbow flexion. The hips begin to settle toward the reaching side before the arm extends. The amount depends on how much weight that foot will carry at contact. The chest turns forward, then bends sideways. It starts to unwind while the hand finishes the lift. A higher cup generally needs less bend and can come forward sooner.

This is a kinematic adjustment to a planned walk. The knees follow the shifted pelvis with the same ankle targets. It does not replan the feet or solve for new ground forces. Keep the mug within the walking line's reach and check the dressed hand against nearby objects. Run `./sculpt test walk-through` for both hands, two counter heights and directed contact timing. Use `./sculpt test scene-walk` to check knee flexion and shoe clearance.

## Dress the actor for a moving pickup

[Compare the fit and neck motion](../../evidence/office/suit-compare.mp4) · [Front](../../evidence/office/suit-front.mp4) · [High reverse](../../evidence/office/suit-reverse.mp4) · [Fit checks](../../evidence/office/suit-checks.txt)

Choose `graphiteSuit` from the [shared rack](../outskirts/collection.nim). Its waist and sleeve allowances come from `loungeFit`. The shoulder canvas, rolled collar, pocket flaps and curved hem stay with the coat when another actor wears it. To cut another jacket, start from a tweed pattern with the sewn-in shirt front.

```nim
const pattern = ValeSuit.pattern.withCanvas(9, 4, 29).withSuitFinish(
  quarterRise=48, cuffShow=10, collarRoll=9)
```

All three measurements are in millimetres. The lower front edges rise relative to the side hem. The cuffs follow the last two sections of the moving sleeves. Use `cuffShow=0` to hide them. Check the hand against the pocket flap on the free swing.

`collarRoll` sets the fullness of the wool between the moving neckband and shoulder. Choose 4–14 mm. The pattern turns the edge under, adds a line of stitching and shows the shirt above the jacket. It follows the simulated collar and coat without a separate cloth solve. Inspect the neckline in profile and from behind as the actor turns. Run `./sculpt test suit-finish` to check the fold on a moving actor.

`rehearseStage` supplies the moving trousers to the coat. When using `prepareDrape` directly, pass `under=trousers.waistbandTrack` for the same clearance check. As a thigh advances, the last two rows of the coat check nearby trouser samples and spread any correction up to the waist. This adjusts the coat at playback. The trousers receive no reaction force.

The physical performance supplies lateral neck flexion from the bank and turn of the ribs. When a new gaze cue starts, the eyes lead the head by 60 ms. The head blends between directions at equal depth over 360 ms, so a distant target can follow a close grip. Direct the gaze with `notices` or `looksAt`. The hand targets, contact samples and camera edit stay independent. Run `./sculpt test walk-through` and `./sculpt test suit-finish` to check both sides.

## Earlier route comparison

[Turn toward the window](../../evidence/office/curve-reverse.mp4) · [Front view](../../evidence/office/curve-front.mp4) · [Compare the two walks](../../evidence/office/curve-compare.mp4) · [Current edit](../../evidence/office/curve-edit.json) · [Checks](../../evidence/office/curve-checks.txt)

## Round the end of a desk

The scene declares the exposed corner of the desk and the heading along its side. Vale passes the mug on the straight section, then turns toward the window centre without changing shots or adding an intermediate stop.

```nim
const aisle = roundPast(vec3(0.21, 0, 0.06), along=south)
# Inside directScene
Vale.takesAlong broth, windowCentre, around=aisle
# Later, on the way back
Vale.walkTo serve.openToward(windowCentre, 0.46), around=aisle
```

`roundPast` is for one corner on level ground. Specify the corner on the floor in world metres. The aisle heading is in radians. The planner uses the same side of the furniture in both travel directions. It chooses a smooth sideways transition with parallel entry and exit tangents. The corner must be between the aisle and the destination. Leave room for at least twice the lateral travel along the bend. A separate pivot can still be requested by giving the destination a different final facing.

`clearance` defaults to 0.28 m from the path centreline to the corner. It does not include the width of a body or swinging props. The actual hips shift around that line. Check feet and hand clearance on the dressed performer. The planner samples progress by arc length, turns each planted shoe about its own toe or heel and lets the chest look ahead of the hips. This adapts a solved walk to a route. It does not recompute ground forces from the turn.

To reproduce the current walk, render `clip 453 573` with `SCULPT_LOAD=high-reverse` and `SCULPT_LOAD=head-on`. The grip is now at sample 961918. Use `morning(aroundDesk=false)` for the earlier straight route. Run `./sculpt test round-past`, `./sculpt test scene-walk` and `./sculpt test walk-through` for the path, contact and grasp checks.

The tie stays close to the shirt under a buttoned coat. `neckwearCloth(bladeSlackMm=5)` leaves up to 5 mm of travel at the free middle and tightens the guides at the knot and tuck. Pass a different profile to `fitCollars` for a looser blade. See `./sculpt test neckwear`.

## Earlier straight walk and GPU delivery

[Full GPU walk](../../evidence/office/office-full.mp4) · [Preview and full detail](../../evidence/office/office-profiles.mp4) · [Full capture settings](../../evidence/office/office-full-capture.json) · [Timing and samples](../../evidence/office/office-profiles.txt)

The office player defaults to full GPU delivery for `film`, `clip` and `proof`. Add `--preview` for a quick motion study. See [Rehearse and render](#rehearse-and-render) for the build and commands. The comparison uses matching crops and the same five seconds of performance.

[Watch the walk](../../evidence/office/transfer.mp4) · [Compare weight transfer](../../evidence/office/weight-transfer.mp4) · [Joint and contact checks](../../evidence/office/weight-transfer-checks.txt)

## Watch the walk from four angles

[All angles in sync](../../evidence/office/walk-angles.mp4) · [Profile](../../evidence/office/walk-side.mp4) · [High reverse](../../evidence/office/walk-reverse.mp4) · [Three-quarter](../../evidence/office/walk-quarter.mp4) · [Head-on](../../evidence/office/office-full.mp4)

These are the same five seconds, frames 453–572. The profile shows foot placement and braking through the near bookcase, which is hidden for that camera only. The high reverse looks down on the cup from the door side. The window corner shows the carry as Vale clears the desk. Both diagonals keep the camera fixed and follow focus along the lens axis. The head-on camera adjusts its focal length to keep Vale the same size.

After [building the player](#rehearse-and-render), set `SCULPT_LOAD` to `profile`, `high-reverse`, `three-quarter` or `head-on` and use `clip 453 573`. Each selects an uninterrupted view for this beat. Keep the same `SCULPT_VALE` setting and check that the four `foley.json` files agree. To assemble the encoded clips above, run `bash examples/office/compare_angles.sh evidence/office /tmp/office-angles.mp4`. This crops the sides while preserving the full height of each view. The individual clips keep the entire frame.

## Direct weight transfer

In a dynamic walk the pelvis moves toward the supporting leg. The advancing leg leads with its hip and the rib cage turns the other way. Compare the lapels after Vale takes the cup. Both takes use the same foot placements, edit and grip time. The lower panels enlarge the torso.

No direction is needed for the default. To give an actor a recurring style, set the response on the style used to construct their `StageRole`.

```nim
const reserved = stepResponse(shift=0.8, counter=0.65)
let stride = styles[edrinVale].withGait(manners[edrinVale]).withStepResponse(reserved)
```

Inside `directScene` an optional note replaces the response for that walk only.

```nim
Vale.takesAlong broth, glass, response=(counter:0.55, lagMs:85)
Vale.walkTo shelf
```

Nim checks literal notes at compile time. Omitted fields in a note use `naturalTransfer` defaults. A walk without a note uses the actor's full style again. For runtime direction, pass a typed value such as `response=reserved`.

| Field | Default | Direction |
| --- | --- | --- |
| `shift` | 1 | Pelvis side shift, roll and rib compensation |
| `turn` | 1 | Hip turn with the advancing leg |
| `counter` | 1 | Opposing chest rotation |
| `leadMs` | 34 | How early the hip anticipates foot advance, 0–100 ms |
| `lagMs` | 58 | Chest delay relative to the hip, 0–150 ms |

Gains range from 0 to 1.5. Set all three to zero to review the original pose. A compile-time smoothing kernel filters the solved foot loads and shoe positions once per route. This drives the pose before the final leg and reach solves. It does not change the balance simulation, marked walks or stationary pivots. Run `./sculpt test step-response` to check both actors and direction across consecutive walks.

## Earlier foot placement study

[Walk toward the window camera](../../evidence/office/head-on.mp4) · [Compare foot placement](../../evidence/office/foot-placement.mp4) · [Shoe and grip checks](../../evidence/office/foot-placement-checks.txt) · [Current edit](../../evidence/office/head-on-edit.json) · [GPU settings](../../evidence/office/head-on-capture.json)

Use `SCULPT_LOAD=head-on` on the [office player](#rehearse-and-render) with `clip 453 573` to inspect the walk from the front. The camera looks straight down the aisle from the window and adjusts focal length as Vale approaches. The lower panels in the comparison enlarge the same frames. The new grip falls at sample 962711 on the 48 kHz clock.

Both `walkTo` and `takesAlong` now use `style.stepWidth` for dynamic walks. The fitted shoe track and the gait's step adjustment provide the preferred width in actor-local metres. The controller uses at least 12 cm between track centers to leave room for the shoes and starts from at least 14 cm for balance. Foot placement still follows momentum. The last two contacts open out to the standing mark. Run `./sculpt test scene-walk` to check moving heel spacing separately from that stop and measure lateral shoe clearance over the entire route.

## Earlier stride length study

[Revised walk](../../evidence/office/stride.mp4) · [Compare the steps](../../evidence/office/stride-compare.mp4) · [Grip insert](../../evidence/office/stride-grip.mp4) · [Measurements](../../evidence/office/stride-checks.txt) · [Revised edit](../../evidence/office/stride.json)

The revised side view keeps the camera fixed. The comparison follows the same stern performance with matching crops and a small lift in shadow detail. Both show frames 453–572 at 24 fps. Grip now falls at sample 962790. Use the new edit for inserts and sound.

The dynamic route sets foot roll, clearance and knee compression from the planned step length relative to thigh plus shin length. Short indoor steps roll less and pass closer to the floor. Preserve cushioning at heel strike to keep the hips from dipping abruptly. This is a procedural adaptation of one fitted cycle. For an independent walk, pass `cycle=stepForSpan(span,legLength)` to `walkingIntent` in actor-local metres. Direct calls still default to `measuredStep`. See `./sculpt show walking-intent` and `./sculpt test scene-walk`.

## Earlier dynamic walk

[Walk to the window](../../evidence/office/dynamic-window.mp4) · [Uncut side view](../../evidence/office/dynamic-profile.mp4) · [Scene](morning.nim) · [Compiled edit](../../evidence/office/dynamic-window.json) · [GPU settings](../../evidence/office/dynamic-window-capture.json)

These earlier silent reviews show frames 453–572 of a 952-frame take at 24 fps. The side camera looks through the near bookcase, which is removed for that inspection only. The contact occurs at sample 962643 on the 48 kHz clock. Camera inserts follow that event. For comparison, the [earlier marked walk](../../evidence/office/walk-through.mp4), [aisle](../../evidence/office/aisle.mp4) and [hand study](../../evidence/office/wrapped-grip.mp4) used the previous foot timing.

## Rehearse the same walk in character

[Compare three readings](../../evidence/office/temperaments.mp4) · [Watch the antsy take with cuts](../../evidence/office/antsy-window.mp4) · [Motion checks](../../evidence/office/temperament-checks.txt) · [GPU settings](../../evidence/office/temperament-capture.json)

Cast the profile once. The face, spine, arms, resting fingers and weight shifts share that profile and the same temporary emotions. The office defaults to stern. This alternate direction uses existing scene vocabulary.

```nim
castAt Vale, roleAt(Vale,shelf,route), actorProfile(61,Temperament.antsy)
# Later in the scene
Vale.feels feeling(Emotion.nervous,0.7), 2.2
Vale.takesAlong broth, glass, manner=HandlingStyle.firm
```

The nervous beat fades after 2.2 seconds without delaying the walk. The firm lift applies to this cup alone. Omit `manner` to get careful handling for settled, brisk for antsy or firm for stern. For a more restrained reading, try `.actingAs(RoleStyle.guarded)` on the profile. Set `mobility=0` in `actorProfile` to remove spontaneous movement while keeping the planned walk and reach.

The [body layer](../../src/sculpt/bodyacting.nim) samples small, identity-dependent adjustments with quiet gaps. The hips lead, then ribs and hands follow. It also responds to the last plant when there is room to settle. It adjusts the solved pose before wrist fitting, keeping the same foot targets, contact times and edit. A different stride or tempo still belongs to gait and blocking. Run `./sculpt test body-acting` and `./sculpt test walk-through` to check this on all three profiles.

After [building the player](#rehearse-and-render), use fresh folders for the following clips. The review script crops each side view on the same track and lifts the shadows equally to show the dark suit. The regular cut keeps the original exposure and shows the far hand.

```sh
root=build/office/readings
for role in stern settled antsy; do
  SCULPT_LOAD=profile SCULPT_VALE=$role build/office/player "$root/$role" clip 453 573
done
bash examples/office/compare_temperaments.sh "$root"
SCULPT_VALE=antsy build/office/player "$root/antsy-window" clip 453 573
ffmpeg -framerate 24 -start_number 453 -i "$root/antsy-window/film/%04d.ppm" \
  -c:v libx264 -crf 13 -pix_fmt yuv420p -movflags +faststart "$root/antsy-window.mp4"
```

## Walking to a mark

Both `walkTo` and `takesAlong` compile a [scene route](../../src/sculpt/stageroute.nim) automatically. For forward travel, the route bakes `dynamicWalk` with the fitted actor and gait. The controller advances body momentum, support pressure, leg effort and swing placement at 480 Hz. The route plays the driven skeleton, keeping the actor's wrist response and relaxing the fingers of the free hand. A directed grip takes over the reaching arm.

The controller follows a straight line on level ground unless given a corner pass. The route fits the first and last shoe placements to the marks during swing and eases the pelvis into the stop. Turns in place use the planted pivot planner. Ground height and the loaded reach are applied to the resulting movement. The cup does not feed a new force back into the walking controller. To preserve a timed reference, set `routeMode: RouteMode.marked` on a `StageRole`, or override one direction with `mode=RouteMode.marked`. A single direction can also request `mode=RouteMode.dynamic`.

Run `./sculpt test scene-walk` to compare the footfall events to the moving heel and toe pivots, including the final flat plant. Use the probe below to find new frame numbers after changing a destination, gait or speed.

## Pick up a mug in stride

```nim
Vale.notices broth
# Once Vale is in the aisle
cutTo pickup
Vale.takesAlong broth, windowCentre, around=aisle
cutOnGrip broth, fingers, -0.37
cutOnGrip broth, carryWide, 0.52
cutTo window, -0.70
```

Here `windowCentre` is the final mark. Place the resting mug beside the straight approach to the turn. The planner chooses the near hand and searches the walking pelvis trajectory for the point just before the actor draws level. Leave half a second to reach and enough room for the lift before arrival. To direct the instant of contact use `contact=Tick(...)` on `takesAlong`. The planner rejects cues outside the reach interval. `cutOnGrip` offsets a cut in seconds from the most recent grip on that prop. Put the cuts in viewing order after the action. Use `morning(singleAngle=true)` to keep the same view to the window, or `morning(walking=false)` to study the earlier stop.

The `directScene` macro checks ownership on each branch of a retake. The `const` grip phrase checks rest, spread and closed poses against the rig limits. The wrist socket, finger angles and pad compression profile were fitted for the HM08 hand and the 88 mm ceramic cup. Refit them for other shapes. This is a kinematic grip. It does not predict friction or spillage. The [moving pickup test](../../tests/sculpt/stage_pass.nim) checks forward speed, planted ankles, five pad contacts, desk and journal clearance, and a mirrored retake with an exact cue. Check other set dressing separately.

### Reproduce the finger fit

The offline [optimizer](fit_wrap.py) queries the actual level-one Nim hand through [wrap_probe](wrap_probe.nim). The probe and the film both use `barrelPose` for joint order and axes. NumPy and SciPy are only needed to fit a new candidate.

```sh
mkdir -p build/office
nim c -d:release --nimcache:build/office/probecache -o:build/office/wrap_probe examples/office/wrap_probe.nim
OPENBLAS_NUM_THREADS=1 python3 -B examples/office/fit_wrap.py build/office/wrap_probe
./sculpt test walk-through
```

The defaults use a hand scale of 1.025 and a 44 mm belly radius. To explore another fit, supply `--scale` and `--radius`. The optimizer prints the closed angles, wrist offset and tilt. It never updates the engine automatically. The default candidate compresses the skin by up to 0.30 mm before the pad correction. Review the open pose, apply the fitted values to `wrapClosed`, `wrapOffset` and the tilt in `stagePalm`, then check the entire approach. A different vessel also needs its own contact profile and geometry. The optimizer samples the barrel and desk only. The walking test also checks the loop and books.

## Earlier office studies

[Read the direction](morning.nim) · [See eight angles](../../evidence/office/office.jpg) · [Vale’s pickup](../../evidence/office/reach.mp4) · [Compare at half speed](../../evidence/office/reach-compare.mp4) · [Corin at the desk](../../evidence/office/corin-desk.mp4) · [Inspect the edit](../../evidence/office/edit.json)

This development study stages the broth sequence from [The Unasked, V3](../../story/17_the_unasked_v3_final.fountain#L622). The original take runs 1,854,717 samples, or 928 output frames at 24 fps. The contact sheet shows independently settled wardrobe at frames 0, 99, 257, 438, 567, 620, 666 and 927. The sheet and [first pickup](../../evidence/office/pickup.mp4) predate the physical acting changes. The revised pickup runs from frames 418 through 456 and preserves the original sound. The silent desk insert covers frames 94 through 148. Both use the [same GPU review settings](../../evidence/office/acting-capture.json).

## Earlier angled stop

[Compare the old stop with two angled pickups](../../evidence/office/side-reach.mp4) · [Inspect the new grip](../../evidence/office/side-insert.mp4)

```nim
Vale.walkTo serve.openToward(glass)
Vale.picksUp broth, takeCradle
Vale.walkTo glass
```

The stop keeps its position. The feet turn partway toward the next walk. The default limit is 0.68 radians (39°). Use `opening=0` for the original heading. The walk planner still counts pivot steps, so a larger change may alter the time of arrival. Check the grip cue after changing a route.

Use `takeHandle` for one hand or `takeCradle` to add the other after lift-off. The engine uses the handle orientation left by the previous actor. With an unplaced handle, the side of the cup relative to the body selects a hand. A centered cup follows the actor’s handedness. The wrist turns into the loop and unwinds as the drink comes in. An approach requiring more than 1.22 radians of wrist turn needs another mark. Use an explicit hand for a directed take.

## Earlier grip study

[Compare the original, coffee and broth](../../evidence/office/mug-comparison.mp4) · [Watch the grip in close-up](../../evidence/office/mug-insert.mp4)

These silent development takes use the same 460 g hot cup and frames 418–456. The comparison repeats at half speed. The script calls for Vale to carry the warm broth with both hands. He takes the handle first and brings his free hand to the cup as it comes up. To direct a one-handed performance, change the grip.

```nim
Corin.carries broth, leftHandle, feel=propFeel(0.46,hot=true)
# After Corin sets it down and Vale walks to the desk
Vale.picksUp broth, cradleLeft
```

Use `leftHandle` or `rightHandle` for coffee, `cradleLeft` or `cradleRight` for support after lift-off. The suffix names the hand in the loop. When setting down, the support hand withdraws first. A resting mug faces the first chosen hand. After a set-down the handle stays where the actor left it. Choose a matching hand and approach for the next pickup.

Use `s.propAt(broth,t).mugMount` with `addCeramicCup`. This grip fits the office cup, with its 44 mm outer radius and 28 mm loop radius. It uses a fitted finger pose and a staged approach. New cup shapes need a new fit. The [mug test](../../tests/sculpt/stage_mug.nim) samples the hand vertices at 96 Hz against simple ceramic, desk and journal envelopes. It also checks that the index enters the loop, the free hand bears no weight before contact and the total load matches the one-handed take.

## Give a prop weight

[Compare Vale lifting three loads](../../evidence/office/physical-intent.mp4) · [Watch the book set-down](../../evidence/office/book.mp4)

The earlier silent load studies use the development engine. The earlier pickup and desk inserts above are the previous hand choreography. The comparison shows the same 39 frames at 24 fps, followed by a half-speed replay. All three cameras, grip samples and edit decisions match. The two cups weigh 460 g. Only the second is hot. The third take uses the same geometry with an exaggerated 5 kg mass to isolate the effect of weight. The book is a separate 2.4 kg prop with flat sides.

```nim
Vale.carries volume, width=0.16, feel=propFeel(2.4,flatSides=true)
Corin.carries broth, feel=propFeel(0.46,hot=true)
```

Use `feel` on `resting` or `carries` once. It travels with the prop across changes of owner. Use kilograms for mass and metres for grip width. The actor opens wider around a hot rim and carries it farther out. A heavier load brings the second hand in sooner, recruits the shoulders before lift-off and settles lower and closer to the body. For a release that takes extra effort try `propFeel(0.46,breakawayN=32)`. The extra resistance fades after the object leaves the surface.

The actor profile supplies the default handling style. Settled actors are careful, stern actors are firm, and antsy actors are brisk. Override a single transfer with `Vale.picksUp broth, bothHands, manner=HandlingStyle.careful` or use `manner` on `setsDown`. An unmarked actor looks toward the work. Explicit gaze direction takes priority. The contact cue, duration and camera schedule stay fixed.

The mass range is 0.01 to 12 kg and the extra pull range is 0 to 80 N. The engine derives vertical hand forces from the acceleration of the authored lift and the share of weight on the hands. The skeleton supplies muscle recruitment while the directed pose retains the grip. Walking uses static prop weight. Heat is a performance cue. There is no thermal, liquid or friction simulation. Omit `feel` to leave the prop unweighted.

## Direct the scene

Use `import sculpt/staging` and `-d:sculptDevelopment`. Declare three enums for the roles, objects and camera angles. Each enum belongs to this scene. Use `castAt` with a fitted body, floor mark and optional actor profile. Use `resting` or `carries` to establish each prop exactly once. Marks use metres on the XZ plane. Facing is radians from +Z. Prop positions are grip centres in world metres. Width controls lateral wrist spacing.

```nim
Vale.notices broth
Vale.walkTo serve.openToward(glass)
cutTo pickup, -0.35
labelBeat "lift"
Vale.picksUp broth, takeCradle
Vale.looksAt vec3(0,1.4,-3)
cutTo window
Vale.walkTo glass
```

Walking and object actions advance the scene clock. A gaze, emotional layer, label or cut leaves the clock in place. The signed cut offset above starts the insert 350 ms before the walk finishes. Changing the camera never restarts a performance. During the street insert, Vale still holds the cup and tracks the moving pod.

`directScene` lowers these directions to typed calls on a `StageBuilder`. NimVM checks the same ownership transitions as the builder. Missing props, two owners, a release by the wrong actor and direction after an exit fail at the script. Position, timing and reach can depend on the take. Check them by sampling before delivery. A handwritten builder ends with `finishStage`.

For dialogue, supply `reading lines` once using the existing `ActorLine` array. A director can add `Vale.directs directAccent(1,1,Inflection.deny)`. Use `untilCue Tick(line.cueSample(onWord("now")))` for an exact action start or `Vale.picksUp broth, contact=Tick(line.cueSample(onWord("now")))` for exact grip lock. Allow half a second for the approach. See the [speaking grip test](../../tests/sculpt/stage_office.nim). The office itself is silent apart from Foley.

## Direct the hands

Give a left-handed role `leftDominant: true` in its `StageRole`. By default the dominant hand leads a two-handed reach and the supporting hand releases first. A director can switch the lead for a single action with `Vale.picksUp broth, bothHands, lead=leftHand`. Passing `leftHand` as the grip instead makes it a one-handed pickup. The cue and camera times stay fixed.

The approach shifts weight over planted soles, bends the knees and opens the fingers. The actor takes the weight of the prop after closing the grip. A set-down can flow directly into the next pickup or slide on the same work surface. For generic grips, the shared hand clears the first prop while the other relaxes. A hand in a loop needs a separate withdrawal. To have the actor pull back and start again, put a `pauseFor` between directions.

```nim
Corin.setsDown broth, cup
Corin.straightens journals, stack
```

For a slide, specify the width across the two outer faces in the actor’s lateral direction. The journals use 196 mm to account for the projecting spine. The default slide puts the right hand against a plane. The transfer path is an arc and does not search the set for obstacles. Use `stagePalm` with the fitted anchors to inspect the same hand mesh used in the render. The [office test](../../tests/sculpt/stage_office.nim) samples the journal envelope at 96 Hz, checks Vale’s fitted wrist speed and acceleration at 480 Hz, and rehearses a one-handed retake with three additional body fits. These checks cover the measured geometry and sampled times. Use the handle grips above for mugs. The generic round grip remains available for the earlier load studies.

## Rehearse and render

Run from the repository root. The probe only needs Nim and the local project dependencies. A second reading adds 12 frames of silence, moving the return without moving the preceding insert.

```sh
./sculpt test scene-walk
./sculpt test walk-through
./sculpt test staging
./sculpt test physical-intent
./sculpt test stage-cast
mkdir -p build/office
nim c -d:release --nimcache:build/office/probecache -o:build/office/probe examples/office/probe.nim
build/office/probe
build/office/probe 3.5
```

Use `import sculpt/stagecast` for picture. Bind each face and its outfit once with `bindStageCast`. Either an `Outfit` or a `GarmentStyleSpec` works. `rehearseStage` bakes the fitted body, tissue, trouser and sleeve simulation for one interval. `playStage` dresses and poses that take. `stageEdit` gives the existing CPU or GPU renderer an ordinary Sculpt edit. The example uses the GPU. See [the player](player.nim) for the office, lens choices and set dressing.

The player chooses `gpuDeliveryPreset(preview)` once before binding the actors. On the default Linux GPU build the full preset delivers 2304 × 960 from a 4608 × 1920 sensor with temporal uncertainty sampling, up to 16 samples per output pixel. The `--preview` option traces four samples directly at 960 × 400. Both keep level-two actors, the 24 fps clock, HIP denoising and cut-aware history. A proof is a fresh, settled pose with no preceding frames for temporal sampling. For a motion check use a clip.

Check `film/final.json` or `FRAME/01/final.json` for a proof. The full sensor reads `gpu-cinematic-2x` with `sampling` set to `temporal-uncertainty-v1`. Preview reads `gpu-native`. Both use the development GPU channel. The production reference channel remains separate.

Each render needs a fresh folder. The commands below use the RX 7900 XTX on the development host, Vulkan ray queries and OIDN HIP. Verify the selected GPU in the output manifest. The review script requires Python with NumPy and SoundFile, plus FFmpeg.

```sh
nim c --threads:on -d:release -d:sculptDevelopment -d:animWithGl \
  --nimcache:build/office/rendcache -o:build/office/player examples/office/player.nim
export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}"
export SCULPT_GPU="7900 XTX"
# Same head-on take in both modes
SCULPT_LOAD=head-on build/office/player build/office/head-on-full clip 453 573
SCULPT_LOAD=head-on build/office/player --preview build/office/head-on-fast clip 453 573
# Eight-second edit and a profile
build/office/player build/office/dynamic-window clip 417 609
SCULPT_LOAD=profile build/office/player build/office/dynamic-profile clip 417 609
for take in dynamic-window dynamic-profile; do
  ffmpeg -framerate 24 -start_number 417 -i "build/office/$take/film/%04d.ppm" \
    -c:v libx264 -crf 13 -pix_fmt yuv420p -movflags +faststart "build/office/$take.mp4"
done
# Earlier stop and desk studies
SCULPT_LOAD=broth build/office/player build/office/angles proof 0 99 257 438 567 620 666 927
SCULPT_LOAD=broth build/office/player build/office/insert clip 418 457
SCULPT_LOAD=broth SCULPT_OFFICE_INSERT=1 build/office/player build/office/desk clip 94 149
python3 -B examples/office/review.py build/office/insert
```

To reproduce the physical acting studies after building the player, choose a fresh parent directory. The comparison script requires FFmpeg with drawtext.

```sh
review=build/office/intent-review
mkdir -p "$review"
for load in light hot heavy; do
  SCULPT_LOAD=$load build/office/player "$review/intent-$load" clip 418 457
done
bash examples/office/compare_loads.sh "$review" "$review/physical-intent.mp4"
# Rehearse the current engine head-on and from the window approach.
for grip in front coffee broth; do
  SCULPT_LOAD=$grip build/office/player "$review/aside-$grip" clip 418 457
done
bash examples/office/compare_loads.sh "$review" "$review/side-reach.mp4" stance
SCULPT_LOAD=broth SCULPT_OFFICE_INSERT=1 build/office/player "$review/book" clip 236 276
ffmpeg -framerate 24 -start_number 236 -i "$review/book/film/%04d.ppm" \
  -c:v libx264 -pix_fmt yuv420p -crf 14 -movflags +faststart "$review/book.mp4"
```

The clip command accepts an absolute frame interval, with the end excluded. It bakes wardrobe once and resets camera history at the opening frame and each cut. The historical load and stance presets use marked walking to preserve their review intervals. The full `film` mode simulates continuously across cuts and calls `renderGpuFinal` with the cinematic preset. The review mix maps contact events to procedural sounds and uses the engine's propagation and stereo staging before trimming to the picture interval. The [historical capture manifest](../../evidence/office/capture.json) records the earlier native 960 × 400 survey settings for the pickup.

## Scope of this pass

- The tests cover changing the cup mark, a delayed return, moving only a camera cut, random-access replay, speaking while gripping and switching between a rack suit and a procedural training outfit. Wrist error measures the fitted bone endpoint. Check the finger surfaces against each new prop separately.
- Routes use directed floor marks and optional obstacle discs. Authors supply detours. Physical actions run in sequence. One actor can carry one prop at a time. The cup transfers through the desk. This study uses kinematic grips, with no fluid dynamics, steam or simulated finger pressure.
- The study starts with Corin inside the door and Vale already holding the book. The door, campus traffic and students are outside the scope of this blocking study. The exterior is a separate street set with a reversed forward axis. The sky, props, actor assets and wardrobe come from the project. Vale wears the rack's graphite suit and Corin wears an olive cardigan.
- The office test covers the scene compiler and its player. The separate Fountain reel compiler and the existing café screenplay remain independent entry points.
