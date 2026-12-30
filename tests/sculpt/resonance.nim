## Film clock, note loudness, recorded sand and water, replay from disk.
import std/[math, os]
import sculpt/resonance

let clock = FilmClock(marks: @[(1.0, 1.0), (2.0, 0.1), (3.0, 0.1)])
doAssert clock.rateAt(0.5) == 1 and abs(clock.rateAt(9)-0.1) < 1e-12
doAssert abs(clock.rateAt(1.5)-sqrt(0.1)) < 1e-9 # Halfway in even steps of speed.
doAssert abs(clock.physical(1)-1) < 1e-9
let times = clock.frameTimes(97, 24)
for f in [24, 60, 96]: doAssert abs(times[f]-clock.physical(f/24)) < 1e-4
for f in 1..<times.len: doAssert times[f] > times[f-1]

let note = PlateNote(start: 0.1, stop: 0.9, attack: 0.1, release: 0.05, mode: 8, speed: 0.42)
doAssert note.swell(0) == 0 and note.swell(0.8) > 0.99 and note.swell(1.2) < 1e-6

let posts = [PointSupport(x: 0.066, z: 0.066, stiffness: 900), PointSupport(x: -0.066, z: 0.066, stiffness: 900),
             PointSupport(x: 0.066, z: -0.066, stiffness: 900), PointSupport(x: -0.066, z: -0.066, stiffness: 900)]
let score = PlateScore(modes: plateModes(plateSpec(0.24, 0.24), posts, terms = 12, count = 24),
                       bow: [0.03, 0.12], damping: 0.003,
                       notes: @[PlateNote(start: 0.1, stop: 2.9, attack: 0.1, release: 0.05, mode: 8, speed: 0.42)])
var film: seq[float64]
for f in 0..60: film.add f/20
let cache = getTempDir()/("sculpt-resonance-" & $getCurrentProcessId())

let water = score.recordDrop(liquidSpec(), 0.006, 0.003, film, size = 0.032, cells = 48, cache = cache)
doAssert water.bodies.len == film.len and water.bodies[^1].len == 1
let shell = water.liquidMesh(water.frames-1)
let open = water.liquidMesh(water.frames-1, underside = false)
doAssert shell.triangles.len > 100 and open.triangles.len > 0 and open.triangles.len < shell.triangles.len

let bed = bedSpec(radius = 0.0005, downhill = 0.12, scatter = 0.6)
let sand = score.recordSand(bed, 3000, 5, film, water, cache)
let map = score.modes.amplitudeMap(score.modes.drive(0.03, 0.12, 1, score.modes.hertz[8], 0.003), 81, 81)
proc loudness(frame: int): float =
  ## Mean plate motion under the sand, against the loudest place.
  var kept = 0
  for i in 0..<sand.count:
    let g = sand.grainAt(frame, i)
    if g[1] < -0.01: continue
    result += map.amplitudeAt(g[0], g[2])/map.peak
    inc kept
  result /= float(kept)
echo "mean loudness under the sand: ", loudness(0), " then ", loudness(20), " ", loudness(40), " ", loudness(60)
doAssert loudness(film.len-1) < 0.5*loudness(0) # Sand has left the loud places.
let mesh = sand.sandMesh(3, 0.0005)
doAssert mesh.vertices.len == 6*sand.count and mesh.triangles.len == 8*sand.count
for t in mesh.triangles[^8..^1]: doAssert t[2] < int32(mesh.vertices.len)

# A second recording comes from disk and is identical. A changed note is not reused.
let again = score.recordSand(bed, 3000, 5, film, water, cache)
for i in countup(0, sand.count-1, 97): doAssert again.grainAt(12, i) == sand.grainAt(12, i)
var files = 0
for _ in walkFiles(cache/"*.bin"): inc files
doAssert files == 2
var louder = score
louder.notes[0].speed = 0.5
discard louder.recordSand(bed, 3000, 5, film, water, cache)
files = 0
for _ in walkFiles(cache/"*.bin"): inc files
doAssert files == 3
removeDir(cache)
echo "resonance: clock, sand figure, water and replay agree"
