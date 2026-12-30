# Corner Exit · Running machinery

Earlier 308-assembly shot · Review the poses · Watch the fixed camera · Previous edit

A single 25.5 mm lens follows the GT around a 36 m bend, crosses the front as it lands and eases in on the face. The shot runs 12.5 seconds at 24 fps. The GT enters at a nominal 72 km/h.

| Frames | Action |
| --- | --- |
| 0–55 | Move from the rear lights along the flank to the front three-quarter view. |
| 56–69 | The doors lift and the supports deploy. The rollers meet the track at 66 and carry the load at 69. |
| 70–78 | Paired roller struts extend 0.813 m. The nose slides forward to clear the hood. |
| 79–158 | The guards fold clear of the rear quarters, the knees tuck and the arms open. The camera rises with the somersault and comes around to face the robot. |
| 159–167 | The lead toe catches at 159. The heel rolls down at 164, and the suspension reaches maximum compression between frames 165 and 166. |
| 168–179 | The trailing toe takes the second load at 168. Its heel seats at 179 as both boots slide. |
| 180–227 | Stay low and wide as the robot stands up and the grille locks. The boots finish sliding and stay planted. |
| 228–299 | Ease past the shoulder into the final portrait. The helmet follows the lens. The pumps keep turning as the shutters, neck and shoulders move independently. |

## One camera and two clocks

[The camera](circuit.nim) rides the moving tangent frame of the bend. Its bearing, radius and height change continuously. The subject and aim follow the same lift. The approach to the face uses screen time so the dolly can finish independently of the actuator take. The [camera check](check_race.nim) requires one shot, samples camera and target speed at 240 Hz and checks the dressed silhouette through frame 227. From frame 228 it checks the helmet as the lower body leaves the frame.

[Timing](timing.nim) eases from real time to two-thirds speed and back. The existing 48 kHz rig and dynamics stay on the source clock. Each shutter sample uses `actionTime`. To place an authored sound or dust burst on the output clock use `screenTime`, which calls [screenCue](../../src/sculpt/motion.nim) to find the first output tick that reaches the cue. Keep the engine listener and the final dolly on the output clock. The sound report includes the last 3.25 seconds as a separate measurement.

## Mechanical detail

[forge.nim](forge.nim) builds the jaw, cheeks, shoulder plates, trusses and grille around the moving mounts. Use [facetedPlate](../../src/sculpt/forms.nim) for stamped armor. Give each bevel a separate normal so a narrow highlight moves across the rim and leaves a flat plane behind it. Keep the rolled surfaces for the actual bodywork. The fender extractors sample `fordGtFenderPoint` on the same curve as the red skin. Track wear uses panel coordinates so the marks stay on the paint as it separates.

The yokes slide and twist around the shoulder pistons. Their staggered release starts during the tuck. During braking, the yokes slide back, the cam under each fog lamp reverses and the six flexible lines deflect. The final portrait shows the brow and jaw plates after they seat.

## Keeping the standing pose active

The [scavenge pumps](pumps.nim) fold out from under the chin during the catch. Each 26-tooth driver meshes with an 18-tooth pinion. The same crank sample provides the pinion angle, connecting rod and sliding wrist position. A 28 mm crank throw produces 56 mm of travel. The input shaft accelerates after impact, slows once the grille seats and speeds up briefly during the head turn. Its phase also sets the tooth contacts in the stereo mix.

Use the continuing action clock for machinery after the baked rig has stopped. [The timing functions](timing.nim) integrate the drive speed and delay the cooling cycle across the grille, upper arms, cheek plates and shoulder vents. Shift the load about the pelvis while keeping the feet outside the upper body transform. The [movement check](check_race.nim) measures each tracked part against its parent. It requires the four gears, 18 turbine blades and additional parts to keep moving through frames 211–299. This take has at least 36 moving assemblies in each of those frames and 87 in the final frame.

The fixed-camera study starts at frame 204. It uses the exact same action and sound for four seconds at 24 fps. The separate build flag `-d:gtStandingStudy` isolates this angle from the continuous master.

## Lighting the turn

