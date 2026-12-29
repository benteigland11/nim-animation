---
name: compose-scene
description: Progressive-disclosure workflow for creating, staging, lighting, animating, verifying, and rendering multi-domain 3D scenes and shots in nim_animation. Load this skill whenever creating or extending a 3D scene, interior, transforming rig, prop interaction, destruction/VFX shot, camera edit, or synchronized 48 kHz audio track in Nim.
---

# Composing 3D Scenes in `nim_animation` (`sculpt/compose`)

If the shot tells a story, plan its beats, pacing and light first with the [write-scene](../write-scene/SKILL.md) skill and `./sculpt story`.

Start every new multi-domain scene or prototype with **ONE import** (`import sculpt/compose`) and the **`composeScene`** macro. For locked production film-channel shots, promote to `import sculpt/production` with `-d:sculptProduction` (`./sculpt list --channel production`).

## Fast CLI Loop (Discover -> Scaffold -> Inspect -> Scout -> Sheet -> Audio)

```sh
./sculpt brief                                        # Compact LLM capability cheatsheet (<120 lines)
./sculpt brief --domain geometry                      # Focused domain card (<30 lines)
./sculpt list --domain cast                           # Browse topics filtered by domain
./sculpt new scene.nim --template character           # Compilable scaffold (interior|character|transformer|destruction|outdoor)
./sculpt inspect scene.nim --frames 0,24              # nim check + --inspect / auditScene preflight (+ --audio mix.wav)
./sculpt scout scene.nim --frames 0,24,48 --meter     # Fast 2-spp OIDN scout + LookDev metrics.py (meter.json) + sheet.png
./sculpt scout scene.nim --light-sweep --meter        # 4-azimuth physical sun-angle sweep + metering + sheet.png
./sculpt sheet frames/ --out sheet.png --audit a.json # Any-aspect labeled contact sheet with PASS/WARN/FAIL badges
./sculpt sheet --compare before.png after.png --out diff.png  # Side-by-side BEFORE | AFTER visual regression diff
./sculpt audio-check build/out/mix.wav                # 48 kHz Sound Design Department QA gate
./sculpt test compose_unified                         # Run by catalog topic OR tests/sculpt/<name>.nim
```

`import sculpt/compose` re-exports all major domain compilers and helpers with **zero symbol collisions**:
- **Time, Space & Angles:** `secs(1.5)` / `sec(1.5)` -> 48 kHz `Tick`, `pt(x, y, z)`, `vec(x, y, z)`, `yawDeg(30)`, `pitchDeg(d)`, `rollDeg(d)`, `degRad(d)`.
- **Linear-RGB Palette (`sculpt/palette`):** Sculpt shades in scene-referred **linear RGB** (never pass raw sRGB floats into `enamel(vec3(...))`). Use `srgb(0.8, 0.1, 0.1)`, `hexColor("#C41E1A")`, `enamelSrgb(...)`, `enamelHex("#1E3A5F", coat = 0.9)`, or calibrated presets: `paintMarkIVRed()`, `paintCrimson()`, `paintNavy()`, `paintRacingGreen()`, `paintSlateBlue()`, `paintWarmWhite()`, `paintMatteBlack()`, `brushedAluminum()`, `machinedSteel()`, `chromeTrim()`, `agedBrass()`, `castIron()`, `rawConcrete()`, `weatheredAsphalt()`, `wetAsphalt()`, `warmOak()`, `plasterWall()`, `ceramicWhite()`, `rubberTire()`, `smokedGlass()`, `clearGlass()`, `opticalDepth(density, thicknessM)`, and `calibratedDustDensity(targetTau = 0.45, cloudThicknessM = 1.8)`.
- **Domain Compilers:** `composeScene`, `architecturalRoom`, `environment` (`set: world`), `defaultActor` (`actors:` / `` `cast`: ``), `rigidAssembly`, `groundedRig`, `vehicleShell`, `morphPlan`, `spatialAssembly`, `ceramicMugSpec`, `tumblerSpec`, `hardcoverBookSpec`, `addFracturedWall`, `defaultFractureSpec`, `defaultFractureStyle`, `renderFractureFoleyWav`, `bakeRig`, `take`, `cinematic`, `audioSummary`.
- **Specialized Geometry Craft (optional extra imports):**
  - `import sculpt/surface_network`: `surfaceNetwork` (`curve`, `panel`, `recess`), exact surface/seam mounting (`onSurface`, `alongSeam`, `inOpening`), `auditNetworkSeams`, plus general-purpose single-contract trimmed-aperture helpers (`bodySkin`, `trimmedOpeningPatch`, `circularArchFlank`).
  - `import sculpt/mech_kit`: pressed-shell craft foundry (`CaseworkKind` `ckPlate`/`ckFairing`/`ckCowl`/`ckShield`/`ckCasque`, `caseworkMesh`, `emitCasework`, `emitDial`, `emitBeam`), `assemblyPlate`, `layeredStack`, `hydraulicRam`, `clippedDecalMesh` / `emitClippedDecal`, and `detailPass` (`boltRow`, `boltRing`, `louvreBank`, `ribArray`, `pipingRun`, `casework`, `dial`, `beam`).
  - **Armor & Physics Guardrails:** `hullKind = hkPressedShell` for crowned armor shells; `auditMassHierarchy(recipe, maxChildToParentRatio = 1.25)` for stable joint mass ratios.

