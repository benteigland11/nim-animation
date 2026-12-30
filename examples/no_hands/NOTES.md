# No Hands — Production Notes

## Concept
A passenger on a lurching night commuter train refuses to hold the grab pole standing right beside them. One shared horizontal car-acceleration timeline (`sculpt/vehicle_frame`) drives:
- the passenger's autonomous balance & stepping solver (`sculpt/recovery` + `sculpt/skeletaldynamics`),
- 12 hanging pendulum grab straps,
- a Coulomb-friction sliding floor flask,
- integrated train speed & passing tunnel/station lighting outside the windows, and
- subtle car-coupled camera vibration.

## Stage 1 Deliverables (2026-12-29)
- Preview MP4: `build/no_hands/nohands_1_preview.mp4` (640x360, 24 fps, 396 frames = 16.5s, 4 spp GPU, 2.8 MB, silent)
- Hero Still: `build/no_hands/nohands_1_hero.png` (1280x720, 16 spp GPU, frame 212 / 8.83s during S-curve whipback, 1.1 MB)
- Contact Sheet: `build/no_hands/nohands_1_sheet.png` (12-frame 4x3 sheet across 0.0-16.5s)
- Local copies on Fedora: `build/no_hands/nohands_1_preview.mp4`, `nohands_1_hero.png`, `nohands_1_sheet.png`, `strip_a.jpg`, `strip_b.jpg`. Intermediate `.ppm` frames cleaned up.

## Shot List & Beat Timings (16.5s @ 24 fps)
- **Shot 1 (`s1_opening`, 0.0-5.5s, frames 0-131):** Wide aisle front view establishing the night train, warm amber passing tunnel lights, untouched vertical stainless pole right beside the passenger, overhead straps, and orange-capped flask on the floor.
  - Beat 1 (1.5-4.5s): Opening sway + switch-point bump. Straps swing; passenger takes an early forward/diagonal recovery step and re-centers.
- **Shot 2 (`s2_curve_angle`, 5.5-11.0s, frames 132-263):** Angled three-quarter aisle view keeping feet, pole, and overhead straps readable.
  - Beat 2 (5.5-8.0s): Sharp left curve. Passenger executes a deep cross-aisle lateral lunge toward the left bench while straps whip sideways; never grabs the pole.
  - Beat 3 (8.2-10.5s): S-curve whipback right (hero still at frame 212 / 8.83s). Passenger whips back across the aisle with a mid-air recovery step over the floor flask.
- **Shot 3 (`s3_brake_payoff`, 11.0-16.5s, frames 264-395):** Front-aisle braking angle as the train exits the tunnel into a cool white station platform.
  - Beat 4 (11.0-13.5s): Station approach braking lurch; passenger steps forward toward the flask and recovers.
  - Beat 5-6 (13.6-16.5s): Final hard brake + stop snap; passenger drops into a wide-stance brace and holds upright as the car halts, hands never touching the pole.

## Solver Probing Findings
- `recoverArticulated` (`sculpt/recovery`) survives multi-directional sequences up to ~16.5s with dramatic, genuinely emergent stepping (up to ~63.7 cm cumulative displacement across 6+ recovery steps) when pulses are shaped cleanly (~0.14-0.21 g over 0.5-1.3s with smooth ramps).
- Single impulsive spikes above ~0.28 g or sustained >0.25 g pushes cause early fall termination.
- Raw `recoveryBeat` kept elbows stiff and arms close to the torso; we added `naturalBalanceBeat` in `sculpt/vehicle_frame` (preserving solver foot/ankle trajectories 100% verbatim while adding velocity- and brace-coupled elbow flexion, outward counterbalance, and torso rounding/turn).

## Simulated vs Authored
- **Simulated (from one shared `VehicleMotion` timeline):**
  - Passenger foot placement, stepping timing, COM lean, balance response, and skeletal muscle motors (`sculpt/recovery` + `sculpt/skeletaldynamics`)
  - 12 overhead grab-strap pendulum angles (`pendulumSwing`)
  - Floor flask Coulomb stick-slip sliding (`floorSlide`)
  - Train speed & integrated tunnel/station light travel (`carTravelAt`)
  - Subtle camera vibration (`cameraVibration`)
- **Authored:**
  - `VehicleMotion` acceleration curve (the 6 escalating jolt pulses)
  - `naturalBalanceBeat` upper-body arm-flex/counterbalance shaping + subtle head glance (`dirLook`)
  - 3 camera cuts (`s1_opening`, `s2_curve_angle`, `s3_brake_payoff`) and night-train interior architecture/lighting

