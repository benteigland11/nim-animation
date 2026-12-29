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
