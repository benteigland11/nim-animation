---
name: working-mode
description: Choose how much detail to work at before you run, preview or render anything. Clay for movement, draft for light and blur, stills for the look, final once. Load whenever you start on, change or check a shot, when iterating feels slow, or before any render in nim_animation.
---

# Working mode

Say which question you are answering, then use the cheapest picture that can answer it. A film crew settles story, then staging, then movement, then light, and renders once. Each step leaves things out on purpose, so nobody spends time, or an opinion, on what is about to change.

**Start in clay.** Go up a mode only when the one you are in cannot answer the question.

| Mode | The question | Use | Typical wait | Do not judge |
| --- | --- | --- | --- | --- |
| **Plan** | Does it make sense? Who wants what, what turns, how long? | `./sculpt story beats.nim`, a film's own `read` | About a second once built | Anything you would need to see |
| **Clay** | Does it move right? Timing, weight, contact, staging, camera, cuts, does it read? | `./sculpt clay scene.nim --start 0 --end 96` | 5 to 15 s, no graphics card. About a minute with people in fitted clothes | Colour, light, dust, materials, fine detail |
| **Draft** | Do fast parts read with blur, dust, sparks and light on them? | `./sculpt scout scene.nim --playblast`, a film's own `draft` | A minute or so | Noise, fine texture, final colour |
| **Stills** | Is it lit, focused and finished right? | `./sculpt scout scene.nim --frames 12,48,90 --meter`, then a few full-quality frames | Minutes | Movement |
| **Final** | Nothing. You already know | `renderGpuFinal` through `tools/render_guard.sh` | Many minutes | Nothing new should turn up here |

## Rules

1. **Name the mode** when you start and when you show something: "Clay, frames 119 to 232. Look at the landing, ignore the grey."
2. **One shot at a time.** Give clay the frames you changed. Watch the whole film when a shot is settled, because cuts and rhythm only show there.
3. **Watch it, then step through it.** Look at the clip, then at the frames around each contact and each cut. A sheet of stills hides pops, floating and mushy holds.
4. **Change one thing, look again.** Clay costs seconds, so try three timings instead of arguing for one.
5. **Drop back down for a fault that belongs lower.** Floating feet found in a draft are fixed and checked in clay, not in more drafts. Then come back up.
6. **Settle a mode before you leave it.** Light and dust hide weak movement and are redone when it changes. Do not polish what may be cut.
7. **Look ahead with rough stand-ins.** If a flash, a splash or a shadow decides the timing, put a plain shape there in clay now. If light tells the story, take one still early. That answers a question. It is not a licence to finish it.
8. **Light one key frame of each setup first,** then carry it to the other shots that share the setup.
9. **Full quality belongs to stills and the final.** Never lower the final's settings to go faster, and never raise a preview's to make it prettier.

## What to look for in clay

- **Reads:** can you say what happened, in order, with nothing but grey shapes?
- **Weight:** does it gather before it moves, and does what it hits give way? The shadow shows how far off the ground it is.
- **Contact:** feet planted, hands on what they hold, blows that arrive.
- **Arcs and holds:** no pops, no drift in a hold, no dead stop where weight should carry on.
- **Camera:** the action stays in frame, direction holds across the cut, and no lens goes through anything.

## Make a film clay-ready

- A composed scene that ends in `runSceneCli` already is.
- A film with its own program gives `renderClay` a lens and its cast for any frame, with a shade of grey for each fighter. [Underdog](../../../examples/underdog/animatic.nim) does it in about fifteen lines.
- Slow to start? That is waste too. Find the slow step and fix it, as [Watch the movement in clay](../../../examples/sculpt/AUTHORING.md#watch-the-movement-in-clay) describes.

## Where this comes from

[Pixar's camera team on *Incredibles 2*](https://renderman.pixar.com/stories/incredible-cinematography) took rough, unpolished recordings to the director early, with stand-in effects to set the timing. Animators work in [passes](https://cursa.app/en/page/polish-workflow-evaluation-playblasts-and-targeted-fixes): block, smooth, refine, polish, and a skipped pass is paid for later. Lighting teams [set key shots first](https://chrisbrejon.com/cg-cinematography/chapter-5-master-lighting/) and share them along a sequence. Look development often [starts in neutral grey](https://caveacademy.com/?p=78400).