[Track lighting](light.nim) fixes the sun 24° above the horizon at an azimuth of −119° in world space. The path through the turn moves a warm reflection from the side glass over the roof and rear haunch. A cooler procedural cloud layer lights the shaded side of the vehicle and appears in the same paint and glass. The brightest sky stays clear of the body at the top of the flip. Atmospheric extinction starts beyond 8.4 m, softening the pit wall and distant ridges. AgX handles highlight roll-off. The paint retains the GT stripe shader, with a deeper base red and quieter track markings.

Rehearse opposite directions with the Nim flags `-d:azimuth=44 -d:altitude=18`. Rebuild without those flags for the delivered take. To reproduce the meter readings, sample frames 0, 51, 78, 96, 117, 151, 165, 211, 251 and 299 in a separate scout directory at 512 × 288 with three samples. Set `GT_NATIVE=1 GT_METER=1` only for this test. The extra exposure writes one linear buffer per frame for `.cartograph/departments/lookdev/metrics.py frame FRAME.png --linear FRAME.lin`. Remove these buffers after measurement.

## Push and absorption

The pinned take drives the hinged skeleton. A separate [vertical contact model](../../src/sculpt/landinggear.nim) drives the lift and recovery. The drive represents one supported mass of 1,450 kg with an effective spring rate of 163 kN/m and damping of 13 kN·s/m. These are animation settings. The paired supports apply a decreasing force over 160 ms of physical time. Its integral gives launch speed and stroke, with the ballistic trajectory ending at the height of the new stance. The source drive plays at 64% across takeoff and touchdown. The additional two-thirds playback rate makes the 1.44 s flight last 3.375 s on screen.

The [boot rig](coachwork.nim) pitches each shoe about its tread, measuring the lowest point of the tilted pads to place it on the road. Keep the trailing shoe high while the chest rotates over the lead knee. The camera eases back through impact to keep both feet in view. The skid marks, sparks and sound cues follow the two contact times.

At impact the spring responds to the incoming 6.90 m/s downward speed. Its first 0.383 m compression peaks at 6.902 s on screen. An additional directed crouch keeps the knees bent through the skid. The roller pads, boot shocks and wheel locks share [six sprung followers](pressure.nim) sampled at 240 Hz. [Door vanes, wheel locks, back and grille](actuators.nim) have staggered drives. A local latch can snap into place without changing the travel of the body.

## Mechanical density

The [drive plan](transmission.nim) gives the grille, extractors, wheel collets, rib, shin and cuff locks different opening and return times. The sound rig reads the actual extractor seats. For another tier, call `nestedBank` with a parent shuttle, two effort arrays, overlap and follower delay in seconds. Every carrier gets a row of local slides. `checkRhythm` evaluates each row and both directions at compile time.

The [heat shields](heatshield.nim) use 154 cassettes with 12 sliding shoes each. Each shoe carries a ribbed heat sink. Count it once for motion. On the standing car rig at source time 9.6 s, `-d:powerIndividual` emits 68,122 modeled pieces. The default renderer receives 10,372 pieces after rigid batching with the same 1,530,980 triangles. Use `./sculpt show blade-cassette` to look up the tooling.

For a separate five-second bench view, compile [wing_study.nim](wing_study.nim) with the reel flags in race.sh. Run it without arguments for preflight, then supply an empty directory for the GPU sequence. It uses the right extractor from frames 80–199 and holds the door carrier fixed. Use samples 160000 through 399999 of the race mix.

## Rebuild

Use the project's Nim toolchain, the [pinned physics baker](../../physics/README.md) at `build/rigid/bake`, FFmpeg and the [sound department](../../departments/sound-design/DEPARTMENT.md) Python environment. This extends the development-channel Sculpt compose scene.

```sh
bash examples/ford_gt/race.sh
```

The earlier delivery renderer uses the development Vulkan ray-query v2 pipeline on the Radeon RX 7900 XTX. The 3840 × 2160 sensor resolves to 1920 × 1080 with adaptive temporal sampling at up to 64 samples per output pixel, HIP denoising and no added grain. Use the bundled OIDN 2.5.1 runtime and set `SCULPT_GPU` for a different compatible GPU. Use a fresh `GT_WORK` directory when changing the scene to avoid resuming an old take.

