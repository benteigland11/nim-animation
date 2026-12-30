import ../../src/sculpt

let white = enamel(vec3(0.75,0.75,0.75),metal=0,roughness=0.86)
let black = enamel(vec3(0,0,0),metal=0,roughness=1)

proc card(scale: float32): Mesh =
  patch(1,1,proc(u,v:float32): Point[Local] = localPoint((u-0.5)*scale,(v-0.5)*scale,0))

proc readLight(power = 1'f32, x = 1'f32, screen = -1'f32, distance = 1'f32,
               bounces = 0, redWall = false): Vec3 =
  var shot = composeShot(Tick(0),worldPoint(0,0,3),worldPoint(0,0,0),degrees(0.001))
  let lamp = enamel(vec3(0,0,0),glow=vec3(1,1,1)*power)
  assembly shot.art, root():
    part "receiver",card(3),white
    part "source",card(0.36),lamp,moveBy(x*distance,0,distance)
  if screen >= 0:
    assembly shot.art, root():
      part "screen",card(0.6),black.coated(screen),moveBy(0.5,0,0.5)
  if redWall:
    assembly shot.art, root():
      part "red",card(3),enamel(vec3(0.9,0.01,0.01),metal=0,roughness=1),
        moveBy(-0.54,0,0.7)*yaw(radians(Turn*0.25))
  let image = render(shot.art,5,5,meshLights(bounces),1024,1,true)
  let c = image.rgba[12]
  [c[0],c[1],c[2]]

let clear = readLight()
let off = readLight(power=0)
let doubled = readLight(power=2)
let blocked = readLight(screen=1)
let partial = readLight(screen=0.5)
let far = readLight(distance=2)
let flipped = readLight(x= -1)
doAssert clear[0] > 0.001 and blocked == default(Vec3) and off == default(Vec3)
doAssert approxEq(doubled,clear*2'f32)
doAssert approxEq(partial,clear*0.5'f32)
doAssert abs(far[0]/clear[0]-0.25) < 0.01
doAssert abs(flipped[0]/clear[0]-1) < 0.02
let shadow = readLight(screen=1,redWall=true,bounces=0)
let bleed = readLight(screen=1,redWall=true,bounces=1)
doAssert shadow == default(Vec3) and bleed[0] > 0.0001 and bleed[0] > 3*bleed[1]
echo "PASS linear clear=",clear[0]," off=",off[0]," blocked=",blocked[0],
  " half=",partial[0]," double=",doubled[0]," distance ratio=",far[0]/clear[0],
  " bounce RGB=",bleed

block:
  # The same panel seen from opposing sides must cast a moving shadow.
  proc rig(sign: float32): Image =
    var shot = composeShot(Tick(0),worldPoint(0,0,4),worldPoint(0,0,0),degrees(38))
    assembly shot.art, root():
      part "floor",card(5),white
      part "bead",ball(0.22),white,moveBy(0,0,0.49)
      part "source",card(0.45),enamel(vec3(0,0,0),glow=vec3(6,6,6)),
        moveBy(sign*1.2,0,1.8)
    render(shot.art,101,101,meshLights(0),64,3,true)
  let a = rig(-1)
  let b = rig(1)
  doAssert a.depthM == b.depthM and a.labels == b.labels
  let left = 50*101+34
  let right = 50*101+66
  doAssert a.rgba[left][0] > 5*b.rgba[left][0]
  doAssert b.rgba[right][0] > 5*a.rgba[right][0]
  echo "PASS moving the emitter reverses the shadow with fixed depth and labels"

block:
  # Mixed Embree opaque (mask=1) + glass/translucent (mask=2) shadow rays:
  # 1) Glass transmits exact Fresnel factor (1 - r0^2) * refract.
  # 2) Opaque blocker behind glass still blocks completely.
  let glass = enamel(vec3(0.95,0.95,0.95),metal=0,roughness=0.02,refract=0.9,ior=1.5)
  let r0 = (1.5'f32 - 1'f32) / (1.5'f32 + 1'f32)
  let expectedTrans = 0.9'f32 * (1'f32 - r0 * r0)
  proc shadowGlass(withOpaqueBehind: bool): Vec3 =
    var shot = composeShot(Tick(0),worldPoint(0,0,3),worldPoint(0,0,0),degrees(0.001))
    let lamp = enamel(vec3(0,0,0),glow=vec3(1,1,1))
    assembly shot.art, root():
      part "receiver",card(3),white
      part "source",card(0.36),lamp,moveBy(1,0,1)
      part "pane",card(0.8),glass,moveBy(0.5,0,0.5)
    if withOpaqueBehind:
      assembly shot.art, root():
        part "blocker",card(0.8),black,moveBy(0.7,0,0.7)
    let image = render(shot.art,5,5,meshLights(0),512,2,true)
    let c = image.rgba[12]
    [c[0],c[1],c[2]]
  let throughGlass = shadowGlass(false)
  let blockedBehindGlass = shadowGlass(true)
  doAssert abs(throughGlass[0]/clear[0] - expectedTrans) < 0.02,
    "Expected glass transmission " & $expectedTrans & ", got " & $(throughGlass[0]/clear[0])
  doAssert blockedBehindGlass == default(Vec3), "Opaque blocker behind glass must block completely"
  echo "PASS mixed Embree opaque+glass masked shadows (trans=", throughGlass[0]/clear[0], ")"
