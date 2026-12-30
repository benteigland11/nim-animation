## A dark kitchen, a table and one small cake.
import std/math
import sculpt/[cinema, casting, candle, interior]

const
  tableTop* = -0.262'f32
  cakeAt* = vec3(0, tableTop+0.013, 0.30)
  cakeTall = 0.060'f32
  cakeWide = 0.052'f32
  candleTop* = vec3(0, -0.131, 0.30)
  wick* = vec3(0, candleTop[1]+0.0065, 0.30)

proc frosted(): Mesh =
  ## One wall and top with the soft marks of a palette knife.
  patch(160, 44, proc(u, v: float32): Point[Local] =
    let a = u*Turn
    let s = v*1.62'f32
    let edge = 0.009'f32
    var r, y: float32
    if s < 1:
      r = cakeWide+0.0011'f32*sin(3*a+2.2'f32*s)*s+0.0006'f32*sin(26*s+2*sin(a))
      y = s*(cakeTall-edge)
    elif s < 1.2'f32:
      let k = (s-1)/0.2'f32*Turn/4
      r = cakeWide-edge*(1-cos(k))
      y = cakeTall-edge+edge*sin(k)
    else:
      let k = (s-1.2'f32)/0.42'f32
      r = (cakeWide-edge)*(1-k)
      y = cakeTall+0.0009'f32*sin(9*a+30*k)*k*(1-k)*4
    localPoint(r*cos(a), y, -r*sin(a)), wrapU = true)

