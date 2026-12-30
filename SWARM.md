# Gemini swarm implementation playbook

Use one integration owner. Split the work by files and contracts, then merge by acceptance evidence. Smaller swarms can give several tickets to one agent. No ticket needs its own copy of the public type system.

## Paste this into the lead session

> You are implementing a local Nim animation compiler. Read README.md, SPEC.md, SWARM.md and EXPERIMENTS.md. Treat contracts/v1.nim and contracts/ports.nim as shared declarations. Run bash probes/run.sh --core before changing code. Preserve the fixtures and probes as independent controls. Execute the work by ticket below. Assign one owner per path. Ask each worker to read the global invariants and its ticket's spec sections, report its files, tests, failures and proposed contract changes. Only the integration owner changes shared contracts and root build configuration. Keep a running integration branch or equivalent clean staging area. Work through G1 first, develop G2 and G3 concurrently, then integrate G4. Build runnable production code and negative tests. Preserve unfinished work. Never grant a pass for a skipped backend, a placeholder, a generated report without execution, or uninspected frames. Return commands, measurements, visual evidence and remaining limitations at each gate. Do not expand into G5 before the combined shot works.

## Global rules for all workers

1. Read SPEC §§1–5 and your assigned sections. Read the actual shared Nim files. Use ordinary procedures, explicit units and Result-like Report values. No shared mutable singletons.
2. Own one subtree under src/ and its mirror under tests/. The paths below are relative to the package root. Keep internal imports relative. Inside src/math/api.nim for example, use `import ../../contracts/v1`. The owner of a public module exports only the named boundary plus documented helpers.
3. Work directly against the contracts. Compile your module with an independent test fixture before neighboring code exists. Place private fake data under your own test directory. Do not commit stubs to someone else's module. No imports from probes/ into production. The integration owner compiles a test that assigns each exported proc to the port type.
4. If blocked, report the exact signature or invariant, a minimal failing call and the smallest compatible change. Continue independent tests. Avoid silent field changes, duplicate types, ad hoc wire formats and cross-worker dependency edits.
5. For each ticket supply a standalone tests/<owner>/run.nim, runnable through `nim c -r --mm:orc --path:. tests/<owner>/run.nim`. Configure output and nimcache per worker. Use doAssert or a real testing framework, including release verification. Keep dependencies outside the core unless the integration owner approves a pinned requirement.
6. Preserve existing user work. No commits to external services, uploads, cloud jobs or global installs are required. Generated Nim is trusted only inside the isolated build environment described in SPEC §2.3.

## Directory ownership and ports

[work.json](contracts/work.json) lists the 15 tickets for an orchestrator. Each owner value names a subtree of src/. The needs array lists dependencies for integration, while gate names the first delivery. I and Q continue through later gates. J requires G2 and G3 acceptance. Independent tests can start earlier.

Implement every proc in the listed module using its type in contracts/ports.nim. The last column is the owner. The name left of the dot refers to the module directory. Public entry points are in api.nim. Import with module aliases to prevent ambiguous names.

| Module | Export → port | Owner |
|---|---|---|
| src/reader/api.nim | readShot → ReadShot | R |
| src/author/api.nim | buildShot → BuildShot | A |
| src/planner/api.nim | resolve → Resolve | P |
| src/sampler/api.nim | sample → Sample | S |
| src/reference/api.nim | draw → Draw | V |
| src/inspection/api.nim | inspect → Inspect | Q |
| src/output/api.nim | save → Save, encode → Encode | O |
| src/kernel/api.nim | validate → Validate, evaluate → Evaluate | K |
| src/emitter/api.nim | lower → Lower | E |
| src/device/api.nim | removed with the OpenGL renderer | D |
| src/layout/api.nim | packScene → PackScene | L |

The math and clock helpers below complement these ports. Keep separate aliases for the severity enum's error member and any compiler error helper. The integration owner owns src/driver/, src/anim.nim, tests/integration/, all root scripts and configuration, contracts/, examples/ and the release notes. For tests importing ports, use a direct assignment such as `let check: ports.Resolve = planner.resolve`. A missing port is an incomplete gate.

## Merge sequence

| Wave | Eligible tickets | Exit evidence |
|---|---|---|
| 0 | I, M, T, Q | Baseline captured, independent paths assigned, signatures compiled, fixture expectations frozen |
| 1 | R, A, P, S, K, L, O in parallel | G1 once R+A+P+S+M+T+O and transfer assertions integrate |
| 2 | V, E, D, Q continue concurrently | G2 reference frames and review, G3 scalar plus derivative readback |
| 3 | J after G2 and G3, I and Q review | G4 combined edits and hardware evidence, or documented hardware block |
| 4 | Follow-on owners by profiling | G5 tickets selected against actual evidence |