## Engine Changes Made (Reusable, Tested, Cataloged)
1. **`src/sculpt/vehicle_frame.nim`** (new module) + **`tests/sculpt/vehicle_frame.nim`** (passing) + cataloged in `docs/SCULPT.md` under `vehicle-frame`.
2. **`src/sculpt/staging.nim` + `src/sculpt/compose.nim`** (from prior session, left intact): `sips` / `addSip` / `addVesselShock` / `actorPropPose` + `tests/sculpt/stage_sip.nim`, cataloged in `docs/SCULPT.md` under `stage-sip`.

## Remaining Flaws (Observed in Rendered Frames)
1. **Left sleeve cuff opening:** In `nohands_1_hero.png`, when the left forearm foreshortens toward the camera, the open `ofWorkwear` cuff cavity shows as a dark oval at the wrist.
2. **Floor flask barely slides:** `muStatic = 0.22` is slightly above the peak horizontal pulse (~0.21 g), so the flask stays almost stationary. Lowering `muStatic` to ~0.11-0.13 will make it visibly skate across the aisle in sync with the straps.
3. **Final hold (15.0-16.5s):** Passenger finishes in a wide stance and holds through 16.5s; needs a final comic payoff beat (a casual settle/nod or tiny final-stop rock + door chime).
4. **Empty car:** No secondary seated/pole-holding passengers yet to contrast with the hero's refusal to hold on.
5. **Silent preview:** No audio mix yet (needs synced train rumble, rail clacks, strap creaks, boot scuffs, air-brake hiss, station chime).
6. **Window light panels:** Passing tunnel/station lights read slightly boxy; softer fixture framing and richer interior wear/grime will elevate lookdev further.

## Render Cost
- Hero still (1280x720 @ 16 spp, GPU `-d:animWithGl`): ~6.5s
- Full 396-frame preview (640x360 @ 4 spp, GPU `-d:animWithGl`): ~325s (~0.82 s/frame including BVH & readback)

## Next Step (Stage 2)
- Lower flask `muStatic` to `0.12` so it visibly slides across the aisle and bounces off a bench kick-plate.
- Fix the `ofWorkwear` sleeve-cuff foreshortening artifact.
- Add 1-2 seated/pole-holding background passengers for visual contrast.
- Add a comic ending payoff beat at 15.0-16.5s + full synced audio mix.
- Render final 1280x720 (or vertical 9:16) master pass at higher spp.

---

## Stage 2 Deliverables (2026-12-29)
- **Preview MP4 (with audio):** `/workspace/scene-director/nohands_2_preview.mp4` (576x720 4:5 phone-native, 24 fps, 408 frames / 17.0 s, 4 spp GPU, 48 kHz stereo AAC 192k, **3.6 MB**)
- **Hero Still:** `/workspace/scene-director/nohands_2_hero.png` (1024x1280 4:5, 16 spp GPU, frame 168 / 7.00 s, 1.4 MB)
- **Contact Sheet:** `/workspace/scene-director/nohands_2_sheet.png` (12-frame 4x3 sheet across 0.0-17.0 s)
- **Audio Check:** `./sculpt audio-check build/no_hands/nohands_2_audio.wav` -> **PASS** (17.0 s, 48000 Hz, peak -1.51 dBFS, rms -16.55 dBFS, -15.64 LUFS, centroid 244.5 Hz, tonality 35.7 dB). 100% procedurally synthesized in `examples/no_hands/no_hands_audio.py` from `cues.json` (zero external sound credits needed).

## What Changed in Pass 2
1. **Story & First Second:** Opens ON MOTION at 0.18 s; passenger's pole-side arm reaches instinctively toward the gleaming vertical grab pole (0.28-1.18 s) and deliberately pulls back (1.18-1.68 s) while glancing at the pole then away. Ends with a final braking stop into an illuminated station, a small brake-release micro-jolt (14.15 s), station chime (14.65 s), and animated sliding commuter doors (14.90-16.25 s).
2. **Camera (4:5 Phone-Native, 5 Varied Angles):** Switched to 4:5 portrait (`gateMm = 36.0`) eliminating foreground seat-back clutter across 5 distinct shots:
   - `s1_refusal` (0.0-3.1 s): Tight 3/4 waist-to-head + pole + big foreground straps
   - `s2_low_feet` (3.1-6.2 s): Low-angle floor shot on boots + rolling aluminum soda can + straps
   - `s3_whipback_hero` (6.2-9.8 s): Dynamic 3/4 mid-wide for S-curve whipback
   - `s4_side_brake` (9.8-13.6 s): Cross-aisle side-profile braking shot so forward lean & step read clearly
   - `s5_door_payoff` (13.6-17.0 s): Payoff framing as the train stops and station doors open
