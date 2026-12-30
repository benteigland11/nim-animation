# Breakwater

A six-wheel cab-over fire engine brakes on a wet container apron. The front
hubs fold behind the cab, the rear tanks unfold into legs and the
cab rises on a boom. A shutter rolls over each window as the helmet comes
up. After scanning the yard, the machine takes one step.

For the long-term shot, build order and acceptance checks, see [The continuous take](HORIZON.md).

## Mechanical density

Run `./sculpt show power-pack`. The [rescue equipment](services.nim)
builds one set of tools outside the exposure callback. A valve bank converts
shaft rotation to staggered linear strokes. Each pump rotor turns inside a
fixed casting. The cooling cartridges ride the existing [folding leaves](scales.nim).
Each cartridge has six sliding racks. Pass a local stroke to
`a.coolerCore(mount, service, width, height, depth, vent=stroke)`.
Zero closes the face. One telescopes three rows per side into separate
depth lanes, opening a central passage. The fixed frame and each moving
rack batch separately by finish. Fins on the same rack move together.

Give the stroke its own timing so the mechanism can work while its carrier
is stationary. The [drive schedules](banks.nim) stagger wrist and shoulder
relief through the hand plant and lift. After the stride, the chest shutters
reopen in sequence. Six sliding dust shields on each side retract to reveal
counter-rotating impellers. The shield return and the [lock sounds](rehearse.nim)
use the same seat time. Run `./sculpt test fold-bank` with the pinned baker to
measure all 1,524 racks against their own housings across the shot.

The standard build uses eight ports, 21 fins and ten vanes. Add
`-d:breakwaterMacro` to the player build for 13 ports, 44 fins and 16 vanes.
Both variants retain the same shot, clock, mounts and sound cues. At the
standing pose they contain 35,168 and 57,054 modeled pieces respectively.
The renderer receives 13,384 and 13,704 pieces after grouping rigid stock by
finish. Parts that move relative to each other always keep separate mounts.
The high-detail build carries 34,036 solids on those 1,524 racks, including
the two moving brass edges of each cartridge.

From the repository root, point `BREAKWATER_TAKE` to a baked rescue truck
take. Compare the same pose with and without batching. The CPU measurement
covers dressing only. It excludes the solver, setup and GPU.

```bash
./sculpt test power-pack
./sculpt test fold-bank
./sculpt test armor-clearance
./sculpt test sliding-deck
for density in '' -d:breakwaterMacro; do
  for count in '' -d:powerIndividual; do
    nim c -r -d:release -d:sculptDevelopment --threads:on $density $count \
      -o:build/power-study examples/breakwater/power_study.nim "$BREAKWATER_TAKE"
  done
done
```

## Direct the action

