---
name: compose-scene
description: Wayfinding guide for staging, timing, lighting, verifying, and rendering multi-domain 3D scenes and shots in nim_animation using sculpt/compose. Load when creating or extending a 3D scene, interior, outdoor world, multi-cut edit, or final render in Nim.
---

# Composing 3D Scenes (`sculpt/compose`)

If the shot tells a story, start with [write-scene](../write-scene/SKILL.md) and `./sculpt story` first.
For procedural geometry, characters, physics, or VFX craft, load [sculpt-craft](../sculpt-craft/SKILL.md).
For lighting, metering, 48 kHz sound, voice, or music, load [lookdev-and-audio](../lookdev-and-audio/SKILL.md).
If a scene starts repeating coordinates, timing math, or plumbing, load [grow-the-language](../grow-the-language/SKILL.md) and lift the pattern into a DSL or engine primitive.

## 1. Quick Discovery (Look Up Live Signatures & Flagships)

```sh
./sculpt brief                                        # Full capability cheatsheet
./sculpt brief --domain compose                       # Focused card (story|compose|cast|set|geometry|physics|vfx|camera|sound|verify)
./sculpt examples                                     # Flagship worked shots (docs/EXAMPLES.md)
./sculpt find <task>                                  # Search 400+ techniques by problem or goal
./sculpt show <topic>                                 # Exact imports, signatures, examples, and tests
./sculpt new scene.nim --template interior            # Compilable scaffold (interior|character|transformer|destruction|outdoor|story)
```

## 2. Scene Assembly Map (`./sculpt show <topic>` -> Flagship Proof)

| Need | Topics (`./sculpt show`) | Flagship Examples |
|---|---|---|
| **Unified single-import scene** (`import sculpt/compose` + `composeScene`) | `compose`, `scene-stage` | `examples/sculpt/compose_showcase.nim`, `examples/sculpt/ux_unified_scene_proof.nim` |
| **Scene CLI & synced event cue sheet** (`runSceneCli`, `CueSheet`) | `scene-cli`, `cue-sheet` | `tests/sculpt/scene_cli_and_cues.nim` |
| **Story beats, pacing & multi-cut timing** | `story-plan`, `action-score`, `speed-ramp` | `examples/chipped/beats.nim`, `examples/breakwater/powerclock.nim`, `examples/crossing/sequence.nim` |
| **Architectural rooms, live worlds & terrain** | `room-dsl`, `environment`, `terrain` | `examples/environments/parisian_atelier_salon.nim`, `examples/environments/arrakis_live_control.nim`, `examples/alpine_helipad/pad_world.nim` |
| **Final GPU/CPU render & optical print** | `final-render`, `optical-print` | `examples/breakwater/film.nim`, `examples/ford_gt/reel.nim` |
| **Default realism & lived-in surfaces** | `realism`, `lived-in`, `open-air`, `open-country` | `examples/chipped/chipped.nim` |

## 3. Progressive Layers (Only Drop Down When Needed)

1. **Level 0 — `composeScene`:** Single import (`src/sculpt/compose.nim`) with `look`, `set:`, `hero:`, `actors:`, `fx:`, `cameras:`, `scene.verify()`, and `scene.compileAudio(...)`. Default realism (surface wear, woven cloth, clouds, haze, open-country surroundings) is on automatically; opt out for stylized/clay work via `withPristine`.
2. **Level 1 — Named presets & palette:** Restyle looks, styles, and calibrated linear finishes (`src/sculpt/palette.nim`) without rebuilding geometry.
3. **Level 2 — Domain compilers:** Drop to `architecturalRoom`, `environment`, `groundedRig`, `surfaceNetwork`, `mech_kit`, or `addFracturedWall` (see [sculpt-craft](../sculpt-craft/SKILL.md)).
4. **Level 3 — Direct metal & production lock:** Use `layer:` / `raw:` blocks inside `composeScene` only for small scene-specific hooks — never as a dumping ground for hundreds of manual `art.put` calls or bespoke CLI loops (use `sculpt/scene_cli` and lift repeating mechanics via [grow-the-language](../grow-the-language/SKILL.md)). Promote locked shots to `import sculpt/production` with `-d:sculptProduction` (`./sculpt list --channel production`).

## 4. Objective Gates Before Final Render

```sh
./sculpt clay scene.nim --start 0 --end 96            # Movement in grey, in seconds. Iterate here first (working-mode)
./sculpt inspect scene.nim --frames 0,24              # Compile check + preflight/clearance audit
./sculpt scout scene.nim --frames 0,24,48 --meter     # Fast 2-spp OIDN stills + LookDev metering + sheet.png
./sculpt scout scene.nim --light-sweep --meter        # 4-azimuth sun sweep + radiometric check
./sculpt sheet frames/ --out sheet.png                # Labeled contact sheet (--compare before.png after.png for diffs)
./sculpt audio-check build/out/mix.wav                # 48 kHz Sound Design Department QA gate
```

Run `./sculpt test <topic>` and `./sculpt check` after engine changes, and inspect rendered contact sheets directly before declaring a shot done.