3. **Body & Outfit:** Upgraded `naturalBalanceBeat` in `src/sculpt/vehicle_frame.nim` with solver-driven torso lean (`bank`), pitch (`incline`), 140 ms follow-through lag, hip/shoulder counter-rotation (`pelvicTurn`, `pelvicBank`, `turn`), and `poleReach` refusal gesture. Switched hero to `ofCasual` pullover (`ShoulderSupport.responsive`, clean cuffs) — completely eliminated the black wrist-cuff artifact. Verified `max|footX| = 0.522 m` (clear of benches at `0.75 m`).
4. **Straps & Rolling Can:** Enlarged 14 overhead grab straps (`lengthM = 0.44-0.48 m`, high-contrast matte cream handles) right into the upper frame. Replaced upright flask with a red-and-silver aluminum soda can on its side driven by new rolling-cylinder physics (`floorRoll` in `sculpt/vehicle_frame`), visibly rolling across the ribbed floor and logging bounces.
5. **Set Lookdev:** Removed noisy `.sandCast`/`.chippedPaint` panels; added rounded bench bolsters, brushed stainless trim, recessed window frames with tinted transom glazing, deep tunnel walls with steel I-beam columns & hooded sodium fixtures (no flat glowing rectangles), animated sliding double commuter doors with yellow floor warning strips, and an illuminated tiled station platform outside.
6. **Synced Audio:** Exported `cues.json` directly from `no_hands.nim` with 8 exact solver foot-contact timestamps (`extractFootContacts`), can bounces, acceleration pulses, and 20 Hz speed/distance curves; synthesized bogie rumble, traction hum, speed-coupled rail-joint clacks, jolt thuds, exact footsteps, rolling aluminum can rattle/clink, braking flange squeal, air-brake hiss, station chime, and pneumatic door hiss.

## Remaining Flaws Observed in Pass 2 Renders
1. **Grab pole bisects figure in `nohands_2_hero.png` & Shots 2-3:** When the solver steps +X toward the pole, `poleX = 0.44, poleZ = 0.12` passes in front of the passenger's left side from front/3-4 angles. Fix: move hero pole to `poleX = 0.56, poleZ = -0.22` (behind/beside catch corridor, still within arm's reach).
2. **Shot 5 door opening & micro-jolt:** Sliding doors at `z = -1.78` sit partially behind the passenger's shoulder in `s5_door_payoff`, and the 14.15 s micro-jolt (`-1.15 m/s^2`) produces only a subtle sway rather than a crisp final step. Fix: aim Shot 5 to showcase the open doorway beside the hero and boost Beat 6 to `-1.38 m/s^2`.
3. **Hero still timing:** Frame 168 (7.00 s) is mid-lean; peak wide-stance whipback catch lands around frame 178 (7.42 s).
4. **No second rider yet:** Deferred to Stage 3 to add a seated/strap-holding background commuter for contrast.

---

## Pass 3 Overhaul (2026-12-29) — 14.0s Tight Cut, Zero Pole Clipping, Warm Lookdev & Real Coverage
- **Deliverables:**
  - Preview MP4: build/no_hands/nohands_3_preview.mp4 (576x720 4:5 phone-native, 24 fps, 336 frames = 14.0s, 4 spp GPU + synced 48 kHz AAC stereo audio, 3.0 MB)
  - Hero Still: build/no_hands/nohands_3_hero.png (960x1200, 16 spp GPU, frame 146 / 6.08s S-curve whipback catch, 1.3 MB)
  - Contact Sheet: build/no_hands/nohands_3_sheet.png (15-frame 5x3 grid across 0.0-14.0s, 1.9 MB)
  - Pass 2 source backup preserved in build/no_hands/backup_pass2/ and src/sculpt/vehicle_frame.nim.bak_p2.