The script checks the dressed model, builds the 48 kHz stereo mix and decodes both movies. It keeps selected stills and verification reports in `evidence/ford_gt/Live` and removes intermediate images after a successful render. Use `race.sh finish` to resume packaging if the master and study frames are still present in `$GT_WORK/master/film` and `$GT_WORK/locked/film`.

For CPU rehearsal frames after compiling the reel, use a separate folder.

```sh
mkdir -p build/gt_live/scout
GT_NATIVE=1 build/gt_live/reel build/gt_live/scout 640 3 0 51 66 78 96 117 151 165 211 251 299
./sculpt inspect examples/ford_gt/reel.nim --frames 0,51,66,78,96,117,151,165,211,251,299
./sculpt test speed-ramp
./sculpt test faceted-plate
./sculpt test auto-body
./sculpt test mechanical-idle
./sculpt test ground-brace
./sculpt test panel-peel
```

## Direct the take

- [auto_body.nim](../../src/sculpt/auto_body.nim) supplies the closed car to the original paddock rig and circuit scene. Trimmed panels share paint coordinates through `bodySkin`. The door glass, tail and bumper have separate local mounts.
- [timing.nim](timing.nim) and [circuit.nim](circuit.nim) define the line, steering, push, ballistic arc, camera path and track.
- [vault.nim](vault.nim) uses a rolling ground brace, staggered catches and two-stage panel slides. [race_gt.nim](race_gt.nim) applies the tuck, twist, reach and landing to the [13-body rig](apex_gt.nim). [coachwork.nim](coachwork.nim) builds the armor and its moving details.
- [apex_sound.nim](apex_sound.nim) and [apex_mix.py](apex_mix.py) follow the race cues with engine and mechanical foley. The toe strikes fall at samples 318000 and 336000. The heel locks follow at 328000 and 358000.
- [check_race.nim](check_race.nim) checks the tires, roller transfer, sole height, stopped feet, airborne clearance and framing at each output frame. It tracks one vertex per selected assembly in a parent mesh's coordinate frame. The earlier take had 308 assemblies with over 8 mm of relative travel. The current rig measures 2,492, including 1,848 cooling slides. The shoe drift check includes the treads and damper housings. Their internal slides are measured against those housings and still participate in the floor test. Speed is measured on the same vertex between consecutive frames, ignoring movement below 24 mm/s. Frame 163 has 598 active assemblies. The cooling wave peaks at 1,004 active assemblies at frame 265. During 152 of the 240 measured intervals, parts moving below 0.12 m/s and above 0.48 m/s were active together.

## Check moving panels

Each front wheel and its fender rotate together around the spindle. The rear wheels share the quarter panel mounts. The rear bumper and fascia move outboard before folding, and the hood slides between the breastplate and cockpit. The shin armor waits for the launch roller and exhaust tray to clear. The upper arm and thigh pistons follow the wider airborne stance.

[check_clearance.nim](check_clearance.nim) groups the dressed meshes by moving assembly. It uses `assemblyCrossings` to compare the triangle surfaces of different groups. The check runs every half frame, with the common vehicle transform omitted. The sample log records the half-frame index, group count, contacts between closed-car neighbours and unexpected contacts. Before frame 90, the test accepts contacts between assembly pairs that already touch in the closed car, except wheel contacts. From frame 90 onward every reported crossing fails the check. The scope excludes parts within a single group, the inner skeleton, ungrouped connecting rods, curves and fully enclosed objects whose surfaces never meet.

The pinned rig supplies the powered articulation. Vertical motion uses the impulse and spring model above. The tuck, rotation, knee angles and panel paths are directed. The boots slide during braking, then stay planted. Ground and camera checks sample the dressed model at frame times. The take uses a reduced contact model and makes no claim of a full multibody force solution.

Scene preflight also tests the surrounding circuit. Inspect the named meshes when it flags a contact. A boot touching a skid mark during braking is intentional. Track bounds include the fence and kerbs, and the luminous tail lamps and eyes can trigger the light card warning. Use the vehicle-only framing check for the flight. The final portrait crops the shoulders deliberately.