No worker needs to wait for a complete neighboring implementation to write unit tests. V can render a hand-built Snapshot. D can dispatch a fixed shader with an analytically known derivative. E can compile a hand-built Kernel. Q can inject errors into synthetic image planes. An unmerged neighbor is a dependency for integration only.

## Work orders

### I — integration and CLI

Own root files listed above. Set up one-command core and full test profiles. The core must compile on a host with no GL headers or libraries. Track capabilities and timings. Wire SPEC §12 commands without inventing hidden defaults. Instantiate only the selected backend. Add port assignment tests incrementally as modules arrive. A temporary smoke test of contracts alone is insufficient for G1. Publish a table of implemented, failing, skipped and pending gates, linking the commands and artifacts. Keep all generated binaries and caches out of the source package.

For the first integration, call readShot and buildShot independently. Compare normalized content excluding source spans and declaration order, then resolve each and compare all 240 snapshots. Run Q's profile checks before allowing the renderer. Stage output in a new run directory. Own the final release decision and register any changes to the frozen interfaces.

### M — spatial math

Own src/math/ and tests/math/. Implement SPEC §3. Export worldPoint(x,y,z: float32), localOffset(x,y,z: float32), apply, compose, transformNormal and cameraBasis. Return Point[World], Direction[Local], the appropriate generic type or a checked Report for fallible operations. Use cols[column][row]. Implement translation with identity linear part. Supply a positive control for every compile rejection and use the installed Nim toolchain. Include a scaled normal test and a camera-target test. Alert S and V when ready. The row-indexed scratch test in probes/checkspaces.nim is independent and must not be copied into this interface.

### T — time and event normalization

Own src/clock/ and tests/clock/. Publish tickAt(frame: int64, rate: Rate): Report[Tick] and a shared FrameEvent record with id, after of type Id, frames of type int64 and source of type Span. Export normalize(events: seq[FrameEvent], rate: Rate, frames: int32): Report[seq[Event]]. Resolve absolute frames and convert differences as in SPEC §4.1. Reject duplicates, cycles, out-of-range intervals, rate errors and overflow. Check long fractional timelines against an independent rational oracle. Provide shuffled inputs and the rounding case where adding independently rounded single-frame ticks diverges from an absolute conversion. R and A use this helper. P validates normalized records from arbitrary in-memory clients as well.

### R — reader

Own src/reader/ and tests/reader/. Implement strict decoding per SPEC §4. Preserve byte locations and reject duplicate keys before building a lossy map. Use T for frame conversion. Validate the checked-in fixture plus unknown versions, redundant fields, bad vector lengths, invalid source text, nonfinite values, a nonexistent entity and an input exceeding the resource limit. Keep reader errors distinct from planner errors. Hand P any semantically unresolved entity references with useful locations in diagnostic context.

### A — editable Nim authoring

Own src/author/ and tests/author/. Build the transfer in Nim independently of the JSON file. Implement the named-event builder, typed box inputs, segment and binding creation and one complete example with contact delay and albedo as editable parameters. Export buildShot() with default baseline and a separately named parameterized helper. Call T for normalization. Verify a single timing edit shifts all dependent events. Return correct source spans for builder calls. Avoid an elaborate scene syntax until first-pass compilation and error messages are reliable.

### P — planner

Own src/planner/ and tests/planner/. Implement SPEC §§4–5. Resolve arbitrary normalized Event sequences with stable ordering. Validate every entity reference, camera, duration, interval, writer and binding topology. Produce a reproducible sorted cue table, sorted boxes and tracks grouped by target and time. For unknown locations preserve IDs and mark the span unknown. Leave example-specific event ordering to Q. Provide a fixture with same-tick independent events, a true cycle, a dangling reference, a nested attachment and two competing writers. Verify only a valid plan reaches S.

### S — sampling

Own src/sampler/ and tests/sampler/. Implement exact endpoints and cubic motion. Compute bound poses and release positions from the plan even when a later frame is the first request. Keep home, held endpoint and released pose distinct. Check attachment continuity at the exact bind tick. G1 can precompute immutable data within private helpers while retaining the public port. Do not add a global mutable cache. Test every SPEC §6 anchor, frame-order independence, quarter ticks, exact edges and Edit A. Pass M's matrix orientation tests.

### V — reference renderer