- **Key Fixes Verified:**
  1. **Guaranteed Pole Clearance:** Moved hero pole to (0.64, 0.22) and actor start to (-0.22, -0.10). Added reusable checkCylinderClearance in src/sculpt/vehicle_frame.nim (tested in tests/sculpt/vehicle_frame.nim + enforced by --mode check assertions). Verified minBodyDist = 0.305 m (kneeL @ 4.00s) and minArmDist = 0.061 m across all 336 frames; max|footX| = 0.324 m (benches at 0.78 m).
  2. **Readable Opening Premise:** Replaced limp arm drift with a tight 56mm insert (s1_hand_refusal, 0.0-2.4s) on the passenger's open left hand (IK-solved via bodyaction.solveArmGoal) hovering beside the gleaming vertical chrome pole, then deliberately pulling back down as the straps swing.
  3. **Weighted Surfer Body & Measured Joint Angles:** Added opt-in applyKneeCrouch (crouchBias) and stronger follow-through torso/arm counterbalance in sculpt/vehicle_frame.nim. Tightened cut to 14.0s with 7 pulses and 8 emergent solver steps (activeFrames = 261/336 = 77%). Measured actual rendered skeleton ranges via sampleHuman: knee 36.9-94.0 deg, elbow 33.5-63.2 deg, torso bank -6.6..+5.7 deg, torso incline -6.6..-0.4 deg.
  4. **Longer Lenses & True Coverage Variety:** Replaced distorted 20-31mm aisle copies with 5 distinct setups: 56mm tight hand/pole insert, 42mm low floor feet-and-can shot, 50mm 3/4 medium-full hero, 28mm true side-profile braking shot looking across +X, and 30mm station doors payoff.
  5. **Realistic Straps, Warm Lighting & Detailed Station:** Slimmed 12 overhead straps (lengthM = 0.30-0.33 m, compact 11mm-tube handles). Restored warm tungsten interior diffusers, enclosed tunnel roof (blocking blue sky leak) with window-height sodium amber sconces, warm camel pullover (ShoulderSupport.responsive, zero wrist-cuff artifact), and a detailed tiled metro station platform (teal transit band, backlit signboards, columns, bench) revealed as the sliding double doors open at 12.25-13.45s after braking to a halt.
  6. **Synced Audio:** Updated no_hands_audio.py to scale bogie rumble, rail-joint clacks, air-brake hiss, station chime, and door hiss dynamically from cues.json for the 14.0s cut.
- **Honest Remaining Flaws:**
  - CoatCut.pullover cloth drape pinches noticeably at the waist and shows slightly boxy shoulder caps during peak lateral bank (f=146).
  - One ceiling fluorescent fixture aligns directly behind the passenger's head in Shots 3 & 5, creating mild overhead bloom.
  - Shot 5 shows the sliding double doors opening cleanly on the left, but at an oblique mid-left angle where the exterior platform bench is mostly off-frame, and the passenger stands relatively still during the final 1.2s after the stop-snap.
  - Stock defaultActor face stays slightly smooth/stylized under grazing overhead light (works best at medium/wide distance and in the hand insert).

---

## Pass 4 (2026-12-29) — Character rebuild, waist-shear fix, 3-shot cut
Diffed against the pass 3 backup in `build/no_hands/backup_pass3/`.

- **Deliverables:**
  - Master: `build/no_hands/nohands_4_master.mp4` (1152x1440, native render size, 24 fps, 336 frames = 14.0 s, 4 spp GPU, H.264 + AAC 48 kHz, 12.2 MB)
  - Preview: `build/no_hands/nohands_4_preview.mp4` (576x720 4:5, same content, 2.4 MB)
  - Hero still: `build/no_hands/nohands_4_hero.png` (frame 8, 0.33 s, hand held out toward the pole)
  - Contact sheet: `build/no_hands/nohands_4_sheet.png` (27 frames, 9x3, timestamped)
  - Audio: `build/no_hands/nohands_4_audio.wav`, synthesized from `build/no_hands/pass4_cues.json` by `build/no_hands/no_hands_audio_p4.py` (a copy of `no_hands_audio.py` pointed at the pass 4 cues and output). `./sculpt audio-check`: PASS, -16.97 LUFS, peak -1.51 dBFS. The scene audio script itself still reads the pass 3 `cues.json` and writes `nohands_3_audio.wav`; its door chime and door hiss follow `doorOpenStartSec` from the cues, so they track the pass 4 doors (open 12.15-13.25 s).