---

## The 6-Principle Craft Philosophy & 5-Pass Discipline

Follow these six transferable principles on every scene, vehicle, character, interior, or mechanical assembly:

1. **One Mathematical Contract Per Assembly:** Derive outer skins, cut openings, depth return walls, gaskets, cover lenses, and mounted hardware from **one shared analytic surface or curve network** (`surfaceNetwork` + `trimmedOpeningPatch` + `circularArchFlank` + `onSurface` / `alongSeam` / `inOpening`) — never slap decoupled `moveBy` pods onto curved hulls.
2. **Craft Foundry First:** Build hero anatomy, armor, machinery, and props from pre-normalized pressed curved shells and mechanical primitives (`mech_kit`: `emitCasework(ckFairing|ckCowl|ckShield|ckCasque|ckPlate)`, `emitDial`, `emitBeam`, `layeredStack`, `hydraulicRam`, `assemblyPlate`) — avoid raw un-beveled `blockMesh` hero boxes.
3. **Sub-Second Visual Scout Loop (5-Pass Order):** Iterate at 2 spp @ ~608 px with OIDN via `./sculpt scout scene.nim --frames 0,24,48` in strict 5-pass discipline:
   - **Pass 1 — Silhouette & Fit:** Proportions, framing, horizon, major masses.
   - **Pass 2 — Dressed Clearance:** Seam alignment, shutlines, zero interpenetration, grounded contacts.
   - **Pass 3 — Secondary Motion:** Hinges, rams, hoses, cloth, slosh, spring/recoil follow-through.
   - **Pass 4 — Physical Light Sweep & Metering:** `./sculpt scout scene.nim --light-sweep --meter` to verify contrast, highlight roll-off, DR stops, clipped white %, and hue skew.
   - **Pass 5 — Final Render:** Commit to full samples/resolution only after Passes 1–4 are clean.
4. **Audit the Dressed World:** Gate every iteration with `./sculpt inspect scene.nim` (dressed `assemblyCrossings` clearance + framing `maxExtent < 1.0` + `auditScene`), radiometric metering (`.cartograph/departments/lookdev/metrics.py` / `meter.json`), and `./sculpt audio-check` on 48 kHz mixes.
5. **Physically Grounded Sky & Directional Light Sweeps:** Drive specular contrast from real skies, atmosphere, optics, and directional sun sweeps (`lateAfternoonCloudSky` + `applyPhysicalAtmosphere` + `fmAgX` + `tintedGlass` + `./sculpt scout --light-sweep`) instead of hanging fake overhead studio light cards inside the frame.
6. **Never Accept Visible Defects — Keep Before/After Diffs:** When fixing any visual, geometric, or lighting defect, generate and inspect a side-by-side regression proof with `./sculpt sheet --compare before.png after.png --out diff.png` before closing the pass.

---

## The 4-Level Progressive Disclosure Ladder

Work from top to bottom—only drop down a level when a shot genuinely needs tighter artistic or physical control:

| Level | Surface | When to Use |
| :--- | :--- | :--- |
| **Level 0 — Director Cue Sheet** | `import sculpt/compose` + `composeScene("name"):` with `look`, `set:`, `hero:`, `actors:`, `fx:`, `cameras:` | 80% of scenes: rooms, yards, outdoor worlds, one-line actors (`actor`/`walk`/`grab`/`lookAt`/`say`), grounded transformers, sloshing vessels, fracture VFX, bursts, multi-cut cameras, `scene.verify()`, and merged 48 kHz `compileAudio()`. |
| **Level 1 — Named Presets & Palette** | `lookGoldenHourSalon`, `lookIndustrialYard`, `lookNightPort`, `lookDesertDusk`, `lookOvercastStudio`; `styleHeavyIndustrial`, `styleRescueRed`, `styleGildedSalon`; `palette` finishes; `overrideFinish`; `RoomOverrides`; `RigDressOverrides` | Restyle lighting, film stocks, linear-RGB paints/metals, or per-part/per-wall hooks without rebuilding geometry or physics. |
| **Level 2 — Domain & Geometry Compilers** | `architecturalRoom`, `environment`, `rigidAssembly`, `groundedRig`, `vehicleShell`, `morphPlan`, `surfaceNetwork`, `mech_kit`, `addFracturedWall` | Author custom rooms, sloped outdoor worlds, compound-curved shutline bodywork, hard-surface hardware stacks, multi-body physics rigs, or fracture walls declaratively. |
| **Level 3 — Direct Metal** | `layer:` (`ex: var Exposure`, `ctx: SceneContext`) and `raw:` (`scene: ComposedScene`, `stage: SceneStage`) inside `composeScene` | Inject custom procedural `Mesh`es, custom shaders, point lights, bespoke `HeterogeneousVolume`s, or direct `SceneStage` mutations without leaving `composeScene`. |

---

## Photorealistic Lighting Checklist (Avoid Cartoon/Clay Lighting)

Cartoon or clay-like renders almost always come from flat lighting, uniform skies, uncalibrated sRGB albedos, or missing bounces. Enforce these six rules on every scene:

1. **Motivated raking key + real shadow contrast (never flat frontal light):** Aim the sun/key at a low-to-mid grazing or side-back angle (**12°–35° elevation, 45°–125° off camera axis**) so forms carve 3D relief with real shadow troughs instead of flat headlamp illumination.
2. **Give specular surfaces real contrast to reflect:** Glossy paint, glass, metal, and wet tarmac read as clay under a uniform sky. Use high-contrast sky/horizon gradients (`automotiveDaylightSky`, `daylight`, `nightSky`, or `lookIndustrialYard` / `lookGoldenHourSalon`) plus off-camera `stripSoftbox` / window reflection cards (**positioned outside the camera frustum**) so curved bevels catch crisp highlight ribbons.
3. **Never type sRGB numbers into linear RGB albedos:** Linear diffuse values `> 0.65` glow like cartoon cel-shading and wash out shadow contact. Always use `sculpt/palette` (`srgb(...)`, `hexColor(...)`, `enamelHex(...)`, `paintMarkIVRed()`, `rawConcrete()`, `weatheredAsphalt()`).
4. **Physical camera & filmic response (`fmAgX`, calibrated bounces & micro-finish):** Use `fmAgX` filmic tone mapping, 4 light bounces indoors and at least 2 outdoors (`climate.bounces`), subtle optical finish (`bloom ~ 0.04–0.08`, `halation ~ 0.01`, `grain ~ 0.012`), beveled edges (`assemblyPlate`, `bevel > 0`), and `meter` (`stopsTo`) to verify exposure instead of guessing.
5. **Leave the default realism on.** Nobody should have to ask for it. Every route has it: `composeScene` (with or without a look), `SceneStage`, and `environment` worlds rendered on their own. For a film lit by hand, call `natural(film)` once. Many older examples are lit by hand, so copy their technique and not their lighting; `./sculpt show` marks them. A composed scene already gives plain finishes wear and grain, dresses actors in woven cloth, puts buildings and open country around a `yard`, adds clouds lit by your sun and haze over distance, and keeps room air clear. `inspect` and `scout` then warn about what is left:

   | Warning | Do this |
   | :--- | :--- |
   | `PLAIN_SURFACES` | Moving meshes cannot get wear automatically. Give them `everydayCloth`, a textile or a `material`. |
   | `FLOATING_SET` | Use `room`, or `unseenRoom` and `skyPane` around a small set. Leave the sun's side open. |
   | `EMPTY_PLACE` | Keep the yard's surroundings, or add `neighbours`, terrain or trees. |
   | `BLANK_SKY` | Set `climate.clouds`, or use a cloud sky from `sculpt/palette`. |
   | `CRISP_DISTANCE` | Set `climate.visibility` in metres. 3200 is the default. |
   | `BARE_GROUND` | Add `openCountry` for stones and grass, or `slabPaving` or `weatheredAsphalt`. |
   | `FEW_BOUNCES` | Use at least 4 bounces indoors. |
   | `MILKY_BLACKS` | Remove haze before touching the lights. |
   | `BLANK_WHITES` | Lower exposure, or put a darker surface under a pale subject. |
   | `ONE_HUE` | Move the sun toward white and cool the sky. |

   Fix every one, or be able to say why the shot wants it. For stylised, clay or product work call `scene.stage.withPristine()`, or pass path prefixes to keep only some pieces plain. The automatic wear is only a floor: hero objects still need their own material, with wear on rims and edges and structure at the scale of the shot. If 12 and 256 denoised samples show the same texture, fix the material, not the sample count.
