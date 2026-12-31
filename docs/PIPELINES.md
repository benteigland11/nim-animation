# Studio Pipelines Menu

Pick the production pipeline that matches your shot before writing code. Browse this menu anytime with `./sculpt pipelines`.
For individual symbols and techniques see [SCULPT.md](SCULPT.md); for worked shots see [EXAMPLES.md](EXAMPLES.md) (`./sculpt examples`).

## Pipeline Selection Matrix

| Scene / Shot Type | Pipeline | Key Commands | Departments & Skills |
|---|---|---|---|
| Dialogue, facial acting, intimate portrait | [Pipeline 1 — Character Dialogue & Intimate Portrait](#pipeline-1--character-dialogue--intimate-portrait) | `./sculpt story`, `./sculpt turntable`, `./sculpt scout --playblast`, `./sculpt inspect`, `./sculpt audio-check`, `./sculpt comp`, `./sculpt deliver --check-motion`, `./sculpt dailies` | [voice](../departments/voice/DEPARTMENT.md), [lookdev](../departments/lookdev/DEPARTMENT.md), [write-scene](../.agents/skills/write-scene/SKILL.md) |
| Vehicles, mecha, transformers, hard-surface props | [Pipeline 2 — Hard-Surface, Vehicles & Mecha](#pipeline-2--hard-surface-vehicles--mecha) | `./sculpt turntable --rigs overcast,rake,night --meter`, `./sculpt inspect`, `./sculpt scout --light-sweep --meter`, `./sculpt comp`, `./sculpt deliver`, `./sculpt dailies --wipe` | [lookdev](../departments/lookdev/DEPARTMENT.md), [sculpt-craft](../.agents/skills/sculpt-craft/SKILL.md) |
| Destruction, fights, stunts, ballistic kinetics, VFX | [Pipeline 3 — Destruction, Kinetics & VFX](#pipeline-3--destruction-kinetics--vfx) | `./sculpt scout --playblast --arcs`, `./sculpt inspect`, `./sculpt audio-check`, `./sculpt comp`, `./sculpt deliver` | [sound-design](../departments/sound-design/DEPARTMENT.md), [sculpt-craft](../.agents/skills/sculpt-craft/SKILL.md) |
| Architectural interiors, outdoor terrain, mood studies | [Pipeline 4 — Architectural & Outdoor Environment LookDev](#pipeline-4--architectural--outdoor-environment-lookdev) | `./sculpt scout --light-sweep --meter`, `./sculpt inspect`, `./sculpt comp`, `./sculpt deliver` | [lookdev](../departments/lookdev/DEPARTMENT.md), [compose-scene](../.agents/skills/compose-scene/SKILL.md), [lookdev-and-audio](../.agents/skills/lookdev-and-audio/SKILL.md) |

---

## Canonical Vulkan GPU Rendering Contract (All Pipelines)

- **Linux compile (Vulkan ray-query + GPU deform + HIP-OIDN):**
  ```bash
  export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}"
  nim c -d:release --threads:on --passC:-march=native -d:sculptDevelopment -d:animWithGl -d:sculptRayQuery -d:sculptGpuDeform --path:src --path:. <shot.nim>
  ```
- **Default `renderGpuFinal` call (never downgrade silently):** Keep the 2× `finalRender` sensor (`let preset = take(w div 2, spp, 12, height = h div 2).finalRender`) and call `movie.renderGpuFinal(dir, first, past, device, preset, overlap = true)` **without** `.nativeDelivery(...)` and **without** explicit `pipeline = true` / `resident = true` / `hip = true`. Leaving those unset lets `defaultGpuPipeline` enable **2× supersampling + `ADAPTIVE_DETAIL` + `temporal-uncertainty-v1` + `LIGHT_VARIANCE` + zero-copy HIP-OIDN**. Start 2× adaptive delivery at `spp = 4` (`16` max rays/output px, `you_quit` default; `6–8` only for extreme dark close-ups).
- **Several lights:** Use as many `ex.light.air.pointLight(...)` lamps and glowing meshes as the scene needs. One sampler serves them all: what the camera sees directly gets every lamp, and each bounce traces one shadow ray to a light picked by how much it really sends there. Glowing meshes no longer jump in cost at 12 triangles. Bokeh orbs that should not light the set can still use `dualSurface` `emitRed`/`emitGreen`/`emitBlue` (`m.glow = vec3(0)`). Measure a setup with `benchmarks/many_lights.nim`.
- **Slow compile?** `./sculpt build <shot.nim> -o build/shot` with the flags above keeps its cache and [skips what has not changed](../examples/sculpt/AUTHORING.md#keep-builds-fast).
- **One render per card:** Check `/sys/class/drm/card*/device/gpu_busy_percent` first. A shared card makes `gpuExecMs` itself grow, by 1.6 to 1.9 times in the Steady film, so timings taken then say nothing about the engine.
- **Crisp hair & portrait focus (avoid fuzzy hair):** In `finish.glsl`, any pixel with `|blurRadius| > 0.75 px` runs a 5×5 spatial blur and turns OFF `detail()` sharpening. Never shoot close-up hair at `f/2.0` focused only on the eyes — use `f/4.5–f/5.6` with `holdFocus(..., portraitBand)` on singles (`f/5.6–f/8.0` on two/three-shots) so rear hair stays `< 0.60 px` blur radius, render dark candlelit close-ups at `>= 1920×800` (studio standard `2304×960` `finalRender()`) and `spp = 8` (verify 1:1 raw PPM vs encoded MP4 hair crops), keep subtle film grain (`light.grain = 0.004`), and encode with **`-crf 10 -tune grain -preset slow`** (matching `examples/cafe/quit.sh`) instead of plain `--crf 12`.
- **Cinema grade & encode:** Apply grading natively on the GPU via `ex.light.applyCompGradeToLight(gradeCandlelight())` (never `withPostLinear`, which breaks the fused GPU pipeline).
- **Modern fitted shoulders & sleeves:** Never call legacy `dressTorso(..., drape = nil)` with un-eased `patterns[tweed]`/`pullover` on hero actors — always use `fittedHuman.bakeHuman` + `fittedTorso` (`eyeToSocket = 245` adult male / `235` adult female) + `easedCut` + `loungeFit`/`knitFit` (`scye = 0.55–0.59`, `sleeve = 4–5`) + `prepareDrape(..., support = ShoulderSupport.responsive, sleeveCloth = tailoredSleeves)`.

---

## Pipeline 1 — Character Dialogue & Intimate Portrait

Use for human performances, close-ups, dining/café conversations, and subtext-driven beats.
*Reference shots:* [make_a_wish.nim](../examples/make_a_wish/make_a_wish.nim), [you_quit.nim](../examples/cafe/you_quit.nim).

1. **Story & light plan:** Author beats, turns, holds, and motivated key direction (`./sculpt new beats.nim --template story`), then audit timing with `./sculpt story beats.nim`.
2. **Cast & lookdev sign-off:** Lock facial identity, hair groom, wardrobe fit, and skin response on a multi-rig turntable before staging:
   `./sculpt turntable <cast_asset.nim> --rigs overcast,rake,night --meter`
3. **Real dialogue & waveform-true sync:** Never use formant vocoders for film dialogue. Direct lines via `departments/voice` (`departments/voice/tts_bridge.py` + `departments/voice/scene_mixer.py`) for real neural TTS and `faster_whisper` word-level alignment (`<scene>_aligned.json`), then gate the mix with `./sculpt audio-check <mix.wav>`. Frontier dialogue defaults to Gemini; switch a run to Grok with `--provider grok` after setting `XAI_API_KEY` locally (`departments/voice/DEPARTMENT.md`).
   For [recorded dialogue](../examples/office/call_take.nim), pass the final isolated mono 48 kHz PCM16 WAV to `readDelivery`. Then call `actorLine(who, start, voice, phones, windows)`. The engine measures the waveform once and aligns phone boundaries to its sound changes. Keep the windows local to the line and place the same audio at `start` in the dub. [Composed scenes](../tests/sculpt/recorded_scene.nim) use `say "maya", voice.recordedSpeech(phones, windows), atSec = 0.35`. The take owns the duration, even during a retimed walk. Plain text is for silent rehearsal. Compare a pause, a lip closure and the next vowel with `./sculpt show speech-sync`.
   When speech and a smile overlap, apply the smile to the sampled face and pass the same performance to `carrySpeech`. For laughter during dialogue, use `let reading = plan.playAt(tick).laughing(puff)`, layer facial accents on `reading.speech.face`, then use `pose.carrySpeech(reading)`. The recorded jaw stroke includes the laugh and preserves consonant contact. Independent corner pulls follow lip rounding. Check both the open smile and a rounded vowel with `./sculpt test expressions`.
   For a recorded laugh, use [voice cues](../src/sculpt/voicetake.nim) to drive the jaw and shoulders from the same dry take as the dub. For [Meadow Waltz](../examples/outskirts/invitation.nim), run `python3 examples/outskirts/meadow_mix.py "$work" --prepare-chuckle` before rendering and set `MEADOW_CHUCKLE="$work/chuckle.wav"` for every render and pickup. Mix from that same work directory.
4. **Blocking playblast:** Stage cast, eyelines, and prop contacts (`./sculpt new scene.nim --template character`), then work out rhythm and framing in grey with `./sculpt clay <scene.nim>` ([working-mode](../.agents/skills/working-mode/SKILL.md)). Use `./sculpt scout <scene.nim> --playblast` once light matters.
5. **Preflight & continuity audit:** Run `./sculpt inspect <scene.nim> --frames 0,24,48 --audio <mix.wav>` to catch dress-pass crossings, ground/seat contacts, eyeline drift, and audio issues before hero renders.
6. **Linear AOV finishing:** Grade linear AOV passes with `./sculpt comp <aov_dir> --out <graded.png> --meter` (or Nim linear grade presets such as `gradeCandlelight` in [aov_comp.nim](../src/sculpt/aov_comp.nim)).
7. **Master delivery & dailies:** Encode BT.709 H.264 + 48 kHz AAC with motion/black-frame guards and cut a slated review movie:
   `./sculpt deliver <frames_dir> --out <master.mp4> --audio <mix.wav> --check-motion`
   `./sculpt dailies <master.mp4> --out <dailies.mp4> --shot <SHOT> --version v01`

---

## Pipeline 2 — Hard-Surface, Vehicles & Mecha

Use for automobiles, transforming robots, aircraft, precision instruments, and articulated assemblies.
*Reference shots:* [ux_surface_network_proof.nim](../examples/sculpt/ux_surface_network_proof.nim), [race_gt.nim](../examples/ford_gt/race_gt.nim).

1. **Mathematical surface contract & foundry:** Build primary skins from shared boundary curves with `surfaceNetwork` ([surface_network.nim](../src/sculpt/surface_network.nim)) and craft bevelled hardware from `mech_kit` ([mech_kit.nim](../src/sculpt/mech_kit.nim))—never loose un-beveled `moveBy` blocks.
2. **Multi-rig asset lookdev:** Sign off silhouette, specular rolloff, clearcoat, and seam gaps across lighting rigs with metering:
   `./sculpt turntable <asset.nim> --rigs overcast,rake,night --meter`
3. **Clearance & mass hierarchy audit:** Run `./sculpt inspect <scene.nim> --frames 0,24,48` to verify dressed `assemblyCrossings`, `auditNetworkSeams`, and `auditMassHierarchy` before rendering motion.

   For transforming assemblies, declare protected pairs with `machineInspection` and bind the parked inventory with `bindMachine`. Check poses for stock, support and containment, then sweep protected mesh pairs between poses. Increase rig substeps at fast turns and releases. Review both witnessed contacts and unresolved intervals before rendering. See `./sculpt show motion-sweep`.
   To return from an interrupted transform, declare independent controls and permanent guards. Use `planChange` to search from the exact live settings to either endpoint. Rehearse the returned strokes at higher resolution before shooting. See `./sculpt show machine-route`.
   To run, fall or flip during a transformation, sample a reversible shape track independently of stride and world motion. Sweep protected panels locally, then check the mounted mesh against the actual scenery in world space.
   To catch a fall mid-transformation, branch from the measured mass centre, velocity, attitude, spin, dial and dial rate. Check the pressure against both soles through compression and rebound, then sweep the chosen route. Use `./sculpt show machine-landing`.
   For a drift into a running transformation, declare the nominal brake and fold clock with `driftRun`. For a contact-driven turn, bake local dressed stock, rolling tread and contact changes with `bakeSkid`. Share normal load across the touching patches and use `integrateSkid` to advance momentum. Fit two load biases with `matchExit` and keep those biases fixed for the overhead comparison. Disable hand friction and boot friction separately. Check the angular impulse of each contact over the drive and catch intervals with `impulseBetween`. Use the solved centre, yaw and `timeAtDistance` for the picture and dust. Start `runOut` at the measured speed and drive footfalls by `runTime`. Sweep protected pairs, loaded patches and planted treads in world space. See `./sculpt show skid-turn` and `./sculpt show drift-run`.
   For a split landing, set the distance between boots before first contact and check both stay planted. Use `splitCatch` and `-d:needleSplit`.
   To conserve three-axis angular momentum through an airborne fold, specify a landing attitude and world spin budget. Compute `incomingSpin` during each pressure pass and `spinFlight` after accepting the hips. The solved release orientation must be available to the preceding shot. Use directed keys when the launch and midair poses are already locked. See `./sculpt show machine-spin`.
   When a fixed stance fails, try a forward recovery step. Call `stepCarry` inside the pose used by the load solver and renderer. For anticipated impact, check world chest angle and angular rate across touchdown. The feet can level out while the chest keeps turning. For a sliding catch, use `slidingCatch` with a positive prelift duration and a `groundBrake` that lasts through the second contact. Apply the skid to masses, contacts, camera and effects. Use the active sole alone from first contact until the second boot lands. Check that the mass centre is still dropping at the second strike and that forward speed then falls as pressure moves to that boot. Rebuild the dressed rig for each pressure correction, then recheck the world-space load, floor and panel clearances. See `./sculpt show machine-step`. Audit the entire path at multiple rates and compare the tracking lens to a locked profile when the motion still reads incorrectly.
4. **Directional light sweep & metering:** Validate key azimuth, reflection continuity, and AgX dynamic range without fake fill cards:
   `./sculpt scout <scene.nim> --light-sweep --meter`
5. **Linear AOV compositing:** Refine specular/emission lobes, atmospheric depth, and bloom via `./sculpt comp <aov_dir> --out <graded.png> --meter`.
6. **Delivery & A/B wipe:** Package the verified master and compare iterations side-by-side or split-screen:
   `./sculpt deliver <frames_dir> --out <master.mp4> --audio <mix.wav> --check-motion`
   `./sculpt dailies --wipe <v1.mp4> <v2.mp4> --out <wipe.mp4>`

---

## Pipeline 3 — Destruction, Kinetics & VFX

Use for rigid-body impacts, wall fractures, heavy combat choreography, and coupled debris/dust/sparks.
*Reference shots:* [rematch/film.nim](../examples/rematch/film.nim), [destruction_demo.nim](../examples/sculpt/destruction_demo.nim).

1. **Physics & momentum bake:** Drive trajectories with `momentum_choreo` ([momentum_choreo.nim](../src/sculpt/momentum_choreo.nim)) and bake rigid/fracture takes (`bakeRig`, `addFracturedWall`) so mass, impulse, and secondary debris share one deterministic timeline.
2. **Clay, then playblast with motion arcs:** Settle timing and contact in grey with `./sculpt clay <scene.nim> --start A --end B`, seconds after each change ([working-mode](../.agents/skills/working-mode/SKILL.md)). Then inspect timing, ballistic parabolas, and staging clarity fast via `./sculpt scout <scene.nim> --playblast --arcs`.
3. **Motion physics & temporal continuity audit:** Run `./sculpt inspect <scene.nim> --frames 0,24,48` (`auditMotionPhysics`, contact clearance, and frame-to-frame continuity) before hero renders.
4. **Coupled 48 kHz foley & QA:** Drive dry foley atoms or fracture impacts from the baked contact ticks (`departments/sound-design`), then pass `./sculpt audio-check <mix.wav>`.
   For [Underdog](../examples/underdog/README.md#sound-design), run `bash examples/underdog/rescore.sh build/underdog-film evidence/underdog` to remix a finished cut from its own cues. This copies the picture stream, verifies its hash and checks audio duration. Use `examples/rematch/voices.nim` with `--action examples/underdog/foley` to drive the two machines from joint speed and free flight. Mix panel travel and impacts separately. The older `--split` mode exposes Rematch stems.
5. **Linear AOV compositing:** Balance volumetric dust optical depth, sparks/emission glow, and vector motion blur via `./sculpt comp <aov_dir> --out <graded.png> --meter`.
6. **Iterate without rendering it all again:** Give each version its own folder beside the last (`build/film1`, `build/film2`) and render with [frames.py](../examples/rematch/frames.py). Shots that would come out the same are linked from the last version, see `./sculpt show changed-shots`. Settle blocking and cameras on `board` previews and `scout` stills first, since those cost seconds.
7. **Delivery:** Encode and verify frame uniqueness and synced audio via `./sculpt deliver <frames_dir> --out <master.mp4> --audio <mix.wav> --check-motion`.

---

## Pipeline 4 — Architectural & Outdoor Environment LookDev

Use for 360°-enclosed architectural rooms, outdoor worlds, weather/atmosphere studies, and lighting proofs.
*Reference shots:* [parisian_atelier_salon.nim](../examples/environments/parisian_atelier_salon.nim), [arrakis_live_control.nim](../examples/environments/arrakis_live_control.nim).

1. **Enclosed set & grounding:** Author interiors with `architecturalRoom` ([room_dsl.nim](../src/sculpt/room_dsl.nim)) or terrains/skies with `environment` ([environment.nim](../src/sculpt/environment.nim)), using raytraced Contact/Cavity AO, multi-bounce GI (`bounces >= 4`), and calibrated linear albedos so corners and furniture bases stay grounded.
2. **Multi-angle scout & directional light sweep:** Check composition across cameras and verify physical sky/sun angles + `departments/lookdev/metrics.py` exposure/DR telemetry:
   `./sculpt scout <scene.nim> --frames 0,24,48 --meter`
   `./sculpt scout <scene.nim> --light-sweep --meter`
3. **Preflight & AOV finishing:** Clear all realism/placement warnings with `./sculpt inspect <scene.nim>`, then tune atmosphere/fog/exposure cleanly in linear space via `./sculpt comp <aov_dir> --out <graded.png> --meter`.
4. **Delivery:** Export the verified master via `./sculpt deliver <frames_dir> --out <master.mp4> --check-motion` (and compare lighting passes with `./sculpt sheet --compare <before.png> <after.png> --out <diff.png>`).

---

## Adding a New Pipeline

1. Add one row to the **Pipeline Selection Matrix** above and a concise numbered section (5–7 concrete steps using verified `./sculpt` commands and department paths) right here in `docs/PIPELINES.md`—never add workflow prose to `AGENTS.md`.
2. Link only real files, examples, and CLI subcommands; add any new atomic techniques to [SCULPT.md](SCULPT.md).
3. Run `python3 tests/sculpt/test_harness_links.py` to verify every path, link, and command stays green.