- **Character:** Replaced the stock `defaultActor` face and camel pullover with a cast face (`sculpt/casting`, outskirts adult basis, pigment skin with `skinLayer` finish, short crop hair, stubble) and a new outfit from `sculpt/wardroberack`: olive field jacket with turn-down collar and chest pocket, cream shirt at collar and cuffs, burnt-orange beanie, indigo jeans, dark trainers.
- **Waist shear:** `naturalBalanceBeat` in `src/sculpt/vehicle_frame.nim` rewritten. Torso bank/incline, pelvis turn/bank and shoulder turn gains and clamps roughly halved, hip bank now follows the torso bank instead of opposing it, knee crouch reduced, counterbalance arm ranges reduced. Adds a relaxed open-hand `greeting` on the pole reach. Trade-off: the lean and counter-rotation are much subtler (measured spine bank -4.5..+5.2 deg).
- **Staging:** Actor start moved to (-0.28, -0.10); hero pole moved to (0.63, 0.06); initial speed 1.78 m/s; pulses retimed to 0.15, 2.15, 3.75, 5.55, 7.35, 8.85, 11.10 s; refusal hover held to 0.85 s and withdrawn by 1.75 s; hover IK target moved closer to the pole; gaze and smile beats retimed; blinks at 1.05, 5.10, 11.95 s.
- **Cameras:** Five shots cut down to three: shot 1 `s1_refusal` 0.0-3.0 s (38 mm medium 3/4, hand and pole), shot 2 `s2_hero_surf` 3.0-9.8 s (38 mm full body), shot 3 `s3_door_payoff` 9.8-14.0 s (29 mm, passenger right of center, doors left). Movie mode now renders at full requested resolution (pass 3 rendered at half).
- **Set:** Ceiling lights brighter (glow 11.5 -> 13.5), station lamps brighter (14.5 -> 20), exposure 1.56 -> 1.82, ceiling light strips moved outboard (x 0.56 -> 0.74) and narrowed; strap swing gain 1.75 -> 2.65 with less damping; station arrival keyed to time >= 7.8 s; doors open 12.15-13.25 s; door center z -1.05 -> -0.55.
- **Checks (`--mode check`):** 8 solver foot contacts, active motion 285/336 frames (84.8%); hero pole min body clearance 0.248 m (shoulderL), min arm 0.083 m (wristL); hover wrist-to-pole axis distance at 0.35 s = 0.233 m; pelvis world range X [-0.37..0.23], Z [-0.16..0.72]; max |foot X| 0.385 m; can bounces 2. `tests/sculpt/vehicle_frame.nim`: PASS.
- **Honest flaws seen in the pass 4 render:**
  - 0.0-0.85 s: the held-out hand stops well short of the pole (about 0.23 m from the pole axis), so the opening reads as an arm held out sideways rather than a hand about to grip.
  - 3.0-9.8 s: in the full-body shot the passenger is small in frame and stands mostly frontal with arms hanging; the recovery steps (about 3.7 s, 4.8 s, 8.1 s) read as small stance changes, and the balance performance is stiff.
  - Straps are small in the upper frame and their swing is hard to notice.
  - 9.8-14.0 s: shot 3 crops the passenger at the knees/shins, so the 10.0 s step is only partly visible; the opening doors sit at the far left edge and the platform beyond them is dark, so the ending payoff is weak. The passenger is mostly still from about 11.5 s to the end apart from turning the head left.
  - Face is readable but somewhat flat and mask-like under the overhead light.

---

## Pass 5 Opening Prototype (2026-12-29) — Solver-First Method, Sharp Jolts & Dynamic Walk
Pass 4 source backed up to build/no_hands/backup_pass4/.

- **Key Discovery (Why Passes 1-4 Looked Stiff):**
  - examples/outskirts/steady.nim and crossing.nim drive recoverArticulated and dynamicWalk with short, sharp 0.17 s shoves at 300-460 N (4.1-6.3 m/s^2) rather than long 0.6 s pulses at 1.4 m/s^2. Long pulses hit the inverted-pendulum impulse ceiling around 0.25-0.28 g with tiny shuffles; short 0.17 s jolts survive up to ~6.3 m/s^2 (~0.64 g) forward and ~5.2 m/s^2 (~0.53 g) sideways and trigger recoveryBeat's full arm-flinging (up to 1.20 rad / ~69 deg), deep knee crouch, and 0.5-1.07 m lunges.
  - naturalBalanceBeat in passes 2-4 was also overwriting recoveryBeat's arm swing/outward with smaller ranges; using raw recoveryBeat (blending only arms[1] during the opening pole hover) preserves the solver's full motion.
