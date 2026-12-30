---
name: grow-the-language
description: Guide for climbing abstraction layers and authoring Nim metaprogramming DSLs (macros, templates, static compile-time checks, and single-source compilers) in nim_animation. Load before writing repetitive scene plumbing, multi-part geometry loops, hand-keyed timing/audio sync, or any new reusable engine feature or DSL.
---

# Grow the Language (Nim Metaprogramming & Abstraction Layers)

Treat Nim the way Lisp treats Lisp: **build the language up to the problem.** Every non-trivial shot should leave the engine and its declarative vocabulary stronger so the next shot declares intent instead of re-coding plumbing from scratch.

```sh
./sculpt find metaprogramming       # Macro & DSL building blocks
./sculpt show named-directives      # 6-line block DSL over any plain func/proc
./sculpt show cue-declarations      # Compile-time relative timeline & cycle checker
./sculpt show scene-cli             # 5-line universal scene CLI (no custom flag parsers)
./sculpt show cue-sheet             # Single-source shot/impact/curve event bus
```

## 1. The Abstraction Ladder

Always work as high on the ladder as the problem allows, and push the ceiling upward whenever a layer is missing:

| Level | Form | What it looks like | When it belongs |
|---|---|---|---|
| **0 — Manual** | Raw imperative coordinates, inline timing math, hand-rolled CLI loops | `art.put(m, "p", box, mat, moveBy(0.12, 0.34, -0.05))`, bespoke `initOptParser` | Throwaway probes only — never a repeatable scene pattern |
| **1 — Reusable procs** | Typed data + parameterized builders in `src/sculpt/` or `cg/` | `addBuilding`, `emitPipingRun`, `runSceneCli` | First pass on a brand-new mechanic before its grammar stabilizes |
| **2 — Single-source contracts** | One typed spec drives multiple subsystems | `sculpt/story` (cuts + sun + sound), `surfaceNetwork` (panels + seams + openings), `sculpt/cue_sheet` (VFX + audio) | Whenever two systems must never drift out of sync |
| **3 — Compile-time DSLs** | Nim `const`/`static:`, `template`, `macro` compilers | `composeScene`, `dualSurface`, `architecturalRoom`, `actionScore`, `directScene`, `defineAcousticRig` | Whenever intent should read like the craft, invariants should fail at `nim c`, or one declaration compiles to multiple targets |

## 2. Stop-and-Lift Triggers

Pause and climb a layer before continuing if any of these happen:

- **Bloated shot file:** A scene file is heading past ~150–200 lines of imperative setup, or `composeScene` is just a thin wrapper around a giant `layer:` / `raw:` escape hatch.
- **Rule of Two:** You write the same placement, assembly, easing, material, or contact pattern more than twice (inside one shot or across shots).
- **Hand-copied constants across subsystems:** You type the same event timestamp, joint stroke, or coordinate into both animation and audio, or both CPU and GPU code.
- **Bespoke CLI or render driver:** You start writing `commandLineParams` / `initOptParser` loops instead of calling `runSceneCli` (`./sculpt show scene-cli`).
- **Late render-time failures:** A bug only showed up after rendering (bad units, out-of-range dimensions, missing asset key, overlapping exclusive cues, cyclic marks) when `const` / `static:` could have rejected it in under a second at `nim c`.

## 3. Pick the Right Nim Lever

Default to metaprogramming where it gives real leverage, not for syntax theatre:

| Need | Nim lever | Repo example |
|---|---|---|
| Clean reusable logic without new syntax | Typed `object` + `func` / `proc` | `src/sculpt/buildings.nim`, `src/sculpt/scene_cli.nim` |
| Catch bad bounds, counts, or external asset names before render | `const` / `static:` (`NimVM`) | `staticRead` + `bindFoleyCatalog` in `cg/universal_foley_sampler_nim/src/foley_sampler_lib.nim` |
| Eliminate mirrored or repeated call patterns cleanly | `template` | `mirroredRig` (`src/sculpt/rigid.nim`), `driveBank` (`src/sculpt/socketrail.nim`), `refit` (`src/sculpt/costume.nim`) |
| Block DSL over a typed constructor with compile-time checking | `macro` + `directiveCall` | `skirt` (`src/sculpt/skirts.nim`), `dress` (`src/sculpt/costume.nim`), `measurements` (`src/sculpt/fittedcast.nim`) |
| Dependency-ordered marks & cues with cycle/overlap rejection | `macro` + `cueTree` | `performance` (`cg/bp_performance_score_nim/src/performance_score_lib.nim`), `actionScore` (`src/sculpt/actionscore.nim`) |
| Compile one declaration into multiple backends or consumers | `macro` AST compiler | `dualSurface` CPU + GLSL + relief (`src/sculpt/dual_surface.nim`), `architecturalRoom` (`src/sculpt/room_dsl.nim`), `composeScene` (`src/sculpt/compose.nim`) |

