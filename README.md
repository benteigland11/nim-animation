# Nim Animation

Write a shot as a Nim program. Render it with a path tracer. Test whether the feet stay planted.

| | | |
|---|---|---|
| ![A fire truck transforming on a desert dune](docs/gallery/breakwater.jpg) | ![A red sports car unfolding in mid-air](docs/gallery/corner-exit.jpg) | ![The same car standing as a robot](docs/gallery/landing.jpg) |
| ![A warm Parisian salon with a fireplace](docs/gallery/atelier.jpg) | ![A brass pocket chronometer in close-up](docs/gallery/chronometer.jpg) | ![A carved stone town house](docs/gallery/facade.jpg) |

Every frame here was built and rendered by this engine. The geometry, motion, materials and light are all source code.

## What it does

- **Story before pixels.** Plan beats, pacing and light, get an editor's notes, then drive the cuts and the sun from the same plan.
- **One clock.** Picture, physics, acting and sound share a 48 kHz integer timeline. A contact in the simulation can trigger a camera cut and an impact sound on the same sample.
- **People.** Actors walk, reach, balance and speak. Faces, hair, tailored clothing and hands are procedural or fitted from open meshes.
- **Machines and materials.** Build transforming rigs, hydraulics, class-A car bodies, cloth, sand, water, glass and fracture.
- **Places that feel used.** Surround a set with unseen walls, and give wood, glaze and paint a history.
- **Path tracing.** Render on the CPU with Embree or on the GPU, then denoise with Open Image Denoise.
- **Checks before pixels.** Audits catch clipping, floating feet, bad framing and implausible motion before a render starts.
- **Searchable techniques.** `./sculpt find` looks up hundreds of techniques by the problem you have. Nearly all link to a test.

## Start a shot

