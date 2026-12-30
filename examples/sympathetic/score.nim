## "Sympathetic": the score, the film clock and the recorded sand and water.
import std/[math, os]
import sculpt/resonance

const
  fps* = 24
  filmSeconds* = 27.0
  frames* = int(filmSeconds*fps)
  side* = 0.24
  grain* = 0.00036'f32
  cacheDir* = "build/sympathetic/cache"

let clock* = FilmClock(marks: @[
  (0.0, 1.0), (12.9, 1.0), (13.4, 0.035), (14.3, 0.035), (14.7, 0.012), (16.3, 0.012), (16.7, 0.05),
  (19.1, 0.05), (19.6, 1.0), (21.0, 1.0), (21.6, 0.19), (24.5, 0.19), (25.3, 0.45)])

proc filmed(screen: float64): float64 = clock.physical(screen)

let posts* = [PointSupport(x: 0.066, z: 0.066, stiffness: 900), PointSupport(x: -0.066, z: 0.066, stiffness: 900),
              PointSupport(x: 0.066, z: -0.066, stiffness: 900), PointSupport(x: -0.066, z: -0.066, stiffness: 900)]

proc plateScore*(): PlateScore =
  result = PlateScore(modes: plateModes(plateSpec(side, side), posts, terms = 14, count = 70),
                      bow: [0.030, 0.12], damping: 0.003)
  result.notes = @[
    PlateNote(start: 3.0, stop: 6.6, attack: 0.35, release: 0.25, mode: 8, speed: 0.42),
    PlateNote(start: 7.1, stop: 10.1, attack: 0.4, release: 0.25, mode: 20, speed: 0.42),
    # One held note in two parts. The bow digs in as time slows, and only then
    # does the drop pass its threshold.
    PlateNote(start: 10.6, stop: filmed(13.55), attack: 0.4, release: 0.004, mode: 34, speed: 0.42,
              dropLift: [70.0, 95.0], dropPull: 0.4),
    PlateNote(start: filmed(13.5), stop: filmed(16.6), attack: 0.002, release: 0.004, mode: 34, speed: 0.42,
              dropLift: [225.0, 235.0], dropPull: 0.4),
    PlateNote(start: filmed(16.65), stop: filmed(21.0), attack: 0.012, release: 0.02, mode: 39, speed: 0.46,
              dropPull: 7.5)]

let times* = clock.frameTimes(frames, fps)

proc water*(score: PlateScore): DropTake =
  score.recordDrop(liquidSpec(drag = 7), 0.0062, 0.0031, times, dish = 0.7, cells = 240, cache = cacheDir)

proc sand*(score: PlateScore, drops: DropTake, count = 34000): SandTake =
  score.recordSand(bedSpec(halfWidth = side/2, halfDepth = side/2, radius = grain, downhill = 0.12, scatter = 0.6), count, 41, times, drops, cacheDir)

when isMainModule:
  ## Cheap top view of the whole film. Sand and water only, no renderer.
  let dir = paramStr(1)
  createDir(dir)
  let score = plateScore()
  let drops = score.water
  let grains = score.sand(drops)
  const px = 240
  for f in countup(0, frames-1, 9):
    var img = newSeq[uint8](px*px*3)
    let h = drops.heights(f)
    for y in 0..<px:
      for x in 0..<px:
        let c = int(((float64(x)+0.5)/px*side-side/2)/drops.size*float64(drops.cells)+float64(drops.cells)/2)
        let r = int(((float64(y)+0.5)/px*side-side/2)/drops.size*float64(drops.cells)+float64(drops.cells)/2)
        img[(y*px+x)*3+2] = 26
        if c in 1..<drops.cells-1 and r in 1..<drops.cells-1:
          let i = r*drops.cells+c
          if h[i] > drops.cut:
            let g = (h[i+1]-h[i-1])/(2*drops.size/float64(drops.cells))
            img[(y*px+x)*3+2] = uint8(clamp(170+80*g, 60, 255))
            img[(y*px+x)*3+1] = uint8(clamp(100+80*g, 0, 255))
    for i in 0..<grains.count:
      let p = grains.grainAt(f, i)
      let x = int((p[0]+side/2)/side*px)
      let y = int((p[2]+side/2)/side*px)
      if x in 0..<px and y in 0..<px and p[1] > -0.02:
        for k in 0..1: img[(y*px+x)*3+k] = uint8(min(255, int(img[(y*px+x)*3+k])+70))
    var s = "P6\n240 240\n255\n"
    for v in img: s.add char(v)
    writeFile(dir/($(1000+f) & ".ppm"), s)
  var kept = 0
  for i in 0..<grains.count: kept += ord(grains.grainAt(frames-1, i)[1] > -0.02)
  echo "physical seconds ", times[^1], ", grains kept ", kept, " of ", grains.count
  for f in [0, 300, 340, 390, 420, 450, 470, 500, 520, 560, 600, 647]:
    echo f, " t=", times[f], " bodies ", drops.bodies[f].len, (if drops.bodies[f].len > 1: " gap mm " & $int(1000*abs(drops.bodies[f][0][0]-drops.bodies[f][1][0])) else: "")