## 4. The 4-Step Repo Macro Discipline

Follow the contract in [SPEC.md](../../../SPEC.md) (§2.2) and FILM_COMPILER_GOAL.md:

1. **Build the typed data model and plain `func`/`proc` first.** Every macro lowers to clean, directly callable Nim so authors and tests always have a plain-proc escape hatch and readable expansion.
2. **Reuse the repo's AST building blocks instead of hand-rolling parsers.**
   - Use `directiveCall` (`cg/universal_named_directives_nim/src/named_directives_lib.nim`) for key-value block DSLs — it enforces required/optional/unknown/duplicate directives and preserves exact call-site line info in ~6 lines:

   ```nim
   # Pattern from src/sculpt/skirts.nim: plain validated func + 6-line NimVM macro
   func skirtPattern*(drop, flare: float32, cloth: Swatch, pleats = 0): SkirtPattern =
     if not (drop in 440'f32..790'f32 and flare in 45'f32..210'f32):
       raise newException(ValueError, "Invalid skirt dimensions")
     SkirtPattern(length: 0.001 * drop, spread: 0.001 * flare, cloth: cloth, folds: pleats)

   macro skirt*(body: untyped): untyped =
     let recipe = directiveCall(bindSym"skirtPattern", body, ["drop", "flare", "cloth"], ["pleats"])
     result = quote do:
       block:
         const checked = `recipe`   # NimVM runs validation at compile time
         checked
   ```

   - Use `cueTree` (`cg/universal_cue_declarations_nim/src/cue_declarations_lib.nim`) for relative `mark` / `after` / `drive` timelines with compile-time topological sorting and cycle detection.
3. **Keep macros hygienic and call-site accurate.** Resolve emitted symbols with `bindSym`, allocate locals with `genSym`, copy source spans with `copyLineInfo`, and report author mistakes via `error("clear message", offendingNode)`. Keep heavy geometry, fonts, textures, and per-frame samples outside NimVM.
4. **Test both lowering and compile-time rejection.** Cover: (a) parity with the plain proc, (b) readable behavior across edits, and (c) compile-fail checks (`not compiles(...)` or `when defined(...)` fixtures like `tests/performance/reject.nim` and `tests/film/reject.nim`).

## 5. Reference Cookbook (Study Before Inventing Syntax)

- **Minimal NimVM block DSLs:** `src/sculpt/skirts.nim` (`skirt`), `src/sculpt/costume.nim` (`dress`), `src/sculpt/fittedcast.nim` (`measurements`)
- **Single-source CPU + GPU shader compiler:** `src/sculpt/dual_surface.nim` (`dualSurface`), `src/sculpt/surface.nim` (`material`)
- **Timeline / edit / cue compilers:** `src/sculpt/actionscore.nim` (`actionScore`), `src/dsl/api.nim` (`shotSpec`), `cg/bp_reel_compiler_nim/src/reel_compiler_lib.nim` (`reel`), `cg/bp_performance_score_nim/src/performance_score_lib.nim` (`performance`)
- **High-level scene, room & surface grammars:** `src/sculpt/compose.nim` (`composeScene`), `src/sculpt/staging.nim` (`directScene`), `src/sculpt/room_dsl.nim` (`architecturalRoom`), `src/sculpt/surface_network.nim` (`surfaceNetwork`), `src/sculpt/spatial_grammar.nim` (`spatialAssembly`, `rigidAssembly`)
- **Compile-time catalog & audio rig macros:** `cg/universal_foley_sampler_nim/src/foley_sampler_lib.nim` (`bindFoleyCatalog`, `defineAcousticRig`), `cg/universal_voice_director_nim/src/voice_director_lib.nim` (`castVoice`, `dialogueScene`)

## 6. Promote & Register

- Put Sculpt/rendering-specific primitives and DSLs in `src/sculpt/`.
- Package portable Nim AST helpers, solvers, and grammars as validated Cartograph widgets in `cg/`.
- Add a searchable row in `docs/SCULPT.md` with task phrasing someone would query, then verify with `./sculpt check` and `./sculpt test <topic>`.
