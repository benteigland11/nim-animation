# Underdog

A small machine beats a big one, because it never stands where he is swinging. The answer
to a fair question about [Rematch](../rematch/README.md): why would it box him?

34.5 seconds, 828 frames at 24 fps, all of it true speed. It changes shape three times to
win the fight, and once more to leave it.

Seven shots, 4.9 seconds each on average. The camera travels instead of cutting.

| Shot | What happens |
| --- | --- |
| over | From behind his heels, up his back and over his shoulder. The car goes between his boots, and both fists hit road it has already left |
| opens | It stands up out of the skid, turning to look at him, while he drags his fists out |
| beneath | Over its shoulder as it runs at him, down on the road as it slides under his fist, up as it swings round behind him on its claws |
| ride | Off the ground with it, on to his shoulders, and round the two of them while it hammers his neck |
| thrown | He gets both hands on it and hurls it 48 metres up the road at 22 m/s. It folds as it rolls, and comes out on its wheels pointing the wrong way. The camera stays with it as it lights up its tyres, brings its tail round in the smoke, and goes straight through the leg he is standing on at 32 m/s |
| last | He is down. It stands, and the camera backs off on a longer and longer lens until he is lying in front of us and it is over him. It looks at him for three seconds |
| leaves | The other side, close. Its back wheels come down under it and hold while the rest drops forward over them into a car. It backs off with its nose coming round past the lens, whips about behind the leg it took, and drives into the sun |

| Part | File |
| --- | --- |
| The fight, each beat planned from where the last one really left them | [takes.nim](takes.nim) |
| The edit and the cameras | [sequence.nim](sequence.nim), [coverage.nim](coverage.nim) |
| Skids, strides and the crater under his fists, for film and sound | [marks.nim](marks.nim) |
| The low sun, wet street, haze, dirt and lens | [light.nim](light.nim) |
| Everybody else on the avenue, with `-d:busy` | [traffic.nim](traffic.nim), [gridlock.nim](gridlock.nim), [street_sound.py](street_sound.py) |
| The picture and the sound cues, on Rematch's shared finishing | [film.nim](film.nim), [cues.nim](cues.nim) |

Everything after `contact` depends on how it lands. Too low and it bounces off the flat of
his back; too fast and it goes over his head. `aloft` and the run up set both. While he
carries it, one of his boots has to stay behind the pair's combined weight or he goes over
backwards. The slam on the road is a take of its own that hands over at the cut to `beneath`,
so it can be changed freely.

The throw is not posed either. [tumblefold](../../src/sculpt/tumblefold.nim) takes over the
speed and spin he gave it and rolls the shape it has at each moment, so the folding and the
rolling are one move. His knee is `frail`: the car's own weight and speed tear it.

Nor is the drive. [roadcar](../../src/sculpt/roadcar.nim) puts the car on four tyres with real
grip, starting from the speed the roll left it with. The fight tries every way the throw could
land it, and both ways round from there, and keeps the quickest that stays on the street, does
not balance on its head on the way and hits hard enough to take the leg. A path no tyres could
drive is printed as "the car cheats". Tyre smoke, the squeal and the engine's revs all come
from what each tyre was doing. It leaves the same way, with a `jTurn`: his leg is lying two
lengths behind it, so it backs off across the road and goes out by the far end.
Just before that, `planted` finds how far its body has to move for the wheels it stands on
not to skate while it changes shape.

`changes` in [takes.nim](takes.nim) lists every transformation. The picture, the tyre smoke
and the sound all read it. A fold spends most of its time where every panel is moving, so
it does not sit still and then snap shut.

Nothing passes through the road. The solver knows both of them as plain blocks, and the armour
drawn on them is bigger, so `solid` in [film.nim](film.nim) breaks the road wherever his forty
tonnes press into it and carries every other part over the top. Check a cut with every frame,
in as many parts as you like at once. It prints `under` for a piece deeper than 3 cm, and `up`
for how far a part had to be carried. Up to 5 cm is them biting in.

```sh
for k in 0 1 2 3 4 5; do film TRUCK.json GT.json DIR floor $k 6 > floor$k.log & done; wait
```

## In traffic

This is the finished film. `-d:busy` makes the same fight in a street full of people. Without it everything is the first
cut, eight cars standing. The seven shots and the ending are the same; it runs 827 frames.
In `last` the camera stands at the corner, square to the slide, and turns with it as it comes
out from under him, opens and stands up. The same turn goes on into one slow move round the big one as he heaves
himself up on his hands, and stops on his face with the Ford standing behind him in the sun.
In `leaves` it crouches, springs, folds in the air as it did off the van (`dived` in
[takes.nim](takes.nim)), lands a car, spins its nose round and drives off, all from one place.

