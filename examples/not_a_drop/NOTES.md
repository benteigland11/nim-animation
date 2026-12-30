# "Not a Drop" — Production Notes (Stage 2)

## Premise & Direction
- **Duration / Format:** 12.5 s (300 frames @ 24 fps, 16:9 — 1920x1080 final, 640x360 GPU preview). Tightened from 16.0 s to remove dead holds and make every beat physically plausible under real gravity.
- **Setting:** Rain-wet container port at golden dawn. Restrained weathered maritime palette (desaturated corrugated slate, oxidized rust, bleached navy, olive-charcoal ISO containers with structural end rails & ribs; broken damp concrete quay with varied roughness; distant STS gantry cranes).
- **Hero Machine ("STRIDER-20"):** Single hero color (weathered industrial ochre) over dark gunmetal/cast-iron frame and chrome hydraulic pistons. Folded state reads as a 20-ft ISO container with twin front cargo-door lock-bars; unfolded state has clear industrial loader proportions & negative space (distinct optic turret head on neck, split-roof shoulder pauldrons, tapered hydraulic waist/pelvis, cylindrical shoulder/elbow/knee joints, articulated forearms with under-slung steel forks & side clamps, wide grounded feet).
- **Actor ("Sal"):** ofWorkwear preset, abAverage, pre-rolled 1.45 s (preRollFrames = 35) with walk starting at 0.80 s so he is already mid-stride at film frame 0 at a natural ~0.90 m/s cadence (verified leg cycling across consecutive frames).

## Shot List (12.5 s, 5 Shots)
1. **Shot 1 (0.00–2.40 s, frames 0–57) s1_drop_impact:** 26 mm low 3/4 wide. Unobstructed 20-ft ochre container drops under real gravity and slams hard at 0.85 s (camera jolt, dark fracture crater, 18 ballistic concrete chunks, 22-droplet water-spray fan, dust/mist burst), visibly buckling the rear leg of a tall steel cargo rack holding 3 banded crates.
2. **Shot 2 (2.40–4.75 s, frames 58–113) s2_unfold_catch (Money Shot 1):** 25 mm clean side-on 3/4 profile with zero silhouette overlap (STRIDER-20 left, collapsing rack & crates center, Sal striding right). Buckled rack snaps at 3.25 s; crates fall at real 9.81 m/s^2 gravity (1.0 s fall); STRIDER-20 lunges and catches all 3 crates at 4.25 s with deep knee-bend weight absorption.
3. **Shot 3 (4.75–7.10 s, frames 114–170) s3_mug_overhead (Money Shot 2):** 48 mm f/2.8 steep 55-deg overhead close-up on a 91%-filled matte stoneware mug. Dark glossy coffee dominates the frame from frame 1, visibly surges right up to the rim from the catch shockwave via recordContainerSlosh, and settles to a calm mirror without spilling.
4. **Shot 4 (7.10–9.80 s, frames 171–235) s4_turn_sip_morning:** 27 mm medium-wide two-shot. Sal stops, turns toward STRIDER-20, glances up, and delivers "Morning." (9.05 s).
5. **Shot 5 (9.80–12.50 s, frames 236–299) s5_opposite_setdown:** 25 mm distinct low-angle opposite-side (+X) wide shot with full headroom. Unobstructed view of STRIDER-20 kneeling smoothly to set the 3 crates gently onto the wet concrete (10.0–11.65 s) while Sal watches calmly on the left.

## GPU Benchmark & Render Commands
- **GPU path verified:** Compile with -d:animWithGl and call renderGpuMovie(..., hip = false, resident = true, pipeline = false). The system OIDN package has no HIP module, so this film denoised on the CPU. For new work, put `build/oidn-2.5.1.x86_64.linux/lib` first in `LD_LIBRARY_PATH` and use `pipeline = true`, which is about 3.5 times faster at the same quality. This film's own settings traced with Vulkan ray queries (~8–12 ms GPU trace, ~380–705 ms/frame total with CPU OIDN at 640x360 @ 4 spp).
- **Measured Stage 2 full preview:** 300 frames (12.5 s @ 24 fps, 640x360, 4 spp) rendered in 6 min 44 s (~1.34 s/frame amortized including 35-frame pre-roll history).
- Compile:
  nim c --threads:on --hints:off -d:release -d:sculptDevelopment -d:animWithGl --path:src --path:. --nimcache:build/not_a_drop/gpu_cache -o:build/not_a_drop/not_a_drop_gpu examples/not_a_drop/not_a_drop.nim
- Render 300 frames:
  ./build/not_a_drop/not_a_drop_gpu --mode gpu_movie --out build/not_a_drop/s2_final_frames --width 640 --height 360 --samples 4 --workers 12 --first 0 --past 300
- Encode MP4:
  ffmpeg -y -framerate 24 -start_number 35 -i build/not_a_drop/s2_final_frames/%04d.ppm -frames:v 300 -c:v libx264 -pix_fmt yuv420p -crf 20 -preset medium -movflags +faststart build/not_a_drop/stage2_preview.mp4

## Honest Remaining Flaws (to fix in Stage 3)
1. **Shot 4 sip visibility:** Sal turns ~150 deg away from camera in Shot 4, so the mug-to-lips sip beat is occluded behind his back and his arm does not yet articulate upward to hold the rising sip mug. Fix by staging Shot 4 from a side-3/4 profile angle and driving a real arm-raise sip pose (or StageBuilder sip helper).
2. **Fork-to-crate contact geometry in Shot 2:** In stage2_still.png (frame 104), the steel forks align near the middle crate seam rather than cleanly underneath the bottom crate base, and the top/bottom crates still ride a kinematic catch arc rather than a physics-simulated rigid-body collision.
3. **Hero mug continuity in Shot 3:** The overhead mug close-up shows the full stoneware rim, handle, and strong 3D coffee surge/settle cleanly, but Sal's hand is not visibly gripping the handle in Shot 3 (to avoid the Stage 1 hand-clipping bug). Needs a clean side-positioned hand gripping the ear handle outside the cup wall.
4. **Hard-surface detail & patina:** STRIDER-20's silhouette and proportions are much clearer, but armor plates still need Breakwater/Ford GT surface detail (corrugated container skin on limbs, mech_kit hydraulic hoses/bolts/louvres, weathered scratches/rust, rising mug steam).
5. **Rain & Audio:** Still silent and dry-air (no falling rain streaks, puddle splash ripples, 48 kHz foley, or voice line yet).

## Engine Changes & Backups
- Stage 2: None (zero shared engine files modified; 770 lines total across examples/not_a_drop/*.nim).