- **Batch Solver Comparison (build/no_hands/p5_search.nim & p5_compare_strip.png):**
  - Standing recovery (recoverArticulated + regroup()): S3_brake_6.3 survives cleanly (dZ=0.50-1.07 m, huge forward arm fling); S13_brake_whip survives two jolts (forward + sideways, 4 steps, 1.08 m path).
  - Dynamic walk (dynamicWalk with walkingIntent(loose, speed=0.78..0.85, afterRecovery=true)): starts standing, takes the massive 5.8-6.0 m/s^2 braking lunge, regroups, then walks naturally forward down the aisle (Z=0..2.30 m, X=[-0.04..0.08] m) and catches a second mid-stride jolt (+2.4..+2.8 m/s^2).
  - Hard Solver Limits Measured:
    - Standing recoverArticulated + regroup(): survives sharp 0.17 s jolts up to ~6.3 m/s^2 forward, ~5.2 m/s^2 sideways, ~4.1 m/s^2 backward.
    - dynamicWalk(afterRecovery=true) mid-stride: survives a second 0.17 s backward push up to ~2.8 m/s^2 (+3.2 m/s^2 failed at 5.46 s); strong sideways mid-stride pushes (>= 3.5 m/s^2) fail (phase == lost).
    - dynamicWalk(afterRecovery=false) (walking from t=0): handles moderate mid-stride pushes (~2.2-2.6 m/s^2) but fails on stacked pushes (4.70 s) and loses the static opening beat at the pole.
- **Winner Locked & Pole Placed Around Path (D_6.0_then_2.5):**
  - Locked dynamicWalk(afterRecovery=true) with jolt 1 at 1.30 s (az = -6.0 m/s^2, 0.17 s) and jolt 2 at 3.75 s (az = +2.5 m/s^2, ax = -0.5 m/s^2, 0.17 s); 7 solver steps, survives all 6.0 s.
  - Searched candidate pole positions around the recorded skeleton path (build/no_hands/p5_pole_search.nim). Placed hero pole at actor-local (+0.52, +0.24) (world (+0.40, -1.21)): minBody = 0.280 m (shoulderL), minArm = 0.037 m (wristL during hover; 0.176 m during recovery/walk).
  - Dialed bent-elbow IK (solveArmGoal(build, style.grade, vec3(0.55, -0.22, 0.48), elbowOut = 0.24)): at 0.35 s, wrist is 0.037 m from pole axis (1.7 cm surface gap) with 81.1 deg bent elbow.
- **Prototype Deliverables (examples/no_hands/no_hands_p5_proto.nim):**
  - build/no_hands/nohands_5_proto.mp4 (576x720, 24 fps, 144 frames = 6.0 s, 2 spp GPU, H.264 + AAC 48 kHz, 1.86 MB)
  - build/no_hands/nohands_5_sheet.png (18 timestamped frames, 6x3)
  - build/no_hands/p5_compare_strip.png (4-way solver comparison)
  - Fixed examples/no_hands/no_hands_audio.py to accept CLI [cues_json] [out_wav], guard door chime when doorOpenStartSec >= durationSec, and reduce pure sine motor tonality (./sculpt audio-check: PASS, -16.41 LUFS, peak -1.51 dBFS, tonality 37.8 dB).
  - Added optional heroPoleX, heroPoleZ params to emitTrainCar in examples/no_hands/train_car.nim.
- **Remaining Flaws in Prototype:**
  - Overhead left ceiling light strip creates a mild halo right behind the beanie in several frames.
  - At 4.25 s (f102) on the second backward jolt, the right arm swings behind the torso and looks briefly tucked behind the jacket.
  - Hero pole sits close to the right edge at 0.00-0.67 s; shifting camera target X slightly right during the opening beat will give it breathing room.
- **Concrete Plan for Full Cut (~11-12 s):**
  - Beat 1 (0.0-2.4 s, 3/4 tracking shot): Hand right on pole (bent elbow, 0.0-0.65 s) -> deliberate let-go (0.65-1.15 s) -> sharp -6.0 m/s^2 braking jolt at 1.30 s -> huge forward lunge past the pole with swinging straps.
  - Beat 2 (2.4-7.5 s, continuing 3/4 tracking or cut to low/side-3/4 aisle angle): Passenger walks hands-free down the aisle (dynamicWalk), catching a cleaner mid-stride jolt (~+2.0 m/s^2 or -2.2 m/s^2) around 4.0 s past the rolling soda can and swinging straps.
  - Beat 3 / Ending the Solver Can Actually Perform (7.5-11.5 s): Time the train stop and bright warm-lit station doors to open right as the passenger walks up to/through the doorway zone (or orient the walk path toward an openable end/vestibule doorway so dynamicWalk carries the passenger cleanly out onto the bright station platform with zero dead standing frames).

---