proc rosette(): Mesh =
  ## A star-tip swirl that folds over itself and ends in a peak.
  patch(96, 40, proc(u, v: float32): Point[Local] =
    let a = u*Turn
    let twist = a+4.4'f32*v
    let ridge = 1+0.17'f32*cos(7*twist)*(1-0.4'f32*v)
    let step = 1-0.16'f32*pow(abs(sin(Turn*1.1'f32*v+0.5'f32*a)), 3)
    let r = 0.0108'f32*pow(max(0'f32, 1-v), 0.72'f32)*ridge*step*(0.82'f32+0.5'f32*ease(0, 0.16, v)*(1-v))
    localPoint(r*cos(a)+0.0012'f32*v*v, 0.0135'f32*pow(v, 0.86'f32), -r*sin(a)), wrapU = true)

let
  cakeMesh = frosted()
  swirl = rosette()
  sprinkle = blockMesh(vec3(0.0011, 0.0055, 0.0011), bevel = metres(0.0005), segments = 3)
  plate = revolve(@[(0.0001'f32, 0.004'f32), (0.052'f32, 0.004'f32), (0.066'f32, 0.0065'f32), (0.086'f32, 0.0125'f32),
                    (0.0875'f32, 0.0118'f32), (0.067'f32, 0.004'f32), (0.050'f32, 0'f32), (0.0001'f32, 0'f32)], 128)
  board = blockMesh(vec3(1.9, 0.034, 1.25), bevel = metres(0.006), segments = 4)
  jar = revolve(@[(0.0001'f32, 0'f32), (0.045'f32, 0'f32), (0.05'f32, 0.01'f32), (0.05'f32, 0.115'f32), (0.036'f32, 0.13'f32),
                  (0.036'f32, 0.142'f32), (0.041'f32, 0.144'f32), (0.041'f32, 0.162'f32), (0.0001'f32, 0.164'f32)], 48)
  pan = revolve(@[(0.0001'f32, 0'f32), (0.105'f32, 0'f32), (0.112'f32, 0.008'f32), (0.118'f32, 0.075'f32), (0.114'f32, 0.075'f32),
                  (0.106'f32, 0.012'f32), (0.0001'f32, 0.006'f32)], 64)
  cup = revolve(@[(0.0001'f32, 0'f32), (0.030'f32, 0'f32), (0.036'f32, 0.006'f32), (0.040'f32, 0.085'f32), (0.037'f32, 0.085'f32),
                  (0.033'f32, 0.010'f32), (0.0001'f32, 0.008'f32)], 64)

proc addKitchen*(art: var Sculpture) =
  let wall = enamel(vec3(0.24, 0.27, 0.27), 0, 0.78)
  let cabinet = enamel(vec3(0.085, 0.135, 0.13), 0, 0.42, coat = 0.25, coatRoughness = 0.3)
  let slab = enamel(vec3(0.33, 0.30, 0.26), 0, 0.28)
  let brass = enamel(vec3(0.78, 0.55, 0.26), 1, 0.27)
  let copper = enamel(vec3(0.82, 0.42, 0.25), 1, 0.24)
  let glass = enamel(vec3(0.40, 0.42, 0.40), 0, 0.08, coat = 1, coatRoughness = 0.03)
  art.put(root(), "wall_back", blockMesh(vec3(6, 3.2, 0.1)), wall, moveBy(0, 0.55, -2.55))
  art.put(root(), "wall_left", blockMesh(vec3(0.1, 3.2, 6)), wall, moveBy(-2.35, 0.55, 0))
  art.put(root(), "floor", blockMesh(vec3(6, 0.1, 6)), enamel(vec3(0.10, 0.075, 0.055), 0, 0.5), moveBy(0, -1.09, 0))
  # Counter and drawers along the back, an oven with a clock, a shelf above.
  art.put(root(), "counter", blockMesh(vec3(3.6, 0.04, 0.64), bevel = metres(0.006)), slab, moveBy(-0.4, -0.12, -2.18))
  for i in 0..5:
    let x = -1.95'f32+0.6'f32*i.float32
    let c = root().child("unit" & $i, moveBy(x, -0.58, -1.90))
    art.put(c, "door", blockMesh(vec3(0.56, 0.86, 0.03), bevel = metres(0.006)), cabinet)
    art.put(c, "pull", blockMesh(vec3(0.16, 0.012, 0.022), bevel = metres(0.005)), brass, moveBy(0, 0.33, 0.032))
  art.put(root(), "shelf", blockMesh(vec3(2.1, 0.03, 0.24), bevel = metres(0.004)),
          enamel(vec3(0.24, 0.13, 0.065), 0, 0.5), moveBy(-0.55, 0.42, -2.34))
  let tins = [vec3(0.55, 0.20, 0.12), vec3(0.62, 0.56, 0.44), vec3(0.16, 0.30, 0.31), vec3(0.66, 0.48, 0.18)]
  for i in 0..8:
    let r = variation(515, i)
    art.put(root(), "jar" & $i, jar, (if i mod 3 == 1: glass else: enamel(tins[i mod 4], 0, 0.3, coat = 0.6)),
            moveBy(-1.45'f32+0.225'f32*i.float32+r.draw(0, -0.03, 0.03), 0.435, -2.34)*stretch(1, r.draw(1, 0.8, 1.35), 1))
  art.put(root(), "rail", blockMesh(vec3(1.5, 0.014, 0.014), bevel = metres(0.006)), brass, moveBy(-0.45, 0.33, -2.40))
  for i in 0..3:
    let size = 0.72'f32+0.13'f32*i.float32
    art.put(root(), "pan" & $i, pan, copper,
            moveBy(-1.0'f32+0.34'f32*i.float32, 0.15, -2.44)*pitch(radians(Turn/4-0.12))*stretch(size, size, size))
  # Oven clock. Seen only as a small green blur.
  for i in 0..3:
    art.put(root(), "clock" & $i, blockMesh(vec3(0.016, 0.034, 0.004)),
            enamel(vec3(0.01, 0.02, 0.015), 0, 0.4, glow = vec3(0.10, 1.5, 0.62)),
            moveBy(0.62'f32+0.03'f32*i.float32+(if i > 1: 0.02'f32 else: 0'f32), -0.02, -2.10))
  # Moonlit window in the left wall.
  let pane = enamel(vec3(0, 0, 0), 0, 0.4, glow = vec3(0.30, 0.62, 1.42)*0.34)
  for i in 0..1:
    for j in 0..2:
      art.put(root(), "pane" & $i & $j, blockMesh(vec3(0.006, 0.34, 0.42)), pane,
              moveBy(-2.285, 0.26'f32+0.37'f32*j.float32, -1.55'f32+0.46'f32*i.float32))
  art.put(root(), "sill", blockMesh(vec3(0.16, 0.03, 1.05)), enamel(vec3(0.5, 0.5, 0.47), 0, 0.5), moveBy(-2.24, 0.05, -1.32))
  # The same moon through a window behind the camera, dim enough to lose to one flame.
  art.put(root(), "moon", ball(0.30, 12, 8), enamel(vec3(0, 0, 0), 0, 0.5, glow = vec3(0.62, 1.10, 2.05)*5.1).unseenLight,
          moveBy(-1.25, 0.62, 0.95))

proc addTable*(art: var Sculpture) =
  art.put(root(), "table", board, wornWalnut(), moveBy(0, tableTop-0.017, 0.86))
  let china = enamel(vec3(0.78, 0.76, 0.71), 0, 0.22, coat = 0.6, coatRoughness = 0.06)
  art.put(root(), "plate", plate, china, moveBy(cakeAt[0], tableTop, cakeAt[2]))
  let icing = enamel(vec3(0.83, 0.74, 0.62), 0, 0.46, sss = 0.5, sssRadius = vec3(0.0034, 0.0021, 0.0012))
  let pink = enamel(vec3(0.80, 0.40, 0.36), 0, 0.42, sss = 0.5, sssRadius = vec3(0.0034, 0.0016, 0.0010))
  let cake = root().child("cake", moveBy(cakeAt[0], tableTop+0.0042, cakeAt[2]))
  art.put(cake, "icing", cakeMesh, icing)
  for i in 0..<11:
    let a = Turn*i.float32/11
    art.put(cake, "swirl" & $i, swirl, (if i mod 2 == 0: pink else: icing),
            moveBy(0.0385'f32*cos(a), cakeTall-0.0008'f32, 0.0385'f32*sin(a))*yaw(radians(2.1'f32*i.float32)))
  for i in 0..<16:
    let a = Turn*i.float32/16
    art.put(cake, "foot" & $i, swirl, icing, moveBy(0.0525'f32*cos(a), -0.001, 0.0525'f32*sin(a))*
            yaw(radians(1.3'f32*i.float32))*stretch(0.78, 0.72, 0.78))
  let dyes = [vec3(0.80, 0.16, 0.12), vec3(0.85, 0.55, 0.08), vec3(0.12, 0.42, 0.50), vec3(0.85, 0.82, 0.76), vec3(0.35, 0.55, 0.20)]
  for i in 0..<46:
    let r = variation(2024, i)
    let a = r.draw(0, 0, Turn)
    let d = sqrt(r.draw(1, 0.05, 1))*0.0265'f32
    art.put(cake, "sprinkle" & $i, sprinkle, enamel(dyes[i mod 5], 0, 0.25, coat = 0.5),
            moveBy(d*cos(a), cakeTall+0.0006'f32, d*sin(a))*yaw(radians(r.draw(2, 0, Turn)))*pitch(radians(Turn/4+r.draw(3, -0.12, 0.12))))
  art.put(root(), "cup", cup, china, moveBy(-0.20, tableTop, 0.52))

proc addCandle*(art: var Sculpture, wax: WaxTake, fire: FlameTake, t: float32) =
  let now = fire.at(t)
  art.put(root(), "candle", wax.at(t), waxFinish(vec3(0.76, 0.30, 0.27), now.power), moveBy(candleTop[0], candleTop[1], candleTop[2]))
  art.put(root(), "wick", ball(1, 12, 16), enamel(vec3(0.0010, 0.0007, 0.0005), 1, 1),
          moveBy(wick[0], wick[1]-0.0028'f32, wick[2])*stretch(0.00055, 0.0052, 0.00055))
  art.addFlameLight("flame", fire, t)
