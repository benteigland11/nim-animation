# Breakwater · the continuous take

**Goal.** In a single 12–15 second moving shot, a familiar rescue truck brakes
on loose sand, unfolds under load, catches itself on one hand, then takes a
deliberate step through its own dust. The camera can come down to the level
of a finger and rise with the shoulder without hiding a handoff. Leave time
at the end for the last locks, trickling grit and footprints to register.

The [uninterrupted wide master](README.md#stay-in-the-wide-shot) is the proof. Keep the five-angle edit for pacing
and the hand camera for diagnosis. All three sample the same action, ground,
and actuator clocks. A new camera should require no new performance keys.

## What has to hold up

- Follow the running lights to the chest, a front wheel to the shoulder and
  a rear equipment door to the leg. Keep each landmark attached and in view
  through its critical handoff. The opening must still read as a work truck.
- At every pause in the chassis, show a reason for the pause. A catch clears,
  a bearing takes load, or a strut reaches its seat. Allow quiet after a lock.
  Changing a parent pose must carry its trim and leave child timing intact.
- A hand rolls into the bed. Individual pads yield and shed grit as they leave.
  The next step pushes through existing tracks. The wind moves fine dust
  independently. The wide view must still show which support bears the cab.
- Check the same moments in motion and frame by frame. Reject visible clipping,
  floating grains, jittering edges, backwards tread rotation and changes in
  exposure across cuts. Review a phone encode as well as the native master.

## Build order

| Pass | Build once | Demonstrate before advancing |
| --- | --- | --- |
| 1 · Ground contact | Sprung arrays, mounted mesh impressions and grain landings | Lock the drives for a control. Compare the same pose, measure each pad and inspect the print after release. |
| 2 · Rolling approach | Wheel patches from the tread contact arc, persistent ruts and slip-driven ejection | Brake twice on the same strip. Match the path of an identifiable lug, rut depth, second-pass compaction and spray direction. Remove the painted track approximation when the physical trail covers the approach. |
| 3 · Support feedback | Feed local ground height and resistance into the existing brace, load transfer and ankle solve | Replay the same action on firm and soft beds. Softer material should change sink, wrist angle, recoil and lift timing without new shot keys. Verify supported weight, drift, reach and displaced volume. |
| 4 · Transformation | Repeat the small mechanism pattern across wheel carriers, equipment bays, chest and shoulder | On each assembly expose the drive before the load moves and seat the interlock afterwards. Check installed shell and trim clearance between frames. Verify measured relative travel, including an inactive control. |
| 5 · Finish | One camera rail, motion sampling, material wear and spatial sound from the same stops | Review the uncut take at speed. Compare native shutter samples, glancing metal highlights, shadow detail, impact timing and the final clearing dust. Then derive the editorial cut. |

## First implementation and limits

[The contact rig](loose_sand.nim) composes the existing pinned replay with
a 240 Hz bank of spring-loaded rockers. Four finger inputs and ten toe inputs
drive [the installed hardware](rockers.nim). The hand also has a geared
connecting rod. Press the actual dressed triangles into two local sand beds,
then solve the first landing and rebound of directed spray against the resulting
height history. The [player](erg.nim) samples that result for every camera.

This is a one-way solve. The arm and stance depths remain authored. The local
springs respond to nominal penetration and do not yet transmit force back to
the chassis. The hand bed updates at 48 Hz and the boot bed at 24 Hz with interpolation.
[Sliding contact](README.md#brake-on-the-hand) uses a prescribed split of the
final braking impulse and a delayed tire response to turn the chassis. Directed grains are visual
tracers and do not transfer mass back to the grid. The approach still uses
shaded tracks. The original audio mix has no isolated sounds for these small
rockers. Part count is a diagnostic, never a target.

## Rehearsal

Follow [On Arrakis](README.md#on-arrakis) for the take and development player.
Run from the project root. Every test with a take should use the same file.

```sh
export BREAKWATER_TAKE="$out/take.json"
./sculpt test load-bank
./sculpt test sand-bed
./sculpt test sand-wake
./sculpt test ground-brace
./sculpt test armor-clearance
"$out/sand" "$BREAKWATER_TAKE" "$erg/sounds.json" detail "$erg/detail"
```

The last two tests protect the original rigid staging. They do not certify
every dressed contact on yielding ground. Inspect frames 84, 91, 104, 124 and
131 for the approach, loading, seated mechanism, lift and residual print.
Review the [split stance](README.md#roll-from-toes-to-heels) at 108, 115, 123,
128 and 137, then the step at 240. Preserve a
reference render and compare the same camera, take and grade when evaluating
a change. A different angle is useful for coverage but confounds a pixel diff.

### Compare the installed mechanism with a locked control

Run the `detail` rehearsal above, then repeat it with `locked`. Both use the
same timing, lens, parent transforms, meshes and exposure. The locked pass
leaves the fourteen spring inputs at rest and rebakes the impressions and
airborne trajectories. Motion caused by opening the hand still plays.

```sh
"$out/sand" "$BREAKWATER_TAKE" "$erg/sounds.json" locked "$erg/locked"
python3 -B .cartograph/departments/lookdev/review.py sheet --cols 2 \
  --header "Breakwater / contact response" --out "$erg/contact.png" \
  "Locked · approach=$erg/locked/86/01/0086.ppm" \
  "Active · approach=$erg/detail/86/01/0086.ppm" \
  "Locked · loaded=$erg/locked/104/01/0104.ppm" \
  "Active · loaded=$erg/detail/104/01/0104.ppm" \
  "Locked · release=$erg/locked/124/01/0124.ppm" \
  "Active · release=$erg/detail/124/01/0124.ppm"
```

**Baseline for this take.** On the 240 Hz clock, the index of the first
sample above 6% travel for the four pads in mount order is 896, 880, 885
and 908. That puts 117 ms between the earliest and latest response.
The installed control test counts distinct mount paths with more than
1 mm difference at either of two probes over 12 sampled poses. It finds
92 changed groups, including children carried by their parents. Only the
four finger and ten toe responses have independent spring states.

On the 20 mm hand grid, the depression occupies about 85 L at frame 116
and 75 L at frame 131. The palm reaches 154 mm below the datum. The
forward locker leaves an 86 mm mark and the rear guard cuts about 66 mm.
A narrow edge that falls between samples is retained at the nearest node.
Expect up to half a cell of lateral error per axis. Recheck these measures
on new takes. They describe the current staging, not a material calibration.