## Pass 6 Full Cut (2026-12-29) — 10.8s (260 frames), 3 Escalating Sharp-Jolt Beats + Pole-Grab Ending
- **Main scene:** Promoted to examples/no_hands/no_hands.nim; pass 5 prototype moved to build/no_hands/no_hands_p5_proto.nim.
- **Ending chosen:** Second-pole grab payoff. The third (hardest, -6.3 m/s^2) braking jolt throws the passenger forward right beside Yellow Pole #2; his left hand snaps onto the pole (7.95-8.45 s) and holds on while he looks down at his own hand and cracks a sheepish smile as overhead straps keep swinging.
- **Key fixes from Pass 5 prototype:**
  1. Removed mid-car bench stanchions (abs(ez) <= 2.6 m) that created the blown-out foreground pillar on the right edge.
  2. Painted hero grab poles bright transit yellow (poleYellow) and shot Shots 1 & 3 from the -X camera side so the yellow poles and reaching left hand are cleanly silhouetted against the dark interior.
  3. Added a 3-part opening refusal beat (0.05-0.45 s reach -> 0.45-0.95 s hesitate -> 0.95-1.45 s deliberate pull-away -> 1.65 s first jolt).
  4. Pulled cameras back to 30-32 mm with generous margin so sneakers and full flung arms never crop or touch the frame edge.
  5. Moved ceiling light strip to x = -0.62 (clearing the beanie halo in Shots 1 & 3) and lowered overhead strap rails to y = 1.96 m with 0.36-0.40 m straps right near head height.
  6. Replaced the weak mid-stride second jolt with a dedicated Shot 2 lateral whipback (+5.0 m/s^2, 0.17 s) with wide counterbalance arms.
  7. Dropped the soda can (showCan = false).
