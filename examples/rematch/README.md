# Rematch

A 21.7-second fight at 24 fps between Breakwater, the forty-tonne fire engine, and the eighteen-tonne GT, on the avenue from [Crossing](../crossing/README.md). It is one continuous fight. Nobody's body is keyframed. Poses are intentions, some authored and some performed by recorded boxers, and a physics simulation decides what the machines manage to do. How film robot fights are made explains the choices.

| Frames | Shot | Beat |
| --- | --- | --- |
| 0–27 | waiting | Breakwater stands in the road. The lens snaps through his legs onto the car coming at him. |
| 28–117 | charge | The GT unfolds out of a skid, sprints and leaves the ground from a planted boot. |
| 118–199 | clinch | It hits him. He hammers it down and shoves it off. |
| 200–276 | answer | The GT comes back with fast jabs. |
| 277–379 | reel | Breakwater's haymaker sends it reeling. He walks in after it. |
| 380–425 | sentence | Both fists, overhead. The only slow moment in the film. |
| 426–520 | aftermath | He stands over it. |

The camera stays on one side of the road for all seven shots: GT on the left, Breakwater on the right.

## How the fight is made

[takes.nim](takes.nim) writes one 17-second plan, and a short one of Breakwater waiting. Each beat says what the poses strive for, how tense the machines are, and what their hands reach and hit. A beat starts from whatever the simulation left at the end of the last one. [The sequence](sequence.nim) only chooses where to look and when.

* The GT's run is authored on planted boots. Physics takes the body at the push-off, with the speed of the run, and the run eases into the simulation's first pose.
* Let gravity, momentum and the root's fall do the work. A hand that pushes a heavy body down lifts its owner off the road by the same amount.
* If a blow will not land, move the feet. Do not add force.
* A wreck gets a tension near zero. At 0.12 it still tries to finish its last pose.
* The jabs come from [assets/mocap](../../assets/mocap/README.md) through `stunt`, are sent at the other machine with `aimed`, and the simulation answers.
* A changed plan bakes again on its own. The takes are cached beside their plans in `takes/`.
* [animatic.nim](animatic.nim) draws the whole edit as blocks through the real lenses in seconds. Change the fight there, not in the renderer.

Everything else reads the takes. Loose plates shake after each blow, the road breaks where bodies pressed and slid, cars dent where they were struck, [sparks](../../src/sculpt/sparks.nim), scraps and dust come from contacts by their energy, the sparks light what is near them, the camera shakes from the same list, and the sound is scored from it through [cues.nim](cues.nim).

## Making another fight

[production.nim](production.nim) is everything between a finished edit and the picture: broken road, crushed cars, scrap, sparks, dust, light, blur and the checking passes. [scoring.nim](scoring.nim), [voices.nim](voices.nim) and [the mix](mix.py) are the same for sound. A new fight writes its own takes, edit and cameras, declares the few names at the top of each file, and includes them. It can also bring its own light, air, asphalt, dirt, grade and lens: `production.nim` lists those optional names at the top, and leaves Rematch's dusk in place of any that are missing. [Underdog](../underdog/README.md) is built that way. `render.sh build/crossing WORK underdog` makes the whole film.

## Sound

[voices.nim](voices.nim) plays the fight through the rigs the two machines already have: Breakwater's contacts, hydraulics and diesel, and the GT's V8, servos and locks. [joints.nim](joints.nim) gives every joint of both machines a motor, a release and a stop, played at the speed it really turns. A small third rig holds armour on armour, folding bodywork and breaking road. [The mix](mix.py) balances the four stems, ducks everything before each passage's one big blow, and masters.

* Library recordings are only heard through a rig: slowed and cut short. Played raw, a hull gong is a gong and a ratchet wrench sounds like plastic bricks.
* The V8 turns at the speed the car really has in the picture, and the hydraulics follow the simulated joints. Only the joint doing the most work leads at any moment.
* A transformation is timed from the model's own panels with [robotfoley](../../src/sculpt/robotfoley.nim).
* A transformation is a passage of its own. List it in `changes` in `cues.nim` as `{start, stop, opening}` on the fight's clock, plus `"who":"bw"` for the big one. The engines and street step back, latches and motors build, and it ends on one lock at `stop`. Quick ones get fewer latches. Slow motion is deeper and longer.
* `engines` lists when the GT is a car, `stall` when the diesel dies.

## Light

[Dusk](dusk.nim) puts the sun straight down the avenue. The glass tower across the junction throws the sunset back as a large warm panel and is the key light on every face turned to the plaza. Shots that look up the avenue have the sun behind the lens and would see the panel, so they leave it out. `dustGlsl(..., ceiling=46)` caps the visible sun disc.

## Rebuild

Build the simulator once, as described in [physics](../../physics/README.md), then:

```sh
bash examples/rematch/render.sh build/crossing build/rematch-new
```

The input folder gets `breakwater.json` and `gt.json`, the two machines changing shape, from [inputs.nim](inputs.nim) if they are not there yet. `play TRUCK GT DIR preflight 0 3` (then 1 and 2 in parallel) validates every moving mesh, `read` reports what each shot shows of the fighters and any limb that jumps between two instants, `scout` renders single frames (`BIG=1` at delivery size) and `draft` a quick low-resolution pass. `slices` lists the shutter slices each frame will take: two when little moves, up to twelve in a whip pan, chosen by `followMotion` from the camera and every body in frame.

Motion blur is what makes this film slow, since every shutter slice poses both machines again. `pipeline=true` keeps still geometry on the card between slices and draws the sparks there too, which takes about a third off each frame. [frames.py](frames.py) runs one process on each card, because a second only queues behind the first, and starts again at the first unfinished shot after a stop. History resets at every cut, so the picture does not change. Every process reads the same settled `takes/`; do not rebuild `play` halfway through, because a changed hull bakes a different fight.

Put each version of a film in its own folder beside the last, and `frames.py` renders only the shots that changed. It poses every frame of a shot, compares it with the newest version that has one, and links the finished pictures when all of them agree. The log says which frame differs and in what: `lens`, `light`, `air`, `shapes`, `drawnOver` or `shutter`. A changed camera costs its own shot. A changed fight costs every shot from there on, and any earlier one where the road is already cracked in the same place, because plates are numbered over the whole fight. Any change to the renderer's own source renders everything. `FRESH=1` does too. `play TRUCK GT DIR prints FIRST PAST STEP` lists the prints without a card, and `PIECES=1` names each piece.
