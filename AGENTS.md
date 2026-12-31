# Nim animation

This is a live project. Look up what exists now instead of relying on memory or old notes.
`AGENTS.md` is a slim wayfinding index pointing to live tools, pipelines, skills, and catalogs—not a manual or rulebook. Add new workflows to [docs/PIPELINES.md](docs/PIPELINES.md) and new techniques to [docs/SCULPT.md](docs/SCULPT.md), never here.

## Look around
- Start with `./sculpt --help`, `./sculpt brief`, and `./sculpt pipelines` to see the current workflows and capabilities.
- Before building anything, search with `./sculpt find <task>`. Try a few phrasings, including the problem you see and the result you want.
- Use `./sculpt list` to browse and `./sculpt show <topic>` for usage, examples and tests.
- Read the project's skills and department guides before starting work in their area.
- Check recent examples and source to confirm how things work today. Trust current code and tests over older notes.

## Grow the language
Treat Nim like Lisp: **keep moving up the layers of abstraction instead of manually coding the same mechanics over and over.**
- **Keep shots thin.** A scene file should declare intent (~50–150 lines), not hand-place hundreds of coordinates, repeat timing math, or re-implement CLI flags (`./sculpt show scene-cli`). Don't smuggle giant imperative codebases through `composeScene`'s `layer:` or `raw:` escape hatches.
- **Default to metaprogramming when patterns repeat or couple systems.** Use Nim's `macro`, `template`, `const`, and `static:` so one typed declaration checks domain invariants at compile time and drives multiple consumers (visual + physics + audio, CPU + GPU, or cuts + cues + manifests).
- **Stay disciplined:** build the typed data model and plain `func`/`proc` first, then layer a small `template`/`macro` grammar on top (reusing `cg/universal_named_directives_nim` and `cg/universal_cue_declarations_nim`) with call-site diagnostics and tests. Read [grow-the-language](.agents/skills/grow-the-language/SKILL.md) before authoring new engine layers or DSLs.

## Wayfinding
- **Studio pipelines:** `./sculpt pipelines` and [docs/PIPELINES.md](docs/PIPELINES.md) (pick the workflow for your shot).
- **Worked flagships:** `./sculpt examples` and [docs/EXAMPLES.md](docs/EXAMPLES.md).
- **Topic catalog:** [docs/SCULPT.md](docs/SCULPT.md) (`--domain`: `story`, `compose`, `cast`, `set`, `geometry`, `physics`, `vfx`, `camera`, `sound`, `verify`).
- **Skills:** [write-scene](.agents/skills/write-scene/SKILL.md) (story & pacing), [compose-scene](.agents/skills/compose-scene/SKILL.md) (staging & render), [sculpt-craft](.agents/skills/sculpt-craft/SKILL.md) (modeling, cast & physics), [lookdev-and-audio](.agents/skills/lookdev-and-audio/SKILL.md) (light, sound & QA), [grow-the-language](.agents/skills/grow-the-language/SKILL.md) (Nim metaprogramming & DSLs).
- **Departments:** [lookdev](departments/lookdev/DEPARTMENT.md), [sound-design](departments/sound-design/DEPARTMENT.md), [voice](departments/voice/DEPARTMENT.md), [music](departments/music/DEPARTMENT.md).

## Keep it fast
- **The person's waiting is the scarce thing.** After a movement change: `./sculpt clay` the shot (grey, under 10 seconds, no graphics card), send the clip, stop. Tests, docs, drafts and commits come once they like the shot. A preview slower than that is an engine bug to fix. Load [working-mode](.agents/skills/working-mode/SKILL.md) for the loop and for when to go up in detail.
- **Hunt for speed in every job, rendering and compiling alike.** Time what you run. When a step takes longer than its work deserves, find the waste and fix it in the engine or the tools, so every later job gains. Never pay for speed with picture quality, and prove the result is unchanged.
- Slow compile: `./sculpt build` and [Keep builds fast](examples/sculpt/AUTHORING.md#keep-builds-fast).

## Check your work
- Use the built-in checks before rendering, and run the tests for what you touched.
- Review the rendered result yourself, including the start, the key moments and the end.

## Leave it findable
- Extend the engine whenever the work needs something it doesn't have yet, and promote portable Nim primitives and macro helpers into Cartograph (`cg/`).
- Record new workflows in [docs/PIPELINES.md](docs/PIPELINES.md) and new techniques, DSLs, and lessons in [docs/SCULPT.md](docs/SCULPT.md), using words someone would search for. Don't add them to this file.
- When a new feature replaces older advice, update or remove that advice.
- Don't leave large temporary render output on disk.