6. **Verify lighting & reflections with `./sculpt inspect` + `./sculpt sheet`** before committing to a full render — check for light-card frustum intrusions, blown-out albedos, flat shadow contrast, and opaque dust volumes (`opticalDepth` `tau` in `0.2..0.7`).

---

## Motion & Catch Physics (`import sculpt/momentum_choreo`)

Never hand-key airborne mid-air braking, 1-frame dead stops, magic mid-air spin reversals, or wrong-way braking leans. Drive heavy-body jumps, skids, catches, and anchored swings with the exact solvers in `sculpt/momentum_choreo` and gate every authored trajectory with `auditMotionPhysics` (`sculpt/preflight`):

1. **Airborne Jumps & Flips (`ballisticFlight`):** Use `ballisticFlight(startPos, startVel, durationSec, initialAngVel, inertiaFn = ...)` for exact parabolic CoM motion (`r0 + v0*t + 0.5*g*t^2` + optional explicit `thrustFn`) and conserved angular momentum `L = I(t)*omega(t)` (use `tuckExtendCurve` so tucking mid-air genuinely accelerates the flip and opening limbs slows rotation before touchdown).
2. **Finite Heavy-Body Skids (`skidArrest`):** Use `skidArrest(entryPos, entryVel, mu = 0.65, massKg = 10000.0, strokeM = 0.55)` for exact Coulomb braking distance `v_h^2 / (2*mu*g)`, gravito-inertial lean *into* the braking acceleration vector (`theta = atan(a_h / g)`), damped vertical compression/rebound (`compressionM`), and `slipPower` for sparks and scrape foley.
3. **3-Point Tumble Catch (`palmCatch`):** Use `palmCatch(entryPos, entryVel, entryPitchRad, entryPitchRateRad, reachAheadM = 1.4)` to plant a reach-ahead palm contact point that arrests forward tumble pitch rate and transitions cleanly through `footPlantPhase` (`0..1`) to upright recovery.
4. **Anchored Whip-Turns & Swings (`grabPivot`):** Use `grabPivot(entryPos, entryVel, anchorPos, armLen, dragCoeff = 0.15, releaseAngleRad = 1.57)` to convert linear momentum into an anchored circular/pendulum swing with radial tension `m*v_t^2/R`, centripetal lean, and exact tangent release velocity.
5. **Pose Bridge & Mandatory Preflight Gate:** Convert samples to Sculpt poses with `leanPoseFromUp(sample)` / `poseAt(samples, tick)` and assert `auditMotionPhysics(samples, fps = 24, maxGs = 6.0).len == 0` to block `PHANTOM_AIR_FORCE`, `INSTANT_STOP_VIOLATION`, `WRONG_LEAN_DIRECTION`, and `UNEARNED_AIR_SPIN`.

---

## Starter Recipes (Copy-Paste & Adapt)

### Recipe 1: Interior + Character Blocking (`actors:`) + Live Sloshing Mug