| When | Who is caught in it |
| --- | --- |
| 2 s | A driver stops for him. The one behind is looking at him and not at the brake lights, and four more queue up behind the crash |
| 6 to 11 s | A cab brakes under the big one and its driver gets out. He drives a fist through the bonnet, rips it off the road and slings it over the small one. It comes down on its roof and slides out past us. One tracking shot runs beside the slide, square to the two of them as it goes under his fist, then swings in behind the small one, stops, and lets the cab come at it. The cut is on the push of the jump, to a low side view that holds the whole leap |
| 16 s | A van making a run for it is caught by the back of its roof. The Ford digs in, swings round it, folds up while it hangs on, and shoves it off at the kerb |
| 20 s on | The Ford goes past an SUV its driver has left, and the big one goes down against it |

### Shooting a slide, a throw and a leap

What working crews and previs editors say, and where it went in [coverage.nim](coverage.nim):

- Map out the ground early, then protect it ([Frame.io](https://blog.frame.io/2019/01/31/editing-action-scenes/)). `beneath` opens over the small one's shoulder with him at the far end of the road.
- Track square to the line of action, wide, slow and smooth, and hold the shot ([In Depth Cine on John Wick 4](https://www.indepthcine.com/videos/john-wick-4)). The camera runs along the kerb 8 to 12 m off on a 22 mm lens, so both are whole as it goes under his fist.
- Put the camera where an operator could stand, so big things stay big ([fxguide on Pacific Rim](https://www.fxguide.com/?p=45223)). It is at chest height or lower for the slide and the leap.
- Let a shot show a complete action, and cut on movement ([Third Floor's editors](https://www.provideocoalition.com/art-of-the-cut-with-the-previs-editors-of-the-third-floor/)). The leap is one picture from push to landing. The old cut was in mid-air.

### One operator for the whole film

The traffic cut had good shots that did not belong together: a whip here, a zoom there. These
hold in every one of them now, and `carried` in [coverage.nim](coverage.nim) enforces the first:

- The camera has weight. It follows the plan averaged over 0.4 s either side, so no move starts or stops with a jerk. Only a real cut breaks that, and `opens` to `beneath` is not one.
- It stays on the same side of the two of them from the first frame to the last.
- A turn takes the time it needs at one even rate. Nothing passes faster than a picture's width a second. If it would, move the camera to where the action comes at it or crosses further off, or start the turn sooner. Do not turn faster.
- Both of them stay in the picture whenever what one does depends on the other.
- A lens changes a few millimetres while the camera travels, and never during an event.
- A cut turns at least 30 degrees.

Measure those over all frames before rendering: eye speed, turn as a share of the picture's width, and where each one is in the picture. For half a turn round two moving things, write the rules down as costs and let a least squares solver find the smoothest path. The marks for `beneath` and `last` came out of one.

Stopping the camera for the cab is our own rule. None of them covers a thing thrown at the lens.

The grab is [swinground](../../src/sculpt/swinground.nim). Four settings shape it, read from the
environment while trying things out: `VAULT` how he reaches for the van, `SWING` how long he hangs
on, at what arm's length, and how hard he shoves, `BACK` where he passes the stopped SUV on the way
back, and `OUT` the gap he leaves by. `CROUCH` is how low his hips go when he opens and folds at the end.

Who drives where is in [traffic.nim](traffic.nim), one line for each car, and
[motorist](../../src/sculpt/motorist.nim) finds when each has to brake. A car is parked at a
kerb, waiting at a light, or stopped in its lane by the fight, and nowhere else.
[gridlock.nim](gridlock.nim) draws them, with every dent where the solver landed the hit, and
[street_sound.py](street_sound.py) gives them tyres, engines, horns and crunches from the same
cue sheet. Build film, cues and animatic with the same flag, in a folder of their own.
The animatic then also prints any car that is inside another, any that jumps between two
frames, and any the camera goes through.

Nobody comes out of it clean. `worn` in [light.nim](light.nim) adds scrapes, dust and the other one's
paint a blow at a time, a little each, so the Ford that drives off has been in a fight.

The finished picture is 2520 by 1080, set in [config.nims](config.nims) with the most shutter slices
a fast frame may take. `play … cost` times each layer of a picture, and `play … slices` says how
many passes each shot needs. One process takes about 3 GB; run nothing else heavy beside it.

Moving a car moves the fight. Where the small one can land and how it gets round depend on
who is in the way, so run the animatic after every change, and look at `trip` in
[sequence.nim](sequence.nim) if the tumble comes out longer or shorter.

### Other light

`light.nim` hangs the light and [hours.nim](hours.nim) holds the numbers: one row each for `lowSun`
(the first cut), `day` (the traffic cut), `evening`, `rain` and `night`. A development build picks one with
`LIGHT=evening`, a finished one with `-d:hour=evening`. A new light is a new row. Where the sun stands
matters most: it has to come straight down the avenue. A few degrees off and the towers put half the
road, and the fight, in shade.

## Sound design

The full render uses [the Underdog mix](mix.py). To change sound on an existing
cut, run from the repository root with the film folder and a separate output folder.

```sh
bash examples/underdog/rescore.sh build/underdog-film evidence/underdog
```

Supply `Underdog.mp4` and its matching `cues.json` together. This writes
`Underdog-Overdrive.mp4`, a 24-bit 48 kHz stereo WAV and a listening MP3. It checks
the video stream hash and the frame and audio clocks. The original stays intact.

[The shared Nim renderer](../rematch/voices.nim) uses `--action examples/underdog/foley`
for this film. It writes the GT and truck movement separately from their powertrains
and skips the older contact rigs. The original four-stem and `--split` modes
remain available for Rematch.

[Movement](../rematch/movement.nim) takes only joint velocity, body travel, edit
timing and camera position. Its typed template binds each layer to the torso,
arms, legs or air moving past the body. The two profiles respond to 120 Hz pose
samples with different gearing and inertia. Test free flight, stationary silence
and individual joints without supplying any contacts.

```sh
nim c -r -d:release -o:build/test_movement examples/rematch/test_movement.nim
```

The film mix adds runs through the gears, contact effects and throws over those
continuous tracks. It follows both panel activity curves during changes and
emphasizes strong latch arrivals at least 205 ms apart in source time. The
choice of featured gestures and the dramatic balance belong to this cut.

The recordings in `foley/` were generated with OpenAI Sound for this film, including the `avenue` ambience. The Nim sampler reads
`giant`, `rotor` and `flux` as mono PCM WAVs. The mix also uses `blade`,
`crumple`, `crusher` and `skid` as FLACs. The traffic,
V8, diesel and tyre models stay in the mix. All sources run locally at 48 kHz.

The initial brake chirp follows the start of the first transformation. The
landing chirp and sustained screech use the load-weighted slip and wheel speed
that `cues.nim` samples at 60 Hz. The screech releases below 2 m/s of scrub, or
lower when the whole launch slips less than that, leaving the engine audible as
the GT finds grip.

`MOVES, JOINTS, CHANGES, ENGINES` at the top of the mix set the balance. The machines
come first: how they move, how they change, then what drives them. While one changes
shape its engine and the street step back, and its joints do not. The V8 leads when
the car drives in and when it drives back at him.

`PAYOFF, ASIDE, FIGHT` keep the transformations the loudest thing in the film, level only with the voices. They are
mastered on their own and laid over the finished fight, which steps back while they happen,
because a compressor shared with the blows flattens them. `payoff` gives each one its weight:
it unlocks, heavy gears come faster and faster, and it slams home. Check that the gears still
stand out from the motor after any change: louder and smeared is not bigger.

`VOICES, UNDER` set the voices. Every line and grunt is mastered alone to the same loudness,
level with the changes, and laid over the finished film; `UNDER` is what is left of the fight
beneath it. Two of them shouting at once are as loud as one, and a shout that is still going
when a change starts fades out over its first moments so the gears are heard.

`tyres` in `cues.json` holds both drives with a gap between them, and the mix takes each on
its own. The street recording is shorter than the film and goes round again.

The mix finds its own moments in `cues.json`: the hardest hit of the throw, the
one where it comes off its roof, his chest going down, and whatever of him lands
hardest after that. Change the fight and rerun it. No times need editing.

## Rebuild

This film needs [nim-physics](https://github.com/benteigland11/nim-physics). It simulates the
fight, the throw, every car on its tyres and the machines changing shape. The results are not
in the repository, so build it first. The version is pinned in [physics](../../physics/README.md).

```sh
git clone https://github.com/benteigland11/nim-physics.git build/nim-physics
bash physics/build.sh build/nim-physics build/rigid
```

Then make the film, traffic and all. `QUIET=1` in front gives the first cut.

```sh
bash examples/rematch/render.sh build/crossing build/underdog-new underdog
```

The first folder gets `breakwater.json` and `gt.json`, the two machines changing shape, called
TRUCK.json and GT.json elsewhere on this page. [inputs.nim](../rematch/inputs.nim) makes them
once from the rigs in [machine.nim](../breakwater/machine.nim) and [apex_gt.nim](../ford_gt/apex_gt.nim).
The second gets the simulated fight, the sound and the film. Rendering needs a card with
Vulkan ray tracing and Open Image Denoise. Name yours in `SCULPT_CARDS`, `7900 XTX` if left out.

To work on the fight itself, without a GPU, once those two files are there:

```sh
nim c -d:release -d:busy --threads:on -d:sculptDevelopment -o:build/underdog/animatic examples/underdog/animatic.nim
build/underdog/animatic build/crossing/breakwater.json build/crossing/gt.json build/underdog
build/underdog/animatic build/crossing/breakwater.json build/crossing/gt.json build/underdog side 5 10
CLOSE=1 build/underdog/animatic build/crossing/breakwater.json build/crossing/gt.json build/underdog side 6 9
```

To work on the movement, use clay. It draws the real machines in grey, one shot in about five seconds:

```sh
./sculpt clay examples/underdog/animatic.nim -d:busy -- build/crossing/breakwater.json build/crossing/gt.json build/underdog clay 338 492
```

The first run writes the edit as numbered pictures and reports shots that hide the fight
and limbs that jump. The second is a plain side view that also lists every punch and grab
with how close it came. `CLOSE=1` stays on the small one, to read its pose.
