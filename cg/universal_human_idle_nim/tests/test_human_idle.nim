import std/[unittest, math]
import human_idle_lib

suite "eyes":
  test "a jump takes longer the further it goes":
    check saccadeSeconds(0) == saccadeFloor
    check abs(saccadeSeconds(10) - 0.049) < 1e-5
    check glanceSize(1, 12) < 0.4
    check glanceSize(0.0001, 12) == 12
  test "listeners hold a look, talkers leave it more often":
    proc share(habit: GazeHabit): tuple[away: float32, count: int] =
      for seed in 1'u32..12'u32:
        var was = false
        for i in 0..<6000:
          let look = gazeTiming(habit).lookAt(seed, i.float32*0.02, 2)
          if look.away: result.away += 1'f32/72000
          if look.away and not was: inc result.count
          was = look.away
    let quiet = share(listening)
    let busy = share(talking)
    check quiet.away in 0.02'f32..0.12'f32
    check busy.away in 0.12'f32..0.40'f32
    check busy.count*2 > quiet.count*3
  test "the look stays on the mark when told to, and never freezes":
    let timing = gazeTiming(listening)
    var places = 0
    for f in timing.fixations(7, 3, 20, glances = false):
      check not f.away
      check hypot(f.side, f.up) < 3.2
      inc places
    check places in 12..60
  test "sampling out of order gives the same look":
    let timing = gazeTiming(talking)
    let late = timing.lookAt(3, 41.2, 2)
    discard timing.lookAt(3, 2, 2)
    check timing.lookAt(3, 41.2, 2) == late
  test "bad input":
    expect ValueError:
      for f in GazeTiming().fixations(1, 1, 1): discard f

suite "lids":
  test "the rate is right and the gaps are uneven":
    var count = 0
    var least = 1e9'f32
    var most, before = 0'f32
    for seed in 1'u32..20'u32:
      before = -1
      for t in blinks(17, seed, 120):
        if t < 0: continue
        if before >= 0:
          least = min(least, t - before)
          most = max(most, t - before)
        before = t
        inc count
    check abs(count.float32/40 - 17) < 2.5
    check least < 1 and most > 9
  test "a blink shuts fully and closes faster than it opens":
    var peak, at = 0'f32
    for i in 0..170:
      let w = lidAt(i.float32*0.001)
      if w > peak:
        peak = w
        at = i.float32*0.001
    check peak > 0.99
    check at < 0.075
    check lidAt(-1) == 0 and lidAt(0.2) == 0
    expect ValueError:
      for t in blinks(0, 1, 1): discard t
  test "wide turns bring a blink":
    check blinkShare(3) == 0
    check blinkShare(40) > 0.96

suite "standing":
  test "weight holds for long stretches at the published asymmetry":
    let habit = standingHabit()
    var difference = 0'f32
    var moves = 0
    for seed in 1'u32..60'u32:
      var before = habit.weightAt(seed, 0)
      for i in 0..<600:
        let w = habit.weightAt(seed, i.float32*0.5)
        check abs(w) <= 1
        difference += abs(w)/36000
        if abs(w - before) > 0.1: inc moves
        before = w
    check difference in 0.17'f32..0.42'f32
    # A change spans a few half-second samples.
    check moves.float32/300 in 1'f32..12'f32
  test "the body never jumps":
    let habit = StandingHabit(oneLeg: 1, shiftsPerMinute: 6, fidgetsPerMinute: 4, load: 0.8)
    for seed in 1'u32..8'u32:
      var before = habit.weightAt(seed, 0)
      for i in 1..<6000:
        let w = habit.weightAt(seed, i.float32/60)
        check abs(w - before) < 0.06
        before = w
  test "sway is slow and small":
    var path, far = 0'f32
    var a = swayAt(5, 0)
    for i in 1..6000:
      let b = swayAt(5, i.float32*0.01)
      path += hypot(b.side - a.side, b.ahead - a.ahead)
      far = max(far, hypot(b.side, b.ahead))
      a = b
    check path/60 in 0.002'f32..0.0092'f32
    check far < 0.009
