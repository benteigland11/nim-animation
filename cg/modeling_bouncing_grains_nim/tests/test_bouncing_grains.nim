import std/[unittest, math]
import bouncing_grains_lib

proc bands(x, z: float32): Shake =
  ## Still lines at x = -0.05 and 0.05, strongest between and outside them.
  let k = float32(PI)/0.1'f32
  let w = cos(k*x)
  let slope = -k*sin(k*x)*(if w >= 0: 1'f32 else: -1'f32)
  Shake(speed: 0.5'f32*abs(w), acceleration: 900'f32*abs(w),
        downX: (if slope > 0: -1'f32 else: 1'f32), steep: 0.5'f32*abs(slope))

proc still(x, z: float32): Shake = Shake()

suite "bouncing grains":
  test "grains collect on the still lines":
    var bed = scatterGrains(bedSpec(), 4000, 7)
    proc near(b: GrainBed): float =
      var hit, kept = 0
      for g in b.grains:
        if g.phase == lost: continue
        inc kept
        if abs(abs(g.x)-0.05'f32) < 0.006'f32: inc hit
      hit/kept
    let before = bed.near
    for _ in 0..<2400: bed.advance(1/600, bands)
    check before < 0.15
    check bed.near > 0.85
    check bed.counts[lost] < 1600

  test "a quiet table keeps every grain exactly in place":
    var bed = scatterGrains(bedSpec(), 500, 3)
    let start = bed.grains
    for _ in 0..<100: bed.advance(1/600, still)
    check bed.grains == start

  test "same seed replays exactly and another seed differs":
    var a = scatterGrains(bedSpec(), 300, 11)
    var b = scatterGrains(bedSpec(), 300, 11)
    let c = scatterGrains(bedSpec(), 300, 12)
    for _ in 0..<300:
      a.advance(1/600, bands)
      b.advance(1/600, bands)
    check a.grains == b.grains
    check a.grains[0].x != c.grains[0].x

  test "crowded grains pile up instead of overlapping":
    let bed = scatterGrains(bedSpec(halfWidth = 0.004, halfDepth = 0.004), 900, 5)
    var top = 0'f32
    for g in bed.grains: top = max(top, g.y)
    check top > 5*bed.spec.radius
    check bed.counts[resting] == 900

  test "grains stay outside an obstacle":
    let block1 = [Obstacle(x: 0, z: 0, radius: 0.02)]
    var bed = scatterGrains(bedSpec(), 2000, 9, obstacles = block1)
    for _ in 0..<600: bed.advance(1/600, bands, block1)
    var inside = 0
    for g in bed.grains:
      if sqrt(g.x*g.x+g.z*g.z) < 0.0195'f32: inc inside
    check inside == 0

  test "sand does not jump into heaps when the vibration stops":
    var bed = scatterGrains(bedSpec(), 9000, 13)
    for _ in 0..<1800: bed.advance(1/600, bands)
    let sounding = bed.grains
    for _ in 0..<120: bed.advance(1/600, still)
    var jumped, kept = 0
    for i, g in bed.grains:
      if g.phase == lost or sounding[i].phase == lost: continue
      inc kept
      if hypot(g.x-sounding[i].x, g.z-sounding[i].z) > 2*bed.spec.radius: inc jumped
    check jumped/kept < 0.1

  test "an obstacle sliding over resting grains sweeps them aside":
    var bed = scatterGrains(bedSpec(), 6000, 21)
    let start = bed.grains
    var last: Obstacle
    for k in 0..<900:
      last = Obstacle(x: -0.03'f32+0.06'f32*min(float32(k)/600, 1'f32), z: 0, radius: 0.008)
      bed.advance(1/600, still, [last])
    var under, moved = 0
    for i, g in bed.grains:
      if sqrt((g.x-last.x)*(g.x-last.x)+g.z*g.z) < last.radius: inc under
      if g.x != start[i].x or g.z != start[i].z:
        inc moved
        check abs(g.z) < 0.012'f32
    check under == 0
    check moved > 50
    check bed.counts[resting] == 6000

  test "swept grains topple instead of stacking into towers":
    # A drop sits on a still line, so sand keeps arriving at its rim.
    let drop = [Obstacle(x: 0.05, z: 0, radius: 0.007)]
    var bed = scatterGrains(bedSpec(), 12000, 31, obstacles = drop)
    for _ in 0..<1500: bed.advance(1/600, bands, drop)
    for _ in 0..<120: bed.advance(1/600, still, drop)
    var rim, open = 0'f32
    for g in bed.grains:
      if g.phase == lost: continue
      let d = hypot(g.x-drop[0].x, g.z)
      if d < 0.010'f32: rim = max(rim, g.y)
      elif d > 0.020'f32: open = max(open, g.y)
    check rim < 2*open

  test "invalid input is rejected":
    expect ValueError: discard bedSpec(radius = 0)
    expect ValueError: discard bedSpec(scatter = 2)
    expect ValueError: discard scatterGrains(bedSpec(), 0, 1)
    var bed = scatterGrains(bedSpec(), 5, 1)
    expect ValueError: bed.advance(0, still)
