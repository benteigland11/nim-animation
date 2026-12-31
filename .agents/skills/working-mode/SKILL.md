---
name: working-mode
description: Choose how much detail to work at before you run, preview or render anything. Clay for movement, draft for light and blur, stills for the look, final once, and the shortest path from an edit to a clip the person can watch. Load whenever you start on, change or check a shot, when iterating feels slow, or before any render in nim_animation.
---

# Working mode

Two things are scarce here: **the person's attention, and the time they wait.** Your work is cheap. So get a moving picture in front of them within seconds of a change, and leave everything that does not help them judge it until they have.

**The loop.** Change it, `./sculpt clay` the shot, send the clip, stop. From edit to clip takes under 10 seconds. A person who waits five minutes to see a change is waiting for you, not for the engine.

**Start in clay.** Go up a mode only when the one you are in cannot answer the question.

| Mode | The question | Use | Typical wait | Do not judge |
| --- | --- | --- | --- | --- |
| **Plan** | Does it make sense? Who wants what, what turns, how long? | `./sculpt story beats.nim`, a film's own `read` | About a second once built | Anything you would need to see |
| **Clay** | Does it move right? Timing, weight, contact, staging, camera, cuts, does it read? | `./sculpt clay scene.nim --start 0 --end 96` | 5 to 10 s with the compile, people included. No graphics card | Colour, light, dust, materials, how cloth and muscle move |
| **Draft** | Do fast parts read with blur, dust, sparks and light on them? | `./sculpt scout scene.nim --playblast`, a film's own `draft` | A minute or so | Noise, fine texture, final colour |
| **Stills** | Is it lit, focused and finished right? | `./sculpt scout scene.nim --frames 12,48,90 --meter`, then a few full-quality frames | Minutes | Movement |
| **Final** | Nothing. You already know | `renderGpuFinal` through `tools/render_guard.sh` | Many minutes | Nothing new should turn up here |

## Rules

1. **Clip first, everything else after.** No tests, docs, drafts, tidying or commits between a movement change and its clip. Do them all once the person says the shot is good. They still get done.
2. **One shot at a time.** Give clay only the frames you changed. Watch the whole film when a shot is settled, because cuts and rhythm only show there.
3. **Look before you send.** Check the frames around each contact and each cut for pops, floating and mushy holds. Then name what you are showing: "Clay, frames 119 to 232. Look at the landing, ignore the grey."
4. **Offer versions, not one guess.** When a timing, a camera or a pose could go several ways, make three or four clips and let the person pick. It costs seconds, and picking is faster than describing.
5. **Do not copy a studio's order of work.** Studios finish one stage before the next because people's time is dear and rework hurts. Here a rebuild is cheap. Run a few full-quality stills beside the clay when the look is also in question, change the story after the lighting, and never wait for a stage to be approved. Everything stays live in code.
6. **A fault goes back to clay.** Floating feet found in a draft are fixed and checked in clay, not in more drafts.
7. **Rough stand-ins are fine.** If a flash, a splash or a shadow decides the timing, put a plain shape there in clay.
8. **Two things really are dear:** a new simulation, and time on the graphics cards. Settle in clay before you spend either.
9. **Full quality belongs to stills and the final.** Never lower the final's settings to go faster, and never raise a preview's to make it prettier.

## A slow preview is a bug

More than about 10 seconds from edit to clip means the engine is doing work the clip does not show. Fix that before the next change, because every later change pays for it too.

- **Working out the whole film to show one frame.** Clothes, muscle and collars used to be simulated to the end before frame one. Clay now hangs cloth on the posed body (`movementOnly` in [clayclothes](../../../src/sculpt/clayclothes.nim)).
- **Preparing what this mode cannot show,** such as lamps, focus and surfaces in a grey picture.
- **Doing independent things one after another.** [spread](../../../src/sculpt/spread.nim) does them side by side.
- **Reading a big file again at every start.** [quickread](../../../src/sculpt/quickread.nim) keeps a packed copy.

Profile first, then fix it in the engine, never in one scene, and show that final frames are unchanged. [Watch the movement in clay](../../../examples/sculpt/AUTHORING.md#watch-the-movement-in-clay) has the timings to expect.

## What to look for in clay

- **Reads:** can you say what happened, in order, with nothing but grey shapes?
- **Weight:** does it gather before it moves, and does what it hits give way? The shadow shows how far off the ground it is.
- **Contact:** feet planted, hands on what they hold, blows that arrive.
- **Arcs and holds:** no pops, no drift in a hold, no dead stop where weight should carry on.
- **Camera:** the action stays in frame, direction holds across the cut, and no lens goes through anything.

## Make a film clay-ready

- A composed scene that ends in `runSceneCli` already is.
- A film with its own program gives `renderClay` a lens and its cast for any frame, with a shade of grey for each fighter. [Underdog](../../../examples/underdog/animatic.nim) does it in about fifteen lines.

## Where this comes from

[Pixar's camera team on *Incredibles 2*](https://renderman.pixar.com/stories/incredible-cinematography) took rough, unpolished recordings to the director early, with stand-in effects to set the timing, and look development often [starts in neutral grey](https://caveacademy.com/?p=78400). That part carries over: a rough moving picture gets better answers than a description. Their fixed order of stages does not, because it exists to protect people's hours.