For the desert film, start with the [uncut wide master](#stay-in-the-wide-shot).
It holds a single 35 mm lens for all 295 frames. The hand, supporting
foot, helmet reveal and stride play together in the same frame.

The five-shot edit runs 295 frames at 24 fps (12.29 seconds). A single
35 mm tracking shot follows the approach, braking, hand plant and rise
through frame 155. The first cut reveals the visor at frame 156. The
camera moves wide at 189, follows the boot at 219 and returns wide at
237. The step lands at frame 240.

Start at `./sculpt show action-score`. The [action score](powerclock.nim)
compiles two versions of the same performance. The film lets the cab
hardware work under braking. The separate inspection gives it a camera
and more time. Both versions reach the brace with the same body pose
and the same actuators. Only the story version is used for the movie.

```nim
import sculpt/actionscore
type Angle = enum wide, close
const take = actionScore(24):
  shot wide:
    beat approach, 40
    beat brace, 8, 2
    beat push, 20, 15, 20
  shot close:
    beat settle, 12
static: doAssert take.push.frame == 68
```

A beat names its end. The numbers give its duration in output frames,
then the advances in the body and auxiliary tracks. Omit either advance
to run that track at normal speed. A zero advance holds that track.
`actionEdit` emits a cut only when the angle changes. `actionAt(t)`
returns the angle and both 48 kHz ticks. Choose the camera at the
nominal frame, then evaluate movement at each shutter time. Rehearsal
uses the same plan and lens position to spatialize sound, and writes
`edit.json` for the review script. Run `./sculpt test action-score`
to compare different hold lengths, invalid scores and cut boundaries.

## Brace on the apron

At 3.61 seconds the near hand plants beside the painted line. The cab
compresses over that arm, the roof opens and the arm pushes the cab up.
At 4.76 seconds the hand peels away. The camera keeps the palm, pavement
and rising shoulder in one view.

Run `./sculpt show ground-brace`. In [blocking](blocking.nim) a constant
`groundBrace` takes the world-space wrist mark and five source ticks for
reach, contact, maximum compression, release and return to free motion.
The wrist mark is one palm height above the floor. Sample `braceAt` on
the mechanism clock. Use its load to direct the cab and its engagement
to spread the fingers. After seating the wheels and boots, convert the
mark to the rig frame and pass the live upper arm, forearm and hand to
`fitBrace`. The optional arc bends the approach and departure around
obstacles. The two-link solver preserves the segment lengths. Check the
residual at contact because an unreachable target leaves a gap.

The bearing is a kinematic constraint. Chassis compression is authored,
and the pinned physics take still drives the underlying hinges. This
does not compute reaction forces or guarantee armor collision clearance.
The water burst uses the source contact tick. The [sound pass](rehearse.nim)
scores the plant and release once, outside the shutter loop. Run
`./sculpt test ground-brace` with the pinned baker to check the wrist,
elbow sockets, fingertip meshes, cab drop and boot drift.

## Roll from toes to heels

The far toe touches at movie frame 107.5 while the near palm is still
planted. At 114.3 the hand releases. The chest banks away as the near
knee swings out. Look for the far heel at 123, the near toe at 128 and
the near heel at 137. The stance is 79 cm deeper on the near side until
the step, which still lands at 240.

For each side, declare a constant `rollIn(lift, apex, turn, toe, heel, height)`.
Supply source ticks and metres. Evaluate `rollAt` for the approach, clearance
and rotation. A separate ground stop under each leg lets one wheel or boot
lift without raising its neighbour. Hand the measured support offsets to
the hip bearings. Direct the roll of the shoulders separately. The
[sound pass](rehearse.nim) scores four impacts, each at its own shoe.
The sand uses these same instants for spray.

For a fixed-camera check of the desert shot, run the following commands
after building the [desert player](#on-arrakis). Both views cover frames
84–155 with no cuts. Look for a gap at the supporting foot from the front
and check how far the cab travels while the hand is down from the side.

```sh
"$out/sand" "$out/take.json" "$erg/sounds.json" front "$erg/front"
"$out/sand" "$out/take.json" "$erg/sounds.json" side "$erg/side"
```

For a rolling support, choose the edge in boot space and its target in
the parent frame. `mount.plantOffset(edge, mark)` gives the horizontal
translation that keeps the edge fixed as the mount turns. In
[blocking](blocking.nim) the two bearings take up lateral travel and the
port boot sets the shared fore-aft translation. `GroundStop` sets height.
The toe leads the first spray. The rear edge drives the heel impact.

Check both axes at 240 Hz with `./sculpt test landing-gear`. A boot can
pass the floor test while skating horizontally. Inspect the dressed
rockers too, since the constraint pins the centre of the nominal edge.
After changing compression run the armor clearance check with the take.
The lower door needs room to pass the thigh on the rebound.

## Follow the parts

Watch the unbroken lift from 3.08 to 6.50 seconds. The near front wheel
folds back under the boom. Its light rolls onto its side and
settles onto the moving shoulder. The far windshield rises first while
the near door drops to the lower ribs. The thigh and shin tanks turn
around their own legs seven source frames apart. Follow one landmark at
a time when inspecting the [wide camera move](lenses.nim).

Use `./sculpt show socket-rail` and the [carriage plans](carriages.nim)
for parts that leave one mount and lock onto another. In one parent frame,
author an open rail through the clearance points and a separate rotation
track in degrees. Keep the plan constant. Pass the two moving sockets'
offsets from the first and last knots to `carriageAt`. The offsets are
translations in the parent frame. The track supplies the orientation,
including the final angle. Keep the same mount for the visible part and
all its trim. Follow both ends with actuators and use the first arrival
at progress 1 for the catch sound.

The routes choreograph rigid groups on the baked body. They do not solve
contacts between groups. Run `BREAKWATER_TAKE="$out/take.json" ./sculpt test socket-rail`
to include a sampled floor check of the dressed model. Inspect the open
silhouette, crossings and final locks separately. Run `./sculpt test landing-gear`
to check the banked axles and the step at solver frequency.

## Start with the truck

[Engine 240](appliance.nim) sets the cab sill, glazing, body width and
locker seams in road position. The numbered rear cab door rides on the
upper arm. The first equipment locker rides on the forearm and the
remaining pair ride on the leg. The windshield travels with the chest
rails. Keep these mounts alive through the entire shot.

Use `./sculpt show roll-up` for a single-wrap shutter. Declare the
`tambour` count, opening height, drum radius, stock thickness and seam
gap as constants. `slatAt` advances by guide distance so that each blade
turns only after it reaches the drum. The grille uses the same mechanism
inverted about Z. Draw the stripe in vehicle coordinates, clip it once
to each closed slat and keep the resulting mesh on that slat.

`./sculpt test roll-up` measures clearance between the bare slats
through the bend. Check trim, drum housings and clearance to the other
carriers separately. Review frames 0, 35, 50, 65, 88, 156 and 188 for
seams, premature reveals and windshield obstruction.

### Close the truck from above

Start the crane behind the truck. At frames 0 and 30 check the cab
number, lightbar, rear chevrons and the red deck between the ladder and
the hose load. There should be no view into the mechanism. Compare
frames 48, 60, 78, 112 and 155 to see where that equipment goes.

### Turn the roof into back armor

Watch the [deck](deck.nim) from the `aft` master. Follow the roof light
as it rises above the ladder, then the filler cap as its outer blade
slides past the shoulder. Each of the five loaded trays per side carries
a second, independently sliding pressed blade. The seven rear shutter
leaves turn their chevrons inward. The faceted spars on their reverse
faces lock into opposing diagonals along the spine.

Use `./sculpt show sliding-deck`. Pass four lifts and four slides to
`bed.fanAt(i, lifts, slides, offset, angle)` for five trays. A slide can
start as soon as its own gap is open. The other trays ride along until
their lifts fire. Lateral offset and rotation wait for all gaps to open.
Retract the boom first, shorten the deck before the main swing, then
roll the compressed chevrons around the heel once the ladder clears.
Stop short of full retraction to leave an exposed edge on each tray.
Size the lane for the entire payload, including handles on one face and reinforcement on the
other. Use a constant array of stops for the ribs, shared with the
[foley pass](rehearse.nim).

Run `BREAKWATER_TAKE="$out/take.json" ./sculpt test sliding-deck`.
The fixture limits rear overhang, height and tailgate reach in chassis space
so a clear but exaggerated swing fails too. It checks the loaded trays,
outer blades and shutters against each other every half source frame
from 32 to 114. The take adds both
assemblies against the dressed vehicle every half edit frame. It also
projects their mounted vertices through the `crane` and `aft` lenses at
the 7:3 delivery aspect to catch clipped tips during the overtake. Check
contact at the chassis hoists and internal linkage pivots separately.
Use `./sculpt test roll-up` for the locker slats and windshield.

## Stack the windshield

The road glass stays on the moving chest. Each of the six lights has
a fixed top strip and eight sliders. The outer light crosses in front
of the centre light and the quarter light folds behind it. Telescoping
arms hold the brows above the lanes.

Use `./sculpt show stack-guide` for a bank that fits under a header.
Measure down from the header along local −Y. The lower strips pull
out along +Z before they rise.

```nim
const glazing = stackGuide(9, 1.045, 0.009, 0.002)
let pose = glazing.stackAt(index, separate, lift)
```

Supply travel fractions in 0..1. The guide rejects lift until separation
reaches 1. Allow room for trim in the gauge. Breakwater mounts the wipers
on the last strip so they remain outside the stack. Use
`./sculpt test stack-guide` for bare stock and
`BREAKWATER_TAKE="$out/take.json" ./sculpt test armor-clearance` for glass,
trim and wipers against the assembled vehicle at half-frame intervals.
Parts sharing a rigid mount are treated as bonded.

Keep the actor's momentum in [blocking](blocking.nim). Specify distinct
stroke lengths in [deployment](deployment.nim) and use the same seats in
[rehearsal](rehearse.nim) for sound. For example, the corner retracts in
six source frames while the middle light takes fifteen. The exhaust
collars open from the top down. On the shins the quick locks catch
while the longer slides are still extending. With the pinned baker,
`./sculpt test fold-bank` measures the fitted sliders, collars and guards
relative to their mounts as well as the folding panels.

## Light the bodywork

Use `./sculpt show coach-paint` and [the foundry](foundry.nim). Set the
clear film on the base enamel, then apply the finish once before instancing.

```nim
import sculpt/[cinema, industrial]
let
  body = enamel(vec3(0.227,0.021,0.012),0.23,0.204,
                coat=0.98,coatRoughness=0.09).coachPaint
  trim = enamel(vec3(0.48,0.503,0.51),0.965,0.173).brushedStock
```

Both finishes compile for CPU and GPU through `dualSurface`. Use centred
unit stock before scaling. Edges are estimated where two coordinates
approach ±0.5. A deep chip removes the lacquer and exposes metal at the
same point. Brush lines follow local X. Use `turnedSteel` for a machined
face built in metres. The [dock](dock.nim) keeps the pavement in world
space and places bright windows between dark gaps. Rotate a curved part
through that pattern to judge the shape and width of the reflection.

Run `"$out/play" "$out/take.json" finishes "$out/finishes"` with the player
from the render instructions. This samples eight isolated frames without
preroll. Check the cab and slats at 0 and 32, arm at 74 and 96, visor at
185 and toe plate at 225. Inspect the window bank itself at 135 and 275.
For a full edit with the same shutter as `coverage` and 20 samples per
pixel, choose `polish`. Use a fresh directory for each comparison.

## Transform while rolling

Use `./sculpt show brake-run` for a tire stop on pavement. See
[Brake on the hand](#brake-on-the-hand) for the separate desert approach.
The [pavement approach](blocking.nim) starts at
10.8 m/s. Brake pressure starts rising at source frame 40. The front
opens with 2.55 m still to travel at frame 55. The brake releases into
the hand plant at source frame 76. Use `mechanismTick` to sample those
marks on the retimed edit.

```nim
const approachRun = brakeRun(10.8, Tick(40*2000), outrigger.touch,
                             Tick(4*2000), curvature=0.009, straight=4.5)
let roadState = approachRun.roadAt(t)
let spin = roadState.wheelTravel(lateralOffset) / tireR
```

The reference point is the middle of the rear tandem. The inside and
outside wheels travel different distances on the bend. Apply suspension
pitch and roll to the sprung body, then undo those offsets on the axles.
The two surface disturbances are authored responses sampled at each axle.
The rolling tracks are shading on the pan. Only the hand and feet deform
the bed. The camera starts ahead and the truck catches up under braking.
Use the scene clock for spray releases and measured edit speed for tire
sound. Rerun the sound rehearsal after changing the approach.

## Fit the moving shells

For a tapered casting, choose the two end widths, corner exponent, rim
depth and crown with a constant `pressProfile`. In [the foundry](foundry.nim)
the `die` template checks those values at compile time. Build the mesh once
with `pressedShell` and place it with local Z along its length. The wheel
arches instead sweep a rolled section around the axle, so the fenders
stay concentric with the tread as they rotate.

In [the rig](blocking.nim), keep the front hubs in their wheel wells
until the upper arms clear. `axleRise`, `axleReturn` and `sillClearance`
are constant tracks in chassis space. The near wheel folds back during
the hand plant. The far wheel waits for its door and running board.
From source frames 104 to 117 the rear sockets of the rising cab take
over position and orientation. After that the hubs ride with the cab.
For parts with a straight sliding stop, see the `slidePast` example in
[the clearance test](../../tests/sculpt/armorclearance.nim).

Run `BREAKWATER_TAKE="$out/take.json" ./sculpt test armor-clearance`.
Without a take the command only checks the primitives. The rehearsal
projects 74 groups of mounted vertices on candidate separation axes
every half frame. A positive gap proves separation at that sample.
A second check uses the loaded sand pose. It measures the upper arm,
grip, shoulder trim and fingers against all three wheels and guards on
the same side, including the deployed hub covers. A nonpositive result
needs inspection, especially for concave shapes.
The test excludes bonded skins, hinges against their own pins and tires
inside their own arches. Those arches use a radial fit. Small fittings,
cables and motion between samples still need a visual check.

### Check the whole assembly

The old cab filled the space the helmet needed to travel through. The
[cab](armor.nim) now has a front bulkhead, jambs and a lower crossmember.
The [head carriage](blocking.nim) lifts between the rails before it turns.
Check the crane angle at edit frames 128 and 144 to see both sides of the
opening as the roof folds away.

Use `import sculpt/clearance` on the loaded sculpture before rendering.
Choose a mount whose children should move clear of all surrounding parts.

```nim
const fit = clearanceProfile("/rescue/pilot", 0.003, joint="/rescue/neck")
let scan = art.scanClearance(fit)
for pair in scan.issues:
  echo frame, " ", pair.subject, " vs ", pair.obstacle, " ", pair.bound * 1000, " mm"
doAssert scan.issues.len == 0
```

The profile includes nested mounts and trim. It skips pairs inside the
subject and its contact with the named joint. Omit `joint` to check every
external piece. Missing mounts fail the scan. Use the full mount path,
since generated piece numbers can change between poses.

The scan rejects distant pairs with world bounds, then projects nearby
meshes onto separating axes. A bound above 3 mm certifies the requested
gap at that sample. Smaller values flag a pair for review. For concave
parts use `assemblyCrossings` with a group function to check for actual
triangle contact. This surface test alone can miss a fully enclosed part.

Run `BREAKWATER_TAKE="$out/take.json" ./sculpt test clearance-profile`.
The [rehearsal](../../tests/sculpt/armorclearance.nim) samples every half
frame and at 240 Hz through edit frames 105–180. It also restores the old
solid cab at frame 144 and requires an actual surface crossing. Sample
faster for a thin part that can cross the gap between ticks.

### Audit every moving assembly

Use `./sculpt show assembly-audit` for the engine and `./sculpt test assembly-audit`
for the comparison with an exhaustive surface scan. To audit the whole
machine on sand, use the same pinned take as the crane render.

```sh
nim c -d:release -d:sculptDevelopment -o:"$out/audit" examples/breakwater/audit.nim
"$out/audit" "$out/take.json" 0 588 "$out/parts.tsv" > "$out/hits.tsv"
python3 examples/breakwater/audit_report.py "$out/contacts.csv" "$out/hits.tsv"
```

[The rehearsal](audit.nim) first registers the motion of every mechanical
piece, including the trim. It removes the common body transform and uses
mount-local ordinals for generated stock so water droplets cannot shift
the roster. A change of order or a missing named part stops the audit.
Use immutable meshes. Parts that change mesh identity or stretch get
separate groups. Rigid pieces share a group only while their transforms
from rest agree at every registered pose within a tolerance of 0.00002
per matrix entry. A lock that seats again stays separate.

The second pass sweeps piece bounds and checks triangles between groups
until it finds the first contact for each group pair at that sample.
The optional two integers are inclusive half-frame indices. For parallel
work, split the range without overlap and pass the TSV files to
`audit_report.py` in chronological order. Each job registers the full
take, so group IDs agree. Regenerate the roster after a rig change.

The report gives inclusive ranges in **edit frames**, including repeat
contacts, the first two touching parts and a witness in body coordinates.
Look up the other members in `parts.tsv`. Start with transient contacts
between exterior panels. For example, inspect the roof canopy and boom
armor between edit frames 112 and 140. A pin in its seat and a panel
piercing another panel both produce surface contact. A solid enclosed in
another solid can escape this test, as can motion between samples. Use
the stricter clearance profile above to enforce specific gaps.

### Route the wheel linkage around the hand

Check the moving span as well as the hub. The old straight shaft cut
through the near forearm at frame 79 and the far forearm at frame 112.
In [the axle drive](armor.nim), each bracket stays on a cab rail.
A central ram and two stabilizers run from this bearing to the inner
face of the wheel. The hand has its own shoulder drive. Inspect the
side view with `axle-scout` through the final step. A wheel that looks
seated from the front can still hang off the back on a long rod.

With the take supplied, `armor-clearance` checks the actual shafts,
collars and pin separately against the palm, fingers, forearm and its
shutter. It samples both sides at 240 Hz through edit frames 65–124 and
at half frames elsewhere. The former shoulder-to-hub spans at the two known
crossings serve as collision controls. The test also bounds hub travel,
checks clearance against the solid cab and keel and verifies that the
full hub transform stays seated through the step. A positive separation
bound only covers the sampled times.

## Vary the speed of individual parts

Watch the roof as the cab starts to rise. The second rail starts after
the first and seats before it. The third and fourth outer blades take
four and twenty-four source frames respectively, while the whole rack
keeps turning. The [deck](deck.nim) shares those stops with the
[sound pass](rehearse.nim). Measure each stroke relative to its mount.
Changing just the start time leaves the speed of each stroke unchanged.

For repeated hinges, use `./sculpt show fold-bank`. Give the bank one
parent phase, then compile a relative effort for each leaf in mount order.

```nim
import sculpt/[folding,socketrail]
const vents = foldBank(3, vec3(0.7,0.1,0.024),87,14,gap=0.006).drivenBy(
  driveBank(0,1,0.75,[4'f32,1,3]))
let leaves = vents.foldAt(0.5)
```

Here the first leaf is still moving when the second hits its stop.
The weights are proportional to travel divided by speed. The overlap
sets how early each follower can start. Use a normalized 0–1 schedule
and sample the same leaf progress for lock sounds, since the last leaf
in the array can finish early. Reversing the phase retraces the same path.
See [the fitted banks](banks.nim) and `./sculpt test fold-bank` for checks
on active duration, travel and spacing.

### Catch timing regressions at compile time

Run `./sculpt show mechanical-rhythm` and `./sculpt test mechanical-rhythm`.
Import `sculpt/mechanical_rhythm` and check the same constants that drive
the poses and foley. The checks run in the Nim VM during ordinary builds.

```nim
checkRhythm(rhythm(minRatio=4,requirePass=true),gateSlides,edges,ribLocks)
checkInterlock(railLifts,railSeats)
checkActivity(story.plan,39,story.rise.frame,0,
  @gateSlides & @railSeats & @edges & @ribLocks)
```

- `checkRhythm` grades each named bank separately. It accepts powered
  folds, arrays of rams, actuator cascades and both directions of a shuttle.
  The default longest stroke takes at least twice the shortest. At most
  half the starts or stops can cluster in any 2.5% of the bank span.
  One slow outlier cannot hide identical followers. By default, at most
  two thirds of strokes may be within 2.5% of the same duration
  (`maxSimilar` and `clusterWidth`). Interior gaps may occupy at most
  10% of the span. Tune `minRatio`,
  `maxCluster`, `clusterWidth` and `maxGap` for the mechanism. With
  `requirePass`, a follower must start later and seat earlier, by more
  than the cluster width on both ends. Leave intentional unison alone.
- `checkInterlock` pairs each lift with its slide. The slide may start
  on the lift's seat. Other lifts can still be running.
- `checkActivity` samples source-clock rams on the edit's frame boundaries,
  including both endpoints. The fourth argument allows a number of
  consecutive unchanged frame intervals. Choose the intended action
  range and include just the mechanisms meant to carry it. A camera move
  or an advancing auxiliary clock cannot mask a held source.

These are local travel times. A longer stroke can also cover more distance.
The checks cannot tell how big the motion looks through the lens. Breakwater
also samples its hinge reach and braking handoff at compile time. Keep the
dressed clearance tests and review the shot for occlusion and physical weight.

## Drive into a hard stop

Run `./sculpt show ram-stroke`. For a part that slows to a gentle stop
when it should hit steel, give it a pressure ramp followed by a constant
stroke speed. Keep the weight transfer smooth in [blocking](blocking.nim).
Declare the stops on individual parts in [deployment](deployment.nim).
For example, the ankle lock drives home over source frames 185–197.
The shin plates snap shut while the boot eases into the sand. The lock
and the plant share a contact frame without sharing a velocity curve.

```nim
const rod = ramStroke(seconds(1), seconds(1.25), runUp=0.2)
let extension = travel * rod.ramTravel(now)
let flex = travel * 0.6 * rod.seatKick(now, frequency=4, damping=9)
if rod.ramSeated(before, now):
  # Emit the latch once on the sound clock.
  discard
```

Apply `flex` to the yielding mount. The stroke stays in [0, 1].
The recoil scales with the incoming speed, so shorten a stroke with care.
This is a directed response for the visible mechanism. It does not solve
pressure, contact forces or linkage clearance.

The [roof rig](deployment.nim) uses three pitch strokes and a separate
slide for each powered sleeve. Their stops also trigger the recorded
hardware in [rehearsal](rehearse.nim). Keep the camera on its own clock.
Keep the lift on one continuous `actionScore` beat. To stagger the
hardware, change a stroke in `armorDrives` or its delay on one side.
A pause on the primary clock slows every limb. Put recoil on the
plate relative to the shoulder so the wrist continues on its arc.
`./sculpt test ground-brace` checks the mounted plate against the arm,
the final ankle travel and the planted foot. Run the dressed checks
again after changing either clock.

## Stagger the catches

Run `./sculpt show indexed-feed`. The [carriage plan](carriages.nim) compiles
each side's release, catch, restart and seat into a Sculpt track. For
example, the near lamp runs from source frame 68 to 75, waits at 48%
travel, resumes at 79 and seats at 86. While it waits, its turn holds too.
Socket offsets still follow the parent. The opposite windshield starts
as the lamp resumes. The [edit clock](powerclock.nim) maps the lift onto
98 screen frames. The camera and the hoist keep their own screen-time motion.

Use the same mechanical stop for the picture and sound. This bank has six
independent strokes, each starting one source frame after the last.

```nim
import sculpt/socketrail
const locks = pawlBank(6, seconds(74/24), seconds(5/24), seconds(8/24),
                       seconds(3/24), seconds(1/24))
for stroke in locks:
  echo stroke.opening(seconds(90/24))
  echo stroke.lockedBetween(seconds(89/24), seconds(90/24))
```

The arguments after count are first start, opening duration, dwell,
closing duration and stagger. Read `opening` at shutter samples and
`lockedBetween` once per simulation step. Set `BREAKWATER_TAKE` to the
take path and run `./sculpt test indexed-feed` to measure the actual 12
canopy panels, 16 telescoping wrist plates and 10 helmet vents relative
to their parent meshes. The test also measures overlap on the ten main
rails. It excludes seated parts, holds and motion inherited from parents.

The [sound pass](rehearse.nim) writes 240 Hz controls and one-shot
contacts as 48 kHz ticks. The [mixer](mix.nim) uses the Sound Design
Department's mechanical recordings for the motors, catches, air and
impacts. A [V8 engine](truck_engine.nim) follows the approach envelope.
The sampler varies speed with load, pans from the camera and applies
reflections before mastering. See `sound-audit.json` for peak, loudness
and 20 ms comparisons with a recorded slam and motor. For publication,
check source credits in the local mechanical pack. Some older entries
lack individual attribution.

## Divide the front

Run `./sculpt show panel-peel`. The [front plan](fascia.nim) compiles
18 powered parts per side. Eight fins and two latch shoes fold off each
service door. Each lamp carriage carries a brow, cheek, apron and two
projectors. The bumper corner stays with the winch. Two side panes peel
away from each windshield before its seven shutters cover the glass.

Use `panelPeel(start, clear, seat, hinge, withdraw, dock, turn)` in a
constant plan. Supply increasing times in seconds, a hinge point in the
mount's local frame, two offsets from that point in metres and angles in
degrees. At `clear` the skin has translated and can begin to rotate.
Multiply `peelAt(t)` by the closed mesh pose. Attach trim to that child
and drive the piston between its moving socket and the parent. Use
`seatedBetween(previous, t)` once per sound step at `pivotAt(t)`.

The chassis uses `mechanismTick`. Sample the smaller drives from the
auxiliary track in both [armor](armor.nim) and [rehearsal](rehearse.nim).
The lights open as the hand braces at frames 88–96. Follow the bumper
and window edges through the transfer at 120–125 and watch the shutters
as the suspension compresses at 140–147.
The roof booms sweep in turn as the machine settles after the step.

Run `BREAKWATER_TAKE="$out/take.json" ./sculpt test panel-peel` to check
the dressed parts against their moving parents. The test looks for
independent motion on every frame interval in those three passages.
It also tracks the two nozzle tips relative to the cab from frames
257–291 and checks that they reach full sweep in turn. Watch the lift
as well. Travel in 3D can be hidden by another panel.

## Open the grille

The [guided hoist](crosshead.nim) runs in the wide shot. For the
following auxiliary frame numbers use the inspection edit. Follow the striped
bridge as the grille clears. The two pins withdraw four frames apart.
The twin rams raise the upper cradle 229 mm over frames 93–113. The
lower eyes take the place of the upper eyes. The pins seat at frames
121 and 125, just before the wide lift. The approach diesel fades
during braking. Only the new hydraulic sequence drives the lift sounds.

Run `./sculpt show pinned-slide`. Declare one [interlock](hoist.nim)
per pin, with a shared departure and arrival. `pinnedSlide` takes a
stroke, penetration and extra clearance in metres, then six times in
seconds. Keep these plans constant so a premature start or early
insertion fails during compilation. Use `slideAt` at shutter times and
sample its travel and withdrawal again for actuator speed and impacts.
The mesh includes a 3 mm nose on the shank. The 48 mm withdrawal margin
leaves 45 mm of free space. `./sculpt test pinned-slide` checks both
rows of machined eyes, pin travel and rod engagement. This is a
kinematic interlock with authored timing. It does not simulate oil
pressure or solve structural forces.

### Bench pump

The earlier [pump](gearbox.nim) remains a separate test fixture for
gears, springs and service loops. The film calls `liftBay` instead.
The fixture mounts on the moving cab. The two doors lift,
slide apart and turn away. A 36-tooth driver spins a fan and two 18-tooth
pinions. Each pinion carries a crank pin 72 mm off centre. The connecting
rod stays 224 mm long while the slider travels 144 mm along its guides.
The hinged grilles on the arms reveal smaller copies of the gear train.

```nim
import sculpt/gearwork
const pair = gearCrank(36,18,0.014,0.072,0.224)
let ring = spurRim(pair.driver,pair.pitchModule.float32,0.192,0.064,0.00058)
let sample = pair.crankAt(0.5,0.0,0.0)
echo sample.centre, sample.rotation, sample.pin, sample.slider
```

Use metres and radians. Bearing locates the pinion about the driver and
index locates its crank pin relative to tooth zero. Keep the angle unwrapped
to detect reversals on the sound clock. The gears and rods use analytical
kinematics. The dials follow a directed pressure curve. The baker does
not simulate individual gear contacts or hydraulic pressure.

In the story, movie frames 40–74 play the auxiliary grille cycle
from 55 to 127 while the main body advances from 40 to 67. The hand
plant and rise span 82 display frames. Movie frame 156 reaches source
frame 129. The visor and shift each get eight additional display frames.
From movie frame 219, body cues play 43 frames after their source time.
Use named marks in code so changes to this timing propagate.

The [pump tooling](gearbox.nim) uses `sculpt/asset_craft` for both rigid
and deforming parts. `machinedSleeveMesh` takes a specification, bore
radius, outer radius, length, bevel and flute depth in metres. It revolves
a hollow profile about +Y. Mount it with a quarter turn about X for a
forward-facing bezel. The return springs use the measured space between
seats minus one wire diameter. The assembly checks spring travel at compile
time. `./sculpt test machined-sleeve` checks the bore and channel dimensions.

Run `./sculpt test gear-crank` to check tooth profiles over one pitch,
rod closure, the fitted parts throughout the insert and both speed joins.
This is a sampled check. Inspect the remaining trim and clearances in the render.

## Photograph the pump

The player keeps the historical `pump` command for the three-second
insert. The camera arcs from the wet doors to the nearer locking pin. The [lighting rig](bay.nim) follows the
cab and replaces the wide shot’s dock lighting during this insert. A cool
overhead bank and a warm side strip produce moving highlights on the
bevels. The camera changes focus as the doors clear. The exposure uses
a thin lens. Run the player with `study` for ten stills before the
more expensive `pump` pass.

- Use [industrial](../../src/sculpt/industrial.nim) with
  `./sculpt show service-hose`. Supply two fittings, a preferred bow
  direction, a cut length, an outer radius and a minimum bend radius in
  metres. Use `fittingFrame` to swivel ferrules. The circular arc has
  prescribed length. It does not simulate internal fluid, gravity or
  collision. Test reach at both ends of the stroke.
- Apply `turnedSteel` to metre-scale parts around Z, `sandCast` to
  castings and `chippedPaint` to normalized panel faces. These materials
  lower to CPU and GPU code from one declaration. Paired surfaces that
  use neither texture coordinate can shade signed cap coordinates.
- Use the optional `spurRim` bevel for recessed face edges. The working
  tooth section stays at the original pitch. `gateKick` adds a damped
  rebound after each stop. The sound pass samples the carriage speed
  including rebound, with a separate impact per door. Spray is transient
  and excluded from the fitted hardware count.

Both `master` and `pump` sample each frame at three shutter times,
seven samples per pixel per time, with a 78-degree shutter. Both use
the resident GPU tracer and HIP denoising. The faster `film` mode uses
one shutter time with the overlapping GPU pipeline. Pump review produces a 2520 × 1080 master and a
1680 × 720 review with matching sound. [Print settings](print_pump.nim)
operate on cached display frames, adding corner falloff, cooler shadows
and horizontal diffusion. They cannot recover clipped HDR highlights.
Both reviews read unmodified exposures from `film/` and write to `print/`.
Running the review again always starts from the original frames.

## Photograph the whole machine

The edit follows the cab and interlock through a continuous wide lift, then
moves close as the visor comes up. Two strip lights sit outside the camera
move on a helmet mount. Check both edges of the frame as the camera
passes the axis. Focus is offset 66 cm from the helmet pivot toward the
machined optical housings. The grille and helmet carry the same unit number.
The jaw linkages and scan rings follow the original pose clock, so the
same performance continues after cutting back to the wide.

## Rebuild

Use the development GPU channel. See the [pinned baker](../../physics/README.md)
and [GPU setup](../cafe/YOU_QUIT.md#gpu-render). The commands assume the
local Linux OIDN build, a 7900 XTX, NumPy, SciPy, SoundFile, pyloudnorm and FFmpeg.
Run from the repository root with a fresh output directory.

```sh
out=$(mktemp -d)
echo "$out"
export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}"
export SCULPT_GPU="7900 XTX" OPENBLAS_NUM_THREADS=1
nim c -r -d:release --nimcache:"$out/plan-cache" -o:"$out/plan" \
  examples/breakwater/machine.nim "$out/plan.json"
build/rigid/bake "$out/plan.json" "$out/take.json"
nim c -d:release --threads:on -d:sculptDevelopment -d:animWithGl -d:sculptRayQuery \
  --nimcache:"$out/cache" -o:"$out/play" examples/breakwater/film.nim
"$out/play" "$out/take.json" proof "$out/angles"
"$out/play" "$out/take.json" master "$out/master"
nim c -r -d:release --nimcache:"$out/plan-cache" -o:"$out/rehearse" \
  examples/breakwater/rehearse.nim "$out/take.json" "$out/master"
bash examples/breakwater/review.sh "$out/master"
```

### On Arrakis

[The desert player](erg.nim) stages the same five angles on the Arrakis dunes.
The tires approach on a level pan. The hand and boots push into two patches
of loose sand. To move the action onto a slope, solve the supports against
that slope first.

Run the setup through the bake above, then use these commands in place of the
harbor player and review. Keep the same take when changing only the light,
sand or camera. Rehearse first so the image and sound read the same impacts.

```sh
erg="$out/erg"
mkdir -p "$erg"
nim c -r -d:release --nimcache:"$out/plan-cache" -o:"$out/rehearse" \
  examples/breakwater/rehearse.nim "$out/take.json" "$erg" sand
nim c -d:release --threads:on -d:sculptDevelopment -d:animWithGl -d:sculptRayQuery \
  --nimcache:"$out/erg-cache" -o:"$out/sand" examples/breakwater/erg.nim
"$out/sand" "$out/take.json" "$erg/sounds.json" scout "$erg/look"
"$out/sand" "$out/take.json" "$erg/sounds.json" film "$erg"
nim c -r -d:release -d:breakwaterDesert --nimcache:"$erg/mix-cache" \
  -o:"$erg/mix" examples/breakwater/mix.nim "$erg"
python3 -B examples/breakwater/mix.py "$erg"
nim c -d:release --nimcache:"$erg/print-cache" -o:"$erg/print" examples/breakwater/print_pump.nim
"$erg/print" "$erg/film" - 0 294 | ffmpeg -v error -xerror -framerate 24 \
  -f image2pipe -c:v ppm -i - -i "$erg/rescue.wav" -c:v libx264 -crf 15 \
  -vf "scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1" -pix_fmt yuv420p \
  -colorspace bt709 -color_trc bt709 -color_primaries bt709 -c:a aac -b:a 192k \
  -movflags +faststart "$erg/Arrakis.mp4"
```

Use `./sculpt show sand-wake` for the wind controls. Sample the moving socket
at release, then leave each cue in world space. Add `wind.grains(ctx.seconds)`
to the stage and append `wind.dustGlsl()` to the GPU material source for the
fine dust along the camera ray. The `sandPacked` finish rides with each panel.
Compare scout frames 87 and 94 for the palm strike, 185 for the worn metal,
and 244 through 294 for the last step and clearing dust.

#### Stay in the wide shot

Use `story.plan.singleAngle(wideMaster)` to keep a moving camera through
every beat of an existing edit. It preserves both clocks, including holds,
and keeps the temporal history continuous. The [camera](lenses.nim) follows
the approaching truck, backs away for the arms and lets the foot step into
the foreground. Keep the listener on the same plan as the picture.

Use the binaries and variables from [On Arrakis](#on-arrakis). Give this
take its own folder. Rehearse with `wide` so the sound pass writes one
shot and uses the same camera position for every impact.

```sh
wide="$erg/wide"
mkdir -p "$wide"
"$out/rehearse" "$out/take.json" "$wide" wide
"$out/sand" "$out/take.json" "$wide/sounds.json" wide-scout "$wide/look"
# Optional side view of the arm passing the wheel, separate from the edit.
"$out/sand" "$out/take.json" "$wide/sounds.json" axle-scout "$wide/axles"
"$out/sand" "$out/take.json" "$wide/sounds.json" wide "$wide"
"$erg/mix" "$wide"
python3 -B examples/breakwater/mix.py "$wide"
```

For the print command above, read frames 0–294 from `$wide/film` and
sound from `$wide/rescue.wav`. Check `$wide/edit.json` for one half-open
range from 0 to 295. Inspect the wrist at 114, roof at 123 and boot at
240. Use `film` and the `sand` rehearsal for the five-shot desert cut.

#### Compare continuous camera moves

Run `./sculpt show camera-passes` for the [five camera tracks](lenses.nim).
Each uses a fixed lens on a 24 mm gate. The move starts on the first
frame of the approach and continues through the step. Use the original
`wide` as a control.

| Master | Lens | What to watch |
| --- | --- | --- |
| `skimmer` | 24 mm | Track beside the tires, let the hand strike in the foreground and cross the nose as the boot lands. |
| `crane` | 30 mm | Lift from the rear quarter to see the arc in the sand. Descend into a frontal view as the chest unfolds. |
| `ridge` | 60 mm | Watch the right knee on the opposite flank and push in to the eyes after the rise. |
| `aft` | 34 mm | Follow the shutter blades over the heel and see the guards seat on the back through the step. |
| `pursuit` | 32 mm | Overtake the unfolding truck, dive to the braking hand and rise to the visor as the step closes the gap. |

The scout shows the five views at the same fourteen timestamps.
The folders `01` through `05` follow the table order. Compile the players
as above. Pass the same name to rehearsal and playback to keep the
listener on the selected rail.

```sh
"$out/sand" "$out/take.json" "$wide/sounds.json" rail-scout "$erg/angles"
for angle in skimmer crane ridge aft pursuit; do
  dir="$erg/$angle"
  "$out/rehearse" "$out/take.json" "$dir" "$angle"
  "$out/sand" "$out/take.json" "$dir/sounds.json" wide-review "$dir" "$angle"
  "$erg/mix" "$dir"
  python3 -B examples/breakwater/mix.py "$dir"
done
```

For `pursuit`, compare the clearing roof at 54 and 72, the fingers
at 87 and 101, the boot at 125 and the eyes at 294. Keep the sand
under the hand in frame through braking. The single lens pushes
past the legs on purpose after the wide. Run
`BREAKWATER_TAKE="$out/take.json" ./sculpt test sliding-deck` to check
the whole vehicle through frame 210 and the helmet during the push.

Use the streaming print command above for each directory. The review
preset delivers 1400 × 600. Substitute `wide` for `wide-review` in a
fresh directory for 2520 × 1080. Verify one shot in each `edit.json`
and 295 distinct frames in each movie before clearing the raw frames.

The compile-time `masterRail` declarations use absolute edit frames.
Overlap moves for a continuous arc. The camera follows the road and
coasts through braking independently of suspension travel. Check the
dunes along the sightline on the approach, the palm at 86–96, the toe
at 107–114, roof clearance at 125–132 and the final frame. The long
lens deliberately leaves the feet behind during its final push.

#### Brake on the hand

On the apron the hand pins to its mark. In the desert the partly unfolded
truck carries 80% of its 10.8 m/s approach speed into the palm strike.
Use `./sculpt show skid-brake` for the [two-stage stop](loose_sand.nim)
and `./sculpt show skid-catch` to let the chassis swing past a planted hand.
Declare both motions on the edit clock. The entry speed is a fraction of
the full approach speed.

| Edit frame | Action |
| --- | --- |
| 49 | The tires start braking. |
| 86.6 | The palm meets the sand at 8.64 m/s. |
| 95.6 | The hand locks after a 1.62 m sweep. The approach still contributes 2.88 m/s as the cab rises. |
| 100.6 | The approach ends. The rising linkage keeps moving. |
| 107.5 | The right toe lands while the chassis turns at 16.4 degrees per second. |
| 113.5 | The boot stops the turn at 28.4 degrees. The hand is still down. |

`skidCatch` takes the brake, pad lock tick, grip ramp, brace mark and pad
turn in radians. The grip has its own stopping distance. `catchAt` matches
the chassis speed at touch and holds the world target after lock. Use
`targetOffset` for the hand, `velocity` for displaced sand, and the
`chassis` sample for vehicle travel and rotation. Confirm the measured
wrist path in `./sculpt test sand-bed` with the baked take.

The rigid arm still uses the source clock. Find touch from the score
on the 240 Hz sound grid when retiming the shot.

`skidAt` integrates the longitudinal pressure profile. The signed lateral
arm times the pad's share of deceleration gives yaw torque per unit mass.
Divide by the square of the radius of gyration for angular acceleration.
The tire response supplies the initial resistance. In sand the boot takes over the last part of the turn.
The driver chooses the impulse split (56% through the hand here), inertia
and grip delay. The sand height field does not estimate them.

Turn the root first. Transform the travelling hand target back into the
body frame before solving the elbow. Use `./sculpt show sand-sweep` to
launch packets from successive positions of the sliding heel and finger.
Use the palm's world speed and load for the scrape. The near edge of
the forearm locker retracts up its rail as the cab swings over the pad.

Run `./sculpt test skid-brake` for a mirrored lever and a centred control.
Set `BREAKWATER_TAKE="$out/take.json"` for `./sculpt test sand-bed` and
`./sculpt test armor-clearance`. Check the moving bearing against its own
target during the slide and the fixed mark after it stops. Inspect the
groove, bank, and settling grit in the wide view and the `hand` camera.

#### Stand over the right boot

Use `./sculpt show turn-catch` to carry rotation into a step. See
[the contact clock](loose_sand.nim) and [the ankle slides](blocking.nim).
The machine faces +Z, so its right leg is the port assembly on the
viewer’s left in the front view. The boot swings out past the folded tire
and reaches 2.12 m farther forward. The knee loads before the hand lifts.
The body then follows the shoe as the trailing leg folds underneath.

Declare `turnCatch(brake, start, toe, seat, carry)` on the edit clock.
Start at hand lock and choose a toe strike at or after the end of road
travel. Here 32% of the angular speed at hand lock survives to toe strike.
The foot absorbs it over six frames. The contact clock calls
`checkHandoff(handCatch,recovery,contactTick(outrigger.release),minEntry=0.8,minCarry=0.30)`.
This checks that the hand takes at least 80% of approach speed into the
slide, locks while the chassis is moving, and stays down until toe strike.
The toe must receive at least 30% of the yaw rate at hand lock.
The timing and carry are directed.
The model integrates the angular speed to preserve a continuous heading.

Apply `turnAt` to the same skid sample that drives the hand. Rotate the
shoe by the remaining angle around the chassis turn centre and cancel the
body’s forward motion there. This holds the centre tooth while the heel
rolls down through the last 0.9 degrees of splay. Both toe corners hold
from heel contact onward. Derive the plant sound and sand fan from the same toe cue.
Check frames 101, 107–114, 123 and 132 in the wide shot. Run
`BREAKWATER_TAKE="$out/take.json" ./sculpt test sand-bed` to check the
loaded wrist, boot drift through the end of the film and residual prints.

#### Press into loose sand

Run `./sculpt show sand-bed`. The two `const` beds in [loose_sand.nim](loose_sand.nim)
use finer spacing under the fingers than the soles. Set a level datum at Y = 0.
Use `openBed` on the surrounding flat mesh before caching the set. Allow an
undisturbed border wider than the surrounding triangles and the piled sand.
Clear loose stones from the depression or place them at the sampled height.

1. Direct how far the support gives under load. Here `inSand` feeds the
   descending wrist target to the arm solver and lowers the stance under
   the boots. The original rigid replay still drives the mechanism.
2. Use `onSand` to bake the finger and toe responses at 240 Hz. Use
   `sandPress(piece)` for the mounted claw, locker, boot and guard triangles.
   For a simple prop, `sandPress(pose, size)` accepts an oriented box.
   Pass the contacts to `bakeSand` on the **edit** clock. A fraction of the cut
   compacts, and the rest moves to open edges. Steep faces slide when the
   contact withdraws. Check the print from a low angle after the dust clears.
3. Use `sandHeight` for queries and `sandMesh` at each shutter time. Regenerate
   the sand replay when the blocking or timing changes. Multiple cameras
   can sample the same replay out of order.

The depth is directed. This local height field does not feed resistance
back into the rigid solver. Airborne particles are a separate visual pass.
Bake the directed grain landings with `landOn` after the ground replay.
Aim `sandFan` across the lip and vary the height around it to leave the
near fingers visible. For the low camera study and the measured replay test,
use the same setup as above.

```sh
"$out/sand" "$out/take.json" "$erg/sounds.json" hand "$erg/hand"
BREAKWATER_TAKE="$out/take.json" ./sculpt test sand-bed
```

### Render the story quickly

Substitute `coverage` for `master` in the player command above, and use
a fresh output directory for all three commands. This shoots all five
angles at 2520 × 1080 with one shutter sample and ten samples per pixel
through the overlapping GPU pipeline. Fast movement appears sharper.
Use `master` for three shutter samples throughout. Neither version cuts
to the grille.

For just the lift, substitute `lift` for `master` in the player command,
use a fresh directory for that take and pass `lift` as the second argument
to `review.sh`. Both full and lift reviews write `Breakwater-Lift.mp4` with
the corresponding 164,000 stereo samples starting at tick 148,000.

After an interrupted master, run
`"$out/play" "$out/take.json" resume "$out/master"` using the same
binary and take. The renderer checks the manifest and replays from
the last camera cut to rebuild denoising history before writing the
first missing frame. The manifest checks render settings and device,
so use a fresh directory for any scene, player or take changes.

For a full-resolution review of just the grille, use these commands in
place of the master render and its sound and review commands. The insert
keeps its original frame numbers and sound timing.

```sh
"$out/play" "$out/take.json" pump "$out/pump"
nim c -r -d:release --nimcache:"$out/plan-cache" -o:"$out/rehearse" \
  examples/breakwater/rehearse.nim "$out/take.json" "$out/pump" pump
bash examples/breakwater/review.sh "$out/pump" pump
```

The proof surveys 24 frames at 896 × 384. Use `check` in a fresh folder
to time the first three visor frames at master settings. Check the device,
`gpuResident/ray-query-v2`, three slices and OIDN-HIP in `film/final.json`.
See [Vulkan prerequisites](../sculpt/AUTHORING.md#vulkan-ray-queries).
For a faster full edit, use `film` as the second player argument for
1568 × 672 at eight samples. Review writes Breakwater.mp4,
Breakwater-Mobile.mp4 and Breakwater-Lift.mp4.
The phone version preserves the widescreen crop.

## Follow a moving assembly

The fourth cut reuses the baked third take. Follow the
striped roof booms from the brake to the shoulder lights. [Deployment](deployment.nim)
defines the hoist, fan and seating angles with compile-time tracks. The
left assembly starts four frames later. [Hardware](hardware.nim) attaches
each three-stage rail to the moving cab, then mounts hoses, spring
dampers, latches and an articulated nozzle on the rail. The sound pass
reads the same poses to drive the sliding bearings and catches.

The chassis absorbs 37 cm of travel at frame 201. Both leg chains receive
the opposite offset before the ground solve, preserving planted feet. The
outer rails dip and rebound after the hit. The torso still follows a
directed suspension curve and the existing horizontal pendulum model.

Run `./sculpt test fold-bank` with the pinned baker. The dressed-model
check groups parts by their actual leaf mount and compares each leaf axis
with the line to its neighbour at movie frames 0, 171 and 294. A bank moving
rigidly as one unit cannot pass this check. It also samples the nozzle
pivot every tenth of a frame and tests the chassis compression.
The second cut rendered fixed strips on the four radiators, despite its
specifications counting 36 movable blades there. The third cut drives
all four from the radiator bank. Body geometry counts exclude the set,
spray and sparks. Hoses and fittings have no collision bodies of their own.

## Folding armor and weight transfer

The fourth cut uses eight constant [bank descriptions](banks.nim) for 232
moving leaves. The original rigid take still supplies the nine driven
hinges. Each shroud, shutter or cooler uses its own deployment phase.
For example, a designer can change the wheel covers from 18 to 24 leaves,
recheck the outside radius and replay the same motion. Update the fixture
count if adopting a different design.

```nim
import sculpt/folding
const blades = foldBank(18,vec3(0.058,0.174,0.032),29,6,
  lag=0.62,gap=0.006,radius=0.178,travel=0.168)
for leaf in blades.foldAt(0.5):
  echo leaf.pose.translationPart
```

Specify metres, degrees and phase from zero to one. Each centred leaf pivots
about local X. The solver projects the full thickness and span as it tilts.
It moves row neighbours down the rail and ring neighbours out from the hub
to keep a gap. The backing sheet is local Z = 0. Trim must fit inside the
box. Check the outer travel limit, rims and other assemblies independently.
There is no global intersection search. Run `./sculpt test fold-bank` for
corner tests, including a deliberately undersized ring.

The pressure targets in [blocking](blocking.nim) drive a fixed-height
linear inverted pendulum. Pressure moves from double support to the left
boot at frame 164 and back to a weighted combination of both boots at 197.
The bounded solution anticipates lift-off, shifts the chassis about 62 cm
left by frame 180 and carries it forward after landing. The rig blends this
motion in over frames 110–138 as it stands up. A sliding bearing reorients
each thigh from the solved knee towards the hip. This is a directed model
of centre-of-mass motion with prescribed support timing, without a full-body
mass or contact-force solve. The test compares independent 240 Hz pendulum
integration, reversed direction and planted-foot drift.

The audio pass emits a latch when each of the 108 wheel and 14 window
leaves reaches its stop. The five cameras and 48 kHz sound share the 295-frame
edit. Rehearsal scores each pin reseating once. The review script checks
frame uniqueness and audio peaks, then writes preview.jpg.

## Direct another take

- [Machine](machine.nim) uses a constant rigid plan. The mirrored declaration
  expands to paired legs and arms, with a four-frame delay on the right arm.
  The 10 bodies, 9 hinges and 42 drive cues are checked at compile time.
  Rebake after changing the plan.
- [Blocking](blocking.nim) places the solved chains on moving bearings.
  Each sample projects six oriented wheels and two sole boxes onto the
  ground normal. The lowest support sets the root height. The planted ankle
  fixes longitudinal position after deployment. See `./sculpt show landing-gear`.
- [Foundry](foundry.nim) spans moving sockets with unit-length cylinders
  via `strutFrame`. [Armor](armor.nim) attaches the visible parts. [Patina](patina.nim)
  samples wear in part space and wet pavement in world space.
- [Lenses](lenses.nim) supplies camera positions to both the renderer
  and the [sound pass](rehearse.nim). Regenerate the cue sheet when cameras
  or motion change. Motor levels follow relative movement. The first sole
  contact uses the support transition, while latch, ignition and step cues
  use authored timing. Impact strengths are sound design choices.
- The baker handles powered hinges. The truck path, moving bearings, support
  timing, stride, hand articulation, spray and spark events are directed.
  The ground solve assumes a level floor. It does not enforce dynamic balance
  or collision clearance between detailed armor panels.

## Check the performance

Run `./sculpt test landing-gear` with the baker installed. The rehearsal
independently checks the tire bottoms and all sole corners at every solver
step, verifies the 1.24 m stride and tracks the planted ankle from frame
127. It also repeats the bake with a 1 N m boom torque limit. At frame 126
the powered cab rose 2.75 m higher relative to the keel in this take.
The moving ankle lifted 0.43 m. Inspect movie frames 95, 109, 123 and
165 for clearance and 227, 244 and 294 for lift, impact and recovery.