Own src/reference/ and tests/reference/. Implement SPEC §9.1 independently of GL. Use an analytic box scene with predictable central and corner rays. Cover parallel slabs, overlapping faces, clipping, vertical origin, color profile, stable tie-break and ID/depth consistency. Bound allocation and measure full-shot throughput. Produce inspectable sidecars via I and O. Hand Q the rendered frames, including a deliberately off-camera version.

### Q — independent acceptance and inspection

Own src/inspection/ and tests/inspection/. Implement inspect plus transferAssertions(plan: Plan): seq[Issue], called by I when the transfer profile is selected. For Edit B, prioritize TIME003 before rendering and any secondary binding error. Define a general mechanism to check named orderings. Validate the lock offset, floor, image masks, depth and framing per SPEC §§6, 9 and 14. Test three deliberate image corruptions plus timing and material edits. Compare emitted JSONL against the schema independently. Save review notes under the run directory. Request visual review if your environment cannot inspect images. A missing review is pending.

### O — output and repair evidence

Own src/output/ and tests/output/. Implement binary PPM and strict JSONL serialization for all Issue fields. Export additional helpers for frame sidecars, ID/depth arrays and measurements. I owns directory layout and run lifecycle. Test color threshold, pitch, row order, clipping, filenames with spaces, UTF-8 quoting and a write failure. Encode returns one JSON object without a trailing newline. The caller adds LF. Verify the Edit B record against contracts/issue.json while allowing source path differences for Nim vs JSON.

### K — numerical graph and differentiation

Own src/kernel/ and tests/kernel/. Implement validation, the builder, the minimal field macro and the CPU interpreter from SPEC §7. Export sphere(): Kernel and disk(): Kernel for integration. Generate a forward derivative for all four input axes. Validate no unsupported syntax can silently enter the graph. Unit test against analytic expressions and an independently evaluated perturbation test away from singularities. Preserve source spans. Compare costs of value-only and derivative evaluation. Give E a graph dump with known coordinates and expected values.

### E — shader generation

Own src/emitter/ and tests/emitter/. Implement the G3 subset and source mapping. Consume K's graph and validation. Produce the precise three-buffer GLSL contract. Validate declarations, inputs, guard and error logs. Test source expansion budgets and constants that need a decimal point. Include a mapped failure from deliberately invalid generated source in test code. Optionally compare a pinned Shady adapter without changing the port. Declare the exact backend and unimplemented operations.

### L — GPU layout

Own src/layout/ and tests/layout/. Use an ordered descriptor for the example block, emit its declaration and pack the 64 bytes. Independently reflect a compiled module and check offsets and stride. Add a bad descriptor mutation and a nontrivial sentinel with all fields read. Coordinate an actual GL sentinel pass with D. Demonstrate a fail before sending work on bad layout. Keep std140 and std430 rules separate.

### D — device and readback

src/device/ and tests/device/ were removed with the OpenGL renderer. Historical ownership: Handle context creation, capability output, resources, logs, dispatch, barriers, cleanup and test doubles. Use E's exact buffer format and validate D independently with an identity kernel and N spanning a workgroup edge. Read all five result numbers per sample. A software run and physical-device run must have separate manifests. Capture renderer identity from GL itself. When hardware is unavailable, continue software verification and leave that gate open.

### J — combined light and final edit

Own src/indicator/ and tests/indicator/. After G2 and G3, implement SPEC §9.2 via an explicit composite(frame: Snapshot, base: Image, plan: Plan, useGl: bool): Report[Image] helper. Derive lock state from resolved cues. Return a separate image without mutating shared planes. Coordinate the CLI entry with I. Reproduce Edit A and Edit B, evaluate masks through K and D, test occlusion, hand the new frames to Q and record cost. Keep the CPU baseline available for regression.

## Merge checklist for the lead

- Record touched files, exact test commands, device identity, runtime results, known failures and assumptions for each ticket.
- Reject undocumented cross-owner imports, frozen-interface edits, disabled checks, fake success results, vendored binaries and local absolute paths.
- Re-run tests on a clean integration tree. Rebuild an optimized version and exercise the same semantic errors. Verify probe results independently.
- Verify command outputs manually for a good run, the intentional error and its repair. Review decoded images and motion, including frames on each side of attachment changes.
- Preserve raw evidence and summarize user-visible risks. A failure of a proposed performance target is a finding to investigate. A knowingly incorrect or uninspected shot cannot be signed off.

## First follow-on tickets

After the combined shot, select work using measured bottlenecks. Give one owner the bake experiment and cache invalidation matrix from §11. Give a second owner the mesh import, bounds and glTF checks from §13. Give a third owner the held-out evaluation design in §16. Freeze new contracts by a small reviewed change before splitting each domain further. Keep a working transfer example for every merge.