You need Linux, [Nim 2.4.4](https://nim-lang.org/install.html), Python 3.10 or newer, Embree 4 and FFmpeg with libx264. Some features also use Cairo, Open Image Denoise 2 or a Vulkan or OpenGL GPU. Search and browsing need only Python.

**On a Mac with Apple Silicon**, install Nim, FFmpeg and cmake, then run `tools/setup_mac.sh`. It puts the other libraries in `build/mac`, and renders use the Mac's own GPU through Metal. The rest of this page works the same way. Linux is still where the films are made: an M1 draws the same picture, but takes several times as long as a desktop graphics card. [What differs on a Mac](examples/sculpt/AUTHORING.md#render-on-a-mac).

**Want transforming robots or breaking walls?** Those also need [nim-physics](https://github.com/benteigland11/nim-physics), which works out how heavy parts swing, fall and collide. Everything else runs without it. [Set it up](physics/README.md) before trying the `transformer` or `destruction` starters.

```sh
./sculpt brief                                   # the whole vocabulary on one page
./sculpt examples                                # flagship worked shots by craft
./sculpt find keep a hand on a screwdriver       # search by task
./sculpt new shot.nim --template interior        # a scene that compiles
./sculpt inspect shot.nim                        # audit before rendering
./sculpt scout shot.nim --frames 0,24,48         # quick, denoised stills
```

A scene reads in the order you would describe it.

```nim
import sculpt/compose

let shot = composeScene("fresh_pour"):
  look lookGoldenHourSalon()
  set:
    yard size = 16.0
  hero:
    vessel "mug", at = (0.8, 0.78, 0.0)
  actors:
    actor "maya", at = (0.0, 0.0, 1.2), outfit = ofBarista
    walk "maya", to = (0.8, 0.0, 0.4), fromSec = 0.0, toSec = 1.6
    grab "maya", prop = "mug", atSec = 1.6
  cameras:
    cut "wide", at = secs(0.0), eye = (2.4, 1.4, 2.8), aim = (0.4, 1.0, 0.4), mm = 35, fstop = 4.0
```

Continue with the [authoring guide](examples/sculpt/AUTHORING.md), the [flagship examples](docs/EXAMPLES.md), the [technique catalog](docs/SCULPT.md) or the [starter](examples/sculpt/starter.nim).

## Tell a story

Every scene starts with someone who wants something. Plan it first:

```sh
./sculpt new beats.nim --template story
./sculpt story beats.nim                             # notes on cause, timing, rhythm and light
./sculpt story beats.nim --against build/frames      # does the picture match the plan?
```

[![A timing sheet for Chipped, with shots, light, tension and frames drawn to scale](docs/gallery/chipped-plan.jpg)](examples/chipped/README.md)

This is the sheet for [Chipped](examples/chipped/README.md), a 22-second film about a mug that hides its broken rim.

## Work with an agent

The project is designed for coding agents as well as people. [AGENTS.md](AGENTS.md) sets the working habits, and `./sculpt examples` ([docs/EXAMPLES.md](docs/EXAMPLES.md)) indexes flagship worked shots. Five focused skills under `.agents/skills` point straight to live APIs and references: [write-scene](.agents/skills/write-scene/SKILL.md) (story & pacing), [compose-scene](.agents/skills/compose-scene/SKILL.md) (staging & render), [sculpt-craft](.agents/skills/sculpt-craft/SKILL.md) (geometry, cast, physics & VFX), [lookdev-and-audio](.agents/skills/lookdev-and-audio/SKILL.md) (light, metering, sound, voice & music), and [grow-the-language](.agents/skills/grow-the-language/SKILL.md) (climbing abstraction layers with Nim metaprogramming & DSLs). Specialist workstation workflows live in [lookdev](departments/lookdev/DEPARTMENT.md), [sound-design](departments/sound-design/DEPARTMENT.md), [voice](departments/voice/DEPARTMENT.md), and [music](departments/music/DEPARTMENT.md). `find`, `list`, `show` and `inspect` accept `--json`.

**Have your agent hunt for speed as it works**, in rendering and in compiling. Films are made by looking, changing and looking again, so every second saved comes back hundreds of times. [AGENTS.md](AGENTS.md#keep-it-fast) asks for this in every job: time each step, fix the waste in the engine, and prove the picture is unchanged. `./sculpt build` [skips compiling what has not changed](examples/sculpt/AUTHORING.md#keep-builds-fast).

## Find your way around

| Path | Contents |
|---|---|
| [`src/sculpt`](src/sculpt) | Renderer, characters, physics, materials and shot library |
| [`src`](src/anim.nim) | The original `anim` scene compiler, described in [SPEC.md](SPEC.md) |
| [`cg`](cg) | Small reusable packages, each with its own tests |
| [`examples`](examples) | Complete shots and studies |
| [`tests`](tests) | Suites linked from the catalog |
| [`departments`](departments) | [LookDev](departments/lookdev/DEPARTMENT.md), [sound design](departments/sound-design/DEPARTMENT.md), [voice](departments/voice/DEPARTMENT.md) and [music](departments/music/DEPARTMENT.md) workflows |
| [`.agents/skills`](.agents/skills) | Wayfinding skills for story, scene composition, craft and lookdev/audio |
| [`docs/EXAMPLES.md`](docs/EXAMPLES.md) | Curated flagship worked shots (`./sculpt examples`) and [catalog](docs/SCULPT.md) |
| [`physics`](physics/README.md) | Bridge to [nim-physics](https://github.com/benteigland11/nim-physics) for rigid bodies |

### Shots to read first

- [Chipped](examples/chipped/README.md) tells a complete story with one mug, one shelf and no people.
- [Breakwater](examples/breakwater/README.md) turns a six-wheel fire truck into a robot.
- [Corner Exit](examples/ford_gt/RACE.md) takes a sports car through a transformation in one shot.
- [Vale's office](examples/office/README.md) directs two actors around a shared cup.
- [The last orange](examples/market/README.md) covers woven baskets, rolling fruit and contact sound.
- [Crosswind](examples/ridge/CROSSWIND.md) catches loose silk on a moving goat's horns.

## Run the tests

```sh
./sculpt check                              # catalog, sources and links agree
./sculpt test contacts                      # one technique
./build.sh --core --release                 # the anim compiler
./test.sh --core --g5 --release-only        # its suite, with no GPU needed
```

Tests for baked rigid bodies need the [physics baker](physics/README.md). They look for it at `build/rigid/bake`.

## About the examples

Rendered films, evidence archives and one feature film project are kept outside this repository. Some notes still link to those files, and those links will not open here.

## License

Code is under the [MIT license](LICENSE). Character meshes, motion references and sound recordings have separate terms in [THIRD_PARTY.md](THIRD_PARTY.md). For a 100% CC0 / Public Domain real-microphone foley pack (kept outside git) or instructions on dropping in local royalty-free studio libraries like Sonniss GDC, see [FOLEY_SOURCES.md](departments/sound-design/FOLEY_SOURCES.md).