```nim
import sculpt/compose

architecturalRoom morningCafe:
  size = (5.8, 6.2, 3.6)
  ceiling = ckCoffered
  chandelier = false
  floor = fkInlaidMarble
  tileSize = 0.60
  wall left:  frenchArchWindows(count = 1, drapes = false, streetBackdrop = false)
  wall back:  walnutBoiserie(mirror = false, sconces = true)
  wall right: enclosedPlaster()
  wall rear:  enclosedPlaster()

let tableSite = root().child("counter", moveBy(0.8, 0.0, 0.0))
let scene = composeScene("morning_cafe"):
  look lookGoldenHourSalon(wsLeft)
  set:
    room morningCafeSpec(), sunShaft = false, practicalLights = true
  hero:
    vessel "mug", at = (0.8, 0.78, 0.0), finish = ceramicWhite()
  actors:
    actor "maya", at = (0.0, 0.0, 1.2), facing = (0.8, 0.0, 0.0), outfit = ofBarista, build = abAverage
    walk  "maya", to = (0.8, 0.0, 0.4), fromSec = 0.0, toSec = 1.6
    grab  "maya", prop = "mug", atSec = 1.6
    lookAt "maya", "mug"
    say   "maya", "Fresh pour.", atSec = 0.3, duration = 1.2
  fx:
    entropy 0.08
    opticalPrint printStock(streak = 0.10'f32, contrast = 1.02'f32)
  cameras:
    cut "wide",  at = secs(0.0), eye = (2.3, 1.45, 2.4), aim = (0.4, 1.0, 0.4), mm = 35, fstop = 4.0
    cut "close", at = secs(2.4), eye = (1.5, 1.25, 1.0), aim = (0.8, 0.98, 0.05), mm = 50, fstop = 2.8
  layer:
    ex.art.addTurnedBistroTable(tableSite, width = 0.92'f32, depth = 0.64'f32, height = 0.76'f32,
                                topFinish = ceramicWhite(), woodFinish = warmOak(), brassFinish = agedBrass())

let audio = scene.compileAudio(secs(4.5))
discard scene.renderStills("build/morning_cafe", [0, 48, 72], take(720, 16, 8, height = 440).cinematic)
```

One-line actor presets: `defaultActor(name, outfit, build, skinTone)` supports `ofBarista`, `ofFormal`, `ofWorkwear`, `ofPitCrew`, `ofCasual` and `abCompact`, `abAverage`, `abTall`.

### Recipe 2: Outdoor `WorldEnvironment` (`set: world`) with Automatic Terrain Grounding

```nim
import sculpt/compose

let env = myOutdoorWorld() # declared via `environment myOutdoorWorld:` with `ground(x, z):`
let scene = composeScene("ridge_walk"):
  set:
    world env
  actors:
    actor "scout", at = (0.0, 0.0, 0.0), facing = (1.4, 0.0, -0.6), outfit = ofWorkwear, build = abTall
    walk  "scout", to = (1.4, 0.0, -0.6), fromSec = 0.0, toSec = 2.2
  cameras:
    cut "establish", at = secs(0.0), eye = (0.6, 3.0, 3.2), aim = (0.5, 2.2, -0.3), mm = 35, fstop = 4.0
    cut "follow",    at = secs(1.5), eye = (2.8, 3.2, 1.6), aim = (1.2, 2.4, -0.5), mm = 50, fstop = 4.0
```

`set: world env` mounts static terrain, live 48 kHz layers, mist, practical lights, anchors, wind audio, and binds `scene.groundY(x, z)` so actors and props stay seated on slopes automatically.

### Recipe 3: Grounded Transforming Machine (`transformer`) + Hard-Surface Craft

```nim
import sculpt/compose
from ../ironclad/ironclad import
  ironcladRig, ironcladDuration, ironcladUpperBody,
  ironcladGrounding, ironcladShell, ironcladMorph

let rigTake = bakeRig(ironcladRig, "build/ironclad_run", "ironclad")
let scene = composeScene("ironclad_yard"):
  look lookIndustrialYard(sunAzimuthDeg = 128'f32, sunElevDeg = 22'f32)
  set:
    yard size = 32.0, finish = weatheredAsphalt(), centerZ = -1.5
  hero:
    transformer ironcladRig, rigTake, ironcladGrounding(), ironcladShell(),
                ironcladMorph(), styleHeavyIndustrial(),
                upperBodyParts = ironcladUpperBody
  cameras:
    cut "approach", at = secs(0.0), eye = (3.15, 1.18, -0.55), aim = (0.0, 0.78, -3.95), mm = 32, fstop = 5.6
    cut "standing", at = secs(3.5), eye = (3.35, 1.52, 6.05),  aim = (-0.08, 1.58, 0.10), mm = 26, fstop = 5.6

let report = scene.verify()
doAssert report.ok, report.summary
```

For curved vehicle bodywork with tight shutlines and flush-mounted hardware, combine `surfaceNetwork` (`curve`, `panel`, `recess`, `onSurface`, `alongSeam`, `inOpening`, `auditNetworkSeams`) with `mech_kit` (`assemblyPlate`, `layeredStack`, `hydraulicRam`, `clippedDecalMesh`, `detailPass`).

### Recipe 4: Physics Destruction & Fracture VFX + Real-Foley WAV

