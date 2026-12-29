---
name: write-scene
description: Write and direct a scene before building it. Covers story beats, cause and effect, pacing, shot rhythm, holds, dialogue, motivated light and visual storytelling. Load this before compose-scene whenever a shot, short or film sequence has a story, or when a finished scene feels flat, rushed, slow or evenly lit.
---

# Writing a scene

Decide what happens, for how long and in what light. Then build it. A beautiful render of a scene where nothing changes is still a scene where nothing changes.

```sh
./sculpt new examples/my_short/beats.nim --template story
./sculpt story examples/my_short/beats.nim                          # notes and a timing sheet
./sculpt story examples/my_short/beats.nim --against build/frames   # does the picture match?
```

Look at the timing sheet, not only the notes. It draws the shots to scale with tension, mood and light underneath. [Chipped](../../../examples/chipped/README.md) is a complete worked example.

## 1. Find the story

Answer these in one line each. If one is hard to answer, the scene is not ready.

- **Want.** What is the lead trying to get, here and now? Pick something that can visibly fail. "Be picked from the shelf" works. "Find belonging" does not.
- **Obstacle.** What stands in the way? The best ones are partly the lead's own doing.
- **Turn.** What does the lead *do* that cannot be taken back? The lead should cause it. A rescue is not a turn.
- **Change.** What is different in the last image? Try repeating the first image with one thing changed.

Join every beat to the one before with **but** or **so**. If only "and then" fits, cut the beat or change it.

## 2. Write only what a camera can see

- Replace feelings with actions. Not "she realizes he left" but "she sets out two cups, then puts one back".
- Give an object the job of carrying the meaning. Show it early, look away, then bring it back changed.
- Let people talk about something practical while their hands give them away. Cut any line that states the theme, sounds like a proverb or says what the picture already shows.
- Leave a gap for the audience. Show the empty hook, not the person taking the coat.
- Offscreen sound can carry a whole character: a step, a switch, water being poured.

## 3. Time it

Start with these and change them by eye. The checker uses similar numbers, and `NoteRules` holds them all.

| Moment | Starting point |
|---|---|
| First look at a new place | 2 to 3 s |
| A single clear object or fact | 1 to 1.5 s |
| Speech | 2.5 words a second, plus a breath after each line |
| Text on screen | half a second, plus 15 characters a second |
| Stillness after the turn | 0.8 to 1.5 s |
| Last image | 2 to 4 s, mostly still |

- **Work out how long the action takes, then add the hold.** Animators often cut on the last frame of movement. The audience feels the moment in the stillness after it.
- **Vary shot length.** Shorten shots as pressure builds, then make the turn clearly longer than its neighbours.
- **Give the eye a rest** before the hardest beat, or that beat has nothing to stand against.
- **Repeat, repeat, break.** Hold the same framing twice so the audience learns it. The third time, the change does the talking.
- **Save the closest shot** for the turn or the object that matters most.
- **Start a movement a few frames after the cut.** The eye needs about a third of a second to find the subject.
- **Let sound cross the cut.** Hearing the next scene early pulls the audience into it.

## 4. Light the story

Name what makes the light in every beat: a window, a lamp, a phone, a fire. Then say how it changes when fortune changes.

| `light(...)` | What it does | Starting points |
|---|---|---|
| `side` | Angle from the lens. This shapes form more than anything else | 0 flat, 45 friendly, 60 to 90 textured, 110 to 140 rim and mystery |
| `height` | Time of day, and how far shadows reach | 10 to 20 low sun, 30 to 45 morning, 60 noon |
| `ratio` | Stops between key and fill | 1 to 1.5 gentle, 2 to 3 natural, 3.5 to 5 tense |
| `warmth` | Colour of the key, from -1 to 1 | -0.6 dusk, 0 neutral, 0.5 low sun, 0.7 lamp |
| `level` | Overall brightness, from 0 to 1 | 0.2 night, 0.5 middle, 0.7 bright morning |

- **Let light do some of the plot.** A lamp switched on in another room can say "someone is coming".
- **Change one or two things at a time,** and keep the largest change for the most important cut.
- **Remove fill before adding key.** Darkness is what makes a shape readable.
- **Break up the beam** with window bars, leaves or a doorway outside the frame. A plain wall then becomes a place.
- **Keep the subject brighter, warmer or sharper than its background.** Squint at a small frame. If you cannot find the subject, light it again.
- Coloured light multiplies with paint. A warm lamp on a green wall turns olive, so lower `warmth` or change the wall.

## 5. Build from the plan

Never type a cut time twice. Import the beats and ask for them:

```nim
import sculpt/[compose, story]
import ./beats                                        # exports `plan`. Do not name the file plan.nim

cut "turn", at = plan.at("turn"), eye = eye, aim = aim
let opened = plan.amount("turn", ctx.tick, after = 0.3)   # 0 to 1 over the planned action
let sun = climate.relight(plan.lightAt(ctx.tick), eye, aim, fromLeft = true)
```

`relight` expects a look balanced at `level = 0.5` and `ratio = 2`. Multiply a custom sky by `light.fillGain`. Time footsteps, clicks and pours from `plan.start("beat")` too.

## 6. Watch it before finishing it

1. Scout the review frames that `./sculpt story` prints. Fix framing and light.
2. Run `--against` on those frames. `LIGHT_MISSED` means the picture disagrees with the plan. Decide which one is right.
3. Render the whole piece small and noisy **with sound**. Watch it once without stopping, and write down where you got bored or lost.
4. Change the plan and run it again. Only then render at full quality.

## Reading the notes

The notes are an editor's questions, not a score. Zero notes does not mean the story is good, and the checker cannot tell whether anyone will care. When a scene breaks a rule on purpose, say so in the beat with `allows = @["TURN_FAR"]` and a short reason.

Ask these yourself:

- Would it still make sense with the sound off? With the picture off?
- Is the lead making the choice?
- Which beat could go? Remove it and watch again.
- What will someone remember tomorrow?