- **Deliverables:**
  - Preview MP4: build/no_hands/nohands_6_preview.mp4 (576x720 4:5, 24 fps, 10.8 s, 3 spp GPU, H.264 + AAC 48 kHz, 2.95 MB; synced audio PASS at -16.65 LUFS, peak -1.51 dBFS, tonality 36.6 dB)
  - Hero still: build/no_hands/nohands_6_hero.png (frame 48 / 2.00 s, forward lunge past Yellow Pole #1)
  - Contact sheet: build/no_hands/nohands_6_sheet.png (24 timestamped frames, 6x4)
- **Honest remaining flaws:**
  - Shot 2 (5.25-6.75 s): the x = -0.62 ceiling light strip lines up behind the beanie from Shot 2's +X camera angle, and there is ~1.2 s of quiet standing after regrouping before the cut to Shot 3.
  - Shot 1 (f48-f50, ~2.0 s): 3 tiny white dots of the cream inner shirt poke through the olive jacket chest fold during peak forward arm swing.
  - Shot 3 (8.33-10.8 s): the gripping left fingers extend slightly past the far side of Yellow Pole #2 on close inspection.

---

## Pass 7 Polish Master (2026-12-29) — 8.6s (207 frames), 1080x1350 6-spp GPU Master
- **Backup:** Pass 6 backed up to build/no_hands/backup_pass6/ (including procession.nim.bak).
- **Reusable Engine Addition (src/sculpt/procession.nim):**
  - Added additive `WalkBeat.grasp*: array[2, float32]` (validated in `[0, 1]`) in `src/sculpt/procession.nim` using the anatomically validated HM08 `powerGrip` joint angles from `src/sculpt/handrig.nim` so any `WalkBeat` character can close either hand into a cylindrical pole-wrapping fist.
- **Polish Improvements:**
  1. **Opening vs Ending contrast:** Opening (`0.06-1.30 s`) stops ~10 cm short of Yellow Pole #1 with an open hesitant palm (`greeting[1] = 0.68`, `gap = 0.117 m`) then withdraws. Ending (`5.85-6.17 s`) snaps into an unmistakable closed fist (`grasp[1] = 1.0`) wrapped directly around Yellow Pole #2 (`dist = 0.026 m`, `gap = 0.011 m`) timed with the final lunge, with torso bank leaning in and a smooth dolly push-in to a tight medium closeup. Added `synth_pole_grab()` metallic palm-slap + stanchion ring at `6.14 s`.
  2. **Tightened 8.6 s edit:** Shot 1 `0.00-3.20 s`, Shot 2 `3.20-5.25 s` (cut idle tail), Shot 3 `5.25-8.60 s`.
  3. **Shot 1 lunge clearance:** Shifted Pole #1 to `(+0.44, -1.32)` and angled Shot 1 camera to `x = -0.82` so the flung left hand clears Pole #1 with a crisp visible gap during `f42-f54`.
  4. **Zero shirt pokes:** Matched inner shirt fabric to dark olive (`vec3(0.11, 0.13, 0.065)`).
  5. **Look & set polish:** Toned down ceiling emitters (`glow = vec3(5.4, 4.4, 2.9)`), added cool-slate tunnel-lamp bounce on the shadow side, slimmed yellow poles to `0.030 m` with painted-metal clearcoat (`metal = 0.28, roughness = 0.22, coat = 0.86`), added stainless kickplates + dado trim + seam mullions on lower walls, and lowered overhead rails to `y = 1.90 m` so every strap visibly hangs from a rail.
  6. **180-degree continuity:** Kept all 3 shots on the `-X` side of the car; eliminated the foreground pole and reversed screen direction in Shot 2.
- **Deliverables:**
  - Master MP4: `build/no_hands/nohands_7.mp4` (`1080x1350`, 24 fps, 8.58 s, 6 spp GPU, H.264 CRF 17 + AAC 48 kHz 192k, 6.1 MB, `DECODE_OK`; audio PASS `-16.68 LUFS`, peak `-1.51 dBFS`, tonality `37.1 dB`)
  - Hero still: `build/no_hands/nohands_7_hero.png` (frame 192 / 8.00 s, tight closed-fist grab on Yellow Pole #2)
  - Contact sheet: `build/no_hands/nohands_7_sheet.png` (24 timestamped frames, 6x4)

---

## Pass 8 Final Delivery Master (2026-12-29) — 8.05s (193 frames), 1080x1350 6-spp GPU Master
- **Backup:** Pass 7 backed up to `build/no_hands/backup_pass7/` (including `SCULPT.md`).
- **Catalog registration:** Registered `WalkBeat.grasp` in `docs/SCULPT.md` (`walk-suit` row). Verified `./sculpt test walk_suit` and `./sculpt test vehicle_frame` both PASS (default `grasp = [0, 0]` leaves existing scenes unchanged).
- **Fixes applied:**
  1. Lifted exposure (`2.35 -> 3.05`), ambient (`0.022 -> 0.048`), lowered ceiling glow (`5.4 -> 4.2`), and added a soft off-camera warm backlit bounce panel on the `-X` wall to key the passenger's face & olive jacket for phone readability.
  2. Eliminated both jump cuts by turning Shot 2 into a dramatic low-angle side-3/4 (`(-1.08, 0.64, 0.94)`, `34 mm`, >35 deg angle + low vertical shift, beanie completely clear of ceiling light).
  3. Reframed Shot 3's final dolly close-up (`tgt3` shifted left to `-0.02 + 0.06*uPush`, `31 mm`) so head, both shoulders, right arm, and the closed fist on Pole #2 sit comfortably in frame.
  4. Replaced square-profiled `emitBeam` poles with smooth round 28-sided cylinders (`cylinderMesh(0.015, carH - 0.04, sides = 28)` from `sculpt/asset_craft`) and omitted `+X` straps within `0.42 m` of either yellow pole so no strap crosses near the hand.
  5. Trimmed the static tail by `0.55 s` (`8.60 s -> 8.05 s`, 193 frames).
- **Final Deliverables:**
  - Master MP4: `build/no_hands/nohands_8.mp4` (`1080x1350`, 24 fps, 8.04 s, 6 spp GPU, H.264 CRF 17 + AAC 48 kHz 192k, 6,293,895 bytes / 6.0 MiB, `DECODE_OK`; audio PASS `-16.98 LUFS`, peak `-1.51 dBFS`, tonality `37.4 dB`)
  - Hero still: `build/no_hands/nohands_8_hero.png` (frame 184 / 7.67 s)
  - Contact sheet: `build/no_hands/nohands_8_sheet.png` (24 timestamped frames, 6x4)

---

## Final Shot 2 Reframe (2026-12-29)
- Previous pass 8 scene backed up to build/no_hands/backup_pass8/.
- Changed only the shot 2 camera: low (0.50 m), wide 25 mm, nearly frontal (about 16.5 degrees off the train axis), eye (-0.64, 0.50, 1.78), target (-0.04, 0.91, -0.30). The full body, including head and feet, remains in frame with margin, and the sideways step reads across the screen.
- Checked frames 77, 95, 110 and 125 at low resolution, then rendered all 193 frames at 1080x1350, 6 spp.
- Final master: build/no_hands/no_hands_final.mp4 (8.042 s, 24 fps, 6,004,327 bytes). Contact sheet: /workspace/scene-director/no_hands_final_sheet.png.
- Audio stream copied unchanged from nohands_8.mp4 (identical MD5); -17.0 LUFS, true peak -1.6 dBFS.
- Remaining flaw: the frontal view reveals part of the bright face-key panel on the left wall during shot 2.