```nim
import sculpt/compose

var r = rigidScene(secs(2.5), hz = 240)
var spec = defaultFractureSpec(center = [0'f32, 1.1'f32, 0'f32], size = [2.4'f32, 2.2'f32, 0.28'f32])
spec.cols = 5; spec.rows = 4; spec.depthLayers = 1
spec.impactPoint = [0'f32, 1.1'f32, 0.14'f32]
let shards = r.addFracturedWall(spec, namePrefix = "wall", pinPerimeter = true)
r.rigidBall("wreck_ball", vec(0, 1.15, 1.4), radius = 0.36'f32, mass = 180'f32, velocity = vec(0, 0, -7.5))
let breachTake = bakeRig(r, "build/breach_demo", "breach")

let scene = composeScene("wall_breach"):
  look lookIndustrialYard(sunAzimuthDeg = 118'f32, sunElevDeg = 20'f32)
  set:
    yard size = 24.0, finish = weatheredAsphalt()
  hero:
    fracture shards, breachTake, defaultFractureStyle(), foleyMaterial = "stone_debris"
  cameras:
    cut "impact", at = secs(0.0), eye = (2.4, 1.4, 3.8), aim = (0.0, 1.1, 0.0), mm = 32, fstop = 4.0

discard renderFractureFoleyWav(breachTake, "build/breach_demo/breach_foley.wav")
```

---

## Preflight, Visual & Audio QA Checklist

Before declaring any scene done, pass **every** gate:

1. **Fast Preflight (`./sculpt inspect` & `auditScene`):**
   - Run `./sculpt inspect scene.nim --frames 0,24 [--audio mix.wav] [--json]` before long renders.
   - Verify `scene.verify()` (`maxHoverErrorM < 0.0005` m, `0` clearance overlaps), `auditScene` (`src/sculpt/preflight.nim`), `auditNetworkSeams` (for curved panel seams), and `auditMassHierarchy` (for jointed rigid rigs).
2. **Zero Floating & Safe Affordances:**
   - Static furniture, walls, props, and vessels rest flush on their support plane (`< 0.2 mm` gap).
   - Hot vessels (`ceramicMugSpec(hot = true)`) use `gkHandleLoop` / `hotSafe` sockets via `actors: grab` or `solveSocketGrip`, and liquid meshes conform live to `CavityProfile` walls.
3. **Contact Sheet, Before/After Diff & Visual Inspection (Mandatory):**
   - Run `./sculpt scout scene.nim --frames 0,24,48 --meter` (writes `sheet.png`, `audit.json`, and `meter.json` via `lookdev/metrics.py`) or stitch frames with `./sculpt sheet frames/ --out sheet.png [--audit audit.json]`.
   - Inspect the PNG visually (`read_file`) to confirm framing headroom (`maxExtent < 1.0`), readable silhouettes, grounded contact shadows, calibrated linear color, and clean volumetric optical depth (`tau` in `0.2..0.7`).
   - Record every visual fix with `./sculpt sheet --compare before.png after.png --out diff.png`.
4. **Audio QA Gate:**
   - Merge tracks via `scene.compileAudio(duration)` and verify non-zero impacts/controls (`audio.audioSummary()`).
   - Validate exported 48 kHz WAVs with `./sculpt audio-check <wav>` (`departments/sound-design/validate.py`).
5. **Regression Gate:**
   - Run `./sculpt test <topic_or_file>`, `./sculpt check`, and `bash tests/sculpt/check.sh --ci` after engine changes.

---

## Anti-Patterns to Avoid

- **Do NOT pass raw sRGB numbers into `enamel(vec3(...))`** — Sculpt shades in linear RGB; always use `srgb(...)`, `hexColor(...)`, `enamelHex(...)`, or `sculpt/palette` finishes.
- **Do NOT write raw `expose(proc(t: Tick): Exposure = ...)` loops from scratch** for new scenes — `composeScene` lowers cleanly to `effects.Edit` with exact `cutTick` resets, camera-tracked `Listener`, `opticalPrint`, `entropy`, and `verify()`.
- **Do NOT stack high volumetric dust densities blindly** — calibrate `sigma_t` with `calibratedDustDensity(targetTau = 0.45, cloudThicknessM = ...)` so overlapping layers stay readable instead of turning into an opaque wall.
- **Do NOT hand-type raw `(x, y, z)` coordinates** for compound-curved bodywork, hinged assemblies, or rooms when `surfaceNetwork`, `mech_kit`, `rigidAssembly`, `vehicleShell`, `spatialAssembly`, or `architecturalRoom` solve them mathematically.
- **Do NOT skip `./sculpt inspect`, `./sculpt sheet` visual inspection, or `./sculpt audio-check`** before finishing a shot.
